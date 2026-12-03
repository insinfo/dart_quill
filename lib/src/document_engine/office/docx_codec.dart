/// DOCX ↔ OfficeDocumentSnapshot — importação e exportação PRESERVADORAS.
///
/// O contrato da Fase 4 não é "abre o Word": é **não perder nada**. Um DOCX
/// tem dezenas de partes que o editor não entende — temas, custom XML,
/// assinaturas, extensões de fabricante — e o usuário nunca autorizou
/// descartá-las só porque abriu o arquivo.
///
/// Por isso o importador cataloga TODAS as entradas do pacote, não apenas as
/// que sabe interpretar:
///
/// * partes XML viram `office-part` em texto;
/// * partes binárias (imagens, fontes, OLE) viram `office-asset` em base64,
///   deduplicadas por SHA-256 — o mesmo logotipo repetido dez vezes ocupa
///   um lugar só;
/// * a árvore editável é DERIVADA do corpo, e cada nó guarda uma âncora
///   (`OfficeSourceAnchor`) para o bloco de origem.
///
/// Consequência que vale declarar: o snapshot é autocontido. Reconstruir o
/// `.docx` não precisa dos bytes originais — precisa só do JSON. É o que
/// permite guardar o documento no banco sem guardar o arquivo.
///
/// O que NÃO se promete: identidade byte a byte do ZIP. Compressão, ordem
/// de entradas e timestamps podem diferir. O gate é identidade do CONTEÚDO
/// de cada parte, que é o que preserva formatação e dados.
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import '../../office/ce_opc.dart';
import '../../office/ce_xml.dart';
import '../../office/document/docx/drawing_ml.dart';
import '../../office/document/docx/model.dart';
import '../../office/document/docx/numbering.dart'
    show WpAbstractNum, WpNum, WpNumberingLevel;
import '../../office/document/docx/reader.dart';
import '../../office/document/docx/styles.dart';
import 'numbering.dart';
import '../../office/document/docx/writer.dart';
import '../../office/document/zip/zip_archive.dart';
import '../layout/comments.dart';
import '../layout/footnotes.dart';
import '../layout/layout_composer.dart' show LayoutSectionRegions;
import '../layout/page_graph.dart';
import '../model/index.dart';
import '../transform/index.dart' show Transform;
import 'ids.dart';
import 'quill_codec.dart' show OfficeCompatibilityReport;
import 'schema.dart';
import 'style_catalog.dart';
import 'table_style.dart';
import 'table_width.dart';
import 'table_defaults.dart';
import 'delta_table_export.dart';
import 'sha256.dart';
import 'snapshot.dart';
import 'text_box_drawing.dart';
import 'docx_watermark.dart';

// -- moldura de PÁGINA: OOXML ↔ layout ---------------------------------------
//
// `w:pgBorders` guarda a espessura em OITAVOS DE PONTO (`w:sz`) e o recuo em
// PONTOS (`w:space`); o layout trabalha em twips. As duas conversões vivem
// aqui, no codec, porque é a fronteira do formato — espalhá-las pelo chrome
// produziria dois arredondamentos diferentes para a mesma borda.

/// `w:pgBorders` (o mapa do snapshot) → as quatro arestas do layout.
BlockBorders? officePageBordersFromOoxml(Object? raw) {
  if (raw is! Map) return null;
  TableBorder? edge(String side) {
    final value = raw[side];
    if (value is! Map) return null;
    final style = '${value['val'] ?? 'single'}';
    if (style == 'nil' || style == 'none') return null;
    final eighths = value['sz'] is num ? (value['sz'] as num).toDouble() : 8.0;
    final color = '${value['color'] ?? 'auto'}';
    return TableBorder(
      style: officeOoxmlBorderStyle(style),
      // 1 pt = 8 oitavos = 20 twips.
      widthTwips: (eighths * 2.5).round().clamp(1, 1000),
      color: color == 'auto' ? '#000000' : officeHexColor(color),
    );
  }

  final borders = BlockBorders(
    top: edge('top'),
    right: edge('right'),
    bottom: edge('bottom'),
    left: edge('left'),
  );
  return borders.hasVisibleSide ? borders : null;
}

/// O recuo da moldura até a borda do papel, em pontos (`w:space`).
int officePageBorderSpaceOf(Object? raw) {
  if (raw is! Map) return 24;
  for (final side in const ['top', 'left', 'bottom', 'right']) {
    final value = raw[side];
    if (value is Map && value['space'] is num) {
      return (value['space'] as num).toInt();
    }
  }
  return 24;
}

/// As quatro arestas do layout → o mapa `w:pgBorders` do OOXML.
Map<String, dynamic>? officePageBordersToOoxml(
  BlockBorders? borders, {
  int spacePt = 24,
}) {
  if (borders == null || !borders.hasVisibleSide) return null;
  Map<String, dynamic>? edge(TableBorder? border) {
    if (border == null || !border.isVisible) return null;
    return {
      'val': officeOoxmlBorderVal(border.style),
      // De volta para oitavos de ponto, a unidade do arquivo.
      'sz': (border.widthTwips / 2.5).round().clamp(2, 96),
      'color': border.color.replaceFirst('#', '').toUpperCase(),
      'space': spacePt,
    };
  }

  final result = <String, dynamic>{'offsetFrom': 'page'};
  for (final (key, value) in [
    ('top', edge(borders.top)),
    ('left', edge(borders.left)),
    ('bottom', edge(borders.bottom)),
    ('right', edge(borders.right)),
  ]) {
    if (value != null) result[key] = value;
  }
  return result;
}

/// `w:val` de borda → o vocabulário CSS que os dois renderers desenham.
String officeOoxmlBorderStyle(String val) => switch (val) {
      'dashed' || 'dashSmallGap' || 'dotDash' || 'dotDotDash' => 'dashed',
      'dotted' => 'dotted',
      'double' || 'triple' || 'thinThickSmallGap' => 'double',
      _ => 'solid',
    };

/// O caminho inverso, para o arquivo.
String officeOoxmlBorderVal(String style) => switch (style) {
      'dashed' => 'dashed',
      'dotted' => 'dotted',
      'double' => 'double',
      _ => 'single',
    };

/// `RRGGBB` do OOXML → `#RRGGBB` do CSS.
String officeHexColor(String raw) {
  final value = raw.replaceFirst('#', '').trim();
  return value.length == 6 ? '#$value' : '#000000';
}

/// Vínculo persistente entre um nó editável e sua origem no OOXML.
///
/// É o que permite, no save, reescrever SÓ o que o usuário tocou e
/// reaproveitar o XML original do resto — inclusive de propriedades que o
/// modelo nem representa.
class OfficeSourceAnchor {
  const OfficeSourceAnchor({
    required this.partUri,
    required this.nodeId,
    required this.ordinal,
    required this.rawHash,
  });

  /// Parte OPC de origem (`word/document.xml`, um header, uma nota…).
  final String partUri;

  final String nodeId;

  /// Posição do bloco dentro da parte — o que reencontra a origem quando o
  /// XML é reprocessado.
  final int ordinal;

  /// Assinatura do nó PM importado. O modo que produziu a assinatura é
  /// versionado no sourceMap; isso permite comparar snapshots antigos sem
  /// reescrever silenciosamente o XML original.
  final String rawHash;

  Map<String, dynamic> toJson() => {
        'partUri': partUri,
        'nodeId': nodeId,
        'ordinal': ordinal,
        'rawHash': rawHash,
      };

  static OfficeSourceAnchor fromJson(Map<String, dynamic> json) =>
      OfficeSourceAnchor(
        partUri: json['partUri'] as String,
        nodeId: json['nodeId'] as String,
        ordinal: (json['ordinal'] as num).toInt(),
        rawHash: json['rawHash'] as String,
      );
}

/// O resultado de importar um DOCX.
class OfficeDocxImport {
  const OfficeDocxImport({
    required this.snapshot,
    required this.report,
    required this.anchors,
    this.styleCatalog,
  });

  final OfficeDocumentSnapshot snapshot;

  /// Tudo que não coube no modelo editável aparece aqui — nunca some.
  final OfficeCompatibilityReport report;

  final List<OfficeSourceAnchor> anchors;

  /// Os estilos do documento como ENTIDADES (F8), para a galeria da ribbon.
  ///
  /// Vem por aqui e não pelo snapshot porque a UI importa com
  /// `includePackageResources: false`: sem as partes opacas o `styles.xml`
  /// não sobrevive ao envelope, e reabrir o pacote só para listar a galeria
  /// custaria outro unzip do documento inteiro.
  final OfficeStyleCatalog? styleCatalog;
}

/// Nomes de entrada que são XML de texto; o resto vira asset binário.
bool _isTextPart(String name) =>
    name.endsWith('.xml') || name.endsWith('.rels');

void _recordMaximum(
    Map<String, int>? timings, String name, int elapsedMicroseconds) {
  if (timings == null) return;
  final previous = timings[name] ?? 0;
  if (elapsedMicroseconds > previous) timings[name] = elapsedMicroseconds;
}

/// Relógio cooperativo usado apenas pelo caminho assíncrono de importação.
///
/// O trabalho OOXML continua determinístico e sequencial, mas uma tabela muito
/// grande não pode ocupar a thread do browser até a última linha. Consultar o
/// relógio é síncrono e barato; um [Future] só é criado quando a fatia realmente
/// estoura o orçamento.
class _CooperativeImportClock {
  _CooperativeImportClock([this._timings]) : _watch = Stopwatch()..start();

  static const _budget = Duration(milliseconds: 16);
  final Map<String, int>? _timings;
  final Stopwatch _watch;
  var _yields = 0;
  var _maxSliceUs = 0;

  bool get expired => _watch.elapsedMicroseconds >= _budget.inMicroseconds;

  Future<void> yieldNow() async {
    _watch.stop();
    _recordSlice();
    _yields++;
    await Future<void>.delayed(Duration.zero);
    _watch
      ..reset()
      ..start();
  }

  void finish() {
    _watch.stop();
    _recordSlice();
    final timings = _timings;
    if (timings == null) return;
    timings['cooperativeYields'] = _yields;
    timings['maxConversionSliceUs'] = _maxSliceUs;
  }

  void _recordSlice() {
    if (_watch.elapsedMicroseconds > _maxSliceUs) {
      _maxSliceUs = _watch.elapsedMicroseconds;
    }
  }
}

class _PackageResources {
  const _PackageResources(this.parts, this.assets);

  final List<Map<String, dynamic>> parts;
  final List<Map<String, dynamic>> assets;
}

class _DocxImageData {
  const _DocxImageData({
    required this.bytes,
    required this.mimeType,
    required this.digest,
    required this.extension,
  });

  final Uint8List bytes;
  final String mimeType;
  final String digest;

  /// Null means that the data URI is internally consistent but this codec
  /// does not know a Word-safe package extension for it. Such bytes may keep
  /// using an existing, matching relationship, but must never be relabelled
  /// as PNG while materializing a new media part.
  final String? extension;
}

class _FieldProjectionState {
  final instruction = StringBuffer();
  bool inResult = false;
  String? command;
}

const int _signatureMask32 = 0xffffffff;

/// Low 32 bits of a multiplication, without relying on a 64-bit product.
///
/// dart2js represents ordinary integers as JavaScript numbers. Multiplying
/// two arbitrary uint32 values directly can exceed JavaScript's exact 53-bit
/// integer range and silently change the low bits. Splitting the operands in
/// 16-bit limbs keeps every intermediate exact on both VM and web.
int _signatureMul32(int left, int right) {
  final leftLow = left & 0xffff;
  final leftHigh = (left >> 16) & 0xffff;
  final rightLow = right & 0xffff;
  final rightHigh = (right >> 16) & 0xffff;
  final low = leftLow * rightLow;
  final cross = ((leftHigh * rightLow + leftLow * rightHigh) & 0xffff) << 16;
  return (low + cross) & _signatureMask32;
}

/// A token stream summarized as two affine uint32 transformations.
///
/// The historical hashes update their states with `state * 31 + code` and
/// `state * 65600 + code`. Therefore a complete subtree can be appended to
/// an ancestor in O(1) while producing exactly the same final bits as
/// replaying every descendant code. This is the key to avoiding four full
/// walks of every cell block in a large Word table.
final class _SignatureSummary {
  const _SignatureSummary({
    required this.firstFactor,
    required this.firstAdd,
    required this.secondFactor,
    required this.secondAdd,
    required this.units,
  });

  final int firstFactor;
  final int firstAdd;
  final int secondFactor;
  final int secondAdd;
  final int units;

  String finish() {
    final first = (_signatureMul32(0x811c9dc5, firstFactor) + firstAdd) &
        _signatureMask32;
    final second = (_signatureMul32(0x9e3779b9, secondFactor) + secondAdd) &
        _signatureMask32;
    final a = first.toUnsigned(32).toRadixString(16).padLeft(8, '0');
    final b = second.toUnsigned(32).toRadixString(16).padLeft(8, '0');
    return '$a$b:$units';
  }
}

final class _SignatureSummaryBuilder {
  var _firstFactor = 1;
  var _firstAdd = 0;
  var _secondFactor = 1;
  var _secondAdd = 0;
  var _units = 0;

  void addCode(int code) {
    _firstFactor = ((_firstFactor << 5) - _firstFactor) & _signatureMask32;
    _firstAdd = ((_firstAdd << 5) - _firstAdd + code) & _signatureMask32;
    _secondFactor = (_secondFactor +
            (_secondFactor << 6) +
            (_secondFactor << 16) -
            _secondFactor) &
        _signatureMask32;
    _secondAdd = (_secondAdd +
            code +
            (_secondAdd << 6) +
            (_secondAdd << 16) -
            _secondAdd) &
        _signatureMask32;
    _units++;
  }

  void addString(String value) {
    addCode(value.length);
    for (final code in value.codeUnits) {
      addCode(code);
    }
    addCode(0x1f);
  }

  void addSummary(_SignatureSummary summary) {
    _firstAdd =
        (_signatureMul32(_firstAdd, summary.firstFactor) + summary.firstAdd) &
            _signatureMask32;
    _firstFactor = _signatureMul32(_firstFactor, summary.firstFactor);
    _secondAdd = (_signatureMul32(_secondAdd, summary.secondFactor) +
            summary.secondAdd) &
        _signatureMask32;
    _secondFactor = _signatureMul32(_secondFactor, summary.secondFactor);
    _units += summary.units;
  }

  _SignatureSummary finish() => _SignatureSummary(
        firstFactor: _firstFactor,
        firstAdd: _firstAdd,
        secondFactor: _secondFactor,
        secondAdd: _secondAdd,
        units: _units,
      );
}

sealed class _SignatureOperation {}

final class _SignatureCode extends _SignatureOperation {
  _SignatureCode(this.into, this.value);
  final _SignatureSummaryBuilder into;
  final int value;
}

final class _SignatureString extends _SignatureOperation {
  _SignatureString(this.into, this.value);
  final _SignatureSummaryBuilder into;
  final String value;
  int offset = -1;
}

final class _SignatureValue extends _SignatureOperation {
  _SignatureValue(this.into, this.value, this.ignoreSourceSignature);
  final _SignatureSummaryBuilder into;
  final dynamic value;
  final bool ignoreSourceSignature;
}

final class _SignatureNode extends _SignatureOperation {
  _SignatureNode(this.into, this.value, this.ignoreSourceSignature);
  final _SignatureSummaryBuilder into;
  final PMNode value;
  final bool ignoreSourceSignature;
}

final class _SignatureFinalizeNode extends _SignatureOperation {
  _SignatureFinalizeNode({
    required this.into,
    required this.nodeBuilder,
    required this.node,
    required this.ignoreSourceSignature,
  });

  final _SignatureSummaryBuilder into;
  final _SignatureSummaryBuilder nodeBuilder;
  final PMNode node;
  final bool ignoreSourceSignature;
}

/// Identity-scoped signature memoization for one import/export operation.
///
/// PM nodes are immutable, but keeping this cache on the codec indefinitely
/// would retain an entire opened document. Callers install a context only
/// for the duration of one operation and restore/clear it in `finally`.
final class _SignatureContext {
  final HashMap<PMNode, _SignatureSummary> _full =
      HashMap<PMNode, _SignatureSummary>.identity();
  final HashMap<PMNode, _SignatureSummary> _semantic =
      HashMap<PMNode, _SignatureSummary>.identity();
  final HashMap<Map<dynamic, dynamic>, List<String>> _sortedKeys =
      HashMap<Map<dynamic, dynamic>, List<String>>.identity();

  var cacheHits = 0;
  var summariesBuilt = 0;
  var semanticAliases = 0;

  static bool _ignoredKey(String key) =>
      key == 'sourceSignature' ||
      key == 'sourceBlockIndex' ||
      key == 'sourceCellIndex' ||
      key == 'sourceRowIndex';

  HashMap<PMNode, _SignatureSummary> _cache(bool semantic) =>
      semantic ? _semantic : _full;

  List<String> _keysOf(Map<dynamic, dynamic> values) => _sortedKeys.putIfAbsent(
        values,
        () => values.keys.map((key) => '$key').toList()..sort(),
      );

  String signatureSync(
    PMNode node, {
    required bool ignoreSourceSignature,
  }) =>
      summarySync(
        node,
        ignoreSourceSignature: ignoreSourceSignature,
      ).finish();

  _SignatureSummary summarySync(
    PMNode node, {
    required bool ignoreSourceSignature,
  }) {
    final cache = _cache(ignoreSourceSignature);
    final cached = cache[node];
    if (cached != null) {
      cacheHits++;
      return cached;
    }

    final builder = _SignatureSummaryBuilder()..addCode(0x11);
    builder.addString(node.type.name);
    _addValueSync(builder, node.attrs, ignoreSourceSignature);
    builder.addCode(node.marks.length);
    for (final mark in node.marks) {
      builder.addString(mark.type.name);
      _addValueSync(builder, mark.attrs, ignoreSourceSignature);
    }
    final text = node.text;
    if (text != null) builder.addString(text);
    builder.addCode(node.childCount);
    for (var i = 0; i < node.childCount; i++) {
      builder.addSummary(summarySync(
        node.child(i),
        ignoreSourceSignature: ignoreSourceSignature,
      ));
    }
    builder.addCode(0x12);
    final result = builder.finish();
    cache[node] = result;
    summariesBuilt++;
    return result;
  }

  void _addValueSync(
    _SignatureSummaryBuilder builder,
    dynamic value,
    bool ignoreSourceSignature,
  ) {
    switch (value) {
      case null:
        builder.addCode(0);
      case bool flag:
        builder.addCode(flag ? 2 : 1);
      case num number:
        builder
          ..addCode(3)
          ..addString(number.toString());
      case String text:
        builder
          ..addCode(4)
          ..addString(text);
      case List values:
        builder
          ..addCode(5)
          ..addCode(values.length);
        for (final item in values) {
          _addValueSync(builder, item, ignoreSourceSignature);
        }
      case Map values:
        builder.addCode(6);
        for (final key in _keysOf(values)) {
          if (ignoreSourceSignature && _ignoredKey(key)) continue;
          builder.addString(key);
          _addValueSync(builder, values[key], ignoreSourceSignature);
        }
        builder.addCode(0x1e);
      default:
        builder
          ..addCode(7)
          ..addString('$value');
    }
  }

  /// The final node differs from [provisional] only by preservation keys
  /// ignored by semantic signatures. Reusing this exact summary prevents a
  /// cell/row parent from walking the same descendants again.
  void aliasSemantic(PMNode node, PMNode provisional) {
    final summary = _semantic[provisional];
    if (summary == null) return;
    _semantic[node] = summary;
    semanticAliases++;
  }

  Future<String> signatureAsync(
    PMNode node, {
    required bool ignoreSourceSignature,
    required _CooperativeImportClock clock,
  }) async {
    final cache = _cache(ignoreSourceSignature);
    final cached = cache[node];
    if (cached != null) {
      cacheHits++;
      return cached.finish();
    }

    final root = _SignatureSummaryBuilder();
    final operations = <_SignatureOperation>[
      _SignatureNode(root, node, ignoreSourceSignature),
    ];
    while (operations.isNotEmpty) {
      if (clock.expired) await clock.yieldNow();
      final operation = operations.removeLast();
      switch (operation) {
        case _SignatureCode():
          operation.into.addCode(operation.value);
        case _SignatureString():
          if (operation.offset < 0) {
            operation.into.addCode(operation.value.length);
            operation.offset = 0;
          }
          var paused = false;
          while (operation.offset < operation.value.length) {
            final candidate = operation.offset + 1024;
            final end = candidate < operation.value.length
                ? candidate
                : operation.value.length;
            while (operation.offset < end) {
              operation.into
                  .addCode(operation.value.codeUnitAt(operation.offset++));
            }
            if (operation.offset < operation.value.length && clock.expired) {
              operations.add(operation);
              await clock.yieldNow();
              paused = true;
              break;
            }
          }
          if (!paused) operation.into.addCode(0x1f);
        case _SignatureValue():
          final into = operation.into;
          final value = operation.value;
          final semantic = operation.ignoreSourceSignature;
          switch (value) {
            case null:
              into.addCode(0);
            case bool flag:
              into.addCode(flag ? 2 : 1);
            case num number:
              into.addCode(3);
              operations.add(_SignatureString(into, number.toString()));
            case String text:
              into.addCode(4);
              operations.add(_SignatureString(into, text));
            case List values:
              into
                ..addCode(5)
                ..addCode(values.length);
              for (var i = values.length - 1; i >= 0; i--) {
                operations.add(_SignatureValue(into, values[i], semantic));
              }
            case Map values:
              into.addCode(6);
              final keys = _keysOf(values);
              operations.add(_SignatureCode(into, 0x1e));
              for (var i = keys.length - 1; i >= 0; i--) {
                final key = keys[i];
                if (semantic && _ignoredKey(key)) continue;
                operations
                  ..add(_SignatureValue(into, values[key], semantic))
                  ..add(_SignatureString(into, key));
              }
            default:
              into.addCode(7);
              operations.add(_SignatureString(into, '$value'));
          }
        case _SignatureNode():
          final nodeCache = _cache(operation.ignoreSourceSignature);
          final nodeSummary = nodeCache[operation.value];
          if (nodeSummary != null) {
            cacheHits++;
            operation.into.addSummary(nodeSummary);
            continue;
          }
          final value = operation.value;
          final semantic = operation.ignoreSourceSignature;
          final nodeBuilder = _SignatureSummaryBuilder()..addCode(0x11);
          operations.add(_SignatureFinalizeNode(
            into: operation.into,
            nodeBuilder: nodeBuilder,
            node: value,
            ignoreSourceSignature: semantic,
          ));
          operations.add(_SignatureCode(nodeBuilder, 0x12));
          for (var i = value.childCount - 1; i >= 0; i--) {
            operations
                .add(_SignatureNode(nodeBuilder, value.child(i), semantic));
          }
          operations.add(_SignatureCode(nodeBuilder, value.childCount));
          final text = value.text;
          if (text != null) {
            operations.add(_SignatureString(nodeBuilder, text));
          }
          for (var i = value.marks.length - 1; i >= 0; i--) {
            final mark = value.marks[i];
            operations
              ..add(_SignatureValue(nodeBuilder, mark.attrs, semantic))
              ..add(_SignatureString(nodeBuilder, mark.type.name));
          }
          operations.add(_SignatureCode(nodeBuilder, value.marks.length));
          operations
            ..add(_SignatureValue(nodeBuilder, value.attrs, semantic))
            ..add(_SignatureString(nodeBuilder, value.type.name));
        case _SignatureFinalizeNode():
          final summary = operation.nodeBuilder.finish();
          _cache(operation.ignoreSourceSignature)[operation.node] = summary;
          summariesBuilt++;
          operation.into.addSummary(summary);
      }
    }
    return root.finish().finish();
  }

  void recordTimings(Map<String, int>? timings) {
    if (timings == null) return;
    timings['signatureCacheHits'] = cacheHits;
    timings['signatureSummariesBuilt'] = summariesBuilt;
    timings['signatureSemanticAliases'] = semanticAliases;
  }
}

final class _NodeJsonFrame {
  _NodeJsonFrame(this.node, this.json);
  final PMNode node;
  final Map<String, dynamic> json;
  int nextChild = 0;
}

/// Mudanças de cabeçalho/rodapé de UMA seção, para a exportação.
///
/// Variante → árvore nova da região; `null` remove a referência própria da
/// seção, que volta a ser "vinculada à anterior". [titlePage] liga/desliga
/// a "Primeira página diferente" da seção (`w:titlePg`); `null` mantém.
final class OfficeSectionRegionEdits {
  const OfficeSectionRegionEdits({
    this.headers = const {},
    this.footers = const {},
    this.titlePage,
  });

  final Map<String, PMNode?> headers;
  final Map<String, PMNode?> footers;
  final bool? titlePage;

  bool get isEmpty => headers.isEmpty && footers.isEmpty && titlePage == null;
}

class OfficeDocxCodec {
  OfficeDocxCodec({Schema? schema}) : schema = schema ?? officeQuillSchema();

  final Schema schema;

  /// Folha de estilos do documento sendo importado, para a cascata.
  WpStyleSheet? _styles;

  /// Contador de numeração. É STATEFUL e percorre o corpo na ordem: o
  /// rótulo de um parágrafo depende de tudo que veio antes dele.
  OfficeNumberingCounter? _counter;

  /// DOCX currently being converted, needed to resolve image relationships
  /// from the main document and each header/footer part.
  DocxFile? _activeFile;
  String? _activeWritePart;

  // -- notas de rodapé (importação) ------------------------------------------
  // `footnotes.xml` do pacote em importação: id → XML original e blocos.
  final Map<String, ({String xml, List<WpBlock> blocks})> _footnoteSources =
      {};
  // Notas já convertidas (uma nota referenciada duas vezes vira um doc só).
  final Map<String, PMNode> _importedFootnoteDocs = {};
  String? _footnotesPart;
  // O mesmo para `endnotes.xml` (notas de fim).
  final Map<String, ({String xml, List<WpBlock> blocks})> _endnoteSources = {};
  final Map<String, PMNode> _importedEndnoteDocs = {};
  String? _endnotesPart;
  // `comments.xml`: id → XML original, metadados e blocos.
  final Map<String,
          ({String xml, Map<String, String?> meta, List<WpBlock> blocks})>
      _commentSources = {};
  final Map<String, PMNode> _importedCommentDocs = {};
  String? _commentsPart;
  // Comentários importados que o usuário apagou: os marcadores de intervalo
  // deles saem junto no save.
  Set<String> _droppedCommentIds = const {};
  // Algum run saiu com o estilo padrão `CommentReference` (chamada sem rPr
  // próprio, ou o `w:annotationRef` de um comentário regenerado): o estilo
  // precisa existir no pacote.
  bool _usedCommentReferenceStyle = false;

  String _writePartOf(DocxFile file) => _activeWritePart ?? file.mainPartName;

  /// Memoization scoped to the current import operation. It is installed
  /// after ZIP/XML reading and always restored in `finally`, so retaining a
  /// codec does not retain the PM tree that was imported.
  _SignatureContext? _signatureContext;

  _SignatureContext _beginSignatureOperation() {
    if (_signatureContext != null) {
      throw StateError(
        'OfficeDocxCodec is stateful and does not support overlapping '
        'import/export operations on the same instance.',
      );
    }
    final context = _SignatureContext();
    _signatureContext = context;
    return context;
  }

  void _endSignatureOperation(_SignatureContext context) {
    if (!identical(_signatureContext, context)) {
      throw StateError('DOCX signature operation context was replaced.');
    }
    _signatureContext = null;
  }

  /// Hints de paginação gravados pelo último layout do Word só são usados
  /// quando formam um conjunto completo (Pages - 1). Um conjunto parcial é
  /// cache obsoleto e não pode virar quebra manual.
  final Set<String> _validatedRenderedPageBreakNodeIds = <String>{};

  /// O `app.xml/Pages` confirma que o cache contém cobertura suficiente para
  /// a paginação salva. Tabelas podem registrar a mesma fronteira em mais de
  /// um fluxo de célula, portanto o total legal é MAIOR que `Pages - 1`.
  bool _validatedRenderedPageBreaks = false;

  /// Numbering instances created while exporting UI-authored lists. One
  /// instance per FORMAT (`numFmt|lvlText`) keeps adjacent items of the same
  /// gallery choice in one sequence, while "•" and "▪" — or "1." and "I." —
  /// still get separate definitions instead of overwriting each other.
  final Map<String, int> _generatedListNumIds = {};

  /// Quebras de seção encontradas nos parágrafos, na ordem do documento.
  final List<WpSectionProperties> _sectionBreaks = [];

  int _docPrId = 1;

  /// Importa o pacote inteiro, preservando o que não sabemos ler.
  ///
  /// A UI que retém os próprios bytes compactados pode definir
  /// [includePackageResources] como false: a árvore, regiões, seções e mapa
  /// de origem continuam completos, mas o mesmo pacote não é duplicado em
  /// milhares de objetos JSON. Snapshots destinados a persistência usam o
  /// default `true` e permanecem autocontidos.
  OfficeDocxImport import(
    Uint8List bytes, {
    String documentId = 'docx',
    bool includePackageResources = true,
    Map<String, int>? readerTimings,
  }) {
    final signatures = _beginSignatureOperation();
    try {
      final docx = DocxReader.read(
        bytes,
        captureSourceXml: includePackageResources,
        expandTocControls: true,
        timings: readerTimings,
      );
      return _importFile(
        docx,
        documentId: documentId,
        includePackageResources: includePackageResources,
      );
    } finally {
      _endSignatureOperation(signatures);
    }
  }

  /// Importa em fatias cooperativas para não monopolizar a thread web.
  ///
  /// O leitor ZIP/XML ainda é uma fase síncrona, mas a conversão para a árvore
  /// PM devolve o event loop por orçamento temporal, inclusive dentro de
  /// tabelas e tabelas aninhadas. A API [import] continua disponível para
  /// VM/persistência e compartilha os mesmos construtores semânticos.
  Future<OfficeDocxImport> importAsync(
    Uint8List bytes, {
    String documentId = 'docx',
    bool includePackageResources = true,
    Map<String, int>? readerTimings,
    Map<String, int>? importTimings,
  }) async {
    final signatures = _beginSignatureOperation();
    try {
      final docx = await DocxReader.readAsync(
        bytes,
        captureSourceXml: includePackageResources,
        expandTocControls: true,
        timings: readerTimings,
      );
      await Future<void>.delayed(Duration.zero);
      return await _importFileAsync(
        docx,
        documentId: documentId,
        includePackageResources: includePackageResources,
        importTimings: importTimings,
      );
    } finally {
      signatures.recordTimings(importTimings);
      _endSignatureOperation(signatures);
    }
  }

  OfficeDocxImport _importFile(
    DocxFile docx, {
    required String documentId,
    required bool includePackageResources,
  }) {
    _prepareImport(docx);
    final packageResources = _packageResourcesOf(
      docx,
      includePackageResources: includePackageResources,
    );
    final report = OfficeCompatibilityReport();
    final anchors = <OfficeSourceAnchor>[];
    final blocks = <PMNode>[];

    for (var ordinal = 0; ordinal < docx.document.body.length; ordinal++) {
      final block = docx.document.body[ordinal];
      // O ID é atribuído AQUI, não depois: é ele que liga o nó à sua
      // origem no XML. Sem id, nenhuma âncora casa no save e o writer
      // regenera o documento inteiro — anulando justamente a preservação.
      final nodeId = 'b$ordinal';
      final node =
          _blockToNode(block, report, nodeId, fromPart: docx.mainPartName);
      if (node == null) continue;
      anchors.add(OfficeSourceAnchor(
        partUri: docx.mainPartName,
        nodeId: nodeId,
        ordinal: ordinal,
        // Table source* keys are preservation metadata, not Word content.
        // Their semantic cache was already populated while building rows and
        // cells, so this avoids a second full traversal of a large table. Keep
        // non-table anchors full: opaque payloads may legitimately contain a
        // same-named key outside the reserved granular-table namespace.
        rawHash:
            block is WpTable ? _semanticSignature(node) : _nodeSignature(node),
      ));
      blocks.add(node);
    }

    _appendFidelityNotes(docx, report);
    final doc = schema.node('doc',
        {'compatibilityMode': docx.settings.compatibilityMode}, Fragment.from(blocks));
    final headers = _regionsOf(docx.headersByType, report);
    final footers = _regionsOf(docx.footersByType, report);
    return _completeImport(
      docx,
      documentId: documentId,
      packageResources: packageResources,
      body: doc.toJSON() as Map<String, dynamic>,
      headers: headers,
      footers: footers,
      report: report,
      anchors: anchors,
    );
  }

  Future<OfficeDocxImport> _importFileAsync(
    DocxFile docx, {
    required String documentId,
    required bool includePackageResources,
    Map<String, int>? importTimings,
  }) async {
    _prepareImport(docx);
    final clock = _CooperativeImportClock(importTimings);
    final packageResources = includePackageResources
        ? await _packageResourcesOfAsync(docx, clock)
        : _PackageResources(<Map<String, dynamic>>[], <Map<String, dynamic>>[]);
    final report = OfficeCompatibilityReport();
    final anchors = <OfficeSourceAnchor>[];
    final blocks = <PMNode>[];

    for (var ordinal = 0; ordinal < docx.document.body.length; ordinal++) {
      if (clock.expired) await clock.yieldNow();
      final block = docx.document.body[ordinal];
      final nodeId = 'b$ordinal';
      final PMNode? node;
      if (block is WpTable) {
        node = await _tableToNodeAsync(
          block,
          report,
          nodeId,
          docx.mainPartName,
          clock,
        );
      } else {
        node = _blockToNode(block, report, nodeId, fromPart: docx.mainPartName);
      }
      if (node == null) continue;

      // A assinatura da tabela atravessa todos os seus descendentes. Depois
      // de uma tabela grande, ela ganha uma tarefa própria para não somar seu
      // custo à última fatia de conversão.
      if (block is WpTable && block.rows.length >= 64) {
        await clock.yieldNow();
      } else if (clock.expired) {
        await clock.yieldNow();
      }
      final signatureWatch =
          importTimings == null ? null : (Stopwatch()..start());
      final rawHash = block is WpTable
          ? block.rows.length >= 64
              ? await _nodeSignatureAsync(
                  node,
                  ignoreSourceSignature: true,
                  clock: clock,
                )
              : _semanticSignature(node)
          : _nodeSignature(node);
      if (signatureWatch != null) {
        signatureWatch.stop();
        _recordMaximum(
          importTimings,
          'maxTopSignatureUs',
          signatureWatch.elapsedMicroseconds,
        );
      }
      if (clock.expired) await clock.yieldNow();
      anchors.add(OfficeSourceAnchor(
        partUri: docx.mainPartName,
        nodeId: nodeId,
        ordinal: ordinal,
        rawHash: rawHash,
      ));
      blocks.add(node);
    }

    _appendFidelityNotes(docx, report);
    final doc = schema.node('doc',
        {'compatibilityMode': docx.settings.compatibilityMode}, Fragment.from(blocks));
    final headers = await _regionsOfAsync(docx.headersByType, report, clock);
    final footers = await _regionsOfAsync(docx.footersByType, report, clock);

    // A serialização PM→JSON também percorre a árvore completa. Isolá-la
    // impede que ela seja anexada à última fatia de header/footer.
    await clock.yieldNow();
    final bodyWatch = importTimings == null ? null : (Stopwatch()..start());
    final body = await _nodeToJsonAsync(doc, clock);
    if (bodyWatch != null) {
      bodyWatch.stop();
      importTimings!['bodyJsonUs'] = bodyWatch.elapsedMicroseconds;
    }
    if (clock.expired) await clock.yieldNow();
    final result = _completeImport(
      docx,
      documentId: documentId,
      packageResources: packageResources,
      body: body,
      headers: headers,
      footers: footers,
      report: report,
      anchors: anchors,
    );
    clock.finish();
    return result;
  }

