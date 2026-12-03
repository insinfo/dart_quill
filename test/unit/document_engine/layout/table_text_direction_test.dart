@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';
import '../../../support/pdf_reader.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode document(String direction, {bool auto = false, int? height = 2400}) =>
      schema.node(
          'doc',
          null,
          Fragment.from(schema.node(
              'table',
              {
                'colWidths': [1200],
                'word': {
                  'layout': auto ? 'autofit' : 'fixed',
                  if (auto) 'width': {'type': 'auto', 'value': 0}
                },
              },
              Fragment.from(schema.node(
                  'tableRow',
                  {
                    'word': {
                      if (height != null) 'heightTwips': height,
                    }
                  },
                  Fragment.from(schema.node(
                      'tableCell',
                      {
                        'word': {
                          'textDirection': direction,
                          'vAlign': 'center',
                        }
                      },
                      Fragment.from(schema.node('paragraph', null,
                          Fragment.from(schema.text('Texto girado')))))))))));
  for (final direction in ['tbRl', 'btLr']) {
    test(
        '$direction uses the height as inline extent and a shared PDF transform',
        () {
      final doc = document(direction);
      final graph = LayoutComposer().compose(doc);
      final cell = graph.pages.single.fragments
          .whereType<TableFragment>()
          .single
          .rows
          .single
          .cells
          .single;
      expect(
          cell.textDirection,
          direction == 'tbRl'
              ? TableCellTextDirection.clockwise
              : TableCellTextDirection.counterclockwise);
      expect(cell.widthTwips, 1200);
      expect(cell.heightTwips, greaterThanOrEqualTo(2400));
      expect(cell.textLayoutWidthTwips, cell.heightTwips);
      expect(cell.blocks.single.lines, hasLength(1));
      expect(cell.contentOffsetTwips, greaterThan(200));
      expect(cell.shifted(10).textDirection, cell.textDirection);
      expect(cell.shifted(10).textLayoutWidthTwips, cell.textLayoutWidthTwips);
      final stream = PdfReader(PageGraphPdfRenderer().render(graph))
          .decodedStreams
          .join('\n');
      expect(stream, contains(direction == 'tbRl' ? '0 -1 1 0 ' : '0 1 -1 0 '));
      expect(stream, contains('re W n'));
      expect(stream, contains('Texto girado'));
    });
    test(
        '$direction autofit uses line thickness instead of horizontal text width',
        () {
      final rotated = LayoutComposer().compose(document(direction, auto: true));
      final horizontal = LayoutComposer().compose(document('lrTb', auto: true));
      TableCellBox first(PageGraph graph) => graph.pages.single.fragments
          .whereType<TableFragment>()
          .single
          .rows
          .single
          .cells
          .single;
      expect(first(rotated).widthTwips, lessThan(first(horizontal).widthTwips));
      final natural =
          first(LayoutComposer().compose(document(direction, height: null)));
      expect(natural.heightTwips,
          greaterThan(natural.blocks.single.lines.single.heightTwips));
    });
  }
}
