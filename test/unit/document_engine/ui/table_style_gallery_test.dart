@TestOn('vm')
library;

import 'dart:convert';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart';
import 'package:dart_quill/src/document_engine/ui/table_text_style.dart';
import 'package:dart_quill/src/document_engine/history/history.dart' as history;
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';
import '../../../support/conditional_table_fixture.dart';

void main() {
  test(
      'catalog retains resolved table styles through copy and serialized history',
      () {
    final source = OfficeDocxCodec(schema: officeQuillSchema())
        .import(conditionalTableTextFixture())
        .styleCatalog!;
    for (final catalog in [
      source,
      source.copy(),
      OfficeStyleCatalog.fromHistoryJson(
          jsonDecode(jsonEncode(source.toHistoryJson())))
    ]) {
      expect(catalog.tableStyles.map((s) => s.id),
          ['ConditionalBase', 'ConditionalExample']);
      expect(
          catalog.tablePresentation('ConditionalExample')!['cell']['run']
              ['fontAscii'],
          'Courier New');
      expect(
          catalog.tablePresentation('ConditionalExample')!['regions']
              ['firstRow']['run']['bold'],
          true);
      expect(catalog.tableTextContext['defaultParagraphStyleId'], 'Normal');
    }
  });

  test(
      'switch table style retains direct formatting, flags, selection, undo and DOCX definitions',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final imported = codec.import(bytes);
    final doc = PMNode.fromJSON(schema, imported.snapshot.body);
    var state = EditorState.create(EditorStateConfig(
        doc: doc,
        selection: TextSelection.create(doc, 4),
        plugins: [history.history(), officeTableTextStylePlugin()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    final catalog = imported.styleCatalog!;
    List<List<String?>> colours(PMNode doc) => [
          for (final row in LayoutComposer()
              .compose(doc)
              .pages
              .single
              .fragments
              .whereType<TableFragment>()
              .single
              .rows)
            [for (final c in row.cells) c.backgroundColor]
        ];
    expect(setTableStyle(state, dispatch, catalog, 'ConditionalBase'), true);
    final selection = state.selection.toJSON();
    expect(state.doc.firstChild!.attrs['word']['styleId'], 'ConditionalBase');
    expect(state.doc.firstChild!.attrs['word']['tableLookXml'],
        doc.firstChild!.attrs['word']['tableLookXml']);
    expect(colours(state.doc)[0], ['#A9D18E', '#D9E2F3', '#D9E2F3']);
    expect(colours(state.doc)[1][1], '#FFFFFF');
    expect(colours(state.doc)[4][1], '#D9E2F3');
    expect(colours(state.doc)[3][2], '#FFFF00');
    final p = state.doc.firstChild!.firstChild!.firstChild!.firstChild!;
    expect(p.attrs['style']['sizePt'], 14);
    expect(p.attrs['style']['align'], 'right');
    final direct =
        state.doc.firstChild!.firstChild!.child(1).firstChild!.firstChild!;
    expect(direct.marks.firstWhere((m) => m.type.name == 'font').attrs['value'],
        'Arial');
    expect(direct.marks.firstWhere((m) => m.type.name == 'size').attrs['value'],
        '10.0pt');
    expect(direct.marks.any((m) => m.type.name == 'italic'), true);
    expect(setTableStyle(state, dispatch, catalog, 'ConditionalBase'), false);
    expect(setTableStyle(state, dispatch, catalog, 'missing'), false);
    final saved = codec.exportEdited(imported.snapshot, state.doc);
    final reopened = PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
    expect(reopened.firstChild!.attrs['word']['styleId'], 'ConditionalBase');
    expect(colours(reopened), colours(state.doc));
    expect(
        reopened.firstChild!.firstChild!.firstChild!.firstChild!.attrs['style']
            ['sizePt'],
        14);
    expect(ZipArchive.decodeBytes(saved).readString('word/styles.xml'),
        ZipArchive.decodeBytes(bytes).readString('word/styles.xml'));
    expect(history.undo(state, dispatch), true);
    expect(state.doc.eq(doc), true);
    expect(state.selection.toJSON(), selection);
    expect(history.redo(state, dispatch), true);
    expect(state.doc.firstChild!.attrs['word']['styleId'], 'ConditionalBase');
    expect(setTableStyle(state, dispatch, catalog, 'ConditionalExample'), true);
    expect(colours(state.doc)[0], colours(doc)[0]);
    expect(history.undo(state, dispatch), true);
    expect(state.doc.firstChild!.attrs['word']['styleId'], 'ConditionalBase');
  });
  test(
      'applying a text style to an imported unstyled table replaces inherited defaults',
      () {
    final zip = ZipArchive.decodeBytes(conditionalTableTextFixture());
    zip.setFile(
        'word/document.xml',
        utf8.encode(zip
            .readString('word/document.xml')!
            .replaceAll('<w:tblStyle w:val="ConditionalExample"/>', '')));
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final imported = codec.import(zip.encode());
    final doc = PMNode.fromJSON(schema, imported.snapshot.body);
    expect((doc.firstChild!.attrs['word'] as Map)['styleId'], isNull);
    var state = EditorState.create(EditorStateConfig(
        doc: doc,
        selection: TextSelection.create(doc, 4),
        plugins: [history.history(), officeTableTextStylePlugin()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    expect(
        setTableStyle(
            state, dispatch, imported.styleCatalog!, 'ConditionalExample'),
        true);
    final first = state.doc.firstChild!.firstChild!.firstChild!.firstChild!;
    expect(first.attrs['style']['sizePt'], 18);
    expect(
        first.firstChild!.marks
            .firstWhere((m) => m.type.name == 'font')
            .attrs['value'],
        'Courier New');
    expect(
        first.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '18.0pt');
    final direct =
        state.doc.firstChild!.firstChild!.child(1).firstChild!.firstChild!;
    expect(direct.marks.firstWhere((m) => m.type.name == 'font').attrs['value'],
        'Arial');
    expect(direct.marks.firstWhere((m) => m.type.name == 'size').attrs['value'],
        '10.0pt');
    expect(history.undo(state, dispatch), true);
    expect(state.doc.eq(doc), true);
  });
}
