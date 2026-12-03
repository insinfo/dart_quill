@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';
import '../../../support/pdf_reader.dart';

void main() {
  final schema = officeQuillSchema();
  for (final allSides in [true, false]) {
    test(
        'double border ${allSides ? 'rectangle' : 'single edge'} has two separate PDF strokes',
        () {
      final doc = schema.node(
          'doc',
          null,
          Fragment.from(schema.node(
              'table',
              null,
              Fragment.from(schema.node(
                  'tableRow',
                  null,
                  Fragment.from(schema.node(
                      'tableCell',
                      {
                        'word': {
                          'borders': {
                            for (final side in [
                              'top',
                              'bottom',
                              'left',
                              'right'
                            ])
                              side: allSides || side == 'top'
                                  ? {
                                      'val': 'double',
                                      'sizeEighths': 24,
                                      'color': 'C00000'
                                    }
                                  : {'val': 'nil'},
                          }
                        },
                      },
                      Fragment.from(schema.node('paragraph')))))))));
      final graph = LayoutComposer().compose(doc);
      final stream = PdfReader(PageGraphPdfRenderer().render(graph))
          .decodedStreams
          .join('\n');
      final paths = RegExp(r'([\d.]+) ([\d.]+) m\s+([\d.]+) ([\d.]+) l S')
          .allMatches(stream)
          .toList();
      expect(paths.length, allSides ? 0 : 2);
      expect(stream, contains('3 w'));
      expect(stream, isNot(contains('9 w')));
      // A Word 3pt double border consists of 3pt strokes with a 3pt clear gap:
      // center-to-center distance is 6pt, not 3pt (touching strokes).
      if (allSides) {
        final rectangles = RegExp(r'([\d.]+) ([\d.]+) ([\d.]+) ([\d.]+) re S').allMatches(stream).toList();
        expect(rectangles.length, 2);
        final outerLeft = double.parse(rectangles[0].group(1)!);
        final innerLeft = double.parse(rectangles[1].group(1)!);
        expect(innerLeft - outerLeft, closeTo(6, 0.01));
      } else {
        final y1 = double.parse(paths[0].group(2)!);
        final y2 = double.parse(paths[1].group(2)!);
        expect((y1 - y2).abs(), closeTo(6, 0.01));
        expect(stream, isNot(contains('re S')));
      }
    });
  }
}
