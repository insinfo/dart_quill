@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart' as ops;
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode cell(String text, {Map<String, dynamic>? attrs}) => schema.node(
      'tableCell',
      attrs,
      Fragment.from(schema.node('paragraph', null,
          text.isEmpty ? Fragment.empty : Fragment.from(schema.text(text)))));
  PMNode row(List<PMNode> cells) =>
      schema.node('tableRow', null, Fragment.from(cells));
  PMNode table(List<PMNode> rows) => schema.node(
      'table',
      {
        'id': 'original',
        'colWidths': [1200, 3000],
        'word': {'alignment': 'center', 'layout': 'fixed'},
      },
      Fragment.from(rows));
  EditorState stateFor(PMNode doc, String text) {
    var position = -1;
    doc.descendants((node, pos, parent, index) {
      if (node.isText && node.text == text) position = pos;
      return true;
    });
    return EditorState.create(EditorStateConfig(
        doc: doc,
        selection: TextSelection.create(doc, position),
        plugins: [history()]));
  }

  PMNode docOf(PMNode table) => schema.node(
      'doc',
      null,
      Fragment.from([
        table,
        schema.node('paragraph', null, Fragment.from(schema.text('Fim'))),
      ]));

  test('split preserves rows, widths, formatting and one-step undo/redo', () {
    final original = docOf(table([
      row([cell('Alfa'), cell('Beta')]),
      row([
        cell('Gama', attrs: {
          'cell': {'background': '#ffff00'}
        }),
        cell('Delta')
      ]),
      row([cell('Epsilon'), cell('Zeta')]),
    ]));
    var state = stateFor(original, 'Delta');
    final selection = state.selection;
    void dispatch(Transaction tr) => state = state.apply(tr);
    expect(ops.splitTable(state, dispatch), isTrue);
    final result = state.doc;
    expect(result.childCount, 4);
    expect(result.child(0).childCount, 1);
    expect(result.child(1).type.name, 'paragraph');
    expect(result.child(1).textContent, '');
    expect(result.child(2).childCount, 2);
    expect(result.child(2).child(0).eq(original.child(0).child(1)), isTrue);
    expect(result.child(2).attrs['colWidths'], [1200, 3000]);
    expect(result.child(2).attrs['word'], original.child(0).attrs['word']);
    expect(result.child(2).attrs['id'], isNull);
    expect(result.textContent, original.textContent);
    expect(state.selection.from, result.child(0).nodeSize + 1);
    expect(undo(state, dispatch), isTrue);
    expect(state.doc.eq(original), isTrue);
    expect(state.selection.eq(selection), isTrue);
    expect(redo(state, dispatch), isTrue);
    expect(state.doc.eq(result), isTrue);
  });

  test('first row inserts a paragraph without empty table or changed rows', () {
    final original = docOf(table([
      row([cell('Alfa'), cell('Beta')])
    ]));
    var state = stateFor(original, 'Beta');
    ops.splitTable(state, (tr) => state = state.apply(tr));
    expect(state.doc.childCount, 3);
    expect(state.doc.child(0).type.name, 'paragraph');
    expect(state.doc.child(1).eq(original.child(0)), isTrue);
    expect(state.selection.from, 1);
  });

  test(
      'nested table splits inside its parent cell and retains neighboring cell',
      () {
    final inner = table([
      row([cell('A'), cell('B')]),
      row([cell('C'), cell('D')])
    ]);
    final outerCell = schema.node('tableCell', null, Fragment.from(inner));
    final original = docOf(table([
      row([outerCell, cell('Vizinha')])
    ]));
    var state = stateFor(original, 'C');
    ops.splitTable(state, (tr) => state = state.apply(tr));
    final outerRow = state.doc.child(0).child(0);
    expect(outerRow.child(1).eq(original.child(0).child(0).child(1)), isTrue);
    expect(outerRow.child(0).children.map((n) => n.type.name),
        ['table', 'paragraph', 'table']);
    expect(state.selection.fromRes.parent.type.name, 'paragraph');
    expect(state.doc.textContent, original.textContent);
  });

  test('rectangular selection splits before its earliest selected row', () {
    final original = docOf(table([
      row([cell('A'), cell('B')]),
      row([cell('C'), cell('D')]),
      row([cell('E'), cell('F')]),
    ]));
    var state = stateFor(original, 'E');
    final map = OfficeTableMap.of(original, 0);
    void dispatch(Transaction tr) => state = state.apply(tr);
    ops.selectCellRange(state, dispatch, map.cellCovering(2, 1)!.pos + 2,
        map.cellCovering(1, 0)!.pos + 2);
    ops.splitTable(state, dispatch);
    expect(state.doc.child(0).textContent, 'AB');
    expect(state.doc.child(2).textContent, 'CDEF');
  });

  test('crossing rowspan is split without duplicate text or shifted columns',
      () {
    final original = docOf(table([
      row([
        cell('Mesclada', attrs: {
          'cell': {'rowspan': 3}
        }),
        cell('A')
      ]),
      row([cell('B')]),
      row([cell('C')]),
    ]));
    var state = stateFor(original, 'B');
    ops.splitTable(state, (tr) => state = state.apply(tr));
    final top = OfficeTableMap.of(state.doc, 0);
    final bottom =
        OfficeTableMap.of(state.doc, state.doc.child(0).nodeSize + 2);
    expect(top.cellCovering(0, 0)!.rowSpan, 1);
    expect(bottom.cellCovering(0, 0)!.rowSpan, 2);
    expect(bottom.cellCovering(0, 0)!.node.textContent, '');
    expect(bottom.cellCovering(0, 1)!.node.textContent, 'B');
    expect(bottom.cellCovering(1, 1)!.node.textContent, 'C');
    expect(state.doc.textContent, original.textContent);
  });

  test(
      'OOXML continuation restarts on lower table and preserves remaining merge',
      () {
    PMNode merged(String text, String value) => cell(text, attrs: {
          'cell': {'vMerge': value},
          'word': {'vMerge': value}
        });
    final original = docOf(table([
      row([merged('Mesclada', 'restart'), cell('A')]),
      row([merged('', 'continue'), cell('B')]),
      row([merged('', 'continue'), cell('C')]),
    ]));
    var state = stateFor(original, 'B');
    ops.splitTable(state, (tr) => state = state.apply(tr));
    final bottom = state.doc.child(2);
    expect(
        (bottom.child(0).child(0).attrs['cell'] as Map)['vMerge'], 'restart');
    expect(
        (bottom.child(0).child(0).attrs['word'] as Map)['vMerge'], 'restart');
    expect(
        (bottom.child(1).child(0).attrs['cell'] as Map)['vMerge'], 'continue');
    expect(state.doc.textContent, original.textContent);
  });

  test('outside table returns false without dispatch', () {
    final state = stateFor(
        docOf(table([
          row([cell('A')])
        ])),
        'Fim');
    expect(
        ops.splitTable(state, (_) => fail('unexpected transaction')), isFalse);
  });
}
