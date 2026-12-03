/// Inserir → Letra Capitular: o parágrafo `w:framePr w:dropCap` do Word.
@TestOn('vm')
library;

import 'dart:convert';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/drop_cap.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:dart_quill/src/platform/dom.dart';
import 'package:test/test.dart';

import '../../../support/test_helpers.dart';

void main() {
  final schema = officeQuillSchema();
  late DomAdapter adapter;
  late DomElement host;
  OfficeWordEditor? editor;

  setUpAll(initializeFakeDom);

  setUp(() {
    adapter = testAdapter;
    host = adapter.document.createElement('div');
    adapter.document.body.append(host);
  });

  tearDown(() {
    editor?.dispose();
    editor = null;
    host.remove();
  });

  final text = List.filled(30, 'Era uma vez um texto comprido').join(' ');

  OfficeWordEditor mount() => editor = OfficeWordEditor.mount(
        host: host,
        adapter: adapter,
        document: schema.node('doc', null,
            Fragment.from(schema.node('paragraph', null, schema.text(text)))),
        schema: schema,
      );

  test('Capitular cria o parágrafo da letra e encurta três linhas', () {
    final e = mount();
    e.view.dispatch(
        e.state.tr..setSelection(TextSelection.create(e.state.doc, 5)));
    officeSetDropCap(e, 'drop');
    final doc = e.state.doc;
    expect(doc.childCount, 2);
    expect(doc.child(0).textContent, 'E');
    expect(doc.child(1).textContent, text.substring(1));
    expect(officeDropCapKind(e), 'drop');

    final graph = LayoutComposer(setup: e.pageSetup).compose(doc);
    final fragments = graph.pages.first.fragments.whereType<BlockFragment>();
    final cap = fragments.first;
    final body = fragments.elementAt(1);
    expect(body.yTwips, cap.yTwips, reason: 'a letra não consome altura');
    final insets = [for (final line in body.lines) line.wrapLeftInsetTwips];
    expect(insets.take(3), everyElement(greaterThan(0)));
    expect(insets.skip(4), everyElement(0));

    final out = OfficeDocxCodec(schema: schema).exportDocument(doc);
    expect(DocxValidator.validate(out), isEmpty);
    final xml = utf8.decode(
        ZipArchive.decodeBytes(out).readBytes('word/document.xml')!);
    expect(xml, contains('<w:framePr w:dropCap="drop" w:lines="3"'));
    final reopened = OfficeDocxCodec(schema: schema).import(out).snapshot;
    final reDoc = PMNode.fromJSON(schema, reopened.body);
    expect((reDoc.child(0).attrs['word'] as Map)['framePr']['dropCap'], 'drop');
  });

  test('Nenhuma devolve a letra ao parágrafo', () {
    final e = mount();
    e.view.dispatch(
        e.state.tr..setSelection(TextSelection.create(e.state.doc, 5)));
    officeSetDropCap(e, 'margin');
    expect(officeDropCapKind(e), 'margin');
    officeSetDropCap(e, null);
    expect(e.state.doc.childCount, 1);
    expect(e.state.doc.child(0).textContent, text);
    expect(
        e.state.doc.child(0).firstChild!.marks.any((m) => m.type.name == 'size'),
        isFalse);
  });
}
