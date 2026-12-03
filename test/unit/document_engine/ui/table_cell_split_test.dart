@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_cell_split.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode cell(String text, {Map<String, dynamic>? attrs}) => schema.node(
      'tableCell',
      attrs,
      Fragment.from(text
          .split('|')
          .map((part) => schema.node('paragraph', null,
              part.isEmpty ? Fragment.empty : Fragment.from(schema.text(part))))
          .toList()));
  PMNode row(List<PMNode> cells) =>
      schema.node('tableRow', null, Fragment.from(cells));
  PMNode doc(List<PMNode> rows) => schema.node(
      'doc',
      null,
      Fragment.from(schema.node(
          'table',
          {
            'colWidths': [3000, 1800]
          },
          Fragment.from(rows))));
  EditorState stateFor(PMNode doc) => EditorState.create(EditorStateConfig(
      doc: doc, selection: TextSelection.create(doc, 4), plugins: [history()]));
  PMNode regular() => doc([
        row([cell('Primeiro|Segundo|Terceiro'), cell('Vizinha')]),
        row([cell('Inferior'), cell('Final')])
      ]);

  test(
      'columns distribute paragraphs, preserve widths and neighboring spans, undo atomically',
      () {
    final original = regular();
    var state = stateFor(original);
    void dispatch(Transaction tr) => state = state.apply(tr);
    expect(splitTableCells(state, dispatch, columns: 2, rows: 1), isTrue);
    final result = state.doc;
    final table = result.child(0);
    expect(table.attrs['colWidths'], [1500, 1500, 1800]);
    expect(table.child(0).children.map((c) => c.textContent),
        ['PrimeiroSegundo', 'Terceiro', 'Vizinha']);
    expect(table.child(1).child(0).attrs['cell']['colspan'], 2);
    expect(table.child(1).textContent, 'InferiorFinal');
    expect((state.selection as CellSelection).cellPositions.length, 2);
    expect(undo(state, dispatch), isTrue);
    expect(state.doc.eq(original), isTrue);
    expect(redo(state, dispatch), isTrue);
    expect(state.doc.eq(result), isTrue);
  });

  test('rows retain paragraphs in first cell and merge neighbor vertically',
      () {
    var state = stateFor(regular());
    splitTableCells(state, (tr) => state = state.apply(tr),
        columns: 1, rows: 3);
    final table = state.doc.child(0);
    expect(table.childCount, 4);
    expect(table.child(0).child(0).textContent, 'PrimeiroSegundoTerceiro');
    expect(table.child(1).textContent, '');
    expect(table.child(2).textContent, '');
    expect(table.child(0).child(1).attrs['word']['vMerge'], 'restart');
    expect(table.child(1).child(1).attrs['word']['vMerge'], 'continue');
    expect(table.child(2).child(1).attrs['word']['vMerge'], 'continue');
    expect(table.child(3).textContent, 'InferiorFinal');
  });

  test('combined colspan and omitted rowspan become a rectangular 2 by 2 grid',
      () {
    final original = doc([
      row([
        cell('Merged', attrs: {
          'cell': {'colspan': 2, 'rowspan': 2}
        }),
        cell('A')
      ]),
      row([cell('B')])
    ]);
    var state = stateFor(original);
    expect(
        splitTableCells(state, (tr) => state = state.apply(tr),
            columns: 2, rows: 2),
        isTrue);
    final table = state.doc.child(0);
    expect(table.childCount, 2);
    expect(table.child(0).childCount, 3);
    expect(table.child(1).childCount, 3);
    expect(table.textContent, 'MergedAB');
    expect(table.child(0).child(0).attrs['word']['vMerge'], isNull);
  });

  test('subdivision apportions explicit row height without multiplying it', () {
    final cells = row([cell('A'), cell('B')]);
    final sizedRow = cells.type.create({
      'word': {'heightTwips': 1000, 'heightRule': 'exact'}
    }, cells.content);
    var state = stateFor(doc([sizedRow]));
    splitTableCells(state, (tr) => state = state.apply(tr),
        columns: 1, rows: 3);
    final heights = state.doc
        .child(0)
        .children
        .map((row) => row.attrs['word']['heightTwips'] as int)
        .toList();
    expect(heights, [333, 334, 333]);
    expect(heights.reduce((a, b) => a + b), 1000);
    expect(state.doc.child(0).child(0).attrs['word']['heightRule'], 'exact');
  });

  test('OOXML continuation resolves to merged owner without losing text', () {
    final original = doc([
      row([
        cell('Merged', attrs: {
          'word': {'vMerge': 'restart'}
        }),
        cell('A')
      ]),
      row([
        cell('', attrs: {
          'word': {'vMerge': 'continue'}
        }),
        cell('B')
      ]),
    ]);
    var state = stateFor(original);
    final map = OfficeTableMap.of(original, 0);
    state = state.apply(state.tr
      ..setSelection(
          TextSelection.create(original, map.cellCovering(1, 0)!.pos + 2)));
    expect(
        splitTableCells(state, (tr) => state = state.apply(tr),
            columns: 1, rows: 2),
        isTrue);
    final table = state.doc.child(0);
    expect(table.childCount, 2);
    expect(table.child(0).child(0).textContent, 'Merged');
    expect(table.child(1).child(0).textContent, '');
    expect(table.child(0).child(0).attrs['word']['vMerge'], isNull);
    expect(table.child(1).child(1).textContent, 'B');
  });

  for (final merge in [true, false]) {
    test('multiple selection supports mergeFirst=$merge', () {
      var state = stateFor(regular());
      final map = OfficeTableMap.of(state.doc, 0);
      final positions =
          map.cells.where((c) => c.row == 0).map((c) => c.pos).toList();
      state = state.apply(state.tr
        ..setSelection(CellSelection.create(
            state.doc, positions.first, positions.last, positions)));
      splitTableCells(state, (tr) => state = state.apply(tr),
          columns: 2, rows: 1, mergeFirst: merge);
      expect(state.doc.child(0).child(0).childCount, merge ? 2 : 4);
      expect(
          state.doc.textContent, 'PrimeiroSegundoTerceiroVizinhaInferiorFinal');
    });
  }

  test(
      'invalid counts do not dispatch and vertical division survives edited DOCX export',
      () async {
    final codec = OfficeDocxCodec(schema: schema);
    final base = codec.exportDocument(regular());
    final source = codec.import(base).snapshot;
    var state = stateFor(PMNode.fromJSON(schema, source.body));
    final before = state.doc;
    expect(
        splitTableCells(state, (_) => fail('invalid dispatch'),
            columns: 0, rows: 1),
        isFalse);
    expect(state.doc, same(before));
    splitTableCells(state, (tr) => state = state.apply(tr),
        columns: 2, rows: 3);
    final bytes = await codec.exportEditedFromDocxAsync(
        base, source.sourceMap, state.doc);
    final table =
        PMNode.fromJSON(schema, codec.import(bytes).snapshot.body).child(0);
    expect(table.childCount, 4);
    expect(table.child(0).childCount, 3);
    expect(table.child(0).child(2).attrs['word']['vMerge'], 'restart');
    expect(table.child(2).child(2).attrs['word']['vMerge'], 'continue');
    expect(table.textContent, 'PrimeiroSegundoTerceiroVizinhaInferiorFinal');
    expect(table.child(3).child(0).attrs['word']['gridSpan'], 2);
  });
  test('Delta split preserves pixel widths, default borders, padding and undo', () async {
    final original = importQuillDelta([
      for (final width in [40, 160])
        {'insert': '\n', 'attributes': {'table-col': {'width': '$width'}}},
      for (var r = 0; r < 2; r++)
        for (var c = 0; c < 2; c++) ...[
          {'insert': 'R${r}C$c'},
          {'insert': '\n', 'attributes': {'table-cell-block': 'c$r$c',
            'table-cell': {'data-row': 'r$r', 'background': '#FFFF00'}}},
        ],
    ], schema).doc;
    var state = stateFor(original);
    void dispatch(Transaction tr) => state = state.apply(tr);
    expect(splitTableCells(state, dispatch, columns: 2, rows: 2), isTrue);
    final result = state.doc;
    expect(result.child(0).attrs['colWidths'], [300, 300, 2400]);
    final codec = OfficeDocxCodec(schema: schema);
    final source = codec.exportDocument(schema.node('doc', null,
        Fragment.from([schema.node('paragraph')])));
    final sourceMap = codec.import(source).snapshot.sourceMap;
    for (final bytes in [codec.exportDocument(result),
      await codec.exportEditedFromDocxAsync(source, sourceMap, result)]) {
      final imported = PMNode.fromJSON(schema, codec.import(bytes).snapshot.body);
      expect(imported.child(0).attrs['colWidths'], [300, 300, 2400]);
      expect(imported.textContent, original.textContent);
      final cells = LayoutComposer().compose(imported).pages.single.fragments
          .whereType<TableFragment>().single.rows.expand((r) => r.cells);
      for (final cell in cells) {
        expect(cell.borders.top!.isVisible, isTrue);
        expect(cell.borders.right!.widthTwips, 15);
        expect(cell.marginLeftTwips, 60);
        expect(cell.backgroundColor, '#FFFF00');
      }
    }
    expect(undo(state, dispatch), isTrue);
    expect(state.doc.eq(original), isTrue);
    expect(redo(state, dispatch), isTrue);
    expect(state.doc.eq(result), isTrue);
  });

  test('split retains intentionally borderless Word tables and custom margins', () {
    final original = regular();
    final table = original.child(0);
    final wordDoc = original.copy(Fragment.from([table.type.create({
      ...table.attrs,
      'word': {'layout': 'fixed', 'cellMargins': {
        'left': {'type': 'dxa', 'value': 240},
      }},
    }, table.content)]));
    var state = stateFor(wordDoc);
    splitTableCells(state, (tr) => state = state.apply(tr), columns: 2, rows: 1);
    expect(state.doc.child(0).attrs['word']['borders'], isNull);
    expect(state.doc.child(0).attrs['word']['cellMargins']['left']['value'], 240);
    final codec = OfficeDocxCodec(schema: schema);
    final reopened = PMNode.fromJSON(schema,
        codec.import(codec.exportDocument(state.doc)).snapshot.body);
    expect(reopened.child(0).attrs['word']['borders'], isNull);
    expect(reopened.child(0).attrs['word']['cellMargins']['left']['value'], 240);
  });

}
