/// Fase 2 — clipboard: recortar, copiar e colar pelo MODELO.
///
/// O invariante central é o round-trip interno: copiar um recorte e colá-lo
/// de volta tem de reconstruir a árvore EXATA, inclusive quando o recorte
/// começa e termina no meio de parágrafos. É o que separa um clipboard de
/// editor de um "copiar o texto que aparece".
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:dart_quill/src/document_engine/history/history.dart' as history;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/platform/dom.dart';

import '../../../support/fake_dom.dart';
import '../../../support/test_helpers.dart';

void main() {
  final schema = officeQuillSchema();
  const clipboard = OfficeClipboard();

  PMNode paragraph(String text, [List<Mark>? marks]) =>
      schema.node('paragraph', null, Fragment.from([schema.text(text, marks)]));

  PMNode docOf(List<PMNode> blocks) =>
      schema.node('doc', null, Fragment.from(blocks));

  group('serialização', () {
    test('o HTML carrega o recorte para a volta sem perda', () {
      final slice = Slice(Fragment.from([paragraph('alpha')]), 0, 0);
      final payload = clipboard.serialize(slice);
      expect(payload.html, contains(officeSliceAttribute));
      expect(payload.text, 'alpha');
    });

    test('marcas viram tags reconhecíveis por outros programas', () {
      final bold = schema.marks['bold']!.create();
      final slice = Slice(
          Fragment.from([
            paragraph('forte', [bold])
          ]),
          0,
          0);
      expect(clipboard.serialize(slice).html, contains('<strong>forte'));
    });

    test('link leva o href', () {
      final link = schema.marks['link']!.create({'href': 'https://x.dev'});
      final slice = Slice(
          Fragment.from([
            paragraph('ir', [link])
          ]),
          0,
          0);
      expect(clipboard.serialize(slice).html, contains('href="https://x.dev"'));
    });

    test('heading vira h1..h6', () {
      final slice = Slice(
          Fragment.from([
            schema.node(
                'heading', {'level': 2}, Fragment.from([schema.text('t')]))
          ]),
          0,
          0);
      expect(clipboard.serialize(slice).html, contains('<h2>t</h2>'));
    });

    test('texto com < e & é escapado', () {
      final slice = Slice(Fragment.from([paragraph('a < b & c')]), 0, 0);
      final html = clipboard.serialize(slice).html;
      expect(html, contains('a &lt; b &amp; c'));
      expect(clipboard.serialize(slice).text, 'a < b & c');
    });

    test('vários blocos viram várias linhas no texto puro', () {
      final slice =
          Slice(Fragment.from([paragraph('um'), paragraph('dois')]), 0, 0);
      expect(clipboard.serialize(slice).text, 'um\ndois');
    });
  });

  group('listas no HTML externo', () {
    String external(Slice slice) => clipboard.serialize(slice).html.replaceFirst(
        RegExp(r' data-dq-office-slice="[^"]*"'), '');
    test('sublistas são itens separados, com tipo e nível preservados', () {
      final slice = clipboard.parse(schema: schema, html:
          '<ol><li>Primeiro <strong>item</strong><ol type="a">'
          '<li>Alfa</li><li>Beta</li></ol></li><li>Segundo</li></ol>'
          '<p>Separador</p><ul><li>Marcador</li></ul>')!;
      expect(slice.content.content.map((n) => n.textContent),
          ['Primeiro item', 'Alfa', 'Beta', 'Segundo', 'Separador', 'Marcador']);
      expect(slice.content.content.take(4).map((n) => n.attrs['indent']), [0, 1, 1, 0]);
      expect(slice.content.child(1).attrs['style']['numFmt'], 'lowerLetter');
      expect(slice.content.firstChild!.lastChild!.marks.any((m) => m.type.name == 'bold'), isTrue);
      expect(clipboard.serialize(slice).text,
          '1. Primeiro item\n\ta. Alfa\n\tb. Beta\n2. Segundo\nSeparador\n• Marcador');
      final html = external(slice);
      expect(html, contains('<ol type="a">'));
      expect(clipboard.parse(html: html, schema: schema)!.content.eq(slice.content), isTrue);
    });

    test('listas em células e itens vazios mantêm estrutura e formatação', () {
      final slice = clipboard.parse(schema: schema, html:
          '<table><tr><td><ol type="I"><li style="text-align:right">Um</li>'
          '<li></li><li>Três</li></ol></td></tr></table>')!;
      final items = slice.content.firstChild!.firstChild!.firstChild!;
      expect(items.childCount, 3);
      expect(items.child(1).textContent, isEmpty);
      expect(items.child(0).attrs['align'], 'right');
      expect(clipboard.serialize(slice).text, 'I. Um\nII. \nIII. Três');
      expect(clipboard.parse(html: external(slice), schema: schema)!.content.eq(slice.content), isTrue);
    });

    test('sublista mista não avança contador do pai e parágrafo reinicia lista', () {
      final slice = clipboard.parse(schema: schema, html:
          '<ol><li>A<ul><li>Nota</li></ul></li><li>B</li></ol>'
          '<p>Intervalo</p><ol><li>C</li></ol>')!;
      expect(clipboard.serialize(slice).text, '1. A\n\t• Nota\n2. B\nIntervalo\n1. C');
      expect(clipboard.parse(html: external(slice), schema: schema)!.content.eq(slice.content), isTrue);
    });
  });

  group('tabelas no HTML externo', () {
    Slice parse(String html) => clipboard.parse(html: html, schema: schema)!;
    String external(Slice slice) => clipboard.serialize(slice).html.replaceFirst(
        RegExp(r' data-dq-office-slice="[^"]*"'), '');
    const merged = '<table><tr><th colspan="2">Cabeçalho</th></tr>'
        '<tr><td rowspan="2">Grupo</td><td>Primeiro</td></tr>'
        '<tr><td>Segundo</td></tr></table>';

    test('CSS fills normalize to RGB without invalid OOXML color values', () {
      for (final entry in {
        'yellow': 'FFFF00', '#fc0': 'FFCC00', '#123aef': '123AEF',
        'rgb(100%, 0%, 50%)': 'FF0080', 'RGB(20, 100, 200)': '1464C8',
        'rgba(20,100,200,1)': '1464C8', 'rebeccapurple': '663399',
      }.entries) {
        final cell = parse('<table><tr><td style="background-color:${entry.key}">A</td></tr></table>')
            .content.child(0).child(0).child(0);
        expect((cell.attrs['word'] as Map)['shading']['fill'], entry.value,
            reason: entry.key);
      }
      for (final value in ['transparent', 'rgba(1,2,3,0)', 'invalidcolor']) {
        final cell = parse('<table><tr><td style="background-color:$value">A</td></tr></table>')
            .content.child(0).child(0).child(0);
        expect(cell.attrs['word']['shading'], isNull, reason: value);
      }
    });

    test('HTML vertical alignment defaults and row inheritance survive DOCX', () {
      final slice = parse('<table><tbody style="vertical-align:bottom">'
          '<tr><td>A</td><td style="vertical-align:TOP !important" valign="bottom">B</td></tr>'
          '<tr valign="top"><td>C</td><td style="vertical-align:middle">D</td></tr>'
          '</tbody><tbody><tr><th>E</th><td>F</td></tr></tbody></table>');
      void verify(PMNode table) {
        final expected = ['bottom', 'top', 'top', 'center', 'center', 'center'];
        var i = 0;
        table.forEach((row, _, __) => row.forEach((cell, _, __) {
          expect(cell.attrs['word']['vAlign'], expected[i++]);
        }));
      }
      verify(slice.content.child(0));
      verify(parse(external(slice)).content.child(0));
      final codec = OfficeDocxCodec(schema: schema);
      final loaded = PMNode.fromJSON(schema, codec.import(codec.exportDocument(
          schema.node('doc', null, slice.content))).snapshot.body);
      verify(loaded.child(0));
    });

    test('copy declares native top alignment without relying on HTML default', () {
      final table = schema.node('table', null, Fragment.from(schema.node('tableRow', null,
          Fragment.from(schema.node('tableCell', null, Fragment.from(paragraph('Topo')))))));
      final slice = Slice(Fragment.from(table), 0, 0);
      final html = external(slice);
      expect(html, contains('vertical-align:top'));
      expect(parse(html).content.child(0).child(0).child(0).attrs['word']['vAlign'], 'top');
      expect(clipboard.parse(html: clipboard.serialize(slice).html, schema: schema)!
          .content.child(0).eq(table), isTrue);
    });

    test('nested tables do not inherit the outer cell alignment', () {
      final slice = parse('<table><tr><td rowspan="2" valign="bottom">Externa'
          '<table><tr><td>Interna</td></tr></table></td><td>A</td></tr>'
          '<tr><td>B</td></tr></table>');
      for (final table in [slice.content.child(0), parse(external(slice)).content.child(0)]) {
        final outer = table.child(0).child(0);
        expect(outer.attrs['word']['vAlign'], 'bottom');
        expect(table.child(1).child(0).attrs['word']['vAlign'], 'bottom');
        expect(outer.child(1).child(0).child(0).attrs['word']['vAlign'], 'center');
      }
    });

    test('shading, grid spans and vertical alignment survive DOCX export', () async {
      final slice = parse('<table width="400"><tr>'
          '<td colspan="2" rowspan="2" style="background-color: yellow; vertical-align: bottom">Mesclada</td>'
          '<td style="background-color: rgb(20, 100, 200); vertical-align: middle">Azul</td></tr>'
          '<tr><td bgcolor="#0f0" valign="top">Verde</td></tr></table>');
      final doc = schema.node('doc', null, slice.content);
      final codec = OfficeDocxCodec(schema: schema);
      void verify(List<int> bytes) {
        final restored = PMNode.fromJSON(schema,
            codec.import(Uint8List.fromList(bytes)).snapshot.body);
        final table = restored.child(0);
        final tableWord = table.attrs['word'] as Map;
        expect(tableWord['layout'], 'fixed');
        expect(tableWord['width'], {'type': 'dxa', 'value': 6000});
        expect(tableWord['borders']['insideV']['val'], 'single');
        expect(tableWord['borders']['top']['sizeEighths'], 6);
        expect(table.child(0).child(0).attrs['word']['width']['value'], 4000);
        expect(table.child(0).child(1).attrs['word']['width']['value'], 2000);
        final a = table.child(0).child(0).attrs['word'] as Map;
        final b = table.child(0).child(1).attrs['word'] as Map;
        final c = table.child(1).child(1).attrs['word'] as Map;
        expect(a['gridSpan'], 2);
        expect(a['vMerge'], 'restart');
        expect(a['vAlign'], 'bottom');
        expect((a['shading'] as Map)['fill'].toString().toUpperCase(), 'FFFF00');
        expect((b['shading'] as Map)['fill'].toString().toUpperCase(), '1464C8');
        expect(b['vAlign'], 'center');
        expect((c['shading'] as Map)['fill'].toString().toUpperCase(), '00FF00');
        expect(c['vAlign'], 'top');
        final continued = table.child(1).child(0).attrs['word'] as Map;
        expect(continued['gridSpan'], 2);
        expect(continued['vMerge'], 'continue');
        expect(restored.textContent, doc.textContent);
      }
      verify(codec.exportDocument(doc));
      final base = codec.exportDocument(docOf([paragraph('original')]));
      final source = codec.import(base).snapshot;
      verify(await codec.exportEditedFromDocxAsync(base, source.sourceMap, doc));
    });

    test('células, cabeçalhos e mesclagens sobrevivem sem metadados privados', () {
      final slice = parse(merged);
      final table = slice.content.firstChild!;
      expect(table.type.name, 'table');
      expect(table.childCount, 3);
      expect(table.child(0).child(0).attrs['tag'], 'th');
      expect(table.child(0).child(0).attrs['cell']['colspan'], 2);
      expect(table.child(2).child(0).attrs['word']['vMerge'], 'continue');
      final html = external(slice);
      expect(html, contains('<th colspan="2" style="vertical-align:middle">'));
      expect(html, contains('<td rowspan="2" style="vertical-align:middle">'));
      expect(parse(html).content.eq(slice.content), isTrue);
      expect(clipboard.serialize(slice).text,
          'Cabeçalho\t\nGrupo\tPrimeiro\n\tSegundo');
    });

    test('células vazias e linha inteiramente coberta continuam estruturais', () {
      final slice = parse('<table><tr><td rowspan="2">A</td>'
          '<td rowspan="2"></td></tr><tr></tr></table>');
      final table = slice.content.firstChild!;
      expect(table.childCount, 2);
      expect(table.child(1).childCount, 2);
      expect(table.child(0).child(1).firstChild!.type.name, 'paragraph');
      expect(external(slice), contains('<tr></tr>'));
      expect(parse(external(slice)).content.eq(slice.content), isTrue);
      expect(clipboard.serialize(slice).text, 'A\t\n\t');
    });

    test('cabeçalho herda negrito e centro, mas respeita exceções CSS', () {
      final slice = parse('<table><tr><th>Produto</th>'
          '<th style="font-weight:normal;text-align:left">Valor</th></tr>'
          '<tr><td align="right">123</td><td><p style="text-align:center">Centro</p></td></tr></table>');
      final table = slice.content.firstChild!;
      final header = table.child(0).child(0).firstChild!;
      expect(header.attrs['align'], 'center');
      expect(header.firstChild!.marks.any((m) => m.type.name == 'bold'), isTrue);
      final custom = table.child(0).child(1).firstChild!;
      expect(custom.attrs['align'], 'left');
      expect(custom.firstChild!.marks.any((m) => m.type.name == 'bold'), isFalse);
      expect(table.child(1).child(0).firstChild!.attrs['align'], 'right');
      expect(table.child(1).child(1).firstChild!.attrs['align'], 'center');
      expect(parse(external(slice)).content.eq(slice.content), isTrue);
    });

    test('alinhamento de parágrafos mantém herança, prioridade e blocos vazios', () {
      final slice = parse('<div style="text-align:right">Solto<p>Herdado</p>'
          '<p align="left" style="text-align:center!important">Centro</p>'
          '<p style="text-align:inherit">Herdado 2</p><p></p>'
          '<div style="text-align:left"><p>Esquerda</p></div></div>');
      expect(slice.content.content.map((n) => n.attrs['align']),
          ['right', 'right', 'center', 'right', 'right', 'left']);
      expect(parse(external(slice)).content.eq(slice.content), isTrue);
      final table = parse('<table align="right"><tr><td>Texto</td></tr></table>').content.firstChild!;
      expect(table.child(0).child(0).firstChild!.attrs['align'], isNull);
    });

    for (final (value, twips) in [
      ('100px', 1500), ('40pt', 800), ('2.54cm', 1440),
      ('25.4mm', 1440), ('1in', 1440), ('100', 1500),
      ('100px !important', 1500),
    ]) {
      test('row height $value survives external HTML and DOCX', () {
        final slice = parse('<table><tr height="10" style="height:$value"><td>A</td><td>B</td></tr></table>');
        final row = slice.content.firstChild!.child(0);
        expect(row.attrs['word']['heightTwips'], twips);
        expect(row.attrs['word']['heightRule'], 'atLeast');
        final again = parse(external(slice));
        expect(again.content.firstChild!.child(0).attrs['word']['heightTwips'], twips);
        final codec = OfficeDocxCodec(schema: schema);
        final loaded = PMNode.fromJSON(schema, codec.import(codec.exportDocument(
            schema.node('doc', null, slice.content))).snapshot.body);
        expect(loaded.child(0).child(0).attrs['word']['heightTwips'], twips);
        expect(loaded.child(0).child(0).attrs['word']['heightRule'], 'atLeast');
      });
    }

    test('row height honors HTML attributes, cell minimums, exact Word rule and invalid values', () {
      final slice = parse('<table><tr height="80"><td>A</td></tr>'
          '<tr style="height:20px"><td height="100">B</td></tr>'
          '<tr style="height:20pt;mso-height-rule:exactly"><td height="100">C</td></tr>'
          '<tr height="100" style="height:auto"><td>D</td></tr>'
          '<tr style="height:50%"><td>E</td></tr>'
          '<tr style="height:-20px"><td>F</td></tr></table>');
      final table = slice.content.firstChild!;
      expect(table.child(0).attrs['word']['heightTwips'], 1200);
      expect(table.child(1).attrs['word']['heightTwips'], 1500);
      expect(table.child(2).attrs['word'], {'heightTwips': 400, 'heightRule': 'exact'});
      for (var i = 3; i < 6; i++) expect(table.child(i).attrs['word'], isNull);
      expect(external(slice), contains('mso-height-rule:exactly'));
      expect(parse(external(slice)).content.firstChild!.child(2).attrs['word'],
          {'heightTwips': 400, 'heightRule': 'exact'});
    });

    test('nested and merged table rows retain their own heights through external HTML', () {
      final slice = parse('<table><tr style="height:60pt"><td rowspan="2" height="200">A</td>'
          '<td><table><tr style="height:30pt"><td>Inner</td></tr></table></td></tr>'
          '<tr height="100"><td>B</td></tr></table>');
      final table = slice.content.firstChild!;
      expect(table.child(0).attrs['word']['heightTwips'], 1200,
          reason: 'a spanning cell must not impose its whole height on one row');
      expect(table.child(1).attrs['word']['heightTwips'], 1500);
      final again = parse(external(slice)).content.firstChild!;
      expect(again.child(0).attrs['word']['heightTwips'], 1200);
      expect(again.child(1).attrs['word']['heightTwips'], 1500);
      final inner = again.child(0).child(1).child(0);
      expect(inner.type.name, 'table');
      expect(inner.child(0).attrs['word']['heightTwips'], 600);
      expect(again.textContent, table.textContent);
    });

    test('unsized HTML tables retain content autofit through external HTML and DOCX', () {
      final slice = parse('<table><tr><td>A</td><td>Longer content</td></tr></table>');
      final table = slice.content.firstChild!;
      expect(table.attrs['word']['layout'], 'autofit');
      expect(table.attrs['word']['width'], {'type': 'auto', 'value': 0});
      expect(external(slice), contains('width:auto'));
      expect(parse(external(slice)).content.eq(slice.content), isTrue);
      final codec = OfficeDocxCodec(schema: schema);
      final loaded = PMNode.fromJSON(schema,
          codec.import(codec.exportDocument(schema.node('doc', null, slice.content))).snapshot.body);
      expect(loaded.child(0).attrs['word']['layout'], 'autofit');
      expect(loaded.child(0).attrs['word']['width']['type'], 'auto');
    });

    test('percentage table width remains relative while invalid percentages fall back to content', () {
      for (final percent in [50, 100]) {
        final slice = parse('<table width="$percent%"><tr><td>A</td><td>B</td></tr></table>');
        expect(slice.content.firstChild!.attrs['word']['width'], {'type': 'pct', 'value': percent * 50});
        expect(parse(external(slice)).content.eq(slice.content), isTrue);
      }
      for (final invalid in ['NaN%', 'Infinity%', '1e308%', '0%', '0.0001%']) {
        final table = parse('<table width="$invalid"><tr><td>A</td></tr></table>').content.firstChild!;
        expect(table.attrs['word']['width']['type'], 'auto');
      }
    });

    test('copying content autofit does not expose stale fixed column widths', () {
      final original = parse('<table width="400"><tr><td>A</td><td>B</td></tr></table>').content.firstChild!;
      final fitted = original.type.create({...original.attrs, 'word': {
        ...original.attrs['word'] as Map, 'layout': 'autofit', 'width': {'type': 'auto', 'value': 0}
      }}, original.content);
      final html = external(Slice(Fragment.from(fitted), 0, 0));
      expect(html, contains('width:auto'));
      expect(html, isNot(contains('<colgroup>')));
      expect(html, isNot(contains('width:150.0pt')));
      final pasted = parse(html).content.firstChild!;
      expect(pasted.attrs['word']['width']['type'], 'auto');
      expect(pasted.attrs['colWidths'], isNull);
    });

    test('cell widths preserve asymmetric and nested table grids', () {
      final slice = parse('<table style="width:500px"><tr>'
          '<td style="width:180px">Outside</td><td style="width:320px">'
          '<table style="width:240px"><tr><td width="80">A</td>'
          '<td width="160">B</td></tr></table></td></tr></table>');
      final outer = slice.content.firstChild!;
      expect(outer.attrs['colWidths'], [2700, 4800]);
      expect(outer.child(0).child(1).child(0).attrs['colWidths'], [1200, 2400]);
      expect(parse(external(slice)).content.eq(slice.content), isTrue);
      final absolute = parse('<table><tr><td width="100">A</td>'
          '<td style="width:120pt">B</td></tr></table>');
      expect(absolute.content.firstChild!.attrs['colWidths'], [1500, 2400]);
    });

    test('percentage and merged cell widths use the correct grid slots', () {
      final percent = parse('<table width="400"><tr><td width="25%">A</td>'
          '<td>B</td></tr></table>');
      expect(percent.content.firstChild!.attrs['colWidths'], [1500, 4500]);
      final invalid = parse('<table width="400"><tr><td width="NaN%">A</td>'
          '<td width="Infinity%">B</td></tr></table>');
      expect(invalid.content.firstChild!.attrs['colWidths'], [3000, 3000]);
      final merged = parse('<table width="400"><tr><td rowspan="2" width="100">A</td>'
          '<td colspan="2" width="300">B</td></tr><tr>'
          '<td width="100">C</td><td width="200">D</td></tr></table>');
      expect(merged.content.firstChild!.attrs['colWidths'], [1500, 1500, 3000]);
    });

    test('colgroup widths override conflicting cell width hints', () {
      final slice = parse('<table width="400"><colgroup><col width="100">'
          '<col width="300"></colgroup><tr><td width="200">A</td>'
          '<td width="200">B</td></tr></table>');
      expect(slice.content.firstChild!.attrs['colWidths'], [1500, 4500]);
    });

    test('largura total absoluta e colunas em twips são preservadas', () {
      final slice = parse('<table style="width:12.7cm"><tr><td>A</td><td>B</td></tr></table>');
      expect(slice.content.firstChild!.attrs['colWidths'], [3600, 3600]);
      expect(external(slice), contains('width:360.0pt'));
      expect(external(slice), contains('<td width="240" style="width:180.0pt;vertical-align:middle">'));
      expect(parse(external(slice)).content.eq(slice.content), isTrue);
      final node = slice.content.firstChild!;
      final mapped = schema.node('table', {'colWidths': [
        {'widthTwips': 3600}, {'width': 3600, 'unit': 'twips'}
      ]}, node.content);
      final html = external(Slice(Fragment.from([mapped]), 0, 0));
      expect(html, contains('width:360.0pt'));
      expect(parse(html).content.firstChild!.attrs['colWidths'], [3600, 3600]);
    });

    test('rowspan zero termina na seção de linhas e não invade o próximo tbody', () {
      final slice = parse('<table><tbody><tr><td rowspan="0">A</td><td>B</td></tr>'
          '<tr><td>C</td></tr></tbody><tbody><tr><td>D</td><td>E</td></tr></tbody></table>');
      final table = slice.content.firstChild!;
      expect(table.childCount, 3);
      expect(table.child(1).child(0).attrs['word']['vMerge'], 'continue');
      expect(table.child(2).child(0).textContent, 'D');
      expect(external(slice), contains('rowspan="2"'));
      expect(clipboard.serialize(slice).text, 'A\tB\n\tC\nD\tE');
    });

    test('tabela aninhada não vira linha da tabela externa', () {
      final slice = parse('<p>Antes</p><table><tr><td>A'
          '<table><tr><td>B</td></tr></table><p>C</p></td>'
          '<td>D</td></tr></table><p>Depois</p>');
      expect(slice.content.childCount, 3);
      final table = slice.content.child(1);
      expect(table.childCount, 1);
      expect(table.child(0).childCount, 2);
      expect(table.child(0).child(0).child(1).type.name, 'table');
      expect(parse(external(slice)).content.eq(slice.content), isTrue);
    });

    test('largura absoluta, fundo e alinhamento vertical sobrevivem', () {
      final slice = parse('<table border="0"><colgroup><col width="100">'
          '<col style="width:120pt"></colgroup><tr>'
          '<td style="background-color:#ffff00;vertical-align:middle">A</td>'
          '<td>B</td></tr></table>');
      final table = slice.content.firstChild!;
      expect(table.attrs['colWidths'], [1500, 2400]);
      expect(table.child(0).child(0).attrs['cell']['verticalAlign'], 'center');
      expect(external(slice), contains('background-color:#ffff00'));
      expect(parse(external(slice)).content.eq(slice.content), isTrue);
    });

    test('rowspan nativo exporta slots ocupados sem duplicar células', () {
      PMNode cell(String text, [Map<String, dynamic>? attrs]) => schema.node(
          'tableCell', attrs, Fragment.from([paragraph(text)]));
      final table = schema.node('table', null, Fragment.from([
        schema.node('tableRow', null, Fragment.from([
          cell('A', {'cell': {'rowspan': 2}}), cell('B')
        ])),
        schema.node('tableRow', null, Fragment.from([cell('C')]))
      ]));
      final slice = Slice(Fragment.from([table]), 0, 0);
      expect(external(slice), contains('<td rowspan="2" style="vertical-align:top"><p>A</p></td>'));
      expect(clipboard.serialize(slice).text, 'A\tB\n\tC');
      expect(parse(external(slice)).content.firstChild!.child(1).childCount, 2);
    });
  });

  group('formatação interoperável', () {
    String external(String html) => html.replaceFirst(
        RegExp(r' data-dq-office-slice="[^"]*"'), '');
    test('cor, realce, fonte, tamanho e espaçamento sobrevivem sem metadados internos', () {
      final marks = [
        schema.marks['bold']!.create(),
        schema.marks['color']!.create({'value': '#c00000'}),
        schema.marks['background']!.create({'value': '#ffff00'}),
        schema.marks['font']!.create({'value': 'Times New Roman'}),
        schema.marks['size']!.create({'value': '18'}),
        schema.marks['letterSpacing']!.create({'twips': -10}),
      ];
      final payload = clipboard.serialize(Slice(Fragment.from([paragraph('ação', marks)]), 0, 0));
      final html = external(payload.html);
      expect(html, contains('background-color:#ffff00'));
      expect(html, contains('color:#c00000'));
      final parsed = clipboard.parse(html: html, schema: schema)!;
      final restored = parsed.content.firstChild!.firstChild!.marks;
      dynamic value(String name, [String key = 'value']) => restored.firstWhere((m) => m.type.name == name).attrs[key];
      expect(value('color'), '#c00000');
      expect(value('background'), '#ffff00');
      expect(value('font'), 'Times New Roman');
      expect(double.parse(value('size') as String), 18);
      expect(value('letterSpacing', 'twips'), -10);
      expect(restored.any((m) => m.type.name == 'bold'), isTrue);
    });

    test('defaults do compositor e fonte herdada do parágrafo acompanham a cópia externa', () {
      final slice = Slice(Fragment.from([
        paragraph('padrão'),
        schema.node('paragraph', {'style': {'family': 'Georgia', 'sizePt': 20}}, Fragment.from([schema.text('herdado')])),
      ]), 0, 0);
      final payload = clipboard.serialize(slice, defaultFontFamily: 'Arial', defaultFontSizePt: 12);
      final parsed = clipboard.parse(html: external(payload.html), schema: schema)!;
      final first = parsed.content.child(0).firstChild!.marks;
      final second = parsed.content.child(1).firstChild!.marks;
      expect(first.firstWhere((m) => m.type.name == 'font').attrs['value'], 'Arial');
      expect(first.firstWhere((m) => m.type.name == 'size').attrs['value'], '12.0');
      expect(second.firstWhere((m) => m.type.name == 'font').attrs['value'], 'Georgia');
      expect(second.firstWhere((m) => m.type.name == 'size').attrs['value'], '20.0');
    });

    test('spans adjacentes continuam no mesmo parágrafo e estilos internos substituem os externos', () {
      final parsed = clipboard.parse(html: '<div style="font-family:Arial;color:#0070c0"><p><b>um<span style="font-weight:normal;color:#c00000">dois</span>três</b></p></div>', schema: schema)!;
      expect(parsed.content.childCount, 1);
      final p = parsed.content.firstChild!;
      expect(p.textContent, 'umdoistrês');
      expect(p.childCount, 3);
      expect(p.child(0).marks.any((m) => m.type.name == 'bold'), isTrue);
      expect(p.child(1).marks.any((m) => m.type.name == 'bold'), isFalse);
      expect(p.child(1).marks.firstWhere((m) => m.type.name == 'opaqueAttrs').attrs['attrs'], containsPair('wordBold', false));
      expect(p.child(1).marks.firstWhere((m) => m.type.name == 'color').attrs['value'], '#c00000');
      expect(p.child(2).marks.firstWhere((m) => m.type.name == 'color').attrs['value'], '#0070c0');
    });

    test('quebra manual sobrevive no texto puro e no HTML externo', () {
      final slice = Slice(Fragment.from([schema.node('paragraph', null, Fragment.from([
        schema.text('primeira'), schema.node('hardBreak'), schema.text('segunda'),
      ])), paragraph('terceira')]), 0, 0);
      final payload = clipboard.serialize(slice);
      expect(payload.text, 'primeira\nsegunda\nterceira');
      expect(payload.html, contains('primeira<br>segunda'));
      final parsed = clipboard.parse(html: external(payload.html), schema: schema)!;
      expect(parsed.content.childCount, 2);
      expect(parsed.content.firstChild!.child(1).type.name, 'hardBreak');
      expect(parsed.content.firstChild!.childCount, 3);
    });

    test('HTML externo aceita unidades CSS, realce do Word e índices sem importar scripts', () {
      final parsed = clipboard.parse(html: '<p style="font-size:24px;font-style:italic;mso-highlight:yellow">x<sup>2</sup><sub>3</sub><span style="vertical-align:baseline;text-decoration:underline line-through;letter-spacing:-0.5pt">y</span><script>alert(1)</script></p>', schema: schema)!;
      final p = parsed.content.firstChild!;
      expect(p.textContent, 'x23y');
      expect(p.firstChild!.marks.firstWhere((m) => m.type.name == 'size').attrs['value'], '18.0');
      expect(p.firstChild!.marks.firstWhere((m) => m.type.name == 'background').attrs['value'], 'yellow');
      expect(p.child(1).marks.firstWhere((m) => m.type.name == 'script').attrs['value'], 'super');
      expect(p.child(2).marks.firstWhere((m) => m.type.name == 'script').attrs['value'], 'sub');
      expect(p.child(3).marks.map((m) => m.type.name), containsAll(['underline', 'strike', 'letterSpacing']));
      final payload = clipboard.serialize(parsed);
      final again = clipboard.parse(html: external(payload.html), schema: schema)!.content.firstChild!;
      expect(again.child(1).marks.firstWhere((m) => m.type.name == 'script').attrs['value'], 'super');
      expect(again.child(2).marks.firstWhere((m) => m.type.name == 'script').attrs['value'], 'sub');
    });
  });

  group('round-trip interno', () {
    Slice roundTrip(Slice slice) {
      final payload = clipboard.serialize(slice);
      return clipboard.parse(
          html: payload.html, text: payload.text, schema: schema)!;
    }

    test('bloco inteiro volta idêntico', () {
      final slice =
          Slice(Fragment.from([paragraph('alpha'), paragraph('beta')]), 0, 0);
      expect(roundTrip(slice).toJSON(), slice.toJSON());
    });

    test('as MARCAS sobrevivem', () {
      final bold = schema.marks['bold']!.create();
      final italic = schema.marks['italic']!.create();
      final slice = Slice(
          Fragment.from([
            schema.node(
                'paragraph',
                null,
                Fragment.from([
                  schema.text('a', [bold]),
                  schema.text('b', [italic]),
                ]))
          ]),
          0,
          0);
      expect(roundTrip(slice).toJSON(), slice.toJSON());
    });

    test('recorte com bordas ABERTAS volta aberto', () {
      // Meio de um parágrafo até o meio do seguinte: openStart/openEnd = 1.
      final doc = docOf([paragraph('primeiro'), paragraph('segundo')]);
      final selection = TextSelection.create(doc, 4, 14);
      final slice = selection.content();
      expect(slice.openStart, 1);
      expect(slice.openEnd, 1);

      final back = roundTrip(slice);
      expect(back.openStart, slice.openStart,
          reason: 'colar meio parágrafo não pode virar bloco novo');
      expect(back.openEnd, slice.openEnd);
      expect(back.toJSON(), slice.toJSON());
    });

    test('atributos de bloco sobrevivem', () {
      final slice = Slice(
          Fragment.from([
            schema.node(
                'heading', {'level': 3}, Fragment.from([schema.text('titulo')]))
          ]),
          0,
          0);
      final back = roundTrip(slice);
      expect(back.content.child(0).attrs['level'], 3);
    });

    test('recorte corrompido cai para a leitura de HTML, não explode', () {
      final html = '<div $officeSliceAttribute="{lixo{">'
          '<p>ainda legivel</p></div>';
      final slice = clipboard.parse(html: html, schema: schema);
      expect(slice, isNotNull);
      expect(slice!.content.child(0).textContent, 'ainda legivel');
    });
  });

  group('HTML externo', () {
    Slice parseHtml(String html) =>
        clipboard.parse(html: html, schema: schema)!;

    test('parágrafos e headings viram os nós certos', () {
      final slice = parseHtml('<h1>Titulo</h1><p>Corpo</p>');
      expect(slice.content.child(0).type.name, 'heading');
      expect(slice.content.child(0).attrs['level'], 1);
      expect(slice.content.child(1).type.name, 'paragraph');
    });

    test('b/i/u/s viram as marcas do schema', () {
      final slice = parseHtml('<p><b>a</b><i>b</i><u>c</u><s>d</s></p>');
      final names = [
        for (var i = 0; i < slice.content.child(0).childCount; i++)
          slice.content.child(0).child(i).marks.single.type.name
      ];
      expect(names, ['bold', 'italic', 'underline', 'strike']);
    });

    test('marcas aninhadas se acumulam', () {
      final slice = parseHtml('<p><b><i>ambos</i></b></p>');
      final names =
          slice.content.child(0).child(0).marks.map((m) => m.type.name);
      expect(names, containsAll(['bold', 'italic']));
    });

    test('link sem href não vira marca (não inventa destino)', () {
      final slice = parseHtml('<p><a>sem destino</a></p>');
      expect(slice.content.child(0).child(0).marks, isEmpty);
    });

    test('container desconhecido é atravessado, não descartado', () {
      final slice = parseHtml('<div><section><p>fundo</p></section></div>');
      expect(slice.content.child(0).textContent, 'fundo');
    });

    test('texto solto vira parágrafo em vez de conteúdo órfão', () {
      final slice = parseHtml('<div>solto</div>');
      expect(slice.content.child(0).type.name, 'paragraph');
      expect(slice.content.child(0).textContent, 'solto');
    });

    test('blockquote e pre são reconhecidos', () {
      final slice = parseHtml('<blockquote>c</blockquote><pre>d</pre>');
      expect(slice.content.child(0).type.name, 'blockquote');
      expect(slice.content.child(1).type.name, 'codeBlock');
    });
  });

  group('texto puro', () {
    test('cada linha vira um parágrafo', () {
      final slice = clipboard.parse(text: 'um\ndois\ntres', schema: schema)!;
      expect(slice.content.childCount, 3);
      expect(slice.content.child(2).textContent, 'tres');
    });

    test('CRLF do Windows não deixa \\r no texto', () {
      final slice = clipboard.parse(text: 'um\r\ndois', schema: schema)!;
      expect(slice.content.child(0).textContent, 'um');
      expect(slice.content.child(1).textContent, 'dois');
    });

    test('nada aproveitável devolve null em vez de bloco vazio', () {
      expect(clipboard.parse(schema: schema), isNull);
      expect(clipboard.parse(html: '', text: '', schema: schema), isNull);
    });
  });

  group('na view', () {
    late DomAdapter adapter;
    late DomElement host;
    OfficeEditorView? view;

    setUpAll(initializeFakeDom);

    setUp(() {
      adapter = testAdapter;
      host = adapter.document.createElement('div');
      adapter.document.body.append(host);
    });

    tearDown(() {
      view?.dispose();
      view = null;
      host.remove();
    });

    OfficeEditorView mount(List<PMNode> blocks) =>
        view = OfficeEditorView.withExtensions(
            host: host,
            doc: docOf(blocks),
            adapter: adapter,
            extensions: officeDefaultExtensions(schema));

    void select(int from, int to) {
      const map = OfficeDomPositionMap();
      final start = map.domPositionFor(host, from)!;
      final end = map.domPositionFor(host, to)!;
      adapter.setSelectionByNodes(
          start.node, start.offset, end.node, end.offset);
    }

    FakeDomClipboardEvent fire(String type, {FakeDomDataTransfer? data}) {
      final event = FakeDomClipboardEvent(
          type: type,
          target: host,
          clipboardData: data ?? FakeDomDataTransfer());
      (host as FakeDomElement).dispatchEvent(type, event);
      return event;
    }

    String textOf(OfficeEditorView view) => view.state.doc
        .textBetween(0, view.state.doc.content.size, blockSeparator: ' ');

    PMNode twoCellTable() {
      PMNode cell(String text) => schema.node(
            'tableCell',
            null,
            Fragment.from([paragraph(text)]),
          );
      return schema.node(
        'table',
        null,
        Fragment.from([
          schema.node(
            'tableRow',
            null,
            Fragment.from([cell('alpha'), cell('beta')]),
          ),
        ]),
      );
    }

    List<int> cellTextStarts(PMNode doc) {
      final starts = <int>[];
      doc.descendants((node, position, parent, index) {
        if (node.type.name != 'tableCell') return true;
        starts.add(position + 2);
        return false;
      });
      return starts;
    }

    test('colar fica entre grupos independentes de digitação, com redo simétrico', () {
      final view = mount([paragraph('base')]);
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 5)));
      view.dispatch(view.state.tr..insertText('A'));
      select(6, 6);
      fire('paste', data: FakeDomDataTransfer()..setData('text/plain', 'B'));
      view.dispatch(view.state.tr..insertText('C'));
      expect(textOf(view), 'baseABC');
      for (final expected in ['baseAB', 'baseA', 'base']) {
        expect(history.undo(view.state, view.dispatch), isTrue);
        expect(textOf(view), expected);
      }
      for (final expected in ['baseA', 'baseAB', 'baseABC']) {
        expect(history.redo(view.state, view.dispatch), isTrue);
        expect(textOf(view), expected);
      }
    });

    test('recortar não incorpora digitação anterior ou posterior', () {
      final view = mount([paragraph('baseabc')]);
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 8)));
      view.dispatch(view.state.tr..insertText('X'));
      select(5, 8);
      final data = FakeDomDataTransfer();
      fire('cut', data: data);
      expect(data.getData('text/plain'), 'abc');
      view.dispatch(view.state.tr..insertText('Y'));
      expect(textOf(view), 'baseYX');
      for (final expected in ['baseX', 'baseabcX', 'baseabc']) {
        expect(history.undo(view.state, view.dispatch), isTrue);
        expect(textOf(view), expected);
      }
      for (final expected in ['baseabcX', 'baseX', 'baseYX']) {
        expect(history.redo(view.state, view.dispatch), isTrue);
        expect(textOf(view), expected);
      }
    });

    test('copiar escreve texto e HTML na área de transferência', () {
      mount([paragraph('copie isto')]);
      select(1, 1 + 10);
      final data = FakeDomDataTransfer();
      fire('copy', data: data);

      expect(data.getData('text/plain'), 'copie isto');
      expect(data.getData('text/html'), contains(officeSliceAttribute));
    });

    test('copiar NÃO altera o documento', () {
      final view = mount([paragraph('intacto')]);
      select(1, 1 + 7);
      fire('copy');
      expect(textOf(view), 'intacto');
    });

    test('recortar escreve E apaga', () {
      final view = mount([paragraph('um dois')]);
      select(1, 1 + 3);
      final data = FakeDomDataTransfer();
      fire('cut', data: data);

      expect(data.getData('text/plain'), 'um ');
      expect(textOf(view), 'dois');
    });

    test('recortar seleção entre células é cancelado sem apagar estrutura', () {
      final view = mount([twoCellTable()]);
      final starts = cellTextStarts(view.state.doc);
      select(starts.first + 1, starts.last + 1);
      final before = view.state.doc;
      final data = FakeDomDataTransfer();

      final event = fire('cut', data: data);

      expect(event.defaultPrevented, isTrue);
      expect(view.state.doc.eq(before), isTrue);
      expect(data.getData('text/plain') ?? '', isEmpty);
      expect(view.state.doc.child(0).child(0).childCount, 2);
    });

    test('copiar sem seleção não cancela o evento', () {
      mount([paragraph('nada')]);
      select(1, 1);
      expect(fire('copy').defaultPrevented, isFalse);
    });

    test('colar texto puro entra pelo modelo', () {
      final view = mount([paragraph('antes ')]);
      select(1 + 6, 1 + 6);
      final data = FakeDomDataTransfer()..setData('text/plain', 'colado');
      fire('paste', data: data);

      expect(textOf(view), contains('antes colado'));
      expect(host.textContent, contains('antes colado'));
    });

    test('colar HTML preserva as marcas', () {
      final view = mount([paragraph('x')]);
      select(1 + 1, 1 + 1);
      final data = FakeDomDataTransfer()
        ..setData('text/html', '<p><b>negrito</b></p>');
      fire('paste', data: data);

      expect(textOf(view), contains('negrito'));
      final marks = view.state.doc.child(0).lastChild?.marks ?? const [];
      expect(marks.map((m) => m.type.name), contains('bold'));
    });

    test('colar é SEMPRE cancelado — o browser nunca escreve na projeção', () {
      mount([paragraph('base')]);
      select(1, 1);
      expect(fire('paste').defaultPrevented, isTrue);
    });

    test('copiar → colar dentro do editor duplica o trecho', () {
      final view = mount([paragraph('dobro')]);
      select(1, 1 + 5);
      final data = FakeDomDataTransfer();
      fire('copy', data: data);

      select(1 + 5, 1 + 5);
      fire('paste', data: data);
      expect(textOf(view), 'dobrodobro');
    });

    test('colar substitui a seleção', () {
      final view = mount([paragraph('um dois tres')]);
      select(1 + 3, 1 + 7); // "dois"
      final data = FakeDomDataTransfer()..setData('text/plain', 'X');
      fire('paste', data: data);
      expect(textOf(view), 'um X tres');
    });

    test('colar sobre seleção entre células é cancelado sem substituir tabela',
        () {
      final view = mount([twoCellTable()]);
      final starts = cellTextStarts(view.state.doc);
      select(starts.first + 1, starts.last + 1);
      final before = view.state.doc;
      final data = FakeDomDataTransfer()..setData('text/plain', 'X');

      final event = fire('paste', data: data);

      expect(event.defaultPrevented, isTrue);
      expect(view.state.doc.eq(before), isTrue);
      expect(view.state.doc.child(0).child(0).childCount, 2);
    });

    test('colar entra no histórico e o undo desfaz', () {
      final view = mount([paragraph('base')]);
      select(1 + 4, 1 + 4);
      final data = FakeDomDataTransfer()..setData('text/plain', '+extra');
      fire('paste', data: data);
      expect(textOf(view), 'base+extra');

      (host as FakeDomElement).dispatchEvent(
          'keydown',
          FakeDomKeyboardEvent(
              type: 'keydown', target: host, key: 'z', ctrlKey: true));
      expect(textOf(view), 'base');
    });
  });
}
