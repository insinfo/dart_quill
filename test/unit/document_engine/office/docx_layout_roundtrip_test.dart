@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';
import 'dart:convert';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);
  PMNode paragraph(String text) =>
      schema.node('paragraph', null, Fragment.from([schema.text(text)]));
  PMNode heading(int level, String text) => schema.node(
      'heading', {'level': level}, Fragment.from([schema.text(text)]));

  PMNode sectionDocument() => schema.node(
      'doc',
      null,
      Fragment.from([
        schema.node(
            'paragraph',
            {
              'style': {'sectionBreak': true}
            },
            Fragment.from([schema.text('Primeira seção')])),
        schema.node(
            'paragraph',
            {
              'style': {'sectionBreak': true}
            },
            Fragment.from([schema.text('Segunda seção')])),
        paragraph('Terceira seção'),
      ]));
  final setups = [
    const PageSetupTwips(columnCount: 2, columnSpacingTwips: 500),
    const PageSetupTwips(
        widthTwips: 16838,
        heightTwips: 11906,
        marginLeftTwips: 1800,
        headerDistanceTwips: 500),
    const PageSetupTwips(
        widthTwips: 8391,
        heightTwips: 11906,
        marginRightTwips: 900,
        footerDistanceTwips: 400),
  ];
  List<Object?> geometryOf(List<PageSetupTwips> list) => [
        for (final v in list)
          [
            v.widthTwips,
            v.heightTwips,
            v.marginTopTwips,
            v.marginRightTwips,
            v.marginBottomTwips,
            v.marginLeftTwips,
            v.headerDistanceTwips,
            v.footerDistanceTwips,
            v.columns,
            v.columnSpacingTwips
          ]
      ];

  test('documento novo preserva três seções, colunas e distâncias', () {
    final snapshot = codec
        .import(codec.exportDocument(sectionDocument(), sectionSetups: setups))
        .snapshot;
    expect(
        geometryOf(OfficeDocxCodec.pageSetupsOf(snapshot)), geometryOf(setups));
    final reopened = PMNode.fromJSON(schema, snapshot.body);
    final graph = LayoutComposer(
            setup: setups.last,
            sections: OfficeDocxCodec.pageSetupsOf(snapshot))
        .compose(reopened);
    expect(graph.pages.map((p) => p.setup.widthTwips),
        [setups[0].widthTwips, setups[1].widthTwips, setups[2].widthTwips]);
  });

  for (final path in ['snapshot', 'bytes', 'async']) {
    test('salvar seção intermediária preserva XML opaco e outras seções: $path',
        () async {
      final archive = ZipArchive.decodeBytes(
          codec.exportDocument(sectionDocument(), sectionSetups: setups));
      var xml = archive.readString('word/document.xml')!;
      xml = xml
          .replaceFirst('<w:sectPr>', '<w:sectPr w:rsidR="00ABCDEF">')
          .replaceFirst('</w:sectPr>',
              '<w:pgNumType w:start="7"/><w:vAlign w:val="center"/></w:sectPr>')
          .replaceFirst(
              '<w:r>', '<w:bookmarkStart w:id="5" w:name="Preservar"/><w:r>');
      archive.setFile('word/document.xml', utf8.encode(xml));
      final bytes = archive.encode();
      final snapshot = codec.import(bytes).snapshot;
      final document = PMNode.fromJSON(schema, snapshot.body);
      final modified = [...OfficeDocxCodec.pageSetupsOf(snapshot)];
      modified[0] = modified[0].copyWith(
          marginLeftTwips: 2200,
          headerDistanceTwips: 420,
          columnSpacingTwips: 640);
      modified[1] = modified[1].copyWith(
          widthTwips: 11906, heightTwips: 16838, marginBottomTwips: 1900);
      final saved = switch (path) {
        'snapshot' =>
          codec.exportEdited(snapshot, document, sectionSetups: modified),
        'bytes' => codec.exportEditedFromDocx(
            bytes, snapshot.sourceMap, document,
            sectionSetups: modified),
        _ => await codec.exportEditedFromDocxAsync(
            bytes, snapshot.sourceMap, document,
            sectionSetups: modified),
      };
      final result = codec.import(saved).snapshot;
      expect(geometryOf(OfficeDocxCodec.pageSetupsOf(result)),
          geometryOf(modified));
      expect(PMNode.fromJSON(schema, result.body).textContent,
          document.textContent);
      final output =
          ZipArchive.decodeBytes(saved).readString('word/document.xml')!;
      expect(output, contains('w:rsidR="00ABCDEF"'));
      expect(output, contains('<w:pgNumType w:start="7"/>'));
      expect(output, contains('<w:vAlign w:val="center"/>'));
      expect(
          output, contains('<w:bookmarkStart w:id="5" w:name="Preservar"/>'));
    });
  }

  test('cabeçalho e rodapé novos começam na primeira seção do DOCX', () {
    final bytes = codec
        .exportDocument(sectionDocument(), sectionSetups: setups, headers: {
      'default':
          schema.node('doc', null, Fragment.from([paragraph('Cabeçalho')]))
    }, footers: {
      'default': schema.node('doc', null, Fragment.from([paragraph('Rodapé')]))
    });
    final xml = ZipArchive.decodeBytes(bytes).readString('word/document.xml')!;
    final first =
        RegExp(r'<w:sectPr[^>]*>.*?</w:sectPr>').firstMatch(xml)!.group(0)!;
    expect(first, contains('<w:headerReference'));
    expect(first, contains('<w:footerReference'));
  });

  test('geometrias importadas sem alteração preservam o XML do corpo', () {
    final bytes =
        codec.exportDocument(sectionDocument(), sectionSetups: setups);
    final snapshot = codec.import(bytes).snapshot;
    final saved = codec.exportEdited(
        snapshot, PMNode.fromJSON(schema, snapshot.body),
        sectionSetups: OfficeDocxCodec.pageSetupsOf(snapshot));
    expect(ZipArchive.decodeBytes(saved).readString('word/document.xml'),
        ZipArchive.decodeBytes(bytes).readString('word/document.xml'));
  });

  test('documento novo preserva fontes, títulos e páginas no DOCX', () {
    final document = schema.node(
        'doc',
        null,
        Fragment.from([
          heading(1, 'Estudo Técnico Preliminar'),
          for (var section = 1; section <= 24; section++) ...[
            heading(2, '$section. Seção $section'),
            for (var i = 1; i <= 24; i++)
              paragraph('Parágrafo $i da seção $section. O texto existe para '
                  'ocupar a largura útil da página e forçar a quebra de linha a '
                  'trabalhar com a métrica real da fonte — a mesma autoridade '
                  'usada na geração do PDF.'),
          ],
          for (var level = 3; level <= 6; level++)
            heading(level, 'Título $level'),
        ]));
    const setup = PageSetupTwips();
    final before = LayoutComposer(setup: setup).compose(document);
    final snapshot =
        codec.import(codec.exportDocument(document, pageSetup: setup)).snapshot;
    final after = LayoutComposer(setup: OfficeDocxCodec.pageSetupOf(snapshot))
        .compose(PMNode.fromJSON(schema, snapshot.body));
    expect(after.pages.length, before.pages.length);
    List<Object?> geometry(PageGraph graph) => [
          for (final page in graph.pages)
            [
              for (final block in page.fragments.whereType<BlockFragment>())
                [
                  block.yTwips,
                  for (final line in block.lines)
                    [
                      line.heightTwips,
                      for (final segment in line.segments)
                        [
                          segment.text,
                          segment.style.family,
                          segment.style.sizePt,
                          segment.style.bold,
                          segment.style.color,
                        ],
                    ],
                ],
            ],
        ];
    expect(geometry(after), geometry(before));
  });
}
