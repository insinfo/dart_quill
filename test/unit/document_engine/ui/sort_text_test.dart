import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/sort_text.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode p(String text) =>
      schema.node('paragraph', null, Fragment.from([schema.text(text)]));
  List<String> sorted(List<String> input, OfficeSortOptions options) =>
      officeSortedParagraphs(input.map(p).toList(), options)
          .map((n) => n.textContent)
          .toList();

  test(
      'Word numeric order puts non-numbers first and respects Portuguese decimals',
      () {
    expect(
        sorted(
            ['10', '2', '1,5', '-4', 'texto'],
            const OfficeSortOptions(
                keys: [OfficeSortKey(type: OfficeSortType.number)])),
        ['texto', '-4', '1,5', '2', '10']);
    expect(officeSortNumber('R\$ 1.234,56', 'pt-BR'), 1234.56);
    expect(officeSortNumber('1,234.56', 'en-US'), 1234.56);
  });
  test('Word chronological order validates calendar dates', () {
    expect(
        sorted(
            ['03/12/2026', '02/01/2027', '10/02/2026'],
            const OfficeSortOptions(
                keys: [OfficeSortKey(type: OfficeSortType.date)])),
        ['10/02/2026', '03/12/2026', '02/01/2027']);
    expect(officeSortDate('31/02/2026', 'pt-BR'), isNull);
    expect(officeSortDate('2026-12-03', 'pt-BR'), DateTime.utc(2026, 12, 3));
  });
  test(
      'header and three keys retain stable equal-key ordering and original nodes',
      () {
    final rows = ['Cabeçalho', 'B\t2\t1', 'A\t1\t2', 'A\t1\t1', 'A\t1\t1']
        .map(p)
        .toList();
    final result = officeSortedParagraphs(
        rows,
        const OfficeSortOptions(header: true, keys: [
          OfficeSortKey(field: 1),
          OfficeSortKey(field: 2, type: OfficeSortType.number),
          OfficeSortKey(
              field: 3, type: OfficeSortType.number, descending: true),
        ]));
    expect(result, [rows[0], rows[2], rows[3], rows[4], rows[1]]);
    expect(identical(result[0], rows[0]), isTrue);
  });
  test('selection ending at next paragraph start excludes that paragraph', () {
    final doc =
        schema.node('doc', null, Fragment.from([p('C'), p('B'), p('A')]));
    final state = EditorState.create(EditorStateConfig(
        doc: doc, selection: TextSelection.create(doc, 1, 7)));
    final range = officeSortRange(state);
    expect(range.blocks.map((n) => n.textContent), ['C', 'B']);
    expect([range.from, range.to], [0, 6]);
    final caret = EditorState.create(
        EditorStateConfig(doc: doc, selection: TextSelection.create(doc, 4)));
    expect(officeSortRange(caret).blocks, hasLength(3));
  });
  test('automatic sort type recognizes Portuguese number and date', () {
    expect(officeGuessSortType('1,5', 'pt-BR'), OfficeSortType.number);
    expect(officeGuessSortType('03/12/2026', 'pt-BR'), OfficeSortType.date);
    expect(officeGuessSortType('Capítulo 2', 'pt-BR'), OfficeSortType.text);
  });
  PMNode table(List<List<String>> rows) => schema.node(
      'table',
      {
        'colWidths': [2400, 1800]
      },
      Fragment.from([
        for (var r = 0; r < rows.length; r++)
          schema.node(
              'tableRow',
              {'rowId': 'row$r'},
              Fragment.from([
                for (var c = 0; c < rows[r].length; c++)
                  schema.node('tableCell', {'cellId': '$r:$c'},
                      Fragment.from(p(rows[r][c]))),
              ])),
      ]));
  final data = [
    ['Nome', 'Quantidade'],
    ['Banana', '10'],
    ['Abacate', '2'],
    ['Banana', '3']
  ];
  EditorState tableState(PMNode t) {
    final doc = schema.node('doc', null, Fragment.from(t));
    return EditorState.create(
        EditorStateConfig(doc: doc, selection: TextSelection.create(doc, 4)));
  }

  test('table caret resolves rows instead of flattening paragraphs', () {
    final t = table(data);
    final range = officeSortRange(tableState(t));
    expect(range.error, isNull);
    expect(range.table!.table, same(t));
    expect(range.blocks, hasLength(4));
    final sortedRows = officeSortedParagraphs(
        range.blocks,
        const OfficeSortOptions(
            header: true,
            keys: [OfficeSortKey(field: 2, type: OfficeSortType.number)]));
    expect(sortedRows, [t.child(0), t.child(2), t.child(3), t.child(1)]);
    expect(sortedRows[3].attrs['rowId'], 'row1');
    expect(sortedRows[3].child(1).attrs['cellId'], '1:1');
    expect([range.from, range.to], [1, t.nodeSize - 1]);
  });
  test(
      'table secondary key and no-header option preserve stable row associations',
      () {
    final t = table([
      ['Banana', '3'],
      ['Abacate', '2'],
      ['Banana', '10'],
      ['Banana', '10']
    ]);
    final rows = officeSortedParagraphs(
        t.children.toList(),
        const OfficeSortOptions(keys: [
          OfficeSortKey(field: 1),
          OfficeSortKey(
              field: 2, type: OfficeSortType.number, descending: true),
        ]));
    expect(rows, [t.child(1), t.child(2), t.child(3), t.child(0)]);
  });
  test(
      'table row rectangle and text selection restrict sorting to selected rows',
      () {
    var state = tableState(table(data));
    final map = OfficeTableMap.of(state.doc, 0);
    final selected =
        map.cells.where((cell) => cell.row == 1 || cell.row == 2).toList();
    final cellSelection = CellSelection.create(state.doc, selected.last.pos,
        selected.first.pos, selected.map((cell) => cell.pos).toList());
    state = state.apply(state.tr..setSelection(cellSelection));
    final range = officeSortRange(state);
    expect(range.firstRow, 1);
    expect(
        range.blocks.map((row) => row.textContent), ['Banana10', 'Abacate2']);
    state = state.apply(state.tr
      ..setSelection(TextSelection.create(state.doc, selected.first.pos + 2,
          selected.last.pos + selected.last.node.nodeSize - 2)));
    expect(officeSortRange(state).blocks, range.blocks);
  });
  test('table node selection and nested table caret use the selected table',
      () {
    final inner = table(data);
    final outer = schema.node(
        'table',
        null,
        Fragment.from(schema.node(
            'tableRow',
            null,
            Fragment.from(
                schema.node('tableCell', null, Fragment.from(inner))))));
    var state = tableState(outer);
    state =
        state.apply(state.tr..setSelection(TextSelection.create(state.doc, 7)));
    expect(officeSortRange(state).table!.table, same(inner));
    state =
        state.apply(state.tr..setSelection(NodeSelection.create(state.doc, 0)));
    expect(officeSortRange(state).table!.table, same(outer));
  });
  for (final attribute in [
    {
      'cell': {'colspan': 2}
    },
    {
      'cell': {'rowspan': 2}
    },
    {
      'word': {'vMerge': 'continue'}
    }
  ]) {
    test('table sort rejects merged cells $attribute before touching content',
        () {
      final t = table(data);
      final firstRow = t.child(0);
      final mergedCell =
          firstRow.child(0).type.create(attribute, firstRow.child(0).content);
      final changed = t.copy(Fragment.from([
        firstRow.copy(Fragment.from([mergedCell, firstRow.child(1)])),
        ...t.children.skip(1),
      ]));
      expect(officeSortRange(tableState(changed)).error,
          contains('células mescladas'));
    });
  }
}
