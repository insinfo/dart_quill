/// Verificação de robustez e compatibilidade do editor Office num corpus de
/// documentos reais (modelos AGU/CGU de licitações e contratos, etc.).
///
/// Uso — um ou mais arquivos; para cada um, imprime UMA linha JSON:
///
/// ```sh
/// dart run tool/office_corpus_check.dart arquivo.docx [outro.doc ...]
/// ```
///
/// O lote inteiro é dirigido por `tool/office_corpus_run.dart`, que compila
/// esta ferramenta, roda cada arquivo com tempo-limite e consolida o
/// relatório. Os documentos não fazem parte do repositório (`resources/` está
/// no `.gitignore`).
///
/// Para cada documento:
///  1. `.doc` → DOCX (`convertDocToDocx`);
///  2. importação DOCX (caminho completo e caminho do editor);
///  3. fidelidade de texto: texto de `document.xml` × texto do modelo;
///  4. paginação (mesmas opções do PDF) × páginas que o Word gravou em
///     `docProps/app.xml`;
///  5. PDF do backend;
///  6. JSON embutido e JSON com assets separados (ida e volta);
///  7. exportação sem edição → `DocxValidator` → reimportação com o mesmo texto;
///  8. edição (texto + nota de rodapé + campo de modelo preenchido) →
///     exportação → reimportação;
///  9. editor montado (DOM simulado): abrir, digitar, exportar pelo editor e
///     reimportar.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_doc.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';

import '../test/support/test_helpers.dart';

final _schema = officeQuillSchema();

Future<void> main(List<String> args) async {
  initializeFakeDom();
  for (final path in args) {
    stdout.writeln(jsonEncode(await _check(path)));
  }
}

