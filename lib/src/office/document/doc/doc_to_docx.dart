// Conversão de um documento HWPF (Word 97–2003) em pacote DOCX.
//
// O percurso do documento segue o `AbstractWordConverter` do POI
// (seções → parágrafos/tabelas → runs → caracteres especiais e campos),
// mas a saída é WordprocessingML: o importador DOCX do editor faz o resto.
// Nada é descartado em silêncio: todo recurso que não vira OOXML entra na
// lista de avisos do resultado.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../zip/zip_archive.dart';
import 'doc_exception.dart';
import 'docx_xml.dart';
import 'hwpf/hwpf_document.dart';
import 'hwpf/list_tables.dart';
import 'hwpf/office_art.dart';
import 'hwpf/properties.dart';
import 'shape_xml.dart';
import 'hwpf/sprm_uncompressors.dart';
import 'hwpf/stylesheet.dart';

/// Resultado da conversão `.doc` → `.docx`.
class DocToDocxResult {
  /// Pacote DOCX gerado.
  final Uint8List docx;

  /// Recursos do `.doc` que não foram convertidos (ou foram aproximados),
  /// em português, um por linha.
  final List<String> warnings;

  const DocToDocxResult(this.docx, this.warnings);
}

/// Converte os bytes de um `.doc` em DOCX.
DocToDocxResult convertHwpfToDocx(Uint8List bytes) {
  try {
    return _Converter(HwpfDocument.open(bytes)).run();
  } on DocConversionException {
    rethrow;
  } on FormatException catch (e) {
    throw DocConversionException(DocErrorKind.corrupt, e.message);
  } on RangeError catch (e) {
    throw DocConversionException(
        DocErrorKind.corrupt, 'Estrutura fora dos limites: ${e.message}');
  } on StateError catch (e) {
    throw DocConversionException(DocErrorKind.corrupt, e.message);
  }
}

const _nsW = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _nsR = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _nsWp = 'http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing';
const _nsA = 'http://schemas.openxmlformats.org/drawingml/2006/main';
const _nsPic = 'http://schemas.openxmlformats.org/drawingml/2006/picture';
const _nsMc = 'http://schemas.openxmlformats.org/markup-compatibility/2006';
const _nsWps = 'http://schemas.microsoft.com/office/word/2010/wordprocessingShape';
const _relBase ='http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _rootNs = 'xmlns:w="$_nsW" xmlns:r="$_nsR" xmlns:wp="$_nsWp" '
    'xmlns:a="$_nsA" xmlns:pic="$_nsPic"';

/// Uma parte XML com seus relacionamentos.
class _Part {
  final String name;
  final List<(String id, String type, String target, bool external)> rels = [];

  _Part(this.name);

  String addRel(String type, String target, {bool external = false}) {
    for (final rel in rels) {
      if (rel.$2 == type && rel.$3 == target && rel.$4 == external) return rel.$1;
    }
    final id = 'rId${rels.length + 1}';
    rels.add((id, type, target, external));
    return id;
  }

  String relsXml() {
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
    for (final (id, type, target, external) in rels) {
      b.write('<Relationship Id="$id" Type="$_relBase/$type" Target="${attr(target)}"'
          '${external ? ' TargetMode="External"' : ''}/>');
    }
    b.write('</Relationships>');
    return b.toString();
  }
}

/// Estado de um campo aberto (0x13 … 0x14 … 0x15).
class _Field {
  bool inInstruction = true;

  /// Campo HYPERLINK convertido em `w:hyperlink`: o código é descartado e o
  /// resultado fica dentro do elemento.
  final bool hyperlink;

  _Field({this.hyperlink = false});
}

/// Estado por história (documento, cabeçalho, nota…).
class _Story {
  final _Part part;

  /// Desenhos: 0 documento principal, 1 cabeçalhos.
  final int drawingLabel;

  /// CP inicial do subdocumento (para FSPA de cabeçalho).
  final int subdocStart;
  final bool isMain;

  /// História de um comentário (subdocumento de anotações).
  final bool isComment;
  final List<_Field> fields = [];

  /// Fim (exclusivo, sem a marca) do parágrafo em escrita.
  int paragraphEnd = 0;

  _Story(this.part, this.drawingLabel, this.subdocStart,
      {this.isMain = false, this.isComment = false});
}

/// Acumula `w:r` consecutivos com o mesmo `w:rPr`.
class _RunSink {
  final StringBuffer out = StringBuffer();
  String? _rPr;
  final StringBuffer _content = StringBuffer();
  final StringBuffer _text = StringBuffer();
  bool _instr = false;

  void _flushText() {
    if (_text.isEmpty) return;
    final tag = _instr ? 'w:instrText' : 'w:t';
    _content.write('<$tag xml:space="preserve">${xmlText(_text.toString())}</$tag>');
    _text.clear();
  }

  void _close() {
    _flushText();
    if (_rPr != null && _content.isNotEmpty) {
      out.write('<w:r>$_rPr$_content</w:r>');
    }
    _content.clear();
    _rPr = null;
  }

  void text(String rPr, String value, {bool instruction = false}) {
    if (_rPr != rPr || _instr != instruction) {
      if (_rPr != rPr) {
        _close();
      } else {
        _flushText();
      }
      _rPr = rPr;
      _instr = instruction;
    }
    _text.write(value);
  }

  void element(String rPr, String xml) {
    if (_rPr != rPr) {
      _close();
      _rPr = rPr;
    } else {
      _flushText();
    }
    _content.write(xml);
  }

  /// Conteúdo fora de `w:r` (bookmarks).
  void raw(String xml) {
    _close();
    out.write(xml);
  }

  String finish() {
    _close();
    return out.toString();
  }
}

/// Escapa texto para `w:t`, descartando caracteres de controle inválidos
/// em XML 1.0.
String xmlText(String value) {
  final b = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    final c = value.codeUnitAt(i);
    switch (c) {
      case 0x26:
        b.write('&amp;');
      case 0x3c:
        b.write('&lt;');
      case 0x3e:
        b.write('&gt;');
      default:
        if (c < 0x20 && c != 0x09) continue;
        if (c == 0xFFFE || c == 0xFFFF) continue;
        b.writeCharCode(c);
    }
  }
  return b.toString();
}

/// Retângulo em twips (left, top, right, bottom).
class _Box {
  final int left;
  final int top;
  final int right;
  final int bottom;

  const _Box(this.left, this.top, this.right, this.bottom);

  int get width => right - left;
  int get height => bottom - top;

  /// Com left <= right e top <= bottom.
  _Box get normalized => _Box(
        left < right ? left : right,
        top < bottom ? top : bottom,
        left < right ? right : left,
        top < bottom ? bottom : top,
      );

  /// Largura e altura trocadas em volta do centro (âncora de forma girada
  /// entre 45° e 135°, ver [anchorIsSwapped]).
  _Box get swapped {
    final cx2 = left + right;
    final cy2 = top + bottom;
    final w = width;
    final h = height;
    final l = ((cx2 - h) / 2).round();
    final t = ((cy2 - w) / 2).round();
    return _Box(l, t, l + h, t + w);
  }
}

/// Forma pronta para emitir: FSPA (âncora/quebra), cabeçalho FSP,
/// propriedades e retângulo final (twips, sem rotação).
class _PlacedShape {
  final Fspa fspa;
  final ShapeHeader header;
  final ArtProps props;
  final _Box box;

  const _PlacedShape(this.fspa, this.header, this.props, this.box);
}

class _Converter {
  final HwpfDocument doc;
  late final String text = doc.text;

  final Map<String, int> _warnings = {};
  final Map<String, Uint8List> _media = {};
  final Map<String, String> _mediaByKey = {};
  final Map<String, String> _contentDefaults = {};
  final List<(String partName, String xml, String contentType)> _extraParts = [];
  final Map<int, String> _styleIds = {};
  int _drawingId = 1;
  int _headerCount = 0;
  int _footerCount = 0;

  // Notas: CP da referência → (é nota de fim?, índice).
  final Map<int, (bool, int)> _noteRefs = {};

  // Bookmarks do documento principal.
  final Map<int, List<int>> _bookmarkStarts = {};
  final Map<int, List<int>> _bookmarkEnds = {};
  final Set<int> _openBookmarks = {};

  // Comentários: CP da referência → índice; faixas por CP de início/fim.
  final Map<int, int> _commentRefs = {};
  final Map<int, List<int>> _commentStarts = {};
  final Map<int, List<int>> _commentEnds = {};
  final Set<int> _startedComments = {};
  final Set<int> _openComments = {};

  _Converter(this.doc);

  void warn(String message, [int count = 1]) {
    _warnings.update(message, (v) => v + count, ifAbsent: () => count);
  }

  List<String> get _warningList => [
        for (final entry in _warnings.entries)
          entry.key.replaceAll('{n}', '${entry.value}'),
      ];

  // ---------------------------------------------------------------------------
  // Pacote
  // ---------------------------------------------------------------------------

