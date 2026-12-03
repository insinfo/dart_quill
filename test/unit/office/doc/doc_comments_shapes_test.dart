/// `.doc` → DOCX: comentários (anotações), autoformas OfficeArt e WordArt.
///
/// Fixtures:
///  * `footnote.doc`, `test-fields.doc`, `WithArtShapes.doc`,
///    `watermark.doc`, `saved-by-table.doc` — amostras do Apache POI
///    (`test-data/document/`, Apache-2.0);
///  * `word-mac-shapes-comments.doc` — gerado neste repositório em
///    2026-12-03 pelo Microsoft Word para Mac (AppleScript `save as … file
///    format format document97`) a partir de um DOCX escrito à mão com: dois
///    comentários com faixa (Ana Souza/AS em 2024-05-10 13:45 e Bruno Lima/BL
///    em 2024-06-01 08:05, o segundo com dois parágrafos), retângulo
///    (preenchimento 4F81BD, contorno C0504D de 2 pt), elipse, retângulo
///    arredondado, seta para a direita, linha vermelha de 1,5 pt com ponta
///    triangular, um grupo (retângulo + triângulo) e um WordArt VML
///    (`#_x0000_t136`, "Olá WordArt", Arial Black negrito, C00000), tudo
///    ancorado na margem.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:dart_quill/dart_quill_doc.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/ce_xml.dart';
import 'package:dart_quill/src/office/document/doc/hwpf/annotations.dart';
import 'package:dart_quill/src/office/document/doc/shape_xml.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';

import 'doc_test_support.dart';

const _wordMac = 'word-mac-shapes-comments.doc';

