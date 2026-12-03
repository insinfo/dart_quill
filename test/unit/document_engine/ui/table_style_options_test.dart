@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/office/table_style.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart';
import 'package:dart_quill/src/document_engine/ui/table_text_style.dart';
import 'package:dart_quill/src/document_engine/history/history.dart' as history;
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';
import '../../../support/conditional_table_fixture.dart';

void main() {
  test('look options preserve explicit overrides, unknown bits and attributes',
      () {
    const xml = '<w:tblLook w:val="84A0" w:firstRow="0" custom="keep"/>';
    final original = OfficeTableStyle({}, xml);
    expect(original.optionEnabled(OfficeTableStyleOption.headerRow), false);
    for (final option in OfficeTableStyleOption.values) {
      final changed = OfficeTableStyle.withOption(
          xml, option, !original.optionEnabled(option));
      final look = OfficeTableStyle({}, changed);
      for (final other in OfficeTableStyleOption.values) {
        expect(
            look.optionEnabled(other),
            other == option
                ? !original.optionEnabled(other)
                : original.optionEnabled(other));
      }
      expect(changed, contains('custom="keep"'));
      expect(changed, contains('w:val="8'));
    }
    for (final xml in [null, '', '<!--empty-->', '<broken']) {
      final changed = OfficeTableStyle.withOption(
          xml, OfficeTableStyleOption.headerRow, true);
      expect(
          OfficeTableStyle({}, changed)
              .optionEnabled(OfficeTableStyleOption.headerRow),
          true);
    }
  });

  test(
      'options update inherited typography and colours, retain direct formatting and undo independently',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    var state = EditorState.create(EditorStateConfig(
        doc: doc,
        selection: TextSelection.create(doc, 4),
        plugins: [history.history(), officeTableTextStylePlugin()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    List<List<String?>> colours(PMNode value) => [
          for (final row in LayoutComposer()
              .compose(value)
              .pages
              .single
              .fragments
              .whereType<TableFragment>()
              .single
              .rows)
            [for (final cell in row.cells) cell.backgroundColor],
        ];
    final selection = state.selection.toJSON();
    expect(
        setTableStyleOption(
            state, dispatch, OfficeTableStyleOption.headerRow, false),
        true);
    expect(colours(state.doc)[0], ['#A9D18E', '#D9E2F3', '#D9E2F3']);
    expect(
        state.doc.firstChild!.firstChild!.firstChild!.firstChild!.attrs['style']
            ['sizePt'],
        14);
    final direct =
        state.doc.firstChild!.firstChild!.child(1).firstChild!.firstChild!;
    expect(direct.marks.firstWhere((m) => m.type.name == 'font').attrs['value'],
        'Arial');
    expect(direct.marks.firstWhere((m) => m.type.name == 'size').attrs['value'],
        '10.0pt');
    expect(state.selection.toJSON(), selection);
    expect(
        setTableStyleOption(
            state, dispatch, OfficeTableStyleOption.bandedRows, false),
        true);
    expect(colours(state.doc)[0], ['#A9D18E', '#FFFFFF', '#FFFFFF']);
    expect(colours(state.doc)[3][2], '#FFFF00');
    expect(history.undo(state, dispatch), true);
    expect(colours(state.doc)[0][1], '#D9E2F3');
    expect(history.undo(state, dispatch), true);
    expect(state.doc.eq(doc), true);
    expect(history.redo(state, dispatch), true);
    final saved = codec.exportEdited(snapshot, state.doc);
    final reopened = PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
    expect(colours(reopened), colours(state.doc));
    final archive = ZipArchive.decodeBytes(saved);
    expect(archive.readString('word/styles.xml'),
        ZipArchive.decodeBytes(bytes).readString('word/styles.xml'));
    expect(
        RegExp('<w:sz ').allMatches(archive.readString('word/document.xml')!),
        hasLength(1));
  });

  test(
      'all six options round trip without changing row repeat metadata or cell selection',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final snapshot = codec.import(conditionalTableTextFixture()).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    var state = EditorState.create(
        EditorStateConfig(doc: doc, plugins: [officeTableTextStylePlugin()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    final map = OfficeTableMap.of(doc, 0);
    dispatch(state.tr
      ..setSelection(CellSelection.create(doc, map.cells[0].pos,
          map.cells[1].pos, [map.cells[0].pos, map.cells[1].pos])));
    final selection = state.selection.toJSON();
    final rows = doc.firstChild!.children.map((row) => row.attrs).toList();
    for (final enabled in [true, false]) {
      for (final option in OfficeTableStyleOption.values)
        setTableStyleOption(state, dispatch, option, enabled);
      expect(state.selection.toJSON(), selection);
      expect(state.doc.firstChild!.children.map((row) => row.attrs).toList(),
          rows);
      final saved = codec.exportEdited(snapshot, state.doc);
      final reopened =
          PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
      final look = OfficeTableStyle(
          {}, reopened.firstChild!.attrs['word']['tableLookXml']);
      for (final option in OfficeTableStyleOption.values)
        expect(look.optionEnabled(option), enabled);
    }
    var dispatched = false;
    expect(
        setTableStyleOption(state, (_) => dispatched = true,
            OfficeTableStyleOption.headerRow, false),
        false);
    expect(dispatched, false);
  });
}