  DocToDocxResult run() {
    final fib = doc.fib;
    _collectGlobalWarnings();
    _assignStyleIds();
    for (var i = 0; i < doc.footnotes.references.length; i++) {
      _noteRefs[doc.footnotes.references[i].cp] = (false, i);
    }
    for (var i = 0; i < doc.endnotes.references.length; i++) {
      _noteRefs[doc.endnotes.references[i].cp] = (true, i);
    }
    for (var i = 0; i < doc.bookmarks.length; i++) {
      final bk = doc.bookmarks[i];
      if (bk.start < 0 || bk.start > fib.ccpText) continue;
      _bookmarkStarts.putIfAbsent(bk.start, () => []).add(i);
      _bookmarkEnds.putIfAbsent(bk.end.clamp(bk.start, fib.ccpText), () => []).add(i);
    }
    final annotations = doc.annotations.annotations;
    for (var i = 0; i < annotations.length; i++) {
      final a = annotations[i];
      _commentRefs[a.refCp] = i;
      final start = a.rangeStart;
      final end = a.rangeEnd;
      if (start != null && end != null && start >= 0 && start <= end &&
          end <= fib.ccpText) {
        _commentStarts.putIfAbsent(start, () => []).add(i);
        _commentEnds.putIfAbsent(end, () => []).add(i);
      }
    }

    final documentPart = _Part('word/document.xml');
    final body = _writeBody(documentPart);
    final documentXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document $_rootNs><w:body>$body</w:body></w:document>';

    final hasFootnotes = doc.footnotes.references.isNotEmpty;
    final hasEndnotes = doc.endnotes.references.isNotEmpty;
    final archive = ZipArchive();
    final overrides = <String, String>{};

    documentPart.addRel('styles', 'styles.xml');
    documentPart.addRel('settings', 'settings.xml');
    documentPart.addRel('fontTable', 'fontTable.xml');
    overrides['/word/document.xml'] =
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml';
    overrides['/word/styles.xml'] =
        'application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml';
    overrides['/word/settings.xml'] =
        'application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml';
    overrides['/word/fontTable.xml'] =
        'application/vnd.openxmlformats-officedocument.wordprocessingml.fontTable+xml';

    if (doc.lists.overrides.isNotEmpty) {
      documentPart.addRel('numbering', 'numbering.xml');
      archive.setFile('word/numbering.xml', utf8.encode(_numberingXml()));
      overrides['/word/numbering.xml'] =
          'application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml';
    }
    if (hasFootnotes) {
      final part = _Part('word/footnotes.xml');
      archive.setFile('word/footnotes.xml', utf8.encode(_notesXml(part, false)));
      _writeRels(archive, part);
      documentPart.addRel('footnotes', 'footnotes.xml');
      overrides['/word/footnotes.xml'] =
          'application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml';
    }
    if (hasEndnotes) {
      final part = _Part('word/endnotes.xml');
      archive.setFile('word/endnotes.xml', utf8.encode(_notesXml(part, true)));
      _writeRels(archive, part);
      documentPart.addRel('endnotes', 'endnotes.xml');
      overrides['/word/endnotes.xml'] =
          'application/vnd.openxmlformats-officedocument.wordprocessingml.endnotes+xml';
    }
    if (annotations.isNotEmpty) {
      final part = _Part('word/comments.xml');
      archive.setFile('word/comments.xml', utf8.encode(_commentsXml(part)));
      _writeRels(archive, part);
      documentPart.addRel('comments', 'comments.xml');
      overrides['/word/comments.xml'] =
          'application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml';
    }
    _warnOrphanTextBoxes();
    for (final (name, xml, type) in _extraParts) {
      archive.setFile(name, utf8.encode(xml));
      overrides['/$name'] = type;
    }

    archive.setFile('word/document.xml', utf8.encode(documentXml));
    archive.setFile('word/styles.xml', utf8.encode(_stylesXml()));
    archive.setFile('word/settings.xml',
        utf8.encode(_settingsXml(hasFootnotes: hasFootnotes, hasEndnotes: hasEndnotes)));
    archive.setFile('word/fontTable.xml', utf8.encode(_fontTableXml()));
    for (final entry in _media.entries) {
      archive.setFile('word/${entry.key}', entry.value);
    }
    _writeRels(archive, documentPart);
    archive.setFile(
        '_rels/.rels',
        utf8.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="$_relBase/officeDocument" Target="word/document.xml"/>'
            '</Relationships>'));
    archive.setFile('[Content_Types].xml', utf8.encode(_contentTypesXml(overrides)));
    return DocToDocxResult(archive.encode(), _warningList);
  }

  void _writeRels(ZipArchive archive, _Part part) {
    if (part.rels.isEmpty) return;
    final slash = part.name.lastIndexOf('/');
    final relsName =
        '${part.name.substring(0, slash + 1)}_rels/${part.name.substring(slash + 1)}.rels';
    archive.setFile(relsName, utf8.encode(part.relsXml()));
  }

  String _contentTypesXml(Map<String, String> overrides) {
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>');
    for (final entry in _contentDefaults.entries) {
      b.write('<Default Extension="${entry.key}" ContentType="${entry.value}"/>');
    }
    for (final entry in overrides.entries) {
      b.write('<Override PartName="${attr(entry.key)}" ContentType="${entry.value}"/>');
    }
    b.write('</Types>');
    return b.toString();
  }

  void _collectGlobalWarnings() {
    final fib = doc.fib;
    if (fib.ccpAtn > 0 && doc.annotations.annotations.isEmpty) {
      warn('O subdocumento de comentários existe mas a tabela de referências '
          '(PlcfandRef) está vazia ou ilegível; os comentários foram omitidos.');
    }
    if (doc.pieces.missingChars > 0) {
      warn('${doc.pieces.missingChars} caractere(s) apontavam para fora do '
          'stream WordDocument e foram substituídos.');
    }
    final simplePrms = doc.pieces.pieces.where((p) => !p.prmComplex && p.prm != 0).length;
    if (simplePrms > 0) {
      warn('$simplePrms modificador(es) de propriedade simples (gravação '
          'rápida) foram ignorados, como no Apache POI.');
    }
  }

  // ---------------------------------------------------------------------------
  // Corpo, seções, cabeçalhos
  // ---------------------------------------------------------------------------

  String _writeBody(_Part part) {
    final fib = doc.fib;
    final story = _Story(part, 0, 0, isMain: true);
    final sections = doc.sections;
    final sectPrs = <String>[
      for (var i = 0; i < sections.length; i++) _sectPrXml(i, part),
    ];
    // Fronteiras de seção (exceto a última) → sectPr no parágrafo final.
    final sectionEnds = <int, int>{};
    for (var i = 0; i < sections.length - 1; i++) {
      sectionEnds[sections[i].end.clamp(0, fib.ccpText)] = i;
    }
    final out = StringBuffer();
    _writeBlocks(out, story, 0, fib.ccpText, sectionEnds: sectionEnds, sectPrs: sectPrs);
    for (final id in _openBookmarks) {
      out.write('<w:bookmarkEnd w:id="$id"/>');
    }
    _openBookmarks.clear();
    for (final id in _openComments) {
      out.write('<w:commentRangeEnd w:id="$id"/>');
    }
    _openComments.clear();
    _closeOpenFields(out, story);
    out.write(sectPrs.last);
    return out.toString();
  }

  void _closeOpenFields(StringBuffer out, _Story story) {
    if (story.fields.isEmpty) return;
    warn('Campo(s) sem marca de fim foram fechados no fim da história.');
    final b = StringBuffer();
    while (story.fields.isNotEmpty) {
      final field = story.fields.removeLast();
      if (field.inInstruction) {
        b.write('<w:r><w:fldChar w:fldCharType="separate"/></w:r>');
      }
      b.write('<w:r><w:fldChar w:fldCharType="end"/></w:r>');
    }
    out.write('<w:p>$b</w:p>');
  }

  String _sectPrXml(int index, _Part documentPart) {
    final section = doc.sections[index];
    final sep = section.sep;
    final b = StringBuffer('<w:sectPr>');
    // Histórias: 6 separadores de nota + 6 por seção (par/ímpar/primeira
    // de cabeçalho e rodapé). História vazia = herda da seção anterior,
    // que é exatamente a semântica de omitir a referência no OOXML.
    final cps = doc.headerStoryCps;
    const kinds = [
      (true, 'even'), (true, 'default'), (false, 'even'),
      (false, 'default'), (true, 'first'), (false, 'first'),
    ];
    final headerRefs = StringBuffer();
    final footerRefs = StringBuffer();
    for (var k = 0; k < 6; k++) {
      final story = 6 + index * 6 + k;
      if (story + 1 >= cps.length) break;
      final start = cps[story];
      final end = cps[story + 1];
      if (end <= start) continue;
      final (isHeader, type) = kinds[k];
      final relId = _writeHeaderFooter(documentPart, isHeader,
          doc.fib.cpHeaders + start, doc.fib.cpHeaders + end);
      (isHeader ? headerRefs : footerRefs).write(
          '<w:${isHeader ? 'header' : 'footer'}Reference w:type="$type" r:id="$relId"/>');
    }
    b.write(headerRefs);
    b.write(footerRefs);
    b.write('<w:type w:val="${switch (sep.bkc) {
      0 => 'continuous',
      1 => 'nextColumn',
      3 => 'evenPage',
      4 => 'oddPage',
      _ => 'nextPage',
    }}"/>');
    b.write('<w:pgSz w:w="${sep.xaPage}" w:h="${sep.yaPage}"'
        '${sep.orientation == 2 ? ' w:orient="landscape"' : ''}/>');
    b.write('<w:pgMar w:top="${sep.dyaTop}" w:right="${sep.dxaRight}" '
        'w:bottom="${sep.dyaBottom}" w:left="${sep.dxaLeft}" '
        'w:header="${sep.dyaHdrTop}" w:footer="${sep.dyaHdrBottom}" '
        'w:gutter="${sep.dzaGutter}"/>');
    final pageBorders = StringBuffer();
    for (final (name, brc) in [
      ('top', sep.brcTop),
      ('left', sep.brcLeft),
      ('bottom', sep.brcBottom),
      ('right', sep.brcRight),
    ]) {
      if (brc != null && !brc.isNone) pageBorders.write(borderXml(name, brc));
    }
    if (pageBorders.isNotEmpty) {
      final applyTo = sep.pgbProp & 0x07;
      final behind = (sep.pgbProp >> 3) & 0x03;
      final offsetFrom = (sep.pgbProp >> 5) & 0x07;
      b.write('<w:pgBorders w:offsetFrom="${offsetFrom == 1 ? 'page' : 'text'}"'
          ' w:display="${switch (applyTo) {
            1 => 'firstPage',
            2 => 'notFirstPage',
            _ => 'allPages',
          }}"'
          ' w:zOrder="${behind == 1 ? 'back' : 'front'}">$pageBorders</w:pgBorders>');
    }
    if (sep.nLnnMod > 0) {
      b.write('<w:lnNumType w:countBy="${sep.nLnnMod}" w:distance="${sep.dxaLnn}"'
          ' w:start="${sep.lnnMin}" w:restart="${switch (sep.lnc) {
            1 => 'newSection',
            2 => 'continuous',
            _ => 'newPage',
          }}"/>');
    }
    final fmt = switch (sep.nfcPgn) {
      1 => 'upperRoman',
      2 => 'lowerRoman',
      3 => 'upperLetter',
      4 => 'lowerLetter',
      _ => null,
    };
    if (fmt != null || sep.pgnRestart) {
      b.write('<w:pgNumType${fmt != null ? ' w:fmt="$fmt"' : ''}'
          '${sep.pgnRestart ? ' w:start="${sep.pgnStart}"' : ''}/>');
    }
    final columns = sep.ccolM1 + 1;
    if (columns > 1) {
      final explicit = !sep.evenlySpaced && sep.colWidths.length >= columns;
      b.write('<w:cols w:num="$columns" w:space="${sep.dxaColumns}"'
          '${sep.lineBetween ? ' w:sep="1"' : ''}'
          ' w:equalWidth="${explicit ? 0 : 1}">');
      if (explicit) {
        for (var c = 0; c < columns; c++) {
          final space = c < sep.colSpacings.length ? sep.colSpacings[c] : sep.dxaColumns;
          b.write('<w:col w:w="${sep.colWidths[c]}"'
              '${c < columns - 1 ? ' w:space="$space"' : ''}/>');
        }
      }
      b.write('</w:cols>');
    } else {
      b.write('<w:cols w:space="${sep.dxaColumns}"/>');
    }
    if (sep.vjc != 0) {
      b.write('<w:vAlign w:val="${switch (sep.vjc) {
        1 => 'center',
        2 => 'both',
        3 => 'bottom',
        _ => 'top',
      }}"/>');
    }
    if (sep.titlePage) b.write('<w:titlePg/>');
    if (sep.dyaLinePitch != 0 || sep.clm != 0) {
      b.write('<w:docGrid w:type="${switch (sep.clm) {
        1 => 'linesAndChars',
        2 => 'lines',
        3 => 'snapToChars',
        _ => 'default',
      }}"${sep.dyaLinePitch != 0 ? ' w:linePitch="${sep.dyaLinePitch}"' : ''}/>');
    }
    b.write('</w:sectPr>');
    return b.toString();
  }

  final Map<(int, int), String> _headerParts = {};

  String _writeHeaderFooter(_Part documentPart, bool isHeader, int start, int end) {
    final key = (start, end);
    final existing = _headerParts[key];
    if (existing != null) return documentPart.addRel(isHeader ? 'header' : 'footer', existing);
    final n = isHeader ? ++_headerCount : ++_footerCount;
    final fileName = '${isHeader ? 'header' : 'footer'}$n.xml';
    final part = _Part('word/$fileName');
    final story = _Story(part, 1, doc.fib.cpHeaders);
    final out = StringBuffer();
    _writeBlocks(out, story, start, _withoutGuardMark(start, end));
    _closeOpenFields(out, story);
    var content = out.toString();
    if (!content.contains('<w:p>') && !content.contains('<w:p ')) content += '<w:p/>';
    final tag = isHeader ? 'hdr' : 'ftr';
    _extraParts.add((
      'word/$fileName',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:$tag $_rootNs>$content</w:$tag>',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.${isHeader ? 'header' : 'footer'}+xml',
    ));
    if (part.rels.isNotEmpty) {
      _extraParts.add((
        'word/_rels/$fileName.rels',
        part.relsXml(),
        'application/vnd.openxmlformats-package.relationships+xml',
      ));
    }
    _headerParts[key] = fileName;
    return documentPart.addRel(isHeader ? 'header' : 'footer', fileName);
  }

  /// Histórias de cabeçalho/rodapé e de caixa de texto terminam com uma
  /// marca de parágrafo extra, que o Word não exibe (um cabeçalho vazio é
  /// "\r\r", como o `HeaderStories` do POI trata). Devolve o fim sem ela.
  int _withoutGuardMark(int start, int end) {
    if (end - start >= 2 &&
        end <= text.length &&
        text.codeUnitAt(end - 1) == 0x0D &&
        text.codeUnitAt(end - 2) == 0x0D) {
      return end - 1;
    }
    return end;
  }

  String _notesXml(_Part part, bool endnotes) {
    final tag = endnotes ? 'endnote' : 'footnote';
    final table = endnotes ? doc.endnotes : doc.footnotes;
    final base = endnotes ? doc.fib.cpEndnotes : doc.fib.cpFootnotes;
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:${tag}s $_rootNs>'
        '<w:$tag w:type="separator" w:id="-1"><w:p><w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr>'
        '<w:r><w:separator/></w:r></w:p></w:$tag>'
        '<w:$tag w:type="continuationSeparator" w:id="0"><w:p><w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr>'
        '<w:r><w:continuationSeparator/></w:r></w:p></w:$tag>');
    for (var i = 0; i < table.references.length; i++) {
      final story = _Story(part, 0, base)..noteTag = tag;
      final out = StringBuffer();
      if (i + 1 < table.textCps.length) {
        _writeBlocks(out, story, base + table.textCps[i], base + table.textCps[i + 1]);
        _closeOpenFields(out, story);
      }
      var content = out.toString();
      if (content.isEmpty) content = '<w:p/>';
      b.write('<w:$tag w:id="${i + 1}">$content</w:$tag>');
    }
    b.write('</w:${tag}s>');
    return b.toString();
  }

  /// `word/comments.xml`: uma história do subdocumento de anotações por
  /// comentário, com autor (GrpXstAtnOwners), iniciais e data (ATRDPost10).
  String _commentsXml(_Part part) {
    final table = doc.annotations;
    final base = doc.fib.cpAnnotations;
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:comments $_rootNs>');
    var missingText = 0;
    for (var i = 0; i < table.annotations.length; i++) {
      final a = table.annotations[i];
      final story = _Story(part, 0, base, isComment: true);
      final out = StringBuffer();
      if (i + 1 < table.textCps.length) {
        final from = base + table.textCps[i];
        final to = base + table.textCps[i + 1];
        if (to <= doc.fib.cpEndnotes) {
          _writeBlocks(out, story, from, to);
          _closeOpenFields(out, story);
        }
      } else {
        missingText++;
      }
      var content = out.toString();
      if (content.isEmpty || content.endsWith('</w:tbl>')) content += '<w:p/>';
      final author = [a.author, a.initials, 'Desconhecido']
          .firstWhere((v) => v != null && v.trim().isNotEmpty)!
          .trim();
      final initials = a.initials.trim();
      final date = a.date;
      b.write('<w:comment w:id="$i" w:author="${attr(author)}"'
          '${date != null ? ' w:date="${_isoDate(date)}"' : ''}'
          '${initials.isNotEmpty ? ' w:initials="${attr(initials)}"' : ''}>'
          '$content</w:comment>');
    }
    if (missingText > 0) {
      warn('$missingText comentário(s) sem texto no subdocumento de anotações '
          'foram mantidos vazios.');
    }
    b.write('</w:comments>');
    return b.toString();
  }

  static String _isoDate(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}'
        'T${two(d.hour)}:${two(d.minute)}:00Z';
  }

  /// Fins e inícios de faixas comentadas em [cp] (texto principal).
  void _emitCommentMarks(_RunSink sink, int cp) {
    for (final i in _commentEnds[cp] ?? const <int>[]) {
      if (_openComments.remove(i)) sink.raw('<w:commentRangeEnd w:id="$i"/>');
    }
    for (final i in _commentStarts[cp] ?? const <int>[]) {
      if (_startedComments.add(i)) {
        sink.raw('<w:commentRangeStart w:id="$i"/>');
        _openComments.add(i);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Blocos: parágrafos e tabelas
  // ---------------------------------------------------------------------------

  void _writeBlocks(StringBuffer out, _Story story, int start, int end,
      {Map<int, int> sectionEnds = const {}, List<String> sectPrs = const []}) {
    if (end <= start) return;
    final paragraphs = doc.paragraphs(start, end);
    final paps = [for (final p in paragraphs) doc.paragraphProperties(p)];
    var i = 0;
    while (i < paragraphs.length) {
      if (paps[i].tableDepth >= 1) {
        i = _writeTable(out, story, paragraphs, paps, i, 1);
        continue;
      }
      final p = paragraphs[i];
      final sectionIndex = sectionEnds[p.end];
      _writeParagraph(out, story, p, paps[i],
          sectPr: sectionIndex != null ? sectPrs[sectionIndex] : null);
      i++;
    }
  }

  bool _isRowEnd(DocParagraph p, ParagraphProperties pap, int depth) =>
      depth == 1 ? pap.ttp && pap.tableDepth <= 1 : pap.innerTtp && pap.tableDepth == depth;

  bool _isCellEnd(DocParagraph p, ParagraphProperties pap, int depth) {
    if (pap.tableDepth != depth) return false;
    if (depth == 1) return text.codeUnitAt(p.end - 1) == 0x07;
    return pap.innerTableCell;
  }

  /// Escreve a tabela de profundidade [depth] que começa em [start];
  /// devolve o índice do primeiro parágrafo depois dela.
  int _writeTable(StringBuffer out, _Story story, List<DocParagraph> paras,
      List<ParagraphProperties> paps, int start, int depth) {
    final rows = <(List<int> paragraphs, int rowEnd)>[];
    var i = start;
    while (i < paras.length && paps[i].tableDepth >= depth) {
      final rowParas = <int>[];
      var rowEnd = -1;
      while (i < paras.length && paps[i].tableDepth >= depth) {
        if (_isRowEnd(paras[i], paps[i], depth)) {
          rowEnd = i;
          i++;
          break;
        }
        rowParas.add(i);
        i++;
      }
      rows.add((rowParas, rowEnd));
      if (rowEnd < 0) {
        warn('Tabela sem marca de fim de linha: a última linha foi fechada '
            'com as propriedades padrão.');
        break;
      }
    }

    // Propriedades e células de cada linha.
    final rowTaps = <TableProperties>[];
    final rowCells = <List<List<int>>>[];
    for (final (rowParas, rowEnd) in rows) {
      final tap = rowEnd >= 0 ? doc.tableProperties(paras[rowEnd]) : TableProperties();
      final cells = <List<int>>[];
      var current = <int>[];
      for (final index in rowParas) {
        current.add(index);
        if (_isCellEnd(paras[index], paps[index], depth)) {
          cells.add(current);
          current = <int>[];
        }
      }
      if (current.isNotEmpty) cells.add(current);
      if (tap.itcMac == 0 || tap.rgdxaCenter.length < cells.length + 1) {
        // TAP ausente/insuficiente: colunas iguais de 2 polegadas.
        final count = cells.isEmpty ? 1 : cells.length;
        tap
          ..itcMac = count
          ..rgdxaCenter = [for (var c = 0; c <= count; c++) c * 2880]
          ..cells = [for (var c = 0; c < count; c++) c < tap.cells.length ? tap.cells[c] : TableCell()];
      }
      rowTaps.add(tap);
      rowCells.add(cells);
    }

    // Grade: união das fronteiras de todas as linhas.
    final boundaries = <int>{};
    for (final tap in rowTaps) {
      boundaries.addAll(tap.rgdxaCenter.take(tap.itcMac + 1));
    }
    final grid = boundaries.toList()..sort();
    if (grid.length < 2) grid.add(grid.isEmpty ? 2880 : grid.first + 2880);

    final first = rowTaps.first;
    final b = StringBuffer('<w:tbl><w:tblPr>');
    final tableWidth = grid.last - grid.first;
    if (first.ftsWidth == 3 && first.wWidth > 0) {
      b.write('<w:tblW w:w="${first.wWidth}" w:type="dxa"/>');
    } else if (first.ftsWidth == 2 && first.wWidth > 0) {
      b.write('<w:tblW w:w="${first.wWidth}" w:type="pct"/>');
    } else {
      b.write('<w:tblW w:w="$tableWidth" w:type="dxa"/>');
    }
    if (first.jc != 0) {
      b.write('<w:jc w:val="${first.jc == 1 ? 'center' : 'right'}"/>');
    }
    // Modo de compatibilidade 11 (Word 2003): tblInd mede até o texto da
    // primeira célula, isto é, borda esquerda + dxaGapHalf.
    final leftPad = first.padLeft ?? first.dxaGapHalf;
    b.write('<w:tblInd w:w="${grid.first + leftPad}" w:type="dxa"/>');
    final tableBorders = StringBuffer();
    for (final (name, brc) in [
      ('top', first.brcTop),
      ('left', first.brcLeft),
      ('bottom', first.brcBottom),
      ('right', first.brcRight),
      ('insideH', first.brcHorizontal),
      ('insideV', first.brcVertical),
    ]) {
      if (brc != null) tableBorders.write(borderXml(name, brc));
    }
    if (tableBorders.isNotEmpty) b.write('<w:tblBorders>$tableBorders</w:tblBorders>');
    if (first.shdTable != null && !first.shdTable!.isEmpty) {
      b.write(shadingXml(first.shdTable!));
    }
    b.write('<w:tblLayout w:type="fixed"/>');
    b.write('<w:tblCellMar>'
        '<w:top w:w="${first.padTop ?? 0}" w:type="dxa"/>'
        '<w:left w:w="$leftPad" w:type="dxa"/>'
        '<w:bottom w:w="${first.padBottom ?? 0}" w:type="dxa"/>'
        '<w:right w:w="${first.padRight ?? first.dxaGapHalf}" w:type="dxa"/>'
        '</w:tblCellMar>');
    b.write('<w:tblLook w:val="0000" w:firstRow="0" w:lastRow="0" w:firstColumn="0" '
        'w:lastColumn="0" w:noHBand="0" w:noVBand="0"/>');
    b.write('</w:tblPr><w:tblGrid>');
    for (var g = 0; g + 1 < grid.length; g++) {
      b.write('<w:gridCol w:w="${grid[g + 1] - grid[g]}"/>');
    }
    b.write('</w:tblGrid>');
    out.write(b);

    for (var r = 0; r < rows.length; r++) {
      final tap = rowTaps[r];
      final cells = rowCells[r];
      final row = StringBuffer('<w:tr>');
      final trPr = StringBuffer();
      final firstCol = grid.indexOf(tap.rgdxaCenter.first);
      if (firstCol > 0) trPr.write('<w:gridBefore w:val="$firstCol"/>');
      final lastBoundary = tap.rgdxaCenter[tap.itcMac.clamp(0, tap.rgdxaCenter.length - 1)];
      final lastCol = grid.indexOf(lastBoundary);
      if (lastCol >= 0 && lastCol < grid.length - 1) {
        trPr.write('<w:gridAfter w:val="${grid.length - 1 - lastCol}"/>');
      }
      if (tap.cantSplit) trPr.write('<w:cantSplit/>');
      if (tap.dyaRowHeight != 0) {
        trPr.write('<w:trHeight w:val="${tap.dyaRowHeight.abs()}" '
            'w:hRule="${tap.dyaRowHeight < 0 ? 'exact' : 'atLeast'}"/>');
      }
      if (tap.tableHeader) trPr.write('<w:tblHeader/>');
      if (tap.jc != first.jc) {
        trPr.write('<w:jc w:val="${switch (tap.jc) {
          1 => 'center',
          2 => 'right',
          _ => 'left',
        }}"/>');
      }
      if (trPr.isNotEmpty) row.write('<w:trPr>$trPr</w:trPr>');

      var c = 0;
      while (c < tap.itcMac) {
        final tc = c < tap.cells.length ? tap.cells[c] : TableCell();
        // Mesclagem horizontal: a primeira célula absorve as fMerged.
        var last = c;
        if (tc.firstMerged) {
          while (last + 1 < tap.itcMac &&
              last + 1 < tap.cells.length &&
              tap.cells[last + 1].merged) {
            last++;
          }
        }
        final left = tap.rgdxaCenter[c];
        final right = tap.rgdxaCenter[(last + 1).clamp(0, tap.rgdxaCenter.length - 1)];
        final gl = grid.indexOf(left);
        final gr = grid.indexOf(right);
        final span = gl >= 0 && gr > gl ? gr - gl : 1;
        final cellXml = StringBuffer('<w:tc><w:tcPr>');
        cellXml.write('<w:tcW w:w="${(right - left).abs()}" w:type="dxa"/>');
        if (span > 1) cellXml.write('<w:gridSpan w:val="$span"/>');
        if (tc.vertMerge) {
          cellXml.write(tc.vertRestart ? '<w:vMerge w:val="restart"/>' : '<w:vMerge/>');
        }
        final cellBorders = StringBuffer();
        Brc? lastRight = last != c && last < tap.cells.length ? tap.cells[last].brcRight : tc.brcRight;
        for (final (name, brc) in [
          ('top', tc.brcTop),
          ('left', tc.brcLeft),
          ('bottom', tc.brcBottom),
          ('right', lastRight),
        ]) {
          if (brc != null && !(brc.type == 0 && brc.width == 0 && !brc.isNil)) {
            cellBorders.write(borderXml(name, brc));
          }
        }
        if (cellBorders.isNotEmpty) cellXml.write('<w:tcBorders>$cellBorders</w:tcBorders>');
        if (tc.shd != null && !tc.shd!.isEmpty) cellXml.write(shadingXml(tc.shd!));
        if (tc.padTop != null || tc.padLeft != null || tc.padBottom != null || tc.padRight != null) {
          cellXml.write('<w:tcMar>');
          if (tc.padTop != null) cellXml.write('<w:top w:w="${tc.padTop}" w:type="dxa"/>');
          if (tc.padLeft != null) cellXml.write('<w:left w:w="${tc.padLeft}" w:type="dxa"/>');
          if (tc.padBottom != null) cellXml.write('<w:bottom w:w="${tc.padBottom}" w:type="dxa"/>');
          if (tc.padRight != null) cellXml.write('<w:right w:w="${tc.padRight}" w:type="dxa"/>');
          cellXml.write('</w:tcMar>');
        }
        if (tc.vertical) cellXml.write('<w:textDirection w:val="btLr"/>');
        if (tc.vertAlign != 0) {
          cellXml.write('<w:vAlign w:val="${tc.vertAlign == 1 ? 'center' : 'bottom'}"/>');
        }
        cellXml.write('</w:tcPr>');
        final content = StringBuffer();
        for (var k = c; k <= last; k++) {
          if (k >= cells.length) break;
          final cellParas = cells[k];
          if (k > c && _cellIsEmpty(paras, cellParas)) continue;
          var j = 0;
          while (j < cellParas.length) {
            final index = cellParas[j];
            if (paps[index].tableDepth > depth) {
              // Tabela aninhada: consome os parágrafos mais profundos.
              final nestedEnd = _writeTable(content, story, paras, paps, index, depth + 1);
              while (j < cellParas.length && cellParas[j] < nestedEnd) {
                j++;
              }
              continue;
            }
            _writeParagraph(content, story, paras[index], paps[index]);
            j++;
          }
        }
        if (cells.length > tap.itcMac && c == tap.itcMac - 1 && last == c) {
          // Mais células no texto do que no TAP: o excedente vai para a
          // última célula em vez de sumir.
          for (var k = tap.itcMac; k < cells.length; k++) {
            for (final index in cells[k]) {
              _writeParagraph(content, story, paras[index], paps[index]);
            }
          }
          warn('Linha de tabela com mais células no texto do que na definição '
              '(TAP): o excedente foi anexado à última célula.');
        }
        var contentXml = content.toString();
        // Toda célula termina em parágrafo (exigência do schema).
        if (contentXml.isEmpty || contentXml.endsWith('</w:tbl>')) contentXml += '<w:p/>';
        cellXml.write(contentXml);
        cellXml.write('</w:tc>');
        row.write(cellXml);
        c = last + 1;
      }
      row.write('</w:tr>');
      out.write(row);
    }
    out.write('</w:tbl>');
    return i;
  }

  bool _cellIsEmpty(List<DocParagraph> paras, List<int> cell) {
    for (final index in cell) {
      final p = paras[index];
      for (var cp = p.start; cp < p.end; cp++) {
        final c = text.codeUnitAt(cp);
        if (c != 0x07 && c != 0x0D) return false;
      }
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Parágrafo
  // ---------------------------------------------------------------------------

  void _writeParagraph(StringBuffer out, _Story story, DocParagraph p,
      ParagraphProperties pap, {String? sectPr}) {
    final baseline = doc.paragraphBaseline(pap);
    final styleId = _styleIds[pap.istd];
    final runs = doc.runs(p.start, p.end);

    // A última posição é a marca (¶, fim de célula, ou 0x0C de seção).
    var contentEnd = p.end;
    if (p.end > p.start) {
      final last = text.codeUnitAt(p.end - 1);
      if (last == 0x0D || last == 0x07 || (last == 0x0C && sectPr != null)) {
        contentEnd = p.end - 1;
      }
    }

    // Propriedades da marca de parágrafo (rPr do pPr).
    final markRun = runs.isEmpty ? null : runs.last;
    final styleChp = doc.styles.characterStyle(pap.istd);
    var markRPr = '';
    if (markRun != null) {
      final markStyle = doc.runStyleProperties(pap.istd, markRun.chpx);
      final markChp = doc.runProperties(markStyle, markRun.chpx);
      markRPr = runPropertiesXml(markChp, styleChp, doc.fonts);
    }

    var numPr = '';
    if (pap.ilfo != baseline.ilfo || pap.ilvl != baseline.ilvl) {
      final valid = pap.ilfo > 0 && doc.lists.lfo(pap.ilfo) != null;
      numPr = '<w:numPr><w:ilvl w:val="${pap.ilvl.clamp(0, 8)}"/>'
          '<w:numId w:val="${valid ? pap.ilfo : 0}"/></w:numPr>';
    }
    if (pap.isFramed) {
      warn('{n} parágrafo(s) em quadro posicionado (frame) foram convertidos '
          'como parágrafos comuns.');
    }
    final pPrBody = StringBuffer();
    if (styleId != null && pap.istd != 0) pPrBody.write('<w:pStyle w:val="${attr(styleId)}"/>');
    pPrBody.write(paragraphPropertiesBody(pap, baseline,
        numPr: numPr, forceIndent: pap.ilfo > 0 && doc.lists.lfo(pap.ilfo) != null));
    pPrBody.write(markRPr);
    if (sectPr != null) pPrBody.write(sectPr);

    final sink = _RunSink();
    story.paragraphEnd = contentEnd;
    for (final run in runs) {
      final from = run.start < p.start ? p.start : run.start;
      final to = run.end < contentEnd ? run.end : contentEnd;
      if (from >= to && !(story.isMain && run == runs.last)) continue;
      final runStyle = doc.runStyleProperties(pap.istd, run.chpx);
      final chp = doc.runProperties(runStyle, run.chpx);
      final charIstd = findChpIstd(run.chpx, 0);
      final charStyleId = charIstd != null && charIstd != 10 ? _styleIds[charIstd] : null;
      final rPr = runPropertiesXml(chp, runStyle, doc.fonts, styleId: charStyleId);
      for (var cp = from; cp < to; cp++) {
        if (story.isMain) {
          _emitBookmarks(sink, cp, p.end);
          if (_commentRefs.isNotEmpty) _emitCommentMarks(sink, cp);
        }
        _emitChar(sink, story, cp, chp, rPr);
      }
    }
    if (story.isMain) {
      _emitBookmarks(sink, contentEnd, p.end, last: true);
      if (_commentRefs.isNotEmpty) {
        // Faixas que começam/terminam na marca de parágrafo ficam neste
        // parágrafo; as que terminam logo depois dela, também.
        for (var at = contentEnd; at < p.end; at++) {
          _emitCommentMarks(sink, at);
        }
        for (final i in _commentEnds[p.end] ?? const <int>[]) {
          if (_openComments.remove(i)) sink.raw('<w:commentRangeEnd w:id="$i"/>');
        }
      }
    }
    final body = sink.finish();
    out.write('<w:p>');
    if (pPrBody.isNotEmpty) out.write('<w:pPr>$pPrBody</w:pPr>');
    out.write(body);
    out.write('</w:p>');
  }

  void _emitBookmarks(_RunSink sink, int cp, int paragraphEnd, {bool last = false}) {
    // Fins (de marcadores que não são vazios) antes dos inícios.
    void ends(int at) {
      for (final i in _bookmarkEnds[at] ?? const <int>[]) {
        if (_openBookmarks.remove(i)) sink.raw('<w:bookmarkEnd w:id="$i"/>');
      }
    }

    if (last) {
      for (var at = cp; at <= paragraphEnd; at++) {
        if (at > cp) {
          for (final i in _bookmarkStarts[at] ?? const <int>[]) {
            // Começa na marca de parágrafo: fica para o próximo parágrafo.
            if (at < paragraphEnd) _startBookmark(sink, i);
          }
        }
        if (at < paragraphEnd) ends(at);
      }
      ends(cp);
      return;
    }
    ends(cp);
    for (final i in _bookmarkStarts[cp] ?? const <int>[]) {
      _startBookmark(sink, i);
    }
  }

  void _startBookmark(_RunSink sink, int i) {
    if (_openBookmarks.contains(i)) return;
    final bk = doc.bookmarks[i];
    sink.raw('<w:bookmarkStart w:id="$i" w:name="${attr(bk.name)}"/>');
    _openBookmarks.add(i);
    if (bk.end <= bk.start) {
      _openBookmarks.remove(i);
      sink.raw('<w:bookmarkEnd w:id="$i"/>');
    }
  }

  void _emitChar(_RunSink sink, _Story story, int cp, CharacterProperties chp, String rPr) {
    final c = text.codeUnitAt(cp);
    final inInstruction = story.fields.isNotEmpty && story.fields.last.inInstruction;
    if (chp.rMarkDel) {
      warn('{n} caractere(s) com revisão de exclusão foram removidos '
          '(revisões controladas aceitas).');
      return;
    }
    if (chp.rMark) {
      warn('{n} caractere(s) com revisão de inserção foram mantidos como '
          'texto normal (revisões controladas aceitas).');
    }

    // Referência de nota (automática 0x02 ou marca personalizada).
    final note = story.isMain ? _noteRefs[cp] : null;
    if (note != null) {
      final (isEndnote, index) = note;
      final tag = isEndnote ? 'endnoteReference' : 'footnoteReference';
      final table = isEndnote ? doc.endnotes : doc.footnotes;
      final auto = table.references[index].auto;
      sink.element(rPr, '<w:$tag${auto ? '' : ' w:customMarkFollows="1"'} w:id="${index + 1}"/>');
      if (!auto && c >= 0x20) sink.text(rPr, String.fromCharCode(c));
      return;
    }

    switch (c) {
      case 0x13:
        final link = _hyperlinkStart(story, cp);
        if (link != null) {
          sink.raw(link);
          story.fields.add(_Field(hyperlink: true));
          return;
        }
        sink.element(rPr, '<w:fldChar w:fldCharType="begin"/>');
        story.fields.add(_Field());
        return;
      case 0x14:
        if (story.fields.isEmpty) return;
        if (!story.fields.last.hyperlink) {
          sink.element(rPr, '<w:fldChar w:fldCharType="separate"/>');
        }
        story.fields.last.inInstruction = false;
        return;
      case 0x15:
        if (story.fields.isEmpty) return;
        final field = story.fields.removeLast();
        if (field.hyperlink) {
          sink.raw('</w:hyperlink>');
          return;
        }
        if (field.inInstruction) {
          sink.element(rPr, '<w:fldChar w:fldCharType="separate"/>');
        }
        sink.element(rPr, '<w:fldChar w:fldCharType="end"/>');
        return;
    }
    if (inInstruction) {
      if (story.fields.last.hyperlink) return;
      // Dentro do código do campo só o texto importa; objetos especiais
      // (fData de campos de formulário, imagens de INCLUDEPICTURE) ficam no
      // resultado.
      if (c >= 0x20 || c == 0x09) sink.text(rPr, String.fromCharCode(c), instruction: true);
      return;
    }
    switch (c) {
      case 0x09:
        sink.element(rPr, '<w:tab/>');
        return;
      case 0x0B:
        sink.element(rPr, '<w:br/>');
        return;
      case 0x0C:
        sink.element(rPr, '<w:br w:type="page"/>');
        return;
      case 0x0E:
        sink.element(rPr, '<w:br w:type="column"/>');
        return;
      case 0x1E:
        sink.element(rPr, '<w:noBreakHyphen/>');
        return;
      case 0x1F:
        sink.element(rPr, '<w:softHyphen/>');
        return;
      case 0x0D:
      case 0x07:
        // Marca no meio do intervalo (parágrafo recuperado por varredura).
        sink.element(rPr, '<w:br/>');
        return;
    }
    if (chp.spec) {
      switch (c) {
        case 0x01:
          _inlinePicture(sink, story, chp, rPr);
          return;
        case 0x08:
          _floatingShape(sink, story, cp, rPr);
          return;
        case 0x02:
          if (story.noteTag != null) {
            sink.element(rPr, '<w:${story.noteTag}Ref/>');
          }
          return;
        case 0x05:
          if (story.isComment) {
            // Marca da anotação dentro do próprio comentário.
            sink.element(rPr, '<w:annotationRef/>');
            return;
          }
          final comment = story.isMain ? _commentRefs[cp] : null;
          if (comment != null) {
            sink.element(rPr, '<w:commentReference w:id="$comment"/>');
          } else {
            warn('{n} referência(s) de comentário sem entrada na tabela de '
                'comentários foram omitidas.');
          }
          return;
        case 0x03:
        case 0x04:
          return;
        case 0x28:
          if (chp.xchSym != 0) {
            final font = doc.fonts.nameOf(chp.ftcSym);
            sink.element(rPr, '<w:sym${font != null ? ' w:font="${attr(font)}"' : ''} '
                'w:char="${chp.xchSym.toRadixString(16).toUpperCase().padLeft(4, '0')}"/>');
            return;
          }
      }
    }
    if (c < 0x20) {
      warn('{n} caractere(s) de controle sem equivalente foram omitidos.');
      return;
    }
    sink.text(rPr, String.fromCharCode(c));
  }

  /// `<w:hyperlink …>` de abertura quando o campo que começa em [begin] é
  /// um HYPERLINK simples — código sem campos aninhados e separador e fim no
  /// mesmo parágrafo —, que é como o Word grava hiperlinks no DOCX. Caso
  /// contrário `null`, e o campo segue como campo complexo.
  String? _hyperlinkStart(_Story story, int begin) {
    final instruction = StringBuffer();
    var separator = -1;
    var depth = 0;
    var end = -1;
    for (var cp = begin + 1; cp < story.paragraphEnd; cp++) {
      final c = text.codeUnitAt(cp);
      if (c == 0x13) {
        if (separator < 0) return null;
        depth++;
      } else if (c == 0x14 && depth == 0 && separator < 0) {
        separator = cp;
      } else if (c == 0x15) {
        if (depth == 0) {
          end = cp;
          break;
        }
        depth--;
      } else if (separator < 0) {
        instruction.writeCharCode(c);
      }
    }
    if (end < 0 || separator < 0) return null;
    final tokens = [
      for (final m in RegExp(r'"([^"]*)"|(\S+)').allMatches(instruction.toString()))
        m.group(1) ?? m.group(2)!,
    ];
    if (tokens.isEmpty || tokens.first.toUpperCase() != 'HYPERLINK') return null;
    String? url;
    String? anchor;
    String? tooltip;
    for (var i = 1; i < tokens.length; i++) {
      final token = tokens[i];
      final switchName = token.startsWith(r'\') && token.length == 2 ? token[1].toLowerCase() : null;
      if (switchName == null) {
        url ??= token.replaceAll(r'\\', r'\');
        continue;
      }
      final hasArg = switchName == 'l' || switchName == 'o' || switchName == 't';
      final arg = hasArg && i + 1 < tokens.length ? tokens[++i] : null;
      if (switchName == 'l') anchor = arg;
      if (switchName == 'o') tooltip = arg;
    }
    if ((url == null || url.isEmpty) && (anchor == null || anchor.isEmpty)) return null;
    final b = StringBuffer('<w:hyperlink');
    if (url != null && url.isNotEmpty) {
      b.write(' r:id="${story.part.addRel('hyperlink', url, external: true)}"');
    }
    if (anchor != null && anchor.isNotEmpty) b.write(' w:anchor="${attr(anchor)}"');
    if (tooltip != null && tooltip.isNotEmpty) b.write(' w:tooltip="${attr(tooltip)}"');
    b.write(' w:history="1">');
    return b.toString();
  }

  // ---------------------------------------------------------------------------
  // Imagens
  // ---------------------------------------------------------------------------

  String? _registerImage(_Story story, String key, BlipImage image) {
    var path = _mediaByKey[key];
    if (path == null) {
      path = 'media/image${_media.length + 1}.${image.extension}';
      _media[path] = image.bytes;
      _mediaByKey[key] = path;
      _contentDefaults[image.extension] = image.contentType;
      if (!image.isRaster) {
        warn('{n} imagem(ns) vetorial(is) (EMF/WMF/PICT) foram mantidas no '
            'formato original e podem não ser exibidas pelo editor.');
      }
    }
    return story.part.addRel('image', path);
  }

  void _inlinePicture(_RunSink sink, _Story story, CharacterProperties chp, String rPr) {
    if (chp.data) return;
    if (chp.ole2 || chp.obj) {
      warn('{n} objeto(s) OLE incorporado(s) foram convertidos para a sua '
          'imagem de visualização (o objeto editável não é mantido).');
    }
    if (chp.fcPic < 0) {
      warn('{n} imagem(ns) em linha sem localização no stream Data foram omitidas.');
      return;
    }
    final picture = readInlinePicture(doc.data, chp.fcPic);
    final image = picture?.image;
    if (picture == null || image == null) {
      warn('{n} imagem(ns) em linha não puderam ser extraídas (formato '
          'antigo ou dados corrompidos) e foram omitidas.');
      return;
    }
    final relId = _registerImage(story, 'pic:${chp.fcPic}', image)!;
    var width = picture.picf.widthTwips;
    var height = picture.picf.heightTwips;
    if (width <= 0 || height <= 0) {
      width = 1440;
      height = 1440;
    }
    sink.element(rPr, _drawingXml(relId, width * 635, height * 635, picture.description));
  }

  /// Forma flutuante (caractere 0x08): FSPA → forma ou grupo no OfficeArt.
  void _floatingShape(_RunSink sink, _Story story, int cp, String rPr) {
    if (story.isComment) {
      warn('{n} desenho(s) dentro de comentários foram omitidos.');
      return;
    }
    final isHeader = story.drawingLabel == 1;
    final relativeCp = cp - story.subdocStart;
    final shapes = isHeader ? doc.headerShapes : doc.mainShapes;
    Fspa? fspa;
    for (final s in shapes) {
      if (s.cp == relativeCp) {
        fspa = s;
        break;
      }
    }
    if (fspa == null) {
      warn('{n} âncora(s) de desenho sem forma correspondente foram omitidas.');
      return;
    }
    final art = doc.officeArt;
    final box = _Box(fspa.xaLeft, fspa.yaTop, fspa.xaRight, fspa.yaBottom);
    final group = art.groupContainer(story.drawingLabel, fspa.spid);
    if (group != null) {
      warn('{n} grupo(s) de formas foram convertidos em formas soltas, cada '
          'uma na sua posição (o agrupamento não é mantido).');
      _group(sink, story, fspa, group, box, rPr, 0);
      return;
    }
    final sp = art.shape(story.drawingLabel, fspa.spid);
    if (sp == null) {
      warn('{n} desenho(s) flutuante(s) sem forma no OfficeArt foram omitidos.');
      return;
    }
    _shape(sink, story, fspa, sp, box, rPr);
  }

  /// Formas de um grupo (OfficeArtSpgrContainer), cada uma ancorada
  /// sozinha: a âncora filha (OfficeArtChildAnchor) está no sistema de
  /// coordenadas do grupo (OfficeArtFSPGR), que é mapeado em [box].
  void _group(_RunSink sink, _Story story, Fspa fspa, ArtRecord spgr, _Box box,
      String rPr, int depth) {
    final table = doc.officeArt.table;
    final groupSp = spgr.children.first;
    final coords = groupCoordinates(table, groupSp);
    final groupProps = ArtProps(shapeProperties(table, groupSp));
    final groupHeader = shapeHeader(table, groupSp);
    if (groupProps.rotation != 0 ||
        (groupHeader != null && (groupHeader.flipH || groupHeader.flipV))) {
      warn('{n} grupo(s) de formas girado(s) ou espelhado(s): as formas '
          'foram posicionadas sem a rotação do grupo.');
    }
    final (gl, gt, gr, gb) = coords ?? (box.left, box.top, box.right, box.bottom);
    final sx = gr != gl ? (box.right - box.left) / (gr - gl) : 1.0;
    final sy = gb != gt ? (box.bottom - box.top) / (gb - gt) : 1.0;
    _Box map((int, int, int, int) r) => _Box(
          box.left + ((r.$1 - gl) * sx).round(),
          box.top + ((r.$2 - gt) * sy).round(),
          box.left + ((r.$3 - gl) * sx).round(),
          box.top + ((r.$4 - gt) * sy).round(),
        );
    for (final child in spgr.children.skip(1)) {
      final ArtRecord sp;
      if (child.type == 0xF003) {
        final first = child.children.firstOrNull;
        if (first == null) continue;
        sp = first;
      } else if (child.type == 0xF004) {
        sp = child;
      } else {
        continue;
      }
      final anchor = childAnchor(table, sp);
      if (anchor == null) {
        warn('{n} forma(s) de grupo sem âncora foram omitidas.');
        continue;
      }
      if (child.type == 0xF003) {
        if (depth < 16) _group(sink, story, fspa, child, map(anchor), rPr, depth + 1);
      } else {
        _shape(sink, story, fspa, sp, map(anchor), rPr);
      }
    }
  }

  /// Uma forma OfficeArt ancorada no retângulo [box] (twips): imagem, caixa
  /// de texto, WordArt ou autoforma.
  void _shape(_RunSink sink, _Story story, Fspa fspa, ArtRecord sp, _Box box,
      String rPr) {
    final art = doc.officeArt;
    final header = shapeHeader(art.table, sp);
    if (header == null || header.isDeleted || header.isGroup) return;
    final props = ArtProps(shapeProperties(art.table, sp));
    // Oculta também no Word: não há o que mostrar.
    if (props.hidden) return;
    var placed = box.normalized;
    if (anchorIsSwapped(props.rotation)) placed = placed.swapped;
    final shape = _PlacedShape(fspa, header, props, placed);

    final image = art.pictureOfShape(sp, doc.main);
    if (image != null) {
      _anchoredPicture(sink, story, shape, image, rPr);
      return;
    }
    if (props.has(0x0104)) {
      warn('{n} imagem(ns) flutuante(s) não puderam ser extraídas e foram '
          'omitidas.');
      return;
    }
    final wordArt = complexString(art.table, sp, 0x00C0);
    if (wordArt != null || isWordArtType(header.type)) {
      _wordArt(sink, story, shape, wordArt ?? '', rPr, sp);
      return;
    }
    if (props.has(0x0080) || sp.children.any((c) => c.type == 0xF00D)) {
      _textBox(sink, story, shape, sp, rPr);
      return;
    }
    _autoShape(sink, story, shape, sp, rPr);
  }

  /// Imagem flutuante (`pic:pic` dentro de `wp:anchor`).
  void _anchoredPicture(_RunSink sink, _Story story, _PlacedShape shape,
      BlipImage image, String rPr) {
    final header = shape.header;
    final relId = _registerImage(
        story, 'spid:${story.drawingLabel}:${header.spid}', image)!;
    final cx = shape.box.width * 635;
    final cy = shape.box.height * 635;
    final id = _drawingId++;
    if (shape.fspa.wr == 4 || shape.fspa.wr == 5) {
      warn('{n} imagem(ns) com quebra de texto "justa/através" foram '
          'convertidas com quebra quadrada.');
    }
    sink.element(
        rPr,
        '<w:drawing>${_anchorOpen(shape.fspa, id, shape.box)}'
        '<wp:docPr id="$id" name="Imagem $id"/>'
        '<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr>'
        '${_graphicXml(relId, cx, cy, id, xfrm: xfrmXml(cx, cy, rotation: shape.props.rotation, flipH: header.flipH, flipV: header.flipV))}'
        '</wp:anchor></w:drawing>');
  }

  /// `wp:anchor` (até o wrap) a partir da FSPA e do retângulo [box] em
  /// twips relativo à âncora bx/by ([MS-DOC] 2.9.86).
  String _anchorOpen(Fspa fspa, int id, _Box box) {
    final hFrom = switch (fspa.bx) {
      0 => 'margin',
      1 => 'page',
      _ => 'column',
    };
    final vFrom = switch (fspa.by) {
      0 => 'margin',
      1 => 'page',
      _ => 'paragraph',
    };
    final wrap = switch (fspa.wr) {
      1 => '<wp:wrapTopAndBottom/>',
      3 => '<wp:wrapNone/>',
      _ => '<wp:wrapSquare wrapText="bothSides"/>',
    };
    return '<wp:anchor distT="0" distB="0" distL="114300" distR="114300" '
        'simplePos="0" relativeHeight="${251658240 + id}" '
        'behindDoc="${fspa.wr == 3 && fspa.belowText ? 1 : 0}" locked="0" '
        'layoutInCell="1" allowOverlap="1">'
        '<wp:simplePos x="0" y="0"/>'
        '<wp:positionH relativeFrom="$hFrom"><wp:posOffset>${box.left * 635}</wp:posOffset></wp:positionH>'
        '<wp:positionV relativeFrom="$vFrom"><wp:posOffset>${box.top * 635}</wp:posOffset></wp:positionV>'
        '<wp:extent cx="${box.width * 635}" cy="${box.height * 635}"/>'
        '<wp:effectExtent l="0" t="0" r="0" b="0"/>'
        '$wrap';
  }

  /// `wps:wsp` ancorado dentro de `mc:AlternateContent` (Requires="wps"),
  /// a forma que o Word 2010+ grava para autoformas e caixas de texto.
  String _wspXml(_PlacedShape shape, int id, String name,
      {required String spPr,
      String txbx = '',
      required String bodyPr,
      String nvSpPr = '<wps:cNvSpPr/>'}) {
    return '<mc:AlternateContent xmlns:mc="$_nsMc" xmlns:wps="$_nsWps">'
        '<mc:Choice Requires="wps"><w:drawing>${_anchorOpen(shape.fspa, id, shape.box)}'
        '<wp:docPr id="$id" name="${attr(name)} $id"/><wp:cNvGraphicFramePr/>'
        '<a:graphic><a:graphicData uri="$_nsWps"><wps:wsp>'
        '$nvSpPr<wps:spPr>$spPr</wps:spPr>$txbx$bodyPr'
        '</wps:wsp></a:graphicData></a:graphic>'
        '</wp:anchor></w:drawing></mc:Choice></mc:AlternateContent>';
  }

  void _wrapWarning(_PlacedShape shape) {
    if (shape.fspa.wr == 4 || shape.fspa.wr == 5) {
      warn('{n} forma(s) com quebra de texto "justa/através" foram '
          'convertidas com quebra quadrada.');
    }
  }

  /// Geometria da forma: predefinida, livre (custGeom) ou `null` quando a
  /// forma livre não pôde ser traduzida.
  String? _geometryXml(_PlacedShape shape, ArtRecord sp) {
    final spt = shape.header.type;
    final prst = presetGeometry(spt);
    if (prst != null) {
      return presetGeometryXml(prst, spt, shape.props, warn,
          cx: shape.box.width, cy: shape.box.height);
    }
    return customGeometryXml(doc.officeArt.table, sp, shape.props);
  }

  /// Autoforma sem texto: retângulo, elipse, linha, seta, forma livre…
  void _autoShape(_RunSink sink, _Story story, _PlacedShape shape, ArtRecord sp,
      String rPr) {
    final props = shape.props;
    final spt = shape.header.type;
    final isLine = spt == 20 || (spt >= 32 && spt <= 40);
    final filled = !isLine && props.filled;
    // Sem preenchimento nem linha (o fundo de uma tela de desenho, por
    // exemplo) a forma é invisível: não há o que converter.
    if (!filled && !props.lined) return;
    final geometry = _geometryXml(shape, sp);
    if (geometry == null) {
      warn('{n} forma(s) livre(s) com geometria não suportada (fórmulas, '
          'arcos) foram omitidas.');
      return;
    }
    _wrapWarning(shape);
    final cx = shape.box.width * 635;
    final cy = shape.box.height * 635;
    final id = _drawingId++;
    final spPr = '${xfrmXml(cx, cy, rotation: props.rotation, flipH: shape.header.flipH, flipV: shape.header.flipV)}'
        '$geometry'
        '${isLine ? '<a:noFill/>' : fillXml(props, warn)}'
        '${lineXml(props, warn)}'
        '${effectsXml(props, warn)}';
    sink.element(
        rPr,
        _wspXml(shape, id, isLine ? 'Linha' : 'Forma',
            spPr: spPr,
            bodyPr: '<wps:bodyPr/>',
            nvSpPr: shape.header.isConnector || (spt >= 32 && spt <= 40)
                ? '<wps:cNvCnPr/>'
                : '<wps:cNvSpPr/>'));
  }

  /// WordArt: forma sem preenchimento nem contorno com o texto (gtextUNICODE)
  /// numa caixa de texto, na fonte gtextFont, com `a:prstTxWarp` para a
  /// deformação. A cor do texto é a do preenchimento da forma.
  void _wordArt(_RunSink sink, _Story story, _PlacedShape shape, String text,
      String rPr, ArtRecord sp) {
    final props = shape.props;
    final spt = shape.header.type;
    final font = complexString(doc.officeArt.table, sp, 0x00C5);
    final (warp, exact) = textWarp(spt);
    if (!exact) {
      warn('{n} WordArt(s) de formato antigo tiveram a deformação do texto '
          'aproximada.');
    }
    // Efeitos que a caixa de texto não carrega.
    final fillType = props.intOr(0x0180, 0);
    final lostEffects = (props.filled && (props.fixed(0x0182, 1) < 0.999 || fillType != 0)) ||
        props.lined ||
        props.shadowed ||
        props.threeD ||
        props.flag(0x00FF, 0x04, false);
    if (lostEffects) {
      warn('{n} WordArt(s) perderam efeitos de texto (contorno, sombra, '
          'transparência, gradiente ou 3D); o texto, a fonte e a cor foram '
          'mantidos.');
    }
    var color = props.filled
        ? artColor(props[0x0181]) ?? 'FFFFFF'
        : props.lined
            ? artColor(props[0x01C0]) ?? '000000'
            : '000000';
    final opacity = props.filled ? props.fixed(0x0182, 1) : 1.0;
    if (opacity < 0.999) {
      // Sem transparência no texto: mistura com o branco do papel (a marca
      // d'água preta a 50% vira cinza), que é como ela aparece impressa.
      final rgb = int.parse(color, radix: 16);
      int mix(int shift) {
        final c = (rgb >> shift) & 0xFF;
        return (c * opacity + 255 * (1 - opacity)).round().clamp(0, 255);
      }

      color = hex6((mix(16) << 16) | (mix(8) << 8) | mix(0));
    }
    final lines = text.split(RegExp(r'\r\n|\r|\n'));
    while (lines.length > 1 && lines.last.isEmpty) {
      lines.removeLast();
    }
    // Tamanho aproximado: a altura dividida pelas linhas e limitado pela
    // largura (o Word estica o texto até a forma; o tamanho só importa a
    // quem não aplica a deformação).
    final vertical = props.flag(0x00FF, 0x2000, false);
    final along = vertical ? shape.box.height : shape.box.width;
    final across = vertical ? shape.box.width : shape.box.height;
    final longest = lines.fold<int>(1, (m, l) => l.length > m ? l.length : m);
    var points = across / 20 / lines.length / 1.2;
    final byWidth = along / 20 / (longest * 0.55);
    if (byWidth < points) points = byWidth;
    final halfPoints = (points * 2).round().clamp(2, 3276);
    final jc = switch (props.intOr(0x00C2, 1)) {
      2 => 'left',
      3 => 'right',
      4 || 5 => 'both',
      _ => 'center',
    };
    final run = StringBuffer('<w:rPr>');
    if (font != null) {
      final f = attr(font);
      run.write('<w:rFonts w:ascii="$f" w:hAnsi="$f" w:eastAsia="$f" w:cs="$f"/>');
    }
    if (props.flag(0x00FF, 0x20, false)) run.write('<w:b/>');
    if (props.flag(0x00FF, 0x10, false)) run.write('<w:i/>');
    if (props.flag(0x00FF, 0x02, false)) run.write('<w:smallCaps/>');
    if (props.flag(0x00FF, 0x01, false)) run.write('<w:strike/>');
    run.write('<w:color w:val="$color"/><w:sz w:val="$halfPoints"/>'
        '<w:szCs w:val="$halfPoints"/>');
    if (props.flag(0x00FF, 0x08, false)) run.write('<w:u w:val="single"/>');
    run.write('</w:rPr>');
    final content = StringBuffer();
    for (final line in lines) {
      content.write('<w:p><w:pPr><w:spacing w:before="0" w:after="0" '
          'w:line="240" w:lineRule="auto"/><w:jc w:val="$jc"/></w:pPr>');
      if (line.isNotEmpty) {
        content.write('<w:r>$run<w:t xml:space="preserve">${xmlText(line)}</w:t></w:r>');
      }
      content.write('</w:p>');
    }
    _wrapWarning(shape);
    final cx = shape.box.width * 635;
    final cy = shape.box.height * 635;
    final id = _drawingId++;
    sink.element(
        rPr,
        _wspXml(shape, id, 'WordArt',
            spPr: '${xfrmXml(cx, cy, rotation: props.rotation, flipH: shape.header.flipH, flipV: shape.header.flipV)}'
                '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/>'
                '<a:ln><a:noFill/></a:ln>',
            txbx: '<wps:txbx><w:txbxContent>$content</w:txbxContent></wps:txbx>',
            bodyPr: '<wps:bodyPr rot="0" vert="${vertical ? 'vert' : 'horz'}" '
                'wrap="none" lIns="0" tIns="0" rIns="0" bIns="0" anchor="ctr" '
                'anchorCtr="1" fromWordArt="1"><a:prstTxWarp prst="$warp">'
                '<a:avLst/></a:prstTxWarp><a:noAutofit/></wps:bodyPr>'));
  }

  /// Histórias de caixa de texto já emitidas, por desenho (0/1).
  final Map<int, Set<int>> _emittedTextBoxes = {0: {}, 1: {}};

  /// Caixa de texto flutuante (ou autoforma com texto): a forma aponta para
  /// a sua história pelo lTxid (0x0080) — 16 bits altos = índice (1-based)
  /// da história no PlcftxbxTxt/PlcfHdrtxbxTxt, 16 bits baixos = posição na
  /// cadeia ([MS-ODRAW] lTxid; [MS-DOC] 2.8.31 PlcftxbxTxt).
  void _textBox(_RunSink sink, _Story story, _PlacedShape shape, ArtRecord sp,
      String rPr) {
    final label = story.drawingLabel;
    final props = shape.props;
    final txid = props[0x0080];
    final cps = label == 1 ? doc.headerTextboxStoryCps : doc.textboxStoryCps;
    final base = label == 1 ? doc.fib.cpHeaderTextboxes : doc.fib.cpTextboxes;
    if (txid == null) {
      warn('{n} caixa(s) de texto sem identificador de história foram omitidas.');
      return;
    }
    final index = ((txid & 0xFFFF0000) >> 16) - 1;
    final sequence = txid & 0xFFFF;
    if (index < 0 || index + 1 >= cps.length) {
      warn('{n} caixa(s) de texto apontam para uma história inexistente e '
          'foram omitidas.');
      return;
    }
    final out = StringBuffer();
    if (sequence == 0) {
      final inner = _Story(story.part, label, story.subdocStart);
      final from = base + cps[index];
      _writeBlocks(out, inner, from, _withoutGuardMark(from, base + cps[index + 1]));
      _closeOpenFields(out, inner);
      _emittedTextBoxes[label]!.add(index);
    } else {
      warn('{n} caixa(s) de texto encadeada(s): todo o texto da cadeia foi '
          'colocado na primeira caixa.');
    }
    var content = out.toString();
    if (content.isEmpty || content.endsWith('</w:tbl>')) content += '<w:p/>';

    final spt = shape.header.type;
    var geometry = _geometryXml(shape, sp);
    if (geometry == null) {
      warn('{n} forma(s) livre(s) com texto foram convertidas em caixa de '
          'texto retangular.');
      geometry = '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>';
    }
    final isTextBox = spt == 202 || spt == 0;
    final cx = shape.box.width * 635;
    final cy = shape.box.height * 635;
    final id = _drawingId++;
    _wrapWarning(shape);
    sink.element(
        rPr,
        _wspXml(shape, id, isTextBox ? 'Caixa de Texto' : 'Forma',
            nvSpPr: isTextBox ? '<wps:cNvSpPr txBox="1"/>' : '<wps:cNvSpPr/>',
            spPr: '${xfrmXml(cx, cy, rotation: props.rotation, flipH: shape.header.flipH, flipV: shape.header.flipV)}'
                '$geometry${fillXml(props, warn)}${lineXml(props, warn)}'
                '${effectsXml(props, warn)}',
            txbx: '<wps:txbx><w:txbxContent>$content</w:txbxContent></wps:txbx>',
            bodyPr: bodyPrXml(props)));
  }

  /// Avisa sobre histórias de caixa de texto que nenhuma forma referenciou.
  void _warnOrphanTextBoxes() {
    for (final label in const [0, 1]) {
      final live = label == 1 ? doc.liveHeaderTextboxStories : doc.liveTextboxStories;
      final missing = live.where((i) => !_emittedTextBoxes[label]!.contains(i)).length;
      if (missing > 0) {
        warn('$missing caixa(s) de texto ${label == 1 ? 'de cabeçalho/rodapé ' : ''}'
            'não foram convertidas (em desenhos em linha, telas de desenho '
            'ou sem âncora); o texto delas não aparece.');
      }
    }
  }

  String _drawingXml(String relId, int cx, int cy, String? description) {
    final id = _drawingId++;
    final descr = description == null ? '' : ' descr="${attr(description)}"';
    return '<w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/><wp:effectExtent l="0" t="0" r="0" b="0"/>'
        '<wp:docPr id="$id" name="Imagem $id"$descr/>'
        '<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr>'
        '${_graphicXml(relId, cx, cy, id)}'
        '</wp:inline></w:drawing>';
  }

  String _graphicXml(String relId, int cx, int cy, int id, {String? xfrm}) =>
      '<a:graphic><a:graphicData uri="$_nsPic">'
      '<pic:pic><pic:nvPicPr><pic:cNvPr id="$id" name="Imagem $id"/><pic:cNvPicPr/></pic:nvPicPr>'
      '<pic:blipFill><a:blip r:embed="$relId"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
      '<pic:spPr>${xfrm ?? xfrmXml(cx, cy)}'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
      '</pic:pic></a:graphicData></a:graphic>';

  // ---------------------------------------------------------------------------
  // Estilos, numeração, configurações, fontes
  // ---------------------------------------------------------------------------

  /// Nomes canônicos dos estilos internos (sti) que o importador e o Word
  /// reconhecem pelo styleId.
  static const Map<int, String> _builtInNames = {
    0: 'Normal',
    1: 'heading 1', 2: 'heading 2', 3: 'heading 3', 4: 'heading 4',
    5: 'heading 5', 6: 'heading 6', 7: 'heading 7', 8: 'heading 8',
    9: 'heading 9',
    29: 'footnote text', 30: 'annotation text', 31: 'header', 32: 'footer',
    34: 'caption', 38: 'footnote reference', 39: 'annotation reference',
    42: 'endnote reference', 43: 'endnote text',
    62: 'Title', 65: 'Default Paragraph Font', 74: 'Subtitle',
    85: 'Hyperlink', 87: 'Strong', 88: 'Emphasis',
  };

  void _assignStyleIds() {
    final used = <String>{};
    for (var istd = 0; istd < doc.styles.styles.length; istd++) {
      final sd = doc.styles.styles[istd];
      if (sd == null) continue;
      if (sd.stk != StyleDescription.paragraphStyle &&
          sd.stk != StyleDescription.characterStyle) {
        continue;
      }
      final name = _styleName(sd);
      var id = name
          .split(RegExp(r'[^A-Za-z0-9À-ÿ]+'))
          .where((w) => w.isNotEmpty)
          .map((w) => w[0].toUpperCase() + w.substring(1))
          .join();
      if (id.isEmpty) id = 'Estilo$istd';
      var unique = id;
      var n = 2;
      while (!used.add(unique)) {
        unique = '$id${n++}';
      }
      _styleIds[istd] = unique;
    }
  }

  String _styleName(StyleDescription sd) {
    final builtIn = _builtInNames[sd.sti];
    if (builtIn != null) return builtIn;
    final name = sd.name.split(',').first.trim();
    return name.isEmpty ? 'Estilo ${sd.sti}' : name;
  }

  String _stylesXml() {
    final styles = doc.styles;
    final defaultChp = styles.defaultChp;
    final fonts = doc.fonts;
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles $_rootNs><w:docDefaults><w:rPrDefault><w:rPr>');
    final ascii = fonts.nameOf(defaultChp.ftcAscii);
    final fe = fonts.nameOf(defaultChp.ftcFE);
    final other = fonts.nameOf(defaultChp.ftcOther);
    if (ascii != null || fe != null || other != null) {
      b.write('<w:rFonts'
          '${ascii != null ? ' w:ascii="${attr(ascii)}"' : ''}'
          '${other != null ? ' w:hAnsi="${attr(other)}" w:cs="${attr(other)}"' : ''}'
          '${fe != null ? ' w:eastAsia="${attr(fe)}"' : ''}/>');
    }
    b.write('<w:sz w:val="${defaultChp.hps}"/><w:szCs w:val="${defaultChp.hpsBi}"/>'
        // pPrDefault vazio: o PAP padrão do `.doc` (espaçamento 0, linha
        // simples, sem controle de linhas órfãs) é exatamente o padrão do
        // OOXML quando nada é declarado.
        '</w:rPr></w:rPrDefault><w:pPrDefault><w:pPr/></w:pPrDefault>'
        '</w:docDefaults>');
    for (var istd = 0; istd < styles.styles.length; istd++) {
      final sd = styles.styles[istd];
      final id = _styleIds[istd];
      if (sd == null || id == null) continue;
      final isParagraph = sd.stk == StyleDescription.paragraphStyle;
      final isDefault = istd == 0 || (sd.sti == 65 && !isParagraph);
      b.write('<w:style w:type="${isParagraph ? 'paragraph' : 'character'}"'
          '${isDefault ? ' w:default="1"' : ''} w:styleId="${attr(id)}">'
          '<w:name w:val="${attr(_styleName(sd))}"/>');
      final base = sd.istdBase;
      final baseId = base != StyleSheet.nilStyle ? _styleIds[base] : null;
      if (baseId != null) b.write('<w:basedOn w:val="${attr(baseId)}"/>');
      final nextId = isParagraph && sd.istdNext != StyleSheet.nilStyle ? _styleIds[sd.istdNext] : null;
      if (nextId != null && sd.istdNext != istd) b.write('<w:next w:val="${attr(nextId)}"/>');
      if (sd.hidden) b.write('<w:hidden/>');
      if (sd.semiHidden) b.write('<w:semiHidden/>');
      if (sd.qFormat) b.write('<w:qFormat/>');
      if (isParagraph) {
        final pap = styles.paragraphStyle(istd);
        final basePap = baseId != null ? styles.paragraphStyle(base) : ParagraphProperties();
        var numPr = '';
        if (pap.ilfo != basePap.ilfo || pap.ilvl != basePap.ilvl) {
          final valid = pap.ilfo > 0 && doc.lists.lfo(pap.ilfo) != null;
          numPr = '<w:numPr><w:ilvl w:val="${pap.ilvl.clamp(0, 8)}"/>'
              '<w:numId w:val="${valid ? pap.ilfo : 0}"/></w:numPr>';
        }
        final pPr = paragraphPropertiesBody(pap, basePap,
            numPr: numPr, forceIndent: pap.ilfo > 0 && doc.lists.lfo(pap.ilfo) != null);
        if (pPr.isNotEmpty) b.write('<w:pPr>$pPr</w:pPr>');
        final chp = styles.characterStyle(istd);
        final baseChp = baseId != null ? styles.characterStyle(base) : defaultChp;
        b.write(runPropertiesXml(chp, baseChp, fonts));
      } else {
        final chp = styles.characterStyle(istd);
        final baseChp = baseId != null ? styles.characterStyle(base) : defaultChp;
        b.write(runPropertiesXml(chp, baseChp, fonts));
      }
      b.write('</w:style>');
    }
    b.write('</w:styles>');
    return b.toString();
  }

  String _numberingXml() {
    final lists = doc.lists;
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:numbering $_rootNs>');
    for (var a = 0; a < lists.lists.length; a++) {
      final list = lists.lists[a];
      b.write('<w:abstractNum w:abstractNumId="$a">'
          '<w:nsid w:val="${(list.lsid & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0')}"/>'
          '<w:multiLevelType w:val="${list.simple ? 'singleLevel' : 'multilevel'}"/>');
      for (var l = 0; l < list.levels.length; l++) {
        b.write(_levelXml(l, list.levels[l], list.paragraphStyles[l]));
      }
      b.write('</w:abstractNum>');
    }
    for (var k = 0; k < lists.overrides.length; k++) {
      final lfo = lists.overrides[k];
      var abstractId = lists.lists.indexWhere((l) => l.lsid == lfo.lsid);
      if (abstractId < 0) {
        warn('Instância de lista (LFO ${k + 1}) aponta para uma lista '
            'inexistente; a numeração dela foi descartada.');
        abstractId = 0;
        if (lists.lists.isEmpty) continue;
      }
      b.write('<w:num w:numId="${k + 1}"><w:abstractNumId w:val="$abstractId"/>');
      for (final level in lfo.levels) {
        if (!level.overrideStart && level.level == null) continue;
        b.write('<w:lvlOverride w:ilvl="${level.ilvl}">');
        if (level.overrideStart) b.write('<w:startOverride w:val="${level.startAt}"/>');
        if (level.level != null) b.write(_levelXml(level.ilvl, level.level!, StyleSheet.nilStyle));
        b.write('</w:lvlOverride>');
      }
      b.write('</w:num>');
    }
    b.write('</w:numbering>');
    return b.toString();
  }

  static const Map<int, String> _numFormats = {
    0: 'decimal', 1: 'upperRoman', 2: 'lowerRoman', 3: 'upperLetter',
    4: 'lowerLetter', 5: 'ordinal', 6: 'cardinalText', 7: 'ordinalText',
    8: 'hex', 9: 'chicago', 10: 'ideographDigital', 11: 'japaneseCounting',
    12: 'aiueo', 13: 'iroha', 14: 'decimalFullWidth', 15: 'decimalHalfWidth',
    16: 'japaneseLegal', 17: 'japaneseDigitalTenThousand',
    18: 'decimalEnclosedCircle', 19: 'decimalFullWidth2', 20: 'aiueoFullWidth',
    21: 'irohaFullWidth', 22: 'decimalZero', 23: 'bullet', 24: 'ganada',
    25: 'chosung', 26: 'decimalEnclosedFullstop', 27: 'decimalEnclosedParen',
    28: 'decimalEnclosedCircleChinese', 29: 'ideographEnclosedCircle',
    30: 'ideographTraditional', 31: 'ideographZodiac', 255: 'none',
  };

  String _levelXml(int ilvl, ListLevel level, int paragraphStyle) {
    final b = StringBuffer('<w:lvl w:ilvl="$ilvl">');
    b.write('<w:start w:val="${level.startAt}"/>');
    final format = _numFormats[level.nfc];
    if (format == null) {
      warn('Formato de numeração ${level.nfc} sem equivalente: usado "decimal".');
    }
    b.write('<w:numFmt w:val="${format ?? 'decimal'}"/>');
    if (level.noRestart) b.write('<w:lvlRestart w:val="${level.ilvlRestartLim}"/>');
    final styleId = paragraphStyle != StyleSheet.nilStyle ? _styleIds[paragraphStyle] : null;
    if (styleId != null) b.write('<w:pStyle w:val="${attr(styleId)}"/>');
    if (level.legal) b.write('<w:isLgl/>');
    b.write('<w:suff w:val="${switch (level.follow) {
      1 => 'space',
      2 => 'nothing',
      _ => 'tab',
    }}"/>');
    // xst: os caracteres nas posições de rgbxchNums são marcadores de nível.
    final positions = {for (final p in level.levelNumberPositions) if (p > 0) p - 1};
    final lvlText = StringBuffer();
    for (var i = 0; i < level.text.length; i++) {
      final c = level.text.codeUnitAt(i);
      if (positions.contains(i) && c < 9) {
        lvlText.write('%${c + 1}');
      } else {
        lvlText.writeCharCode(c);
      }
    }
    b.write('<w:lvlText w:val="${attr(lvlText.toString())}"/>');
    b.write('<w:lvlJc w:val="${switch (level.jc) {
      1 => 'center',
      2 => 'right',
      _ => 'left',
    }}"/>');
    if (level.grpprlPapx.isNotEmpty) {
      final pap = applyPapSprms(ParagraphProperties(), level.grpprlPapx, 0);
      final pPr = paragraphPropertiesBody(pap, ParagraphProperties());
      if (pPr.isNotEmpty) b.write('<w:pPr>$pPr</w:pPr>');
    }
    if (level.grpprlChpx.isNotEmpty) {
      final base = CharacterProperties();
      final chp = applyChpSprms(base, level.grpprlChpx, 0);
      b.write(runPropertiesXml(chp, base, doc.fonts));
    }
    b.write('</w:lvl>');
    return b.toString();
  }

  String _settingsXml({required bool hasFootnotes, required bool hasEndnotes}) {
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:settings $_rootNs>');
    // Ordem de CT_Settings: mirrorMargins … defaultTabStop, autoHyphenation,
    // consecutiveHyphenLimit, hyphenationZone, doNotHyphenateCaps …
    // evenAndOddHeaders … footnotePr, endnotePr, compat.
    if (doc.mirrorMargins) b.write('<w:mirrorMargins/>');
    b.write('<w:defaultTabStop w:val="${doc.defaultTabStop > 0 ? doc.defaultTabStop : 720}"/>');
    if (doc.autoHyphenation) b.write('<w:autoHyphenation/>');
    if (doc.consecutiveHyphenLimit > 0) {
      b.write('<w:consecutiveHyphenLimit w:val="${doc.consecutiveHyphenLimit}"/>');
    }
    if (doc.hyphenationZone > 0) {
      b.write('<w:hyphenationZone w:val="${doc.hyphenationZone}"/>');
    }
    if (!doc.hyphenateCapitals) b.write('<w:doNotHyphenateCaps/>');
    if (doc.facingPages) b.write('<w:evenAndOddHeaders/>');
    b.write('<w:characterSpacingControl w:val="doNotCompress"/>');
    if (hasFootnotes) {
      b.write('<w:footnotePr><w:footnote w:id="-1"/><w:footnote w:id="0"/></w:footnotePr>');
    }
    if (hasEndnotes) {
      b.write('<w:endnotePr><w:endnote w:id="-1"/><w:endnote w:id="0"/></w:endnotePr>');
    }
    // Documento vindo do formato binário: o Word o abre em modo de
    // compatibilidade 11 (Word 2003), e é com essa geometria que ele foi
    // diagramado.
    b.write('<w:compat><w:compatSetting w:name="compatibilityMode" '
        'w:uri="http://schemas.microsoft.com/office/word" w:val="11"/></w:compat>');
    b.write('</w:settings>');
    return b.toString();
  }

  String _fontTableXml() {
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:fonts $_rootNs>');
    final seen = <String>{};
    for (final font in doc.fonts.fonts) {
      if (font.name.isEmpty || !seen.add(font.name)) continue;
      b.write('<w:font w:name="${attr(font.name)}">');
      if (font.altName != null) b.write('<w:altName w:val="${attr(font.altName!)}"/>');
      b.write('<w:charset w:val="${font.charset.toRadixString(16).toUpperCase().padLeft(2, '0')}"/>');
      b.write('<w:family w:val="${switch (font.family) {
        1 => 'roman',
        2 => 'swiss',
        3 => 'modern',
        4 => 'script',
        5 => 'decorative',
        _ => 'auto',
      }}"/>');
      b.write('<w:pitch w:val="${switch (font.pitch) {
        1 => 'fixed',
        2 => 'variable',
        _ => 'default',
      }}"/>');
      b.write('</w:font>');
    }
    b.write('</w:fonts>');
    return b.toString();
  }
}

extension on _Story {
  static final Expando<String> _noteTags = Expando();

  String? get noteTag => _noteTags[this];
  set noteTag(String? value) => _noteTags[this] = value;
}