  void _prepareImport(DocxFile docx) {
    _activeFile = docx;
    _styles = docx.styles;
    _counter = OfficeNumberingCounter(docx.numbering);
    _loadFootnotes(docx);
    _loadFootnotes(docx, endnote: true);
    _loadComments(docx);
    _sectionBreaks.clear();
    _configureRenderedPageBreakHints(docx);
  }

  /// `wp:docPr/@id` identifies drawing objects and Word expects it to be
  /// unique across the document stories. Regenerated paragraphs can coexist
  /// with untouched headers, footers, footnotes and body blocks, so starting
  /// at a magic number (or scanning only the edited paragraph) is unsafe.
  ///
  /// A textual scan is enough here and avoids building another DOM for every
  /// part. IDs allocated during this export are monotonically increasing.
  void _prepareDrawingExport(DocxFile docx) {
    var maximum = 0;
    final idPattern = RegExp(r'<wp:docPr\b[^>]*\bid="(\d+)"');
    for (final partName in docx.package.partNames) {
      if (!partName.startsWith('word/') || !partName.endsWith('.xml')) {
        continue;
      }
      final xml = docx.package.partString(partName);
      if (xml == null || !xml.contains('<wp:docPr')) continue;
      for (final match in idPattern.allMatches(xml)) {
        final value = int.tryParse(match.group(1)!);
        if (value != null && value > maximum) maximum = value;
      }
    }
    _docPrId = maximum + 1;
  }

  void _configureRenderedPageBreakHints(DocxFile docx) {
    _validatedRenderedPageBreakNodeIds.clear();
    _validatedRenderedPageBreaks = false;
    final documentXml = docx.package.partString(docx.mainPartName);
    final appXml = docx.package.partString('docProps/app.xml');
    if (documentXml == null || appXml == null) return;

    final XmlDocument document;
    final XmlDocument app;
    try {
      document = XmlDocument.parse(documentXml);
      app = XmlDocument.parse(appXml);
    } on XmlParseException {
      return;
    }
    final pageElement = app.rootElement.descendants
        .where((element) => element.localName == 'Pages')
        .firstOrNull;
    final storedPages = int.tryParse(pageElement?.text.trim() ?? '');
    if (storedPages == null || storedPages <= 1) return;

    final body = document.rootElement.descendantsNamed('w:body').firstOrNull;
    if (body == null) return;
    final markerCount = body.descendantsNamed('w:lastRenderedPageBreak').length;
    // Um marker por fronteira é o mínimo para um cache completo. Em tabelas,
    // a mesma página pode deixar um marker no fluxo de cada célula que a
    // atravessa; rejeitar `markerCount > Pages - 1` descartava justamente os
    // documentos complexos em que as pistas são mais valiosas.
    if (markerCount < storedPages - 1) return;
    _validatedRenderedPageBreaks = true;

    var ordinal = 0;
    for (final block in body.childElements) {
      if (block.qname == 'w:sectPr') continue;
      if (block.qname == 'w:p' && _startsWithRenderedPageBreak(block)) {
        _validatedRenderedPageBreakNodeIds.add('b$ordinal');
      }
      ordinal++;
    }
  }

  static bool _startsWithRenderedPageBreak(XmlElement paragraph) {
    var sawVisibleContent = false;
    bool visit(XmlElement element) {
      for (final child in element.childElements) {
        if (child.qname == 'w:lastRenderedPageBreak') {
          return !sawVisibleContent;
        }
        if ((child.qname == 'w:t' && child.text.isNotEmpty) ||
            child.qname == 'w:tab' ||
            child.qname == 'w:br' ||
            child.qname == 'w:cr' ||
            child.qname == 'w:drawing' ||
            child.qname == 'w:sym') {
          sawVisibleContent = true;
        }
        if (visit(child)) return true;
      }
      return false;
    }

    return visit(paragraph);
  }

  _PackageResources _packageResourcesOf(
    DocxFile docx, {
    required bool includePackageResources,
  }) {
    final parts = <Map<String, dynamic>>[];
    final assets = <Map<String, dynamic>>[];
    final assetsByHash = <String, int>{};
    if (includePackageResources) {
      for (final entry in docx.package.archive.entries) {
        _catalogEntry(entry, parts, assets, assetsByHash);
      }
    }
    return _PackageResources(parts, assets);
  }

  Future<_PackageResources> _packageResourcesOfAsync(
      DocxFile docx, _CooperativeImportClock clock) async {
    final parts = <Map<String, dynamic>>[];
    final assets = <Map<String, dynamic>>[];
    final assetsByHash = <String, int>{};
    for (final entry in docx.package.archive.entries) {
      if (clock.expired) await clock.yieldNow();
      _catalogEntry(entry, parts, assets, assetsByHash);
    }
    return _PackageResources(parts, assets);
  }

  static void _catalogEntry(
    ZipEntry entry,
    List<Map<String, dynamic>> parts,
    List<Map<String, dynamic>> assets,
    Map<String, int> assetsByHash,
  ) {
    final name = entry.name;
    final content = entry.content;
    if (_isTextPart(name)) {
      parts.add({
        'uri': name,
        'mode': 'opaqueRaw',
        'encoding': 'utf8',
        'data': utf8.decode(content, allowMalformed: true),
      });
      return;
    }
    final hash = sha256Hex(content);
    if (!assetsByHash.containsKey(hash)) {
      assetsByHash[hash] = assets.length;
      assets.add({
        'id': 'sha256:$hash',
        'encoding': 'base64',
        'data': base64Encode(content),
      });
    }
    parts.add({
      'uri': name,
      'mode': 'opaqueRaw',
      'encoding': 'assetRef',
      'assetId': 'sha256:$hash',
    });
  }

  static void _appendFidelityNotes(
      DocxFile docx, OfficeCompatibilityReport report) {
    for (final note in docx.fidelityNotes) {
      report.add('docx-fidelity-note', note);
    }
  }

  OfficeDocxImport _completeImport(
    DocxFile docx, {
    required String documentId,
    required _PackageResources packageResources,
    required Map<String, dynamic> body,
    required Map<String, Map<String, dynamic>> headers,
    required Map<String, Map<String, dynamic>> footers,
    required OfficeCompatibilityReport report,
    required List<OfficeSourceAnchor> anchors,
  }) {
    _addIntermediateSectionRegions(docx, headers, footers, report);
    return OfficeDocxImport(
      snapshot: OfficeDocumentSnapshot(
        documentId: documentId,
        body: body,
        headers: headers,
        footers: footers,
        sourceMap: {
          'mainPart': docx.mainPartName,
          // Absent means the historical full-v1 hashes.  Keeping the mode in
          // the source map lets newer editors open persisted older snapshots
          // without falsely regenerating untouched vendor XML.
          'anchorHashMode': 'semantic-tables-v1',
          'expandedTocControls': true,
          'nodes': [for (final a in anchors) a.toJson()],
          // Notas que viraram átomos editáveis: no save, uma delas sumir do
          // documento significa que o usuário a apagou.
          if (_importedFootnoteDocs.isNotEmpty)
            'footnoteIds': _importedFootnoteDocs.keys.toList(),
          if (_importedEndnoteDocs.isNotEmpty)
            'endnoteIds': _importedEndnoteDocs.keys.toList(),
          if (_importedCommentDocs.isNotEmpty)
            'commentIds': _importedCommentDocs.keys.toList(),
        },
        interop: {'sourceFormat': 'docx'},
        resources: OfficeResourcesSnapshot(
          opaqueParts: packageResources.parts,
          assets: packageResources.assets,
          settings: {
            'evenAndOddHeaders': docx.settings.evenAndOddHeaders,
            'defaultTabStopTwips': docx.settings.defaultTabStopTwips,
            'pageColor': _readPageColor(docx),
            if (_readFootnotePr(docx) case final footnotePr?)
              'footnotePr': footnotePr,
            if (_readFootnotePr(docx, endnote: true) case final endnotePr?)
              'endnotePr': endnotePr,
          },
          // TODAS as seções, na ordem: as quebras encontradas nos
          // parágrafos e, por último, a do fim do body — que governa a
          // seção final.
          sections: [
            ..._sectionsWithWatermarks(docx),
          ],
        ),
      ),
      report: report,
      anchors: anchors,
      styleCatalog: OfficeStyleCatalog.fromStyleSheet(docx.styles),
    );
  }

  /// Cabeçalhos/rodapés PRÓPRIOS das seções intermediárias.
  ///
  /// As chaves simples (`default`, `first`, `even`) continuam sendo as do
  /// `sectPr` FINAL — o que todo consumidor antigo do snapshot lê. Uma seção
  /// anterior que tenha referência própria entra como `s<índice>:<variante>`;
  /// uma variante sem referência na seção é "vinculada à anterior" e não
  /// gera chave (a lista explícita fica em `sections[i].headerTypes`).
  void _addIntermediateSectionRegions(
    DocxFile docx,
    Map<String, Map<String, dynamic>> headers,
    Map<String, Map<String, dynamic>> footers,
    OfficeCompatibilityReport report,
  ) {
    if (_sectionBreaks.isEmpty) return;
    final rels = docx.package.relationshipsFor(docx.mainPartName);
    final parsed = <String, Map<String, dynamic>?>{};
    Map<String, dynamic>? regionOfPart(String partName, String variant) =>
        parsed.putIfAbsent(partName, () {
          final xml = docx.package.partString(partName);
          if (xml == null) {
            report.add('docx-region-missing', 'parte ausente: $partName');
            return null;
          }
          final notes = <String>[];
          final blocks = DocxReader.parseStoryBlocks(
              XmlDocument.parse(xml).rootElement,
              notes: notes);
          for (final note in notes) {
            report.add('docx-fidelity-note', note);
          }
          final regions = _regionsOf(
              {variant: WpHeaderFooter(partName: partName, blocks: blocks)},
              report);
          return regions[variant];
        });
    for (var index = 0; index < _sectionBreaks.length; index++) {
      final section = _sectionBreaks[index];
      for (final (refs, into) in [
        (section.headerReferences, headers),
        (section.footerReferences, footers),
      ]) {
        for (final ref in refs) {
          final rel = rels.byId(ref.relId);
          if (rel == null) continue;
          final region = regionOfPart(
              docx.package.resolveTarget(docx.mainPartName, rel.target),
              ref.type);
          if (region != null) into['s$index:${ref.type}'] = region;
        }
      }
    }
  }

  /// Reconstrói o `.docx` a partir do snapshot — SEM os bytes originais.
  ///
  /// Partes não tocadas voltam exatamente como entraram. O ZIP em si pode
  /// diferir (compressão, ordem, timestamps); o que o gate exige é
  /// identidade do CONTEÚDO de cada parte.
  Uint8List export(OfficeDocumentSnapshot snapshot) {
    final archive = ZipArchive();
    final assets = <String, Uint8List>{
      for (final asset in snapshot.resources.assets)
        asset['id'] as String: base64Decode(asset['data'] as String),
    };

    for (final part in snapshot.resources.opaqueParts) {
      final uri = part['uri'] as String;
      final encoding = part['encoding'] as String?;
      if (encoding == 'assetRef') {
        final bytes = assets[part['assetId']];
        if (bytes == null) {
          throw StateError('asset ausente para a parte $uri');
        }
        archive.setFile(uri, bytes);
        continue;
      }
      archive.setFile(uri, utf8.encode(part['data'] as String));
    }
    return archive.encode();
  }

  /// Exporta o `.docx` refletindo as EDIÇÕES da árvore.
  ///
  /// A estratégia é a que preserva: um bloco cuja assinatura não mudou volta
  /// com o XML ORIGINAL, byte a byte — inclusive as propriedades que o nosso
  /// modelo nem representa (bookmarks, proofing, campos, atributos de
  /// fabricante). Só o que o usuário realmente tocou é regenerado.
  ///
  /// Sem isso, salvar um documento de 500 parágrafos depois de corrigir uma
  /// vírgula reescreveria os 500 e destruiria tudo que não modelamos.
  Uint8List exportEdited(
    OfficeDocumentSnapshot snapshot,
    PMNode doc, {
    PageSetupTwips? pageSetup,
    List<PageSetupTwips>? sectionSetups,
    Map<String, PMNode> headers = const {},
    Map<String, PMNode> footers = const {},
    bool? titlePage,
    bool? evenAndOddHeaders,
    OfficeStyleCatalog? styleCatalog,
    Map<int, OfficeSectionRegionEdits> sectionRegions = const {},
  }) {
    // O pacote reconstruído é a base: todas as outras partes vêm dele
    // intocadas. Reabrir é o que devolve os blocos com o XML de origem.
    final signatures = _beginSignatureOperation();
    try {
      var docx = DocxReader.read(export(snapshot),
          expandTocControls: snapshot.sourceMap['expandedTocControls'] == true);
      docx = _applyEditedRegions(docx,
          headers: headers,
          footers: footers,
          titlePage: titlePage,
          evenAndOddHeaders: evenAndOddHeaders);
      return _exportEditedFile(
        docx,
        _anchorsOf(snapshot.sourceMap),
        doc,
        footnoteIds: _footnoteIdsOf(snapshot.sourceMap),
        endnoteIds: _footnoteIdsOf(snapshot.sourceMap, endnote: true),
        commentIds: _commentIdsOf(snapshot.sourceMap),
        semanticTableAnchorHashes:
            _usesSemanticTableAnchorHashes(snapshot.sourceMap),
        pageSetup: pageSetup,
        sectionSetups: sectionSetups,
        styleCatalog: styleCatalog,
        sectionRegions: sectionRegions,
      );
    } finally {
      _endSignatureOperation(signatures);
    }
  }

  /// Fast path for an editor that still has the uploaded DOCX bytes.
  ///
  /// Keeping only the compressed package plus the tiny source map avoids
  /// retaining the snapshot's enormous body/resources JSON next to the live
  /// PM tree. It also skips package reconstruction and a second ZIP decode on
  /// Save. Persisted snapshots continue to use [exportEdited].
  Uint8List exportEditedFromDocx(
    Uint8List sourceBytes,
    Map<String, dynamic> sourceMap,
    PMNode doc, {
    PageSetupTwips? pageSetup,
    List<PageSetupTwips>? sectionSetups,
    Map<String, PMNode> headers = const {},
    Map<String, PMNode> footers = const {},
    bool? titlePage,
    bool? evenAndOddHeaders,
    OfficeStyleCatalog? styleCatalog,
    Map<int, OfficeSectionRegionEdits> sectionRegions = const {},
  }) {
    final signatures = _beginSignatureOperation();
    try {
      var docx = DocxReader.read(sourceBytes,
          expandTocControls: sourceMap['expandedTocControls'] == true);
      docx = _applyEditedRegions(docx,
          headers: headers,
          footers: footers,
          titlePage: titlePage,
          evenAndOddHeaders: evenAndOddHeaders);
      return _exportEditedFile(
        docx,
        _anchorsOf(sourceMap),
        doc,
        footnoteIds: _footnoteIdsOf(sourceMap),
        endnoteIds: _footnoteIdsOf(sourceMap, endnote: true),
        commentIds: _commentIdsOf(sourceMap),
        semanticTableAnchorHashes: _usesSemanticTableAnchorHashes(sourceMap),
        pageSetup: pageSetup,
        sectionSetups: sectionSetups,
        styleCatalog: styleCatalog,
        sectionRegions: sectionRegions,
      );
    } finally {
      _endSignatureOperation(signatures);
    }
  }

  /// Reescreve as PARTES `word/header*.xml`/`footer*.xml` das regiões
  /// editadas na sessão, mantendo as demais byte a byte.
  ///
  /// É o mesmo contrato do corpo, com uma diferença que importa: aqui não há
  /// âncoras por bloco. Uma região é pequena (um cabeçalho de ofício tem
  /// poucos parágrafos) e é editada por inteiro, então a parte é
  /// reserializada inteira — mas SÓ a parte que mudou, e apenas quando a
  /// sessão realmente entregou um documento para ela.
  ///
  /// O invólucro (`<w:hdr …>` com os namespaces do arquivo) é PRESERVADO:
  /// regerá-lo do zero perderia declarações de namespace que o pacote usa em
  /// outros lugares (`mc:Ignorable`, `w14`, `wp14`), e o Word rejeita o
  /// documento inteiro quando um prefixo usado não está declarado.
  DocxFile _applyEditedRegions(
    DocxFile docx, {
    required Map<String, PMNode> headers,
    required Map<String, PMNode> footers,
    bool? titlePage,
    bool? evenAndOddHeaders,
  }) {
    if (headers.isEmpty &&
        footers.isEmpty &&
        titlePage == null &&
        evenAndOddHeaders == null) return docx;
    _activeFile = docx;
    _prepareDrawingExport(docx);
    _generatedListNumIds.clear();
    final base = docx.document.section ?? const WpSectionProperties();
    final section = XmlDocument.parse(
      base.geometryOverridden
          ? DocxWriter.serializeSection(base)
          : base.sourceXml ?? DocxWriter.serializeSection(base),
    ).rootElement;
    var sectionChanged = false;
    for (final group in [
      (docx.headersByType, headers, 'header', 'w:hdr'),
      (docx.footersByType, footers, 'footer', 'w:ftr'),
    ]) {
      sectionChanged = _applyEditedRegionGroup(
            docx,
            group.$1,
            group.$2,
            group.$3,
            group.$4,
            section,
          ) ||
          sectionChanged;
    }
    if (titlePage != null && titlePage != base.titlePage) {
      final existing = section.firstChild('w:titlePg');
      if (existing != null) section.remove(existing);
      if (titlePage) {
        // CT_SectPr: titlePg follows noEndnote and precedes textDirection.
        final following = {
          'w:textDirection',
          'w:bidi',
          'w:rtlGutter',
          'w:docGrid',
          'w:printerSettings',
          'w:sectPrChange'
        };
        final index = section.children.indexWhere(
            (child) => child is XmlElement && following.contains(child.qname));
        section.insert(index < 0 ? section.children.length : index,
            XmlElement('w:titlePg'));
      }
      sectionChanged = true;
    }
    if (evenAndOddHeaders != null &&
        evenAndOddHeaders != docx.settings.evenAndOddHeaders) {
      _writeEvenAndOddHeaders(docx, evenAndOddHeaders);
    }
    if (!sectionChanged) return docx;
    return _editedFile(docx, docx.document.body,
        section: WpSectionProperties.fromXml(section));
  }

  bool _applyEditedRegionGroup(
    DocxFile docx,
    Map<String, WpHeaderFooter> parts,
    Map<String, PMNode> edited,
    String kind,
    String rootTag,
    XmlElement section,
  ) {
    var created = false;
    for (final entry in edited.entries) {
      final type = entry.key;
      if (!const {'default', 'first', 'even'}.contains(type)) {
        throw ArgumentError.value(type, 'type', 'Variante de região inválida');
      }
      final part = parts[type];
      final String partName;
      final String original;
      if (part == null) {
        partName = _createRelatedPart(
            docx, kind, kind == 'header' ? RelType.header : RelType.footer);
        final rel = docx.package.relationshipsFor(docx.mainPartName).items.last;
        final reference = XmlElement('w:${kind}Reference', [
          XmlAttribute('w:type', type),
          XmlAttribute('r:id', rel.id),
          XmlAttribute('xmlns:r',
              'http://schemas.openxmlformats.org/officeDocument/2006/relationships'),
        ]);
        // References precede geometry; headers precede footers.
        final index = section.children.indexWhere((child) =>
            child is XmlElement &&
            child.qname != 'w:headerReference' &&
            (kind == 'header' || child.qname != 'w:footerReference'));
        section.insert(index < 0 ? section.children.length : index, reference);
        original = '<$rootTag '
            'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
            '></$rootTag>';
        created = true;
      } else {
        partName = part.partName;
        original = docx.package.partString(partName) ?? '';
      }
      final open = original.indexOf('<$rootTag');
      final close = original.lastIndexOf('</$rootTag>');
      if (open < 0 || close < 0) {
        throw FormatException('Região inválida: $partName');
      }
      final bodyStart = original.indexOf('>', open);
      final previousPart = _activeWritePart;
      _activeWritePart = partName;
      try {
        final buffer = StringBuffer(original.substring(0, bodyStart + 1));
        buffer.writeAll(DocxWriter.serializeBlockGroups(
            [for (final block in entry.value.children) _nodeToBlock(block)]));
        buffer.write(original.substring(close));
        final xml = kind == 'header'
            ? OfficeDocxWatermarks.retainIn(original, buffer.toString())
            : buffer.toString();
        if (xml != original) docx.package.setPartString(partName, xml);
      } finally {
        _activeWritePart = previousPart;
      }
    }
    return created;
  }

  /// Aplica as edições de cabeçalho/rodapé POR SEÇÃO no pacote.
  ///
  /// Roda por último, sobre os blocos já exportados: a seção `i` é a que
  /// termina no i-ésimo parágrafo com `w:sectPr` (a final mora no `body`).
  /// Uma parte referenciada por mais de uma seção nunca é reescrita no lugar
  /// — a edição de uma seção não pode vazar para outra; ela ganha uma parte
  /// própria.
  DocxFile _applySectionRegionEdits(
    DocxFile docx,
    Map<int, OfficeSectionRegionEdits> edits,
  ) {
    if (edits.values.every((edit) => edit.isEmpty)) return docx;
    _activeFile = docx;
    _prepareDrawingExport(docx);
    final body = List<WpBlock>.of(docx.document.body);
    final breaks = <int>[
      for (var i = 0; i < body.length; i++)
        if (body[i] is WpParagraph &&
            (body[i] as WpParagraph).properties?.sectionBreak != null)
          i,
    ];
    final finalIndex = breaks.length;
    final rels = docx.package.relationshipsFor(docx.mainPartName);
    String? partOf(String relId) {
      final rel = rels.byId(relId);
      return rel == null
          ? null
          : docx.package.resolveTarget(docx.mainPartName, rel.target);
    }

    final usage = <String, int>{};
    void count(WpSectionProperties? section) {
      if (section == null) return;
      for (final ref in [
        ...section.headerReferences,
        ...section.footerReferences
      ]) {
        final part = partOf(ref.relId);
        if (part != null) usage[part] = (usage[part] ?? 0) + 1;
      }
    }

    for (final index in breaks) {
      count((body[index] as WpParagraph).properties!.sectionBreak);
    }
    count(docx.document.section);

    var finalSection = docx.document.section;
    for (final entry in edits.entries) {
      final index = entry.key;
      final edit = entry.value;
      if (edit.isEmpty) continue;
      if (index < 0 || index > finalIndex) {
        throw ArgumentError.value(index, 'section',
            'seção inexistente (o documento tem ${finalIndex + 1})');
      }
      final XmlElement section;
      XmlElement? paragraphRoot;
      XmlElement? paragraphProperties;
      WpParagraph? paragraph;
      if (index == finalIndex) {
        final base = finalSection ?? const WpSectionProperties();
        section = XmlDocument.parse(base.geometryOverridden
                ? DocxWriter.serializeSection(base)
                : base.sourceXml ?? DocxWriter.serializeSection(base))
            .rootElement;
      } else {
        paragraph = body[breaks[index]] as WpParagraph;
        paragraphRoot =
            XmlDocument.parse(DocxWriter.serializeBlock(paragraph)).rootElement;
        paragraphProperties = paragraphRoot.firstChild('w:pPr')!;
        section = paragraphProperties.firstChild('w:sectPr')!;
      }
      for (final (regions, kind, rootTag) in [
        (edit.headers, 'header', 'w:hdr'),
        (edit.footers, 'footer', 'w:ftr'),
      ]) {
        for (final region in regions.entries) {
          _writeSectionRegion(docx, section, kind, rootTag, region.key,
              region.value, usage, partOf);
        }
      }
      if (edit.titlePage != null) _setTitlePage(section, edit.titlePage!);
      if (index == finalIndex) {
        finalSection = WpSectionProperties.fromXml(section);
      } else {
        body[breaks[index]] = WpParagraph(
          properties: WpParagraphProperties.fromXml(paragraphProperties!),
          attributes: paragraph!.attributes,
          inlines: paragraph.inlines,
          tocControl: paragraph.tocControl,
          sourceXml: paragraphRoot!.toXmlString(),
        );
      }
    }
    return _editedFile(docx, body, section: finalSection);
  }

  void _writeSectionRegion(
    DocxFile docx,
    XmlElement section,
    String kind,
    String rootTag,
    String type,
    PMNode? content,
    Map<String, int> usage,
    String? Function(String relId) partOf,
  ) {
    if (!const {'default', 'first', 'even'}.contains(type)) {
      throw ArgumentError.value(type, 'type', 'Variante de região inválida');
    }
    final qname = 'w:${kind}Reference';
    final existing = [
      for (final child in section.childElements)
        if (child.qname == qname && child.getAttribute('w:type') == type) child
    ];
    if (content == null) {
      // Vincular à anterior = a seção deixa de ter referência própria.
      for (final element in existing) {
        section.remove(element);
      }
      return;
    }
    String? partName;
    if (existing.isNotEmpty) {
      final relId = existing.first.getAttribute('r:id');
      final current = relId == null ? null : partOf(relId);
      if (current != null && (usage[current] ?? 0) <= 1) partName = current;
    }
    String original;
    if (partName == null) {
      for (final element in existing) {
        section.remove(element);
      }
      partName = _createRelatedPart(
          docx, kind, kind == 'header' ? RelType.header : RelType.footer);
      final rel = docx.package.relationshipsFor(docx.mainPartName).items.last;
      usage[partName] = 1;
      final reference = XmlElement(qname, [
        XmlAttribute('w:type', type),
        XmlAttribute('r:id', rel.id),
        XmlAttribute('xmlns:r',
            'http://schemas.openxmlformats.org/officeDocument/2006/relationships'),
      ]);
      // CT_SectPr: referências primeiro; cabeçalhos antes dos rodapés.
      final at = section.children.indexWhere((child) =>
          child is XmlElement &&
          child.qname != 'w:headerReference' &&
          (kind == 'header' || child.qname != 'w:footerReference'));
      section.insert(at < 0 ? section.children.length : at, reference);
      original = '<$rootTag '
          'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
          '></$rootTag>';
    } else {
      original = docx.package.partString(partName) ?? '';
    }
    final open = original.indexOf('<$rootTag');
    final close = original.lastIndexOf('</$rootTag>');
    if (open < 0 || close < 0) {
      throw FormatException('Região inválida: $partName');
    }
    final bodyStart = original.indexOf('>', open);
    final previousPart = _activeWritePart;
    _activeWritePart = partName;
    try {
      final buffer = StringBuffer(original.substring(0, bodyStart + 1));
      buffer.writeAll(DocxWriter.serializeBlockGroups(
          [for (final block in content.children) _nodeToBlock(block)]));
      buffer.write(original.substring(close));
      final xml = kind == 'header'
          ? OfficeDocxWatermarks.retainIn(original, buffer.toString())
          : buffer.toString();
      if (xml != original) docx.package.setPartString(partName, xml);
    } finally {
      _activeWritePart = previousPart;
    }
  }

  /// Liga/desliga `w:titlePg` respeitando a ordem do CT_SectPr.
  static void _setTitlePage(XmlElement section, bool enabled) {
    final existing = section.firstChild('w:titlePg');
    if (existing != null) section.remove(existing);
    if (!enabled) return;
    const following = {
      'w:textDirection',
      'w:bidi',
      'w:rtlGutter',
      'w:docGrid',
      'w:printerSettings',
      'w:sectPrChange'
    };
    final index = section.children.indexWhere(
        (child) => child is XmlElement && following.contains(child.qname));
    section.insert(index < 0 ? section.children.length : index,
        XmlElement('w:titlePg'));
  }

  /// Allocate a collision-free sibling part, relationship and content type.
  String _createRelatedPart(DocxFile docx, String kind, String relType) {
    final package = docx.package;
    var number = 1;
    String target;
    String partName;
    do {
      target = '$kind${number++}.xml';
      partName = package.resolveTarget(docx.mainPartName, target);
    } while (package.hasPart(partName));
    final rels = package.relationshipsFor(docx.mainPartName);
    rels.add(Relationship(id: rels.nextId(), type: relType, target: target));
    package.setRelationshipsFor(docx.mainPartName, rels);
    package.contentTypes.setOverride(partName,
        'application/vnd.openxmlformats-officedocument.wordprocessingml.$kind+xml');
    package.setPartString(
        '[Content_Types].xml', package.contentTypes.toXmlString());
    return partName;
  }

  void _writeEvenAndOddHeaders(DocxFile docx, bool enabled) {
    final package = docx.package;
    final rel = package
        .relationshipsFor(docx.mainPartName)
        .firstOfType(RelType.settings);
    final partName = rel == null
        ? _createRelatedPart(docx, 'settings', RelType.settings)
        : package.resolveTarget(docx.mainPartName, rel.target);
    final root = XmlDocument.parse(package.partString(partName) ??
            '<w:settings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"/>')
        .rootElement;
    final existing = root.firstChild('w:evenAndOddHeaders');
    if (existing != null) {
      existing.setAttribute('w:val', enabled ? '1' : '0');
    } else {
      // Insert before the settings that follow evenAndOddHeaders in CT_Settings.
      const preceding = {
        'w:writeProtection',
        'w:view',
        'w:zoom',
        'w:removePersonalInformation',
        'w:removeDateAndTime',
        'w:doNotDisplayPageBoundaries',
        'w:displayBackgroundShape',
        'w:printPostScriptOverText',
        'w:printFractionalCharacterWidth',
        'w:printFormsData',
        'w:embedTrueTypeFonts',
        'w:embedSystemFonts',
        'w:saveSubsetFonts',
        'w:saveFormsData',
        'w:mirrorMargins',
        'w:alignBordersAndEdges',
        'w:bordersDoNotSurroundHeader',
        'w:bordersDoNotSurroundFooter',
        'w:gutterAtTop',
        'w:hideSpellingErrors',
        'w:hideGrammaticalErrors',
        'w:activeWritingStyle',
        'w:proofState',
        'w:formsDesign',
        'w:attachedTemplate',
        'w:linkStyles',
        'w:stylePaneFormatFilter',
        'w:stylePaneSortMethod',
        'w:documentType',
        'w:mailMerge',
        'w:revisionView',
        'w:trackRevisions',
        'w:doNotTrackMoves',
        'w:doNotTrackFormatting',
        'w:documentProtection',
        'w:autoFormatOverride',
        'w:styleLockTheme',
        'w:styleLockQFSet',
        'w:defaultTabStop',
        'w:autoHyphenation',
        'w:consecutiveHyphenLimit',
        'w:hyphenationZone',
        'w:doNotHyphenateCaps',
        'w:showEnvelope',
        'w:summaryLength',
        'w:clickAndTypeStyle',
        'w:defaultTableStyle'
      };
      final index = root.children.indexWhere(
          (child) => child is XmlElement && !preceding.contains(child.qname));
      root.insert(
          index < 0 ? root.children.length : index,
          XmlElement('w:evenAndOddHeaders',
              [XmlAttribute('w:val', enabled ? '1' : '0')]));
    }
    package.setPartString(partName, root.toXmlString());
  }

  /// Fast path cooperativo para o botão Salvar/Exportar do browser.
  Future<Uint8List> exportEditedFromDocxAsync(
    Uint8List sourceBytes,
    Map<String, dynamic> sourceMap,
    PMNode doc, {
    PageSetupTwips? pageSetup,
    List<PageSetupTwips>? sectionSetups,
    Map<String, PMNode> headers = const {},
    Map<String, PMNode> footers = const {},
    bool? titlePage,
    bool? evenAndOddHeaders,
    OfficeStyleCatalog? styleCatalog,
    Map<String, int>? timings,
    Map<int, OfficeSectionRegionEdits> sectionRegions = const {},
  }) async {
    final signatures = _beginSignatureOperation();
    try {
      final readerTimings = <String, int>{};
      final readerWatch = Stopwatch()..start();
      var docx = await DocxReader.readAsync(
        sourceBytes,
        expandTocControls: sourceMap['expandedTocControls'] == true,
        timings: readerTimings,
      );
      readerWatch.stop();
      timings?['readerUs'] = readerWatch.elapsedMicroseconds;
      if (timings != null) {
        for (final entry in readerTimings.entries) {
          timings['reader_${entry.key}'] = entry.value;
        }
      }
      await Future<void>.delayed(Duration.zero);
      docx = _applyEditedRegions(docx,
          headers: headers,
          footers: footers,
          titlePage: titlePage,
          evenAndOddHeaders: evenAndOddHeaders);
      return await _exportEditedFileAsync(
        docx,
        _anchorsOf(sourceMap),
        doc,
        footnoteIds: _footnoteIdsOf(sourceMap),
        endnoteIds: _footnoteIdsOf(sourceMap, endnote: true),
        commentIds: _commentIdsOf(sourceMap),
        semanticTableAnchorHashes: _usesSemanticTableAnchorHashes(sourceMap),
        pageSetup: pageSetup,
        sectionSetups: sectionSetups,
        styleCatalog: styleCatalog,
        timings: timings,
        sectionRegions: sectionRegions,
      );
    } finally {
      signatures.recordTimings(timings);
      _endSignatureOperation(signatures);
    }
  }

