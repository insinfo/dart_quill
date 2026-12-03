@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_geometry.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart' as ops;
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode document(String layout, String unit) => schema.node(
      'doc',
      null,
      Fragment.from([
        schema.node(
            'table',
            {
              'colWidths': [1701, 3402, 1701],
              'word': {
                'layout': layout,
                'width': {'type': 'dxa', 'value': 6804}
              }
            },
            Fragment.from([
              for (var row = 0; row < 2; row++)
                schema.node(
                    'tableRow',
                    null,
                    Fragment.from([
                      for (var col = 0; col < 3; col++)
                        schema.node(
                            'tableCell',
                            {
                              'word': {
                                'width': {
                                  'type': unit,
                                  'value': unit == 'pct'
                                      ? [1250, 2500, 1667][col]
                                      : [1701, 3402, 2268][col]
                                }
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
    for (final unit in ['dxa', 'pct']) {
      for (final revisited in [false, true]) {
        test(
            '$layout $unit cleared column ${revisited ? 'revisited' : 'direct'} matches Word and round trips',
            () async {
          final doc = document(layout, unit);
          var state = EditorState.create(EditorStateConfig(
              doc: doc,
              selection: TextSelection.create(doc, 4),
              plugins: [history()]));
          void dispatch(Transaction tr) => state = state.apply(tr);
          final beforeSelection = state.selection.toJSON();
          expect(
              ops.applyTableProperties(state, dispatch,
                  automaticColumnWidths: {0: revisited ? 1701 : null},
                  projectedColumnWidths: officeTableColumnWidths(
                      LayoutComposer().compose(doc), 0,
                      columns: 3)),
              isTrue);
          final result = state.doc;
          void verify(PMNode changed) {
            final table = changed.child(0);
            expect(table.attrs['word']['layout'], layout);
            expect(
                table.attrs['word']['width'], {'type': 'dxa', 'value': 6804});
            expect(
                officeTableColumnWidths(LayoutComposer().compose(changed), 0,
                    columns: 3),
                [1134, 3402, 2268]);
            for (var row = 0; row < 2; row++) {
              expect(table.child(row).child(0).attrs['word']['width'],
                  {'type': 'dxa', 'value': revisited ? 1701 : 1134});
              for (var col = 1; col < 3; col++) {
                expect(table.child(row).child(col).attrs['word']['width'],
                    doc.child(0).child(row).child(col).attrs['word']['width']);
              }
            }
          }

          verify(result);
          expect(state.selection.toJSON(), beforeSelection);
          final codec = OfficeDocxCodec(schema: schema);
          final source = codec.exportDocument(doc);
          for (final bytes in [
            codec.exportDocument(result),
            await codec.exportEditedFromDocxAsync(
                source, codec.import(source).snapshot.sourceMap, result)
          ]) {
            verify(PMNode.fromJSON(schema, codec.import(bytes).snapshot.body));
          }
          expect(undo(state, dispatch), isTrue);
          expect(state.doc.eq(doc), isTrue);
          expect(redo(state, dispatch), isTrue);
          expect(state.doc.eq(result), isTrue);
        });
      }
    }
  }
  test(
      'clearing two columns shares the remainder and rejects invalid batches atomically',
      () {
    final doc = document('fixed', 'pct');
    var state = EditorState.create(
        EditorStateConfig(doc: doc, selection: TextSelection.create(doc, 4)));
    expect(
        ops.applyTableProperties(state, (tr) => state = state.apply(tr),
            automaticColumnWidths: {0: null, 2: null}),
        isTrue);
    expect(
        officeTableColumnWidths(LayoutComposer().compose(state.doc), 0,
            columns: 3),
        [1701, 3402, 1701]);
    for (final columns in [
      <int, int?>{3: null},
      <int, int?>{0: 0}
    ]) {
      expect(
          ops.applyTableProperties(state, (_) => fail('Must not dispatch'),
              automaticColumnWidths: columns),
          isFalse);
    }
    expect(
        ops.applyTableProperties(state, (_) => fail('Must not dispatch'),
            automaticColumnWidths: {0: null}, columnWidthsTwips: {1: 10000}),
        isFalse);
  });
}
