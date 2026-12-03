import 'dart:convert';
import 'dart:typed_data';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';

/// Explicit RGB colours make the conditional cascade independent of themes.
Uint8List conditionalTableFixture({String look = '04A0', int bandSize = 1}) {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);
  final doc = schema.node(
      'doc',
      null,
      Fragment.from([
        schema.node(
            'table',
            {
              'colWidths': [2400, 2400, 2400],
              'word': {
                'styleId': 'ConditionalExample',
                'layout': 'fixed',
                'tableLookXml': '<w:tblLook w:val="$look"/>'
              }
            },
            Fragment.from([
              for (var r = 0; r < 5; r++)
                schema.node(
                    'tableRow',
                    {
                      'word': {'heightTwips': 600}
                    },
                    Fragment.from([
                      for (var c = 0; c < 3; c++)
                        schema.node(
                            'tableCell',
                            {
                              if (r == 3 && c == 2)
                                'word': {
                                  'shading': {'val': 'clear', 'fill': 'FFFF00'}
                                }
                            },
                            Fragment.from(schema.node(
                                'paragraph',
                                null,
                                Fragment.from(schema.text(
                                    'Linha ${r + 1}, coluna ${c + 1}'))))),
                    ])),
            ])),
      ]));
  final archive = ZipArchive.decodeBytes(codec.exportDocument(doc));
  final styles = archive.readString('word/styles.xml')!;
  archive.setFile(
      'word/styles.xml', utf8.encode(styles.replaceFirst('</w:styles>', '''
<w:style w:type="table" w:styleId="ConditionalBase"><w:name w:val="Base condicional"/>
<w:tblPr><w:tblBorders><w:top w:val="single" w:sz="8" w:color="333333"/><w:bottom w:val="single" w:sz="8" w:color="333333"/><w:left w:val="single" w:sz="8" w:color="333333"/><w:right w:val="single" w:sz="8" w:color="333333"/><w:insideH w:val="single" w:sz="8" w:color="333333"/><w:insideV w:val="single" w:sz="8" w:color="333333"/></w:tblBorders><w:tblStyleRowBandSize w:val="$bandSize"/></w:tblPr>
<w:tcPr><w:shd w:val="clear" w:fill="FFFFFF"/></w:tcPr>
<w:tblStylePr w:type="band1Horz"><w:tcPr><w:shd w:val="clear" w:fill="D9E2F3"/></w:tcPr></w:tblStylePr>
<w:tblStylePr w:type="firstCol"><w:tcPr><w:shd w:val="clear" w:fill="A9D18E"/></w:tcPr></w:tblStylePr>
</w:style>
<w:style w:type="table" w:styleId="ConditionalExample"><w:name w:val="Exemplo condicional"/><w:basedOn w:val="ConditionalBase"/>
<w:tblStylePr w:type="firstRow"><w:tcPr><w:shd w:val="clear" w:fill="5B9BD5"/></w:tcPr></w:tblStylePr>
<w:tblStylePr w:type="nwCell"><w:tcPr><w:shd w:val="clear" w:fill="F4B183"/></w:tcPr></w:tblStylePr>
</w:style></w:styles>''')));
  return archive.encode();
}
