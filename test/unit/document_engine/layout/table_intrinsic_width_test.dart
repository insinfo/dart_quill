@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode p(String text) => schema.node(
      'paragraph',
      {
        'style': {'family': 'Arial', 'sizePt': 12},
      },
      text.isEmpty ? Fragment.empty : Fragment.from([schema.text(text)]));
  PMNode table(List<int> widths, List<List<PMNode>> contents,
          {bool fixed = false}) =>
      schema.node(
          'table',
          {
            'colWidths': widths,
            'word': {
              'width': {'type': 'auto', 'value': 0},
              if (fixed) 'layout': 'fixed'
            },
          },
          Fragment.from([
            schema.node(
                'tableRow',
                null,
                Fragment.from([
                  for (final blocks in contents)
                    schema.node('tableCell', null, Fragment.from(blocks)),
                ])),
          ]));
  TableFragment compose(PMNode node) => LayoutComposer()
      .compose(schema.node('doc', null, Fragment.from([node])))
      .pages
      .single
      .fragments
      .whereType<TableFragment>()
      .single;

  test(
      'implicit Word AutoFit grows for words but preserves sufficient preferred widths',
      () {
    final auto = compose(table([
      400,
      1800
    ], [
      [p('Quantidade')],
      [p('Valor')]
    ]));
    expect(auto.rows.first.cells.first.widthTwips, greaterThan(400));
    expect(auto.rows.first.cells.first.blocks.single.lines, hasLength(1));
    expect(auto.rows.first.cells.last.widthTwips, 1800);
    final sentence = compose(table([
      1500
    ], [
      [p('uma frase com várias palavras')]
    ]));
    expect(sentence.rows.first.cells.single.widthTwips, 1500);
    expect(sentence.rows.first.cells.single.blocks.single.lines.length,
        greaterThan(1));
    final fixed = compose(table([
      400,
      1800
    ], [
      [p('Quantidade')],
      [p('Valor')]
    ], fixed: true));
    expect(fixed.rows.first.cells.first.widthTwips, 400);
  });

  test(
      'nested minimum width grows parent cell and empty imported terminator has no height',
      () {
    final inner = table([
      400,
      400,
      400
    ], [
      [p('Nome')],
      [p('Quantidade')],
      [p('Valor')]
    ]);
    final end = schema.node('paragraph', {'word': <String, dynamic>{}});
    final outer = table([
      1800,
      1800,
      1800
    ], [
      [p('Nome'), inner, end],
      [p('Quantidade')],
      [p('Valor')],
    ]);
    final cell = compose(outer).rows.single.cells.first;
    final nested = cell.tables.single;
    final innerWidth =
        nested.rows.single.cells.fold<int>(0, (sum, c) => sum + c.widthTwips);
    expect(innerWidth, greaterThan(1200));
    expect(cell.widthTwips,
        innerWidth + cell.marginLeftTwips + cell.marginRightTwips);
    for (final c in nested.rows.single.cells) {
      expect(c.blocks.single.lines, hasLength(1));
    }
    expect(cell.blocks.last.heightTwips, 0);
    expect(cell.blocks.last.docPos, greaterThan(nested.docPos));
    expect(cell.contentHeightTwips,
        cell.blocks.first.heightTwips + nested.heightTwips);
    // Typing in the terminator makes it visible again without dropping a node.
    final typed = compose(table([
      1800,
      1800,
      1800
    ], [
      [p('Nome'), inner, p('Depois')],
      [p('Quantidade')],
      [p('Valor')],
    ])).rows.single.cells.first;
    expect(typed.blocks.last.heightTwips, greaterThan(0));
    expect(typed.contentHeightTwips, greaterThan(cell.contentHeightTwips));
  });

  test('merged cells use existing space without inflating narrow grid strips',
      () {
    final merged = schema.node(
        'table',
        {
          'colWidths': [700, 40, 8000, 6],
          'word': {
            'width': {'type': 'auto', 'value': 0}
          },
        },
        Fragment.from([
          schema.node(
              'tableRow',
              null,
              Fragment.from([
                schema.node(
                    'tableCell',
                    {
                      'word': {'gridSpan': 2}
                    },
                    Fragment.from([p('Item')])),
                schema.node(
                    'tableCell',
                    {
                      'word': {'gridSpan': 2}
                    },
                    Fragment.from([p('Descritivo com várias palavras')])),
              ])),
        ]));
    final cells = compose(merged).rows.single.cells;
    expect(cells.first.widthTwips, 740);
    expect(cells.last.widthTwips, 8006);
  });

  test('intrinsic widths remain bounded by the available page width', () {
    final huge = List.filled(300, 'W').join();
    final result = compose(table([
      400,
      400
    ], [
      [p(huge)],
      [p(huge)]
    ]));
    final total =
        result.rows.single.cells.fold<int>(0, (sum, c) => sum + c.widthTwips);
    expect(total, const PageSetupTwips().contentWidthTwips);
    expect(result.rows.single.cells.first.blocks.single.lines.length,
        greaterThan(1));
  });
}
