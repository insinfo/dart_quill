@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_geometry.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart' as ops;
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode cell(PMNode content) =>
      schema.node('tableCell', null, Fragment.from([content]));
  PMNode table(List<int> widths, List<PMNode> cells, {String? layout}) =>
      schema.node(
          'table',
          {
            'colWidths': widths,
            if (layout != null) 'word': {'layout': layout}
          },
          Fragment.from([schema.node('tableRow', null, Fragment.from(cells))]));
  for (final nested in [false, true]) {
    for (final layout in ['fixed', 'autofit']) {
      for (final type in ['dxa', 'pct']) {
        test(
            '$type preferred width in $layout ${nested ? 'nested cell' : 'page'} preserves proportions and DOCX',
            () async {
          final inner = table([
            1500,
            3000
          ], [
            cell(schema.node(
                'paragraph', null, Fragment.from([schema.text('X')]))),
            cell(schema.node('paragraph')),
          ], layout: layout);
          final original = schema.node(
              'doc',
              null,
              Fragment.from([
                nested ? table([6000], [cell(inner)]) : inner,
              ]));
          var pos = 0;
          original.descendants((node, at, parent, index) {
            if (node.isText) pos = at;
            return true;
          });
          var state = EditorState.create(EditorStateConfig(
              doc: original,
              selection: TextSelection.create(original, pos),
              plugins: [history()]));
          void dispatch(Transaction tr) => state = state.apply(tr);
          final tablePos = OfficeTableMap.at(original, pos)!.tablePos;
          final graph = LayoutComposer().compose(original);
          final available = officeTableAvailableWidth(graph, tablePos)!;
          final value = type == 'pct' ? 2500 : 3600;
          final expected = type == 'pct' ? (available / 2).round() : value;
          expect(
              ops.applyTableProperties(state, dispatch,
                  tablePreferredWidth: {'type': type, 'value': value},
                  projectedColumnWidths:
                      officeTableColumnWidths(graph, tablePos, columns: 2),
                  availableTwips: available),
              isTrue);
          final result = state.doc;
          void verify(PMNode doc) {
            final map = OfficeTableMap.at(doc, pos)!;
            expect(map.table.attrs['word']['layout'], layout);
            expect(map.table.attrs['word']['width'],
                {'type': type, 'value': value});
            final widths = officeTableColumnWidths(
                LayoutComposer().compose(doc), tablePos,
                columns: 2);
            expect(widths.fold<int>(0, (sum, w) => sum + w), expected);
            expect(widths.first, closeTo(expected / 3, 1));
            expect(doc.textContent, original.textContent);
          }

          verify(result);
          final codec = OfficeDocxCodec(schema: schema);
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
          final rendered = LayoutComposer().compose(result);
          final beforeWidths =
              officeTableColumnWidths(rendered, tablePos, columns: 2);
          expect(
              ops.applyTableProperties(state, dispatch,
                  tablePreferredWidth: {'type': 'auto', 'value': 0},
                  projectedColumnWidths: beforeWidths),
              isTrue);
          expect(
              OfficeTableMap.at(state.doc, pos)!.table.attrs['word']['layout'],
              layout);
          if (layout == 'fixed') {
            expect(
                officeTableColumnWidths(
                    LayoutComposer().compose(state.doc), tablePos,
                    columns: 2),
                beforeWidths);
          }
          expect(undo(state, dispatch), isTrue);
          expect(state.doc.eq(result), isTrue);
        });
      }
    }
  }
}
