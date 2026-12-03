@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';
import '../../../support/conditional_table_fixture.dart';
import '../../../support/pdf_reader.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:dart_quill/src/document_engine/office/table_style.dart';

void main() {
  test(
      'DOCX conditional shading resolves inheritance, bands, header, corner and direct fill',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final snapshot = codec.import(conditionalTableFixture()).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    final graph = LayoutComposer().compose(doc);
    final table =
        graph.pages.single.fragments.whereType<TableFragment>().single;
    expect([
      for (final row in table.rows)
        [for (final c in row.cells) c.backgroundColor]
    ], [
      ['#F4B183', '#5B9BD5', '#5B9BD5'],
      ['#A9D18E', '#D9E2F3', '#D9E2F3'],
      ['#A9D18E', '#FFFFFF', '#FFFFFF'],
      ['#A9D18E', '#D9E2F3', '#FFFF00'],
      ['#A9D18E', '#FFFFFF', '#FFFFFF'],
    ]);
    expect(table.rows.first.cells.first.borders.top?.color, '#333333');
  });
  List<List<String?>> colours(PMNode doc) => [
        for (final row in LayoutComposer()
            .compose(doc)
            .pages
            .single
            .fragments
            .whereType<TableFragment>()
            .single
            .rows)
          [for (final cell in row.cells) cell.backgroundColor]
      ];

  test(
      'conditional styles survive synchronous/asynchronous save without direct flattening',
      () async {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableFixture();
    final snapshot = codec.import(bytes).snapshot;
    final asyncSnapshot = (await codec.importAsync(bytes)).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    expect(PMNode.fromJSON(schema, asyncSnapshot.body).toJSON(), doc.toJSON());
    expect(codec.exportEdited(snapshot, doc), orderedEquals(bytes));
    final edited = (EditorState.create(EditorStateConfig(doc: doc)).tr
          ..insertText('!', 4))
        .doc;
    final outputs = [
      codec.exportEdited(snapshot, edited),
      codec.exportEditedFromDocx(bytes, snapshot.sourceMap, edited),
      await codec.exportEditedFromDocxAsync(bytes, snapshot.sourceMap, edited),
    ];
    for (final output in outputs) {
      final zip = ZipArchive.decodeBytes(output);
      expect(
          zip.readBytes('word/styles.xml'),
          orderedEquals(
              ZipArchive.decodeBytes(bytes).readBytes('word/styles.xml')!));
      final xml = zip.readString('word/document.xml')!;
      expect(RegExp('<w:shd').allMatches(xml), hasLength(1));
      expect(xml, contains('ConditionalExample'));
      final reopened =
          PMNode.fromJSON(schema, codec.import(output).snapshot.body);
      expect(colours(reopened), colours(doc));
      expect(reopened.textContent, edited.textContent);
    }
    final stream =
        PdfReader(PageGraphPdfRenderer().render(LayoutComposer().compose(doc)))
            .decodedStreams
            .join('\n');
    // Both PDF and DOM consume this graph; the corner's RGB fill reaches PDF.
    expect(stream, contains('0.957 0.694 0.514 rg'));
  });

  test(
      'banding follows current rows after insertion instead of source row index',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final doc = PMNode.fromJSON(
        schema, codec.import(conditionalTableFixture()).snapshot.body);
    final table = doc.firstChild!;
    final row = table.child(1);
    final tr = EditorState.create(EditorStateConfig(doc: doc)).tr
      ..insert(1 + table.firstChild!.nodeSize, row);
    final result = colours(tr.doc);
    expect(result, hasLength(6));
    expect(result[1][1], '#D9E2F3');
    expect(result[2][1], '#FFFFFF');
    expect(result[3][1], '#D9E2F3');
    expect(result[4][2], '#FFFF00');
    final saved = codec.exportEditedFromDocx(conditionalTableFixture(),
        codec.import(conditionalTableFixture()).snapshot.sourceMap, tr.doc);
    expect(colours(PMNode.fromJSON(schema, codec.import(saved).snapshot.body)),
        result);
  });

  test('two-row bands and zero band size honour inherited table settings', () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    for (final size in [0, 2]) {
      final doc = PMNode.fromJSON(schema,
          codec.import(conditionalTableFixture(bandSize: size)).snapshot.body);
      expect(
          [for (final row in colours(doc)) row[1]],
          size == 0
              ? ['#5B9BD5', '#FFFFFF', '#FFFFFF', '#FFFFFF', '#FFFFFF']
              : ['#5B9BD5', '#D9E2F3', '#D9E2F3', '#FFFFFF', '#FFFFFF']);
    }
  });

  test('tblLook explicit flags override bitmask; corners require both edges',
      () {
    final data = {
      'regions': {
        for (final region in [
          'band1Horz',
          'band2Horz',
          'band1Vert',
          'band2Vert',
          'firstCol',
          'lastCol',
          'firstRow',
          'lastRow',
          'nwCell',
          'neCell',
          'swCell',
          'seCell'
        ])
          region: {
            'shading': {'fill': region}
          },
      }
    };
    Map cell(OfficeTableStyle style, int r, int c, {int? end}) => style.cell(
        row: r,
        rowEnd: r + 1,
        rows: 4,
        column: c,
        columnEnd: end ?? c + 1,
        columns: 4);
    final edges = OfficeTableStyle(data, '<w:tblLook w:val="01E0"/>');
    expect(cell(edges, 0, 0)['shading']['fill'], 'nwCell');
    expect(cell(edges, 0, 3)['shading']['fill'], 'neCell');
    expect(cell(edges, 3, 0)['shading']['fill'], 'swCell');
    expect(cell(edges, 3, 3)['shading']['fill'], 'seCell');
    expect(cell(edges, 1, 1)['shading']['fill'], 'band1Vert');
    expect(cell(edges, 1, 2)['shading']['fill'], 'band2Vert');
    final noHeader = OfficeTableStyle(
        data, '<w:tblLook w:val="01E0" w:firstRow="0" w:noVBand="true"/>');
    expect(cell(noHeader, 0, 0)['shading']['fill'], 'firstCol');
    expect(cell(noHeader, 0, 1)['shading']['fill'], 'band1Horz');
    expect(cell(edges, 1, 2, end: 4)['shading']['fill'], 'lastCol');
    final defaults = OfficeTableStyle(data, null);
    expect(cell(defaults, 0, 0)['shading']['fill'], 'band1Vert');
  });

  test('style borders cascade per side and explicit no-fill cancels shading',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final doc = PMNode.fromJSON(
        schema, codec.import(conditionalTableFixture()).snapshot.body);
    final original = doc.firstChild!;
    final style = Map<String, dynamic>.from(
        (original.attrs['word'] as Map)['stylePresentation'] as Map);
    style['regions'] = {
      ...(style['regions'] as Map),
      'firstRow': {
        'borders': {
          'bottom': {'val': 'double', 'sizeEighths': 16, 'color': 'FF0000'}
        }
      },
    };
    final firstRow = original.firstChild!;
    final firstCell = firstRow.firstChild!;
    final changedCell = schema.node(
        'tableCell',
        {
          ...firstCell.attrs,
          'word': {
            ...firstCell.attrs['word'] as Map,
            'shading': {'val': 'clear', 'fill': 'auto'},
            'borders': {
              'left': {'val': 'nil'}
            },
          },
        },
        firstCell.content);
    final changedRow = schema.node(
        'tableRow',
        firstRow.attrs,
        Fragment.from([
          changedCell,
          for (var c = 1; c < firstRow.childCount; c++) firstRow.child(c)
        ]));
    final table = schema.node(
        'table',
        {
          ...original.attrs,
          'word': {
            ...original.attrs['word'] as Map,
            'stylePresentation': style,
          }
        },
        Fragment.from([
          changedRow,
          for (var r = 1; r < original.childCount; r++) original.child(r)
        ]));
    final graph = LayoutComposer()
        .compose(schema.node('doc', null, Fragment.from(table)));
    final rendered =
        graph.pages.single.fragments.whereType<TableFragment>().single;
    final cell = rendered.rows.first.cells.first;
    expect(cell.backgroundColor, isNull);
    expect(cell.borders.left!.isVisible, isFalse);
    expect(cell.borders.top!.color, '#333333');
    expect(cell.borders.bottom!.color, '#FF0000');
    expect(cell.borders.bottom!.widthTwips, 120);
    expect(rendered.rows.first.heightTwips,
        greaterThan(rendered.rows[1].heightTwips));
  });
}
