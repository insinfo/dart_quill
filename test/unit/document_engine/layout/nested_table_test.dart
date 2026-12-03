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
      schema.node('paragraph', null, Fragment.from([schema.text(text)]));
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

  test('pagination moves nested row intact and maps inner text to its page',
      () {
    final original = LayoutComposer().compose(doc);
    final height =
        (original.pages.single.fragments.single as TableFragment).heightTwips;
    final withPrefix = schema.node(
        'doc', null, Fragment.from([paragraph('Previous'), doc.child(0)]));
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