void main() {
  final schema = officeQuillSchema();
  final cache = <String, DocToDocxResult>{};
  DocToDocxResult convert(String name) =>
      cache.putIfAbsent(name, () => convertDocToDocx(docFixture(name)));

  /// `wps:wsp` de todas as formas convertidas de uma parte, em ordem.
  List<XmlElement> shapesOf(Uint8List docx, String part) =>
      docxRoot(docx, part).descendantsNamed('wps:wsp').toList();

  String? prstOf(XmlElement wsp) =>
      wsp.descendantsNamed('a:prstGeom').firstOrNull?.getAttribute('prst');

  XmlElement anchorOf(XmlElement wsp) {
    var node = wsp.parent;
    while (node != null && node.qname != 'wp:anchor') {
      node = node.parent;
    }
    return node!;
  }

  (int, int, int, int) placement(XmlElement wsp) {
    final anchor = anchorOf(wsp);
    int offset(String axis) => int.parse(
        anchor.firstChild('wp:position$axis')!.firstChild('wp:posOffset')!.text);
    final extent = anchor.firstChild('wp:extent')!;
    return (
      offset('H'),
      offset('V'),
      int.parse(extent.getAttribute('cx')!),
      int.parse(extent.getAttribute('cy')!),
    );
  }

  const pt = 12700; // EMU por ponto

  group('comentários', () {
    test('footnote.doc: autor, iniciais, data e texto do comentário', () {
      final result = convert('footnote.doc');
      final comments = docxRoot(result.docx, 'word/comments.xml');
      final comment = comments.childrenNamed('w:comment').single;
      expect(comment.getAttribute('w:id'), '0');
      expect(comment.getAttribute('w:author'), 'Maxim Valyanskiy');
      expect(comment.getAttribute('w:initials'), 'Maxim Val');
      expect(comment.getAttribute('w:date'), '2009-06-22T14:46:00Z');
      expect(paragraphText(comment.firstChild('w:p')!), 'TestComment');
      // A marca 0x05 do próprio comentário vira w:annotationRef.
      expect(comment.descendantsNamed('w:annotationRef'), hasLength(1));
      final document = docxPart(result.docx, 'word/document.xml')!;
      expect(document, contains('<w:commentReference w:id="0"/>'));
      // Comentário de ponto (sem faixa): não há commentRange.
      expect(document, isNot(contains('commentRangeStart')));
      expect(result.warnings, isEmpty);
    });

    test('pacote: relacionamento e content type de comments.xml', () {
      final docx = convert('footnote.doc').docx;
      expect(docxPart(docx, 'word/_rels/document.xml.rels'),
          contains('relationships/comments" Target="comments.xml"'));
      expect(
          docxPart(docx, '[Content_Types].xml'),
          contains('PartName="/word/comments.xml" ContentType="application/'
              'vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"'));
    });

    test('test-fields.doc: faixa comentada, campo dentro do comentário', () {
      final result = convert('test-fields.doc');
      final document = docxPart(result.docx, 'word/document.xml')!;
      // Faixa [138, 142) = "here", fim antes da referência.
      expect(
          document,
          contains('<w:commentRangeStart w:id="0"/><w:r><w:t xml:space="preserve">'
              'here</w:t></w:r><w:commentRangeEnd w:id="0"/>'));
      expect(document.indexOf('commentRangeEnd'),
          lessThan(document.indexOf('commentReference')));
      final comment = docxRoot(result.docx, 'word/comments.xml')
          .childrenNamed('w:comment')
          .single;
      expect(comment.getAttribute('w:author'), 'Fridrich Strba');
      expect(comment.getAttribute('w:initials'), 'FS');
      expect(comment.getAttribute('w:date'), '2010-11-19T14:56:00Z');
      expect(paragraphText(comment.firstChild('w:p')!),
          'Field in comment: 19/11/2010');
      expect(comment.descendantsNamed('w:instrText').single.text, contains('DATE'));
    });

    test('Word para Mac: dois comentários com faixa e vários parágrafos', () {
      final result = convert(_wordMac);
      final comments = docxRoot(result.docx, 'word/comments.xml')
          .childrenNamed('w:comment')
          .toList();
      expect(comments, hasLength(2));
      expect(comments[0].getAttribute('w:author'), 'Ana Souza');
      expect(comments[0].getAttribute('w:initials'), 'AS');
      expect(comments[0].getAttribute('w:date'), '2024-05-10T13:45:00Z');
      expect([for (final p in comments[0].childrenNamed('w:p')) paragraphText(p)],
          ['Revisar este trecho.']);
      expect(comments[1].getAttribute('w:author'), 'Bruno Lima');
      expect(comments[1].getAttribute('w:date'), '2024-06-01T08:05:00Z');
      expect([for (final p in comments[1].childrenNamed('w:p')) paragraphText(p)],
          ['Segunda observação', 'em dois parágrafos.']);

      final body = docxRoot(result.docx, 'word/document.xml');
      final first = body.descendantsNamed('w:p').first;
      final sequence = <String>[];
      for (final child in first.childElements) {
        switch (child.qname) {
          case 'w:commentRangeStart':
            sequence.add('[${child.getAttribute('w:id')}');
          case 'w:commentRangeEnd':
            sequence.add('${child.getAttribute('w:id')}]');
          case 'w:r':
            final ref = child.firstChild('w:commentReference');
            sequence.add(ref != null
                ? '#${ref.getAttribute('w:id')}'
                : paragraphText(child));
        }
      }
      expect(sequence, [
        'Parágrafo com ', '[0', 'trecho comentado', '0]', '#0',
        ' e um segundo ', '[1', 'comentário', '1]', '#1', '.',
      ]);
      expect(result.warnings.where((w) => w.contains('omentário')), isEmpty);
    });

    test('dttmToDate decodifica o DTTM e recusa campos vazios', () {
      // 2024-05-10 13:45 → mint 45, hr 13, dom 10, mon 5, yr 124.
      const dttm = 45 | (13 << 6) | (10 << 11) | (5 << 16) | (124 << 20);
      expect(dttmToDate(dttm), DateTime.utc(2024, 5, 10, 13, 45));
      expect(dttmToDate(0), isNull);
    });
  });

  group('autoformas', () {
    test('Word para Mac: geometria, cores, espessuras e posições', () {
      final result = convert(_wordMac);
      final shapes = shapesOf(result.docx, 'word/document.xml')
          .where((s) => s.descendantsNamed('w:txbxContent').isEmpty)
          .toList();
      expect([for (final s in shapes) prstOf(s)],
          ['rect', 'ellipse', 'roundRect', 'rightArrow', 'line', 'rect', 'triangle']);

      final rect = shapes[0];
      expect(placement(rect), (0, 150 * pt, 120 * pt, 60 * pt));
      final spPr = rect.firstChild('wps:spPr')!;
      expect(spPr.firstChild('a:solidFill')!.firstChild('a:srgbClr')!.getAttribute('val'),
          '4F81BD');
      final ln = spPr.firstChild('a:ln')!;
      expect(ln.getAttribute('w'), '${2 * pt}');
      expect(ln.descendantsNamed('a:srgbClr').single.getAttribute('val'), 'C0504D');

      expect(placement(shapes[1]), (150 * pt, 150 * pt, 100 * pt, 60 * pt));

      // Ajustes da seta traduzidos para os do DrawingML (padrão 50%/50%).
      final arrowGd = [
        for (final gd in shapes[3].descendantsNamed('a:gd')) gd.getAttribute('fmla'),
      ];
      expect(arrowGd, hasLength(2));
      expect(int.parse(arrowGd[0]!.split(' ').last), closeTo(50000, 50));
      expect(int.parse(arrowGd[1]!.split(' ').last), closeTo(50000, 50));

      // Linha: sem preenchimento, 1,5 pt vermelha com ponta no fim.
      final line = shapes[4].firstChild('wps:spPr')!;
      expect(line.firstChild('a:noFill'), isNotNull);
      final lineLn = line.firstChild('a:ln')!;
      expect(lineLn.getAttribute('w'), '19050');
      expect(lineLn.descendantsNamed('a:srgbClr').single.getAttribute('val'), 'FF0000');
      expect(lineLn.firstChild('a:tailEnd')!.getAttribute('type'), 'triangle');
      expect(lineLn.firstChild('a:headEnd'), isNull);

      // Grupo: os filhos saem soltos, com a posição do grupo aplicada.
      expect(placement(shapes[5]), (0, 320 * pt, 90 * pt, 80 * pt));
      expect(placement(shapes[6]), (110 * pt, 320 * pt, 90 * pt, 80 * pt));

      // Âncora na margem, sem quebra de texto (como no original).
      final anchor = anchorOf(rect);
      expect(anchor.firstChild('wp:positionH')!.getAttribute('relativeFrom'), 'margin');
      expect(anchor.firstChild('wp:wrapNone'), isNotNull);
      // Nada de "não foram convertidos": só o aviso do desagrupamento.
      expect(result.warnings, [contains('grupo(s) de formas')]);
    });

    test('WithArtShapes.doc: retângulo solto e grupo com elipse', () {
      final result = convert('WithArtShapes.doc');
      final shapes = shapesOf(result.docx, 'word/document.xml');
      expect([for (final s in shapes) prstOf(s)], ['rect', 'rect', 'ellipse']);
      for (final s in shapes) {
        // fillColor 0xFFCC99 (BGR) → 99CCFF.
        expect(s.descendantsNamed('a:srgbClr').first.getAttribute('val'), '99CCFF');
      }
      // FSPA [1425, 635, 5040, 2372] em twips.
      expect(placement(shapes[0]), (1425 * 635, 635 * 635, 3615 * 635, 1737 * 635));
      // Filhas do grupo: âncoras filhas no sistema do grupo (FSPGR
      // [1614, 3951, 6429, 6113]) escaladas para a FSPA do grupo
      // ([1614, 3951, 6430, 6114]) — diferença de 1 twip.
      void near((int, int, int, int) actual, (int, int, int, int) twips) {
        final a = [actual.$1, actual.$2, actual.$3, actual.$4];
        final e = [twips.$1, twips.$2, twips.$3, twips.$4];
        for (var i = 0; i < 4; i++) {
          expect(a[i], closeTo(e[i] * 635, 635), reason: 'campo $i');
        }
      }

      near(placement(shapes[1]), (1614, 4851, 2810, 1262));
      near(placement(shapes[2]), (3067, 3951, 3362, 1799));
      expect(result.warnings.where((w) => w.contains('não foram convertid')), isEmpty);
    });

    test('saved-by-table.doc: linhas espelhadas e caixas de texto de grupo', () {
      final result = convert('saved-by-table.doc');
      final shapes = shapesOf(result.docx, 'word/document.xml');
      final lines = shapes.where((s) => prstOf(s) == 'line').toList();
      expect(lines, hasLength(18));
      // fFlipH/fFlipV do FSP viram flipH/flipV do a:xfrm.
      final flips = {
        for (final l in lines)
          '${l.descendantsNamed('a:xfrm').single.getAttribute('flipH') ?? '0'}'
              '${l.descendantsNamed('a:xfrm').single.getAttribute('flipV') ?? '0'}',
      };
      expect(flips, containsAll(['00', '10', '01', '11']));
      // As caixas de texto dentro do grupo agora são convertidas (antes eram
      // "órfãs" e o texto sumia).
      expect(shapes.where((s) => s.descendantsNamed('w:txbxContent').isNotEmpty),
          isNotEmpty);
      expect(result.warnings.where((w) => w.contains('caixa(s) de texto')), isEmpty);
    });
  });

  group('WordArt', () {
    test('Word para Mac: texto, fonte, cor e deformação', () {
      final result = convert(_wordMac);
      final wordArt = shapesOf(result.docx, 'word/document.xml')
          .singleWhere((s) => s.descendantsNamed('w:txbxContent').isNotEmpty);
      final content = wordArt.descendantsNamed('w:txbxContent').single;
      expect(paragraphText(content), 'Olá WordArt');
      final rPr = content.descendantsNamed('w:rPr').single;
      expect(rPr.firstChild('w:rFonts')!.getAttribute('w:ascii'), 'Arial Black');
      expect(rPr.firstChild('w:b'), isNotNull);
      expect(rPr.firstChild('w:color')!.getAttribute('w:val'), 'C00000');
      final size = int.parse(rPr.firstChild('w:sz')!.getAttribute('w:val')!);
      expect(size, inInclusiveRange(40, 100)); // ~ altura de 50 pt
      final bodyPr = wordArt.firstChild('wps:bodyPr')!;
      expect(bodyPr.getAttribute('fromWordArt'), '1');
      expect(bodyPr.firstChild('a:prstTxWarp')!.getAttribute('prst'), 'textPlain');
      // A forma em si não tem preenchimento nem contorno.
      final spPr = wordArt.firstChild('wps:spPr')!;
      expect(spPr.firstChild('a:noFill'), isNotNull);
      expect(placement(wordArt), (230 * pt, 330 * pt, 220 * pt, 50 * pt));
    });

    test('watermark.doc: marca d\'água girada no cabeçalho', () {
      final result = convert('watermark.doc');
      final header = docxPartNames(result.docx)
          .firstWhere((n) => n.startsWith('word/header') && n.endsWith('.xml') &&
              docxPart(result.docx, n)!.contains('wps:wsp'));
      final wordArt = shapesOf(result.docx, header).single;
      expect(paragraphText(wordArt.descendantsNamed('w:txbxContent').single),
          'DRAFT CONTRACT');
      // 315° → 18 900 000 sessenta-milésimos de grau.
      expect(wordArt.descendantsNamed('a:xfrm').single.getAttribute('rot'), '18900000');
      // Preto a 50% de opacidade: misturado com o branco do papel.
      expect(wordArt.descendantsNamed('w:color').single.getAttribute('w:val'), '808080');
      expect(wordArt.descendantsNamed('w:rFonts').single.getAttribute('w:ascii'), 'Calibri');
      expect(anchorOf(wordArt).getAttribute('behindDoc'), '1');
      // A transparência real não sobrevive: isso é avisado.
      expect(result.warnings, [contains('WordArt')]);
    });
  });

  group('mapeamentos OfficeArt → DrawingML', () {
    final none = (String _) {};

    test('tipos de forma (MSOSPT) e deformações de WordArt', () {
      expect(presetGeometry(1), 'rect');
      expect(presetGeometry(3), 'ellipse');
      expect(presetGeometry(2), 'roundRect');
      expect(presetGeometry(20), 'line');
      expect(presetGeometry(13), 'rightArrow');
      expect(presetGeometry(66), 'leftArrow');
      expect(presetGeometry(32), 'straightConnector1');
      expect(presetGeometry(109), 'flowChartProcess');
      expect(presetGeometry(136), 'rect');
      expect(presetGeometry(0), isNull);
      expect(textWarp(136), ('textPlain', true));
      expect(textWarp(144), ('textArchUp', true));
      expect(textWarp(158), ('textDoubleWave1', true));
      expect(textWarp(175), ('textCanDown', true));
      expect(textWarp(30).$2, isFalse);
    });

    test('cores OfficeArtCOLORREF', () {
      expect(artColor(0x00FFCC99), '99CCFF');
      expect(artColor(0x0000FF00), '00FF00');
      expect(artColor(0x08000001), '000000'); // esquema: texto/linhas
      expect(artColor(0x100000F0, fillHex: 'ABCDEF'), 'ABCDEF');
      expect(artColor(0x01000003), isNull); // índice de paleta
    });

    test('linha: tracejado, composto, pontas e ausência', () {
      final ln = lineXml(
          const ArtProps({
            0x01C0: 0x000000FF,
            0x01CB: 25400,
            0x01CD: 1,
            0x01CE: 6,
            0x01D0: 4,
            0x01D1: 2,
            0x01D4: 2,
          }),
          none);
      expect(ln, contains('w="25400"'));
      expect(ln, contains('cmpd="dbl"'));
      expect(ln, contains('<a:srgbClr val="FF0000"/>'));
      expect(ln, contains('<a:prstDash val="dash"/>'));
      expect(ln, contains('<a:headEnd type="oval"'));
      expect(ln, contains('<a:tailEnd type="stealth" w="lg"'));
      // fUseLine + fLine = 0 → sem contorno.
      expect(lineXml(const ArtProps({0x01FF: 0x80000}), none),
          '<a:ln><a:noFill/></a:ln>');
    });

    test('preenchimento: sólido com opacidade, ausente e gradiente avisado', () {
      expect(fillXml(const ArtProps({0x0181: 0x00336699, 0x0182: 0x8000}), none),
          '<a:solidFill><a:srgbClr val="996633"><a:alpha val="50000"/></a:srgbClr></a:solidFill>');
      expect(fillXml(const ArtProps({0x01BF: 0x100000}), none), '<a:noFill/>');
      final lost = <String>[];
      final gradient = fillXml(const ArtProps({0x0180: 7, 0x0181: 0xFF}), lost.add);
      expect(gradient, startsWith('<a:gradFill'));
      expect(lost, [contains('gradiente')]);
    });

    test('retângulo arredondado: raio convertido sem aviso', () {
      final lost = <String>[];
      final xml = presetGeometryXml(
          'roundRect', 2, const ArtProps({0x0147: 5400}), lost.add);
      expect(xml, contains('<a:gd name="adj" fmla="val 25000"/>'));
      expect(lost, isEmpty);
      presetGeometryXml('star5', 12, const ArtProps({0x0147: 3000}), lost.add);
      expect(lost, [contains('ajustes de geometria')]);
    });

    test('rotação: âncora trocada entre 45° e 135° e entre 225° e 315°', () {
      expect(anchorIsSwapped(0), isFalse);
      expect(anchorIsSwapped(45), isTrue);
      expect(anchorIsSwapped(90), isTrue);
      expect(anchorIsSwapped(135), isFalse);
      expect(anchorIsSwapped(270), isTrue);
      expect(anchorIsSwapped(315), isFalse);
      expect(xfrmXml(10, 20, rotation: 90, flipH: true),
          '<a:xfrm rot="5400000" flipH="1"><a:off x="0" y="0"/><a:ext cx="10" cy="20"/></a:xfrm>');
    });
  });

  test('fixtures novas passam no validador e no importador do editor', () {
    for (final name in [
      _wordMac,
      'footnote.doc',
      'test-fields.doc',
      'WithArtShapes.doc',
      'watermark.doc',
      'saved-by-table.doc',
    ]) {
      final docx = convert(name).docx;
      expect(DocxValidator.validate(docx), isEmpty, reason: name);
      expect(() => OfficeDocxCodec(schema: schema).import(docx), returnsNormally,
          reason: name);
    }
  });
}
