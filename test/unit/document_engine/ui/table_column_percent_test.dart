@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_geometry.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart' as ops;
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode document(String layout, String type) => schema.node(
      'doc',
      null,
      Fragment.from([
        schema.node(
            'table',
            {
              'colWidths': [1512, 3024, 2268],
              'word': {
                'layout': layout,
                'width': {'type': type, 'value': type == 'dxa' ? 6804 : 3500}
              },
            },
            Fragment.from([
              for (var row = 0; row < 2; row++)
                schema.node(
                    'tableRow',
                    null,
                    Fragment.from([
                      for (final width in [1134, 2268, 1701])
                        schema.node(
                            'tableCell',
                            {
                              'word': {
                                'width': {'type': 'dxa', 'value': width}
                              },
                            },
                            Fragment.from([
                              schema.node('paragraph', null,
                                  Fragment.from([schema.text('X')]))
                            ])),
                    ])),
            ])),
      ]));
  for (final layout in ['fixed', 'autofit']) {
    for (final type in ['dxa', 'pct']) {
      test('$layout $type column percentages survive both DOCX paths and undo',
          () async {
        final original = document(layout, type);
        var state = EditorState.create(EditorStateConfig(
            doc: original,
            selection: TextSelection.create(original, 4),
            plugins: [history()]));
        void dispatch(Transaction tr) => state = state.apply(tr);
        final graph = LayoutComposer().compose(original);
        final available = officeTableAvailableWidth(graph, 0)!;
        final target = type == 'dxa' ? 6804 : (available * .7).round();
        expect(
            ops.applyTableProperties(state, dispatch,
                columnWidthPercentages: {0: 1250, 1: 2222, 2: 1667},
                projectedColumnWidths:
                    officeTableColumnWidths(graph, 0, columns: 3),
                availableTwips: available),
            isTrue);
        var widths = officeTableColumnWidths(
            LayoutComposer().compose(state.doc), 0,
            columns: 3);
        expect(widths, [
          (target * .25).round(),
          (target * .4444).round(),
          target - (target * .25).round() - (target * .4444).round()
        ]);
        expect(
            ops.applyTableProperties(state, dispatch,
                columnWidthPercentages: {1: 2500},
                projectedColumnWidths: widths,
                availableTwips: available),
            isTrue);
        final result = state.doc;
        void verify(PMNode doc) {
          final table = doc.child(0);
          expect(table.attrs['word']['layout'], layout);
          expect(table.attrs['word']['width'],
              original.child(0).attrs['word']['width']);
          final widths = officeTableColumnWidths(
              LayoutComposer().compose(doc), 0,
              columns: 3);
          expect(widths.reduce((a, b) => a + b), target);
          expect(widths[0], closeTo(target * .25, 1));
          expect(widths[1], closeTo(target * .5, 1));
          expect(widths[2], closeTo(target * .25, 1));
          for (var row = 0; row < 2; row++) {
            for (var col = 0; col < 3; col++) {
              expect(table.child(row).child(col).attrs['word']['width'], {
                'type': 'pct',
                'value': [1250, 2500, 1667][col]
              });
            }
          }
        }

        verify(result);
        final codec = OfficeDocxCodec(schema: schema);
        final source = codec.exportDocument(original);
        for (final bytes in [
          codec.exportDocument(result),
          await codec.exportEditedFromDocxAsync(
              source, codec.import(source).snapshot.sourceMap, result)
        ]) {
          verify(PMNode.fromJSON(schema, codec.import(bytes).snapshot.body));
        }
        expect(undo(state, dispatch), isTrue);
        expect(undo(state, dispatch), isTrue);
        expect(state.doc.eq(original), isTrue);
        expect(redo(state, dispatch), isTrue);
        expect(redo(state, dispatch), isTrue);
        expect(state.doc.eq(result), isTrue);
      });
    }
  }
  test('invalid percentage changes cannot partially mutate the table', () {
    final original = document('fixed', 'dxa');
    final state = EditorState.create(EditorStateConfig(
        doc: original, selection: TextSelection.create(original, 4)));
    for (final preferred in [
      {'type': 'dxa', 'value': 'invalid'},
      {'type': 'pct', 'value': 2500},
      {'type': 'dxa', 'value': 0},
    ]) {
      expect(
          ops.applyTableProperties(state, (_) => fail('Must not dispatch'),
              tablePreferredWidth: preferred,
              columnWidthPercentages: {0: 1250}),
          isFalse);
    }
    for (final changes in [
      {0: 0},
      {3: 2500},
      {0: 6000},
      {0: 2500, 1: -1}
    ]) {
      expect(
          ops.applyTableProperties(state, (_) => fail('Must not dispatch'),
              columnWidthPercentages: changes),
          isFalse);
      expect(state.doc.eq(original), isTrue);
    }
  });
}