Future<Map<String, Object?>> _check(String path) async {
  final r = <String, Object?>{'file': path};
  final errors = <String>[];
  r['errors'] = errors;
  final ms = <String, int>{};
  r['ms'] = ms;
  T timed<T>(String phase, T Function() body) {
    final watch = Stopwatch()..start();
    try {
      return body();
    } finally {
      ms[phase] = watch.elapsedMilliseconds;
    }
  }

  Object? step(String phase, Object? Function() body) {
    try {
      return timed(phase, body);
    } catch (e, st) {
      errors.add('$phase: ${_short(e)} @ ${_frame(st)}');
      return null;
    }
  }

  var bytes = File(path).readAsBytesSync();
  r['bytes'] = bytes.length;

  // 1. .doc
  if (isLegacyWordDocument(bytes)) {
    r['format'] = 'doc';
    final converted = step('doc', () => convertDocToDocx(bytes));
    if (converted is! DocToDocxResult) return r;
    r['docWarnings'] = converted.warnings;
    bytes = converted.docx;
  } else if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
    r['format'] = 'docx';
  } else {
    r['format'] = 'desconhecido';
    errors.add('formato: não é DOCX nem DOC');
    return r;
  }

  final archive = step('unzip', () => ZipArchive.decodeBytes(bytes));
  if (archive is! ZipArchive) return r;
  final documentXml = _part(archive, 'word/document.xml') ?? '';
  // Problemas que o ARQUIVO ORIGINAL já tem não contam contra o editor.
  final originalProblems = DocxValidator.validate(bytes).toSet();
  r['originalProblems'] = originalProblems.length;
  List<String> newProblems(Uint8List out) => DocxValidator.validate(out)
      .where((p) => !originalProblems.contains(p))
      .toList();
  final wordPages = RegExp(r'<Pages>(\d+)</Pages>')
      .firstMatch(_part(archive, 'docProps/app.xml') ?? '');
  r['wordPages'] = wordPages == null ? null : int.parse(wordPages[1]!);
  r['app'] = RegExp(r'<Application>([^<]*)</Application>')
      .firstMatch(_part(archive, 'docProps/app.xml') ?? '')?[1];
  r['features'] = {
    'tables': '<w:tbl>'.allMatches(documentXml).length,
    'sections': '<w:sectPr'.allMatches(documentXml).length,
    'footnotes': '<w:footnoteReference'.allMatches(documentXml).length,
    'images': RegExp(r'<(w:drawing|w:pict)\b').allMatches(documentXml).length,
    'textBoxes': '<w:txbxContent'.allMatches(documentXml).length,
    'fields': RegExp(r'<w:(fldSimple|fldChar)\b').allMatches(documentXml).length,
    'sdt': '<w:sdt>'.allMatches(documentXml).length,
    'revisions': RegExp(r'<w:(ins|del) ').allMatches(documentXml).length,
    'comments': '<w:commentReference'.allMatches(documentXml).length,
    'numbered': '<w:numPr>'.allMatches(documentXml).length,
  };

  // 2. importação
  final codec = OfficeDocxCodec();
  final imported = step('import', () => codec.import(bytes));
  if (imported is! OfficeDocxImport) return r;
  final snapshot = imported.snapshot;
  final issues = <String, int>{};
  for (final issue in imported.report.issues) {
    issues[issue.code] = (issues[issue.code] ?? 0) + 1;
  }
  r['issues'] = issues;

  final doc = step('hydrate', () => PMNode.fromJSON(_schema, snapshot.body));
  if (doc is! PMNode) return r;
  r['blocks'] = doc.childCount;

  // 3. fidelidade do texto
  final expected = _squash(_documentText(documentXml));
  final actual = _squash(_modelText(doc));
  r['textChars'] = expected.length;
  r['textMatch'] = expected == actual;
  if (expected != actual) {
    r['textRatio'] =
        expected.isEmpty ? 0 : (actual.length / expected.length * 1000).round() / 1000;
    r['textDiff'] = _firstDiff(expected, actual);
  }

  // 4. paginação
  final graph = step('layout', () => _composer(snapshot).compose(doc));
  if (graph is PageGraph) {
    r['pages'] = graph.pages.length;
    final placed = graph.pages
        .fold<int>(0, (sum, page) => sum + page.footnotes.length);
    r['footnotesPlaced'] = placed;
    r['footnotes'] = officeFootnotesIn(doc).length;
  }
  step('layoutNatural', () {
    r['pagesNatural'] = _composer(snapshot)
        .compose(doc, honorRenderedPageBreaks: false)
        .pages
        .length;
    return null;
  });

  // 5. PDF
  final pdf = step('pdf', () => OfficePdfService().fromSnapshot(snapshot));
  if (pdf is OfficePdfResult) {
    r['pdfPages'] = pdf.pageCount;
    r['pdfBytes'] = pdf.bytes.length;
    if (!_startsWith(pdf.bytes, '%PDF-')) errors.add('pdf: cabeçalho inválido');
  }

  // 6. JSON
  step('jsonEmbedded', () {
    final encoded = officeSnapshotToJson(snapshot).encode();
    final back = officeSnapshotFromJson(jsonDecode(encoded));
    if (!_sameBody(back.body, snapshot.body)) {
      errors.add('jsonEmbedded: corpo diferente após ida e volta');
    }
    r['jsonEmbeddedBytes'] = encoded.length;
    return null;
  });
  step('jsonSeparate', () {
    final saved = officeSnapshotToJson(snapshot,
        mode: OfficeJsonAssetMode.separate);
    final encoded = saved.encode();
    final back = officeSnapshotFromJson(jsonDecode(encoded), assets: {
      for (final a in saved.assets.values) a.id: a.bytes,
    });
    if (!_sameBody(back.body, snapshot.body)) {
      errors.add('jsonSeparate: corpo diferente após ida e volta');
    }
    r['jsonSeparateBytes'] = encoded.length;
    r['jsonAssets'] = saved.assets.length;
    return null;
  });

  // 7. ida e volta sem edição
  step('roundTrip', () {
    final out = codec.exportEdited(snapshot, doc);
    final problems = newProblems(out);
    if (problems.isNotEmpty) {
      errors.add('roundTrip.validator: ${problems.take(3).join(' | ')}');
    }
    final again = PMNode.fromJSON(_schema, codec.import(out).snapshot.body);
    if (_squash(_modelText(again)) != actual) {
      errors.add('roundTrip: texto mudou '
          '${_firstDiff(actual, _squash(_modelText(again)))}');
    }
    r['roundTripBytes'] = out.length;
    return null;
  });

  // 8. edição + nota + campo de modelo
  step('edit', () {
    final first = _firstTextblock(doc);
    if (first == null) return null;
    final tr = Transform(doc)
      ..insert(first, [
        _schema.text('EDITADO {{orgao}} '),
        _schema.node(officeFootnoteNodeName, {
          'noteId': officeNextFootnoteId(doc),
          'noteDoc': officeNewFootnoteContent(_schema, text: 'Nota do teste.')
              .toJSON(),
        }),
      ]);
    officeFillTemplateInto(tr, {'orgao': 'Prefeitura Teste'},
        missing: OfficeTemplateMissing.keep);
    final out = codec.exportEdited(snapshot, tr.doc);
    final problems = newProblems(out);
    if (problems.isNotEmpty) {
      errors.add('edit.validator: ${problems.take(3).join(' | ')}');
    }
    final again =
        PMNode.fromJSON(_schema, codec.import(out).snapshot.body);
    final text = _modelText(again);
    if (!text.contains('EDITADO Prefeitura Teste')) {
      errors.add('edit: texto inserido não voltou');
    }
    final wanted = _squash(_modelText(tr.doc));
    if (!officeFootnotesIn(again)
        .any((n) => officeFootnoteText(n).contains('Nota do teste.'))) {
      errors.add('edit: nota de rodapé não voltou');
    }
    if (_squash(text) != wanted) {
      errors.add('edit: texto mudou ${_firstDiff(wanted, _squash(text))}');
    }
    return null;
  });

  // 9. editor (DOM simulado), caminho do botão Abrir
  step('editor', () {
    final light = codec.import(bytes, includePackageResources: false);
    final s = light.snapshot;
    final host = testAdapter.document.createElement('div');
    testAdapter.document.body.append(host);
    final editor = OfficeWordEditor.mount(
      host: host,
      adapter: testAdapter,
      document: _schema.node('doc', null,
          Fragment.from(_schema.node('paragraph'))),
      schema: _schema,
    );
    try {
      final empty = _schema.node(
          'doc', null, Fragment.from(_schema.node('paragraph')));
      final hv = OfficeDocxCodec.finalSectionRegionVariantsOf(s.headers, _schema);
      final fv = OfficeDocxCodec.finalSectionRegionVariantsOf(s.footers, _schema);
      editor.openDocument(
        PMNode.fromJSON(_schema, s.body),
        setup: OfficeDocxCodec.pageSetupOf(s),
        sections: OfficeDocxCodec.pageSetupsOf(s),
        header: hv['default'] ?? empty,
        footer: fv['default'] ?? empty,
        headerVariants: hv,
        footerVariants: fv,
        titlePage: OfficeDocxCodec.titlePageOf(s),
        evenAndOddHeaders: OfficeDocxCodec.evenAndOddHeadersOf(s),
        sourceDocxBytes: bytes,
        sourceMap: s.sourceMap,
        sectionRegions: OfficeDocxCodec.sectionRegionsOf(s, _schema),
        footnoteNumbering: OfficeDocxCodec.footnoteNumberingOf(s),
        sourceFileName: 'corpus.docx',
        styleCatalog: light.styleCatalog,
      );
      r['editorPages'] = editor.view.pageGraph.pages.length;
      final pos = _firstTextblock(editor.state.doc);
      if (pos != null) {
        editor.view.dispatch(editor.state.tr
          ..setSelection(TextSelection.create(editor.state.doc, pos))
          ..insertText('DIGITADO '));
      }
      final out = editor.exportDocx();
      final problems = newProblems(out);
      if (problems.isNotEmpty) {
        errors.add('editor.validator: ${problems.take(3).join(' | ')}');
      }
      final again = PMNode.fromJSON(_schema, codec.import(out).snapshot.body);
      final text = _squash(_modelText(again));
      final wanted = _squash(_modelText(editor.state.doc));
      if (!text.contains('DIGITADO') && pos != null) {
        errors.add('editor: texto digitado não voltou');
      }
      if (text != wanted) {
        errors.add('editor: texto após exportar ${_firstDiff(wanted, text)}');
      }
    } finally {
      editor.dispose();
      host.remove();
    }
    return null;
  });

  return r;
}

