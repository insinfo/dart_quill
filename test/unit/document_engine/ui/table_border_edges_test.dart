@TestOn('vm')
library;

import 'package:test/test.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_border_edges.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode cell(String text, {int span = 1, PMNode? nested}) => schema.node(
      'tableCell',
      {'cell': {'colspan': span}},
      Fragment.from([
        schema.node('paragraph', null, Fragment.from(schema.text(text))),
        if (nested != null) nested,
      ]));
  PMNode row(List<PMNode> cells) =>
      schema.node('tableRow', null, Fragment.from(cells));
  PMNode table(List<PMNode> rows) =>
      schema.node('table', null, Fragment.from(rows));
  PMNode doc(PMNode table) => schema.node('doc', null, Fragment.from(table));
  const border = {'val': 'double', 'sizeEighths': 24, 'color': 'C00000'};

  test(
      'shared border of merged cell reaches each neighbor without changing text or grid',
      () {
    final original = doc(table([
      row([cell('merged', span: 2)]),
      row([cell('left'), cell('right')])
    ]));
    final map = OfficeTableMap.of(original, 0);
    var state = EditorState.create(EditorStateConfig(doc: original));
    state = state.apply(state.tr
      ..setSelection(CellSelection.create(original, map.cells.first.pos,
          map.cells.last.pos, map.cells.map((c) => c.pos).toList())));
    expect(
        paintTableBorderEdges(
            state,
            (tr) => state = state.apply(tr),
            {
              map.cells.first.pos: {'bottom'}
            },
            border),
        isTrue);
    expect(state.doc.textContent, original.textContent);
    expect(state.doc.nodeAt(map.cells.first.pos)!.attrs['cell']['colspan'], 2);
    for (final item in map.cells) {
      final edges = state.doc.nodeAt(item.pos)!.attrs['word']['borders'];
      expect(edges.keys, [item.row == 0 ? 'bottom' : 'top']);
      expect(edges.values.single, border);
    }
    expect(state.selection, isA<CellSelection>());
    expect((state.selection as CellSelection).cellPositions,
        map.cells.map((c) => c.pos).toList());
  });

  test('painting nested table never changes surrounding table borders', () {
    final original = doc(table([
      row([
        cell('outside',
            nested: table([
              row([cell('one'), cell('two')]),
            ])),
        cell('neighbor')
      ])
    ]));
    final positions = <int>[];
    original.descendants((node, pos, parent, index) {
      if (node.type.name == 'table') positions.add(pos);
      return true;
    });
    final inner = OfficeTableMap.of(original, positions.last);
    final outer = OfficeTableMap.of(original, 0);
    var state = EditorState.create(EditorStateConfig(doc: original));
    paintTableBorderEdges(
        state,
        (tr) => state = state.apply(tr),
        {
          inner.cells.first.pos: {'right'}
        },
        border);
    expect(
        state.doc.nodeAt(inner.cells.first.pos)!.attrs['word']['borders']
            ['right'],
        border);
    expect(
        state.doc.nodeAt(inner.cells.last.pos)!.attrs['word']['borders']
            ['left'],
        border);
    for (final c in outer.cells)
      expect(state.doc.nodeAt(c.pos)!.attrs, c.node.attrs);
  });

  test(
      'invalid hits are ignored and no-border erases both sides of a shared edge',
      () {
    final original = doc(table([
      row([cell('one'), cell('two')])
    ]));
    final map = OfficeTableMap.of(original, 0);
    var state = EditorState.create(EditorStateConfig(doc: original));
    expect(
        paintTableBorderEdges(
            state,
            (_) => fail('invalid hit dispatched'),
            {
              -1: {'top'},
              0: {'left'},
              map.cells.first.pos: {'diagonal'}
            },
            border),
        isFalse);
    paintTableBorderEdges(
        state,
        (tr) => state = state.apply(tr),
        {
          map.cells.first.pos: {'right'}
        },
        border);
    paintTableBorderEdges(state, (tr) => state = state.apply(tr), {
      map.cells.last.pos: {'left'}
    }, {
      'val': 'nil'
    });
    expect(
        state.doc.nodeAt(map.cells.first.pos)!.attrs['word']['borders']
            ['right'],
        {'val': 'nil'});
    expect(
        state.doc.nodeAt(map.cells.last.pos)!.attrs['word']['borders']['left'],
        {'val': 'nil'});
  });
}