  Uint8List _exportEditedFile(
    DocxFile docx,
    Map<String, OfficeSourceAnchor> anchors,
    PMNode doc, {
    required bool semanticTableAnchorHashes,
    PageSetupTwips? pageSetup,
    List<PageSetupTwips>? sectionSetups,
    OfficeStyleCatalog? styleCatalog,
    Map<int, OfficeSectionRegionEdits> sectionRegions = const {},
    Iterable<String> footnoteIds = const [],
    Iterable<String> endnoteIds = const [],
    Iterable<String> commentIds = const [],
  }) {
    _activeFile = docx;
    _prepareDrawingExport(docx);
    _generatedListNumIds.clear();
    doc = _normalizeFootnoteIds(docx, doc);
    doc = _normalizeFootnoteIds(docx, doc, endnote: true);
    _droppedCommentIds = _droppedCommentsOf(doc, commentIds);
    _usedCommentReferenceStyle = false;
    final original = docx.document.body;

    // Reconstrução por ORDINAL. Anexar os blocos opacos no fim seria
    // catastrófico e silencioso: as tabelas migrariam para o final do
    // documento. Eles têm de voltar ENTRE os parágrafos, onde estavam.
    final claimed = {for (final a in anchors.values) a.ordinal};
    final emittedOpaque = <int>{};
    final emittedAnchors = <int>{};
    final blocks = <WpBlock>[];
    var documentChanged = false;
    final sectionBlock = _sectionExporter(doc, sectionSetups,
        onChanged: () => documentChanged = true);
    var lastAnchorOrdinal = -1;

    void emitOpaqueUpTo(int limit) {
      for (var ordinal = 0;
          ordinal < limit && ordinal < original.length;
          ordinal++) {
        if (!claimed.contains(ordinal) && emittedOpaque.add(ordinal)) {
          blocks.add(original[ordinal]);
        }
      }
    }

    for (var i = 0; i < doc.childCount; i++) {
      final node = doc.child(i);
      final nodeId = officeNodeId(node);
      final anchor = nodeId == null ? null : anchors[nodeId];

      if (anchor == null || anchor.ordinal >= original.length) {
        // Nó NOVO: entra exatamente onde a árvore o colocou.
        blocks.add(sectionBlock(node, _nodeToBlock(node)));
        documentChanged = true;
        continue;
      }

      emitOpaqueUpTo(anchor.ordinal);
      if (anchor.ordinal < lastAnchorOrdinal) documentChanged = true;
      lastAnchorOrdinal = anchor.ordinal;
      emittedAnchors.add(anchor.ordinal);
      final semanticTableAnchor =
          semanticTableAnchorHashes && original[anchor.ordinal] is WpTable;
      final unchanged = anchor.rawHash ==
          (semanticTableAnchor
              ? _semanticSignature(node)
              : _nodeSignature(node));
      if (!unchanged) documentChanged = true;
      blocks.add(sectionBlock(node, unchanged
          // Intocado: o XML original volta verbatim, com tudo que o nosso
          // modelo nem representa (bookmarks, proofing, campos, extensões).
          ? original[anchor.ordinal]
          // Editado: `sourceXml: null` faz o writer serializar do modelo.
          : _nodeToBlock(node, base: original[anchor.ordinal])));
    }

    // Cauda: o que sobrou de opaco depois do último nó ancorado. Um bloco
    // cujo ordinal ESTÁ em `claimed` mas cujo nó sumiu da árvore foi
    // apagado pelo usuário e não volta.
    emitOpaqueUpTo(original.length);
    if (anchors.values.any((anchor) =>
        anchor.ordinal < original.length &&
        !emittedAnchors.contains(anchor.ordinal))) {
      documentChanged = true;
    }

    _applyStyleCatalog(docx, styleCatalog);
    if (sectionRegions.isNotEmpty) documentChanged = true;
    return DocxWriter.write(
        _applyFootnotes(
            _applySectionRegionEdits(
                _editedFile(
                  docx,
                  blocks,
                  pageSetup: pageSetup,
                  sectionSetups: sectionSetups,
                ),
                sectionRegions),
            doc,
            importedIds: footnoteIds,
            endnoteIds: endnoteIds,
            commentIds: commentIds),
        invalidateRenderedPageBreaks: documentChanged || pageSetup != null ||
            (sectionSetups != null && (docx.document.section == null ||
             !_sameSectionGeometry(docx.document.section!, sectionSetups.last,
                 preserveExistingAncillary: false))));
  }

  Future<Uint8List> _exportEditedFileAsync(
    DocxFile docx,
    Map<String, OfficeSourceAnchor> anchors,
    PMNode doc, {
    required bool semanticTableAnchorHashes,
    PageSetupTwips? pageSetup,
    List<PageSetupTwips>? sectionSetups,
    OfficeStyleCatalog? styleCatalog,
    Map<String, int>? timings,
    Map<int, OfficeSectionRegionEdits> sectionRegions = const {},
    Iterable<String> footnoteIds = const [],
    Iterable<String> endnoteIds = const [],
    Iterable<String> commentIds = const [],
  }) async {
    _activeFile = docx;
    _prepareDrawingExport(docx);
    _generatedListNumIds.clear();
    doc = _normalizeFootnoteIds(docx, doc);
    doc = _normalizeFootnoteIds(docx, doc, endnote: true);
    _droppedCommentIds = _droppedCommentsOf(doc, commentIds);
    _usedCommentReferenceStyle = false;
    final patchWatch = Stopwatch()..start();
    final clock = _CooperativeImportClock(timings);
    final original = docx.document.body;
    final claimed = {for (final anchor in anchors.values) anchor.ordinal};
    final emittedOpaque = <int>{};
    final emittedAnchors = <int>{};
    final blocks = <WpBlock>[];
    var documentChanged = false;
    final sectionBlock = _sectionExporter(doc, sectionSetups,
        onChanged: () => documentChanged = true);
    var lastAnchorOrdinal = -1;

    void emitOpaqueUpTo(int limit) {
      for (var ordinal = 0;
          ordinal < limit && ordinal < original.length;
          ordinal++) {
        if (!claimed.contains(ordinal) && emittedOpaque.add(ordinal)) {
          blocks.add(original[ordinal]);
        }
      }
    }

    for (var i = 0; i < doc.childCount; i++) {
      if (clock.expired) await clock.yieldNow();
      final node = doc.child(i);
      final nodeId = officeNodeId(node);
      final anchor = nodeId == null ? null : anchors[nodeId];

      if (anchor == null || anchor.ordinal >= original.length) {
        blocks.add(sectionBlock(node, node.type.name == 'table'
            ? await _nodeToTableAsync(node, clock: clock)
            : _nodeToBlock(node)));
        documentChanged = true;
        continue;
      }

      emitOpaqueUpTo(anchor.ordinal);
      if (anchor.ordinal < lastAnchorOrdinal) documentChanged = true;
      lastAnchorOrdinal = anchor.ordinal;
      emittedAnchors.add(anchor.ordinal);
      final largeTable = node.type.name == 'table' && node.childCount >= 64;
      if (largeTable) await clock.yieldNow();
      final semanticTableAnchor =
          semanticTableAnchorHashes && original[anchor.ordinal] is WpTable;
      final signature = largeTable
          ? await _nodeSignatureAsync(
              node,
              ignoreSourceSignature: semanticTableAnchor,
              clock: clock,
            )
          : semanticTableAnchor
              ? _semanticSignature(node)
              : _nodeSignature(node);
      if (clock.expired) await clock.yieldNow();
      if (anchor.rawHash == signature) {
        blocks.add(sectionBlock(node, original[anchor.ordinal]));
        continue;
      }
      documentChanged = true;

      final base = original[anchor.ordinal];
      blocks.add(sectionBlock(node, node.type.name == 'table'
          ? await _nodeToTableAsync(
              node,
              base: base is WpTable ? base : null,
              clock: clock,
            )
          : _nodeToBlock(node, base: base)));
    }

    emitOpaqueUpTo(original.length);
    if (anchors.values.any((anchor) =>
        anchor.ordinal < original.length &&
        !emittedAnchors.contains(anchor.ordinal))) {
      documentChanged = true;
    }
    patchWatch.stop();
    timings?['patchUs'] = patchWatch.elapsedMicroseconds;
    clock.finish();
    _applyStyleCatalog(docx, styleCatalog);
    await Future<void>.delayed(Duration.zero);
    if (sectionRegions.isNotEmpty) documentChanged = true;
    return DocxWriter.writeAsync(
      _applyFootnotes(
          _applySectionRegionEdits(
              _editedFile(docx, blocks,
                  pageSetup: pageSetup, sectionSetups: sectionSetups),
              sectionRegions),
          doc,
          importedIds: footnoteIds,
          endnoteIds: endnoteIds,
          commentIds: commentIds),
      timings: timings,
      invalidateRenderedPageBreaks: documentChanged || pageSetup != null ||
            (sectionSetups != null && (docx.document.section == null ||
             !_sameSectionGeometry(docx.document.section!, sectionSetups.last,
                 preserveExistingAncillary: false))),
    );
  }

  /// Grava no pacote o `styles.xml` com os estilos criados/alterados.
  ///
  /// Só quando houve edição: sem isso, salvar um documento em que ninguém
  /// tocou nos estilos reescreveria a parte e quebraria o contrato de
  /// "partes intactas voltam byte a byte". O patch em si é textual e mora
  /// no catálogo — aqui só decidimos QUANDO aplicá-lo.
  static void _applyStyleCatalog(DocxFile docx, OfficeStyleCatalog? catalog) {
    if (catalog == null || !catalog.hasEdits) return;
    const part = 'word/styles.xml';
    final original = docx.package.partString(part);
    if (original == null) return;
    final patched = catalog.patchStylesXml(original);
    if (patched != original) docx.package.setPartString(part, patched);
  }

  List<Map<String, dynamic>> _sectionsWithWatermarks(DocxFile docx) {
    final inherited = <String, String>{};
    final rels = docx.package.relationshipsFor(docx.mainPartName);
    return [
      for (final section in [
        ..._sectionBreaks,
        if (docx.document.section != null) docx.document.section!,
      ]) (() {
        for (final ref in section.headerReferences) {
          final rel = rels.byId(ref.relId);
          if (rel != null) inherited[ref.type] =
              docx.package.resolveTarget(docx.mainPartName, rel.target);
        }
        final part = inherited['default'];
        final mark = OfficeDocxWatermarks.read(
            part == null ? null : docx.package.partString(part));
        return {..._sectionToJson(section),
          // Variantes com referência PRÓPRIA nesta seção. As ausentes são
          // "vinculadas à anterior" (herança do OOXML).
          'headerTypes': [
            for (final ref in section.headerReferences) ref.type
          ],
          'footerTypes': [
            for (final ref in section.footerReferences) ref.type
          ],
          if (mark != null) 'watermark': mark.toJson()};
      })(),
    ];
  }

  DocxFile _applyPageWatermark(DocxFile docx, OfficePageWatermark? mark) {
    if (mark?.isEmpty ?? false) mark = null;
    final base = docx.document.section ?? const WpSectionProperties();
    final rels = docx.package.relationshipsFor(docx.mainPartName);
    String? partFor(String variant) {
      final ref = base.headerReferences.where((r) => r.type == variant).firstOrNull;
      final rel = ref == null ? null : rels.byId(ref.relId);
      return rel == null ? null : docx.package.resolveTarget(docx.mainPartName, rel.target);
    }
    final defaultPart = partFor('default');
    final current = OfficeDocxWatermarks.read(defaultPart == null
        ? null : docx.package.partString(defaultPart));
    if (current == mark) return docx;
    final section = XmlDocument.parse(DocxWriter.serializeSection(base)).rootElement;
    var created = false;
    for (final variant in const ['default', 'first', 'even']) {
      var part = partFor(variant);
      if (part == null) {
        if (mark == null) continue;
        part = _createRelatedPart(docx, 'header', RelType.header);
        final rel = docx.package.relationshipsFor(docx.mainPartName).items.last;
        section.insert(0, XmlElement('w:headerReference', [
          XmlAttribute('w:type', variant), XmlAttribute('r:id', rel.id),
          XmlAttribute('xmlns:r', 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'),
        ]));
        docx.package.setPartString(part,
            '<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"></w:hdr>');
        created = true;
      }
      final original = docx.package.partString(part)!;
      final edited = OfficeDocxWatermarks.replace(original, mark);
      if (edited != original) docx.package.setPartString(part, edited);
    }
    return created ? _editedFile(docx, docx.document.body,
        section: WpSectionProperties.fromXml(section)) : docx;
  }

  DocxFile _editedFile(
    DocxFile docx,
    List<WpBlock> blocks, {
    PageSetupTwips? pageSetup,
    List<PageSetupTwips>? sectionSetups,
    WpSectionProperties? section,
  }) {
    final finalSetup = sectionSetups?.last ?? pageSetup;
    if (pageSetup != null) docx = _applyPageWatermark(docx, pageSetup.watermark);
    return DocxFile(
      package: docx.package,
      document: WpDocumentModel(
        body: blocks,
        section: _sectionWithPageSetup(
          section ?? docx.document.section,
          finalSetup,
          preserveExistingAncillary: sectionSetups == null,
        ),
      ),
      styles: docx.styles,
      numbering: docx.numbering,
      settings: docx.settings,
      mainPartName: docx.mainPartName,
      documentBodyPrefix: _pageColorPrefix(docx, pageSetup),
      documentBodySuffix: docx.documentBodySuffix,
      headersByType: docx.headersByType,
      footersByType: docx.footersByType,
      fidelityNotes: docx.fidelityNotes,
    );
  }

  // A cor de página pertence a w:document, fora do corpo e do sectPr.
  // Ler somente o envelope evita analisar novamente um corpo de 140 páginas.
  static String? _readPageColor(DocxFile docx) {
    final root = XmlDocument.parse(
        docx.documentBodyPrefix + docx.documentBodySuffix).rootElement;
    final raw = root.firstChild('w:background')?.getAttribute('w:color');
    return raw != null && RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(raw)
        ? '#${raw.toUpperCase()}' : null;
  }

  static String _pageColorPrefix(DocxFile docx, PageSetupTwips? setup) {
    if (setup == null) return docx.documentBodyPrefix;
    final raw = setup.pageColor?.replaceFirst('#', '').toUpperCase();
    if (raw != null && !RegExp(r'^[0-9A-F]{6}$').hasMatch(raw)) {
      throw ArgumentError.value(setup.pageColor, 'pageColor', 'Cor RGB inválida');
    }
    final color = raw == null ? null : '#$raw';
    // Preserva gradientes, atributos de tema e XML verbatim se não mudou.
    if (color == _readPageColor(docx)) return docx.documentBodyPrefix;
    final root = XmlDocument.parse(
        docx.documentBodyPrefix + docx.documentBodySuffix).rootElement;
    final background = root.firstChild('w:background');
    if (background != null) root.remove(background);
    if (raw != null) {
      root.insert(0, XmlElement('w:background', [XmlAttribute('w:color', raw)]));
    }
    final xml = root.toXmlString();
    final body = xml.indexOf('<w:body');
    if (body < 0) throw const FormatException('Documento sem w:body');
    return '${xml.substring(0, body)}<w:body>';
  }

  /// Cabeçalhos/rodapés viram RAÍZES próprias do snapshot, indexadas pela
  /// variante (`default`/`first`/`even`) — não são parte do corpo.
  ///
  /// Manter separado importa: eles repetem em todas as páginas, então
  /// misturá-los ao corpo faria uma posição do documento apontar para N
  /// lugares.
  Map<String, Map<String, dynamic>> _regionsOf(
      Map<String, WpHeaderFooter> byType, OfficeCompatibilityReport report) {
    final result = <String, Map<String, dynamic>>{};
    byType.forEach((variant, region) {
      final blocks = <PMNode>[];
      var ordinal = 0;
      for (final block in region.blocks) {
        if (block is WpParagraph &&
            OfficeDocxWatermarks.isWatermarkOnlyParagraph(block.sourceXml)) {
          ordinal++;
          continue;
        }
        final node = _blockToNode(block, report, '$variant-$ordinal',
            fromPart: region.partName);
        ordinal++;
        if (node != null) blocks.add(node);
      }
      if (blocks.isEmpty) return;
      result[variant] = schema.node('doc', null, Fragment.from(blocks)).toJSON()
          as Map<String, dynamic>;
    });
    return result;
  }

  Future<Map<String, Map<String, dynamic>>> _regionsOfAsync(
    Map<String, WpHeaderFooter> byType,
    OfficeCompatibilityReport report,
    _CooperativeImportClock clock,
  ) async {
    final result = <String, Map<String, dynamic>>{};
    for (final entry in byType.entries) {
      final variant = entry.key;
      final region = entry.value;
      final blocks = <PMNode>[];
      for (var ordinal = 0; ordinal < region.blocks.length; ordinal++) {
        if (clock.expired) await clock.yieldNow();
        final sourceBlock = region.blocks[ordinal];
        if (sourceBlock is WpParagraph &&
            OfficeDocxWatermarks.isWatermarkOnlyParagraph(sourceBlock.sourceXml)) continue;
        final nodeId = '$variant-$ordinal';
        final PMNode? node;
        if (sourceBlock is WpTable) {
          node = await _tableToNodeAsync(
            sourceBlock,
            report,
            nodeId,
            region.partName,
            clock,
          );
        } else {
          node = _blockToNode(
            sourceBlock,
            report,
            nodeId,
            fromPart: region.partName,
          );
        }
        if (node != null) blocks.add(node);
      }
      if (blocks.isEmpty) continue;
      if (clock.expired) await clock.yieldNow();
      result[variant] = schema.node('doc', null, Fragment.from(blocks)).toJSON()
          as Map<String, dynamic>;
      if (clock.expired) await clock.yieldNow();
    }
    return result;
  }

  /// A região `default` do snapshot como árvore, pronta para o composer.
  static PMNode? regionOf(
      Map<String, Map<String, dynamic>> regions, Schema schema) {
    final json = regions['default'] ?? regions.values.firstOrNull;
    return json == null ? null : PMNode.fromJSON(schema, json);
  }

  /// Todas as variantes OOXML de uma região como árvores independentes.
  ///
  /// Não selecionar `values.first` aqui é importante: uma parte `first`
  /// existe no pacote mesmo quando `w:titlePg` está desligado, e nesse caso
  /// ela deve permanecer preservada sem ser projetada na página 1.
  static Map<String, PMNode> regionVariantsOf(
    Map<String, Map<String, dynamic>> regions,
    Schema schema,
  ) =>
      {
        for (final entry in regions.entries)
          entry.key: PMNode.fromJSON(schema, entry.value),
      };

  /// Cabeçalhos/rodapés POR SEÇÃO, com a herança do OOXML.
  ///
  /// Vazio quando o snapshot é anterior a este recurso (sem `headerTypes`
  /// nas seções) — aí vale o modelo global ([regionVariantsOf]). Uma
  /// variante listada em `headerTypes` sem conteúdo no snapshot é um
  /// cabeçalho EXPLICITAMENTE vazio, que interrompe a herança.
  static List<LayoutSectionRegions> sectionRegionsOf(
    OfficeDocumentSnapshot snapshot,
    Schema schema,
  ) {
    final sections = snapshot.resources.sections;
    // Uma seção só: o modelo global já é exato (e é o caminho que a UI
    // sempre usou); o modo por seção só entra quando há o que distinguir.
    if (sections.length < 2 ||
        sections.any((section) => section['headerTypes'] is! List)) {
      return const [];
    }
    final last = sections.length - 1;
    PMNode empty() => schema.node(
        'doc', null, Fragment.from([schema.node('paragraph', null)]));
    Map<String, PMNode> regions(
        Map<String, Map<String, dynamic>> source, Object? types, int index) {
      return {
        for (final type in (types as List).cast<String>())
          type: (() {
            final json = source[index == last ? type : 's$index:$type'];
            return json == null ? empty() : PMNode.fromJSON(schema, json);
          })(),
      };
    }

    return [
      for (var i = 0; i < sections.length; i++)
        LayoutSectionRegions(
          headers: regions(snapshot.headers, sections[i]['headerTypes'], i),
          footers: regions(snapshot.footers, sections[i]['footerTypes'], i),
          titlePage: sections[i]['titlePage'] == true,
        ),
    ];
  }

  /// As variantes do `sectPr` FINAL, sem as chaves `s<i>:…` das seções
  /// intermediárias — o que o modelo global de cabeçalho espera.
  static Map<String, PMNode> finalSectionRegionVariantsOf(
    Map<String, Map<String, dynamic>> regions,
    Schema schema,
  ) =>
      {
        for (final entry in regions.entries)
          if (!entry.key.startsWith('s') || !entry.key.contains(':'))
            entry.key: PMNode.fromJSON(schema, entry.value),
      };

  /// `w:titlePg` da primeira seção, que ativa a variante `first`.
  static bool titlePageOf(OfficeDocumentSnapshot snapshot) =>
      snapshot.resources.sections.firstOrNull?['titlePage'] == true;

  /// `w:settings/w:evenAndOddHeaders`, que ativa a variante `even`.
  static bool evenAndOddHeadersOf(OfficeDocumentSnapshot snapshot) =>
      snapshot.resources.settings['evenAndOddHeaders'] == true;

  /// Geometria da seção, em TWIPS — as unidades canônicas do plano, sem
  /// passar por pixel em lugar nenhum.
  static Map<String, dynamic> _sectionToJson(WpSectionProperties section) => {
        'pageWidthTwips': section.pageWidthTwips,
        'pageHeightTwips': section.pageHeightTwips,
        'orientation': section.orientation,
        'marginTopTwips': section.marginTopTwips,
        'marginRightTwips': section.marginRightTwips,
        'marginBottomTwips': section.marginBottomTwips,
        'marginLeftTwips': section.marginLeftTwips,
        'headerDistanceTwips': section.headerDistanceTwips,
        'footerDistanceTwips': section.footerDistanceTwips,
        'documentGridType': section.documentGridType,
        'documentGridLinePitchTwips': section.documentGridLinePitchTwips,
        'columnCount': section.columnCount,
        'columnSpacingTwips': section.columnSpacingTwips,
        // O chrome da FOLHA (aba Design). Sem isto, uma moldura de página
        // importada sobreviveria no XML preservado e mesmo assim sumiria da
        // tela — o documento pareceria ter perdido a borda.
        'pageBorders': section.pageBorders,
        'titlePage': section.titlePage,
      };

  /// A lista segue os parágrafos que encerram cada seção; a última entrada
  /// pertence ao sectPr final do body. Blocos opacos não deslocam o índice.
  WpBlock Function(PMNode, WpBlock) _sectionExporter(
      PMNode doc, List<PageSetupTwips>? setups, {void Function()? onChanged}) {
    if (setups == null) return (_, block) => block;
    final count = 1 + [for (var i = 0; i < doc.childCount; i++)
      if (_asMap(doc.child(i).attrs['style'])?['sectionBreak'] == true) i].length;
    if (setups.length != count) {
      throw ArgumentError('Configurações de seção: esperado $count, recebido ${setups.length}');
    }
    var index = 0;
    return (node, block) {
      final endsSection = _asMap(node.attrs['style'])?['sectionBreak'] == true;
      final setup = endsSection ? setups[index++] : null;
      if (block is! WpParagraph) return block;
      final old = block.properties?.sectionBreak;
      if (old == null && !endsSection) return block;
      if (old != null && setup != null &&
          _sameSectionGeometry(old, setup, preserveExistingAncillary: false)) {
        return block;
      }
      onChanged?.call();
      final root = XmlDocument.parse(DocxWriter.serializeBlock(block)).rootElement;
      var pPr = root.firstChild('w:pPr');
      if (pPr == null) {
        pPr = XmlElement('w:pPr');
        root.insert(0, pPr);
      }
      final previous = pPr.firstChild('w:sectPr');
      var position = previous == null ? pPr.children.length : pPr.children.indexOf(previous);
      if (previous != null) pPr.children.remove(previous);
      if (setup != null) {
        final base = old ?? WpSectionProperties.fromXml(XmlDocument.parse(
            '<w:sectPr><w:type w:val="nextPage"/></w:sectPr>').rootElement);
        final section = _sectionWithPageSetup(base, setup,
            preserveExistingAncillary: false)!;
        final change = pPr.firstChild('w:pPrChange');
        if (change != null) position = pPr.children.indexOf(change);
        pPr.insert(position, XmlDocument.parse(DocxWriter.serializeSection(section)).rootElement);
      }
      return WpParagraph(properties: WpParagraphProperties.fromXml(pPr),
          attributes: block.attributes, inlines: block.inlines, tocControl: block.tocControl,
          sourceXml: root.toXmlString());
    };
  }

  static bool _sameSectionGeometry(WpSectionProperties source,
      PageSetupTwips setup, {required bool preserveExistingAncillary}) {
    const fallback = PageSetupTwips();
    return setup.widthTwips == (source.pageWidthTwips ?? fallback.widthTwips) &&
        setup.heightTwips == (source.pageHeightTwips ?? fallback.heightTwips) &&
        setup.marginTopTwips == (source.marginTopTwips ?? fallback.marginTopTwips) &&
        setup.marginBottomTwips == (source.marginBottomTwips ?? fallback.marginBottomTwips) &&
        setup.marginLeftTwips == (source.marginLeftTwips ?? fallback.marginLeftTwips) &&
        setup.marginRightTwips == (source.marginRightTwips ?? fallback.marginRightTwips) &&
        (preserveExistingAncillary ||
          (setup.headerDistanceTwips == (source.headerDistanceTwips ?? fallback.headerDistanceTwips) &&
           setup.footerDistanceTwips == (source.footerDistanceTwips ?? fallback.footerDistanceTwips) &&
           setup.documentGridType == source.documentGridType &&
           setup.documentGridLinePitchTwips == source.documentGridLinePitchTwips)) &&
        (setup.columnCount == null ||
          (setup.columnCount == (source.columnCount ?? 1) &&
           setup.columnSpacingTwips == (source.columnSpacingTwips ?? 720))) &&
        _pageBordersOverride(source, setup) == null;
  }

  /// Sobrepõe a geometria editável de uma seção, preservando referências,
  /// propriedades desconhecidas e sua ordem no XML de origem.
  static WpSectionProperties? _sectionWithPageSetup(
    WpSectionProperties? source,
    PageSetupTwips? setup, {
    required bool preserveExistingAncillary,
  }) {
    if (setup == null) return source;
    if (source != null && _sameSectionGeometry(source, setup,
        preserveExistingAncillary: preserveExistingAncillary)) return source;
    final base = source ?? const WpSectionProperties(sourceXml: '<w:sectPr/>');
    return WpSectionProperties(
      pageWidthTwips: setup.widthTwips,
      pageHeightTwips: setup.heightTwips,
      orientation:
          setup.widthTwips > setup.heightTwips ? 'landscape' : 'portrait',
      marginTopTwips: setup.marginTopTwips,
      marginRightTwips: setup.marginRightTwips,
      marginBottomTwips: setup.marginBottomTwips,
      marginLeftTwips: setup.marginLeftTwips,
      headerDistanceTwips: preserveExistingAncillary
          ? base.headerDistanceTwips
          : setup.headerDistanceTwips,
      footerDistanceTwips: preserveExistingAncillary
          ? base.footerDistanceTwips
          : setup.footerDistanceTwips,
      gutterTwips: base.gutterTwips,
      documentGridType: preserveExistingAncillary
          ? base.documentGridType
          : setup.documentGridType,
      documentGridLinePitchTwips: preserveExistingAncillary
          ? base.documentGridLinePitchTwips
          : setup.documentGridLinePitchTwips,
      // Colunas só chegam ao arquivo quando MUDARAM.
      //
      // Gravar sempre o valor do editor parece mais simples e é errado: um
      // chamador que monta a geometria para trocar margens (e não declara
      // colunas) achataria um `w:cols w:num="2"` importado para uma coluna
      // só. É a mesma corrupção silenciosa do B3, e null aqui significa
      // "não mexi", o que faz o writer deixar o `w:cols` de origem intacto —
      // inclusive `w:equalWidth` e os `w:col` que o editor não modela.
      columnCount: setup.columnCount == null ||
              (setup.columnCount == (base.columnCount ?? 1) &&
               setup.columnSpacingTwips == (base.columnSpacingTwips ?? 720))
          ? null
          : setup.columnCount,
      columnSpacingTwips: setup.columnCount == null ||
              (setup.columnCount == (base.columnCount ?? 1) &&
               setup.columnSpacingTwips == (base.columnSpacingTwips ?? 720))
          ? null
          : setup.columnSpacingTwips,
      // A moldura de página só chega ao arquivo quando MUDOU, pela mesma
      // razão de `w:cols`: null aqui significa "não mexi", e o writer deixa
      // o `w:pgBorders` de origem intacto — com a arte, o offset e as
      // arestas parciais que o editor não modela.
      pageBorders: _pageBordersOverride(base, setup),
      titlePage: base.titlePage,
      headerReferences: base.headerReferences,
      footerReferences: base.footerReferences,
      geometryOverridden: true,
      // The writer overlays pgSz and the selected pgMar geometry on this
      // element, retaining every ancillary child/attribute in its original
      // order (notably w:cols in the production corpus).
      sourceXml: base.sourceXml,
    );
  }

  /// A configuração de página do documento IMPORTADO.
  ///
  /// Sem isto o editor pagina tudo em A4 retrato com margens padrão, e um
  /// documento em ofício ou paisagem quebraria nas linhas erradas — na tela
  /// E no PDF, porque os dois consomem o mesmo grafo. O default só entra
  /// quando o DOCX realmente não declara a medida.
  /// TODAS as geometrias do snapshot, na ordem das seções.
  static List<PageSetupTwips> pageSetupsOf(OfficeDocumentSnapshot snapshot) => [
        for (var i = 0; i < snapshot.resources.sections.length; i++)
          _setupAt(snapshot, i)
      ];

  static PageSetupTwips _setupAt(OfficeDocumentSnapshot snapshot, int index) {
    const fallback = PageSetupTwips();
    final section = snapshot.resources.sections[index];
    int value(String key, int byDefault) {
      final raw = section[key];
      return raw is num && raw > 0 ? raw.toInt() : byDefault;
    }

    return PageSetupTwips(
      widthTwips: value('pageWidthTwips', fallback.widthTwips),
      heightTwips: value('pageHeightTwips', fallback.heightTwips),
      marginTopTwips: value('marginTopTwips', fallback.marginTopTwips),
      marginRightTwips: value('marginRightTwips', fallback.marginRightTwips),
      marginBottomTwips: value('marginBottomTwips', fallback.marginBottomTwips),
      marginLeftTwips: value('marginLeftTwips', fallback.marginLeftTwips),
      headerDistanceTwips:
          value('headerDistanceTwips', fallback.headerDistanceTwips),
      footerDistanceTwips:
          value('footerDistanceTwips', fallback.footerDistanceTwips),
      documentGridLinePitchTwips:
          section['documentGridLinePitchTwips'] is num &&
                  (section['documentGridLinePitchTwips'] as num) > 0
              ? (section['documentGridLinePitchTwips'] as num).toInt()
              : null,
      documentGridType: section['documentGridType'] as String?,
      // `w:cols` ausente fica NULL, não 1: é o que permite reexportar sem
      // carimbar um `w:num` que o arquivo não tinha.
      columnCount:
          section['columnCount'] is num && (section['columnCount'] as num) > 0
              ? (section['columnCount'] as num).toInt()
              : null,
      columnSpacingTwips: value('columnSpacingTwips', 720),
      // O chrome da folha (aba Design).
      pageBorders: officePageBordersFromOoxml(section['pageBorders']),
      pageBorderSpacePt: officePageBorderSpaceOf(section['pageBorders']),
      pageColor: snapshot.resources.settings['pageColor'] as String? ??
          section['pageColor'] as String?,
      watermark: OfficePageWatermark.fromJson(section['watermark']),
    );
  }

  /// O `w:pgBorders` a gravar, ou null quando o editor não mexeu na moldura.
  ///
  /// A comparação é contra a moldura que veio do ARQUIVO (reconstruída pelo
  /// mesmo conversor que a levou à tela): se o usuário não tocou nela, a
  /// resposta é null e o `sectPr` de origem segue byte a byte. É a mesma
  /// regra de `w:cols`, e ela existe porque `w:pgBorders` carrega coisas que
  /// o editor não representa — `w:id` de arte decorativa, `w:shadow`,
  /// `w:frame` e o `w:offsetFrom="text"`.
  static Map<String, dynamic>? _pageBordersOverride(
    WpSectionProperties base,
    PageSetupTwips setup,
  ) {
    final fromFile = officePageBordersFromOoxml(base.pageBorders);
    final fromEditor = setup.pageBorders;
    if (_sameBorders(fromFile, fromEditor)) return null;
    final encoded = officePageBordersToOoxml(
      fromEditor,
      spacePt: setup.pageBorderSpacePt,
    );
    // Moldura REMOVIDA: um mapa vazio faz o writer apagar as quatro arestas
    // sem destruir o elemento (e o que mais houver nele).
    return encoded ?? const <String, dynamic>{'offsetFrom': 'page'};
  }

  static bool _sameBorders(BlockBorders? a, BlockBorders? b) {
    bool sameEdge(TableBorder? x, TableBorder? y) {
      if (x == null || !x.isVisible) return y == null || !y.isVisible;
      if (y == null || !y.isVisible) return false;
      return x.style == y.style &&
          x.widthTwips == y.widthTwips &&
          x.color.toLowerCase() == y.color.toLowerCase();
    }

    if (a == null || !a.hasVisibleSide) return b == null || !b.hasVisibleSide;
    if (b == null || !b.hasVisibleSide) return false;
    return sameEdge(a.top, b.top) &&
        sameEdge(a.right, b.right) &&
        sameEdge(a.bottom, b.bottom) &&
        sameEdge(a.left, b.left);
  }

  /// A geometria da PRIMEIRA seção — o atalho para quem só precisa de uma.
  ///
  /// Delega a [_setupAt] em vez de repetir o mapeamento: enquanto as duas
  /// funções listavam campo a campo, toda propriedade nova de página nascia
  /// lida por uma e ignorada pela outra — e a divergência aparecia como
  /// "abriu certo e o PDF saiu diferente".
  static PageSetupTwips pageSetupOf(OfficeDocumentSnapshot snapshot) =>
      snapshot.resources.sections.isEmpty
          ? PageSetupTwips(pageColor: snapshot.resources.settings['pageColor'] as String?)
          : _setupAt(snapshot, 0);

  Map<String, OfficeSourceAnchor> _anchorsOf(Map<String, dynamic> sourceMap) {
    final raw = sourceMap['nodes'];
    if (raw is! List) return const {};
    final result = <String, OfficeSourceAnchor>{};
    for (final entry in raw) {
      final anchor = OfficeSourceAnchor.fromJson(entry as Map<String, dynamic>);
      result[anchor.nodeId] = anchor;
    }
    return result;
  }

  static bool _usesSemanticTableAnchorHashes(Map<String, dynamic> sourceMap) {
    final mode = sourceMap['anchorHashMode'];
    return switch (mode) {
      null || 'full-v1' => false,
      'semantic-tables-v1' => true,
      _ => throw OfficeSnapshotFormatException(
          'anchorHashMode não suportado: $mode',
        ),
    };
  }

  /// O XML da caixa de texto na exportação.
  ///
  /// O caminho normal é o carimbo: devolver o `rawXml` importado intacto
  /// (preservação D1). Mas se o conteúdo da caixa FOI EDITADO (F9), carimbar o
  /// original gravaria no arquivo um texto que não é o que está na tela — o
  /// mesmo problema que os cabeçalhos tinham antes de `_applyEditedRegions`.
  ///
  /// A detecção é por assinatura: `textBoxSourceSignature` é a assinatura do
  /// `textBoxDoc` como ele veio do arquivo. Diferente da atual, o
  /// `w:txbxContent` é regerado a partir dos blocos editados.
  ///
  /// A substituição atinge TODAS as ocorrências de `w:txbxContent` no XML da
  /// caixa: o Word escreve a caixa duas vezes dentro de `mc:AlternateContent`
  /// (DrawingML em `mc:Choice`, VML em `mc:Fallback`), e atualizar só uma
  /// faria o texto mudar ou não conforme o leitor que abrisse o arquivo.
  String _textBoxRawXml(PMNode node, String rawXml) {
    final xml =
        _textBoxRawXmlWithShape(node, _textBoxRawXmlWithWrap(node, rawXml));
    final raw = node.attrs['textBoxDoc'];
    if (raw is! Map) return xml;
    final signature = node.attrs['textBoxSourceSignature'];
    PMNode doc;
    try {
      doc = PMNode.fromJSON(node.type.schema, raw);
    } catch (_) {
      return xml;
    }
    if (signature is String &&
        signature == OfficeDocxCodec.nodeSignature(doc)) {
      return xml;
    }
    final content = StringBuffer();
    content.writeAll(DocxWriter.serializeBlockGroups(
        [for (var i = 0; i < doc.childCount; i++) _nodeToBlock(doc.child(i))]));
    if (!xml.contains('<w:txbxContent')) {
      // Forma importada SEM texto em que o usuário escreveu: o miolo ainda
      // não existe no XML e tem de nascer dentro do `wps:wsp`.
      if (doc.textContent.isEmpty) return xml;
      return _insertTextBoxContent(xml, content.toString());
    }
    return _replaceTextBoxContent(xml, content.toString());
  }

  /// Cria `wps:txbx/w:txbxContent` numa forma que não tinha texto. O
  /// `wps:txbx` vem antes do `wps:bodyPr` pela sequência do `CT_WordprocessingShape`.
  static String _insertTextBoxContent(String xml, String inner) {
    final XmlElement root;
    try {
      root = XmlDocument.parse(xml).rootElement;
    } on XmlParseException {
      return xml;
    }
    final wsp = root.descendantsNamed('wps:wsp').firstOrNull;
    if (wsp == null) return xml;
    final body = wsp.firstChild('wps:bodyPr');
    final index =
        body == null ? wsp.children.length : wsp.children.indexOf(body);
    final marker = 'DQ_TXBX_${xml.hashCode.abs()}';
    wsp.insert(
        index,
        XmlElement('wps:txbx', const [], [
          XmlElement('w:txbxContent', const [], [XmlText(marker)])
        ]));
    for (final cNv in wsp.childrenNamed('wps:cNvSpPr')) {
      cNv.removeAttribute('txBox');
    }
    return root.toXmlString().replaceFirst(marker, inner);
  }

  /// Leva ao XML preservado o que o usuário mudou na FORMA: tamanho,
  /// posição, rotação, espelhamento, preenchimento, contorno, geometria e
  /// alinhamento vertical do texto.
  ///
  /// Nada é tocado quando a geometria atual tem a mesma assinatura da
  /// importação (`shapeSourceSignature`): abrir e salvar devolve o objeto
  /// byte a byte. Quando algo mudou, só os campos diferentes são operados,
  /// na árvore do próprio arquivo — as extensões do produtor (sombras,
  /// 3D, `wp14:sizeRelH`) sobrevivem.
  static String _textBoxRawXmlWithShape(PMNode node, String rawXml) {
    final source = node.attrs['shapeSourceSignature'];
    if (source is! String) return rawXml;
    final current = officeShapeSignature(node.attrs);
    if (source == current) return rawXml;
    Map<String, String> parse(String signature) => {
          for (final part in signature.split(';'))
            if (part.contains('='))
              part.substring(0, part.indexOf('=')):
                  part.substring(part.indexOf('=') + 1),
        };
    final before = parse(source);
    final after = parse(current);
    bool changed(String key) => before[key] != after[key];

    final XmlElement root;
    try {
      root = XmlDocument.parse(rawXml).rootElement;
    } on XmlParseException {
      return rawXml;
    }
    int? twips(String key) {
      final raw = node.attrs[key];
      return raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    }

    String? hex(String key) {
      final raw = node.attrs[key];
      if (raw is! String) return null;
      final value = raw.startsWith('#') ? raw.substring(1) : raw;
      return RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)
          ? value.toUpperCase()
          : null;
    }

    final wsp = root.descendantsNamed('wps:wsp').firstOrNull;
    final spPr = wsp?.firstChild('wps:spPr');
    final xfrm = spPr?.firstChild('a:xfrm');

    if (changed('width') || changed('height')) {
      final cx = '${(twips('width') ?? 0) * officeEmuPerTwip}';
      final cy = '${(twips('height') ?? 0) * officeEmuPerTwip}';
      for (final extent in root.descendantsNamed('wp:extent')) {
        extent.setAttribute('cx', cx);
        extent.setAttribute('cy', cy);
      }
      final ext = xfrm?.firstChild('a:ext');
      ext?.setAttribute('cx', cx);
      ext?.setAttribute('cy', cy);
      for (final shape in [
        ...root.descendantsNamed('v:shape'),
        ...root.descendantsNamed('v:rect'),
        ...root.descendantsNamed('v:oval'),
        ...root.descendantsNamed('v:roundrect'),
      ]) {
        final style = shape.getAttribute('style');
        if (style == null) continue;
        shape.setAttribute(
            'style',
            _setCssPt(_setCssPt(style, 'width', twips('width') ?? 0),
                'height', twips('height') ?? 0));
      }
    }
    for (final (key, qname, css) in [
      ('offsetX', 'wp:positionH', 'margin-left'),
      ('offsetY', 'wp:positionV', 'margin-top'),
    ]) {
      if (!changed(key)) continue;
      final value = twips(key) ?? 0;
      for (final position in root.descendantsNamed(qname)) {
        // Uma âncora ALINHADA (`wp:align`) não tem deslocamento a mudar: o
        // arrasto vira deslocamento absoluto a partir do mesmo referencial.
        final align = position.firstChild('wp:align');
        if (align != null) continue;
        var offset = position.firstChild('wp:posOffset');
        if (offset == null) {
          offset = XmlElement('wp:posOffset');
          position.add(offset);
        }
        offset.children
          ..clear()
          ..add(XmlText('${value * officeEmuPerTwip}'));
      }
      for (final shape in root.descendantsNamed('v:shape')) {
        final style = shape.getAttribute('style');
        if (style != null) {
          shape.setAttribute('style', _setCssPt(style, css, value));
        }
      }
    }
    if (xfrm != null && (changed('rotation') || changed('flipH') || changed('flipV'))) {
      final rotation = node.attrs['rotation'];
      final deg = rotation is num ? rotation.toDouble() : 0.0;
      if (deg == 0) {
        xfrm.removeAttribute('rot');
      } else {
        xfrm.setAttribute('rot', '${((deg % 360) * 60000).round()}');
      }
      for (final flip in const ['flipH', 'flipV']) {
        if (node.attrs[flip] == true) {
          xfrm.setAttribute(flip, '1');
        } else {
          xfrm.removeAttribute(flip);
        }
      }
    }
    if (spPr != null && changed('shape')) {
      final preset = node.attrs['shape'];
      if (preset is String && RegExp(r'^[A-Za-z0-9]+$').hasMatch(preset)) {
        var geometry = spPr.firstChild('a:prstGeom');
        final custom = spPr.firstChild('a:custGeom');
        if (geometry == null) {
          geometry = XmlElement('a:prstGeom', const [], [XmlElement('a:avLst')]);
          final at = custom == null
              ? (xfrm == null ? 0 : spPr.children.indexOf(xfrm) + 1)
              : spPr.children.indexOf(custom);
          if (custom != null) spPr.remove(custom);
          spPr.insert(at, geometry);
        }
        geometry.setAttribute('prst', preset);
        // Os ajustes da geometria antiga não valem para a nova.
        geometry.children
          ..clear()
          ..add(XmlElement('a:avLst'));
      }
    }
    if (spPr != null && changed('background')) {
      const fills = {
        'a:noFill', 'a:solidFill', 'a:gradFill', 'a:pattFill', 'a:blipFill',
        'a:grpFill',
      };
      var at = -1;
      for (final child in spPr.childElements.toList()) {
        if (fills.contains(child.qname)) {
          at = spPr.children.indexOf(child);
          spPr.remove(child);
        }
      }
      if (at < 0) {
        final geometry =
            spPr.firstChild('a:prstGeom') ?? spPr.firstChild('a:custGeom');
        at = geometry == null
            ? (xfrm == null ? 0 : spPr.children.indexOf(xfrm) + 1)
            : spPr.children.indexOf(geometry) + 1;
      }
      final fill = hex('background');
      spPr.insert(
          at,
          fill == null
              ? XmlElement('a:noFill')
              : XmlElement('a:solidFill', const [], [
                  XmlElement('a:srgbClr', [XmlAttribute('val', fill)])
                ]));
      for (final shape in root.descendantsNamed('v:shape')) {
        if (fill == null) {
          shape.setAttribute('filled', 'f');
        } else {
          shape
            ..setAttribute('fillcolor', '#$fill')
            ..removeAttribute('filled');
        }
      }
    }
    if (spPr != null &&
        (changed('borderWidth') ||
            changed('borderColor') ||
            changed('lineDash') ||
            changed('headEnd') ||
            changed('tailEnd'))) {
      var ln = spPr.firstChild('a:ln');
      if (ln == null) {
        ln = XmlElement('a:ln');
        var at = spPr.children.length;
        for (var i = 0; i < spPr.children.length; i++) {
          final child = spPr.children[i];
          if (child is XmlElement &&
              const {
                'a:effectLst', 'a:effectDag', 'a:scene3d', 'a:sp3d',
                'a:extLst',
              }.contains(child.qname)) {
            at = i;
            break;
          }
        }
        spPr.insert(at, ln);
      }
      final width = twips('borderWidth') ?? 0;
      final color = hex('borderColor') ?? '000000';
      for (final child in ln.childElements.toList()) {
        if (const {
          'a:noFill', 'a:solidFill', 'a:gradFill', 'a:pattFill',
          'a:prstDash', 'a:custDash', 'a:headEnd', 'a:tailEnd',
        }.contains(child.qname)) {
          ln.remove(child);
        }
      }
      // Sequência do CT_LineProperties: preenchimento, traço, junção,
      // pontas.
      final head = <XmlNode>[];
      if (width <= 0) {
        ln.removeAttribute('w');
        head.add(XmlElement('a:noFill'));
      } else {
        ln.setAttribute('w', '${width * officeEmuPerTwip}');
        head.add(XmlElement('a:solidFill', const [], [
          XmlElement('a:srgbClr', [XmlAttribute('val', color)])
        ]));
        final dash = node.attrs['lineDash'];
        if (dash is String && dash.isNotEmpty) {
          head.add(XmlElement('a:prstDash', [XmlAttribute('val', dash)]));
        }
      }
      for (var i = head.length - 1; i >= 0; i--) {
        ln.insert(0, head[i]);
      }
      for (final end in const ['headEnd', 'tailEnd']) {
        final type = node.attrs[end];
        if (type is String && type.isNotEmpty && type != 'none') {
          ln.add(XmlElement('a:$end', [XmlAttribute('type', type)]));
        }
      }
      for (final shape in root.descendantsNamed('v:shape')) {
        if (width <= 0) {
          shape.setAttribute('stroked', 'f');
        } else {
          shape
            ..setAttribute('strokecolor', '#$color')
            ..setAttribute('strokeweight', '${width / 20}pt')
            ..removeAttribute('stroked');
        }
      }
    }
    if (changed('verticalAnchor')) {
      final anchor = node.attrs['verticalAnchor'];
      wsp?.firstChild('wps:bodyPr')?.setAttribute(
          'anchor', anchor is String && anchor.isNotEmpty ? anchor : 't');
    }
    return root.toXmlString();
  }

