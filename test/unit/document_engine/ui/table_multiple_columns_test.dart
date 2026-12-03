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
              'colWidths': [2067, 2915, 1822],
              'word': {
                'layout': layout,
                'width': {'type': type, 'value': type == 'dxa' ? 6804 : 3500},
              }
            },
            Fragment.from([
              for (var r = 0; r < 2; r++)
                schema.node(
                    'tableRow',
                    null,
                    Fragment.from([
                      for (var c = 0; c < 3; c++)
                        schema.node(
                            'tableCell',
                            {
                              'word': {
                                'width': {
                                  'type': 'dxa',
                                  'value': [1701, 2400, 1500][c]
                                },
                              }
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
      for (final all in [false, true]) {
        test(
            '$layout $type edits ${all ? 'all' : 'nonadjacent'} columns atomically with retained total',
            () async {
          final original = document(layout, type);
          var state = EditorState.create(EditorStateConfig(
              doc: original,
              selection: TextSelection.create(original, 9),
              plugins: [history()]));
          final selection = state.selection.toJSON();
          var dispatches = 0;
          void dispatch(Transaction tr) {
            dispatches++;
            state = state.apply(tr);
          }

          final graph = LayoutComposer().compose(original);
          final available = officeTableAvailableWidth(graph, 0)!;
          expect(
              ops.applyTableProperties(state, dispatch,
                  columnWidthsTwips: {0: 1134, if (all) 1: 2268, 2: 1701},
                  projectedColumnWidths:
                      officeTableColumnWidths(graph, 0, columns: 3),
                  availableTwips: available),
              isTrue);
          expect(dispatches, 1);
          expect(state.selection.toJSON(), selection);
          final result = state.doc;
          final target = type == 'dxa' ? 6804 : (available * .7).round();
          final preferences = [1134, all ? 2268 : 2400, 1701];
          void verify(PMNode doc) {
            final table = doc.child(0);
            expect(table.attrs['word']['layout'], layout);
            expect(table.attrs['word']['width'],
                original.child(0).attrs['word']['width']);
            final widths = officeTableColumnWidths(
                LayoutComposer().compose(doc), 0,
                columns: 3);
            expect(widths.reduce((a, b) => a + b), target);
            for (var c = 0; c < 3; c++) {
              expect(
                  widths[c],
                  closeTo(
                      target *
                          preferences[c] /
                          preferences.reduce((a, b) => a + b),
                      2));
              for (var r = 0; r < 2; r++) {
                expect(table.child(r).child(c).attrs['word']['width']['value'],
                    preferences[c]);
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
          expect(state.doc.eq(original), isTrue);
          expect(redo(state, dispatch), isTrue);
          expect(state.doc.eq(result), isTrue);
        });
      }
    }
  }
  test('invalid column batch does not partially apply valid entries', () {
    final original = document('fixed', 'dxa');
    final state = EditorState.create(EditorStateConfig(
        doc: original, selection: TextSelection.create(original, 4)));
    for (final changes in [
      {0: 1134, 2: 0},
      {0: 1134, 3: 1701},
      {-1: 100}
    ]) {
      expect(
          ops.applyTableProperties(state, (_) => fail('Must not dispatch'),
              columnWidthsTwips: changes),
          isFalse);
      expect(state.doc.eq(original), isTrue);
    }
  });
}
