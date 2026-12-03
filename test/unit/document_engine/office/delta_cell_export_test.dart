@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);
  PMNode delta(List<List<Map<String, dynamic>>> rows) {
    return importQuillDelta([
      for (var i = 0; i < 4; i++)
        {
          'insert': '\n',
          'attributes': {
            'table-col': {'width': '100'}
          }
        },
      for (var r = 0; r < rows.length; r++)
        for (var c = 0; c < rows[r].length; c++) ...[
          {
            'insert': 'R${r}C$c',
            'attributes': {'font': 'Arial', 'size': '12pt'}
          },
          {
            'insert': '\n',
            'attributes': {
              'table-cell-block': 'c$r$c',
              'table-cell': {'data-row': 'r$r', ...rows[r][c]},
            }
          },
        ],
    ], schema)
        .doc;
  }

  List<TableCellBox> cells(PMNode doc) => LayoutComposer()
      .compose(doc)
      .pages
      .expand((page) => page.fragments.whereType<TableFragment>())
      .expand((table) => table.rows)
      .expand((row) => row.cells)
      .where((cell) => !cell.isMergeContinuation)
      .toList();

  for (final example in <(String, List<List<Map<String, dynamic>>>)>[
    (
      'leading rectangle',
      [
        [
          {'colspan': 2, 'rowspan': 2},
          {}
        ],
        [{}],
        [{}, {}, {}]
      ]
    ),
    (
      'middle merge',
      [
        [
          {},
          {'rowspan': 3},
          {}
        ],
        [{}, {}],
        [{}, {}]
      ]
    ),
    (
      'trailing merge',
      [
        [
          {},
          {'rowspan': 2}
        ],
        [{}],
        [{}, {}]
      ]
    ),
    (
      'parallel merges',
      [
        [
          {'rowspan': 3},
          {},
          {'rowspan': 2}
        ],
        [{}],
        [{}, {}]
      ]
    ),
    (
      'horizontal only',
      [
        [
          {'colspan': '3'},
          {}
        ],
        [{}, {}, {}, {}]
      ]
    ),
  ]) {
    test('Delta ${example.$1} preserves logical cells through both DOCX paths',
        () async {
      final doc = delta(example.$2);
      final original = doc.toJSON();
      final before = cells(doc);
      final source = codec.exportDocument(
          schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
      final sourceMap = codec.import(source).snapshot.sourceMap;
      for (final bytes in [
        codec.exportDocument(doc),
        await codec.exportEditedFromDocxAsync(source, sourceMap, doc)
      ]) {
        final imported =
            PMNode.fromJSON(schema, codec.import(bytes).snapshot.body);
        final after = cells(imported);
        expect(after.length, before.length);
        expect(imported.textContent, doc.textContent);
        for (var i = 0; i < before.length; i++) {
          expect(after[i].columnIndex, before[i].columnIndex);
          expect(after[i].columnSpan, before[i].columnSpan);
          expect(after[i].rowSpan, before[i].rowSpan);
          expect(after[i].xTwips, before[i].xTwips);
          expect(after[i].widthTwips, before[i].widthTwips);
        }
        // Re-exporting native vMerge cells must not create duplicate slots.
        final again = PMNode.fromJSON(
            schema, codec.import(codec.exportDocument(imported)).snapshot.body);
        expect(again.textContent, doc.textContent);
        expect(cells(again).length, before.length);
        expect(again.child(0).childCount, imported.child(0).childCount);
        for (var r = 0; r < imported.child(0).childCount; r++) {
          expect(again.child(0).child(r).childCount,
              imported.child(0).child(r).childCount);
        }
      }
      expect(doc.toJSON(), original,
          reason: 'export cannot mutate editor state');
    });
  }

  for (final example
      in <(String, Map<String, dynamic>, String, TableCellVerticalAlign)>[
    (
      'CSS declarations',
      {'style': 'background-color: rgb(255, 255, 0); vertical-align: middle'},
      'FFFF00',
      TableCellVerticalAlign.center
    ),
    (
      'CSS map',
      {
        'style': {'background-color': 'lime', 'vertical-align': 'bottom'}
      },
      '00FF00',
      TableCellVerticalAlign.bottom
    ),
    (
      'direct short hex',
      {'background': '#0ff', 'verticalAlign': 'center'},
      '00FFFF',
      TableCellVerticalAlign.center
    ),
    (
      'opaque rgba',
      {'background-color': 'rgba(255, 0, 0, 1)'},
      'FF0000',
      TableCellVerticalAlign.top
    ),
  ]) {
    test('Delta ${example.$1} preserves shading and vertical alignment',
        () async {
      final doc = delta([
        [
          {...example.$2, 'colspan': 2, 'rowspan': 2},
          {}
        ],
        [{}]
      ]);
      final source = codec.exportDocument(
          schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
      final sourceMap = codec.import(source).snapshot.sourceMap;
      for (final bytes in [
        codec.exportDocument(doc),
        await codec.exportEditedFromDocxAsync(source, sourceMap, doc)
      ]) {
        final xml =
            ZipArchive.decodeBytes(bytes).readString('word/document.xml')!;
        expect(RegExp('w:fill="${example.$3}"').allMatches(xml).length, 2,
            reason: 'continuation must retain the merged cell shading');
        final imported =
            PMNode.fromJSON(schema, codec.import(bytes).snapshot.body);
        expect(cells(imported).first.backgroundColor, '#${example.$3}');
        expect(cells(imported).first.verticalAlign, example.$4);
        expect(cells(imported).first.rowSpan, 2);
        expect(cells(imported).first.columnSpan, 2);
      }
    });
  }
}
