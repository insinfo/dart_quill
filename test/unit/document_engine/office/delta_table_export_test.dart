@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);
  PMNode document(dynamic firstWidth, {Map<String, dynamic>? word}) =>
      schema.node(
          'doc',
          null,
          Fragment.from([
            schema.node(
                'table',
                {
                  'colWidths': [
                    firstWidth,
                    {'width': '160'},
                    {'width': '100'}
                  ],
                  if (word != null) 'word': word,
                },
                Fragment.from([
                  schema.node(
                      'tableRow',
                      null,
                      Fragment.from([
                        for (final text in ['CABECALHO', 'X', 'Y'])
                          schema.node(
                              'tableCell',
                              null,
                              Fragment.from([
                                schema.node(
                                    'paragraph',
                                    {
                                      'style': {'family': 'Arial', 'sizePt': 12}
                                    },
                                    Fragment.from([schema.text(text)])),
                              ])),
                      ])),
                ])),
          ]));
  TableFragment table(PMNode doc) => LayoutComposer()
      .compose(doc)
      .pages
      .first
      .fragments
      .whereType<TableFragment>()
      .single;

  for (final example in <(String, dynamic, int)>[
    ('pixel string', {'width': '40'}, 600),
    ('pixel decimal', {'width': 40.5}, 608),
    ('numeric twips', 600, 600),
    ('explicit twips', {'widthTwips': 700, 'width': 40}, 700),
    ('twips unit', {'width': '700', 'unit': 'twips'}, 700),
  ]) {
    test(
        'direct Delta table export preserves ${example.$1} in sync and async paths',
        () async {
      final doc = document(example.$2);
      final before = table(doc).rows.single.cells;
      expect(before.first.widthTwips, example.$3);
      final source = codec.exportDocument(
          schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
      final sourceMap = codec.import(source).snapshot.sourceMap;
      final outputs = [
        codec.exportDocument(doc),
        await codec.exportEditedFromDocxAsync(source, sourceMap, doc),
      ];
      for (final bytes in outputs) {
        final xml =
            ZipArchive.decodeBytes(bytes).readString('word/document.xml')!;
        expect(xml, contains('<w:gridCol w:w="${example.$3}"/>'));
        expect(xml, contains('<w:gridCol w:w="2400"/>'));
        expect(xml, contains('<w:tblLayout w:type="fixed"/>'));
        expect(xml, contains('<w:tblBorders>'));
        final imported =
            PMNode.fromJSON(schema, codec.import(bytes).snapshot.body);
        final after = table(imported).rows.single.cells;
        expect(imported.textContent, doc.textContent);
        for (var i = 0; i < 3; i++) {
          expect(after[i].widthTwips, before[i].widthTwips);
          expect(after[i].marginLeftTwips, before[i].marginLeftTwips);
          expect(after[i].marginTopTwips, before[i].marginTopTwips);
          expect(after[i].borders.top!.widthTwips,
              before[i].borders.top!.widthTwips);
          expect(after[i].borders.right!.isVisible, isTrue);
          expect(after[i].blocks.single.lines.length,
              before[i].blocks.single.lines.length);
        }
      }
    });
  }

  test(
      'explicit Word properties do not receive Delta fixed layout or default borders',
      () {
    final bytes = codec.exportDocument(document(600, word: {
      'layout': 'autofit',
      'width': {'type': 'auto', 'value': 0},
    }));
    final xml = ZipArchive.decodeBytes(bytes).readString('word/document.xml')!;
    expect(xml, contains('<w:tblLayout w:type="autofit"/>'));
    expect(xml, isNot(contains('<w:tblBorders>')));
  });
}
