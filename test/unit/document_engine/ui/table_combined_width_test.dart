@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_geometry.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart' as ops;
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);
  final delta = importQuillDelta([
    for (final width in [40, 160, 100])
      {
        'insert': '\n',
        'attributes': {
          'table-col': {'width': '$width'}
        }
      },
    for (var i = 0; i < 3; i++) ...[
      {'insert': 'X'},
      {
        'insert': '\n',
        'attributes': {
          'table-cell-block': 'c$i',
          'table-cell': {'data-row': 'r0'}
        }
      },
    ],
  ], schema)
      .doc;
  for (final origin in ['Delta', 'fixed', 'autofit']) {
    for (final type in ['dxa', 'pct']) {
      test(
          '$origin combined $type table and column preferences match Word redistribution',
          () async {
        var original = delta;
        if (origin != 'Delta') {
          original = PMNode.fromJSON(
              schema, codec.import(codec.exportDocument(delta)).snapshot.body);
          var table = original.child(0);
          final row = table.child(0);
          table = table.copy(Fragment.from([
            row.copy(Fragment.from([
              for (var i = 0; i < 3; i++)
                row.child(i).type.create({
                  ...row.child(i).attrs,
                  'word': {
                    ...?row.child(i).attrs['word'] as Map?,
                    'width': {
                      'type': 'dxa',
                      'value': [600, 2400, 1500][i]
                    }
                  }
                }, row.child(i).content),
            ]))
          ]));
          original = original.copy(Fragment.from([
            table.type.create({
              ...table.attrs,
              'word': {...table.attrs['word'], 'layout': origin}
            }, table.content),
          ]));
        }
        var state = EditorState.create(EditorStateConfig(
            doc: original,
            selection: TextSelection.create(original, 4),
            plugins: [history()]));
        void dispatch(Transaction tr) => state = state.apply(tr);
        final graph = LayoutComposer().compose(original);
        final available = officeTableAvailableWidth(graph, 0)!;
        final value = type == 'dxa' ? 6804 : 2500;
        final target = type == 'dxa' ? value : (available / 2).round();
        final preference = {'type': type, 'value': value};
        expect(
            ops.applyTableProperties(state, dispatch,
                tablePreferredWidth: preference,
                columnWidthTwips: 1701,
                availableTwips: available,
                projectedColumnWidths:
                    officeTableColumnWidths(graph, 0, columns: 3)),
            isTrue);
        final result = state.doc;
        void verify(PMNode doc) {
          final table = doc.child(0);
          expect(table.attrs['word']['width'], preference);
          expect(table.attrs['word']['layout'],
              origin == 'Delta' ? 'fixed' : origin);
          final widths = officeTableColumnWidths(
              LayoutComposer().compose(doc), 0,
              columns: 3);
          expect(widths.reduce((a, b) => a + b), target);
          for (var i = 0; i < 3; i++) {
            final preferred = [1701, 2400, 1500][i];
            expect(widths[i], closeTo(target * preferred / 5601, 2));
            expect(table.child(0).child(i).attrs['word']['width'],
                {'type': 'dxa', 'value': preferred});
          }
          expect(doc.textContent, original.textContent);
        }

        verify(result);
        final source = codec.exportDocument(original);
        final sourceMap = codec.import(source).snapshot.sourceMap;
        for (final bytes in [
          codec.exportDocument(result),
          await codec.exportEditedFromDocxAsync(source, sourceMap, result)
        ]) {
          verify(PMNode.fromJSON(schema, codec.import(bytes).snapshot.body));
        }
        expect(undo(state, dispatch), isTrue);
        expect(state.doc.eq(original), isTrue);
        expect(redo(state, dispatch), isTrue);
        expect(state.doc.eq(result), isTrue);
        // Changing only the table width must never replace the cell preferences.
        expect(
            ops.applyTableProperties(state, dispatch,
                tablePreferredWidth: {'type': 'dxa', 'value': 5670},
                projectedColumnWidths: officeTableColumnWidths(
                    LayoutComposer().compose(result), 0,
                    columns: 3)),
            isTrue);
        expect(state.doc.child(0).content.eq(result.child(0).content), isTrue);
      });
    }
  }
}
