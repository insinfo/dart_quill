@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_geometry.dart';
import 'package:test/test.dart';
import '../../../support/fake_dom.dart';
import '../../../support/pdf_reader.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode paragraph(String text) =>
      schema.node('paragraph', null, text.isEmpty ? Fragment.empty : Fragment.from([schema.text(text)]));
  PMNode cell(List<PMNode> content) =>
      schema.node('tableCell', null, Fragment.from(content));
  PMNode table(List<List<PMNode>> rows) => schema.node(
      'table',
      null,
      Fragment.from([
        for (final cells in rows)
          schema.node('tableRow', null, Fragment.from(cells))
      ]));
  final nested = table([
    [
      cell([paragraph('One')]),
      cell([paragraph('Two')])
    ],
    [
      cell([paragraph('Three')]),
      cell([paragraph('Four')])
    ],
  ]);
  final doc = schema.node(
      'doc',
      null,
      Fragment.from([
        table([
          [
            cell([paragraph('Before'), nested, paragraph('After')]),
            cell([paragraph('Neighbor')])
          ]
        ])
      ]));

  test(
      'nested table contributes height, widths, document positions and geometry',
      () {
    final graph = LayoutComposer().compose(doc);
    final outer = graph.pages.single.fragments.single as TableFragment;
    final cell = outer.rows.single.cells.first;
    final inner = cell.tables.single;
    expect(cell.fragments.map((f) => f.runtimeType),
        [BlockFragment, TableFragment, BlockFragment]);
    expect(inner.rows.length, 2);
    expect(inner.rows.first.cells.length, 2);
    expect(
        inner.yTwips, cell.blocks.first.yTwips + cell.blocks.first.heightTwips);
    expect(cell.blocks.last.yTwips, inner.yTwips + inner.heightTwips);
    expect(inner.rows.first.cells.fold<int>(0, (sum, c) => sum + c.widthTwips),
        cell.widthTwips - cell.marginLeftTwips - cell.marginRightTwips);
    final textPos = inner.rows.first.cells.first.blocks.single.docPos;
    expect(doc.resolve(textPos).parent.textContent, 'One');
    expect(
        graph.positionMap.entries.any((e) => e.docPosStart == textPos), isTrue);
    expect(officeTableAvailableWidth(graph, inner.docFrom),
        cell.widthTwips - cell.marginLeftTwips - cell.marginRightTwips);
    expect(officeTableFragmentAt(graph, textPos), same(inner));
    expect(officeTableCellBox(graph, inner.rows.first.cells.first.docFrom),
        same(inner.rows.first.cells.first));
    expect(officeTableColumnEdges(graph, inner.docFrom, columns: 2).last,
        cell.xTwips + cell.widthTwips - cell.marginRightTwips);
    expect(
        outer
            .shifted(9)
            .rows
            .single
            .cells
            .first
            .tables
            .single
            .rows
            .first
            .cells
            .first
            .blocks
            .single
            .docPos,
        textPos + 9);
    final cached = LayoutComposer();
    cached.compose(doc);
    expect(cached.compose(doc).pages.single.fragments.single is TableFragment,
        isTrue);
  });

  test('top-level table available width respects page columns', () {
    const setup = PageSetupTwips(columnCount: 2, columnSpacingTwips: 500);
    final graph = LayoutComposer(setup: setup).compose(doc);
    expect(officeTableAvailableWidth(graph, 0), setup.columnWidthTwips);
    expect(officeTableAvailableWidth(graph, 100000), isNull);
  });

  test('cantSplit moves nested row intact and maps inner text to its page', () {
    final original = LayoutComposer().compose(doc);
    final height =
        (original.pages.single.fragments.single as TableFragment).heightTwips;
    final withPrefix = schema.node(
        'doc',
        null,
        Fragment.from([
          paragraph('Previous'),
          schema.node(
              'table',
              null,
              Fragment.from([
                schema.node(
                    'tableRow',
                    {
                      'word': {'cantSplit': true}
                    },
                    doc.child(0).child(0).content)
              ]))
        ]));
    final graph = LayoutComposer(
        setup: PageSetupTwips(
            heightTwips: height + 200,
            marginTopTwips: 100,
            marginBottomTwips: 100)).compose(withPrefix);
    expect(graph.pages.length, 2);
    final outer = graph.pages.last.fragments.single as TableFragment;
    final nested = outer.rows.single.cells.first.tables.single;
    expect(nested.rows.length, 2);
    expect(
        graph.positionMap
            .pageOf(nested.rows.first.cells.first.blocks.single.docPos),
        1);
    expect(
        graph.positionMap
            .pageOf(nested.rows.last.cells.last.blocks.single.docPos),
        1);
  });

  Iterable<BlockFragment> blocksIn(TableFragment t) sync* {
    for (final row in t.rows) {
      for (final cell in row.cells) {
        yield* cell.blocks;
        for (final nested in cell.tables) {
          yield* blocksIn(nested);
        }
      }
    }
  }

  void checkBounds(TableFragment t, int pageCapacity, [int parentTop = 0]) {
    var top = parentTop + t.yTwips;
    expect(top + t.heightTwips, lessThanOrEqualTo(pageCapacity));
    for (final row in t.rows) {
      for (final cell in row.cells) {
        for (final block in cell.blocks) {
          expect(top + cell.contentOffsetTwips + block.yTwips,
              greaterThanOrEqualTo(0));
          expect(
              top + cell.contentOffsetTwips + block.yTwips + block.heightTwips,
              lessThanOrEqualTo(pageCapacity));
        }
        for (final nested in cell.tables) {
          checkBounds(nested, pageCapacity, top + cell.contentOffsetTwips);
        }
      }
      top += row.heightTwips;
    }
  }

  for (final depth in [1, 3]) {
    test(
        'nested table depth $depth paginates all rows without loss or overflow',
        () async {
      var inner = table([
        for (var i = 0; i < 30; i++)
          [
            cell([paragraph('Entry$i')]),
            cell([paragraph('Value$i')])
          ],
      ]);
      for (var level = 0; level < depth; level++) {
        inner = table([
          [
            cell([paragraph('Before$level'), inner, paragraph('After$level')]),
            cell([paragraph('Neighbor$level')])
          ]
        ]);
      }
      final source = schema.node('doc', null, Fragment.from([inner]));
      const setup = PageSetupTwips(
          heightTwips: 2600, marginTopTwips: 100, marginBottomTwips: 100);
      final graph = LayoutComposer(setup: setup).compose(source);
      expect(graph.pages.length, greaterThan(3));
      final textByPosition = <int, String>{};
      for (final page in graph.pages) {
        for (final fragment in page.fragments.whereType<TableFragment>()) {
          checkBounds(fragment, setup.contentHeightTwips);
          for (final block in blocksIn(fragment)) {
            for (final line in block.lines) {
              textByPosition.update(block.docPos,
                  (value) => value + line.segments.map((r) => r.text).join(),
                  ifAbsent: () => line.segments.map((r) => r.text).join());
            }
            if (block.lines.isNotEmpty) {
              expect(
                  graph.positionMap
                      .pageOf(block.docPos + block.lines.first.charStart),
                  page.index,
                  reason:
                      "${block.docPos}: ${block.lines.first.segments.map((s) => s.text).join()}");
              expect(
                  blocksIn(officeTableFragmentAt(
                          graph, block.docPos + block.lines.first.charStart)!)
                      .contains(block),
                  isTrue);
            }
          }
        }
      }
      final text = textByPosition.values;
      for (var i = 0; i < 30; i++) {
        expect(text.where((t) => t == 'Entry$i').length, 1);
        expect(text.where((t) => t == 'Value$i').length, 1);
      }
      for (var level = 0; level < depth; level++) {
        for (final prefix in ['Before', 'After', 'Neighbor']) {
          expect(text.where((t) => t == '$prefix$level').length, 1);
        }
      }
      final renderer = PageGraphPdfRenderer();
      final bytes = renderer.render(graph);
      expect(await renderer.renderAsync(graph), bytes);
      final pdf = PdfReader(bytes).extractText().replaceAll(RegExp(r'\s+'), '');
      expect(pdf, contains('Entry29'));
      expect(pdf, contains('After0'));
    });
  }

  test('one tall inner row splits its paragraphs across pages', () {
    final source = schema.node(
        'doc',
        null,
        Fragment.from([
          table([
            [
              cell([
                table([
                  [
                    cell(
                        [for (var i = 0; i < 20; i++) paragraph('Paragraph$i')])
                  ]
                ])
              ])
            ]
          ])
        ]));
    const setup = PageSetupTwips(
        heightTwips: 2200, marginTopTwips: 100, marginBottomTwips: 100);
    final graph = LayoutComposer(setup: setup).compose(source);
    expect(graph.pages.length, greaterThan(2));
    final texts = <String>[];
    for (final page in graph.pages) {
      for (final fragment in page.fragments.whereType<TableFragment>()) {
        checkBounds(fragment, setup.contentHeightTwips);
        for (final block in blocksIn(fragment)) {
          texts.addAll(
              block.lines.map((l) => l.segments.map((r) => r.text).join()));
        }
      }
    }
    expect(texts, [for (var i = 0; i < 20; i++) 'Paragraph$i']);
  });

  test('nested cantSplit row moves whole while surrounding content can split',
      () {
    final protected = schema.node(
        'table',
        null,
        Fragment.from([
          schema.node(
              'tableRow',
              {
                'word': {'cantSplit': true}
              },
              Fragment.from([
                cell([for (var i = 0; i < 5; i++) paragraph('Protected$i')])
              ]))
        ]));
    final source = schema.node(
        'doc',
        null,
        Fragment.from([
          table([
            [
              cell([paragraph('Before'), protected, paragraph('After')])
            ]
          ])
        ]));
    final raw = LayoutComposer().compose(source);
    final height = (raw.pages.single.fragments.single as TableFragment)
        .rows
        .single
        .cells
        .single
        .tables
        .single
        .heightTwips;
    final graph = LayoutComposer(
            setup: PageSetupTwips(
                heightTwips: height + 200,
                marginTopTwips: 100,
                marginBottomTwips: 100))
        .compose(source);
    final pages = <int>{};
    for (final page in graph.pages) {
      for (final fragment in page.fragments.whereType<TableFragment>()) {
        for (final b in blocksIn(fragment)) {
          if (b.lines.any(
              (l) => l.segments.any((r) => r.text.startsWith('Protected'))))
            pages.add(page.index);
        }
      }
    }
    expect(pages, hasLength(1));
    expect(pages.single, greaterThan(0));
  });

  test('nested vertical merge remains on one page', () {
    PMNode merged(String kind, String text) => schema.node(
        'tableCell',
        {
          'word': {'vMerge': kind},
          'cell': {'vMerge': kind}
        },
        Fragment.from([paragraph(text)]));
    final inner = table([
      [
        merged('restart', 'Merged'),
        cell([paragraph('First')])
      ],
      [
        merged('continue', ''),
        cell([paragraph('Second')])
      ],
      [
        merged('continue', ''),
        cell([paragraph('Third')])
      ],
    ]);
    final source = schema.node(
        'doc',
        null,
        Fragment.from([
          table([
            [
              cell([paragraph('Before'), inner, paragraph('After')])
            ]
          ])
        ]));
    final raw = LayoutComposer().compose(source);
    final height = (raw.pages.single.fragments.single as TableFragment)
        .rows
        .single
        .cells
        .single
        .tables
        .single
        .heightTwips;
    final graph = LayoutComposer(
            setup: PageSetupTwips(
                heightTwips: height + 200,
                marginTopTwips: 100,
                marginBottomTwips: 100))
        .compose(source);
    final fragments = [
      for (final page in graph.pages)
        for (final outer in page.fragments.whereType<TableFragment>())
          for (final row in outer.rows)
            for (final cell in row.cells) ...cell.tables
    ];
    expect(fragments, hasLength(1));
    expect(fragments.single.rows, hasLength(3));
    expect(fragments.single.rows.first.cells.first.rowSpan, 3);
    expect(
        graph.positionMap.pageOf(
            fragments.single.rows.first.cells.first.blocks.single.docPos),
        1);
  });

  test(
      'DOM nests real editable cells in document order without replacement glyphs',
      () {
    final document = FakeDomDocument();
    final host = document.createElement('div');
    PageGraphDomRenderer(document: document, editable: true)
        .render(LayoutComposer().compose(doc), host);
    final tables = host.querySelectorAll('.dq-office-table');
    expect(tables.length, 2);
    final parentCell = host.querySelector('.dq-office-table-cell')!;
    expect(parentCell.querySelectorAll('.dq-office-table').length, 1);
    expect(host.querySelectorAll('.dq-office-table-cell').length, 6);
    final texts = host
        .querySelectorAll('.dq-office-block')
        .map((e) => e.textContent)
        .join('|');
    expect(texts, contains('Before|One|Two|Three|Four|After|Neighbor'));
    expect(texts, isNot(contains('\uFFFC')));
  });

  test('PDF renders all nested cell text through sync and async paths',
      () async {
    final graph = LayoutComposer().compose(doc);
    final renderer = PageGraphPdfRenderer();
    final bytes = renderer.render(graph);
    expect(await renderer.renderAsync(graph), bytes);
    final text = PdfReader(bytes).extractText();
    for (final value in [
      'One',
      'Two',
      'Three',
      'Four',
      'Before',
      'After',
      'Neighbor'
    ]) {
      expect(text, contains(value));
    }
  });
}