LayoutComposer _composer(OfficeDocumentSnapshot snapshot) => LayoutComposer(
      setup: OfficeDocxCodec.pageSetupOf(snapshot),
      sections: OfficeDocxCodec.pageSetupsOf(snapshot),
      headerVariants:
          OfficeDocxCodec.finalSectionRegionVariantsOf(snapshot.headers, _schema),
      footerVariants:
          OfficeDocxCodec.finalSectionRegionVariantsOf(snapshot.footers, _schema),
      sectionRegions: OfficeDocxCodec.sectionRegionsOf(snapshot, _schema),
      titlePage: OfficeDocxCodec.titlePageOf(snapshot),
      evenAndOddHeaders: OfficeDocxCodec.evenAndOddHeadersOf(snapshot),
      footnoteNumbering: OfficeDocxCodec.footnoteNumberingOf(snapshot),
    );

int? _firstTextblock(PMNode doc) {
  int? found;
  doc.descendants((node, pos, parent, index) {
    if (found != null) return false;
    if (node.isTextblock && node.type.name == 'paragraph') {
      found = pos + 1;
      return false;
    }
    return true;
  });
  return found;
}

String? _part(ZipArchive archive, String name) {
  final data = archive.readBytes(name);
  return data == null ? null : utf8.decode(data, allowMalformed: true);
}

