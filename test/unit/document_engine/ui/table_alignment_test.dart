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
  PMNode table(int width, List<PMNode> cells) => schema.node(
      'table',
      {
        'colWidths': [for (final _ in cells) width],
      },
      Fragment.from([schema.node('tableRow', null, Fragment.from(cells))]));
  for (final nested in [false, true]) {
    for (final align in ['left', 'center', 'right']) {
      test(
          '$align table alignment uses ${nested ? 'cell' : 'page'} bounds and survives DOCX',
          () async {
        final inner = table(1500, [
          cell(schema.node(
              'paragraph', null, Fragment.from([schema.text('Alvo')]))),
          cell(schema.node('paragraph'))
        ]);
        final original = schema.node(
            'doc',
            null,
            Fragment.from([
              nested ? table(6000, [cell(inner)]) : inner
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
        expect(
            ops.applyTableProperties(state, dispatch,
                tableAlignment: align, tableIndentTwips: -567),
            isTrue);
        final result = state.doc;
        final map = OfficeTableMap.at(result, pos)!;
        final graph = LayoutComposer().compose(result);
        final available = officeTableAvailableWidth(graph, map.tablePos)!;
        final expected = align == 'left'
            ? -567
            : align == 'center'
                ? (available - 3000) ~/ 2
                : available - 3000;
        expect(
            officeTableFragments(graph, map.tablePos)
                .single
                .rows
                .first
                .cells
                .first
                .xTwips,
            expected);
        expect(map.table.content.eq(inner.content), isTrue);
        final codec = OfficeDocxCodec(schema: schema);
        final source = codec.exportDocument(original);
        final sourceMap = codec.import(source).snapshot.sourceMap;
        for (final bytes in [
          codec.exportDocument(result),
          await codec.exportEditedFromDocxAsync(source, sourceMap, result)
        ]) {
          final loaded =
              PMNode.fromJSON(schema, codec.import(bytes).snapshot.body);
          final rendered = LayoutComposer().compose(loaded);
          final target = officeTableFragments(rendered, map.tablePos).single;
          expect(target.rows.first.cells.first.xTwips, expected);
          expect(target.rows.first.cells.first.widthTwips, 1500);
          expect(target.rows.first.cells.first.borders.top!.isVisible, isTrue);
          expect(loaded.textContent, original.textContent);
        }
        expect(undo(state, dispatch), isTrue);
        expect(state.doc.eq(original), isTrue);
        expect(redo(state, dispatch), isTrue);
        expect(state.doc.eq(result), isTrue);
      });
    }
  }
}
