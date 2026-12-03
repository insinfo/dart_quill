/// Regressões encontradas ao passar os modelos oficiais de licitação
/// (AGU/CGU, PGUSP, SEAD-PI, BLL) pelo editor — `tool/office_corpus_check.dart`.
///
/// Cada caso reproduz, num DOCX mínimo, a construção do modelo real que
/// quebrava a importação, a paginação ou a gravação.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';
import 'package:dart_quill/src/office/document/pdf/pdf_content.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';

const _w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _ns = 'xmlns:w="$_w" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);

  /// Um DOCX válido do próprio codec com o `w:body` (e, se dado, outras
  /// partes) trocado.
  Uint8List docx(String body, {Map<String, String> parts = const {}}) {
    final base = codec.exportDocument(schema.node('doc', null,
        Fragment.from(schema.node('paragraph', null, schema.text('x')))));
    final archive = ZipArchive.decodeBytes(base);
    archive.setFile(
        'word/document.xml',
        utf8.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<w:document $_ns><w:body>$body'
            '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
            '<w:pgMar w:top="1417" w:right="1134" w:bottom="1417" w:left="1134"'
            ' w:header="709" w:footer="709" w:gutter="0"/></w:sectPr>'
            '</w:body></w:document>'));
    for (final entry in parts.entries) {
      archive.setFile(entry.key, utf8.encode(entry.value));
    }
    return archive.encode();
  }

  String text(PMNode doc) {
    final out = StringBuffer();
    doc.descendants((node, pos, parent, index) {
      if (node.isText) out.write(node.text);
      return true;
    });
    return out.toString();
  }

  PMNode body(OfficeDocumentSnapshot snapshot) =>
      PMNode.fromJSON(schema, snapshot.body);

  String run(String t) => '<w:r><w:t xml:space="preserve">$t</w:t></w:r>';
  String para(String inner) => '<w:p>$inner</w:p>';

  group('texto dentro de invólucros inline', () {
    test('inserção controlada, controle de conteúdo e smartTag aparecem; '
        'exclusão não', () {
      final snapshot = codec
          .import(docx(para('${run('Indicação (')}'
              '<w:ins w:id="1" w:author="A">${run('art. ')}</w:ins>'
              '<w:hyperlink w:anchor="x"><w:ins w:id="2" w:author="A">'
              '${run('41')}</w:ins></w:hyperlink>'
              '<w:del w:id="3" w:author="A"><w:r><w:delText>velho</w:delText></w:r></w:del>'
              '<w:sdt><w:sdtPr><w:showingPlcHdr/></w:sdtPr><w:sdtContent>'
              '${run(' [objeto]')}</w:sdtContent></w:sdt>'
              '<w:smartTag w:uri="u" w:element="e">${run(' fim')}</w:smartTag>'
              '${run(')')}')))
          .snapshot;
      expect(text(body(snapshot)), 'Indicação (art. 41 [objeto] fim)');
    });

    test('parágrafo intocado volta byte a byte com os invólucros', () {
      final source = docx(para('${run('a')}<w:ins w:id="1" w:author="A">'
          '${run('b')}</w:ins>'));
      final snapshot = codec.import(source).snapshot;
      final out = codec.exportEdited(snapshot, body(snapshot));
      final xml = utf8.decode(ZipArchive.decodeBytes(out)
          .readBytes('word/document.xml')!);
      expect(xml, contains('<w:ins w:id="1" w:author="A">'));
      expect(DocxValidator.validate(out), isEmpty);
    });
  });

  test('célula dentro de w:sdt não some da linha', () {
    final cell = '<w:tc><w:tcPr><w:tcW w:w="3000" w:type="dxa"/></w:tcPr>'
        '${para(run('Pergunta'))}</w:tc>';
    final wrapped = '<w:sdt><w:sdtPr><w:comboBox>'
        '<w:listItem w:displayText="Sim" w:value="Sim"/></w:comboBox></w:sdtPr>'
        '<w:sdtContent><w:tc><w:tcPr><w:tcW w:w="1500" w:type="dxa"/></w:tcPr>'
        '${para(run('Resposta'))}</w:tc></w:sdtContent></w:sdt>';
    final snapshot = codec
        .import(docx('<w:tbl><w:tblGrid><w:gridCol w:w="3000"/>'
            '<w:gridCol w:w="1500"/></w:tblGrid><w:tr>$cell$wrapped</w:tr></w:tbl>'))
        .snapshot;
    final doc = body(snapshot);
    final row = doc.child(0).child(0);
    expect(row.childCount, 2, reason: 'as duas células da linha');
    expect(text(doc), 'PerguntaResposta');
    final out = codec.exportEdited(snapshot, doc);
    expect(DocxValidator.validate(out), isEmpty);
    expect(text(body(codec.import(out).snapshot)), 'PerguntaResposta');
  });

  test('controle de conteúdo de bloco vira parágrafos editáveis e volta '
      'embrulhado', () {
    final source = docx('<w:sdt><w:sdtPr><w:tag w:val="capa"/></w:sdtPr>'
        '<w:sdtContent>${para(run('Capa'))}${para(run('Órgão'))}'
        '</w:sdtContent></w:sdt>${para(run('Corpo'))}');
    final snapshot = codec.import(source).snapshot;
    final doc = body(snapshot);
    expect(text(doc), 'CapaÓrgãoCorpo');
    final tr = Transform(doc)..insert(1, schema.text('Nova '));
    final out = codec.exportEdited(snapshot, tr.doc);
    final xml =
        utf8.decode(ZipArchive.decodeBytes(out).readBytes('word/document.xml')!);
    expect(xml, contains('<w:tag w:val="capa"/>'));
    expect(RegExp('<w:sdtContent>.*Nova .*Órgão.*</w:sdtContent>', dotAll: true)
        .hasMatch(xml), isTrue);
    expect(DocxValidator.validate(out), isEmpty);
  });

  test('numeração direta no parágrafo vence o recuo do estilo', () {
    const styles = '<?xml version="1.0" encoding="UTF-8"?><w:styles $_ns>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
        '<w:name w:val="Normal"/></w:style>'
        '<w:style w:type="paragraph" w:styleId="N2"><w:name w:val="N2"/>'
        '<w:pPr><w:ind w:left="9363" w:hanging="432"/></w:pPr></w:style>'
        '</w:styles>';
    const numbering = '<?xml version="1.0" encoding="UTF-8"?><w:numbering $_ns>'
        '<w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0">'
        '<w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/>'
        '<w:pPr><w:ind w:left="858" w:hanging="432"/></w:pPr></w:lvl>'
        '</w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>'
        '</w:numbering>';
    final archive = ZipArchive.decodeBytes(docx(
        '<w:p><w:pPr><w:pStyle w:val="N2"/><w:numPr><w:ilvl w:val="0"/>'
        '<w:numId w:val="1"/></w:numPr></w:pPr>${run('item')}</w:p>'
        '<w:p><w:pPr><w:pStyle w:val="N2"/></w:pPr>${run('sem lista')}</w:p>',
        parts: {'word/styles.xml': styles}));
    // O documento-base pode não ter numbering: registra a parte.
    archive.setFile('word/numbering.xml', utf8.encode(numbering));
    final rels = archive.readString('word/_rels/document.xml.rels')!;
    if (!rels.contains('numbering.xml')) {
      archive.setFile(
          'word/_rels/document.xml.rels',
          utf8.encode(rels.replaceFirst('</Relationships>',
              '<Relationship Id="rIdNum" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/></Relationships>')));
      final types = archive.readString('[Content_Types].xml')!;
      if (!types.contains('/word/numbering.xml')) {
        archive.setFile(
            '[Content_Types].xml',
            utf8.encode(types.replaceFirst('</Types>',
                '<Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/></Types>')));
      }
    }
    final doc = body(codec.import(archive.encode()).snapshot);
    Map style(int i) => doc.child(i).attrs['style'] as Map;
    expect(style(0)['indentTwips'], 858);
    expect(style(0)['firstLineIndentTwips'], -432);
    expect(style(1)['indentTwips'], 9363, reason: 'sem numeração, vale o estilo');
  });

  test('sem w:sz em nenhum nível da cascata o tamanho é 10 pt', () {
    const styles = '<?xml version="1.0" encoding="UTF-8"?><w:styles $_ns>'
        '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial"/>'
        '</w:rPr></w:rPrDefault></w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
        '<w:name w:val="Normal"/><w:rPr><w:szCs w:val="24"/></w:rPr></w:style>'
        '</w:styles>';
    final snapshot = codec
        .import(docx(para(run('texto')), parts: {'word/styles.xml': styles}))
        .snapshot;
    final doc = body(snapshot);
    expect((doc.child(0).attrs['style'] as Map)['sizePt'], 10.0);
    // Editar não materializa o 10 pt implícito no arquivo.
    final tr = Transform(doc)..insert(1, schema.text('novo '));
    final xml = utf8.decode(ZipArchive.decodeBytes(
            codec.exportEdited(snapshot, tr.doc))
        .readBytes('word/document.xml')!);
    expect(xml, isNot(contains('<w:sz w:val="20"/>')));
  });

  group('imagem ancorada', () {
    // PNG 1×1.
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

    Uint8List withAnchoredImage({String crop = ''}) {
      // Imagem de página inteira atrás do texto (o timbre da SEAD-PI).
      final drawing = '<w:r><w:drawing><wp:anchor distT="0" distB="0" '
          'distL="0" distR="0" simplePos="0" relativeHeight="1" behindDoc="1" '
          'locked="0" layoutInCell="1" allowOverlap="1">'
          '<wp:simplePos x="0" y="0"/>'
          '<wp:positionH relativeFrom="page"><wp:posOffset>0</wp:posOffset></wp:positionH>'
          '<wp:positionV relativeFrom="page"><wp:posOffset>635000</wp:posOffset></wp:positionV>'
          '<wp:extent cx="7560000" cy="10692000"/><wp:wrapNone/>'
          '<wp:docPr id="1" name="fundo"/><a:graphic><a:graphicData '
          'uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
          '<pic:pic><pic:nvPicPr><pic:cNvPr id="1" name="fundo"/><pic:cNvPicPr/>'
          '</pic:nvPicPr><pic:blipFill><a:blip r:embed="rIdImg"/>$crop'
          '<a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr>'
          '<a:xfrm><a:off x="0" y="0"/><a:ext cx="7560000" cy="10692000"/></a:xfrm>'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
          '</a:graphicData></a:graphic></wp:anchor></w:drawing></w:r>';
      final archive = ZipArchive.decodeBytes(docx(
          '${para('$drawing${run('Primeiro')}')}${para(run('Segundo'))}'));
      archive.setFile('word/media/fundo.png', png);
      final rels = archive.readString('word/_rels/document.xml.rels')!;
      archive.setFile(
          'word/_rels/document.xml.rels',
          utf8.encode(rels.replaceFirst('</Relationships>',
              '<Relationship Id="rIdImg" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/fundo.png"/></Relationships>')));
      final types = archive.readString('[Content_Types].xml')!;
      if (!types.contains('Extension="png"')) {
        archive.setFile(
            '[Content_Types].xml',
            utf8.encode(types.replaceFirst('<Default ',
                '<Default Extension="png" ContentType="image/png"/><Default ')));
      }
      return archive.encode();
    }

    test('fica fora do fluxo: não empurra o texto para outra página', () {
      final snapshot = codec.import(withAnchoredImage()).snapshot;
      final graph = LayoutComposer(
        setup: OfficeDocxCodec.pageSetupOf(snapshot),
      ).compose(body(snapshot));
      expect(graph.pages, hasLength(1));
      final first = graph.pages.single.fragments.first as BlockFragment;
      final box = first.lines.first.segments
          .firstWhere((s) => s.textBox != null)
          .textBox!;
      expect(box.isImage, isTrue);
      expect(box.behindText, isTrue);
      expect(first.lines.first.heightTwips, lessThan(600),
          reason: 'a linha tem a altura do texto, não da imagem');
      final onPage = floatingPagePosition(box, graph.pages.single.setup);
      expect(onPage.left, 0);
      expect(onPage.top, 1000, reason: '635000 EMU a partir da folha');
    });

    test('a:srcRect vira recorte no layout e o PDF sai', () {
      final snapshot = codec
          .import(withAnchoredImage(
              crop: '<a:srcRect l="22403" t="17014" r="9459" b="15329"/>'))
          .snapshot;
      final graph = LayoutComposer(
        setup: OfficeDocxCodec.pageSetupOf(snapshot),
      ).compose(body(snapshot));
      final box = (graph.pages.single.fragments.first as BlockFragment)
          .lines
          .first
          .segments
          .firstWhere((s) => s.textBox != null)
          .textBox!;
      expect(box.imageCrop, isNotNull);
      expect(box.imageCrop!.left, closeTo(.22403, 1e-9));
      expect(box.imageCrop!.visibleHeight, closeTo(1 - .17014 - .15329, 1e-9));
      expect(OfficePdfService().fromSnapshot(snapshot).pageCount, 1);
    });

    test('drawImage recorta nos quatro lados', () {
      final builder = PdfContentBuilder(pageHeightPt: 100, k: 1)
        ..drawImage('Im1', -10, -10, 50, 50,
            clipLeft: 0, clipRight: 20, clipTop: 0, clipBottom: 30);
      final ops = String.fromCharCodes(builder.build());
      expect(ops, contains('0 70 20 30 re W n'));
    });
  });

  test('marcador do Word que fecharia uma página-lasca é descartado', () {
    String hinted(String t) => '<w:p><w:r><w:lastRenderedPageBreak/>'
        '<w:t>$t</w:t></w:r></w:p>';
    final filler = List.generate(
        30, (i) => para(run('linha de enchimento número $i'))).join();
    // Cache velho: o Word quebrou no fim do enchimento (página cheia) e de
    // novo dois parágrafos depois — os nossos dois marcadores seguidos
    // fechariam uma página quase vazia.
    final snapshot = codec
        .import(docx(
            '$filler${hinted('A')}${para(run('B'))}${hinted('C')}'
            '${para(run('D'))}',
            // O cache só vale quando o app.xml confirma as páginas.
            parts: {
              'docProps/app.xml': '<?xml version="1.0"?><Properties '
                  'xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">'
                  '<Pages>3</Pages></Properties>',
            }))
        .snapshot;
    final graph = LayoutComposer(setup: OfficeDocxCodec.pageSetupOf(snapshot))
        .compose(body(snapshot));
    expect(graph.pages, hasLength(2),
        reason: 'A, B, C e D na segunda página, sem página-lasca');
  });
}