/// Texto visível do corpo segundo o XML: `w:t` (e tabulações/símbolos não
/// contam), sem o conteúdo de caixas de texto, do `mc:Fallback` (cópia VML
/// do mesmo desenho) e do texto excluído em revisões.
String _documentText(String xml) {
  var s = xml
      .replaceAll(RegExp(r'<mc:Fallback>.*?</mc:Fallback>', dotAll: true), '')
      .replaceAll(
          RegExp(r'<w:txbxContent>.*?</w:txbxContent>', dotAll: true), '');
  final out = StringBuffer();
  for (final m in RegExp(r'<w:t(?: [^>]*)?>([^<]*)</w:t>').allMatches(s)) {
    out.write(_unescape(m[1]!));
  }
  return out.toString();
}

String _modelText(PMNode doc) {
  final out = StringBuffer();
  doc.descendants((node, pos, parent, index) {
    if (node.isText) out.write(node.text);
    return true;
  });
  return out.toString();
}

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String _squash(String s) => s.replaceAll(RegExp(r'\s+'), '');

String _firstDiff(String a, String b) {
  var i = 0;
  while (i < a.length && i < b.length && a.codeUnitAt(i) == b.codeUnitAt(i)) {
    i++;
  }
  String around(String s) =>
      s.substring(i.clamp(0, s.length), (i + 40).clamp(0, s.length));
  return '@$i esperado «${around(a)}» obtido «${around(b)}»';
}

bool _sameBody(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

bool _startsWith(Uint8List bytes, String prefix) =>
    bytes.length >= prefix.length &&
    String.fromCharCodes(bytes.sublist(0, prefix.length)) == prefix;

String _short(Object e) {
  final s = '$e'.replaceAll('\n', ' ');
  return s.length > 200 ? '${s.substring(0, 200)}…' : s;
}

String _frame(StackTrace st) {
  for (final line in '$st'.split('\n')) {
    if (line.contains('package:dart_quill/')) {
      return line.replaceAll(RegExp(r'^#\d+\s+'), '').trim();
    }
  }
  return '$st'.split('\n').first;
}
