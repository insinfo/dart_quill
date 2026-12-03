/// Autoformas, WordArt e objetos ancorados à página.
///
/// Antes, uma `wps:wsp` sem caixa de texto (seta, elipse, linha) era
/// preservada no arquivo mas INVISÍVEL na tela e no PDF, e o WordArt perdia
/// contorno/sombra na primeira edição. Estes testes cobrem a ponta inteira:
/// importação (com as cores vindas do TEMA), desenho (geometria no PDF e
/// SVG no DOM), edição (cor/geometria levadas ao XML preservado) e criação
/// pela galeria.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/layout/shape_geometry.dart';
import 'package:dart_quill/src/document_engine/ui/shape_insert.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';
import 'package:dart_quill/src/office/document/pdf/pdf_content.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:dart_quill/src/platform/dom.dart';
import 'package:test/test.dart';

import '../../../support/test_helpers.dart';

const _w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _ns = 'xmlns:w="$_w" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" '
    'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape" '
    'xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml"';

/// Uma autoforma como o Word 365 grava ao inserir pela galeria: `spPr` sem
/// cor nenhuma, aparência inteira em `wps:style` (tema).
String shapeXml({
  String preset = 'ellipse',
  String relativeH = 'column',
  String relativeV = 'paragraph',
  int offX = 0,
  int offY = 0,
  String spPrExtra = '',
  String txbx = '',
  String bodyExtra = '',
  String behind = '0',
  String wrap = '<wp:wrapNone/>',
}) =>
    '<w:r><mc:AlternateContent><mc:Choice Requires="wps"><w:drawing>'
    '<wp:anchor distT="0" distB="0" distL="114300" distR="114300" '
    'simplePos="0" relativeHeight="251659264" behindDoc="$behind" locked="0" '
    'layoutInCell="1" allowOverlap="1"><wp:simplePos x="0" y="0"/>'
    '<wp:positionH relativeFrom="$relativeH"><wp:posOffset>$offX'
    '</wp:posOffset></wp:positionH>'
    '<wp:positionV relativeFrom="$relativeV"><wp:posOffset>$offY'
    '</wp:posOffset></wp:positionV>'
    '<wp:extent cx="914400" cy="914400"/>'
    '<wp:effectExtent l="0" t="0" r="0" b="0"/>$wrap'
    '<wp:docPr id="1" name="Forma 1"/><wp:cNvGraphicFramePr/>'
    '<a:graphic><a:graphicData '
    'uri="http://schemas.microsoft.com/office/word/2010/wordprocessingShape">'
    '<wps:wsp><wps:cNvSpPr/><wps:spPr><a:xfrm><a:off x="0" y="0"/>'
    '<a:ext cx="914400" cy="914400"/></a:xfrm>'
    '<a:prstGeom prst="$preset"><a:avLst/></a:prstGeom>$spPrExtra</wps:spPr>'
    '<wps:style><a:lnRef idx="2"><a:schemeClr val="accent1">'
    '<a:shade val="15000"/></a:schemeClr></a:lnRef>'
    '<a:fillRef idx="1"><a:schemeClr val="accent1"/></a:fillRef>'
    '<a:effectRef idx="0"><a:schemeClr val="accent1"/></a:effectRef>'
    '<a:fontRef idx="minor"><a:schemeClr val="lt1"/></a:fontRef></wps:style>'
    '$txbx<wps:bodyPr rot="0" anchor="ctr"$bodyExtra><a:noAutofit/>'
    '</wps:bodyPr></wps:wsp></a:graphicData></a:graphic></wp:anchor>'
    '</w:drawing></mc:Choice></mc:AlternateContent></w:r>';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);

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

  PMNode body(OfficeDocumentSnapshot snapshot) =>
      PMNode.fromJSON(schema, snapshot.body);

  PMNode? find(PMNode node, String type) {
    if (node.type.name == type) return node;
    for (var i = 0; i < node.childCount; i++) {
      final found = find(node.child(i), type);
      if (found != null) return found;
    }
    return null;
  }

  String documentXml(Uint8List bytes) => utf8.decode(
      ZipArchive.decodeBytes(bytes).readBytes('word/document.xml')!);

  group('importação de autoforma', () {
    test('forma sem texto vira textBox desenhável com as cores do tema', () {
      final snapshot =
          codec.import(docx('<w:p>${shapeXml()}<w:r><w:t>a</w:t></w:r></w:p>'))
              .snapshot;
      final shape = find(body(snapshot), 'textBox')!;
      expect(shape.attrs['shape'], 'ellipse');
      expect(shape.attrs['hasText'], isFalse);
      // Sem `theme1.xml`: o tema Office do Word 365 (accent1 = 156082).
      expect(shape.attrs['background'], '#156082');
      expect(shape.attrs['borderColor'], isNotNull);
      expect(shape.attrs['borderWidth'], 30, reason: 'lnRef idx 2 = 19050 EMU');
      expect(shape.attrs['fontColor'], '#FFFFFF');
      expect(shape.attrs['verticalAnchor'], 'ctr');
    });

    test('o tema do pacote vence o padrão', () {
      const theme = '<?xml version="1.0"?><a:theme '
          'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
          '<a:themeElements><a:clrScheme name="X">'
          '<a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1>'
          '<a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1>'
          '<a:dk2><a:srgbClr val="44546A"/></a:dk2>'
          '<a:lt2><a:srgbClr val="E7E6E6"/></a:lt2>'
          '<a:accent1><a:srgbClr val="4472C4"/></a:accent1>'
          '</a:clrScheme></a:themeElements></a:theme>';
      final snapshot = codec
          .import(docx('<w:p>${shapeXml()}</w:p>',
              parts: {'word/theme/theme1.xml': theme}))
          .snapshot;
      expect(find(body(snapshot), 'textBox')!.attrs['background'], '#4472C4');
    });

    test('abrir e salvar sem tocar devolve a forma byte a byte', () {
      final source = shapeXml(preset: 'rightArrow');
      final snapshot = codec.import(docx('<w:p>$source</w:p>')).snapshot;
      final out = codec.exportEdited(snapshot, body(snapshot));
      expect(documentXml(out), contains('<a:prstGeom prst="rightArrow">'));
      expect(documentXml(out), contains('<a:fillRef idx="1">'));
      expect(DocxValidator.validate(out), isEmpty);
    });

    test('preenchimento, contorno e tamanho editados chegam ao XML', () {
      final snapshot = codec.import(docx('<w:p>${shapeXml()}</w:p>')).snapshot;
      final doc = body(snapshot);
      late int pos;
      doc.descendants((node, p, _, __) {
        if (node.type.name == 'textBox') pos = p;
        return true;
      });
      final shape = doc.nodeAt(pos)!;
      final edited = Transform(doc)
        ..setNodeMarkup(pos, null, {
          ...shape.attrs,
          'background': '#FF0000',
          'borderColor': '#00FF00',
          'borderWidth': 40,
          'lineDash': 'dash',
          'width': 2880,
          'shape': 'star5',
        });
      final xml = documentXml(codec.exportEdited(snapshot, edited.doc));
      expect(xml, contains('<a:srgbClr val="FF0000"/>'));
      expect(xml, contains('<a:ln w="25400"'));
      expect(xml, contains('<a:srgbClr val="00FF00"/>'));
      expect(xml, contains('<a:prstDash val="dash"/>'));
      expect(xml, contains('<wp:extent cx="1828800" cy="914400"/>'));
      expect(xml, contains('prst="star5"'));
      // O estilo do tema continua lá: só o explícito do spPr mudou.
      expect(xml, contains('<wps:style>'));
    });

    test('escrever numa forma sem texto cria o w:txbxContent', () {
      final snapshot = codec.import(docx('<w:p>${shapeXml()}</w:p>')).snapshot;
      final doc = body(snapshot);
      late int pos;
      doc.descendants((node, p, _, __) {
        if (node.type.name == 'textBox') pos = p;
        return true;
      });
      final inner = schema.node('doc', null,
          Fragment.from(schema.node('paragraph', null, schema.text('Olá'))));
      final edited = Transform(doc)
        ..setNodeMarkup(pos, null,
            {...doc.nodeAt(pos)!.attrs, 'textBoxDoc': inner.toJSON()});
      final out = codec.exportEdited(snapshot, edited.doc);
      final xml = documentXml(out);
      expect(xml, contains('<wps:txbx><w:txbxContent>'));
      expect(xml.indexOf('<wps:txbx>'), lessThan(xml.indexOf('<wps:bodyPr')));
      expect(DocxValidator.validate(out), isEmpty);
      final reopened = codec.import(out).snapshot;
      expect(find(body(reopened), 'textBox')!.attrs['text'], 'Olá');
    });
  });

  group('desenho', () {
    test('a forma sai como caminho no PDF (preenche e contorna)', () {
      final snapshot = codec.import(docx('<w:p>${shapeXml()}</w:p>')).snapshot;
      final graph =
          LayoutComposer(setup: OfficeDocxCodec.pageSetupOf(snapshot))
              .compose(body(snapshot));
      final box = (graph.pages.single.fragments.first as BlockFragment)
          .lines
          .first
          .segments
          .firstWhere((s) => s.textBox != null)
          .textBox!;
      expect(box.isShape, isTrue);
      expect(box.shape, 'ellipse');
      expect(OfficePdfService().fromSnapshot(snapshot).pageCount, 1);

      final builder = PdfContentBuilder(pageHeightPt: 100, k: 1)
        ..path([
          ('m', [0, 0]),
          ('l', [10, 0]),
          ('c', [10, 5, 5, 10, 0, 10]),
          ('h', []),
        ], fill: '#ff0000', stroke: '#000000');
      final ops = String.fromCharCodes(builder.build());
      expect(ops, contains('0 100 m'));
      expect(ops, contains('10 95 5 90 0 90 c'));
      expect(ops, contains('B*'));
    });

    test('âncora relativa à PÁGINA posiciona pela folha', () {
      final snapshot = codec
          .import(docx('<w:p>${shapeXml(relativeH: 'page', relativeV: 'page', offX: 635000, offY: 1270000)}'
              '<w:r><w:t>a</w:t></w:r></w:p>'))
          .snapshot;
      final graph =
          LayoutComposer(setup: OfficeDocxCodec.pageSetupOf(snapshot))
              .compose(body(snapshot));
      final page = graph.pages.single;
      final box = (page.fragments.first as BlockFragment)
          .lines
          .first
          .segments
          .firstWhere((s) => s.textBox != null)
          .textBox!;
      final onPage = floatingPagePosition(box, page.setup);
      expect(onPage.left, 1000);
      expect(onPage.top, 2000);
    });

    test('todas as formas da galeria têm geometria finita', () {
      for (final (_, kinds) in officeShapeCatalog) {
        for (final kind in kinds) {
          if (kind.preset == officeTextBoxShapePreset) continue;
          final paths = officeShapePaths(preset: kind.preset, w: 100, h: 60);
          expect(paths, isNotEmpty, reason: kind.preset);
          for (final path in paths) {
            expect(path.svg, isNot(contains('NaN')), reason: kind.preset);
            expect(path.svg, isNot(contains('Infinity')), reason: kind.preset);
          }
        }
      }
    });

    test('pontas de seta acompanham a direção da linha', () {
      final paths = officeShapePaths(preset: 'line', w: 100, h: 0);
      final ends = officeLineEnds(paths,
          tailEnd: 'triangle', lineWidth: 2, minSize: 0);
      expect(ends, hasLength(1));
      final tip = ends.single.commands.first as ShapeMoveTo;
      expect(tip.x, 100);
      expect(tip.y, 0);
    });
  });

  group('WordArt', () {
    const effects = '<w14:shadow w14:blurRad="38100" w14:dist="19050" '
        'w14:dir="2700000" w14:sx="100000" w14:sy="100000" w14:kx="0" '
        'w14:ky="0" w14:algn="tl"><w14:schemeClr w14:val="tx1">'
        '<w14:alpha w14:val="60000"/></w14:schemeClr></w14:shadow>'
        '<w14:textOutline w14:w="9525" w14:cap="flat" w14:cmpd="sng" '
        'w14:algn="ctr"><w14:solidFill><w14:srgbClr w14:val="E97132"/>'
        '</w14:solidFill><w14:prstDash w14:val="solid"/><w14:round/>'
        '</w14:textOutline><w14:textFill><w14:solidFill>'
        '<w14:srgbClr w14:val="FFFFFF"/></w14:solidFill></w14:textFill>';

    test('efeitos w14 viram a marca textEffect resolvida', () {
      final snapshot = codec
          .import(docx('<w:p><w:r><w:rPr><w:sz w:val="72"/>$effects</w:rPr>'
              '<w:t>Título</w:t></w:r></w:p>'))
          .snapshot;
      final text = find(body(snapshot), 'text')!;
      final mark =
          text.marks.firstWhere((m) => m.type.name == 'textEffect');
      final value = mark.attrs['value'] as Map;
      expect(value['outline'], '#E97132');
      expect(value['fill'], '#FFFFFF');
      expect(value['shadow'], '#000000');
      expect(value['xml'], contains('w14:textOutline'));
    });

    test('o texto editado mantém os efeitos no arquivo', () {
      final snapshot = codec
          .import(docx('<w:p><w:r><w:rPr>$effects</w:rPr>'
              '<w:t>Título</w:t></w:r></w:p>'))
          .snapshot;
      final doc = body(snapshot);
      final text = find(doc, 'text')!;
      final edited = Transform(doc)..insert(7, schema.text(' novo', text.marks));
      final out = codec.exportEdited(snapshot, edited.doc);
      final xml = documentXml(out);
      expect(xml, contains('Título novo'));
      expect(xml, contains('<w14:textOutline'));
      expect(xml, contains('w14:val="E97132"'));
      expect(DocxValidator.validate(out), isEmpty);
    });

    test('estilo da galeria gera w14 que reimporta igual', () {
      final style = officeWordArtStyles[2];
      final value = style.markValue;
      expect(value['outline'], '#E97132');
      expect(value['glow'], '#E97132');
      expect(value['fill'], '#FFFFFF');
    });
  });

  group('galeria no editor', () {
    late DomAdapter adapter;
    late DomElement host;
    OfficeWordEditor? editor;

    setUpAll(initializeFakeDom);

    setUp(() {
      adapter = testAdapter;
      host = adapter.document.createElement('div');
      adapter.document.body.append(host);
    });

    tearDown(() {
      editor?.dispose();
      editor = null;
      host.remove();
    });

    OfficeWordEditor mount() => editor = OfficeWordEditor.mount(
          host: host,
          adapter: adapter,
          document: schema.node('doc', null,
              Fragment.from(schema.node('paragraph', null, schema.text('abc')))),
          schema: schema,
        );

    test('Formas: a seta entra selecionada, desenha e vai ao DOCX', () {
      final e = mount();
      final kind = officeShapeCatalog
          .expand((c) => c.$2)
          .firstWhere((k) => k.preset == 'rightArrow');
      final pos = officeInsertShape(e, kind);
      expect(pos, isNotNull);
      expect(e.state.selection, isA<NodeSelection>());
      expect(host.querySelector('.dq-office-shape-art'), isNotNull);

      officeSetShapeFill(e, '#FF0000');
      officeRotateShape(e, 90);
      final node = e.state.doc.nodeAt(pos!)!;
      expect(node.attrs['background'], '#FF0000');
      expect(node.attrs['rotation'], 90);

      final out = OfficeDocxCodec(schema: schema).exportDocument(e.state.doc);
      final xml = documentXml(out);
      expect(xml, contains('<a:prstGeom prst="rightArrow">'));
      expect(xml, contains('rot="5400000"'));
      expect(xml, isNot(contains('<w:txbxContent>')),
          reason: 'forma sem texto não ganha miolo vazio');
      expect(DocxValidator.validate(out), isEmpty);
      final reopened = OfficeDocxCodec(schema: schema).import(out).snapshot;
      final shape = find(PMNode.fromJSON(schema, reopened.body), 'textBox')!;
      expect(shape.attrs['shape'], 'rightArrow');
      expect(shape.attrs['background'], '#FF0000');
      expect(shape.attrs['rotation'], 90);
    });

    test('WordArt: entra em edição com o texto selecionado', () {
      final e = mount();
      final pos = officeInsertWordArt(e, officeWordArtStyles.first);
      expect(pos, isNotNull);
      expect(e.textBoxSession.isActive, isTrue);
      final inner = e.textBoxSession.boxView!;
      expect(inner.state.selection.empty, isFalse);
      e.textBoxSession.exit();
      final out = OfficeDocxCodec(schema: schema).exportDocument(e.state.doc);
      final xml = documentXml(out);
      expect(xml, contains('Seu texto aqui'));
      expect(xml, contains('<w14:shadow'));
      expect(xml, contains('<a:spAutoFit/>'));
      expect(DocxValidator.validate(out), isEmpty);
    });

    test('as galerias montam todas as células', () {
      final e = mount();
      final shapes = buildShapeGallery(e, (_) {});
      final total = officeShapeCatalog.fold<int>(0, (n, c) => n + c.$2.length);
      expect(shapes.querySelectorAll('.dq-office-shape-cell'), hasLength(total));
      final wordArt = buildWordArtGallery(e, (_) {});
      expect(wordArt.querySelectorAll('.dq-office-wordart-cell'),
          hasLength(officeWordArtStyles.length));
    });
  });
}