  /// Troca (ou acrescenta) `[property]:NNpt` num `style` VML.
  static String _setCssPt(String style, String property, int twips) {
    final value = '$property:${twips / 20}pt';
    final pattern = RegExp('(^|;)\\s*${RegExp.escape(property)}\\s*:[^;]*');
    if (pattern.hasMatch(style)) {
      return style.replaceFirstMapped(
          pattern, (match) => '${match.group(1)}$value');
    }
    return style.isEmpty ? value : '$style;$value';
  }

  /// Reescreve a DISPOSIÇÃO DO TEXTO no XML preservado da caixa.
  ///
  /// Mesma decisão do `_replaceTextBoxContent`: cirurgia sobre a árvore que
  /// veio do arquivo, nunca reserialização da caixa inteira — a forma, o
  /// preenchimento e as extensões do produtor têm de sobreviver à troca de
  /// um modo de wrap. A reescrita só acontece quando o modo pedido difere do
  /// que está no arquivo, para que abrir e salvar sem tocar no objeto não
  /// mexa num byte.
  static String _textBoxRawXmlWithWrap(PMNode node, String rawXml) {
    final mode = node.attrs['wrapMode'];
    if (mode is! String || mode.isEmpty) return rawXml;
    final XmlElement root;
    try {
      root = XmlDocument.parse(rawXml).rootElement;
    } on XmlParseException {
      return rawXml;
    }
    final side = node.attrs['wrapSide'] is String
        ? node.attrs['wrapSide'] as String
        : null;
    var touched = false;
    for (final anchor in root.descendantsNamed('wp:anchor').toList()) {
      if (_applyWrapToAnchor(anchor, mode, side)) touched = true;
    }
    // Nada mudou no DrawingML: o arquivo já estava no modo pedido e não há
    // razão para mexer num byte do fallback.
    if (!touched) return rawXml;
    // O Word grava a MESMA caixa duas vezes (DrawingML em `mc:Choice`, VML em
    // `mc:Fallback`). O fallback só é lido por consumidores pré-2007, mas
    // deixá-lo divergente faria a caixa mudar de disposição conforme quem
    // abrisse o arquivo.
    for (final wrap in root.descendantsNamed('w10:wrap').toList()) {
      final vmlType = switch (mode) {
        'square' => 'square',
        'tight' => 'tight',
        'through' => 'through',
        'topAndBottom' => 'topAndBottom',
        _ => 'none',
      };
      wrap.setAttribute('type', vmlType);
    }
    return root.toXmlString();
  }

  /// Substitui o elemento de wrap de UMA âncora DrawingML.
  ///
  /// Retorna se algo mudou. `wp:wrapNone` não distingue atrás/na frente: a
  /// ordem de pintura mora em `@behindDoc`, e é por isso que os dois modos
  /// sem exclusão mexem em dois lugares.
  static bool _applyWrapToAnchor(
    XmlElement anchor,
    String mode,
    String? side,
  ) {
    const wrapNames = {
      'wp:wrapSquare',
      'wp:wrapTight',
      'wp:wrapThrough',
      'wp:wrapTopAndBottom',
      'wp:wrapNone',
    };
    final target = switch (mode) {
      'square' => 'wp:wrapSquare',
      'tight' => 'wp:wrapTight',
      'through' => 'wp:wrapThrough',
      'topAndBottom' => 'wp:wrapTopAndBottom',
      _ => 'wp:wrapNone',
    };
    final behind = mode == 'behindText' ? '1' : '0';
    var changed = false;
    if (anchor.getAttribute('behindDoc') != behind) {
      anchor.setAttribute('behindDoc', behind);
      changed = true;
    }

    XmlElement? existing;
    var insertAt = anchor.children.length;
    for (var i = 0; i < anchor.children.length; i++) {
      final child = anchor.children[i];
      if (child is! XmlElement) continue;
      if (wrapNames.contains(child.qname)) {
        existing = child;
        insertAt = i;
        break;
      }
      // Ordem do CT_Anchor: o wrap vem depois de extent/effectExtent e antes
      // de docPr. Sem respeitar a sequência o Word recusa o documento.
      if (const {
        'wp:docPr',
        'wp:cNvGraphicFramePr',
        'a:graphic',
      }.contains(child.qname)) {
        insertAt = i;
        break;
      }
    }
    if (existing != null && existing.qname == target) {
      // Só o lado pode ter mudado.
      if (target == 'wp:wrapSquare' ||
          target == 'wp:wrapTight' ||
          target == 'wp:wrapThrough') {
        final wanted = side ?? existing.getAttribute('wrapText') ?? 'bothSides';
        if (existing.getAttribute('wrapText') != wanted) {
          existing.setAttribute('wrapText', wanted);
          changed = true;
        }
      }
      return changed;
    }

    final replacement = XmlElement(target);
    if (existing != null) {
      // A folga objeto↔texto é do OBJETO, não do modo: preservá-la evita que
      // ir e voltar entre quadrado e comprimido zere o `distL` do autor.
      for (final name in const ['distT', 'distB', 'distL', 'distR']) {
        final value = existing.getAttribute(name);
        if (value != null) replacement.setAttribute(name, value);
      }
      // `wp:wrapTight`/`wp:wrapThrough` exigem `wp:wrapPolygon` pelo schema;
      // o polígono do arquivo é o contorno real do objeto e vale mais que
      // qualquer retângulo que a gente inventasse.
      final polygon = existing.firstChild('wp:wrapPolygon');
      if (polygon != null) replacement.add(polygon);
      anchor.remove(existing);
      if (insertAt > anchor.children.length) insertAt = anchor.children.length;
    }
    if (target == 'wp:wrapSquare' ||
        target == 'wp:wrapTight' ||
        target == 'wp:wrapThrough') {
      replacement.setAttribute('wrapText', side ?? 'bothSides');
    }
    if ((target == 'wp:wrapTight' || target == 'wp:wrapThrough') &&
        replacement.firstChild('wp:wrapPolygon') == null) {
      // Sem polígono herdado, o retângulo completo em coordenadas de forma
      // (0..21600) é o contorno que o próprio Word grava para um retângulo —
      // e é exatamente a aproximação que o compositor usa.
      replacement.add(_rectangleWrapPolygon());
    }
    anchor.insert(insertAt, replacement);
    return true;
  }

  static XmlElement _rectangleWrapPolygon() {
    XmlElement point(String name, int x, int y) => XmlElement(name, [
          XmlAttribute('x', '$x'),
          XmlAttribute('y', '$y'),
        ]);
    return XmlElement('wp:wrapPolygon', [
      XmlAttribute('edited', '0')
    ], [
      point('wp:start', 0, 0),
      point('wp:lineTo', 0, 21600),
      point('wp:lineTo', 21600, 21600),
      point('wp:lineTo', 21600, 0),
      point('wp:lineTo', 0, 0),
    ]);
  }

  /// O XML de uma caixa que NASCEU no editor (F9 — inserir).
  ///
  /// Aqui não há nada a preservar: a forma inteira sai dos atributos do nó,
  /// que é justamente o que faz um redimensionamento pelas alças chegar ao
  /// arquivo — uma caixa nova não tem `wp:extent` velho para ficar mentindo.
  ///
  /// O miolo usa o MESMO serializador de bloco do corpo (`DocxWriter`), então
  /// negrito, alinhamento e listas dentro da caixa saem com a gramática de
  /// parágrafo já testada, e não com uma segunda inventada aqui.
  String _newTextBoxRawXml(PMNode node) {
    int twips(String key, int fallback) {
      final raw = node.attrs[key];
      if (raw is num) return raw.toInt();
      return int.tryParse('$raw') ?? fallback;
    }

    final content = StringBuffer();
    final raw = node.attrs['textBoxDoc'];
    PMNode? doc;
    if (raw is Map) {
      try {
        doc = PMNode.fromJSON(node.type.schema, raw);
      } catch (_) {
        // `textBoxDoc` corrompido não pode impedir a caixa de ser gravada:
        // o fallback de texto plano abaixo ainda preserva o que está na tela.
      }
    }
    if (doc != null && doc.type.name == 'doc' && doc.childCount > 0) {
      content.writeAll(DocxWriter.serializeBlockGroups(
          [for (var i = 0; i < doc.childCount; i++) _nodeToBlock(doc.child(i))]));
    } else {
      for (final line in '${node.attrs['text'] ?? ''}'.split('\n')) {
        content.write(DocxWriter.serializeParagraph(WpParagraph(inlines: [
          if (line.isNotEmpty) WpRun(content: [WpText(line)]),
        ])));
      }
    }

    final shape = node.attrs['shape'];
    final rotation = node.attrs['rotation'];
    final alpha = node.attrs['backgroundAlpha'];
    final hasText = node.attrs['hasText'] != false ||
        (doc != null && doc.textContent.isNotEmpty);
    final generated = officeNewTextBoxXml(
      shape: shape is String && shape.isNotEmpty ? shape : 'rect',
      hasText: hasText,
      name: shape is String && shape != 'rect'
          ? (node.attrs['textWarp'] != null || _hasTextEffect(doc)
              ? 'WordArt'
              : 'Forma')
          : 'Caixa de Texto',
      rotationDeg: rotation is num ? rotation.toDouble() : 0,
      flipH: node.attrs['flipH'] == true,
      flipV: node.attrs['flipV'] == true,
      lineDash: node.attrs['lineDash'] as String?,
      headEnd: node.attrs['headEnd'] as String?,
      tailEnd: node.attrs['tailEnd'] as String?,
      fillAlpha: alpha is num ? alpha.toDouble() : null,
      verticalAnchor: node.attrs['verticalAnchor'] as String?,
      textWarp: node.attrs['textWarp'] as String?,
      autoFit: node.attrs['autoFit'] == true,
      innerXml: content.toString(),
      shapeId: _docPrId++,
      widthTwips: twips('width', officeDefaultTextBoxWidthTwips),
      heightTwips: twips('height', officeDefaultTextBoxHeightTwips),
      insetLeftTwips: twips('insetLeft', officeDefaultTextBoxInsetXTwips),
      insetTopTwips: twips('insetTop', officeDefaultTextBoxInsetYTwips),
      insetRightTwips: twips('insetRight', officeDefaultTextBoxInsetXTwips),
      insetBottomTwips: twips('insetBottom', officeDefaultTextBoxInsetYTwips),
      offsetXTwips: twips('offsetX', 0),
      offsetYTwips: twips('offsetY', 0),
      borderWidthTwips: twips('borderWidth', officeDefaultTextBoxBorderTwips),
      borderColor: node.attrs['borderColor']?.toString(),
      fillColor: node.attrs['background']?.toString(),
    );
    // O modo de disposição escolhido pelo usuário (Layout ▸ Quebra de
    // Texto) vale também para o que nasceu no editor.
    return _textBoxRawXmlWithWrap(node, generated);
  }

  static bool _hasTextEffect(PMNode? doc) {
    if (doc == null) return false;
    var found = false;
    doc.descendants((child, _, __, ___) {
      if (found) return false;
      if (child.marks.any((mark) => mark.type.name == 'textEffect')) {
        found = true;
      }
      return !found;
    });
    return found;
  }

  /// Troca o miolo de cada `<w:txbxContent>…</w:txbxContent>` por [inner].
  ///
  /// A varredura é textual de propósito: reserializar a caixa inteira jogaria
  /// fora tudo que não é conteúdo (a forma, o preenchimento, as extensões do
  /// produtor), que é justamente o que a preservação D1 existe para manter.
  static String _replaceTextBoxContent(String xml, String inner) {
    const openPrefix = '<w:txbxContent';
    const close = '</w:txbxContent>';
    final buffer = StringBuffer();
    var cursor = 0;
    while (true) {
      final open = xml.indexOf(openPrefix, cursor);
      if (open < 0) break;
      final openEnd = xml.indexOf('>', open);
      if (openEnd < 0) break;
      // `<w:txbxContent/>` vazio: não há miolo para trocar, e forçar um
      // fecharia a tag por conta própria.
      if (xml[openEnd - 1] == '/') {
        buffer.write(xml.substring(cursor, openEnd + 1));
        cursor = openEnd + 1;
        continue;
      }
      final end = xml.indexOf(close, openEnd);
      if (end < 0) break;
      buffer
        ..write(xml.substring(cursor, openEnd + 1))
        ..write(inner);
      cursor = end;
    }
    buffer.write(xml.substring(cursor));
    return buffer.toString();
  }

  bool _hasTableTextStyle(PMNode table) {
    final styles = _activeFile?.styles;
    final styleId = _asMap(table.attrs['word'])?['styleId'] as String? ??
        styles?.defaultOf('table')?.id;
    return styles?[styleId]?.type == 'table';
  }

  WpBlock _nodeToBlock(PMNode node, {WpBlock? base, bool preserveTableInheritance = false}) {
    switch (node.type.name) {
      case 'table':
        return _nodeToTable(
          node,
          base: base is WpTable ? base : null,
        );
      case 'opaque':
        final insert = node.attrs['insert'];
        if (insert is Map && insert['officeXml'] is String) {
          return WpPreservedBlock('${insert['qname'] ?? 'w:customXml'}',
              insert['officeXml'] as String);
        }
        return WpParagraph(inlines: [
          WpRun(content: [WpText(node.textContent)])
        ]);
      default:
        return _nodeToParagraph(
          node,
          base: base is WpParagraph ? base : null,
          preserveTableInheritance: preserveTableInheritance,
        );
    }
  }

  // Presentation defaults are also consumed by LayoutComposer when a run
  // has no explicit marks. Materialize only differences from the Word style
  // cascade, so an ordinary text edit does not freeze inherited typography.
  static Map<String, dynamic>? _directTablePresentation(PMNode node) {
    final raw = _asMap(node.attrs['style']);
    final baseline = _asMap(_asMap(node.attrs['word'])?['tableParagraphBaseline']);
    if (raw == null || baseline == null) return raw;
    return {for (final entry in raw.entries)
      if (jsonEncode(entry.value) != jsonEncode(baseline[entry.key])) entry.key: entry.value};
  }

  WpRunProperties? _presentationRunOverrides(PMNode node, {bool preserveTableInheritance = false}) {
    final raw = preserveTableInheritance ? _directTablePresentation(node) : _asMap(node.attrs['style']);
    if (raw == null) return null;
    final styles = _activeFile?.styles;
    final word = _asMap(node.attrs['word']);
    final persisted = preserveTableInheritance
        ? _runPropertiesFromJson(word?['tableBlockRunOverrides']) : null;
    final styleId = word?['styleId'] as String? ??
        (node.type.name == 'heading'
            ? 'Heading${node.attrs['level']}'
            : styles?.defaultOf('paragraph')?.id);
    var inherited = styles?.docDefaultsRun;
    if (styles != null) {
      for (final style in _styleChain(styleId, styles)) {
        final run = style.runProperties;
        if (run != null)
          inherited = inherited == null ? run : inherited.mergedWith(run);
      }
    }
    final family = raw['family'] is String ? raw['family'] as String : null;
    final size =
        raw['sizePt'] is num ? (raw['sizePt'] as num).toDouble() : null;
    final bold = raw['bold'] is bool ? raw['bold'] as bool : null;
    final fontOverride = family != null &&
            family != (inherited?.fontAscii ?? inherited?.fontHAnsi)
        ? family
        : null;
    final sizeOverride = size != null &&
            size.isFinite &&
            size > 0 &&
            (size * 2).round() !=
                (inherited?.sizeHalfPoints ?? _wordDefaultSizeHalfPoints)
        ? (size * 2).round()
        : null;
    final boldOverride =
        bold != null && bold != (inherited?.bold ?? false) ? bold : null;
    if (fontOverride == null && sizeOverride == null && boldOverride == null)
      return persisted;
    final changed = WpRunProperties(
        fontAscii: fontOverride,
        fontHAnsi: fontOverride,
        sizeHalfPoints: sizeOverride,
        bold: boldOverride);
    return persisted == null ? changed : persisted.mergedWith(changed);
  }

  /// Nó textual editado vira parágrafo Word SEM `sourceXml`, para o writer
  /// serializá-lo a partir do modelo. As propriedades Word importadas ficam
  /// em `attrs.word`; assim uma correção de texto não achata numeração,
  /// alinhamento, espaçamento, tabulações ou bordas do parágrafo.
  WpParagraph _nodeToParagraph(PMNode node, {WpParagraph? base, bool preserveTableInheritance = false}) {
    final inlines = <WpInline>[];
    final presentation = _presentationRunOverrides(node, preserveTableInheritance: preserveTableInheritance);
    final baseTextRuns = base?.allRuns
            .where((run) => run.content.any((content) => content is WpText))
            .toList(growable: false) ??
        const <WpRun>[];
    var textRunIndex = 0;
    for (var i = 0; i < node.childCount; i++) {
      final child = node.child(i);
      final text = child.text;
      if (text != null) {
        if (text.isEmpty) continue;
        final baseRun = textRunIndex < baseTextRuns.length
            ? baseTextRuns[textRunIndex]
            : baseTextRuns.length == 1
                ? baseTextRuns.first
                : null;
        textRunIndex++;
        final directProperties = preserveTableInheritance ? _runPropertiesFromMarks(child.marks) : _rawRunPropertiesFromMarks(child.marks);
        final runProperties = presentation == null
            ? directProperties
            : presentation.mergedWith(directProperties ?? const WpRunProperties());
        final run = WpRun(
          properties: _withPreservedRunProperties(
            runProperties,
            baseRun?.properties,
          ),
          // ProseMirror represents an editable tab as a literal U+0009 in
          // its text stream.  In WordprocessingML that character is not
          // text: it is the run-level `<w:tab/>` atom.  Keeping both text
          // and tabs in the same regenerated run also keeps the original
          // marks/hyperlink around every segment.
          content: _runContentFromPmText(text),
        );
        final link =
            child.marks.where((m) => m.type.name == 'link').firstOrNull;
        final href = link?.attrs['href'];
        if (href is String && href.isNotEmpty) {
          inlines.add(href.startsWith('#')
              ? WpHyperlink(anchor: href.substring(1), runs: [run])
              : WpHyperlink(relId: _relIdForUrl(href), runs: [run]));
        } else {
          inlines.add(run);
        }
        continue;
      }
      if (child.type.name == 'image') {
        final drawing = _drawingFromNode(child);
        if (drawing != null) {
          inlines.add(WpRun(content: [drawing]));
        }
        continue;
      }
      if (child.type.name == officeFootnoteNodeName) {
        inlines.add(_footnoteReferenceRun(child));
        continue;
      }
      if (child.type.name == officeCommentNodeName) {
        inlines.add(_commentReferenceRun(child));
        continue;
      }
      if (child.type.name == 'hardBreak') {
        inlines.add(
            WpRun(content: [WpBreak(child.attrs['breakType'] as String?)]));
        continue;
      }
      if (child.type.name == 'textBox') {
        final word = child.attrs['word'];
        // Sem `word` a caixa NASCEU no editor: não há carimbo para devolver, e
        // pular o nó (o que este ramo fazia) apagaria do arquivo uma caixa que
        // está na tela. A forma inteira é gerada a partir dos atributos.
        final rawXml = word is String
            ? _textBoxRawXml(child, word)
            : _newTextBoxRawXml(child);
        inlines.add(WpRun(content: [
          WpTextBox(blocks: const [], rawXml: rawXml),
        ]));
        continue;
      }
      if (child.type.name == 'opaqueInline') {
        final insert = child.attrs['insert'];
        if (insert is Map && insert['officeXml'] is String) {
          final qname = '${insert['qname'] ?? 'w:customXml'}';
          var xml = insert['officeXml'] as String;
          if (insert['runContent'] == true) {
            // Linked images are projected as opaque run content when their
            // bytes are external. The paragraph can still be regenerated
            // after an adjacent text edit, and copied atoms still need a
            // fresh drawing-object ID just like ordinary image nodes.
            if (qname == 'w:drawing') {
              xml = _rewriteDrawingXml(
                    xml,
                    docPrId: _docPrId++,
                  ) ??
                  xml;
            }
            inlines.add(WpRun(
                // O número dentro da nota precisa do estilo da referência
                // (sobrescrito); um run nu sairia como texto normal no Word.
                properties: qname == 'w:footnoteRef'
                    ? _defaultFootnoteMarkProperties
                    : qname == 'w:endnoteRef'
                        ? _defaultEndnoteMarkProperties
                        : qname == 'w:annotationRef'
                            ? _annotationRefProperties()
                            : null,
                content: [WpPreservedRunContent(qname, xml)]));
          } else {
            // Marcadores do intervalo de um comentário apagado saem junto.
            final marker = _droppedCommentIds.isEmpty
                ? null
                : officeCommentMarkerOf(child);
            if (marker != null && _droppedCommentIds.contains(marker.id)) {
              continue;
            }
            inlines.add(WpPreservedInline(qname, xml));
          }
        }
      }
    }
    final level = node.attrs['level'];
    var properties = _paragraphPropertiesFromJson(node.attrs['word']);
    properties = _paragraphPropertiesWithPresentation(
        properties, preserveTableInheritance ? _directTablePresentation(node) : node.attrs['style'], node.attrs['align']);
    properties =
        _withPreservedParagraphProperties(properties, base?.properties);
    if (presentation != null) {
      final json = _paragraphPropertiesToJson(properties) ?? <String, dynamic>{};
      final mark = properties?.markRunProperties;
      json['markRunProperties'] = _runPropertiesToJson(
          mark == null ? presentation : mark.mergedWith(presentation));
      properties = _paragraphPropertiesFromJson(json);
    }
    if (node.type.name == 'listItem') {
      final kind = node.attrs['kind'] == 'ordered' ? 'ordered' : 'bullet';
      final style = _asMap(node.attrs['style']);
      properties = _withParagraphNumbering(
        properties,
        _numberingForList(
          kind,
          properties?.numPr,
          // O formato escolhido na galeria da ribbon viaja no MESMO
          // vocabulário que o `w:lvl` usa; sem passá-lo adiante, um "I." ou
          // um "▪" viraria o "1." genérico ao salvar.
          numFmt: style?['numFmt'],
          lvlText: style?['lvlText'],
          ilvl: _intValue(node.attrs['indent']) ?? 0,
        ),
      );
    }
    if (properties?.styleId == null &&
        node.type.name == 'heading' &&
        level != null) {
      properties =
          _copyParagraphProperties(properties, styleId: 'Heading$level');
    }
    return WpParagraph(
      tocControl: WpTocControl.fromJson(_asMap(node.attrs['word'])?['tocControl']),
      properties: properties,
      attributes:
          _paragraphAttributesFromJson(node.attrs['word']) ?? base?.attributes,
      inlines: inlines,
    );
  }

  static List<WpRunContent> _runContentFromPmText(String text) {
    final content = <WpRunContent>[];
    var textStart = 0;
    for (var index = 0; index < text.length; index++) {
      if (text.codeUnitAt(index) != 0x09) continue;
      if (index > textStart) {
        content.add(WpText(text.substring(textStart, index)));
      }
      content.add(WpTabChar());
      textStart = index + 1;
    }
    if (textStart < text.length) content.add(WpText(text.substring(textStart)));
    return content;
  }

  /// Conserva somente os campos rPr sem UI propria que sao seguros para um
  /// run regenerado. Nenhum conteudo/texto do run de origem e reutilizado.
  static WpRunProperties? _withPreservedRunProperties(
    WpRunProperties? edited,
    WpRunProperties? base,
  ) {
    if (base?.fontEastAsia == null && base?.boldCs == null) return edited;
    final preserved = WpRunProperties(
      fontEastAsia: base?.fontEastAsia,
      boldCs: base?.boldCs,
    );
    return edited == null ? preserved : preserved.mergedWith(edited);
  }

  /// O PM normalmente carrega autoSpaceDN em attrs.word. O fallback da
  /// ancora cobre tambem edicoes que recriam o no e perdem esse mapa.
  static WpParagraphProperties? _withPreservedParagraphProperties(
    WpParagraphProperties? edited,
    WpParagraphProperties? base,
  ) {
    if (edited?.autoSpaceDN != null || base?.autoSpaceDN == null) return edited;
    final json = _paragraphPropertiesToJson(edited) ?? <String, dynamic>{};
    json['autoSpaceDN'] = base!.autoSpaceDN;
    return _paragraphPropertiesFromJson(json);
  }

  WpParagraphProperties _withParagraphNumbering(
    WpParagraphProperties? properties,
    WpNumPr numPr,
  ) {
    final json = _paragraphPropertiesToJson(properties) ?? <String, dynamic>{};
    json['numPr'] = <String, dynamic>{
      'numId': numPr.numId,
      'ilvl': numPr.ilvl,
    };
    return _paragraphPropertiesFromJson(json)!;
  }

  /// O nível [level] de uma chave de lista que pode descrever um valor único
  /// ou um por NÍVEL — a mesma regra de `LayoutComposer._atListLevel`, para
  /// que arquivo e tela concordem sobre qual marcador pertence a qual nível.
  static String? _listSchemeAt(Object? raw, int level) {
    if (raw is String) return raw;
    if (raw is! List || raw.isEmpty) return null;
    final index =
        level < 0 ? 0 : (level >= raw.length ? raw.length - 1 : level);
    final value = raw[index];
    return value is String ? value : null;
  }

  static int _listSchemeLength(Object? raw) => raw is List ? raw.length : 1;

