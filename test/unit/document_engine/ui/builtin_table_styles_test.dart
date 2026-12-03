@TestOn('vm')
library;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart';
import 'package:dart_quill/src/document_engine/ui/table_text_style.dart';
import 'package:dart_quill/src/document_engine/office/table_style.dart';
import 'package:dart_quill/src/document_engine/office/builtin_table_styles.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';

void main() {
  test('six basic styles are available in new documents, with localized labels',
      () {
    final c = OfficeStyleCatalog.newDocument();
    expect(c.tableStyles.map((s) => s.id), [
      'TableGrid',
      'TableGridLight',
      'PlainTable1',
      'PlainTable2',
      'PlainTable3',
      'PlainTable4'
    ]);
    expect(officeTableStyleDisplayName(c.tableStyles.first.name),
        'Tabela com grade');
    expect(officeTableStyleDisplayName('Meu estilo personalizado'),
        'Meu estilo personalizado');
    expect(c.paragraphStyles.length, 7);
    final grid = OfficeTableStyle(c.tablePresentation('TableGrid')!, null);
    expect(grid.table!['borders']['top']['sizeEighths'], 4);
    expect(grid.table!['cellMargins']['left']['value'], 108);
    expect(grid.table!['cellMargins']['top']['value'], 0);
    expect(grid.data['cell']['paragraph']['spacing']['afterTwips'], 0);
  });

  test(
      'basic table styles render borders, bands and typography and survive DOCX export',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final catalog = OfficeStyleCatalog.newDocument();
    final doc = schema.node(
        'doc',
        null,
        Fragment.from(schema.node(
            'table',
            {
              'colWidths': [2400, 2400, 2400],
              'word': {'tableLookXml': '<w:tblLook w:val="04A0"/>'}
            },
            Fragment.from([
              for (var r = 0; r < 3; r++)
                schema.node(
                    'tableRow',
                    null,
                    Fragment.from([
                      for (var c = 0; c < 3; c++)
                        schema.node(
                            'tableCell',
                            null,
                            Fragment.from(schema.node('paragraph', null,
                                Fragment.from(schema.text('Texto $r $c')))))
                    ]))
            ]))));
    var state = EditorState.create(EditorStateConfig(
        doc: doc,
        selection: TextSelection.create(doc, 4),
        plugins: [officeTableTextStylePlugin()]));
    void dispatch(Transaction tr) => state = state.apply(tr);
    TableFragment layout(PMNode doc) => LayoutComposer()
        .compose(doc)
        .pages
        .single
        .fragments
        .whereType<TableFragment>()
        .single;
    for (final id in catalog.tableStyles.map((s) => s.id)) {
      expect(setTableStyle(state, dispatch, catalog, id), true);
      final table = layout(state.doc);
      final first = table.rows[0].cells[0];
      if (id == 'TableGrid' || id == 'TableGridLight' || id == 'PlainTable1') {
        expect(first.borders.top!.widthTwips, 10);
        expect(first.borders.top!.color,
            id == 'TableGrid' ? '#000000' : '#BFBFBF');
      }
      if (id == 'PlainTable1' || id == 'PlainTable3' || id == 'PlainTable4') {
        expect(table.rows[1].cells[1].backgroundColor, '#F2F2F2');
        expect(table.rows[2].cells[1].backgroundColor, isNull);
        expect(
            state.doc.firstChild!.firstChild!.firstChild!.firstChild!
                .firstChild!.marks
                .any((m) => m.type.name == 'bold'),
            true);
      }
      if (id == 'PlainTable4')
        expect(first.borders.hasVisibleSide, false);
      final saved = codec.exportDocument(state.doc, styleCatalog: catalog);
      final imported = codec.import(saved);
      final reopened = PMNode.fromJSON(schema, imported.snapshot.body);
      expect(imported.styleCatalog!.tableStyles.length, 6);
      expect(reopened.firstChild!.attrs['word']['styleId'], id);
      expect(layout(reopened).rows[1].cells[1].backgroundColor,
          table.rows[1].cells[1].backgroundColor);
      expect(layout(reopened).rows[0].cells[0].borders.top?.color,
          first.borders.top?.color);
      expect(ZipArchive.decodeBytes(saved).readString('word/styles.xml'),
          contains('w:styleId="$id"'));
    }
  });
}