  /// Keeps a valid imported numbering reference when it already represents
  /// the requested format. UI-authored or format-switched lists receive a
  /// small generated definition that is added to the existing numbering part
  /// without rewriting its unknown XML.
  ///
  /// [numFmt] e [lvlText] aceitam String (um nível) ou List (um por nível,
  /// o caso da galeria "Lista de Vários Níveis"). [ilvl] é o nível DESTE
  /// parágrafo: sem ele, um item recuado sairia no nível zero e o Word
  /// desenharia a lista inteira achatada.
  WpNumPr _numberingForList(
    String kind,
    WpNumPr? current, {
    Object? numFmt,
    Object? lvlText,
    int ilvl = 0,
  }) {
    final file = _activeFile;
    if (file == null) {
      throw StateError('lista DOCX exportada sem pacote ativo');
    }
    final bullet = kind == 'bullet';
    final levelCount = [
      _listSchemeLength(numFmt),
      _listSchemeLength(lvlText),
      ilvl + 1,
    ].reduce((a, b) => a > b ? a : b);
    final scheme = [
      for (var level = 0; level < levelCount; level++)
        (
          numFmt:
              _listSchemeAt(numFmt, level) ?? (bullet ? 'bullet' : 'decimal'),
          lvlText: _listSchemeAt(lvlText, level) ?? (bullet ? '•' : '%1.'),
        ),
    ];
    final wanted = scheme[ilvl];

    final currentId = current?.numId;
    if (currentId != null && currentId != 0) {
      final level = file.numbering.levelOf(currentId, current!.ilvl);
      // A definição importada só é preservada quando ela JÁ desenha o mesmo
      // rótulo. Comparar só bullet/ordered devolvia "1." para um parágrafo
      // que a galeria acabou de mudar para "I." — o modelo dizia uma coisa e
      // o arquivo saía com outra.
      if (level != null &&
          level.numFmt == wanted.numFmt &&
          level.lvlText == wanted.lvlText) {
        return current;
      }
    }

    // A chave é o ESQUEMA inteiro: um documento com marcadores "•" e "▪"
    // precisa de duas definições, não de uma que a segunda escolha
    // sobrescreve. Dois itens do mesmo esquema em níveis diferentes, ao
    // contrário, têm de compartilhar o `numId` — senão cada nível vira uma
    // sequência própria.
    final cacheKey =
        scheme.map((level) => '${level.numFmt}|${level.lvlText}').join(' ');
    final cached = _generatedListNumIds[cacheKey];
    if (cached != null) return WpNumPr(numId: cached, ilvl: ilvl);

    var abstractNumId = 0;
    for (final id in file.numbering.abstractNums.keys) {
      if (id >= abstractNumId) abstractNumId = id + 1;
    }
    var numId = 1;
    for (final id in file.numbering.nums.keys) {
      if (id >= numId) numId = id + 1;
    }

    file.numbering.abstractNums[abstractNumId] = WpAbstractNum(
      id: abstractNumId,
      multiLevelType: levelCount > 1 ? 'hybridMultilevel' : 'singleLevel',
      levels: {
        for (var level = 0; level < levelCount; level++)
          level: WpNumberingLevel(
            ilvl: level,
            numFmt: scheme[level].numFmt,
            lvlText: scheme[level].lvlText,
            lvlJc: 'left',
            indent: WpIndent(
                leftTwips: _listLevelIndentTwips * (level + 1),
                hangingTwips: 360),
            runProperties: scheme[level].numFmt == 'bullet'
                ? const WpRunProperties(fontAscii: 'Arial')
                : null,
          ),
      },
    );
    file.numbering.nums[numId] = WpNum(
      numId: numId,
      abstractNumId: abstractNumId,
    );
    _appendNumberingDefinition(
      file,
      abstractNumId: abstractNumId,
      numId: numId,
      levels: scheme,
    );
    _generatedListNumIds[cacheKey] = numId;
    return WpNumPr(numId: numId, ilvl: ilvl);
  }

  /// A escada de recuo de lista gravada no `w:lvl` (o padrão do Word).
  static const int _listLevelIndentTwips = 720;

  void _appendNumberingDefinition(
    DocxFile file, {
    required int abstractNumId,
    required int numId,
    required List<({String numFmt, String lvlText})> levels,
  }) {
    const partName = 'word/numbering.xml';
    const contentType =
        'application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml';
    final package = file.package;
    final buffer =
        StringBuffer('<w:abstractNum w:abstractNumId="$abstractNumId">'
            '<w:multiLevelType w:val="'
            '${levels.length > 1 ? 'hybridMultilevel' : 'singleLevel'}"/>');
    for (var level = 0; level < levels.length; level++) {
      final indent = _listLevelIndentTwips * (level + 1);
      buffer
        ..write('<w:lvl w:ilvl="$level">')
        ..write('<w:start w:val="1"/>')
        ..write('<w:numFmt w:val="'
            '${XmlEscape.attribute(levels[level].numFmt)}"/>')
        ..write('<w:lvlText w:val="'
            '${XmlEscape.attribute(levels[level].lvlText)}"/>')
        ..write('<w:lvlJc w:val="left"/>')
        ..write('<w:pPr><w:tabs><w:tab w:val="num" w:pos="$indent"/>'
            '</w:tabs><w:ind w:left="$indent" w:hanging="360"/></w:pPr>')
        ..write(levels[level].numFmt == 'bullet'
            ? '<w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial"/></w:rPr>'
            : '')
        ..write('</w:lvl>');
    }
    buffer
      ..write('</w:abstractNum>')
      ..write('<w:num w:numId="$numId">')
      ..write('<w:abstractNumId w:val="$abstractNumId"/>')
      ..write('</w:num>');
    final fragment = buffer.toString();

    final source = package.partString(partName);
    if (source == null) {
      package.setPartString(
          partName,
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:numbering xmlns:w="http://schemas.openxmlformats.org/'
          'wordprocessingml/2006/main">$fragment</w:numbering>');
    } else {
      final close = RegExp(r'</w:numbering\s*>').firstMatch(source);
      if (close == null) {
        throw const FormatException(
            'word/numbering.xml sem fechamento w:numbering');
      }
      package.setPartString(
        partName,
        source.replaceRange(close.start, close.start, fragment),
      );
    }

    if (package.contentTypes.typeOf(partName) != contentType) {
      package.contentTypes.setOverride(partName, contentType);
      package.setPartString(
          '[Content_Types].xml', package.contentTypes.toXmlString());
    }
    final relationships = package.relationshipsFor(file.mainPartName);
    if (relationships.firstOfType(RelType.numbering) == null) {
      relationships.add(Relationship(
        id: relationships.nextId(),
        type: RelType.numbering,
        target: 'numbering.xml',
      ));
      package.setRelationshipsFor(file.mainPartName, relationships);
    }
  }

  WpTable _nodeToTable(PMNode node, {WpTable? base}) {
    node = officeTableWithExplicitMerges(node);
    final rows = <WpTableRow>[];
    for (var r = 0; r < node.childCount; r++) {
      final row = node.child(r);
      final rowWord = row.attrs['word'];
      final sourceRowIndex =
          rowWord is Map ? _intValue(rowWord['sourceRowIndex']) : null;
      final baseRow = sourceRowIndex != null &&
              sourceRowIndex >= 0 &&
              sourceRowIndex < (base?.rows.length ?? 0)
          ? base!.rows[sourceRowIndex]
          : null;
      final sourceRowSignature =
          rowWord is Map ? rowWord['sourceSignature'] as String? : null;

      // The TR corpus has a 1,367-row table. Rewriting all of it after one
      // keystroke costs seconds and needlessly risks vendor-specific XML.
      // Reuse every untouched row verbatim and rebuild only the edited row.
      if (baseRow != null &&
          sourceRowSignature != null &&
          sourceRowSignature == _semanticSignature(row)) {
        rows.add(baseRow);
        continue;
      }

      final cells = <WpTableCell>[];
      for (var c = 0; c < row.childCount; c++) {
        final cell = row.child(c);
        final cellWord = cell.attrs['word'];
        final sourceCellIndex =
            cellWord is Map ? _intValue(cellWord['sourceCellIndex']) : null;
        final baseCell = sourceCellIndex != null &&
                sourceCellIndex >= 0 &&
                sourceCellIndex < (baseRow?.cells.length ?? 0)
            ? baseRow!.cells[sourceCellIndex]
            : null;
        final sourceCellSignature =
            cellWord is Map ? cellWord['sourceSignature'] as String? : null;
        if (baseCell != null &&
            sourceCellSignature != null &&
            sourceCellSignature == _semanticSignature(cell)) {
          cells.add(baseCell);
          continue;
        }
        final cellBlocks = <WpBlock>[];
        for (var b = 0; b < cell.childCount; b++) {
          final block = cell.child(b);
          final blockWord = _asMap(block.attrs['word']);
          final sourceBlockIndex = _intValue(blockWord?['sourceBlockIndex']);
          final baseBlock = sourceBlockIndex != null &&
                  sourceBlockIndex >= 0 &&
                  sourceBlockIndex < (baseCell?.blocks.length ?? 0)
              ? baseCell!.blocks[sourceBlockIndex]
              : null;
          final sourceBlockSignature = blockWord?['sourceSignature'];
          if (baseBlock != null &&
              sourceBlockSignature is String &&
              sourceBlockSignature == _semanticSignature(block)) {
            // Uma célula pode conter vários parágrafos (e até tabelas
            // aninhadas). Uma tecla no primeiro bloco não autoriza regravar
            // os demais: bookmarks, rsids e extensões continuam no XML cru.
            cellBlocks.add(baseBlock);
          } else {
            cellBlocks.add(_nodeToBlock(block, base: baseBlock, preserveTableInheritance:
                _hasTableTextStyle(node)));
          }
        }
        cells.add(WpTableCell(
          properties: _tableCellPropertiesFromJson(officeCellWordProperties(cell)),
          blocks: cellBlocks,
        ));
      }
      rows.add(WpTableRow(
        properties: _tableRowPropertiesFromJson(rowWord),
        cells: cells,
      ));
    }
    final rawWidths = node.attrs['colWidths'];
    final widths = rawWidths is List
        ? [
            for (final value in rawWidths)
              if (officeColumnWidthTwips(value) != null) officeColumnWidthTwips(value)!
          ]
        : const <int>[];
    return WpTable(
      properties: _tablePropertiesFromJson(node.attrs['word']),
      gridColumnsTwips: widths,
      rows: rows,
      childOrder: _tableChildOrderFromJson(node.attrs['word']),
    );
  }

  Future<WpTable> _nodeToTableAsync(
    PMNode node, {
    WpTable? base,
    required _CooperativeImportClock clock,
  }) async {
    node = officeTableWithExplicitMerges(node);
    final rows = <WpTableRow>[];
    for (var r = 0; r < node.childCount; r++) {
      if (clock.expired) await clock.yieldNow();
      final row = node.child(r);
      final rowWord = row.attrs['word'];
      final sourceRowIndex =
          rowWord is Map ? _intValue(rowWord['sourceRowIndex']) : null;
      final baseRow = sourceRowIndex != null &&
              sourceRowIndex >= 0 &&
              sourceRowIndex < (base?.rows.length ?? 0)
          ? base!.rows[sourceRowIndex]
          : null;
      final sourceRowSignature =
          rowWord is Map ? rowWord['sourceSignature'] as String? : null;
      final rowSignature =
          sourceRowSignature == null ? null : _semanticSignature(row);
      if (clock.expired) await clock.yieldNow();
      if (baseRow != null &&
          sourceRowSignature != null &&
          sourceRowSignature == rowSignature) {
        rows.add(baseRow);
        continue;
      }

      final cells = <WpTableCell>[];
      for (var c = 0; c < row.childCount; c++) {
        if (clock.expired) await clock.yieldNow();
        final cell = row.child(c);
        final cellWord = cell.attrs['word'];
        final sourceCellIndex =
            cellWord is Map ? _intValue(cellWord['sourceCellIndex']) : null;
        final baseCell = sourceCellIndex != null &&
                sourceCellIndex >= 0 &&
                sourceCellIndex < (baseRow?.cells.length ?? 0)
            ? baseRow!.cells[sourceCellIndex]
            : null;
        final sourceCellSignature =
            cellWord is Map ? cellWord['sourceSignature'] as String? : null;
        final cellSignature =
            sourceCellSignature == null ? null : _semanticSignature(cell);
        if (clock.expired) await clock.yieldNow();
        if (baseCell != null &&
            sourceCellSignature != null &&
            sourceCellSignature == cellSignature) {
          cells.add(baseCell);
          continue;
        }

        final cellBlocks = <WpBlock>[];
        for (var b = 0; b < cell.childCount; b++) {
          if (clock.expired) await clock.yieldNow();
          final block = cell.child(b);
          final blockWord = _asMap(block.attrs['word']);
          final sourceBlockIndex = _intValue(blockWord?['sourceBlockIndex']);
          final baseBlock = sourceBlockIndex != null &&
                  sourceBlockIndex >= 0 &&
                  sourceBlockIndex < (baseCell?.blocks.length ?? 0)
              ? baseCell!.blocks[sourceBlockIndex]
              : null;
          final sourceBlockSignature = blockWord?['sourceSignature'];
          if (baseBlock != null &&
              sourceBlockSignature is String &&
              sourceBlockSignature == _semanticSignature(block)) {
            cellBlocks.add(baseBlock);
          } else if (block.type.name == 'table') {
            cellBlocks.add(await _nodeToTableAsync(
              block,
              base: baseBlock is WpTable ? baseBlock : null,
              clock: clock,
            ));
          } else {
            cellBlocks.add(_nodeToBlock(block, base: baseBlock, preserveTableInheritance:
                _hasTableTextStyle(node)));
          }
        }
        cells.add(WpTableCell(
          properties: _tableCellPropertiesFromJson(officeCellWordProperties(cell)),
          blocks: cellBlocks,
        ));
      }
      rows.add(WpTableRow(
        properties: _tableRowPropertiesFromJson(rowWord),
        cells: cells,
      ));
    }
    final rawWidths = node.attrs['colWidths'];
    final widths = rawWidths is List
        ? [
            for (final value in rawWidths)
              if (officeColumnWidthTwips(value) != null) officeColumnWidthTwips(value)!
          ]
        : const <int>[];
    return WpTable(
      properties: _tablePropertiesFromJson(node.attrs['word']),
      gridColumnsTwips: widths,
      rows: rows,
      childOrder: _tableChildOrderFromJson(node.attrs['word']),
    );
  }

  WpRunProperties? _runPropertiesFromMarks(List<Mark> marks) {
    final current = _rawRunPropertiesFromMarks(marks);
    for (final mark in marks) {
      final attrs = mark.type.name == 'opaqueAttrs' ? _asMap(mark.attrs['attrs']) : null;
      final baseline = _asMap(attrs?['tableRunBaseline']);
      if (baseline == null) continue;
      final source = _asMap(attrs?['tableRunSource']) ?? <String, dynamic>{};
      final raw = _runPropertiesToJson(current) ?? <String, dynamic>{};
      final direct = <String, dynamic>{...source};
      for (final key in {...raw.keys, ...baseline.keys}) {
        if (jsonEncode(raw[key]) == jsonEncode(baseline[key])) continue;
        direct[key] = raw[key];
        // Removing a visible inherited flag means explicitly turning it off.
        if (raw[key] == null && baseline[key] != null) {
          direct[key] = switch (key) {
            'bold' || 'italic' || 'strike' || 'caps' || 'smallCaps' => false,
            'underline' || 'highlight' => 'none',
            'color' => 'auto',
            'vertAlign' => 'baseline',
            'shading' => {'val': 'clear', 'fill': 'auto'},
            _ => null,
          };
        }
      }
      return _runPropertiesFromJson(direct);
    }
    return current;
  }

  WpRunProperties? _rawRunPropertiesFromMarks(List<Mark> marks) {
    bool? bold, italic, strike;
    String? underline, font, color, highlight, vertAlign;
    String? styleId, fontEastAsia;
    bool? caps, smallCaps, boldCs;
    int? sizeHalfPoints, spacingTwips;
    String? textEffectsXml;
    WpShading? shading;
    for (final mark in marks) {
      switch (mark.type.name) {
        case 'bold':
          bold = true;
        case 'italic':
          italic = true;
        case 'strike':
          strike = true;
        case 'underline':
          underline = 'single';
        case 'font':
          font = '${mark.attrs['value']}';
        case 'size':
          final raw = '${mark.attrs['value']}'.trim();
          final match = RegExp(r'^([\d.]+)(pt|px)?$').firstMatch(raw);
          final value = match == null ? null : double.tryParse(match.group(1)!);
          if (value != null) {
            final pt = match!.group(2) == 'px' ? value * .75 : value;
            sizeHalfPoints = (pt * 2).round();
          }
        case 'letterSpacing':
          spacingTwips = _intValue(mark.attrs['twips']);
        case 'textEffect':
          final value = mark.attrs['value'];
          if (value is Map && value['xml'] is String) {
            textEffectsXml = value['xml'] as String;
          }
        case 'color':
          color = _hex('${mark.attrs['value']}');
        case 'background':
          final fill = _hex('${mark.attrs['value']}');
          if (fill != null) {
            shading = WpShading(val: 'clear', color: 'auto', fill: fill);
          }
        case 'script':
          vertAlign = switch ('${mark.attrs['value']}') {
            'super' => 'superscript',
            'sub' => 'subscript',
            final value => value,
          };
        case 'opaqueAttrs':
          final attrs = mark.attrs['attrs'];
          if (attrs is Map && attrs['wordHighlight'] is String) {
            highlight = attrs['wordHighlight'] as String;
          }
          if (attrs is Map) {
            if (attrs['wordBold'] is bool) bold ??= attrs['wordBold'] as bool;
            if (attrs['wordItalic'] is bool) italic ??= attrs['wordItalic'] as bool;
            if (attrs['wordStrike'] is bool) strike ??= attrs['wordStrike'] as bool;
            if (underline == null && attrs['wordUnderline'] == false) underline = 'none';
            styleId = attrs['wordStyleId'] as String?;
            caps = attrs['wordCaps'] as bool?;
            smallCaps = attrs['wordSmallCaps'] as bool?;
            fontEastAsia = attrs['wordFontEastAsia'] as String?;
            boldCs = attrs['wordBoldCs'] as bool?;
          }
      }
    }
    // Imported Word highlight is mirrored by the editable background mark.
    // If that mark was changed or removed, stale preservation metadata must
    // not restore the old color (including an inherited highlight).
    final originalHighlight = _highlightColor(highlight);
    if (originalHighlight != null &&
        shading?.fill?.toLowerCase() != originalHighlight.toLowerCase()) {
      highlight = 'none';
    }
    if (bold == null &&
        italic == null &&
        strike == null &&
        underline == null &&
        font == null &&
        color == null &&
        highlight == null &&
        vertAlign == null &&
        styleId == null &&
        fontEastAsia == null &&
        caps == null &&
        smallCaps == null &&
        boldCs == null &&
        sizeHalfPoints == null &&
        spacingTwips == null &&
        textEffectsXml == null &&
        shading == null) {
      return null;
    }
    return WpRunProperties(
      styleId: styleId,
      fontAscii: font,
      fontHAnsi: font,
      fontEastAsia: fontEastAsia,
      bold: bold,
      boldCs: boldCs,
      italic: italic,
      strike: strike,
      caps: caps,
      smallCaps: smallCaps,
      underline: underline,
      sizeHalfPoints: sizeHalfPoints,
      color: color,
      highlight: highlight,
      shading: shading,
      vertAlign: vertAlign,
      spacingTwips: spacingTwips,
      textEffectsXml: textEffectsXml,
    );
  }

  String _relIdForUrl(String url) {
    final file = _activeFile;
    if (file == null) return '';
    final rels = file.package.relationshipsFor(_writePartOf(file));
    for (final rel in rels.items) {
      if (rel.isExternal && rel.target == url) return rel.id;
    }
    final id = rels.nextId();
    rels.add(Relationship(
      id: id,
      type: RelType.hyperlink,
      target: url,
      isExternal: true,
    ));
    file.package.setRelationshipsFor(_writePartOf(file), rels);
    return id;
  }

  WpDrawing? _drawingFromNode(PMNode node) {
    final file = _activeFile;
    if (file == null) return null;
    final image = _imageDataFromSource(node.attrs['src']);
    final extra = node.attrs['extra'];
    final rawXml = extra is Map && extra['wordDrawing'] is String
        ? extra['wordDrawing'] as String
        : null;
    final rawEmbedRelId = rawXml == null ? null : _drawingEmbedRelId(rawXml);
    final rawLinkRelId = rawXml == null ? null : _drawingLinkRelId(rawXml);
    final widthTwips = _imageDimensionTwips(node.attrs['width']);
    final heightTwips = _imageDimensionTwips(node.attrs['height']);

    // A linked image has no bytes to materialize. It remains valid only while
    // the active part still owns its exact external image relationship.
    if (rawEmbedRelId == null && rawLinkRelId != null && image == null) {
      if (!_hasExternalImageRelationship(file, rawLinkRelId)) return null;
      final id = _docPrId++;
      final rewritten = _rewriteDrawingXml(
        rawXml!,
        linkRelId: rawLinkRelId,
        docPrId: id,
        widthTwips: widthTwips,
        heightTwips: heightTwips,
      );
      if (rewritten == null) return null;
      return WpDrawing(
        embedRelId: rawLinkRelId,
        widthEmu: widthTwips == null ? null : widthTwips * 635.0,
        heightEmu: heightTwips == null ? null : heightTwips * 635.0,
        isInline: extra is Map && extra['wordDrawingInline'] != false,
        rawXml: rewritten,
      );
    }

    if (image == null) return null;

    // Pasted DOCX drawings routinely collide on names such as rId2. The
    // data URI is the source of truth; raw XML is reusable only when target,
    // relationship type, MIME and SHA-256 all agree with it.
    final relId = rawEmbedRelId != null &&
            _embeddedImageMatches(file, rawEmbedRelId, image)
        ? rawEmbedRelId
        : _ensureEmbeddedImage(file, image);
    final id = _docPrId++;

    if (rawXml != null && rawEmbedRelId != null) {
      final rewritten = _rewriteDrawingXml(
        rawXml,
        embedRelId: relId,
        docPrId: id,
        widthTwips: widthTwips,
        heightTwips: heightTwips,
      );
      if (rewritten != null) {
        return WpDrawing(
          embedRelId: relId,
          widthEmu: widthTwips == null ? null : widthTwips * 635.0,
          heightEmu: heightTwips == null ? null : heightTwips * 635.0,
          isInline: extra is Map && extra['wordDrawingInline'] != false,
          rawXml: rewritten,
        );
      }
    }

    final generatedWidthTwips = widthTwips ?? 1440;
    final generatedHeightTwips = heightTwips ?? generatedWidthTwips;
    final cx = generatedWidthTwips * 635;
    final cy = generatedHeightTwips * 635;
    return WpDrawing(
      embedRelId: relId,
      widthEmu: cx.toDouble(),
      heightEmu: cy.toDouble(),
      isInline: true,
      rawXml: _newDrawingXml(relId, id, cx, cy),
    );
  }

  static String? _drawingEmbedRelId(String xml) =>
      RegExp(r'\br:embed="([^"]+)"').firstMatch(xml)?.group(1);

  static String? _drawingLinkRelId(String xml) =>
      RegExp(r'\br:link="([^"]+)"').firstMatch(xml)?.group(1);

  static _DocxImageData? _imageDataFromSource(dynamic value) {
    if (value is! String) return null;
    final match = RegExp(
      r'^data:(image/[a-zA-Z0-9.+-]+);base64,(.*)$',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(value);
    if (match == null) {
      if (value.toLowerCase().startsWith('data:image/')) {
        throw const FormatException(
            'Imagem data URI precisa usar codificação base64 válida.');
      }
      return null;
    }

    final bytes = base64Decode(match.group(2)!.replaceAll(RegExp(r'\s'), ''));
    final mimeType = _normalizeImageMime(match.group(1)!);
    return _DocxImageData(
      bytes: bytes,
      mimeType: mimeType,
      digest: sha256Hex(bytes),
      extension: _imageExtension(mimeType),
    );
  }

  static String _normalizeImageMime(String value) =>
      switch (value.trim().toLowerCase()) {
        'image/jpg' || 'image/pjpeg' => 'image/jpeg',
        'image/x-png' => 'image/png',
        'image/x-ms-bmp' => 'image/bmp',
        'image/tif' => 'image/tiff',
        String normalized => normalized,
      };

  static String? _imageExtension(String mimeType) => switch (mimeType) {
        'image/png' => 'png',
        'image/jpeg' => 'jpeg',
        'image/gif' => 'gif',
        'image/svg+xml' => 'svg',
        'image/webp' => 'webp',
        'image/bmp' => 'bmp',
        'image/tiff' => 'tiff',
        'image/x-emf' => 'emf',
        'image/x-wmf' => 'wmf',
        _ => null,
      };

  bool _embeddedImageMatches(
      DocxFile file, String relId, _DocxImageData image) {
    final rel = file.package.relationshipsFor(_writePartOf(file)).byId(relId);
    if (rel == null || rel.isExternal || rel.type != RelType.image) {
      return false;
    }
    final partName = file.package.resolveTarget(_writePartOf(file), rel.target);
    final bytes = file.package.partBytes(partName);
    final contentType = file.package.contentTypeOf(partName);
    return bytes != null &&
        contentType != null &&
        _normalizeImageMime(contentType) == image.mimeType &&
        sha256Hex(bytes) == image.digest;
  }

  String _ensureEmbeddedImage(DocxFile file, _DocxImageData image) {
    final extension = image.extension;
    if (extension == null) {
      throw UnsupportedError(
          'MIME de imagem não suportado para DOCX: ${image.mimeType}');
    }

    final mainSlash = _writePartOf(file).lastIndexOf('/');
    final mainDirectory =
        mainSlash < 0 ? '' : _writePartOf(file).substring(0, mainSlash + 1);
    final fileName = 'dq-${image.digest}.$extension';
    final partName = '${mainDirectory}media/$fileName';
    final target = 'media/$fileName';
    final existingBytes = file.package.partBytes(partName);
    if (existingBytes == null) {
      file.package.setPart(partName, image.bytes);
    } else if (sha256Hex(existingBytes) != image.digest) {
      throw StateError('Colisão SHA-256 na parte de imagem $partName');
    }

    var contentTypesChanged = false;
    final actualType = file.package.contentTypeOf(partName);
    if (actualType == null) {
      file.package.contentTypes.setDefault(extension, image.mimeType);
      contentTypesChanged = true;
    } else if (_normalizeImageMime(actualType) != image.mimeType) {
      // Do not replace a package-wide default used by pre-existing parts.
      // A precise override changes only the newly materialized hashed part.
      file.package.contentTypes.setOverride(partName, image.mimeType);
      contentTypesChanged = true;
    }
    if (contentTypesChanged) {
      file.package.setPartString(
          '[Content_Types].xml', file.package.contentTypes.toXmlString());
    }

    final rels = file.package.relationshipsFor(_writePartOf(file));
    for (final rel in rels.items) {
      if (!rel.isExternal &&
          rel.type == RelType.image &&
          file.package.resolveTarget(_writePartOf(file), rel.target) ==
              partName) {
        return rel.id;
      }
    }
    final relId = rels.nextId();
    rels.add(Relationship(id: relId, type: RelType.image, target: target));
    file.package.setRelationshipsFor(_writePartOf(file), rels);
    return relId;
  }

  bool _hasExternalImageRelationship(DocxFile file, String relId) {
    final rel = file.package.relationshipsFor(_writePartOf(file)).byId(relId);
    return rel != null && rel.isExternal && rel.type == RelType.image;
  }

  static int? _imageDimensionTwips(dynamic value) {
    final parsed = switch (value) {
      num number => number.round(),
      String text => num.tryParse(text)?.round(),
      _ => null,
    };
    return parsed != null && parsed > 0 ? parsed : null;
  }

  static String? _rewriteDrawingXml(
    String xml, {
    String? embedRelId,
    String? linkRelId,
    required int docPrId,
    int? widthTwips,
    int? heightTwips,
  }) {
    final XmlElement root;
    try {
      root = XmlDocument.parse(xml).rootElement;
    } on XmlParseException {
      return null;
    }

    final blip = root.descendantsNamed('a:blip').firstOrNull;
    if (embedRelId != null) {
      if (blip == null) return null;
      blip.setAttribute('r:embed', embedRelId);
    }
    if (linkRelId != null) {
      if (blip == null) return null;
      blip.setAttribute('r:link', linkRelId);
    }

    final container = root.firstChild('wp:inline') ??
        root.firstChild('wp:anchor') ??
        root.descendantsNamed('wp:inline').firstOrNull ??
        root.descendantsNamed('wp:anchor').firstOrNull;
    var docPr = root.descendantsNamed('wp:docPr').firstOrNull;
    if (docPr == null && container != null) {
      docPr = XmlElement('wp:docPr', [
        XmlAttribute('id', '$docPrId'),
        XmlAttribute('name', 'Imagem $docPrId'),
      ]);
      var insertion = container.children.length;
      for (var i = 0; i < container.children.length; i++) {
        final child = container.children[i];
        if (child is XmlElement &&
            const {'wp:cNvGraphicFramePr', 'a:graphic'}.contains(child.qname)) {
          insertion = i;
          break;
        }
      }
      container.insert(insertion, docPr);
    }
    docPr?.setAttribute('id', '$docPrId');
    root
        .descendantsNamed('pic:cNvPr')
        .firstOrNull
        ?.setAttribute('id', '$docPrId');

    final extent = container?.firstChild('wp:extent');
    if (widthTwips != null) extent?.setAttribute('cx', '${widthTwips * 635}');
    if (heightTwips != null) {
      extent?.setAttribute('cy', '${heightTwips * 635}');
    }
    final pictureExtent = root
        .descendantsNamed('pic:spPr')
        .firstOrNull
        ?.firstChild('a:xfrm')
        ?.firstChild('a:ext');
    if (widthTwips != null) {
      pictureExtent?.setAttribute('cx', '${widthTwips * 635}');
    }
    if (heightTwips != null) {
      pictureExtent?.setAttribute('cy', '${heightTwips * 635}');
    }

    return root.toXmlString();
  }

  static String _newDrawingXml(String relId, int id, int cx, int cy) =>
      '<w:drawing>'
      '<wp:inline xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
      'distT="0" distB="0" distL="0" distR="0">'
      '<wp:extent cx="$cx" cy="$cy"/>'
      '<wp:docPr id="$id" name="Imagem $id"/>'
      '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<pic:nvPicPr><pic:cNvPr id="$id" name="Imagem $id"/><pic:cNvPicPr/></pic:nvPicPr>'
      '<pic:blipFill><a:blip r:embed="$relId"/>'
      '<a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
      '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
      '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing>';

  static String? _hex(String value) {
    final normalized = value.trim().replaceFirst('#', '');
    return RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(normalized)
        ? normalized.toUpperCase()
        : null;
  }

  static int? _intValue(dynamic value) => switch (value) {
        int number => number,
        num number => number.toInt(),
        _ => int.tryParse('$value'),
      };

  static Map<String, dynamic>? _asMap(dynamic value) =>
      value is Map ? value.cast<String, dynamic>() : null;

  static Map<String, dynamic>? _widthToJson(WpTableWidth? value) =>
      value == null ? null : {'value': value.value, 'type': value.type};

  static WpTableWidth? _widthFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    return WpTableWidth(
      value: (map['value'] as num?)?.toInt(),
      type: map['type'] as String?,
    );
  }

  static Map<String, dynamic>? _cellMarginsToJson(WpCellMargins? value) =>
      value == null
          ? null
          : {
              'top': _widthToJson(value.top),
              'left': _widthToJson(value.left),
              'bottom': _widthToJson(value.bottom),
              'right': _widthToJson(value.right),
            };

  static WpCellMargins? _cellMarginsFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    return WpCellMargins(
      top: _widthFromJson(map['top']),
      left: _widthFromJson(map['left']),
      bottom: _widthFromJson(map['bottom']),
      right: _widthFromJson(map['right']),
    );
  }

  static Map<String, dynamic>? _shadingToJson(WpShading? value) => value == null
      ? null
      : {'val': value.val, 'color': value.color, 'fill': value.fill};

  static WpShading? _shadingFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    return WpShading(
      val: map['val'] as String?,
      color: map['color'] as String?,
      fill: map['fill'] as String?,
    );
  }

  static Map<String, dynamic>? _borderToJson(WpBorder? value) => value == null
      ? null
      : {
          'val': value.val,
          'sizeEighths': value.sizeEighths,
          'color': value.color,
          'space': value.space,
        };

  static WpBorder? _borderFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    return WpBorder(
      val: map['val'] as String?,
      sizeEighths: (map['sizeEighths'] as num?)?.toInt(),
      color: map['color'] as String?,
      space: (map['space'] as num?)?.toInt(),
    );
  }

  static Map<String, dynamic>? _bordersToJson(WpBorders? value) => value == null
      ? null
      : {
          'top': _borderToJson(value.top),
          'left': _borderToJson(value.left),
          'bottom': _borderToJson(value.bottom),
          'right': _borderToJson(value.right),
          'insideH': _borderToJson(value.insideH),
          'insideV': _borderToJson(value.insideV),
        };

  static WpBorders? _bordersFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    return WpBorders(
      top: _borderFromJson(map['top']),
      left: _borderFromJson(map['left']),
      bottom: _borderFromJson(map['bottom']),
      right: _borderFromJson(map['right']),
      insideH: _borderFromJson(map['insideH']),
      insideV: _borderFromJson(map['insideV']),
    );
  }

  static Map<String, dynamic>? _runPropertiesToJson(WpRunProperties? value) =>
      value == null
          ? null
          : {
              'styleId': value.styleId,
              'fontAscii': value.fontAscii,
              'fontHAnsi': value.fontHAnsi,
              'fontEastAsia': value.fontEastAsia,
              'fontCs': value.fontCs,
              'bold': value.bold,
              'boldCs': value.boldCs,
              'italic': value.italic,
              'underline': value.underline,
              'strike': value.strike,
              'caps': value.caps,
              'smallCaps': value.smallCaps,
              'sizeHalfPoints': value.sizeHalfPoints,
              'color': value.color,
              'highlight': value.highlight,
              'shading': _shadingToJson(value.shading),
              'vertAlign': value.vertAlign,
              'spacingTwips': value.spacingTwips,
            };

  static WpRunProperties? _runPropertiesFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    return WpRunProperties(
      styleId: map['styleId'] as String?,
      fontAscii: map['fontAscii'] as String?,
      fontHAnsi: map['fontHAnsi'] as String?,
      fontEastAsia: map['fontEastAsia'] as String?,
      fontCs: map['fontCs'] as String?,
      bold: map['bold'] as bool?,
      boldCs: map['boldCs'] as bool?,
      italic: map['italic'] as bool?,
      underline: map['underline'] as String?,
      strike: map['strike'] as bool?,
      caps: map['caps'] as bool?,
      smallCaps: map['smallCaps'] as bool?,
      sizeHalfPoints: (map['sizeHalfPoints'] as num?)?.toInt(),
      color: map['color'] as String?,
      highlight: map['highlight'] as String?,
      shading: _shadingFromJson(map['shading']),
      vertAlign: map['vertAlign'] as String?,
      spacingTwips: (map['spacingTwips'] as num?)?.toInt(),
    );
  }

  static Map<String, dynamic>? _paragraphAttributesToJson(
      WpParagraphAttributes? value) {
    if (value == null || value.isEmpty) return null;
    return {
      'paraId': value.paraId,
      'textId': value.textId,
      if (value.revisionIds.isNotEmpty)
        'revisionIds': {
          for (final name in WpParagraphAttributes.revisionAttributeNames)
            if (value.revisionIds[name] != null) name: value.revisionIds[name],
        },
    };
  }

  static WpParagraphAttributes? _paragraphAttributesFromJson(dynamic value) {
    final word = _asMap(value);
    final map = _asMap(word?['paragraphAttributes']);
    if (map == null) return null;
    final rawRevisionIds = _asMap(map['revisionIds']);
    final revisionIds = <String, String>{};
    for (final name in WpParagraphAttributes.revisionAttributeNames) {
      final revision = rawRevisionIds?[name];
      if (revision is String) revisionIds[name] = revision;
    }
    final result = WpParagraphAttributes(
      paraId: map['paraId'] as String?,
      textId: map['textId'] as String?,
      revisionIds: revisionIds,
    );
    return result.isEmpty ? null : result;
  }

  static Map<String, dynamic>? _paragraphWordToJson(WpParagraph paragraph) {
    final result =
        _paragraphPropertiesToJson(paragraph.properties) ?? <String, dynamic>{};
    final attributes = _paragraphAttributesToJson(paragraph.attributes);
    if (attributes != null) result['paragraphAttributes'] = attributes;
    if (paragraph.tocControl != null) result['tocControl'] = paragraph.tocControl!.toJson();
    return result.isEmpty ? null : result;
  }

  static Map<String, dynamic>? _paragraphPropertiesToJson(
      WpParagraphProperties? value) {
    if (value == null) return null;
    return {
      'styleId': value.styleId,
      if (value.framePr != null)
        'framePr': {
          'dropCap': value.framePr!.dropCap,
          'lines': value.framePr!.lines,
          'hSpaceTwips': value.framePr!.hSpaceTwips,
          'xml': value.framePr!.rawXml,
        },
      if (value.numPr != null)
        'numPr': {
          'numId': value.numPr!.numId,
          if (value.numPr!.hasIlvl) 'ilvl': value.numPr!.ilvl,
        },
      'jc': value.jc,
      if (value.spacing != null)
        'spacing': {
          'beforeTwips': value.spacing!.beforeTwips,
          'afterTwips': value.spacing!.afterTwips,
          'line': value.spacing!.line,
          'lineRule': value.spacing!.lineRule,
        },
      if (value.indent != null)
        'indent': {
          'leftTwips': value.indent!.leftTwips,
          'rightTwips': value.indent!.rightTwips,
          'firstLineTwips': value.indent!.firstLineTwips,
          'hangingTwips': value.indent!.hangingTwips,
        },
      if (value.tabs != null)
        'tabs': [
          for (final tab in value.tabs!)
            {'val': tab.val, 'posTwips': tab.posTwips, 'leader': tab.leader}
        ],
      'shading': _shadingToJson(value.shading),
      'borders': _bordersToJson(value.borders),
      'keepNext': value.keepNext,
      'keepLines': value.keepLines,
      'pageBreakBefore': value.pageBreakBefore,
      'widowControl': value.widowControl,
      'contextualSpacing': value.contextualSpacing,
      'autoSpaceDN': value.autoSpaceDN,
      'suppressAutoHyphens': value.suppressAutoHyphens,
      'outlineLvl': value.outlineLvl,
      'markRunProperties': _runPropertiesToJson(value.markRunProperties),
      if (value.sectionBreak?.sourceXml != null)
        'sectionBreakXml': value.sectionBreak!.sourceXml,
    };
  }

  static WpParagraphProperties? _paragraphPropertiesFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    final numPrMap = _asMap(map['numPr']);
    final spacing = _asMap(map['spacing']);
    final indent = _asMap(map['indent']);
    final tabs = map['tabs'];
    final sectionXml = map['sectionBreakXml'];
    final frame = _asMap(map['framePr']);
    return WpParagraphProperties(
      styleId: map['styleId'] as String?,
      framePr: frame == null
          ? null
          : WpFramePr(
              dropCap: frame['dropCap'] as String?,
              lines: (frame['lines'] as num?)?.toInt(),
              hSpaceTwips: (frame['hSpaceTwips'] as num?)?.toInt(),
              rawXml: frame['xml'] as String?,
            ),
      numPr: numPrMap == null
          ? null
          : WpNumPr(
              numId: (numPrMap['numId'] as num?)?.toInt(),
              ilvl: (numPrMap['ilvl'] as num?)?.toInt(),
            ),
      jc: map['jc'] as String?,
      spacing: spacing == null
          ? null
          : WpSpacing(
              beforeTwips: (spacing['beforeTwips'] as num?)?.toInt(),
              afterTwips: (spacing['afterTwips'] as num?)?.toInt(),
              line: (spacing['line'] as num?)?.toInt(),
              lineRule: spacing['lineRule'] as String?,
            ),
      indent: indent == null
          ? null
          : WpIndent(
              leftTwips: (indent['leftTwips'] as num?)?.toInt(),
              rightTwips: (indent['rightTwips'] as num?)?.toInt(),
              firstLineTwips: (indent['firstLineTwips'] as num?)?.toInt(),
              hangingTwips: (indent['hangingTwips'] as num?)?.toInt(),
            ),
      tabs: tabs is List
          ? [
              for (final raw in tabs)
                if (_asMap(raw) case final tab?)
                  WpTabStop(
                    val: '${tab['val'] ?? 'left'}',
                    posTwips: (tab['posTwips'] as num?)?.toInt() ?? 0,
                    leader: tab['leader'] as String?,
                  )
            ]
          : null,
      shading: _shadingFromJson(map['shading']),
      borders: _bordersFromJson(map['borders']),
      keepNext: map['keepNext'] as bool?,
      keepLines: map['keepLines'] as bool?,
      pageBreakBefore: map['pageBreakBefore'] as bool?,
      widowControl: map['widowControl'] as bool?,
      contextualSpacing: map['contextualSpacing'] as bool?,
      autoSpaceDN: map['autoSpaceDN'] as bool?,
      suppressAutoHyphens: map['suppressAutoHyphens'] as bool?,
      outlineLvl: (map['outlineLvl'] as num?)?.toInt(),
      markRunProperties: _runPropertiesFromJson(map['markRunProperties']),
      sectionBreak: sectionXml is String
          ? WpSectionProperties.fromXml(XmlDocument.parse(sectionXml).rootElement)
          : null,
    );
  }

  static WpParagraphProperties? _paragraphPropertiesWithPresentation(
      WpParagraphProperties? base, dynamic rawStyle, dynamic rawAlign) {
    final json = _paragraphPropertiesToJson(base) ?? <String, dynamic>{};
    final style = _asMap(rawStyle);
    final align = style?['align'] ?? rawAlign;
    if (align is String) {
      json['jc'] = switch (align) {
        'justify' => 'both',
        'right' => 'right',
        'center' => 'center',
        _ => 'left',
      };
    }
    if (style != null) {
      final indent = (_asMap(json['indent']) ?? <String, dynamic>{});
      var touchedIndent = false;
      for (final (styleKey, wordKey) in const [
        ('indentTwips', 'leftTwips'),
        ('rightIndentTwips', 'rightTwips'),
        ('firstLineIndentTwips', 'firstLineTwips'),
      ]) {
        final value = style[styleKey];
        if (value is num) {
          indent[wordKey] = value.toInt();
          touchedIndent = true;
        }
      }
      if (touchedIndent) json['indent'] = indent;
      final spacing = (_asMap(json['spacing']) ?? <String, dynamic>{});
      var touchedSpacing = false;
      for (final (styleKey, wordKey) in const [
        ('spaceBeforeTwips', 'beforeTwips'),
        ('spaceAfterTwips', 'afterTwips'),
        ('lineTwips', 'line'),
      ]) {
        final value = style[styleKey];
        if (value is num) {
          spacing[wordKey] = value.toInt();
          touchedSpacing = true;
        }
      }
      if (style['lineRule'] is String) {
        spacing['lineRule'] = style['lineRule'];
        touchedSpacing = true;
      }
      if (touchedSpacing) json['spacing'] = spacing;
      // Explicit ruler/TOC stops override the imported paragraph properties.
      // Keeping only spacing and indents loses alignment/leaders on DOCX export.
      if (style['tabs'] is List) json['tabs'] = style['tabs'];
      for (final key in const [
        'keepNext',
        'keepLines',
        'pageBreakBefore',
        'widowControl',
      ]) {
        if (style[key] is bool) json[key] = style[key];
      }
    }
    return json.isEmpty ? null : _paragraphPropertiesFromJson(json);
  }

  static WpParagraphProperties _copyParagraphProperties(
      WpParagraphProperties? value,
      {String? styleId}) {
    final json = _paragraphPropertiesToJson(value) ?? <String, dynamic>{};
    json['styleId'] = styleId;
    return _paragraphPropertiesFromJson(json)!;
  }

  static Map<String, dynamic>? _tablePropertiesToJson(
          WpTableProperties? value) =>
      value == null
          ? null
          : {
              'styleId': value.styleId,
              'width': _widthToJson(value.width),
              'jc': value.jc,
              'borders': _bordersToJson(value.borders),
              'indentTwips': value.indentTwips,
              'layout': value.layout,
              'cellMargins': _cellMarginsToJson(value.cellMargins),
              'tableLookXml': value.tableLookXml,
            };

  static WpTableProperties? _tablePropertiesFromJson(dynamic value) {
    final map = officeTableWordProperties(value);
    return WpTableProperties(
      styleId: map['styleId'] as String?,
      width: _widthFromJson(map['width']),
      jc: map['jc'] as String?,
      borders: _bordersFromJson(map['borders']),
      indentTwips: (map['indentTwips'] as num?)?.toInt(),
      layout: map['layout'] as String?,
      cellMargins: _cellMarginsFromJson(map['cellMargins']),
      tableLookXml: map['tableLookXml'] as String?,
    );
  }

  static List<Map<String, dynamic>> _tableChildOrderToJson(
          List<WpTableChildToken> value) =>
      [
        for (final token in value)
          {
            'kind': token.kind.name,
            if (token.qname != null) 'qname': token.qname,
            if (token.xml != null) 'xml': token.xml,
          }
      ];

  static List<WpTableChildToken> _tableChildOrderFromJson(dynamic value) {
    final map = _asMap(value);
    final raw = map?['childOrder'];
    if (raw is! List) return const [];
    final result = <WpTableChildToken>[];
    for (final item in raw) {
      final token = _asMap(item);
      switch (token?['kind']) {
        case 'properties':
          result.add(const WpTableChildToken.properties());
        case 'grid':
          result.add(const WpTableChildToken.grid());
        case 'row':
          result.add(const WpTableChildToken.row());
        case 'preserved':
          final qname = token?['qname'];
          final xml = token?['xml'];
          if (qname is String && xml is String) {
            result.add(WpTableChildToken.preserved(qname, xml));
          }
      }
    }
    return result;
  }

  static Map<String, dynamic>? _tableRowPropertiesToJson(
          WpTableRowProperties? value) =>
      value == null
          ? null
          : {
              'heightTwips': value.heightTwips,
              'heightRule': value.heightRule,
              'tblHeader': value.tblHeader,
              'cantSplit': value.cantSplit,
              'gridBefore': value.gridBefore,
              'gridAfter': value.gridAfter,
              'widthBefore': _widthToJson(value.widthBefore),
              'widthAfter': _widthToJson(value.widthAfter),
              'jc': value.jc,
            };

  static WpTableRowProperties? _tableRowPropertiesFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    return WpTableRowProperties(
      heightTwips: (map['heightTwips'] as num?)?.toInt(),
      heightRule: map['heightRule'] as String?,
      tblHeader: map['tblHeader'] == true,
      cantSplit: map['cantSplit'] == true,
      gridBefore: (map['gridBefore'] as num?)?.toInt(),
      gridAfter: (map['gridAfter'] as num?)?.toInt(),
      widthBefore: _widthFromJson(map['widthBefore']),
      widthAfter: _widthFromJson(map['widthAfter']),
      jc: map['jc'] as String?,
    );
  }

  static Map<String, dynamic>? _tableCellPropertiesToJson(
          WpTableCellProperties? value) =>
      value == null
          ? null
          : {
              'width': _widthToJson(value.width),
              'gridSpan': value.gridSpan,
              'vMerge': value.vMerge,
              'borders': _bordersToJson(value.borders),
              'shading': _shadingToJson(value.shading),
              'vAlign': value.vAlign,
              if (value.textDirection != null) 'textDirection': value.textDirection,
              'margins': _cellMarginsToJson(value.margins),
              'noWrap': value.noWrap,
              'hideMark': value.hideMark,
            };

  static WpTableCellProperties? _tableCellPropertiesFromJson(dynamic value) {
    final map = _asMap(value);
    if (map == null) return null;
    return WpTableCellProperties(
      width: _widthFromJson(map['width']),
      gridSpan: (map['gridSpan'] as num?)?.toInt(),
      vMerge: map['vMerge'] as String?,
      borders: _bordersFromJson(map['borders']),
      shading: _shadingFromJson(map['shading']),
      vAlign: map['vAlign'] as String?,
      textDirection: map['textDirection'] as String?,
      margins: _cellMarginsFromJson(map['margins']),
      noWrap: map['noWrap'] as bool?,
      hideMark: map['hideMark'] as bool?,
    );
  }

  /// Exporta um `.docx` de um documento CRIADO NO EDITOR — sem pacote de
  /// origem para preservar.
  ///
  /// É o caminho da aba Arquivo para documento novo: parte do pacote mínimo
  /// (`DocxFile.createEmpty`) e serializa cada bloco da árvore. Quando o
  /// documento veio de um DOCX importado, o caminho certo continua sendo
  /// [exportEdited], que preserva o que não foi tocado.
  Uint8List exportDocument(
    PMNode doc, {
    PageSetupTwips? pageSetup,
    List<PageSetupTwips>? sectionSetups,
    Map<String, PMNode> headers = const {},
    Map<String, PMNode> footers = const {},
    bool? titlePage,
    bool? evenAndOddHeaders,
    OfficeStyleCatalog? styleCatalog,
    Map<int, OfficeSectionRegionEdits> sectionRegions = const {},
  }) {
    final empty = DocxReader.createEmpty(stylesXml: OfficeStyleCatalog.newDocumentStylesXml());
    // New documents use current Word layout. Without compatibilityMode Word
    // defaults to mode 12 and shifts top-level tables by a cell margin.
    // Imported packages keep their own settings through exportEdited.
    final settingsPart = _createRelatedPart(empty, 'settings', RelType.settings);
    empty.package.setPartString(settingsPart,
        '<w:settings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:compat><w:compatSetting w:name="compatibilityMode" '
        'w:uri="http://schemas.microsoft.com/office/word" w:val="15"/>'
        '</w:compat></w:settings>');
    _applyStyleCatalog(empty, styleCatalog);
    _activeFile = empty;
    _prepareDrawingExport(empty);
    _generatedListNumIds.clear();
    doc = _normalizeFootnoteIds(empty, doc);
    doc = _normalizeFootnoteIds(empty, doc, endnote: true);
    _droppedCommentIds = const {};
    _usedCommentReferenceStyle = false;
    final sectionBlock = _sectionExporter(doc, sectionSetups);
    final blocks = <WpBlock>[
      for (var i = 0; i < doc.childCount; i++) sectionBlock(doc.child(i), _nodeToBlock(doc.child(i)))
    ];
    final file = DocxFile(
      package: empty.package,
      document: WpDocumentModel(
        body: blocks,
        section: _sectionWithPageSetup(
          empty.document.section,
          sectionSetups?.last ?? pageSetup,
          preserveExistingAncillary: false,
        ),
      ),
      styles: empty.styles,
      numbering: empty.numbering,
      settings: empty.settings,
      mainPartName: empty.mainPartName,
      documentBodyPrefix: _pageColorPrefix(empty, pageSetup),
      documentBodySuffix: empty.documentBodySuffix,
      headersByType: empty.headersByType,
      footersByType: empty.footersByType,
      fidelityNotes: const [],
    );
    file.package
        .setPartString(file.mainPartName, DocxWriter.buildDocumentXml(file));
    var withRegions = _applyEditedRegions(file,
        headers: headers,
        footers: footers,
        titlePage: titlePage,
        evenAndOddHeaders: evenAndOddHeaders);
    // Em um documento novo os cabeçalhos globais também precisam começar
    // na primeira seção. Referências só no sectPr final deixariam as
    // seções anteriores sem cabeçalho no Word (herança anda para a frente).
    if (sectionSetups != null && sectionSetups.length > 1 &&
        (headers.isNotEmpty || footers.isNotEmpty)) {
      final finalSection = withRegions.document.section!;
      final refs = XmlDocument.parse(finalSection.sourceXml ??
          DocxWriter.serializeSection(finalSection)).rootElement.children
          .whereType<XmlElement>().where((el) =>
              el.qname == 'w:headerReference' || el.qname == 'w:footerReference').toList();
      final withRefs = List<WpBlock>.of(withRegions.document.body);
      for (var i = 0; i < withRefs.length; i++) {
        final block = withRefs[i];
        if (block is! WpParagraph || block.properties?.sectionBreak == null) continue;
        final root = XmlDocument.parse(DocxWriter.serializeBlock(block)).rootElement;
        final properties = root.firstChild('w:pPr')!;
        final section = properties.firstChild('w:sectPr')!;
        for (var j = 0; j < refs.length; j++) section.insert(j, refs[j].copy());
        withRefs[i] = WpParagraph(properties: WpParagraphProperties.fromXml(properties),
            attributes: block.attributes, inlines: block.inlines, tocControl: block.tocControl, sourceXml: root.toXmlString());
        break;
      }
      withRegions = _editedFile(withRegions, withRefs);
    }
    withRegions = _applySectionRegionEdits(withRegions, sectionRegions);
    withRegions = _applyFootnotes(withRegions, doc);
    return DocxWriter.write(pageSetup == null ? withRegions :
        _applyPageWatermark(withRegions, pageSetup.watermark));
  }

  // -- notas de rodapé e notas de fim ---------------------------------------
  //
  // As duas usam o mesmo átomo e o mesmo caminho; muda o vocabulário do
  // pacote (`w:footnote`/`w:endnote`, `footnotes.xml`/`endnotes.xml`, os
  // estilos) — ver [_NoteVocabulary].

  /// O rPr da chamada/número de nota criada no editor: o estilo do Word e,
  /// por garantia, o sobrescrito direto (o estilo pode não existir no
  /// pacote de origem — e então é criado no save, ver [_ensureFootnoteStyles]).
  static const WpRunProperties _defaultFootnoteMarkProperties =
      WpRunProperties(styleId: 'FootnoteReference', vertAlign: 'superscript');
  static const WpRunProperties _defaultEndnoteMarkProperties =
      WpRunProperties(styleId: 'EndnoteReference', vertAlign: 'superscript');

  static final RegExp _footnoteIdAttr = RegExp(r'w:id="(-?\d+)"');

  Map<String, ({String xml, List<WpBlock> blocks})> _noteSources(
          bool endnote) =>
      endnote ? _endnoteSources : _footnoteSources;
  Map<String, PMNode> _importedNoteDocs(bool endnote) =>
      endnote ? _importedEndnoteDocs : _importedFootnoteDocs;

  /// Lê `footnotes.xml` (ou `endnotes.xml`) via relacionamento do documento
  /// principal.
  void _loadFootnotes(DocxFile docx, {bool endnote = false}) {
    final vocabulary = _NoteVocabulary.of(endnote);
    final sources = _noteSources(endnote);
    sources.clear();
    _importedNoteDocs(endnote).clear();
    if (endnote) {
      _endnotesPart = null;
    } else {
      _footnotesPart = null;
    }
    final partName = _footnotesPartOf(docx, endnote: endnote);
    if (partName == null) return;
    final xml = docx.package.partString(partName);
    if (xml == null) return;
    if (endnote) {
      _endnotesPart = partName;
    } else {
      _footnotesPart = partName;
    }
    final root = XmlDocument.parse(xml).rootElement;
    for (final note in root.childElements) {
      if (note.qname != vocabulary.element) continue;
      final type = note.getAttribute('w:type');
      if (type != null && type != 'normal') continue;
      final id = note.getAttribute('w:id');
      if (id == null) continue;
      sources[id] = (
        xml: note.toXmlString(),
        blocks: DocxReader.parseStoryBlocks(note),
      );
    }
  }

  static String? _footnotesPartOf(DocxFile docx, {bool endnote = false}) {
    final rel = docx.package
        .relationshipsFor(docx.mainPartName)
        .firstOfType(_NoteVocabulary.of(endnote).relType);
    return rel == null
        ? null
        : docx.package.resolveTarget(docx.mainPartName, rel.target);
  }

  /// `w:footnoteReference`/`w:endnoteReference` → átomo `footnote` com a
  /// nota inteira dentro. Null quando a nota não existe no pacote: a
  /// referência continua opaca (preservada), em vez de virar uma nota vazia.
  PMNode? _footnoteNodeFor(
    String referenceXml,
    WpRunProperties? properties,
    List<Mark> marks,
    OfficeCompatibilityReport report, {
    bool endnote = false,
  }) {
    final id = _footnoteIdAttr.firstMatch(referenceXml)?.group(1);
    if (id == null) return null;
    final source = _noteSources(endnote)[id];
    if (source == null) {
      report.add(
          endnote ? 'docx-endnote-missing' : 'docx-footnote-missing',
          'nota $id ausente em ${endnote ? 'endnotes' : 'footnotes'}.xml');
      return null;
    }
    final custom = RegExp(r'w:customMarkFollows="([^"]*)"')
        .firstMatch(referenceXml)
        ?.group(1);
    final doc = _importedNoteDocs(endnote).putIfAbsent(
        id, () => _footnoteDocOf(id, source.blocks, report, endnote: endnote));
    return schema.node(
      officeFootnoteNodeName,
      {
        'noteId': endnote ? 'e$id' : id,
        'noteDoc': doc.toJSON(),
        'kind': endnote ? officeEndnoteKind : null,
        'customMark':
            custom == '1' || custom == 'true' || custom == 'on' ? true : null,
        'refRun': _runPropertiesToJson(properties),
        'word': source.xml,
        'noteSignature': _nodeSignature(doc),
      },
      null,
      marks,
    );
  }

  PMNode _footnoteDocOf(
    String id,
    List<WpBlock> blocks,
    OfficeCompatibilityReport report, {
    bool endnote = false,
  }) {
    // A numeração de listas do CORPO não pode avançar por causa de um item
    // de lista dentro de uma nota.
    final savedCounter = _counter;
    _counter = OfficeNumberingCounter(_activeFile!.numbering);
    final part = endnote ? _endnotesPart! : _footnotesPart!;
    try {
      final nodes = <PMNode>[
        for (var i = 0; i < blocks.length; i++)
          if (_blockToNode(blocks[i], report, '${endnote ? 'en' : 'fn'}$id-b$i',
                  fromPart: part)
              case final node?)
            node,
      ];
      if (nodes.isEmpty) nodes.add(schema.node('paragraph'));
      return schema.node('doc', null, Fragment.fromArray(nodes));
    } finally {
      _counter = savedCounter;
    }
  }

  /// `w:footnotePr` (ou `w:endnotePr`) de settings.xml e do sectPr final (o
  /// da seção vence).
  static Map<String, dynamic>? _readFootnotePr(DocxFile docx,
      {bool endnote = false}) {
    final tag = endnote ? 'w:endnotePr' : 'w:footnotePr';
    String? format;
    int? start;
    void scan(String? xml) {
      if (xml == null) return;
      final block = RegExp('<$tag\\b[^>]*>(.*?)</$tag>', dotAll: true)
          .firstMatch(xml);
      if (block == null) return;
      final body = block.group(1)!;
      final fmt = RegExp(r'<w:numFmt\b[^>]*w:val="([^"]+)"').firstMatch(body);
      final first = RegExp(r'<w:numStart\b[^>]*w:val="(\d+)"').firstMatch(body);
      if (fmt != null) format = fmt.group(1);
      if (first != null) start = int.tryParse(first.group(1)!);
    }

    final rel = docx.package
        .relationshipsFor(docx.mainPartName)
        .firstOfType(RelType.settings);
    if (rel != null) {
      scan(docx.package.partString(
          docx.package.resolveTarget(docx.mainPartName, rel.target)));
    }
    scan(docx.document.section?.sourceXml);
    if (format == null && start == null) return null;
    return {
      'format': format ?? (endnote ? 'lowerRoman' : 'decimal'),
      'start': start ?? 1,
    };
  }

  /// A chamada exportada. O rPr original volta quando existia.
  WpRun _footnoteReferenceRun(PMNode node) {
    final endnote = officeIsEndnote(node);
    final id = officeNoteXmlId(node);
    final custom = node.attrs['customMark'] == true;
    final qname = endnote ? 'w:endnoteReference' : 'w:footnoteReference';
    return WpRun(
      properties: _runPropertiesFromJson(node.attrs['refRun']) ??
          (endnote
              ? _defaultEndnoteMarkProperties
              : _defaultFootnoteMarkProperties),
      content: [
        WpPreservedRunContent(
          qname,
          '<$qname${custom ? ' w:customMarkFollows="1"' : ''}'
              ' w:id="${XmlEscape.attribute(id)}"/>',
        ),
      ],
    );
  }

  /// IDs que as notas do documento NÃO podem usar: separadores e afins do
  /// `footnotes.xml`/`endnotes.xml` existente.
  static Set<int> _reservedFootnoteIds(DocxFile docx, {bool endnote = false}) {
    final partName = _footnotesPartOf(docx, endnote: endnote);
    final xml = partName == null ? null : docx.package.partString(partName);
    final reserved = <int>{};
    if (xml == null) return reserved;
    final element = _NoteVocabulary.of(endnote).element;
    for (final note in XmlDocument.parse(xml).rootElement.childElements) {
      if (note.qname != element) continue;
      final type = note.getAttribute('w:type');
      if (type == null || type == 'normal') continue;
      final id = int.tryParse(note.getAttribute('w:id') ?? '');
      if (id != null) reserved.add(id);
    }
    return reserved;
  }

  /// IDs inteiros, únicos e fora dos reservados. Uma nota COPIADA (mesmo
  /// `noteId` duas vezes) ganha um id novo — o OOXML exige uma nota por
  /// referência. Notas de rodapé e de fim são normalizadas separadamente
  /// ([endnote]).
  PMNode _normalizeFootnoteIds(DocxFile docx, PMNode doc,
      {bool endnote = false}) {
    final notes = [
      for (final note in officeFootnotesIn(doc))
        if (officeIsEndnote(note) == endnote) note,
    ];
    if (notes.isEmpty) return doc;
    final reserved = _reservedFootnoteIds(docx, endnote: endnote);
    final used = <int>{};
    var needsFix = false;
    var next = 1;
    for (final value in reserved) {
      if (value >= next) next = value + 1;
    }
    for (final note in notes) {
      final id = int.tryParse(officeNoteXmlId(note));
      if (id != null && id >= next) next = id + 1;
    }
    for (final note in notes) {
      final id = int.tryParse(officeNoteXmlId(note));
      if (id == null || id < 1 || reserved.contains(id) || !used.add(id)) {
        needsFix = true;
      }
    }
    if (!needsFix) return doc;
    used.clear();
    final replacements = <int, String>{};
    doc.descendants((node, pos, parent, index) {
      if (node.type.name != officeFootnoteNodeName) return true;
      if (officeIsEndnote(node) != endnote) return false;
      final id = int.tryParse(officeNoteXmlId(node));
      if (id == null || id < 1 || reserved.contains(id) || !used.add(id)) {
        final fresh = next++;
        used.add(fresh);
        replacements[pos] = endnote ? 'e$fresh' : '$fresh';
      }
      return false;
    });
    final tr = Transform(doc);
    replacements.forEach((pos, id) {
      final node = tr.doc.nodeAt(pos)!;
      tr.setNodeMarkup(pos, null, {...node.attrs, 'noteId': id}, node.marks);
    });
    return tr.doc;
  }

  /// Notas de rodapé, notas de fim e comentários.
  DocxFile _applyFootnotes(
    DocxFile docx,
    PMNode doc, {
    Iterable<String> importedIds = const [],
    Iterable<String> endnoteIds = const [],
    Iterable<String> commentIds = const [],
  }) =>
      _applyComments(
        _applyNotes(
          _applyNotes(docx, doc, importedIds: importedIds),
          doc,
          importedIds: endnoteIds,
          endnote: true,
        ),
        doc,
        importedIds: commentIds,
      );

  /// Reescreve `footnotes.xml` (ou `endnotes.xml`) a partir dos átomos do
  /// documento.
  ///
  /// Nota intocada (assinatura do `noteDoc` igual à da importação) volta
  /// com o XML ORIGINAL; nota nova ou editada é serializada do modelo.
  /// Separadores ficam como estão. Uma nota importada que sumiu do documento
  /// foi apagada pelo usuário e sai do pacote — texto apagado não pode
  /// continuar escondido no arquivo.
  DocxFile _applyNotes(
    DocxFile docx,
    PMNode doc, {
    Iterable<String> importedIds = const [],
    bool endnote = false,
  }) {
    final vocabulary = _NoteVocabulary.of(endnote);
    final notes = [
      for (final note in officeFootnotesIn(doc))
        if (officeIsEndnote(note) == endnote) note,
    ];
    var partName = _footnotesPartOf(docx, endnote: endnote);
    if (notes.isEmpty && partName == null) return docx;
    final original =
        partName == null ? null : docx.package.partString(partName);

    final specials = <String>[];
    final existing = <String, String>{};
    if (original != null) {
      for (final note in XmlDocument.parse(original).rootElement.childElements) {
        if (note.qname != vocabulary.element) continue;
        final type = note.getAttribute('w:type');
        final id = note.getAttribute('w:id') ?? '';
        if (type != null && type != 'normal') {
          specials.add(note.toXmlString());
        } else {
          existing[id] = note.toXmlString();
        }
      }
    }

    // Referências que o modelo não representa (blocos opacos) mantêm as
    // suas notas.
    final referencedElsewhere = <String>{};
    final referencePattern =
        RegExp('<${vocabulary.reference}\\b[^>]*w:id="(-?\\d+)"');
    for (final block in docx.document.body) {
      if (block is! WpPreservedBlock) continue;
      for (final match in referencePattern.allMatches(block.xml)) {
        referencedElsewhere.add(match.group(1)!);
      }
    }
    final imported = importedIds.toSet();

    var changed = original == null;
    if (partName == null) {
      partName = _createRelatedPart(docx, vocabulary.part, vocabulary.relType);
      final element = vocabulary.element;
      specials.addAll([
        '<$element w:type="separator" w:id="-1"><w:p><w:pPr>'
            '<w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr>'
            '<w:r><w:separator/></w:r></w:p></$element>',
        '<$element w:type="continuationSeparator" w:id="0"><w:p><w:pPr>'
            '<w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr>'
            '<w:r><w:continuationSeparator/></w:r></w:p></$element>',
      ]);
    }

    final written = <String>[];
    final writtenIds = <String>{};
    var generated = false;
    final previousPart = _activeWritePart;
    _activeWritePart = partName;
    try {
      for (final note in notes) {
        final id = officeNoteXmlId(note);
        if (!writtenIds.add(id)) continue;
        final content = officeFootnoteContent(note);
        final word = note.attrs['word'];
        final unchanged = word is String &&
            word.startsWith('<${vocabulary.element}') &&
            note.attrs['noteSignature'] == _nodeSignature(content);
        if (unchanged) {
          final xml = word.replaceFirst(_footnoteIdAttr, 'w:id="$id"');
          if (existing[id] != xml) changed = true;
          written.add(xml);
          continue;
        }
        changed = true;
        generated = true;
        final blocks = [for (final block in content.children) _nodeToBlock(block)];
        written.add('<${vocabulary.element} w:id="${XmlEscape.attribute(id)}">'
            '${DocxWriter.serializeBlockGroups(blocks).join()}'
            '</${vocabulary.element}>');
      }
    } finally {
      _activeWritePart = previousPart;
    }
    for (final entry in existing.entries) {
      if (writtenIds.contains(entry.key)) continue;
      final keep = referencedElsewhere.contains(entry.key) ||
          !imported.contains(entry.key);
      if (keep) {
        written.add(entry.value);
      } else {
        changed = true;
      }
    }
    if (!changed) return docx;

    final root = vocabulary.root;
    final String prefix;
    if (original != null && original.contains('<$root')) {
      final open = original.indexOf('<$root');
      prefix = original.substring(0, original.indexOf('>', open) + 1);
    } else {
      prefix = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<$root '
          'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">';
    }
    docx.package.setPartString(
        partName, '$prefix${specials.join()}${written.join()}</$root>');
    if (generated) _ensureFootnoteStyles(docx, endnote: endnote);
    return docx;
  }

  /// "Texto de nota de rodapé" e "Ref. de nota de rodapé" (ou os de nota de
  /// fim) — os estilos que o Word cria na primeira nota. Sem eles,
  /// `w:pStyle`/`w:rStyle` apontariam para nada.
  void _ensureFootnoteStyles(DocxFile docx, {bool endnote = false}) {
    final rel = docx.package
        .relationshipsFor(docx.mainPartName)
        .firstOfType(RelType.styles);
    if (rel == null) return;
    final partName = docx.package.resolveTarget(docx.mainPartName, rel.target);
    final xml = docx.package.partString(partName);
    if (xml == null || !xml.contains('</w:styles>')) return;
    final textId = endnote ? 'EndnoteText' : 'FootnoteText';
    final refId = endnote ? 'EndnoteReference' : 'FootnoteReference';
    final word = endnote ? 'endnote' : 'footnote';
    final additions = StringBuffer();
    if (!xml.contains('w:styleId="$textId"')) {
      additions.write('<w:style w:type="paragraph" w:styleId="$textId">'
          '<w:name w:val="$word text"/><w:basedOn w:val="Normal"/>'
          '<w:uiPriority w:val="99"/><w:unhideWhenUsed/>'
          '<w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr>'
          '<w:rPr><w:sz w:val="20"/><w:szCs w:val="20"/></w:rPr></w:style>');
    }
    if (!xml.contains('w:styleId="$refId"')) {
      additions.write('<w:style w:type="character" '
          'w:styleId="$refId">'
          '<w:name w:val="$word reference"/>'
          '<w:uiPriority w:val="99"/><w:unhideWhenUsed/>'
          '<w:rPr><w:vertAlign w:val="superscript"/></w:rPr></w:style>');
    }
    if (additions.isEmpty) return;
    final at = xml.lastIndexOf('</w:styles>');
    docx.package.setPartString(
        partName, '${xml.substring(0, at)}$additions${xml.substring(at)}');
  }

  /// Formato de numeração das notas gravado no snapshot (`w:footnotePr`).
  static OfficeFootnoteNumbering footnoteNumberingOf(
          OfficeDocumentSnapshot snapshot) =>
      OfficeFootnoteNumbering.fromJson(
          snapshot.resources.settings['footnotePr']);

  /// Formato de numeração das notas de FIM (`w:endnotePr`; romanos
  /// minúsculos quando o arquivo não declara).
  static OfficeFootnoteNumbering endnoteNumberingOf(
          OfficeDocumentSnapshot snapshot) =>
      OfficeFootnoteNumbering.fromJson(
          snapshot.resources.settings['endnotePr'],
          defaultFormat: 'lowerRoman');

  static List<String> _footnoteIdsOf(Map<String, dynamic> sourceMap,
      {bool endnote = false}) {
    final raw = sourceMap[endnote ? 'endnoteIds' : 'footnoteIds'];
    return raw is List ? [for (final id in raw) '$id'] : const [];
  }


  // -- comentários -----------------------------------------------------------

  static const WpRunProperties _commentMarkProperties =
      WpRunProperties(styleId: 'CommentReference');

  /// Lê `comments.xml` (via relacionamento do documento principal).
  void _loadComments(DocxFile docx) {
    _commentSources.clear();
    _importedCommentDocs.clear();
    _commentsPart = null;
    final partName = _commentsPartOf(docx);
    if (partName == null) return;
    final xml = docx.package.partString(partName);
    if (xml == null) return;
    _commentsPart = partName;
    final root = XmlDocument.parse(xml).rootElement;
    for (final comment in root.childElements) {
      if (comment.qname != 'w:comment') continue;
      final id = comment.getAttribute('w:id');
      if (id == null) continue;
      _commentSources[id] = (
        xml: comment.toXmlString(),
        meta: {
          'author': comment.getAttribute('w:author'),
          'initials': comment.getAttribute('w:initials'),
          'date': comment.getAttribute('w:date'),
        },
        blocks: DocxReader.parseStoryBlocks(comment),
      );
    }
  }

  static String? _commentsPartOf(DocxFile docx) {
    final rel = docx.package
        .relationshipsFor(docx.mainPartName)
        .firstOfType(RelType.comments);
    return rel == null
        ? null
        : docx.package.resolveTarget(docx.mainPartName, rel.target);
  }

  /// `w:commentReference` → átomo `comment` com o texto dentro. Null quando
  /// o comentário não existe no pacote (a referência fica opaca).
  PMNode? _commentNodeFor(
    String referenceXml,
    WpRunProperties? properties,
    List<Mark> marks,
    OfficeCompatibilityReport report,
  ) {
    final id = _footnoteIdAttr.firstMatch(referenceXml)?.group(1);
    if (id == null) return null;
    final source = _commentSources[id];
    if (source == null) {
      report.add('docx-comment-missing', 'comentário $id ausente em comments.xml');
      return null;
    }
    final doc = _importedCommentDocs.putIfAbsent(id, () {
      final savedCounter = _counter;
      _counter = OfficeNumberingCounter(_activeFile!.numbering);
      try {
        final nodes = <PMNode>[
          for (var i = 0; i < source.blocks.length; i++)
            if (_blockToNode(source.blocks[i], report, 'cm$id-b$i',
                    fromPart: _commentsPart!)
                case final node?)
              node,
        ];
        if (nodes.isEmpty) nodes.add(schema.node('paragraph'));
        return schema.node('doc', null, Fragment.fromArray(nodes));
      } finally {
        _counter = savedCounter;
      }
    });
    return schema.node(
      officeCommentNodeName,
      {
        'commentId': id,
        'author': source.meta['author'],
        'initials': source.meta['initials'],
        'date': source.meta['date'],
        'noteDoc': doc.toJSON(),
        'refRun': _runPropertiesToJson(properties),
        'word': source.xml,
        'noteSignature': _nodeSignature(doc),
      },
      null,
      marks,
    );
  }

  WpRunProperties _annotationRefProperties() {
    _usedCommentReferenceStyle = true;
    return _commentMarkProperties;
  }

  WpRun _commentReferenceRun(PMNode node) {
    final id = '${node.attrs['commentId'] ?? 0}';
    final own = _runPropertiesFromJson(node.attrs['refRun']);
    if (own == null) _usedCommentReferenceStyle = true;
    return WpRun(
      properties: own ?? _commentMarkProperties,
      content: [
        WpPreservedRunContent('w:commentReference',
            '<w:commentReference w:id="${XmlEscape.attribute(id)}"/>'),
      ],
    );
  }

  static Set<String> _droppedCommentsOf(
      PMNode doc, Iterable<String> importedIds) {
    if (importedIds.isEmpty) return const {};
    final live = {
      for (final comment in officeCommentsIn(doc)) '${comment.attrs['commentId']}',
    };
    return importedIds.where((id) => !live.contains(id)).toSet();
  }

  static List<String> _commentIdsOf(Map<String, dynamic> sourceMap) {
    final raw = sourceMap['commentIds'];
    return raw is List ? [for (final id in raw) '$id'] : const [];
  }

  /// Reescreve `comments.xml` a partir dos átomos: comentário intocado volta
  /// com o XML original; novo ou editado é serializado do modelo (mantendo
  /// autor, data e o `w14:paraId` que o `commentsExtended.xml` referencia).
  /// Comentário importado que sumiu foi apagado e sai do pacote, inclusive
  /// das partes de extensão (respostas/resolvido).
  DocxFile _applyComments(
    DocxFile docx,
    PMNode doc, {
    Iterable<String> importedIds = const [],
  }) {
    final comments = officeCommentsIn(doc);
    if (_usedCommentReferenceStyle) {
      _usedCommentReferenceStyle = false;
      _ensureCommentStyles(docx);
    }
    var partName = _commentsPartOf(docx);
    if (comments.isEmpty && partName == null) return docx;
    final original =
        partName == null ? null : docx.package.partString(partName);
    final existing = <String, String>{};
    if (original != null) {
      for (final comment
          in XmlDocument.parse(original).rootElement.childElements) {
        if (comment.qname != 'w:comment') continue;
        existing[comment.getAttribute('w:id') ?? ''] = comment.toXmlString();
      }
    }
    final referencedElsewhere = <String>{};
    for (final block in docx.document.body) {
      if (block is! WpPreservedBlock) continue;
      for (final match in RegExp(r'<w:commentReference\b[^>]*w:id="(-?\d+)"')
          .allMatches(block.xml)) {
        referencedElsewhere.add(match.group(1)!);
      }
    }
    final imported = importedIds.toSet();
    var changed = original == null;
    partName ??= _createRelatedPart(docx, 'comments', RelType.comments);

    final written = <String>[];
    final writtenIds = <String>{};
    final removedParaIds = <String>{};
    var generated = false;
    final previousPart = _activeWritePart;
    _activeWritePart = partName;
    try {
      for (final comment in comments) {
        final id = '${comment.attrs['commentId'] ?? ''}';
        if (id.isEmpty || !writtenIds.add(id)) continue;
        final content = officeCommentContent(comment);
        final word = comment.attrs['word'];
        if (word is String &&
            comment.attrs['noteSignature'] == _nodeSignature(content)) {
          final xml = word.replaceFirst(_footnoteIdAttr, 'w:id="$id"');
          if (existing[id] != xml) changed = true;
          written.add(xml);
          continue;
        }
        changed = true;
        generated = true;
        written.add(_commentXml(comment, content, id, word as String?));
      }
    } finally {
      _activeWritePart = previousPart;
    }
    for (final entry in existing.entries) {
      if (writtenIds.contains(entry.key)) continue;
      final keep = referencedElsewhere.contains(entry.key) ||
          !imported.contains(entry.key);
      if (keep) {
        written.add(entry.value);
      } else {
        changed = true;
        for (final match
            in RegExp(r'w14:paraId="([0-9A-Fa-f]+)"').allMatches(entry.value)) {
          removedParaIds.add(match.group(1)!);
        }
      }
    }
    if (!changed) return docx;

    final String prefix;
    if (original != null && original.contains('<w:comments')) {
      final open = original.indexOf('<w:comments');
      prefix = original.substring(0, original.indexOf('>', open) + 1);
    } else {
      prefix = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<w:comments '
          'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">';
    }
    docx.package.setPartString(partName, '$prefix${written.join()}</w:comments>');
    if (removedParaIds.isNotEmpty) {
      _dropCommentExtensions(docx, removedParaIds);
    }
    if (generated) _ensureCommentStyles(docx);
    return docx;
  }

  /// `<w:comment>` serializado do modelo. Um comentário editado conserva o
  /// `w14:paraId` do último parágrafo original (é a chave das respostas e
  /// do "resolvido" em `commentsExtended.xml`).
  String _commentXml(PMNode comment, PMNode content, String id, String? word) {
    String attr(String name, Object? value) {
      final text = value == null ? '' : '$value';
      return text.isEmpty ? '' : ' $name="${XmlEscape.attribute(text)}"';
    }

    final blocks = [for (final block in content.children) _nodeToBlock(block)];
    var body = DocxWriter.serializeBlockGroups(blocks).join();
    if (!body.contains('<w:annotationRef')) {
      // O Word espera a marca no início do texto do comentário.
      final open = RegExp(r'<w:p\b[^>]*>(\s*<w:pPr>.*?</w:pPr>)?', dotAll: true)
          .firstMatch(body);
      if (open != null) {
        body = '${body.substring(0, open.end)}'
            '<w:r><w:rPr><w:rStyle w:val="CommentReference"/></w:rPr>'
            '<w:annotationRef/></w:r>${body.substring(open.end)}';
      }
    }
    final paraIds = word == null
        ? const <String>[]
        : [
            for (final match in RegExp(r'<w:p\b[^>]*w14:paraId="([0-9A-Fa-f]+)"')
                .allMatches(word))
              match.group(1)!,
          ];
    if (paraIds.isNotEmpty) {
      final last = body.lastIndexOf(RegExp(r'<w:p[ >]'));
      if (last >= 0) {
        body = '${body.substring(0, last)}<w:p w14:paraId="${paraIds.last}"'
            '${body.substring(last + 4)}';
      }
    }
    final ns = paraIds.isEmpty
        ? ''
        : ' xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml"';
    return '<w:comment w:id="${XmlEscape.attribute(id)}"'
        '${attr('w:author', comment.attrs['author'] ?? 'Autor')}'
        '${attr('w:date', comment.attrs['date'])}'
        '${attr('w:initials', comment.attrs['initials'])}$ns>'
        '$body</w:comment>';
  }

  /// Tira de `commentsExtended.xml`/`commentsIds.xml`/`commentsExtensible.xml`
  /// as entradas dos comentários apagados.
  void _dropCommentExtensions(DocxFile docx, Set<String> paraIds) {
    final package = docx.package;
    final rels = package.relationshipsFor(docx.mainPartName);
    final durableIds = <String>{};
    for (final rel in rels.items) {
      final type = rel.type;
      if (!type.endsWith('/commentsExtended') &&
          !type.endsWith('/commentsIds') &&
          !type.endsWith('/commentsExtensible')) {
        continue;
      }
      final partName = package.resolveTarget(docx.mainPartName, rel.target);
      var xml = package.partString(partName);
      if (xml == null) continue;
      if (type.endsWith('/commentsIds')) {
        for (final id in paraIds) {
          final entry = RegExp('<w16cid:commentId\\b[^>]*w16cid:paraId="$id"[^>]*/>')
              .firstMatch(xml!);
          if (entry == null) continue;
          final durable = RegExp(r'w16cid:durableId="([^"]+)"')
              .firstMatch(entry.group(0)!)
              ?.group(1);
          if (durable != null) durableIds.add(durable);
          xml = xml.replaceFirst(entry.group(0)!, '');
        }
      } else if (type.endsWith('/commentsExtended')) {
        for (final id in paraIds) {
          xml = xml!.replaceAll(
              RegExp('<w15:commentEx\\b[^>]*w15:paraId="$id"[^>]*/>'), '');
        }
      }
      package.setPartString(partName, xml!);
    }
    if (durableIds.isEmpty) return;
    for (final rel in rels.items) {
      if (!rel.type.endsWith('/commentsExtensible')) continue;
      final partName = package.resolveTarget(docx.mainPartName, rel.target);
      var xml = package.partString(partName);
      if (xml == null) continue;
      for (final id in durableIds) {
        xml = xml!.replaceAll(
            RegExp('<w16cex:commentExtensible\\b[^>]*w16cex:durableId="$id"'
                '[^>]*?(/>|>.*?</w16cex:commentExtensible>)', dotAll: true),
            '');
      }
      package.setPartString(partName, xml!);
    }
  }

  /// "Texto de comentário" e "Referência de comentário".
  void _ensureCommentStyles(DocxFile docx) {
    final rel = docx.package
        .relationshipsFor(docx.mainPartName)
        .firstOfType(RelType.styles);
    if (rel == null) return;
    final partName = docx.package.resolveTarget(docx.mainPartName, rel.target);
    final xml = docx.package.partString(partName);
    if (xml == null || !xml.contains('</w:styles>')) return;
    final additions = StringBuffer();
    if (!xml.contains('w:styleId="CommentText"')) {
      additions.write('<w:style w:type="paragraph" w:styleId="CommentText">'
          '<w:name w:val="annotation text"/><w:basedOn w:val="Normal"/>'
          '<w:uiPriority w:val="99"/><w:unhideWhenUsed/>'
          '<w:pPr><w:spacing w:line="240" w:lineRule="auto"/></w:pPr>'
          '<w:rPr><w:sz w:val="20"/><w:szCs w:val="20"/></w:rPr></w:style>');
    }
    if (!xml.contains('w:styleId="CommentReference"')) {
      additions.write('<w:style w:type="character" '
          'w:styleId="CommentReference">'
          '<w:name w:val="annotation reference"/>'
          '<w:uiPriority w:val="99"/><w:semiHidden/><w:unhideWhenUsed/>'
          '<w:rPr><w:sz w:val="16"/><w:szCs w:val="16"/></w:rPr></w:style>');
    }
    if (additions.isEmpty) return;
    final at = xml.lastIndexOf('</w:styles>');
    docx.package.setPartString(
        partName, '${xml.substring(0, at)}$additions${xml.substring(at)}');
  }

  // -- corpo -----------------------------------------------------------------

  /// Um bloco Word vira nó editável, ou `null` quando ainda não sabemos
  /// representá-lo — e nesse caso ele continua vivo nas partes opacas.
  PMNode? _blockToNode(
      WpBlock block, OfficeCompatibilityReport report, String nodeId,
      {required String fromPart, Map? tableText}) {
    switch (block) {
      case WpParagraph():
        return _paragraphToNode(block, nodeId, report, fromPart, tableText: tableText);
      case WpTable():
        return _tableToNode(block, report, nodeId, fromPart);
      case WpPreservedBlock():
        report.add('docx-block-opaque', 'bloco ${block.qname} preservado');
        return schema.node('opaque', {
          officeIdAttribute: nodeId,
          'insert': {'officeXml': block.xml, 'qname': block.qname},
        });
    }
  }

  PMNode _tableToNode(WpTable table, OfficeCompatibilityReport report,
      String nodeId, String fromPart) {
    final textContexts = _tableTextContexts(table);
    final rows = <PMNode>[];
    for (var r = 0; r < table.rows.length; r++) {
      final sourceRow = table.rows[r];
      final cells = <PMNode>[];
      for (var c = 0; c < sourceRow.cells.length; c++) {
        final sourceCell = sourceRow.cells[c];
        final blocks = <PMNode>[];
        for (var b = 0; b < sourceCell.blocks.length; b++) {
          final converted = _blockToNode(
            sourceCell.blocks[b],
            report,
            '$nodeId-r$r-c$c-b$b',
            fromPart: fromPart,
            tableText: textContexts[r][c],
          );
          if (converted != null) {
            blocks.add(_cellBlockWithSource(converted, b));
          }
        }
        cells.add(_tableCellToNode(
          sourceCell,
          sourceRow,
          blocks,
          nodeId,
          r,
          c,
        ));
      }
      rows.add(_tableRowToNode(sourceRow, cells, nodeId, r));
    }
    return _tableFromRows(table, rows, nodeId);
  }

  /// Versão cooperativa da tabela. Parágrafos continuam sendo convertidos
  /// sincronicamente dentro de uma fatia, enquanto linhas/células e tabelas
  /// aninhadas compartilham o mesmo relógio e devolvem o event loop quando o
  /// orçamento expira.
  Future<PMNode> _tableToNodeAsync(
    WpTable table,
    OfficeCompatibilityReport report,
    String nodeId,
    String fromPart,
    _CooperativeImportClock clock,
  ) async {
    final textContexts = _tableTextContexts(table);
    final rows = <PMNode>[];
    for (var r = 0; r < table.rows.length; r++) {
      if (clock.expired) await clock.yieldNow();
      final sourceRow = table.rows[r];
      final cells = <PMNode>[];
      for (var c = 0; c < sourceRow.cells.length; c++) {
        if (clock.expired) await clock.yieldNow();
        final sourceCell = sourceRow.cells[c];
        final blocks = <PMNode>[];
        for (var b = 0; b < sourceCell.blocks.length; b++) {
          if (clock.expired) await clock.yieldNow();
          final sourceBlock = sourceCell.blocks[b];
          final childId = '$nodeId-r$r-c$c-b$b';
          final PMNode? converted;
          if (sourceBlock is WpTable) {
            converted = await _tableToNodeAsync(
              sourceBlock,
              report,
              childId,
              fromPart,
              clock,
            );
          } else {
            converted = _blockToNode(
              sourceBlock,
              report,
              childId,
              fromPart: fromPart,
              tableText: textContexts[r][c],
            );
          }
          if (converted != null) {
            blocks.add(_cellBlockWithSource(converted, b));
          }
        }
        cells.add(_tableCellToNode(
          sourceCell,
          sourceRow,
          blocks,
          nodeId,
          r,
          c,
        ));
        if (clock.expired) await clock.yieldNow();
      }
      rows.add(_tableRowToNode(sourceRow, cells, nodeId, r));
      if (clock.expired) await clock.yieldNow();
    }
    return _tableFromRows(table, rows, nodeId);
  }

  /// Acrescenta a âncora granular do bloco dentro da célula.
  ///
  /// Os campos `source*` são metadados de preservação, não conteúdo do
  /// documento, e por isso são ignorados por [_semanticSignature]. Nós que
  /// não declaram `word` (o escape opaco) já carregam seu XML bruto em
  /// `insert` e não precisam desta âncora adicional.
  PMNode _cellBlockWithSource(PMNode node, int sourceBlockIndex) {
    if (!node.type.attrs.containsKey('word')) return node;
    final word = <String, dynamic>{
      ...?_asMap(node.attrs['word']),
      'sourceBlockIndex': sourceBlockIndex,
    };
    // sourceBlockIndex is one of the reserved preservation keys ignored by
    // semantic signatures.  When `word` is already a map, hashing [node] is
    // bit-identical to hashing a provisional clone with that key.  A null
    // `word`, however, emits a different token stream from a map containing
    // only an ignored key, so that edge case deliberately keeps the clone.
    final signatureNode = node.attrs['word'] is Map
        ? node
        : schema.node(
            node.type.name,
            {...node.attrs, 'word': word},
            node.content,
            node.marks,
          );
    final sourceSignature = _semanticSignature(signatureNode);
    final result = schema.node(
      node.type.name,
      {
        ...node.attrs,
        'word': {
          ...word,
          'sourceSignature': sourceSignature,
        },
      },
      node.content,
      node.marks,
    );
    _signatureContext?.aliasSemantic(result, signatureNode);
    return result;
  }

  PMNode _tableCellToNode(
    WpTableCell sourceCell,
    WpTableRow sourceRow,
    List<PMNode> blocks,
    String nodeId,
    int rowIndex,
    int cellIndex,
  ) {
    if (blocks.isEmpty) {
      blocks.add(schema.node(
          'paragraph',
          {
            officeIdAttribute: '$nodeId-r$rowIndex-c$cellIndex-empty',
          },
          Fragment.empty));
    }
    final tcPr = sourceCell.properties;
    final shadingFill = tcPr?.shading?.fill?.trim();
    final visibleShadingFill = shadingFill == null ||
            shadingFill.isEmpty ||
            shadingFill.toLowerCase() == 'auto'
        ? null
        : (shadingFill.startsWith('#') ? shadingFill : '#$shadingFill');
    final cellPresentation = <String, dynamic>{
      if (tcPr?.width?.value != null) 'widthTwips': tcPr!.width!.value,
      if (tcPr?.gridSpan != null) 'colspan': tcPr!.gridSpan,
      if (tcPr?.vMerge != null) 'vMerge': tcPr!.vMerge,
      if (tcPr?.vAlign != null) 'verticalAlign': tcPr!.vAlign,
      if (visibleShadingFill != null) 'background': visibleShadingFill,
    };
    final cellWord = <String, dynamic>{
      ...?_tableCellPropertiesToJson(tcPr),
      'sourceCellIndex': cellIndex,
    };
    final cellId = '$nodeId-r$rowIndex-c$cellIndex';
    final provisionalCell = schema.node(
      'tableCell',
      {
        officeIdAttribute: cellId,
        'cellId': cellId,
        'cell': cellPresentation.isEmpty ? null : cellPresentation,
        'tag': sourceRow.properties?.tblHeader == true ? 'th' : 'td',
        'word': cellWord,
      },
      Fragment.from(blocks),
    );
    final sourceSignature = _semanticSignature(provisionalCell);
    final result = schema.node(
      'tableCell',
      {
        ...provisionalCell.attrs,
        'word': {
          ...cellWord,
          'sourceSignature': sourceSignature,
        },
      },
      provisionalCell.content,
    );
    _signatureContext?.aliasSemantic(result, provisionalCell);
    return result;
  }

  PMNode _tableRowToNode(
    WpTableRow sourceRow,
    List<PMNode> cells,
    String nodeId,
    int rowIndex,
  ) {
    final rowWord = <String, dynamic>{
      ...?_tableRowPropertiesToJson(sourceRow.properties),
      'sourceRowIndex': rowIndex,
    };
    final provisionalRow = schema.node(
      'tableRow',
      {
        officeIdAttribute: '$nodeId-r$rowIndex',
        'rowId': '$nodeId-r$rowIndex',
        'word': rowWord,
      },
      Fragment.from(cells),
    );
    final sourceSignature = _semanticSignature(provisionalRow);
    final result = schema.node(
      'tableRow',
      {
        ...provisionalRow.attrs,
        'word': {
          ...rowWord,
          'sourceSignature': sourceSignature,
        },
      },
      provisionalRow.content,
    );
    _signatureContext?.aliasSemantic(result, provisionalRow);
    return result;
  }

  /// Resolve import-time text defaults on the logical grid, including spans.
  /// Keep them separate from direct pPr/rPr so saving text does not freeze them.
  List<List<Map?>> _tableTextContexts(WpTable table) {
    final data = _tableStylePresentation(table);
    final style = data == null
        ? null
        : OfficeTableStyle(data, table.properties?.tableLookXml);
    final starts = <List<int>>[];
    var columns = table.gridColumnsTwips.length;
    for (final row in table.rows) {
      var column = row.properties?.gridBefore ?? 0;
      final rowStarts = <int>[];
      for (final cell in row.cells) {
        rowStarts.add(column);
        column += (cell.properties?.gridSpan ?? 1).clamp(1, 10000);
      }
      starts.add(rowStarts);
      column += row.properties?.gridAfter ?? 0;
      if (column > columns) columns = column;
    }
    final result = <List<Map?>>[];
    for (var r = 0; r < table.rows.length; r++) {
      final row = <Map?>[];
      for (var c = 0; c < table.rows[r].cells.length; c++) {
        final cell = table.rows[r].cells[c];
        final column = starts[r][c];
        final span = (cell.properties?.gridSpan ?? 1).clamp(1, 10000);
        var end = r + 1;
        if (cell.properties?.vMerge == 'restart') {
          while (end < table.rows.length) {
            final next = starts[end].indexOf(column);
            if (next < 0) break;
            final nextProperties = table.rows[end].cells[next].properties;
            if (nextProperties?.vMerge != 'continue' ||
                (nextProperties?.gridSpan ?? 1) != span) break;
            end++;
          }
        }
        // Record direct-vs-inherited typography even without a table style:
        // choosing one later must replace document defaults, not freeze them.
        final resolved = style?.cell(
            row: r, rowEnd: end, rows: table.rows.length,
            column: column, columnEnd: column + span, columns: columns) ?? <String, dynamic>{};
        row.add(resolved);
      }
      result.add(row);
    }
    return result;
  }

  Map<String, dynamic>? _tableStylePresentation(WpTable table) =>
      _styles == null ? null : tableStylePresentation(
          _styles!, table.properties?.styleId ?? _styles!.defaultOf('table')?.id);

  /// Shared by import and the table gallery: never flatten this into tcPr/rPr.
  static Map<String, dynamic>? tableStylePresentation(WpStyleSheet styles, String? id) {
    final chain = styles.chainOf(id).where((style) => style.type == 'table');
    if (chain.isEmpty) return null;
    var tableProperties = <String, dynamic>{};
    var cellProperties = <String, dynamic>{};
    final regions = <String, dynamic>{};
    int? rowBandSize;
    int? columnBandSize;
    for (final style in chain) {
      tableProperties = mergeTableStyleProperties(
          tableProperties, _tablePropertiesToJson(style.tableProperties));
      cellProperties = mergeTableStyleProperties(
          cellProperties, _tableCellPropertiesToJson(style.cellProperties));
      cellProperties = mergeTableStyleProperties(cellProperties, {
        'paragraph': _paragraphPropertiesToJson(style.paragraphProperties),
        'run': _runPropertiesToJson(style.runProperties),
      });
      for (final key in {...style.conditionalParagraphs.keys, ...style.conditionalRuns.keys}) {
        regions[key] = mergeTableStyleProperties(regions[key] as Map?, {
          'paragraph': _paragraphPropertiesToJson(style.conditionalParagraphs[key]),
          'run': _runPropertiesToJson(style.conditionalRuns[key]),
        });
      }
      for (final region in style.conditionalCells.entries) {
        regions[region.key] = mergeTableStyleProperties(
            regions[region.key] as Map?, _tableCellPropertiesToJson(region.value));
      }
      rowBandSize = style.rowBandSize ?? rowBandSize;
      columnBandSize = style.columnBandSize ?? columnBandSize;
    }
    return {
      'table': tableProperties,
      'cell': cellProperties,
      'regions': regions,
      if (rowBandSize != null) 'rowBandSize': rowBandSize,
      if (columnBandSize != null) 'columnBandSize': columnBandSize,
    };
  }

  Map<String, dynamic>? _tableTextStyleContext(WpTable table) {
    final styles = _styles;
    if (styles == null) return null;
    final ids = <String>{};
    void include(String? id) {
      for (final style in styles.chainOf(id)) ids.add(style.id);
    }
    include(styles.defaultOf('paragraph')?.id);
    for (final row in table.rows) {
      for (final cell in row.cells) {
        for (final block in cell.blocks) {
          if (block is! WpParagraph) continue;
          include(block.properties?.styleId);
          for (final run in block.allRuns) include(run.properties?.styleId);
        }
      }
    }
    return tableTextStyleContext(styles, ids: ids);
  }

  /// Document defaults and paragraph/character chains for a newly styled table.
  static Map<String, dynamic> tableTextStyleContext(WpStyleSheet styles, {Iterable<String>? ids}) {
    ids ??= styles.byId.keys.where((id) => styles[id]!.type != 'table');
    return {
      'defaultsRun': _runPropertiesToJson(styles.docDefaultsRun),
      'defaultsParagraph': _paragraphPropertiesToJson(styles.docDefaultsParagraph),
      'defaultParagraphStyleId': styles.defaultOf('paragraph')?.id,
      'styles': {for (final id in ids) id: {
        'type': styles[id]!.type,
        'basedOn': styles[id]!.basedOn,
        'isDefault': styles[id]!.isDefault,
        'paragraph': _paragraphPropertiesToJson(styles[id]!.paragraphProperties),
        'run': _runPropertiesToJson(styles[id]!.runProperties),
      }},
    };
  }

  PMNode _tableFromRows(WpTable table, List<PMNode> rows, String nodeId) {
    final stylePresentation = _tableStylePresentation(table);
    final tableWord = <String, dynamic>{
      // Presentation metadata only; the original settings part is preserved.
      'compatibilityMode': _activeFile?.settings.compatibilityMode ?? 12,
      ...?_tablePropertiesToJson(table.properties),
      if (stylePresentation != null) 'stylePresentation': stylePresentation,
      if (_styles != null) 'textStyleContext': _tableTextStyleContext(table),
      if (table.childOrder.isNotEmpty)
        'childOrder': _tableChildOrderToJson(table.childOrder),
    };
    return schema.node(
      'table',
      {
        officeIdAttribute: nodeId,
        'colWidths': table.gridColumnsTwips,
        'word': tableWord.isEmpty ? null : tableWord,
      },
      Fragment.from(rows),
    );
  }

  /// Resolve a apresentação do parágrafo pela cascata do Word.
  ///
  /// A ordem é normativa (ECMA-376): docDefaults, depois a cadeia
  /// `basedOn` do estilo — da RAIZ para a folha, senão o estilo base
  /// sobrescreveria o derivado —, depois a formatação DIRETA, que sempre
  /// ganha. Achatar isso num palpite por nome de estilo faria um "Título 1"
  /// de 14 pt sair com 24.
  ///
  /// O resultado é só APRESENTAÇÃO: a definição original continua intacta
  /// nas partes preservadas, então salvar não substitui o estilo pelo
  /// achatado.
  Map<String, dynamic>? _resolvePresentation(WpParagraph paragraph, {Map? tableText}) {
    final styles = _styles;
    final effectiveStyleId =
        paragraph.properties?.styleId ?? styles?.defaultOf('paragraph')?.id;
    final pPr = _effectiveParagraphProperties(paragraph.properties, tableBase: _paragraphPropertiesFromJson(tableText?['paragraph']));
    final settings = _activeFile?.settings;
    final autoHyphenation =
        settings?.autoHyphenation == true && pPr?.suppressAutoHyphens != true;
    var rPr = _paragraphRunProperties(effectiveStyleId, tableBase: _runPropertiesFromJson(tableText?['run']));
    // With no visible run, Word derives the blank line box from the paragraph
    // mark (`pPr/rPr`). Ignoring it made the 5 pt/10 pt spacer paragraphs in
    // the production TR/ETP fall back to Normal 12 pt and shifted the first
    // tables by up to a full text line. Runs keep their existing cascade; the
    // mark override is deliberately limited to text-empty paragraphs.
    final markRunProperties = paragraph.properties?.markRunProperties;
    if (paragraph.text.isEmpty && markRunProperties != null) {
      rPr = _effectiveRunProperties(rPr, markRunProperties);
    }
    // Sem `w:sz` em toda a cascata (docDefaults, estilos), o tamanho do
    // Word é 10 pt — o padrão do OOXML. Cair no padrão do compositor (12 pt)
    // deixava os modelos antigos da AGU (Normal = Arial sem tamanho) com um
    // terço de páginas a mais.
    final size = rPr?.sizeHalfPoints ?? _wordDefaultSizeHalfPoints;
    final spacing = pPr?.spacing;
    final numPr = pPr?.numPr;
    final numberingIndent = numPr?.numId == null || numPr!.numId == 0
        ? null
        : _activeFile?.numbering.levelOf(numPr.numId!, numPr.ilvl)?.indent;
    WpIndent? indent = pPr?.indent;
    if (numberingIndent != null) {
      final direct = paragraph.properties;
      if (direct?.numPr?.numId != null) {
        // Numeração aplicada DIRETAMENTE no parágrafo: o recuo do nível vence
        // o do estilo (só o recuo direto vence o do nível) — é o que o Word
        // faz. Com a precedência invertida, um estilo "Nível 2" com recuo de
        // 16 cm deixava a lista do TR da SEAD-PI sem largura: uma palavra
        // por linha, 194 páginas em vez de 31. Numeração herdada do estilo
        // continua abaixo do recuo do próprio estilo.
        final styleIndent = _effectiveParagraphProperties(
          direct!.styleId == null ? null : _styleOnly(direct.styleId!),
          tableBase:
              _paragraphPropertiesFromJson(tableText?['paragraph']),
        )?.indent;
        var resolved = styleIndent == null
            ? numberingIndent
            : styleIndent.mergedWith(numberingIndent);
        if (direct.indent != null) resolved = resolved.mergedWith(direct.indent!);
        indent = resolved;
      } else {
        indent = indent == null
            ? numberingIndent
            : numberingIndent.mergedWith(indent);
      }
    }
    return {
      'sizePt': size / 2.0,
      if (rPr?.bold != null) 'bold': rPr!.bold,
      if (rPr?.fontAscii != null || rPr?.fontHAnsi != null)
        'family': rPr!.fontAscii ?? rPr.fontHAnsi,
      if (pPr?.jc != null) 'align': _alignOf(pPr!.jc!),
      if (indent?.leftTwips != null) 'indentTwips': indent!.leftTwips,
      if (indent?.rightTwips != null) 'rightIndentTwips': indent!.rightTwips,
      if (indent?.firstLineTwips != null)
        'firstLineIndentTwips': indent!.firstLineTwips,
      if (indent?.hangingTwips != null)
        'firstLineIndentTwips': -indent!.hangingTwips!,
      if (spacing?.beforeTwips != null)
        'spaceBeforeTwips': spacing!.beforeTwips,
      if (spacing?.afterTwips != null) 'spaceAfterTwips': spacing!.afterTwips,
      if (spacing?.line != null) 'lineTwips': spacing!.line,
      if (spacing?.lineRule != null) 'lineRule': spacing!.lineRule,
      if (pPr?.tabs != null)
        'tabs': [
          for (final tab in pPr!.tabs!)
            {
              'val': tab.val,
              'posTwips': tab.posTwips,
              if (tab.leader != null) 'leader': tab.leader,
            }
        ],
      if (pPr?.keepNext != null) 'keepNext': pPr!.keepNext,
      if (pPr?.keepLines != null) 'keepLines': pPr!.keepLines,
      if (pPr?.pageBreakBefore != null) 'pageBreakBefore': pPr!.pageBreakBefore,
      if (pPr?.widowControl != null) 'widowControl': pPr!.widowControl,
      if (pPr?.contextualSpacing != null)
        'contextualSpacing': pPr!.contextualSpacing,
      if (autoHyphenation) 'autoHyphenation': true,
      if (autoHyphenation)
        'hyphenationZoneTwips': settings!.hyphenationZoneTwips,
      if (effectiveStyleId != null) 'wordStyleId': effectiveStyleId,
    };
  }

  /// Propriedades só com o estilo — para resolver a cascata SEM a
  /// formatação direta.
  /// `w:sz` implícito do OOXML quando nenhum nível da cascata o define.
  static const int _wordDefaultSizeHalfPoints = 20;

  WpParagraphProperties _styleOnly(String styleId) =>
      WpParagraphProperties(styleId: styleId);

  WpParagraphProperties? _effectiveParagraphProperties(
      WpParagraphProperties? direct, {WpParagraphProperties? tableBase}) {
    final styles = _styles;
    if (styles == null) return direct;
    WpParagraphProperties? result = styles.docDefaultsParagraph;
    if (tableBase != null) result = result == null ? tableBase : result.mergedWith(tableBase);
    final styleId = direct?.styleId ?? styles.defaultOf('paragraph')?.id;
    for (final style in _styleChain(styleId, styles)) {
      final value = style.paragraphProperties;
      if (value != null) {
        result = result == null ? value : result.mergedWith(value);
      }
    }
    if (direct != null) {
      result = result == null ? direct : result.mergedWith(direct);
    }
    return result;
  }

  WpRunProperties? _paragraphRunProperties(String? paragraphStyleId, {WpRunProperties? tableBase}) {
    final styles = _styles;
    if (styles == null) return null;
    WpRunProperties? result = styles.docDefaultsRun;
    if (tableBase != null) result = result == null ? tableBase : result.mergedWith(tableBase);
    for (final style in _styleChain(paragraphStyleId, styles)) {
      final value = style.runProperties;
      if (value != null)
        result = result == null ? value : result.mergedWith(value);
    }
    return result;
  }

  WpRunProperties? _effectiveRunProperties(
      WpRunProperties? paragraphBase, WpRunProperties? direct) {
    WpRunProperties? result = paragraphBase;
    final styles = _styles;
    if (styles != null && direct?.styleId != null) {
      for (final style in _styleChain(direct!.styleId, styles)) {
        final value = style.runProperties;
        if (value != null) {
          result = result == null ? value : result.mergedWith(value);
        }
      }
    }
    if (direct != null) {
      result = result == null ? direct : result.mergedWith(direct);
    }
    return result;
  }

  /// A cadeia `basedOn`, da RAIZ para a folha.
  ///
  /// Percorrer na ordem errada faria o estilo base sobrescrever o derivado.
  /// O limite de profundidade não é zelo: `basedOn` cíclico existe em
  /// documentos reais e travaria a importação.
  static List<WpStyle> _styleChain(String? styleId, WpStyleSheet styles) {
    final chain = <WpStyle>[];
    final seen = <String>{};
    var current = styleId;
    while (current != null && seen.add(current) && chain.length < 16) {
      final style = styles.byId[current];
      if (style == null) break;
      chain.add(style);
      current = style.basedOn;
    }
    return chain.reversed.toList();
  }

  static String? _alignOf(String value) => switch (value) {
        'center' => 'center',
        'right' || 'end' => 'right',
        'both' || 'justify' => 'justify',
        'left' || 'start' => 'left',
        _ => null,
      };

  PMNode _paragraphToNode(WpParagraph paragraph, String nodeId,
      OfficeCompatibilityReport report, String fromPart, {Map? tableText}) {
    final inline = <PMNode>[];
    // Ausência de w:pStyle significa o estilo de parágrafo marcado como
    // w:default="1" (normalmente `Normal`), não apenas docDefaults. A
    // apresentação do bloco já seguia essa regra; os marks dos runs também
    // precisam da mesma base ou acabam sobrescrevendo-a com a fonte de
    // docDefaults (Times no ETP real).
    final baseRun = _paragraphRunProperties(
      paragraph.properties?.styleId ?? _styles?.defaultOf('paragraph')?.id,
      tableBase: _runPropertiesFromJson(tableText?['run']),
    );
    final fieldStack = <_FieldProjectionState>[];
    var textBoxIndex = 0;

    void appendText(String value, List<Mark> marks) {
      if (value.isNotEmpty) inline.add(schema.text(value, marks));
    }

    void appendRunMarker(
      String qname,
      String xml,
      List<Mark> marks, {
      String? fieldMarker,
      String? fieldCommand,
    }) {
      inline.add(schema.node(
          'opaqueInline',
          {
            'insert': {
              'qname': qname,
              'officeXml': xml,
              'runContent': true,
              if (fieldMarker != null) 'fieldMarker': fieldMarker,
              if (fieldCommand != null) 'fieldCommand': fieldCommand,
            }
          },
          null,
          marks));
    }

    String textRunContentXml(String value) {
      final preserve = value.trim() != value;
      return preserve
          ? '<w:t xml:space="preserve">${XmlEscape.text(value)}</w:t>'
          : '<w:t>${XmlEscape.text(value)}</w:t>';
    }

    String fieldCharXml(WpFieldChar value) =>
        value.rawXml ??
        '<w:fldChar w:fldCharType="${XmlEscape.attribute(value.fldCharType)}"/>';

    String instructionXml(WpInstrText value) =>
        value.rawXml ??
        '<w:instrText xml:space="preserve">${XmlEscape.text(value.text)}</w:instrText>';

    void appendRun(WpRun run, {String? link}) {
      var marks = _marksOf(run.properties, paragraphBase: baseRun, link: link);
      if (tableText != null) {
        marks = _withTableRunProvenance(marks, run.properties);
      }
      for (final content in run.content) {
        switch (content) {
          case WpText text:
            final field = fieldStack.lastOrNull;
            if (field != null && !field.inResult) {
              // Some producers put field-code text in w:t rather than
              // w:instrText. Keep it structural/invisible, but retain it in
              // the regenerated run sequence.
              field.instruction.write(text.text);
              appendRunMarker('w:t', textRunContentXml(text.text), marks,
                  fieldMarker: 'instruction');
            } else {
              appendText(text.text, marks);
            }
          case WpInstrText instruction:
            final field = fieldStack.lastOrNull;
            if (field != null && !field.inResult) {
              field.instruction.write(instruction.text);
            }
            appendRunMarker('w:instrText', instructionXml(instruction), marks,
                fieldMarker: 'instruction');
          case WpFieldChar char:
            final type = char.fldCharType.toLowerCase();
            switch (type) {
              case 'begin':
                appendRunMarker('w:fldChar', fieldCharXml(char), marks,
                    fieldMarker: 'begin');
                fieldStack.add(_FieldProjectionState());
              case 'separate':
                final field = fieldStack.lastOrNull;
                if (field != null) {
                  field
                    ..command = _fieldCommand(field.instruction.toString())
                    ..inResult = true;
                }
                appendRunMarker('w:fldChar', fieldCharXml(char), marks,
                    fieldMarker: 'separate', fieldCommand: field?.command);
              case 'end':
                appendRunMarker('w:fldChar', fieldCharXml(char), marks,
                    fieldMarker: 'end');
                if (fieldStack.isNotEmpty) fieldStack.removeLast();
              case _:
                appendRunMarker('w:fldChar', fieldCharXml(char), marks,
                    fieldMarker: type);
            }
          case WpDrawing drawing:
            final relId = drawing.embedRelId;
            final bytes = relId == null
                ? null
                : _activeFile!.imageBytes(relId, fromPart: fromPart);
            final contentType = relId == null
                ? null
                : _activeFile!.imageContentType(relId, fromPart: fromPart);
            if (bytes == null) {
              // `r:link` deliberately has no package bytes. Keeping the
              // drawing as a protected run atom means an edit to neighbouring
              // text cannot delete it or its still-live external relation.
              // The same fallback also avoids making an already unresolved
              // embedded drawing disappear merely because its paragraph was
              // regenerated.
              appendRunMarker('w:drawing', drawing.rawXml, marks);
              report.add(
                _drawingLinkRelId(drawing.rawXml) == null
                    ? 'docx-image-missing'
                    : 'docx-image-linked-opaque',
                'drawing sem bytes incorporados preservado em $fromPart',
              );
              continue;
            }
            if (contentType == null ||
                !contentType.toLowerCase().startsWith('image/')) {
              appendRunMarker('w:drawing', drawing.rawXml, marks);
              report.add('docx-image-content-type-missing',
                  'drawing sem MIME de imagem preservado em $fromPart');
              continue;
            }
            final width = drawing.widthEmu == null
                ? null
                : (drawing.widthEmu! / 635).round();
            final height = drawing.heightEmu == null
                ? null
                : (drawing.heightEmu! / 635).round();
            inline.add(schema.node('image', {
              'src': 'data:$contentType;base64,${base64Encode(bytes)}',
              'width': width,
              'height': height,
              'extra': {
                'wordDrawing': drawing.rawXml,
                'wordDrawingInline': drawing.isInline,
              },
            }));
          case WpTabChar _:
            appendText('\t', marks);
          case WpNoBreakHyphen _:
            appendText('-', marks);
          case WpBreak breakValue:
            // A page/column break is an inline atom in OOXML.  Promoting a
            // mid-paragraph page break to pPr/pageBreakBefore changes both
            // its position and its meaning on the next save.
            inline.add(schema.node(
                'hardBreak',
                {
                  'breakType': breakValue.breakType,
                },
                null,
                marks));
          case WpSymbol symbol:
            final code = int.tryParse(symbol.charHex ?? '', radix: 16);
            if (code != null) {
              inline.add(schema.text(_unicodeSymbol(code), marks));
            }
          case WpTextBox textBox:
            final text = textBox.blocks
                .whereType<WpParagraph>()
                .map((block) => block.text)
                .join('\n');
            final textBoxDoc = _textBoxDocument(
              textBox,
              '$nodeId-tb${textBoxIndex++}',
              report,
              fromPart,
            );
            int emuToTwips(int emu) => (emu / 635).round();

            inline.add(schema.node(
                'textBox',
                {
                  'text': text,
                  'textBoxDoc': textBoxDoc?.toJSON(),
                  'textBoxSourceSignature': textBoxDoc == null
                      ? null
                      : OfficeDocxCodec.nodeSignature(textBoxDoc),
                  'width': textBox.extentCxEmu == null
                      ? null
                      : emuToTwips(textBox.extentCxEmu!),
                  'height': textBox.extentCyEmu == null
                      ? null
                      : emuToTwips(textBox.extentCyEmu!),
                  // Defaults definidos pelo DrawingML quando o produtor
                  // omite os atributos de wps:bodyPr: 0.1" nas laterais e
                  // 0.05" em cima/baixo. Snapshots antigos sem estes attrs
                  // continuam com o fallback de layout igual a zero.
                  'insetLeft': emuToTwips(textBox.insetLeftEmu ?? 91440),
                  'insetTop': emuToTwips(textBox.insetTopEmu ?? 45720),
                  'insetRight': emuToTwips(textBox.insetRightEmu ?? 91440),
                  'insetBottom': emuToTwips(textBox.insetBottomEmu ?? 45720),
                  'offsetX': textBox.offsetXEmu == null
                      ? null
                      : emuToTwips(textBox.offsetXEmu!),
                  'offsetY': textBox.offsetYEmu == null
                      ? null
                      : emuToTwips(textBox.offsetYEmu!),
                  'positionHAlign': textBox.positionHAlign,
                  'positionVRelativeFrom': textBox.positionVRelativeFrom,
                  'borderWidth': textBox.borderWidthEmu == null
                      ? null
                      : emuToTwips(textBox.borderWidthEmu!),
                  'borderColor': textBox.borderColorHex == null
                      ? null
                      : '#${textBox.borderColorHex}',
                  'background': textBox.fillColorHex == null
                      ? null
                      : '#${textBox.fillColorHex}',
                  'wrapMode': textBox.wrapMode,
                  'wrapSide': textBox.wrapSide,
                  'wrapDistLeft': textBox.wrapDistLeftEmu == null
                      ? null
                      : emuToTwips(textBox.wrapDistLeftEmu!),
                  'wrapDistTop': textBox.wrapDistTopEmu == null
                      ? null
                      : emuToTwips(textBox.wrapDistTopEmu!),
                  'wrapDistRight': textBox.wrapDistRightEmu == null
                      ? null
                      : emuToTwips(textBox.wrapDistRightEmu!),
                  'wrapDistBottom': textBox.wrapDistBottomEmu == null
                      ? null
                      : emuToTwips(textBox.wrapDistBottomEmu!),
                  'positionHRelativeFrom': textBox.positionHRelativeFrom,
                  'positionVAlign': textBox.positionVAlign,
                  'shape': textBox.shapePreset,
                  'shapePath': textBox.customGeometry,
                  'hasText': textBox.hasText ? null : false,
                  'rotation':
                      textBox.rotationDeg == 0 ? null : textBox.rotationDeg,
                  'flipH': textBox.flipH ? true : null,
                  'flipV': textBox.flipV ? true : null,
                  'lineDash': textBox.lineDash,
                  'headEnd': textBox.headEnd,
                  'tailEnd': textBox.tailEnd,
                  'backgroundAlpha': textBox.fillAlpha,
                  'fontColor': textBox.fontColorHex == null
                      ? null
                      : '#${textBox.fontColorHex}',
                  'verticalAnchor': textBox.verticalAnchor,
                  'textWarp': textBox.textWarp,
                  'autoFit': textBox.autoFit ? true : null,
                  'word': textBox.rawXml,
                },
                null,
                marks));
            // A assinatura da GEOMETRIA como veio do arquivo: é ela que diz
            // à exportação se a forma foi movida, redimensionada ou
            // repintada (e só então o XML preservado é operado).
            final created = inline.removeLast();
            inline.add(created.type.create(
              {
                ...created.attrs,
                'shapeSourceSignature': officeShapeSignature(created.attrs),
              },
              created.content,
              created.marks,
            ));
          case WpPreservedRunContent preserved:
            final footnote = preserved.qname == 'w:footnoteReference'
                ? _footnoteNodeFor(preserved.xml, run.properties, marks, report)
                : preserved.qname == 'w:endnoteReference'
                    ? _footnoteNodeFor(
                        preserved.xml, run.properties, marks, report,
                        endnote: true)
                    : preserved.qname == 'w:commentReference'
                        ? _commentNodeFor(
                            preserved.xml, run.properties, marks, report)
                        : null;
            if (footnote != null) {
              inline.add(footnote);
              continue;
            }
            if (fromPart != _activeFile?.mainPartName &&
                OfficeDocxWatermarks.isWatermarkOnlyParagraph(preserved.xml)) continue;
            inline.add(schema.node(
                'opaqueInline',
                {
                  'insert': {
                    'qname': preserved.qname,
                    'officeXml': preserved.xml,
                    'runContent': true,
                    if (_validatedRenderedPageBreaks &&
                        preserved.qname == 'w:lastRenderedPageBreak')
                      'renderedPageBreakHint': true,
                  }
                },
                null,
                marks));
        }
      }
    }

    void appendSimpleField(WpSimpleField field) {
      // fldSimple is normalized to the equivalent complex sequence. This
      // gives every boundary its own protected PM atom while leaving the
      // cached result as ordinary editable text.
      final properties = field.runs.firstOrNull?.properties;
      final beginXml = StringBuffer('<w:fldChar w:fldCharType="begin"');
      if (field.fieldLockValue != null) {
        beginXml.write(
            ' w:fldLock="${XmlEscape.attribute(field.fieldLockValue!)}"');
      }
      if (field.dirtyValue != null) {
        beginXml.write(' w:dirty="${XmlEscape.attribute(field.dirtyValue!)}"');
      }
      beginXml.write('/>');
      appendRun(WpRun(
          properties: properties,
          content: [WpFieldChar('begin', rawXml: beginXml.toString())]));
      appendRun(WpRun(
          properties: properties, content: [WpInstrText(field.instruction)]));
      appendRun(
          WpRun(properties: properties, content: [WpFieldChar('separate')]));
      for (final run in field.runs) {
        appendRun(run);
      }
      appendRun(WpRun(properties: properties, content: [WpFieldChar('end')]));
    }

    for (final child in paragraph.inlines) {
      switch (child) {
        case WpRun run:
          appendRun(run);
        case WpHyperlink link:
          final href = link.anchor != null
              ? '#${link.anchor}'
              : link.relId == null
                  ? null
                  : _activeFile?.hyperlinkUrl(link.relId!, fromPart: fromPart);
          for (final run in link.runs) {
            appendRun(run, link: href);
          }
        case WpSimpleField field:
          appendSimpleField(field);
        case WpPreservedInline preserved:
          inline.add(schema.node('opaqueInline', {
            'insert': {
              'qname': preserved.qname,
              'officeXml': preserved.xml,
            }
          }));
      }
    }
    final effectiveParagraph =
        _effectiveParagraphProperties(paragraph.properties, tableBase: _paragraphPropertiesFromJson(tableText?['paragraph']));
    final outline = effectiveParagraph?.outlineLvl;
    final level = outline != null
        ? (outline >= 0 && outline < 6 ? outline + 1 : null)
        : _headingLevelOf(paragraph.properties?.styleId);
    final listNumPr = effectiveParagraph?.numPr;
    final listKind = _listKindOf(listNumPr);
    final presentation = _resolvePresentation(paragraph, tableText: tableText);
    // O rótulo é PROJEÇÃO: vai para `style.marker`, não para o texto. Se
    // virasse texto, editar o parágrafo o corromperia e salvar gravaria o
    // número literal por cima da numeração automática do Word.
    final label = _counter?.labelFor(WpParagraph(
      properties: effectiveParagraph,
      inlines: paragraph.inlines,
    ));
    final markerSuffix = listNumPr?.numId == null || listNumPr!.numId == 0
        ? null
        : _activeFile?.numbering
            .levelOf(listNumPr.numId!, listNumPr.ilvl)
            ?.suffix;
    // O `sectPr` do parágrafo ENCERRA a seção corrente. Registrar aqui,
    // durante a travessia, é o que mantém a ORDEM das seções — e a ordem é
    // o que liga cada geometria ao trecho certo do documento.
    final sectionBreak = paragraph.properties?.sectionBreak;
    if (sectionBreak != null) _sectionBreaks.add(sectionBreak);

    final resolved = <String, dynamic>{
      ...?presentation,
      if (label != null && label.isNotEmpty) 'marker': label,
      if (label != null && label.isNotEmpty && markerSuffix != null)
        'markerSuffix': markerSuffix,
      if (_validatedRenderedPageBreakNodeIds.contains(nodeId))
        'renderedPageBreakBefore': true,
      if (sectionBreak != null) 'sectionBreak': true,
    };
    if (level != null) {
      return schema.node(
          'heading',
          {
            officeIdAttribute: nodeId,
            'level': level,
            'style': resolved.isEmpty ? null : resolved,
            'word': tableText == null ? _paragraphWordToJson(paragraph) : {
              ...?_paragraphWordToJson(paragraph),
              'tableParagraphBaseline': resolved,
              'tableTextRegion': tableTextRegion(tableText),
              'tableParagraphStyleId': paragraph.properties?.styleId ?? _styles?.defaultOf('paragraph')?.id,
            },
          },
          Fragment.from(inline));
    }
    if (listKind != null) {
      return schema.node(
          'listItem',
          {
            officeIdAttribute: nodeId,
            'kind': listKind,
            'indent': listNumPr?.ilvl,
            'style': resolved.isEmpty ? null : resolved,
            'word': tableText == null ? _paragraphWordToJson(paragraph) : {
              ...?_paragraphWordToJson(paragraph),
              'tableParagraphBaseline': resolved,
              'tableTextRegion': tableTextRegion(tableText),
              'tableParagraphStyleId': paragraph.properties?.styleId ?? _styles?.defaultOf('paragraph')?.id,
            },
          },
          Fragment.from(inline));
    }
    return schema.node(
        'paragraph',
        {
          officeIdAttribute: nodeId,
          'style': resolved.isEmpty ? null : resolved,
          'word': tableText == null ? _paragraphWordToJson(paragraph) : {
              ...?_paragraphWordToJson(paragraph),
              'tableParagraphBaseline': resolved,
              'tableTextRegion': tableTextRegion(tableText),
              'tableParagraphStyleId': paragraph.properties?.styleId ?? _styles?.defaultOf('paragraph')?.id,
            },
        },
        Fragment.from(inline));
  }

  /// Converte o conteúdo interno de uma caixa de texto numa árvore PM
  /// destacada. Ela é uma projeção edit-ready, mas ainda não substitui o XML
  /// bruto no save: a regeneração segura do DrawingML pertence à etapa B.
  ///
  /// A travessia não pode avançar a numeração nem registrar seções do fluxo
  /// externo. Esses dois estados são deliberadamente isolados e restaurados.
  PMNode? _textBoxDocument(
    WpTextBox textBox,
    String nodeId,
    OfficeCompatibilityReport report,
    String fromPart,
  ) {
    if (textBox.blocks.isEmpty) return null;
    final outerCounter = _counter;
    final outerSectionCount = _sectionBreaks.length;
    _counter = null;
    try {
      final blocks = <PMNode>[];
      for (var i = 0; i < textBox.blocks.length; i++) {
        final block = _blockToNode(
          textBox.blocks[i],
          report,
          '$nodeId-b$i',
          fromPart: fromPart,
        );
        if (block != null) blocks.add(block);
      }
      return blocks.isEmpty
          ? null
          : schema.node('doc', null, Fragment.from(blocks));
    } finally {
      _counter = outerCounter;
      if (_sectionBreaks.length > outerSectionCount) {
        _sectionBreaks.removeRange(outerSectionCount, _sectionBreaks.length);
      }
    }
  }

  /// Semantic list kind for an OOXML numbering reference. Unknown custom
  /// formats remain ordered instead of silently becoming plain paragraphs;
  /// the original numPr/numbering part still carries the exact format.
  String? _listKindOf(WpNumPr? numPr) {
    final numId = numPr?.numId;
    if (numId == null || numId == 0) return null;
    final level = _activeFile?.numbering.levelOf(numId, numPr!.ilvl);
    if (level == null || level.numFmt == 'none') return null;
    return level.numFmt == 'bullet' ? 'bullet' : 'ordered';
  }

  List<Mark> _marksOf(WpRunProperties? properties,
      {WpRunProperties? paragraphBase, String? link}) {
    final effective = _effectiveRunProperties(paragraphBase, properties);
    if (effective == null && link == null) return const [];
    final marks = <Mark>[];
    void add(String name, bool? on) {
      if (on != true) return;
      final type = schema.marks[name];
      if (type != null) marks.add(type.create());
    }

    add('bold', effective?.bold);
    add('italic', effective?.italic);
    add('strike', effective?.strike);
    if (effective?.underline != null && effective!.underline != 'none') {
      final type = schema.marks['underline'];
      if (type != null) marks.add(type.create());
    }
    final family = effective?.fontAscii ?? effective?.fontHAnsi;
    if (family != null) {
      marks.add(schema.marks['font']!.create({'value': family}));
    }
    if (effective?.sizeHalfPoints != null) {
      marks.add(schema.marks['size']!
          .create({'value': '${effective!.sizeHalfPoints! / 2}pt'}));
    }
    if (effective?.spacingTwips != null) {
      marks.add(schema.marks['letterSpacing']!
          .create({'twips': effective!.spacingTwips}));
    }
    if (effective?.color != null && effective!.color != 'auto') {
      marks
          .add(schema.marks['color']!.create({'value': '#${effective.color}'}));
    }
    final effects = effective?.textEffectsXml;
    final effectType = schema.marks['textEffect'];
    if (effects != null && effectType != null) {
      marks.add(effectType.create({
        'value': {
          'xml': effects,
          ...?resolveTextEffects(
              effects, _activeFile?.theme ?? DrawingTheme.office),
        }
      }));
    }
    final background =
        _highlightColor(effective?.highlight) ?? effective?.shading?.fill;
    if (background != null && background != 'auto') {
      marks.add(schema.marks['background']!.create({'value': '#$background'}));
    }
    if (effective?.vertAlign != null && effective!.vertAlign != 'baseline') {
      marks.add(schema.marks['script']!.create({
        'value': effective.vertAlign == 'superscript' ? 'super' : 'sub',
      }));
    }
    if (link != null && link.isNotEmpty) {
      marks.add(schema.marks['link']!.create({'href': link}));
    }
    final opaque = <String, dynamic>{
      if (properties?.bold == false || (paragraphBase?.bold == true && effective?.bold == false)) 'wordBold': false,
      if (properties?.italic == false || (paragraphBase?.italic == true && effective?.italic == false)) 'wordItalic': false,
      if (properties?.strike == false || (paragraphBase?.strike == true && effective?.strike == false)) 'wordStrike': false,
      if (properties?.underline == 'none') 'wordUnderline': false,
      if (effective?.styleId != null) 'wordStyleId': effective!.styleId,
      if (effective?.caps != null) 'wordCaps': effective!.caps,
      if (effective?.smallCaps != null) 'wordSmallCaps': effective!.smallCaps,
      if (effective?.highlight != null) 'wordHighlight': effective!.highlight,
      // Estes dois campos sao preservacao DIRETA do rPr do run. Usar
      // [effective] aqui materializaria valores herdados do estilo.
      if (properties?.fontEastAsia != null)
        'wordFontEastAsia': properties!.fontEastAsia,
      if (properties?.boldCs != null) 'wordBoldCs': properties!.boldCs,
    };
    if (opaque.isNotEmpty) {
      marks.add(schema.marks['opaqueAttrs']!.create({'attrs': opaque}));
    }
    return marks;
  }

  List<Mark> _withTableRunProvenance(List<Mark> marks, WpRunProperties? direct) {
    final attrs = <String, dynamic>{};
    for (final mark in marks) {
      if (mark.type.name == 'opaqueAttrs' && mark.attrs['attrs'] is Map) {
        attrs.addAll(Map<String, dynamic>.from(mark.attrs['attrs'] as Map));
      }
    }
    attrs['tableRunSource'] = _runPropertiesToJson(direct) ?? <String, dynamic>{};
    attrs['tableRunBaseline'] =
        _runPropertiesToJson(_rawRunPropertiesFromMarks(marks)) ?? <String, dynamic>{};
    return [
      for (final mark in marks) if (mark.type.name != 'opaqueAttrs') mark,
      schema.marks['opaqueAttrs']!.create({'attrs': attrs}),
    ];
  }

  Map? _projectionStyleContext;
  WpStyleSheet? _projectionStyles;

  /// Refresh inherited typography without replacing text, atoms or identities.
  /// The caller supplies the current logical cell region and the table's small
  /// style context. Direct edits are recovered from their previous baseline.
  PMNode reprojectTableParagraph(PMNode node, Map region, Map styleContext) {
    if (!identical(_projectionStyleContext, styleContext) ||
        !identical(_projectionStyles, _styles)) {
      _projectionStyleContext = styleContext;
      final definitions = _asMap(styleContext['styles']) ?? const {};
      _styles = WpStyleSheet(
        docDefaultsRun: _runPropertiesFromJson(styleContext['defaultsRun']),
        docDefaultsParagraph: _paragraphPropertiesFromJson(styleContext['defaultsParagraph']),
        byId: {for (final entry in definitions.entries)
          entry.key: WpStyle(
            id: entry.key,
            type: '${(entry.value as Map)['type']}',
            basedOn: (entry.value as Map)['basedOn'] as String?,
            isDefault: (entry.value as Map)['isDefault'] == true,
            paragraphProperties: _paragraphPropertiesFromJson((entry.value as Map)['paragraph']),
            runProperties: _runPropertiesFromJson((entry.value as Map)['run']),
          )},
      );
      _projectionStyles = _styles;
    }
    final oldWord = _asMap(node.attrs['word']) ?? <String, dynamic>{};
    final directStyle = _directTablePresentation(node) ?? <String, dynamic>{};
    final pPr = _paragraphPropertiesWithPresentation(
        _paragraphPropertiesFromJson(oldWord), directStyle, node.attrs['align']);
    final paragraphStyleId = pPr?.styleId ?? _styles?.defaultOf('paragraph')?.id;
    final baseRun = _paragraphRunProperties(paragraphStyleId,
        tableBase: _runPropertiesFromJson(region['run']));
    final blockRun = _presentationRunOverrides(node, preserveTableInheritance: true);
    final runBase = blockRun == null ? baseRun
        : baseRun == null ? blockRun : baseRun.mergedWith(blockRun);
    const projectedMarks = {
      'bold', 'italic', 'strike', 'underline', 'font', 'size', 'letterSpacing',
      'color', 'background', 'script', 'opaqueAttrs',
    };
    const projectedOpaque = {
      'wordBold', 'wordItalic', 'wordStrike', 'wordUnderline', 'wordStyleId',
      'wordCaps', 'wordSmallCaps', 'wordHighlight', 'wordFontEastAsia', 'wordBoldCs',
      'tableRunSource', 'tableRunBaseline',
    };
    final children = <PMNode>[];
    node.content.forEach((child, offset, index) {
      if (!child.isText) {
        children.add(child);
        return;
      }
      final direct = _runPropertiesFromMarks(child.marks);
      final extra = <String, dynamic>{};
      for (final mark in child.marks) {
        if (mark.type.name == 'opaqueAttrs') {
          final data = _asMap(mark.attrs['attrs']);
          if (data != null) extra.addAll({for (final entry in data.entries)
            if (!projectedOpaque.contains(entry.key)) entry.key: entry.value});
        }
      }
      var marks = _marksOf(direct, paragraphBase: runBase);
      final opaque = marks.where((mark) => mark.type.name == 'opaqueAttrs').firstOrNull;
      extra.addAll(_asMap(opaque?.attrs['attrs']) ?? const {});
      marks = [
        for (final mark in child.marks) if (!projectedMarks.contains(mark.type.name)) mark,
        for (final mark in marks) if (mark.type.name != 'opaqueAttrs') mark,
        if (extra.isNotEmpty) schema.marks['opaqueAttrs']!.create({'attrs': extra}),
      ];
      children.add(child.mark(_withTableRunProvenance(marks, direct)));
    });
    final paragraph = WpParagraph(properties: pPr,
        inlines: node.textContent.isEmpty ? [] : [WpRun(content: [WpText('x')])]);
    final resolved = _resolvePresentation(paragraph, tableText: region) ?? <String, dynamic>{};
    final prior = _asMap(node.attrs['style']) ?? const {};
    final baseline = _asMap(oldWord['tableParagraphBaseline']) ?? const {};
    final presentation = <String, dynamic>{
      // Keep markers, section boundaries and other non-typographic projection.
      for (final entry in prior.entries)
        if (!baseline.containsKey(entry.key)) entry.key: entry.value,
      for (final key in ['marker', 'markerSuffix', 'renderedPageBreakBefore', 'sectionBreak'])
        if (prior.containsKey(key)) key: prior[key],
      ...resolved,
      if (blockRun?.fontAscii != null) 'family': blockRun!.fontAscii,
      if (blockRun?.sizeHalfPoints != null) 'sizePt': blockRun!.sizeHalfPoints! / 2.0,
      if (blockRun?.bold != null) 'bold': blockRun!.bold,
      ...directStyle,
    };
    return node.type.create({
      ...node.attrs,
      'style': presentation,
      'word': {
        ...oldWord,
        ...?_paragraphPropertiesToJson(pPr),
        'tableParagraphBaseline': presentation,
        if (blockRun != null) 'tableBlockRunOverrides': _runPropertiesToJson(blockRun),
        'tableTextRegion': tableTextRegion(region),
        'tableParagraphStyleId': paragraphStyleId,
      },
    }, Fragment.from(children), node.marks);
  }

  /// Only typography affects the editable text projection, not cell shading.
  static Map<String, dynamic> tableTextRegion(Map region) => {
    if (region['paragraph'] is Map) 'paragraph': region['paragraph'],
    if (region['run'] is Map) 'run': region['run'],
  };

  /// First field-code command, without substring heuristics. PAGE and
  /// NUMPAGES are dynamic; PAGEREF must remain a distinct command.
  static String? _fieldCommand(String instruction) {
    final match =
        RegExp(r'^\s*([A-Za-z][A-Za-z0-9_-]*)\b', caseSensitive: false)
            .firstMatch(instruction);
    return match?.group(1)?.toUpperCase();
  }

  static String? _highlightColor(String? value) => switch (value) {
        'yellow' => 'FFFF00',
        'green' => '00FF00',
        'cyan' => '00FFFF',
        'magenta' => 'FF00FF',
        'blue' => '0000FF',
        'red' => 'FF0000',
        'darkBlue' => '000080',
        'darkCyan' => '008080',
        'darkGreen' => '008000',
        'darkMagenta' => '800080',
        'darkRed' => '800000',
        'darkYellow' => '808000',
        'darkGray' => '808080',
        'lightGray' => 'C0C0C0',
        'black' => '000000',
        _ => null,
      };

  static String _unicodeSymbol(int code) => switch (code) {
        0xF0B7 || 0x00B7 => '•',
        0xF0A7 || 0x00A7 => '■',
        0xF06F || 0x006F => '○',
        0xF0FC => '✓',
        0xF0D8 => '➢',
        _ => String.fromCharCode(code),
      };

  /// `Heading1`, `Ttulo2`, `heading 3`… — o Word usa nomes variados por
  /// idioma, então o que identifica é o dígito no fim do styleId.
  static int? _headingLevelOf(String? styleId) {
    if (styleId == null) return null;
    final lower = styleId.toLowerCase();
    if (!lower.contains('heading') &&
        !lower.contains('titulo') &&
        !lower.contains('ttulo')) {
      return null;
    }
    final digits = RegExp(r'(\d+)').firstMatch(lower)?.group(1);
    final level = int.tryParse(digits ?? '');
    if (level == null || level < 1 || level > 6) return null;
    return level;
  }

  static Future<Map<String, dynamic>> _nodeToJsonAsync(
      PMNode node, _CooperativeImportClock clock) async {
    Map<String, dynamic> jsonOf(PMNode value) {
      final json = <String, dynamic>{'type': value.type.name};
      if (value.attrs.isNotEmpty) json['attrs'] = value.attrs;
      if (value.childCount > 0) json['content'] = <dynamic>[];
      if (value.marks.isNotEmpty) {
        json['marks'] = [for (final mark in value.marks) mark.toJSON()];
      }
      final text = value.text;
      if (text != null) json['text'] = text;
      return json;
    }

    final root = jsonOf(node);
    final stack = <_NodeJsonFrame>[_NodeJsonFrame(node, root)];
    while (stack.isNotEmpty) {
      if (clock.expired) await clock.yieldNow();
      final frame = stack.last;
      if (frame.nextChild >= frame.node.childCount) {
        stack.removeLast();
        continue;
      }
      final child = frame.node.child(frame.nextChild++);
      final childJson = jsonOf(child);
      (frame.json['content'] as List<dynamic>).add(childJson);
      if (child.childCount > 0) {
        stack.add(_NodeJsonFrame(child, childJson));
      }
    }
    return root;
  }

  Future<String> _nodeSignatureAsync(
    PMNode node, {
    required bool ignoreSourceSignature,
    required _CooperativeImportClock clock,
  }) =>
      (_signatureContext ?? _SignatureContext()).signatureAsync(
        node,
        ignoreSourceSignature: ignoreSourceSignature,
        clock: clock,
      );

  String _nodeSignature(PMNode node) =>
      (_signatureContext ?? _SignatureContext()).signatureSync(
        node,
        ignoreSourceSignature: false,
      );

  /// Assinatura de um nó da árvore — a chave que decide entre reusar o XML
  /// original e regenerá-lo.
  ///
  /// É calculada SEMPRE a partir do nó, nunca do bloco Word, nos dois
  /// lados da comparação. Se cada ponta computasse a sua, a igualdade
  /// passaria a depender de dois mapeamentos concordarem, e a divergência
  /// apareceria como "o Word perdeu minha formatação" em vez de como bug.
  ///
  /// Inclui as MARCAS: aplicar negrito sem mudar o texto é uma edição, e
  /// uma assinatura só de texto a deixaria passar despercebida.
  static String nodeSignature(PMNode node) => _SignatureContext().signatureSync(
        node,
        ignoreSourceSignature: false,
      );

  String _semanticSignature(PMNode node) =>
      (_signatureContext ?? _SignatureContext()).signatureSync(
        node,
        ignoreSourceSignature: true,
      );
}


/// O vocabulário OOXML de um tipo de nota.
final class _NoteVocabulary {
  const _NoteVocabulary._(this.endnote);

  static _NoteVocabulary of(bool endnote) =>
      endnote ? const _NoteVocabulary._(true) : const _NoteVocabulary._(false);

  final bool endnote;

  String get element => endnote ? 'w:endnote' : 'w:footnote';
  String get root => endnote ? 'w:endnotes' : 'w:footnotes';
  String get reference => endnote ? 'w:endnoteReference' : 'w:footnoteReference';
  String get relType => endnote ? RelType.endnotes : RelType.footnotes;
  String get part => endnote ? 'endnotes' : 'footnotes';
}
