/// O componente Word completo — o que o consumidor da biblioteca monta com
/// UMA chamada.
///
/// O contrato destes testes é o da reclamação que originou o componente: a
/// UI pertence à BIBLIOTECA. Ribbon, régua, páginas e barra de status têm
/// de existir sem a aplicação escrever HTML/CSS; os três modos têm de se
/// comportar como produto (view não edita, flow não mostra chrome de
/// página, word mostra tudo); e a ribbon usa os MESMOS comandos dos
/// atalhos.
@TestOn('vm')
library;

import 'dart:convert';
import 'package:dart_quill/src/document_engine/ui/ribbon_actions.dart' as actions;

import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:dart_quill/src/platform/dom.dart';
import 'package:dart_quill/src/document_engine/ui/view_preferences.dart';
import 'package:dart_quill/src/document_engine/ui/table_of_contents.dart';

import '../../../support/fake_dom.dart';
import '../../../support/test_helpers.dart';

/// A célula N×M do grid picker. Por atributo, iterando: o fake DOM só
/// entende seletores simples, sem `[data-...]`.
DomElement? gridCell(DomElement host, int rows, int columns) {
  for (final cell in host.querySelectorAll('.dq-office-gridcell')) {
    if (cell.getAttribute('data-rows') == '$rows' &&
        cell.getAttribute('data-columns') == '$columns') {
      return cell;
    }
  }
  return null;
}

void main() {
  final schema = officeQuillSchema();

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

  PMNode paragraph(String text) =>
      schema.node('paragraph', null, Fragment.from([schema.text(text)]));

  PMNode docOf(int blocks) => schema.node(
      'doc',
      null,
      Fragment.from([
        for (var i = 0; i < blocks; i++)
          paragraph('Parágrafo $i com texto suficiente para ocupar espaço '
              'real na página e paginar de verdade.')
      ]));

  OfficeWordEditor mount(
          {OfficeWordMode mode = OfficeWordMode.word, int blocks = 60}) =>
      editor = OfficeWordEditor.mount(
        host: host,
        adapter: adapter,
        document: docOf(blocks),
        schema: schema,
        options: OfficeWordEditorOptions(
          mode: mode,
          headerText: 'PREFEITURA',
          footerText: 'Página {PAGE} de {NUMPAGES}',
        ),
      );

  int count(String selector) => host.querySelectorAll(selector).length;

  test('conversão Aa preserva tabela e expansão Unicode, inclusive palavra no caret', () {
    final current = mount(blocks: 1);
    final doc = schema.node('doc', null, Fragment.from([
      schema.node('table', null, Fragment.from([
        schema.node('tableRow', null, Fragment.from([
          for (final text in ['straße', 'ação'])
            schema.node('tableCell', null, Fragment.from([
              schema.node('paragraph', null, Fragment.from([
                schema.text(text, [schema.marks['italic']!.create()]),
              ])),
            ])),
        ])),
      ])),
    ]));
    current.openDocument(doc);
    current.view.dispatch(current.state.tr..setSelection(
      TextSelection.create(current.state.doc, 4, current.state.doc.content.size - 4)));
    actions.changeCase(current, actions.OfficeTextCase.upper);
    final table = current.state.doc.firstChild!;
    expect(table.type.name, 'table');
    expect(table.firstChild!.childCount, 2);
    expect(table.firstChild!.child(0).textContent, 'STRASSE');
    expect(table.firstChild!.child(1).textContent, 'AÇÃO');
    expect(table.firstChild!.firstChild!.firstChild!.firstChild!.marks.single.type.name, 'italic');
    current.openDocument(schema.node('doc', null, Fragment.from([paragraph('uma PALAVRA aqui')])));
    current.view.dispatch(current.state.tr..setSelection(TextSelection.create(current.state.doc, 7)));
    actions.changeCase(current, actions.OfficeTextCase.lower);
    expect(current.state.doc.textContent, 'uma palavra aqui');
    expect(current.state.selection.empty, isTrue);
    expect(current.state.selection.from, 7);
    current.openDocument(schema.node('doc', null, Fragment.from([paragraph('straße')])));
    current.view.dispatch(current.state.tr..setSelection(TextSelection.create(current.state.doc, 6)));
    actions.changeCase(current, actions.OfficeTextCase.upper);
    expect(current.state.doc.textContent, 'STRASSE');
    expect(current.state.selection.empty, isTrue);
    expect(current.state.selection.from, 7, reason: 'caret acompanha ß → SS');
  });

  test('sumário inteiro reaplica estilos TOC por nível, inclusive nível novo', () {
    final current = mount(blocks: 1);
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = tocContentControlFixture(customTocStyles: true);
    final snapshot = codec.import(bytes).snapshot;
    current.openDocument(PMNode.fromJSON(schema, snapshot.body), sourceSnapshot: snapshot);
    var range = officeTableOfContents(current.state.doc).single;
    final entry = current.state.doc.nodeAt(range.from)!;
    expect((entry.attrs['word'] as Map)['styleId'], 'Sumrio1');
    expect((entry.attrs['style'] as Map)['sizePt'], 14);
    expect(range.options.tabPositionTwips, 9000);
    current.view.dispatch(current.state.tr
      ..setNodeMarkup(range.from, null, {...entry.attrs, 'style': {
        ...entry.attrs['style'] as Map, 'sizePt': 20, 'indentTwips': 999}})
      ..addMark(range.from + 4, range.from + 8, schema.marks['color']!.create({'value': '#FF0000'})));
    final newHeading = schema.node('heading', {'level': 3}, Fragment.from([schema.text('Novo subtítulo')]));
    current.view.dispatch(current.state.tr..insert(current.state.doc.content.size, newHeading));
    updateOfficeToc(current, pageNumbersOnly: true);
    range = officeTableOfContents(current.state.doc).single;
    expect((current.state.doc.nodeAt(range.from)!.attrs['style'] as Map)['sizePt'], 20);
    final before = current.state.doc;
    updateOfficeToc(current);
    range = officeTableOfContents(current.state.doc).single;
    expect(range.options.tabPositionTwips, 9000);
    final entries = <PMNode>[];
    current.state.doc.nodesBetween(range.from, range.to, (node, pos, parent, index) {
      if (node.isTextblock) entries.add(node);
      return !node.isTextblock;
    });
    expect(entries, hasLength(3));
    for (var i = 0; i < 3; i++) {
      expect((entries[i].attrs['word'] as Map)['styleId'], ['Sumrio1', 'IndiceDetalhes', 'TOC3'][i]);
      expect((entries[i].attrs['style'] as Map)['sizePt'], [14, 11, 10][i]);
      expect((entries[i].attrs['style'] as Map)['indentTwips'], [180, 540, 900][i]);
      expect((entries[i].attrs['style'] as Map)['spaceAfterTwips'], [60, 90, 30][i]);
      final text = entries[i].children.firstWhere((n) => n.isText);
      expect(text.marks.firstWhere((m) => m.type.name == 'color').attrs['value'],
          ['#7030A0', '#008040', '#0070C0'][i]);
    }
    expect(entries[1].children.firstWhere((n) => n.isText).marks.any((m) => m.type.name == 'italic'), isTrue);
    expect(entries[2].children.firstWhere((n) => n.isText).marks.any((m) => m.type.name == 'underline'), isTrue);
    final exported = current.exportDocx();
    expect(ZipArchive.decodeBytes(exported).readString('word/styles.xml'),
        ZipArchive.decodeBytes(bytes).readString('word/styles.xml'));
    final reopened = PMNode.fromJSON(schema, codec.import(exported).snapshot.body);
    final reopenedRange = officeTableOfContents(reopened).single;
    expect((reopened.nodeAt(reopenedRange.from)!.attrs['style'] as Map)['sizePt'], 14);
    expect((reopened.nodeAt(reopenedRange.from)!.attrs['word'] as Map)['styleId'], 'Sumrio1');
    current.runCommand('undo');
    expect(current.state.doc.eq(before), isTrue);
  });

  test('sumário SDT atualiza, remove e desfaz preservando controle e corpo', () {
    final current = mount(blocks: 1);
    final codec = OfficeDocxCodec(schema: schema);
    final snapshot = codec.import(tocContentControlFixture(
        titleStyle: 'TituloDoSumario', trailingParagraph: true)).snapshot;
    current.openDocument(PMNode.fromJSON(schema, snapshot.body), sourceSnapshot: snapshot);
    final range = officeTableOfContents(current.state.doc).single;
    expect(range.titleFrom, 0);
    var headingPos = -1;
    current.state.doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'heading' && node.textContent == 'Título original') headingPos = pos;
      return true;
    });
    final heading = current.state.doc.nodeAt(headingPos)!;
    current.view.dispatch(current.state.tr..insertText('Título corrigido', headingPos + 2,
        headingPos + heading.nodeSize - 2));
    final beforeUpdate = current.state.doc;
    updateOfficeToc(current);
    final saved = current.exportDocx();
    var xml = ZipArchive.decodeBytes(saved).readString('word/document.xml')!;
    expect(RegExp(r'<w:sdt>').allMatches(xml).length, 1);
    expect(xml, contains('preservar-metadados'));
    expect(xml, isNot(contains('Título original')));
    expect(xml, contains('Título corrigido'));
    expect(xml, contains('XML opaco preservado'));
    current.runCommand('undo');
    expect(current.state.doc.eq(beforeUpdate), isTrue);
    current.runCommand('redo');
    final beforeRemoval = current.state.doc;
    expect(removeOfficeToc(current), isTrue);
    xml = ZipArchive.decodeBytes(current.exportDocx()).readString('word/document.xml')!;
    expect(xml, isNot(contains('<w:sdt>')));
    expect(current.state.doc.textContent, contains('Título corrigido'));
    current.runCommand('undo');
    expect(current.state.doc.eq(beforeRemoval), isTrue);
    final restored = officeTableOfContents(current.state.doc).single;
    current.view.dispatch(current.state.tr..setSelection(TextSelection.create(current.state.doc, restored.from + 4)));
    insertOfficeToc(current, options: const OfficeTocOptions(levels: 1, pageNumbers: false));
    final replaced = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(replaced.from, replaced.to), 'Título corrigido');
    xml = ZipArchive.decodeBytes(current.exportDocx()).readString('word/document.xml')!;
    expect(RegExp(r'<w:sdt>').allMatches(xml).length, 1);
    expect(xml, contains('preservar-metadados'));
  });

  test('sumário automático guarda campo TOC, indicadores e histórico no DOCX', () {
    final current = mount();
    final original = schema.node('doc', null, Fragment.from([
      schema.node('heading', {'level': 1}, Fragment.from([schema.text('Introdução')])),
      paragraph('Texto inicial'),
      schema.node('heading', {'level': 2, 'style': {'pageBreakBefore': true}},
          Fragment.from([schema.text('Detalhes')])),
      paragraph('Conteúdo final'),
    ]));
    current.openDocument(original);
    expect(insertOfficeToc(current), isTrue);
    final ranges = officeTableOfContents(current.state.doc);
    expect(ranges, hasLength(1));
    expect(ranges.single.titleFrom, isNotNull);
    final text = current.state.doc.textBetween(ranges.single.from, ranges.single.to);
    expect(text, contains('Introdução\t1'));
    expect(text, contains('Detalhes\t2'));
    final inserted = current.state.doc;
    expect(current.runCommand('undo'), isTrue);
    expect(current.state.doc.eq(original), isTrue);
    expect(current.runCommand('redo'), isTrue);
    expect(current.state.doc.eq(inserted), isTrue);
    final codec = OfficeDocxCodec(schema: schema);
    final snapshot = codec.import(current.exportDocx()).snapshot;
    final imported = PMNode.fromJSON(schema, snapshot.body);
    final importedRanges = officeTableOfContents(imported);
    expect(importedRanges, hasLength(1));
    expect(importedRanges.single.options.levels, 3);
    expect(importedRanges.single.options.rightAligned, isTrue);
    expect(importedRanges.single.options.leader, 'dot');
    expect(imported.textBetween(importedRanges.single.from, importedRanges.single.to), text);
    expect(importedRanges.single.titleFrom, isNotNull);
  });

  test('atualizar sumário diferencia números de página e texto dos títulos', () {
    final current = mount();
    current.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph'),
      schema.node('heading', {'level': 1}, Fragment.from([schema.text('Título original')])),
      paragraph('corpo'),
    ])));
    insertOfficeToc(current);
    var headingPos = -1;
    current.state.doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'heading') headingPos = pos;
      return true;
    });
    final heading = current.state.doc.nodeAt(headingPos)!;
    current.view.dispatch(current.state.tr
      ..replaceWith(headingPos + 2, headingPos + heading.nodeSize - 2,
          schema.text('Título alterado')));
    expect(updateOfficeToc(current, pageNumbersOnly: true), isTrue);
    var range = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(range.from, range.to), contains('Título original'));
    expect(updateOfficeToc(current), isTrue);
    range = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(range.from, range.to), contains('Título alterado'));
    expect(current.runCommand('undo'), isTrue);
    range = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(range.from, range.to), contains('Título original'));
    expect(removeOfficeToc(current), isTrue);
    expect(officeTableOfContents(current.state.doc), isEmpty);
    expect(current.state.doc.textContent, isNot(contains('Sumário')));
    expect(current.state.doc.textContent, contains('Título alterado'));
  });

  test('sumário vazio passa a incluir novo título e remove indicador órfão', () {
    final current = mount(blocks: 1);
    insertOfficeToc(current);
    var range = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(range.from, range.to),
        'Nenhuma entrada de sumário foi encontrada.');
    current.view.dispatch(current.state.tr..insert(current.state.doc.content.size,
        schema.node('heading', {'level': 1}, Fragment.from([schema.text('Novo capítulo')]))));
    updateOfficeToc(current);
    range = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(range.from, range.to), contains('Novo capítulo\t1'));
    final pos = current.state.doc.content.size - current.state.doc.lastChild!.nodeSize;
    current.view.dispatch(current.state.tr..delete(pos, current.state.doc.content.size));
    updateOfficeToc(current, pageNumbersOnly: true);
    range = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(range.from, range.to),
        contains('Erro! Indicador não definido.'));
    updateOfficeToc(current);
    range = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(range.from, range.to),
        'Nenhuma entrada de sumário foi encontrada.');
  });

  test('inserir sumário dentro do existente substitui sem aninhar campos', () {
    final current = mount(blocks: 1);
    current.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph'),
      schema.node('heading', {'level': 1}, Fragment.from([schema.text('Capítulo')])),
      paragraph('Corpo preservado'),
    ])));
    insertOfficeToc(current);
    final original = current.state.doc;
    var range = officeTableOfContents(original).single;
    current.view.dispatch(current.state.tr..setSelection(TextSelection.create(original, range.from + 4)));
    insertOfficeToc(current, options: const OfficeTocOptions(pageNumbers: false));
    range = officeTableOfContents(current.state.doc).single;
    expect(current.state.doc.textBetween(range.from, range.to), 'Capítulo');
    expect(current.state.doc.textContent.split('Sumário'), hasLength(2));
    expect(current.state.doc.textContent, contains('Corpo preservado'));
    current.runCommand('undo');
    expect(current.state.doc.eq(original), isTrue);
  });

  test('atualizar um sumário não reescreve o cache de outro', () {
    final current = mount(blocks: 1);
    current.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph'),
      schema.node('heading', {'level': 1}, Fragment.from([schema.text('Capítulo')])),
      schema.node('paragraph'),
    ])));
    insertOfficeToc(current);
    current.view.dispatch(current.state.tr..setSelection(Selection.atEnd(current.state.doc)));
    insertOfficeToc(current);
    var ranges = officeTableOfContents(current.state.doc);
    expect(ranges, hasLength(2));
    final first = ranges.first;
    var numberPos = -1;
    current.state.doc.nodesBetween(first.from, first.to, (node, pos, parent, index) {
      if (node.isText && node.text == '1') numberPos = pos;
      return true;
    });
    expect(numberPos, greaterThan(0));
    current.view.dispatch(current.state.tr..insertText('99', numberPos, numberPos + 1));
    ranges = officeTableOfContents(current.state.doc);
    current.view.dispatch(current.state.tr..setSelection(TextSelection.create(current.state.doc, ranges.last.from + 4)));
    updateOfficeToc(current, pageNumbersOnly: true);
    ranges = officeTableOfContents(current.state.doc);
    expect(current.state.doc.textBetween(ranges.first.from, ranges.first.to), 'Capítulo\t99');
    expect(current.state.doc.textBetween(ranges.last.from, ranges.last.to), 'Capítulo\t1');
  });

  test('sumário longo recalcula páginas após ocupar várias folhas', () {
    final current = mount(blocks: 1);
    current.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph'),
      for (var i = 1; i <= 80; i++) ...[
        schema.node('heading', {'level': 1, 'style': {'pageBreakBefore': true}},
            Fragment.from([schema.text('Capítulo $i')])),
        paragraph('Conteúdo do capítulo $i'),
      ]
    ])));
    final before = current.state.doc;
    final beforeGraph = current.pageGraph;
    final candidate = current.state.tr..insertText('prévia', 1);
    current.view.previewDocument(candidate.doc);
    expect(current.state.doc, same(before));
    expect(current.pageGraph, same(beforeGraph));
    insertOfficeToc(current);
    final range = officeTableOfContents(current.state.doc).single;
    final entries = current.state.doc.textBetween(range.from, range.to, blockSeparator: '\n');
    var headingCount = 0;
    current.state.doc.descendants((node, pos, parent, index) {
      if (node.type.name == 'heading') {
        headingCount++;
        final page = current.pageGraph.positionMap.pageOf(pos + 1) + 1;
        expect(entries.split('\n'), contains('${node.textContent}\t$page'));
      }
      return true;
    });
    expect(headingCount, 80);
    expect(current.pageGraph.positionMap.pageOf(range.to), greaterThanOrEqualTo(1),
        reason: 'o sumário de 80 linhas atravessa folhas');
    current.runCommand('undo');
    expect(current.state.doc.eq(before), isTrue);
  });

  test('opções de sumário sobrevivem ao DOCX e à atualização inteira', () {
    final current = mount(blocks: 1);
    current.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph'),
      for (var level = 1; level <= 4; level++)
        schema.node('heading', {'level': level}, Fragment.from([schema.text('Nível $level')])),
    ])));
    insertOfficeToc(current, options: const OfficeTocOptions(
        levels: 2, pageNumbers: false, rightAligned: false, leader: 'hyphen'));
    final snapshot = OfficeDocxCodec(schema: schema).import(current.exportDocx()).snapshot;
    current.openDocument(PMNode.fromJSON(schema, snapshot.body));
    updateOfficeToc(current);
    final range = officeTableOfContents(current.state.doc).single;
    expect(range.options.levels, 2);
    expect(range.options.pageNumbers, isFalse);
    expect(range.options.rightAligned, isFalse);
    expect(range.options.leader, 'hyphen', reason: '${current.state.doc.nodeAt(range.from)!.attrs}');
    expect(current.state.doc.textBetween(range.from, range.to, blockSeparator: '\n'), 'Nível 1\nNível 2');
    final style = current.state.doc.nodeAt(range.from)!.attrs['style'] as Map;
    expect(style['spaceAfterTwips'], 0);
  });

  test('topo de grade usa maior altura por linha nas seções mistas', () {
    final current = mount();
    const portrait = PageSetupTwips();
    final landscape = portrait.copyWith(widthTwips: portrait.heightTwips,
        heightTwips: portrait.widthTwips);
    current.openDocument(schema.node('doc', null, Fragment.from([
      for (var i = 0; i < 4; i++) schema.node('paragraph',
          i == 3 ? null : {'style': {'sectionBreak': true}},
          Fragment.from([schema.text('Seção $i')]))
    ])), setup: portrait, sections: [landscape, portrait, landscape, portrait]);
    final graph = current.pageGraph;
    current.view.setPageColumns(2);
    expect(current.view.projectedPageTop(0), 26);
    expect(current.view.projectedPageTop(1), 26);
    expect(current.view.projectedPageTop(2), closeTo(52 + portrait.heightTwips / 15, 0.01));
    expect(current.view.projectedPageTop(3), current.view.projectedPageTop(2));
    expect(current.pageGraph, same(graph));
    current.view.setPageColumns(1);
    expect(current.view.projectedPageTop(1), closeTo(52 + landscape.heightTwips / 15, 0.01));
  });

  test('alternar várias/uma página mantém documento, seleção e histórico', () {
    final current = mount();
    current.view.dispatch(current.state.tr..insertText('novo '));
    final state = current.state;
    final graph = current.pageGraph;
    final prefs = officeViewPreferences(current);
    prefs.fitMultiplePages();
    prefs.fitPage();
    expect(current.state, same(state));
    expect(current.pageGraph, same(graph));
    expect(current.runCommand('undo'), isTrue);
    expect(current.state.doc.textContent, isNot(startsWith('novo ')));
  });

  Future<void> settleAsyncFileOpen(bool Function() completed) async {
    // Documentos grandes criam uma quantidade variável de fatias
    // cooperativas. Esperar a mudança observável evita acoplar o teste ao
    // número de yields interno do importador.
    for (var i = 0; i < 500; i++) {
      await Future<void>.delayed(Duration.zero);
      if (completed()) return;
    }
    throw StateError('abertura DOCX assíncrona não terminou');
  }

  Future<void> settleAsyncDocxExport(FakeDomAdapter fake) async {
    for (var i = 0; i < 500; i++) {
      await Future<void>.delayed(Duration.zero);
      if (fake.downloads.isNotEmpty) return;
    }
    throw StateError('exportação DOCX assíncrona não terminou');
  }

  group('modo word', () {
    test('a biblioteca monta o chrome INTEIRO: ribbon, régua, status', () {
      mount();
      expect(count('.dq-office-ribbon'), 1);
      expect(count('.dq-office-ribbon-tab'), greaterThanOrEqualTo(4));
      expect(count('.dq-office-ribbon-group'), greaterThanOrEqualTo(4));
      expect(count('.dq-office-ruler'), 1);
      expect(count('.dq-office-ruler-number'), greaterThan(10),
          reason: 'A4 útil tem ~16 cm de números na régua');
      expect(count('.dq-office-statusbar'), 1);
      expect(count('.dq-office-page'), greaterThan(0));
    });

    test('o CSS é ASSET do pacote, não string embutida', () {
      mount();
      // Nenhum <style> injetado: o consumidor inclui (ou substitui) os
      // stylesheets de lib/assets, como faz com os temas do Quill.
      expect(host.querySelector('style'), isNull);

      final css = File('lib/assets/office_word_editor.css').readAsStringSync();
      expect(css, contains('.dq-office-ribbon'));
      expect(css, isNot(contains('.ql-')),
          reason: 'nenhuma regra pode alcançar o Quill simples');

      final icons = File('lib/assets/office_word_icons.css').readAsStringSync();
      expect(icons, contains('.dq-icon-bold'));
      expect(icons, contains('icons/quill/quill-icons.css'));
      expect(icons, contains('font-family: "Quill Icons"'));
      expect(icons, contains('.dq-icon-bold::before'));
      expect(icons, isNot(contains('data:image/')));
      expect(css, isNot(contains('data:image/')));
      expect(host.querySelector('.dq-office-ribbon svg'), isNull);
      expect(
          host.querySelector('.dq-icon')!.getAttribute('aria-hidden'), 'true');
    });

    test('a barra de status mostra a página corrente e o total', () {
      final editor = mount(blocks: 200);
      final status = host.querySelector('.dq-office-statusbar')!;
      expect(
          status.textContent, contains('de ${editor.pageGraph.pages.length}'));
      expect(status.textContent, contains('Página 1'));
    });

    test('a barra de status acompanha a página visível no scroll', () {
      final editor = mount(blocks: 200);
      expect(editor.pageGraph.pages.length, greaterThan(4));
      final canvas = host.querySelector('.dq-office-canvas') as FakeDomElement;
      final projectedPageHeightPx =
          editor.pageGraph.pages.first.setup.heightTwips / 20 * 96 / 72;
      final renderedPageHeightPx = (projectedPageHeightPx * 100).round() / 100;
      const targetPageIndex = 3;
      final targetOffset = 26 + targetPageIndex * (renderedPageHeightPx + 26);
      canvas.scrollTop = (targetOffset - 28).floor();
      canvas.dispatchEvent('scroll', FakeDomEvent('scroll', canvas));
      var status = host.querySelector('.dq-office-statusbar')!;
      expect(status.textContent, contains('Página 3 de'),
          reason: 'enquanto parte da folha anterior ainda está visível');

      canvas.scrollTop = (targetOffset - 2).floor();
      canvas.dispatchEvent('scroll', FakeDomEvent('scroll', canvas));
      expect(status.textContent, contains('Página 4 de'),
          reason: 'no intervalo a folha anterior já saiu inteira da tela');

      canvas.scrollTop = targetOffset.floor();
      canvas.dispatchEvent('scroll', FakeDomEvent('scroll', canvas));

      status = host.querySelector('.dq-office-statusbar')!;
      expect(status.textContent, contains('Página 4 de'));
    });

    test('o botão da ribbon roda o MESMO comando do atalho', () {
      final editor = mount(blocks: 3);
      const map = OfficeDomPositionMap();
      final pages = host.querySelector('.dq-office-pages')!;
      final from = map.domPositionFor(pages, 1)!;
      final to = map.domPositionFor(pages, 1 + 9)!;
      adapter.setSelectionByNodes(from.node, from.offset, to.node, to.offset);

      // Seletor simples: o fake DOM não implementa seletor composto.
      final bold = host.querySelector('.dq-office-b')!;
      (bold as FakeDomElement).dispatchEvent(
          'click', FakeDomMouseEvent(type: 'click', target: bold));

      expect(
          editor.state.doc.child(0).firstChild?.marks.map((m) => m.type.name),
          contains('bold'));
    });

    test('cabeçalho e rodapé configurados aparecem nas páginas', () {
      mount(blocks: 200);
      expect(count('.dq-office-header'), greaterThan(0));
      final footer = host.querySelector('.dq-office-footer')!;
      expect(footer.textContent, contains('Página 1 de'));
    });

    test('exportPdf devolve o PDF da MESMA paginação da tela', () {
      final editor = mount(blocks: 200);
      final bytes = editor.exportPdf();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(OfficePdfService().fromPageGraph(editor.pageGraph).pageCount,
          editor.pageGraph.pages.length);
    });

    test('zoom muda só a projeção e preserva o histórico', () {
      final editor = mount(blocks: 10);
      final pagesBefore = editor.pageGraph.pages.length;
      final stateBefore = editor.state;

      editor.setZoom(1.5);

      expect(editor.zoom, 1.5);
      expect(editor.pageGraph.pages.length, pagesBefore,
          reason: 'zoom é borda twips→px; o grafo não muda');
      expect(identical(editor.state.doc, stateBefore.doc), isTrue,
          reason: 'o EditorState é reaproveitado — o undo sobrevive');
    });
  });

  group('modo view', () {
    test('sem ribbon, sem régua, sem edição', () {
      mount(mode: OfficeWordMode.view);
      expect(count('.dq-office-ribbon'), 0);
      expect(count('.dq-office-ruler'), 0);
      expect(count('.dq-office-statusbar'), 1);
      expect(count('[contenteditable="true"]'), 0,
          reason: 'somente leitura significa nenhuma superfície editável');
    });
  });

  group('modo flow', () {
    test('toolbar compacta, sem régua, com a classe de fluxo', () {
      mount(mode: OfficeWordMode.flow);
      expect(host.classes.contains('dq-office-app-flow'), isTrue);
      expect(count('.dq-office-ribbon'), 1);
      expect(count('.dq-office-ribbon-tab'), 0,
          reason: 'flow usa a toolbar compacta, sem abas');
      expect(count('.dq-office-ruler'), 0);
      expect(count('[contenteditable="true"]'), greaterThan(0));
    });
  });

  group('estado ativo', () {
    test('o B acende quando a seleção está em negrito, e apaga fora', () {
      final editor = mount(blocks: 3);
      const map = OfficeDomPositionMap();
      final pages = host.querySelector('.dq-office-pages')!;
      final from = map.domPositionFor(pages, 1)!;
      final to = map.domPositionFor(pages, 1 + 9)!;
      adapter.setSelectionByNodes(from.node, from.offset, to.node, to.offset);

      final bold = host.querySelector('.dq-office-b')!;
      expect(bold.classes.contains('dq-office-btn-active'), isFalse);

      editor.view.runCommand('bold');
      expect(bold.classes.contains('dq-office-btn-active'), isTrue,
          reason: 'a UI tem de refletir o modelo, como no Word');

      editor.view.runCommand('bold'); // desliga
      expect(bold.classes.contains('dq-office-btn-active'), isFalse);
    });

    test('a galeria de estilos reflete o bloco do cursor', () {
      final editor = mount(blocks: 3);
      const map = OfficeDomPositionMap();
      final pages = host.querySelector('.dq-office-pages')!;
      final position = map.domPositionFor(pages, 1)!;
      adapter.setSelectionByNodes(
          position.node, position.offset, position.node, position.offset);

      editor.view.syncSelectionFromDom();
      // Vira Título 2; o cartão correspondente acompanha.
      final tr = editor.state.tr;
      tr.setNodeMarkup(0, schema.nodes['heading'], {'level': 2});
      editor.view.dispatch(tr);
      expect(
          host
              .querySelector('.dq-office-stylecard-titulo-2')!
              .classes
              .contains('dq-office-stylecard-active'),
          isTrue);
    });

    test('tamanho e família refletem a formatação da seleção', () {
      final editor = mount(blocks: 3);
      final size = schema.marks['size']!;
      final font = schema.marks['font']!;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, 1, 10))
        ..addMark(1, 10, size.create({'value': '18pt'}))
        ..addMark(1, 10, font.create({'value': 'Calibri'})));

      expect(host.querySelector('.dq-office-font-size')!.value, '18');
      expect(host.querySelector('.dq-office-font-family')!.value, 'Calibri');
    });

    test('trocar o tamanho formata a seleção nativa', () {
      final editor = mount(blocks: 3);
      const map = OfficeDomPositionMap();
      final pages = host.querySelector('.dq-office-pages')!;
      final from = map.domPositionFor(pages, 1)!;
      final to = map.domPositionFor(pages, 10)!;
      adapter.setSelectionByNodes(from.node, from.offset, to.node, to.offset);

      final select = host.querySelector('.dq-office-font-size')!;
      select.value = '18';
      (select as FakeDomElement)
          .dispatchEvent('change', FakeDomEvent('change', select));

      final marks = editor.state.doc.child(0).firstChild!.marks;
      expect(
          marks.firstWhere((mark) => mark.type.name == 'size').attrs['value'],
          '18pt');
      expect(select.value, '18');
    });

    test('selectionchange torna a ribbon contextual sem clicar em botão', () {
      final editor = mount(blocks: 3);
      final boldType = schema.marks['bold']!;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, 20))
        ..addMark(1, 10, boldType.create()));
      final bold = host.querySelector('.dq-office-b')!;
      expect(bold.classes.contains('dq-office-btn-active'), isFalse);

      const map = OfficeDomPositionMap();
      final pages = host.querySelector('.dq-office-pages')!;
      final position = map.domPositionFor(pages, 3)!;
      adapter.setSelectionByNodes(
          position.node, position.offset, position.node, position.offset);
      (adapter.document as FakeDomDocument)
          .dispatchEvent('selectionchange', FakeDomEvent('selectionchange'));

      expect(bold.classes.contains('dq-office-btn-active'), isTrue,
          reason: 'mover o cursor atualiza a ribbon imediatamente');
    });
  });

  group('régua vertical', () {
    test('existe no modo word, com números por centímetro', () {
      mount();
      expect(count('.dq-office-vruler'), 1);
      expect(count('.dq-office-vruler-number'), greaterThan(10),
          reason: 'A4 útil tem ~24 cm de altura numerada');
    });

    test('não existe nos modos flow e view', () {
      mount(mode: OfficeWordMode.flow);
      expect(count('.dq-office-vruler'), 0);
      editor!.dispose();
      mount(mode: OfficeWordMode.view);
      expect(count('.dq-office-vruler'), 0);
    });

    test('segue somente a página que contém a seleção', () {
      final editor = mount(blocks: 200);
      final secondPage = editor.pageGraph.positionMap.entries
          .firstWhere((entry) => entry.pageIndex == 1);
      editor.view.dispatch(editor.state.tr
        ..setSelection(
            TextSelection.create(editor.state.doc, secondPage.docPosStart)));

      final slot = host.querySelector('.dq-office-vruler-slot')!;
      expect(slot.getAttribute('data-page'), '1');
      expect(count('.dq-office-vruler'), 1,
          reason: 'só a página da seleção tem régua vertical');
    });
  });

  group('aba Layout', () {
    DomElement tabByText(String text) {
      for (final tab in host.querySelectorAll('.dq-office-ribbon-tab')) {
        if (tab.textContent == text) return tab;
      }
      throw StateError('aba $text não encontrada');
    }

    test('clicar em Layout troca os grupos da ribbon', () {
      mount();
      final layout = tabByText('Layout');
      (layout as FakeDomElement).dispatchEvent(
          'click', FakeDomMouseEvent(type: 'click', target: layout));

      final labels = [
        for (final g in host.querySelectorAll('.dq-office-ribbon-group'))
          g.getAttribute('data-group-label')
      ];
      expect(labels, containsAll(['Configurar Página', 'Parágrafo']));
      final buttonTitles = [
        for (final b in host.querySelectorAll('.dq-office-btn'))
          b.getAttribute('title')
      ];
      expect(buttonTitles,
          containsAll(['Margens', 'Orientação da Página', 'Tamanho do Papel']));
      expect(layout.classes.contains('dq-office-ribbon-tab-active'), isTrue);
    });

    test('Paisagem REPAGINA o documento de verdade', () {
      final editor = mount(blocks: 120);
      final portraitPages = editor.pageGraph.pages.length;
      final layout = tabByText('Layout');
      (layout as FakeDomElement).dispatchEvent(
          'click', FakeDomMouseEvent(type: 'click', target: layout));

      // O dropdown do Word: o botão abre o menu, o item aplica.
      DomElement? orientation;
      for (final b in host.querySelectorAll('.dq-office-btn')) {
        if (b.getAttribute('title') == 'Orientação da Página') orientation = b;
      }
      (orientation! as FakeDomElement).dispatchEvent(
          'click', FakeDomMouseEvent(type: 'click', target: orientation));

      DomElement? landscape;
      for (final item in host.querySelectorAll('.dq-office-menu-item')) {
        if ((item.textContent ?? '').contains('Paisagem')) landscape = item;
      }
      expect(landscape, isNotNull,
          reason: 'o menu Orientação tem de estar aberto no overlay');
      (landscape! as FakeDomElement).dispatchEvent(
          'click', FakeDomMouseEvent(type: 'click', target: landscape));

      expect(editor.pageSetup.widthTwips,
          greaterThan(editor.pageSetup.heightTwips));
      expect(editor.pageGraph.pages.first.setup.widthTwips,
          editor.pageSetup.widthTwips,
          reason: 'o grafo tem de repaginar com a nova geometria');
      expect(editor.pageGraph.pages.length, isNot(portraitPages),
          reason: 'paisagem muda a contagem de páginas');
      expect(editor.state.doc.childCount, greaterThan(0),
          reason: 'o conteúdo fica intacto');
    });

    test('as quatro abas estão habilitadas e clicáveis', () {
      mount();
      for (final label in const [
        'Arquivo',
        'Página Inicial',
        'Inserir',
        'Layout'
      ]) {
        final tab = tabByText(label);
        expect(tab.classes.contains('dq-office-ribbon-tab-disabled'), isFalse,
            reason: '$label ganhou conteúdo funcional');
      }
    });
  });

  test('os botões de lista alternam o bloco como no Word', () {
    final editor = mount(blocks: 3);
    const map = OfficeDomPositionMap();
    final pages = host.querySelector('.dq-office-pages')!;
    final position = map.domPositionFor(pages, 1)!;
    adapter.setSelectionByNodes(
        position.node, position.offset, position.node, position.offset);

    DomElement byTitle(String title) {
      for (final b in host.querySelectorAll('.dq-office-btn')) {
        if (b.getAttribute('title') == title) return b;
      }
      throw StateError('botão $title não encontrado');
    }

    void click(DomElement b) => (b as FakeDomElement)
        .dispatchEvent('click', FakeDomMouseEvent(type: 'click', target: b));

    click(byTitle('Marcadores'));
    expect(editor.state.doc.child(0).type.name, 'listItem');
    expect(editor.state.doc.child(0).attrs['kind'], 'bullet');
    // O marcador vem do layout, como projeção.
    expect(
        editor.pageGraph.pages.first.fragments
            .whereType<BlockFragment>()
            .first
            .marker,
        isNotNull);

    // Mesmo tipo de novo: volta a parágrafo.
    click(byTitle('Marcadores'));
    expect(editor.state.doc.child(0).type.name, 'paragraph');

    // Numerada: troca o tipo direto.
    click(byTitle('Numeração'));
    expect(editor.state.doc.child(0).attrs['kind'], 'ordered');

    // A lista da ribbon precisa continuar sendo lista no arquivo Word, não
    // apenas um marcador desenhado pelo compositor.
    final reopened = PMNode.fromJSON(
      schema,
      OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body,
    );
    expect(reopened.child(0).type.name, 'listItem');
    expect(reopened.child(0).attrs['kind'], 'ordered');
    expect(
      ((reopened.child(0).attrs['word'] as Map)['numPr'] as Map)['numId'],
      isNot(0),
    );
  });

  group('aba Inserir', () {
    DomElement tab(String text) {
      for (final t in host.querySelectorAll('.dq-office-ribbon-tab')) {
        if (t.textContent == text) return t;
      }
      throw StateError('aba não encontrada');
    }

    DomElement byTitlePrefix(String prefix) {
      for (final b in host.querySelectorAll('.dq-office-btn')) {
        final title = b.getAttribute('title') ?? '';
        if (title.startsWith(prefix)) return b;
      }
      throw StateError('botão $prefix não encontrado');
    }

    void click(DomElement el) => (el as FakeDomElement)
        .dispatchEvent('click', FakeDomMouseEvent(type: 'click', target: el));

    void caretAt(int position) {
      const map = OfficeDomPositionMap();
      final pages = host.querySelector('.dq-office-pages')!;
      final p = map.domPositionFor(pages, position)!;
      adapter.setSelectionByNodes(p.node, p.offset, p.node, p.offset);
    }

    test('a quebra de página manda o resto do parágrafo para a próxima', () {
      final editor = mount(blocks: 3);
      final pagesBefore = editor.pageGraph.pages.length;
      caretAt(1 + 5); // meio do primeiro parágrafo
      click(tab('Inserir'));
      click(byTitlePrefix('Quebra de Página'));

      expect(editor.pageGraph.pages.length, pagesBefore + 1,
          reason: 'a quebra manual abre página nova');
      // O primeiro fragmento da página 2 é o bloco que carrega a quebra.
      final second = editor.pageGraph.pages[1].fragments.first;
      expect(second.docPos,
          editor.pageGraph.pages[1].signature.firstBlockOffset + 1);
      // E o PDF pagina IGUAL — mesma contagem.
      expect(OfficePdfService().fromPageGraph(editor.pageGraph).pageCount,
          editor.pageGraph.pages.length);
    });

    test('a quebra sobrevive ao undo', () {
      final editor = mount(blocks: 3);
      final before = editor.pageGraph.pages.length;
      caretAt(1 + 5);
      click(tab('Inserir'));
      click(byTitlePrefix('Quebra de Página'));
      expect(editor.pageGraph.pages.length, before + 1);

      // O listener de teclado vive na superfície de páginas, não no shell.
      final pages = host.querySelector('.dq-office-pages')!;
      (pages as FakeDomElement).dispatchEvent(
          'keydown',
          FakeDomKeyboardEvent(
              type: 'keydown', target: pages, key: 'z', ctrlKey: true));
      expect(editor.pageGraph.pages.length, before,
          reason: 'undo desfaz split E marca numa transação só');
    });

    test('inserir tabela cria a grade no grafo e na projeção', () {
      final editor = mount(blocks: 3);
      caretAt(1 + 5);
      click(tab('Inserir'));
      // Grid picker do Word: o botão abre a grade, a célula 3×3 insere.
      click(byTitlePrefix('Tabela'));
      final cell = gridCell(host, 3, 3);
      expect(cell, isNotNull, reason: 'o grid picker tem de abrir no overlay');
      click(cell!);

      var tables = 0;
      for (var i = 0; i < editor.state.doc.childCount; i++) {
        if (editor.state.doc.child(i).type.name == 'table') tables++;
      }
      expect(tables, 1);
      expect(
          editor.pageGraph.pages
              .expand((p) => p.fragments)
              .whereType<TableFragment>()
              .length,
          greaterThan(0),
          reason: 'a tabela tem de aparecer paginada');
      expect(count('.dq-office-table'), greaterThan(0));
      expect(count('.dq-office-table-cell'), 9,
          reason: '3×3 células projetadas');
    });
  });

  group('aba Arquivo', () {
    DomElement tab(String text) {
      for (final t in host.querySelectorAll('.dq-office-ribbon-tab')) {
        if (t.textContent == text) return t;
      }
      throw StateError('aba não encontrada');
    }

    DomElement button(String text) {
      for (final b in host.querySelectorAll('.dq-office-btn')) {
        if (b.textContent == text) return b;
      }
      throw StateError('botão não encontrado');
    }

    DomElement buttonByTitle(String title) {
      for (final b in host.querySelectorAll('.dq-office-btn')) {
        if (b.getAttribute('title') == title) return b;
      }
      throw StateError('botão não encontrado: $title');
    }

    void click(DomElement el) => (el as FakeDomElement)
        .dispatchEvent('click', FakeDomMouseEvent(type: 'click', target: el));

    String documentXmlOf(List<int> bytes) {
      final archive = ZipArchive.decodeBytes(Uint8List.fromList(bytes));
      final entry = archive.entries
          .firstWhere((entry) => entry.name == 'word/document.xml');
      return utf8.decode(entry.content);
    }

    const renderedHintSetup = PageSetupTwips(
      widthTwips: 5000,
      heightTwips: 1000,
      marginTopTwips: 0,
      marginRightTwips: 0,
      marginBottomTwips: 0,
      marginLeftTwips: 0,
    );

    Uint8List renderedHintDocx() {
      final marker = schema.node('opaqueInline', {
        'insert': {
          'qname': 'w:lastRenderedPageBreak',
          'officeXml': '<w:lastRenderedPageBreak/>',
          'runContent': true,
        }
      });
      final sourceDoc = schema.node(
        'doc',
        null,
        Fragment.from([
          schema.node(
            'paragraph',
            {
              'style': const {'lineTwips': 200, 'lineRule': 'exact'},
            },
            Fragment.from([
              schema.text('antes'),
              marker,
              schema.text('depois'),
            ]),
          ),
        ]),
      );
      final bytes = OfficeDocxCodec(schema: schema)
          .exportDocument(sourceDoc, pageSetup: renderedHintSetup);
      final archive = ZipArchive.decodeBytes(bytes);
      archive.setFile(
        'docProps/app.xml',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Properties xmlns="http://schemas.openxmlformats.org/'
          'officeDocument/2006/extended-properties">'
          '<Application>dart_quill test</Application><Pages>2</Pages>'
          '</Properties>',
        ),
      );
      return archive.encode();
    }

    void openRenderedHintDocx(OfficeWordEditor current, Uint8List sourceBytes) {
      final imported = OfficeDocxCodec(schema: schema).import(sourceBytes);
      current.openDocument(
        PMNode.fromJSON(schema, imported.snapshot.body),
        setup: OfficeDocxCodec.pageSetupOf(imported.snapshot),
        sections: OfficeDocxCodec.pageSetupsOf(imported.snapshot),
        sourceDocxBytes: sourceBytes,
        sourceMap: imported.snapshot.sourceMap,
        sourceFileName: 'hinted.docx',
      );
    }

    ({OfficeWordEditor current, Uint8List sourceBytes})
        mountRenderedHintDocx() {
      final current = OfficeWordEditor.mount(
        host: host,
        adapter: adapter,
        document: docOf(1),
        schema: schema,
        options: const OfficeWordEditorOptions(),
      );
      editor = current;
      final sourceBytes = renderedHintDocx();
      openRenderedHintDocx(current, sourceBytes);
      return (current: current, sourceBytes: sourceBytes);
    }

    test('Exportar PDF baixa as MESMAS páginas da tela', () async {
      final editor = mount(blocks: 120);
      final fake = adapter as FakeDomAdapter;
      fake.downloads.clear();

      click(tab('Arquivo'));
      click(button('PDF'));
      await settleAsyncDocxExport(fake);

      expect(fake.downloads, hasLength(1));
      final download = fake.downloads.single;
      expect(download.filename, endsWith('.pdf'));
      expect(String.fromCharCodes(download.bytes.take(5)), '%PDF-');
      expect(OfficePdfService().fromPageGraph(editor.pageGraph).pageCount,
          editor.pageGraph.pages.length);
    });

    test('Exportar DOCX gera um pacote que REABRE com o mesmo texto', () async {
      final editor = mount(blocks: 5);
      final fake = adapter as FakeDomAdapter;
      fake.downloads.clear();

      click(tab('Arquivo'));
      click(buttonByTitle('Exportar DOCX'));
      await settleAsyncDocxExport(fake);

      final download = fake.downloads.single;
      expect(download.filename, endsWith('.docx'));
      expect(download.bytes[0], 0x50, reason: 'assinatura ZIP (PK)');
      expect(download.bytes[1], 0x4B);

      // A prova que importa: reabrir pelo NOSSO importador devolve o texto.
      final reopened = OfficeDocxCodec(schema: schema)
          .import(Uint8List.fromList(download.bytes));
      final doc = PMNode.fromJSON(schema, reopened.snapshot.body);
      expect(doc.textBetween(0, doc.content.size, blockSeparator: ' '),
          contains('Parágrafo 0'));
      expect(doc.childCount, editor.state.doc.childCount);
    });

    test('documento novo exporta e reabre com o setup corrente', () {
      final editor = mount(blocks: 5);
      const setup = PageSetupTwips(
        widthTwips: 15840,
        heightTwips: 12240,
        marginTopTwips: 700,
        marginRightTwips: 800,
        marginBottomTwips: 900,
        marginLeftTwips: 1000,
      );

      editor.setPageSetup(setup);
      final snapshot =
          OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot;
      final reopened = OfficeDocxCodec.pageSetupOf(snapshot);

      expect(reopened.widthTwips, setup.widthTwips);
      expect(reopened.heightTwips, setup.heightTwips);
      expect(reopened.marginTopTwips, setup.marginTopTwips);
      expect(reopened.marginRightTwips, setup.marginRightTwips);
      expect(reopened.marginBottomTwips, setup.marginBottomTwips);
      expect(reopened.marginLeftTwips, setup.marginLeftTwips);
    });

    for (final sourceKind in ['novo', 'bytes', 'snapshot']) {
      test('cabeçalho e rodapé novos sobrevivem ao DOCX ($sourceKind)',
          () async {
        final editor = mount(blocks: 2);
        final codec = OfficeDocxCodec(schema: schema);
        if (sourceKind != 'novo') {
          final bytes = codec.exportDocument(docOf(2));
          final imported = codec.import(bytes).snapshot;
          editor.openDocument(PMNode.fromJSON(schema, imported.body),
              sourceDocxBytes: sourceKind == 'bytes' ? bytes : null,
              sourceMap: sourceKind == 'bytes' ? imported.sourceMap : null,
              sourceSnapshot: sourceKind == 'snapshot' ? imported : null);
        }
        for (final header in [true, false]) {
          final ref = editor.regionForPage(0, isHeader: header);
          editor.setRegionDocument(
              ref,
              schema.node(
                  'doc',
                  null,
                  Fragment.from(
                      [paragraph(header ? 'Cabeçalho novo' : 'Rodapé novo')])));
        }
        for (final bytes in [
          editor.exportDocx(),
          await editor.exportDocxAsync()
        ]) {
          final reopened = codec.import(bytes).snapshot;
          expect(
              OfficeDocxCodec.regionOf(reopened.headers, schema)!.textContent,
              'Cabeçalho novo');
          expect(
              OfficeDocxCodec.regionOf(reopened.footers, schema)!.textContent,
              'Rodapé novo');
          expect(PMNode.fromJSON(schema, reopened.body).textContent,
              isNot(contains('Cabeçalho novo')));
        }
      });
    }

    test('variantes novas são independentes e flags sobrevivem à reabertura',
        () async {
      final editor = mount(blocks: 60);
      final codec = OfficeDocxCodec(schema: schema);
      final bytes = codec.exportDocument(docOf(60));
      final imported = codec.import(bytes).snapshot;
      editor.openDocument(PMNode.fromJSON(schema, imported.body),
          sourceDocxBytes: bytes, sourceMap: imported.sourceMap);
      editor.setRegionDocument(editor.regionForPage(0, isHeader: true),
          schema.node('doc', null, Fragment.from([paragraph('Padrão')])));
      editor.headerFooter.enter(header: true, pageIndex: 0);
      editor.setHeaderFooterFlags(titlePage: true, evenAndOddHeaders: true);
      expect(editor.headerFooter.regionRef!.variant, 'first');
      expect(editor.activeView.state.doc.textContent, isEmpty);
      for (final pair in [(0, 'Primeira'), (1, 'Par'), (2, 'Padrão')]) {
        final ref = editor.regionForPage(pair.$1, isHeader: true);
        if (pair.$1 < 2) {
          editor.setRegionDocument(ref,
              schema.node('doc', null, Fragment.from([paragraph(pair.$2)])));
        } else {
          expect(ref.doc!.textContent, pair.$2);
        }
      }
      editor.headerFooter.exit();
      for (final saved in [
        editor.exportDocx(),
        await editor.exportDocxAsync()
      ]) {
        final reopened = codec.import(saved).snapshot;
        expect(OfficeDocxCodec.titlePageOf(reopened), isTrue);
        expect(OfficeDocxCodec.evenAndOddHeadersOf(reopened), isTrue);
        final headers =
            OfficeDocxCodec.regionVariantsOf(reopened.headers, schema);
        expect(headers.map((key, value) => MapEntry(key, value.textContent)),
            {'default': 'Padrão', 'first': 'Primeira', 'even': 'Par'});
      }
      editor.setHeaderFooterFlags(titlePage: false, evenAndOddHeaders: false);
      final disabled = codec.import(editor.exportDocx()).snapshot;
      expect(OfficeDocxCodec.titlePageOf(disabled), isFalse);
      expect(OfficeDocxCodec.evenAndOddHeadersOf(disabled), isFalse);
      editor.setHeaderFooterFlags(titlePage: true, evenAndOddHeaders: true);
      expect(
          editor.regionForPage(0, isHeader: true).doc!.textContent, 'Primeira');
      expect(editor.regionForPage(1, isHeader: true).doc!.textContent, 'Par');
    });

    test('exportar preserva XML de cabeçalhos não editados', () async {
      final editor = mount(blocks: 1);
      final bytes = File('test/assets/docx/etp_corpus.docx').readAsBytesSync();
      final codec = OfficeDocxCodec(schema: schema);
      final imported = codec.import(bytes).snapshot;
      final headers =
          OfficeDocxCodec.regionVariantsOf(imported.headers, schema);
      final footers =
          OfficeDocxCodec.regionVariantsOf(imported.footers, schema);
      editor.openDocument(
        PMNode.fromJSON(schema, imported.body),
        setup: OfficeDocxCodec.pageSetupOf(imported),
        sections: OfficeDocxCodec.pageSetupsOf(imported),
        sourceDocxBytes: bytes,
        sourceMap: imported.sourceMap,
        header: headers['default'],
        footer: footers['default'],
        headerVariants: headers,
        footerVariants: footers,
      );
      final source = ZipArchive.decodeBytes(bytes);
      for (final saved in [
        editor.exportDocx(),
        await editor.exportDocxAsync()
      ]) {
        final archive = ZipArchive.decodeBytes(saved);
        for (final path in [
          'word/header1.xml',
          'word/header2.xml',
          'word/footer1.xml',
          'word/footer2.xml'
        ]) {
          expect(archive.readBytes(path), source.readBytes(path),
              reason: 'região intocada deve ser preservada byte a byte: $path');
        }
      }
    });

    test('editar cabeçalho preserva imagens na parte correta do DOCX', () {
      final editor = mount(blocks: 1);
      final bytes = File('test/assets/docx/etp_corpus.docx').readAsBytesSync();
      final codec = OfficeDocxCodec(schema: schema);
      final imported = codec.import(bytes).snapshot;
      final headers =
          OfficeDocxCodec.regionVariantsOf(imported.headers, schema);
      List<String> images(PMNode doc) {
        final result = <String>[];
        doc.descendants((node, pos, parent, index) {
          if (node.type.name == 'image')
            result.add(node.attrs['src'] as String);
          return true;
        });
        return result;
      }

      final entry =
          headers.entries.firstWhere((e) => images(e.value).isNotEmpty);
      final before = images(entry.value);
      editor.openDocument(PMNode.fromJSON(schema, imported.body),
          setup: OfficeDocxCodec.pageSetupOf(imported),
          sourceDocxBytes: bytes,
          sourceMap: imported.sourceMap,
          headerVariants: headers,
          header: headers['default']);
      final modified = schema.node(
          'doc',
          null,
          entry.value.content
              .append(Fragment.from([paragraph('Cabeçalho editado')])));
      editor.setRegionDocument(
          OfficeRegionRef(isHeader: true, variant: entry.key, doc: entry.value),
          modified);
      final reopened = codec.import(editor.exportDocx()).snapshot;
      final savedHeaders =
          OfficeDocxCodec.regionVariantsOf(reopened.headers, schema);
      expect(images(savedHeaders[entry.key]!), before,
          reason: 'relacionamento e bytes das imagens sobrevivem à edição');
      expect(
          savedHeaders[entry.key]!.textContent, contains('Cabeçalho editado'));
    });

    test('DOCX aberto só regenera sectPr depois de alterar Layout', () {
      final editor = mount(blocks: 5);
      final codec = OfficeDocxCodec(schema: schema);
      const sourceSetup = PageSetupTwips(
        widthTwips: 12240,
        heightTwips: 15840,
        marginTopTwips: 600,
        marginRightTwips: 700,
        marginBottomTwips: 800,
        marginLeftTwips: 900,
      );
      final sourceBytes = codec.exportDocument(
        schema.node(
            'doc', null, Fragment.from([paragraph('Documento importado')])),
        pageSetup: sourceSetup,
      );
      final imported = codec.import(sourceBytes);
      final importedDoc = PMNode.fromJSON(schema, imported.snapshot.body);

      editor.openDocument(
        importedDoc,
        setup: OfficeDocxCodec.pageSetupOf(imported.snapshot),
        sections: OfficeDocxCodec.pageSetupsOf(imported.snapshot),
        sourceDocxBytes: sourceBytes,
        sourceMap: imported.snapshot.sourceMap,
      );
      expect(documentXmlOf(editor.exportDocx()), documentXmlOf(sourceBytes),
          reason: 'abrir e salvar sem usar Layout preserva o sectPr original');

      const changed = PageSetupTwips(
        widthTwips: 16838,
        heightTwips: 11906,
        marginTopTwips: 1000,
        marginRightTwips: 1100,
        marginBottomTwips: 1200,
        marginLeftTwips: 1300,
      );
      editor.setPageSetup(changed);
      final saved = editor.exportDocx();
      final reopened =
          OfficeDocxCodec.pageSetupOf(codec.import(saved).snapshot);

      expect(documentXmlOf(saved), isNot(documentXmlOf(sourceBytes)));
      expect(reopened.widthTwips, changed.widthTwips);
      expect(reopened.heightTwips, changed.heightTwips);
      expect(reopened.marginTopTwips, changed.marginTopTwips);
      expect(reopened.marginRightTwips, changed.marginRightTwips);
      expect(reopened.marginBottomTwips, changed.marginBottomTwips);
      expect(reopened.marginLeftTwips, changed.marginLeftTwips);
    });

    test('save e zoom não reativam hints depois de editar só formatação',
        () async {
      final session = mountRenderedHintDocx();
      final current = session.current;
      final fake = adapter as FakeDomAdapter;
      fake.downloads.clear();

      expect(current.pageGraph.pages, hasLength(2));
      expect(current.pageGraph.honoredRenderedPageBreakHints, isTrue);
      expect(current.view.renderedPageBreakHintsValid, isTrue);

      final bold = schema.marks['bold']!.create();
      current.dispatch(current.state.tr..addMark(1, 6, bold));
      expect(current.pageGraph.pages, hasLength(1));
      expect(current.pageGraph.honoredRenderedPageBreakHints, isFalse);
      expect(current.view.renderedPageBreakHintsValid, isFalse);
      expect(current.isDirty, isTrue);

      await current.saveDocx();
      expect(current.isDirty, isFalse);
      expect(fake.downloads, hasLength(1));
      expect(
        RegExp(r'<w:lastRenderedPageBreak\b')
            .allMatches(documentXmlOf(fake.downloads.single.bytes))
            .length,
        0,
      );

      current.setZoom(1.5);
      expect(current.pageGraph.pages, hasLength(1));
      expect(current.pageGraph.honoredRenderedPageBreakHints, isFalse,
          reason: 'remount do zoom não pode ressuscitar o cache salvo antigo');
      expect(current.view.renderedPageBreakHintsValid, isFalse);

      openRenderedHintDocx(current, session.sourceBytes);
      expect(current.pageGraph.pages, hasLength(2));
      expect(current.pageGraph.honoredRenderedPageBreakHints, isTrue,
          reason: 'somente abrir outro DOCX inicia um novo ciclo de hints');
      expect(current.view.renderedPageBreakHintsValid, isTrue);
    });

    test('alterar papel invalida hints na tela e no DOCX salvo', () {
      final session = mountRenderedHintDocx();
      final current = session.current;

      expect(current.pageGraph.pages, hasLength(2));
      expect(current.pageGraph.honoredRenderedPageBreakHints, isTrue);

      current.setPageSetup(const PageSetupTwips(
        widthTwips: 5000,
        heightTwips: 2000,
        marginTopTwips: 0,
        marginRightTwips: 0,
        marginBottomTwips: 0,
        marginLeftTwips: 0,
      ));

      expect(current.pageGraph.pages, hasLength(1));
      expect(current.pageGraph.honoredRenderedPageBreakHints, isFalse);
      expect(current.view.renderedPageBreakHintsValid, isFalse);
      expect(
        RegExp(r'<w:lastRenderedPageBreak\b')
            .allMatches(documentXmlOf(current.exportDocx()))
            .length,
        0,
      );
    });

    test('Exportar Delta gera JSON Quill que reimporta', () {
      final editor = mount(blocks: 5);
      final fake = adapter as FakeDomAdapter;
      fake.downloads.clear();

      click(tab('Arquivo'));
      click(buttonByTitle('Exportar Delta Quill (.json)'));

      final download = fake.downloads.single;
      expect(download.filename, endsWith('.json'));
      final decoded = jsonDecode(utf8.decode(download.bytes)) as Map;
      final imported = importQuillDelta(decoded['ops'] as List, schema).doc;
      expect(imported.textContent, editor.state.doc.textContent);
    });

    test('Abrir Delta substitui o documento pelo arquivo escolhido', () {
      final editor = mount(blocks: 5);
      final fake = adapter as FakeDomAdapter;
      fake.filePicks.clear();

      click(tab('Arquivo'));
      click(buttonByTitle('Abrir Delta Quill (.json)'));
      final request = fake.filePicks.single;
      expect(request.accept, contains('.json'));
      request.onFile(
          'novo.json',
          Uint8List.fromList(utf8.encode(jsonEncode({
            'ops': [
              {'insert': 'Documento aberto\n'}
            ]
          }))));

      expect(editor.state.doc.textContent, contains('Documento aberto'));
      expect(editor.regionForPage(0, isHeader: true).doc!.textContent, isEmpty);
      expect(editor.regionForPage(0, isHeader: false).doc!.textContent, isEmpty);
      final reopened = OfficeDocxCodec(schema: schema)
          .import(editor.exportDocx()).snapshot;
      for (final regions in [reopened.headers, reopened.footers]) {
        expect(OfficeDocxCodec.regionVariantsOf(regions, schema).values
            .every((region) => region.textContent.isEmpty), isTrue);
      }
    });

    test('Abrir Delta limpa página, variantes e sessão do arquivo anterior', () async {
      final current = mount(blocks: 5);
      final codec = OfficeDocxCodec(schema: schema);
      final previous = schema.node('doc', null,
          Fragment.from([paragraph('Arquivo anterior')]));
      final region = schema.node('doc', null,
          Fragment.from([paragraph('Região anterior')]));
      const previousSetup = PageSetupTwips(
        widthTwips: 16838, heightTwips: 11906,
        marginLeftTwips: 2500, columnCount: 2, pageColor: '#ffeeaa',
      );
      final bytes = codec.exportDocument(previous,
          pageSetup: previousSetup, headers: {'default': region},
          footers: {'default': region});
      final snapshot = codec.import(bytes).snapshot;
      current.openDocument(previous,
          setup: previousSetup, sections: [previousSetup],
          header: region, footer: region,
          headerVariants: {'default': region, 'first': region, 'even': region},
          footerVariants: {'default': region, 'first': region, 'even': region},
          titlePage: true, evenAndOddHeaders: true,
          sourceDocxBytes: bytes, sourceMap: snapshot.sourceMap);
      current.headerFooter.enter(header: true, pageIndex: 0);
      final fake = adapter as FakeDomAdapter;
      fake.filePicks.clear();
      click(tab('Arquivo'));
      click(buttonByTitle('Abrir Delta Quill (.json)'));
      // A lista de operações sem envelope também é um Delta aceito.
      fake.filePicks.single.onFile('documento-limpo.json',
          Uint8List.fromList(utf8.encode('[{"insert":"Somente o novo corpo\\n"}]')));

      expect(current.documentBaseName, 'documento-limpo');
      expect(current.headerFooter.isActive, isFalse);
      expect(current.state.doc.textContent, 'Somente o novo corpo');
      expect(current.pageSetup.widthTwips, const PageSetupTwips().widthTwips);
      expect(current.pageSetup.marginLeftTwips,
          const PageSetupTwips().marginLeftTwips);
      expect(current.pageSetup.columnCount, isNull);
      expect(current.pageSetup.pageColor, isNull);
      for (final saved in [current.exportDocx(), await current.exportDocxAsync()]) {
        final reopened = codec.import(saved).snapshot;
        expect(PMNode.fromJSON(schema, reopened.body).textContent,
            'Somente o novo corpo');
        expect(OfficeDocxCodec.titlePageOf(reopened), isFalse);
        expect(OfficeDocxCodec.evenAndOddHeadersOf(reopened), isFalse);
        for (final regions in [reopened.headers, reopened.footers]) {
          final variants = OfficeDocxCodec.regionVariantsOf(regions, schema);
          expect(variants.keys, isNot(contains('first')));
          expect(variants.keys, isNot(contains('even')));
          expect(variants.values.every((region) => region.textContent.isEmpty), isTrue);
        }
        final setup = OfficeDocxCodec.pageSetupOf(reopened);
        expect(setup.widthTwips, const PageSetupTwips().widthTwips);
        expect(setup.columnCount ?? 1, 1);
        expect(setup.pageColor, isNull);
      }
    });

    test('Abrir DOCX substitui conteúdo e geometria', () async {
      final editor = mount(blocks: 5);
      final fake = adapter as FakeDomAdapter;
      fake.filePicks.clear();
      final importedDoc = schema.node(
          'doc', null, Fragment.from([paragraph('Conteúdo vindo do DOCX')]));
      final bytes = OfficeDocxCodec(schema: schema).exportDocument(importedDoc);

      click(tab('Arquivo'));
      click(buttonByTitle('Abrir arquivo DOCX'));
      final request = fake.filePicks.single;
      expect(request.accept, '.docx');
      final beforeOpen = editor.state.doc;
      request.onFile('novo.docx', bytes);
      await settleAsyncFileOpen(() => !identical(editor.state.doc, beforeOpen));

      expect(editor.state.doc.textContent, contains('Conteúdo vindo do DOCX'));
      expect(editor.pageGraph.pages, isNotEmpty);
    });

    test('TR aberto mantém o nome original em DOCX, PDF e Delta', () async {
      final current = OfficeWordEditor.mount(
        host: host,
        adapter: adapter,
        document: docOf(5),
        schema: schema,
        options: const OfficeWordEditorOptions(
          title: 'Estudo Técnico Preliminar',
          showTitleBar: true,
        ),
      );
      editor = current;
      final fake = adapter as FakeDomAdapter;
      fake.filePicks.clear();
      fake.downloads.clear();
      final bytes = OfficeDocxCodec(schema: schema).exportDocument(
        schema.node('doc', null, Fragment.from([paragraph('Conteúdo do TR')])),
      );
      const originalName =
          'PGCTIC1_-_TR_-_SISTEMA_GESTAO_PUBLICA__Recuperação_Automática_.docx';
      const stem =
          'PGCTIC1_-_TR_-_SISTEMA_GESTAO_PUBLICA__Recuperação_Automática_';

      click(tab('Arquivo'));
      click(buttonByTitle('Abrir arquivo DOCX'));
      final beforeOpen = current.state.doc;
      fake.filePicks.single.onFile(originalName, bytes);
      await settleAsyncFileOpen(
          () => !identical(current.state.doc, beforeOpen));

      expect(current.documentBaseName, stem);
      expect(host.querySelector('.dq-office-doc-title')!.textContent, stem,
          reason: 'o título inicial do ETP não pode vazar para o TR aberto');

      click(button('PDF'));
      await settleAsyncDocxExport(fake);
      expect(fake.downloads.single.filename, '$stem.pdf');

      fake.downloads.clear();
      click(buttonByTitle('Exportar Delta Quill (.json)'));
      expect(fake.downloads.single.filename, '$stem.json');

      fake.downloads.clear();
      click(buttonByTitle('Exportar DOCX'));
      await settleAsyncDocxExport(fake);
      expect(fake.downloads.single.filename, originalName,
          reason: 'salvar TR não pode usar o nome do ETP da demonstração');
    });

    test('Ctrl+S impede o save do navegador e baixa DOCX assíncrono', () async {
      final current = OfficeWordEditor.mount(
        host: host,
        adapter: adapter,
        document: docOf(5),
        schema: schema,
        options: const OfficeWordEditorOptions(title: 'Contrato novo.docx'),
      );
      editor = current;
      final fake = adapter as FakeDomAdapter;
      fake.downloads.clear();

      current.dispatch(current.state.tr..insertText('SALVO POR CTRL S ', 1));
      expect(current.isDirty, isTrue);
      expect(host.getAttribute('data-dq-office-dirty'), 'true');

      final shortcut = FakeDomKeyboardEvent(
        type: 'keydown',
        target: host,
        key: 's',
        ctrlKey: true,
      );
      (host as FakeDomElement).dispatchEvent('keydown', shortcut);
      expect(shortcut.defaultPrevented, isTrue,
          reason: 'Ctrl+S não pode abrir o diálogo de salvar página');
      await settleAsyncDocxExport(fake);

      final download = fake.downloads.single;
      expect(download.filename, 'Contrato novo.docx',
          reason: 'options.title continua sendo o fallback de documento novo');
      expect(current.isDirty, isFalse);
      expect(host.getAttribute('data-dq-office-dirty'), 'false');
      final reopened = OfficeDocxCodec(schema: schema)
          .import(Uint8List.fromList(download.bytes));
      final saved = PMNode.fromJSON(schema, reopened.snapshot.body);
      expect(saved.textContent, contains('SALVO POR CTRL S'));
    });

    test('DOCX importado é baixado pela rota preservadora', () async {
      final editor = mount(blocks: 5);
      final fake = adapter as FakeDomAdapter;
      fake.filePicks.clear();
      fake.downloads.clear();
      final original =
          File('test/assets/docx/etp_corpus.docx').readAsBytesSync();

      click(tab('Arquivo'));
      click(buttonByTitle('Abrir arquivo DOCX'));
      final beforeOpen = editor.state.doc;
      fake.filePicks.single.onFile('etp.docx', original);
      await settleAsyncFileOpen(() => !identical(editor.state.doc, beforeOpen));

      // Uma edição real na árvore força o patch do parágrafo, enquanto as
      // tabelas e as demais partes de origem precisam continuar no pacote.
      editor.dispatch(editor.state.tr..insertText('MARCADOR SALVO ', 1));
      click(buttonByTitle('Exportar DOCX'));
      await settleAsyncDocxExport(fake);

      final before = documentXmlOf(original);
      final after = documentXmlOf(fake.downloads.single.bytes);
      expect(after, contains('MARCADOR SALVO'));
      expect(
          '<w:tbl'.allMatches(after).length, '<w:tbl'.allMatches(before).length,
          reason: 'a exportação da UI não pode descartar tabelas importadas');
    });

    test('todas as seções abertas chegam ao paginador', () {
      final editor = mount(blocks: 5);
      const portrait = PageSetupTwips(widthTwips: 10000, heightTwips: 16000);
      const landscape = PageSetupTwips(widthTwips: 16000, heightTwips: 10000);
      final endOfFirstSection = schema.node(
        'paragraph',
        {
          'style': {'sectionBreak': true}
        },
        Fragment.from([schema.text('Fim da primeira seção')]),
      );
      final doc = schema.node(
        'doc',
        null,
        Fragment.from([
          endOfFirstSection,
          paragraph('Conteúdo da segunda seção'),
        ]),
      );

      editor.openDocument(
        doc,
        setup: portrait,
        sections: const [portrait, landscape],
      );

      expect(editor.pageGraph.pages.first.setup, portrait);
      expect(editor.pageGraph.pages.last.setup, landscape);
      editor.headerFooter
          .enter(header: true, pageIndex: editor.pageGraph.pages.length - 1);
      expect(
          host.querySelector('.dq-office-vruler-track')!.getAttribute('style'),
          'height:${landscape.heightTwips * editor.pxPerTwip}px;');
      expect(
          host
              .querySelector('.dq-office-vruler-slot')!
              .getAttribute('data-page'),
          '${editor.pageGraph.pages.length - 1}');
    });
  });

  test('zoom reconstrói as réguas na nova escala', () {
    final editor = mount();
    final widthBefore =
        host.querySelector('.dq-office-ruler-center')!.getAttribute('style');
    editor.setZoom(1.5);
    final widthAfter =
        host.querySelector('.dq-office-ruler-center')!.getAttribute('style');
    expect(widthAfter, isNot(widthBefore),
        reason: 'régua na escala antiga com página na nova era o bug');
  });

  group('title bar opcional', () {
    test('desligada por padrão — a aplicação hospedeira tem a sua', () {
      mount();
      expect(count('.dq-office-titlebar'), 0);
    });

    test('ligada quando pedida', () {
      editor = OfficeWordEditor.mount(
        host: host,
        adapter: adapter,
        document: docOf(5),
        schema: schema,
        options: const OfficeWordEditorOptions(showTitleBar: true),
      );
      expect(count('.dq-office-titlebar'), 1);
    });
  });

  group('régua: marcadores de recuo', () {
    void caretAt(int position) {
      const map = OfficeDomPositionMap();
      final pages = host.querySelector('.dq-office-pages')!;
      final p = map.domPositionFor(pages, position)!;
      adapter.setSelectionByNodes(p.node, p.offset, p.node, p.offset);
    }

    test('a horizontal fica sob a ribbon, fora do canvas', () {
      mount();
      final canvas = host.querySelector('.dq-office-canvas')!;
      expect(canvas.querySelectorAll('.dq-office-ruler').length, 0);
      expect(host.querySelectorAll('.dq-office-ruler').length, 1,
          reason: 'a faixa horizontal pertence ao chrome sob a ribbon');
      expect(count('.dq-office-ruler-corner'), 1);
      expect(count('.dq-office-indent-first'), 1);
      expect(count('.dq-office-indent-left'), 1);
      expect(count('.dq-office-indent-right'), 1);
    });

    test('arrastar o recuo esquerdo aplica a transação no parágrafo', () {
      final editor = mount(blocks: 5);
      caretAt(1);
      editor.view.syncSelectionFromDom();

      final marker = host.querySelector('.dq-office-indent-left')!;
      (marker as FakeDomElement).dispatchEvent('pointerdown',
          FakeDomMouseEvent(type: 'pointerdown', target: marker, clientX: 100));
      final canvas = host.querySelector('.dq-office-canvas')!;
      (canvas as FakeDomElement).dispatchEvent('pointerup',
          FakeDomMouseEvent(type: 'pointerup', target: canvas, clientX: 176));

      // 76px / (96/72/20) px por twip = 1140 twips (~2 cm).
      final style = editor.state.doc.child(0).attrs['style'] as Map;
      expect(style['indentTwips'], closeTo(1140, 20));
      // E o LAYOUT honra: o fragmento sai recuado na tela e no PDF.
      expect(
          editor.pageGraph.pages.first.fragments
              .whereType<BlockFragment>()
              .first
              .indentTwips,
          closeTo(1140, 20));
    });

    test('recuo de primeira linha desloca só a primeira LINHA', () {
      final editor = mount(blocks: 5);
      caretAt(1);
      editor.view.syncSelectionFromDom();

      final marker = host.querySelector('.dq-office-indent-first')!;
      (marker as FakeDomElement).dispatchEvent('pointerdown',
          FakeDomMouseEvent(type: 'pointerdown', target: marker, clientX: 100));
      final canvas = host.querySelector('.dq-office-canvas')!;
      (canvas as FakeDomElement).dispatchEvent('pointerup',
          FakeDomMouseEvent(type: 'pointerup', target: canvas, clientX: 138));

      final block = editor.pageGraph.pages.first.fragments
          .whereType<BlockFragment>()
          .first;
      expect(block.lines.first.indentTwips, greaterThan(400),
          reason: 'primeira linha deslocada');
      if (block.lines.length > 1) {
        expect(block.lines[1].indentTwips, 0,
            reason: 'as demais linhas ficam na base do bloco');
      }
    });
  });

  group('abas contextuais de Tabela', () {
    DomElement tab(String text) {
      for (final t in host.querySelectorAll('.dq-office-ribbon-tab')) {
        if (t.textContent == text) return t;
      }
      throw StateError('aba não encontrada');
    }

    DomElement byTitle(String title) {
      for (final b in host.querySelectorAll('.dq-office-btn')) {
        if ((b.getAttribute('title') ?? '') == title) return b;
      }
      throw StateError('botão não encontrado: ' + title);
    }

    void click(DomElement el) => (el as FakeDomElement)
        .dispatchEvent('click', FakeDomMouseEvent(type: 'click', target: el));

    int caretIntoTable(OfficeWordEditor editor) {
      var offset = 0;
      for (var i = 0; i < editor.state.doc.childCount; i++) {
        final child = editor.state.doc.child(i);
        if (child.type.name == 'table') {
          final pos = offset + 4; // table>row>cell>paragraph>texto
          editor.view.dispatch(editor.state.tr
            ..setSelection(TextSelection.create(editor.state.doc, pos)));
          return pos;
        }
        offset += child.nodeSize;
      }
      throw StateError('tabela não encontrada');
    }

    OfficeWordEditor mountWithTable() {
      final editor = mount(blocks: 3);
      click(tab('Inserir'));
      click(byTitle('Tabela'));
      click(gridCell(host, 3, 3)!);
      return editor;
    }

    PMNode tableOf(OfficeWordEditor editor) {
      for (var i = 0; i < editor.state.doc.childCount; i++) {
        if (editor.state.doc.child(i).type.name == 'table') {
          return editor.state.doc.child(i);
        }
      }
      throw StateError('tabela não encontrada');
    }

    test('as DUAS abas aparecem com a seleção NA tabela e somem fora', () {
      final editor = mountWithTable();
      final tableTab = tab('Tabela Layout');
      final designTab = tab('Design da Tabela');
      // Inserir deixa a seleção DENTRO da tabela — as abas já aparecem, como
      // no Word.
      expect(tableTab.classes.contains('dq-office-ribbon-tab-hidden'), isFalse);
      expect(
          designTab.classes.contains('dq-office-ribbon-tab-hidden'), isFalse);

      // Fora = DEPOIS da tabela (ela foi inserida no início do documento,
      // então pos 1 fica dentro dela).
      var outside = 0;
      for (var i = 0; i < editor.state.doc.childCount; i++) {
        outside += editor.state.doc.child(i).nodeSize;
        if (editor.state.doc.child(i).type.name == 'table') break;
      }
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, outside + 1)));
      expect(tableTab.classes.contains('dq-office-ribbon-tab-hidden'), isTrue,
          reason: 'fora da tabela, a aba contextual some');
      expect(designTab.classes.contains('dq-office-ribbon-tab-hidden'), isTrue,
          reason: 'as duas somem juntas — o contexto é o mesmo');

      caretIntoTable(editor);
      expect(tableTab.classes.contains('dq-office-ribbon-tab-hidden'), isFalse,
          reason: 'a shell é contextual: seleção na tabela mostra as abas');
    });

    test('inserir linha abaixo', () {
      final editor = mountWithTable();
      caretIntoTable(editor);
      click(tab('Tabela Layout'));
      click(byTitle('Inserir linha abaixo'));
      expect(tableOf(editor).childCount, 4);
    });

    test('inserir coluna à direita em TODAS as linhas', () {
      final editor = mountWithTable();
      caretIntoTable(editor);
      click(tab('Tabela Layout'));
      click(byTitle('Inserir coluna à direita'));
      final table = tableOf(editor);
      for (var r = 0; r < table.childCount; r++) {
        expect(table.child(r).childCount, 4,
            reason: 'coluna entra em cada linha, não só na corrente');
      }
    });

    test('excluir linha e coluna', () {
      final editor = mountWithTable();
      caretIntoTable(editor);
      click(tab('Tabela Layout'));
      click(byTitle('Excluir linha'));
      expect(tableOf(editor).childCount, 2);
      caretIntoTable(editor);
      click(byTitle('Excluir coluna'));
      expect(tableOf(editor).child(0).childCount, 2);
    });

    test('excluir a tabela esconde as abas', () {
      final editor = mountWithTable();
      caretIntoTable(editor);
      click(tab('Tabela Layout'));
      click(byTitle('Excluir tabela'));
      for (var i = 0; i < editor.state.doc.childCount; i++) {
        expect(editor.state.doc.child(i).type.name, isNot('table'));
      }
      for (final name in const ['Tabela Layout', 'Design da Tabela']) {
        expect(
            tab(name).classes.contains('dq-office-ribbon-tab-hidden'), isTrue);
      }
    });

    // Os dois testes abaixo cobrem a FIAÇÃO (aba registrada, botão montado,
    // seleção sincronizada); o comportamento das operações em si está em
    // `table_format_test.dart`, sobre o modelo.
    test('Design da Tabela aplica bordas na célula do cursor', () {
      final editor = mountWithTable();
      caretIntoTable(editor);
      click(tab('Design da Tabela'));
      click(byTitle('Todas as bordas'));

      final cell = tableOf(editor).child(0).child(0);
      expect(((cell.attrs['word'] as Map)['borders'] as Map).keys.toSet(),
          {'top', 'bottom', 'left', 'right'});
    });

    test('Tabela Layout alinha o conteúdo da célula ao centro', () {
      final editor = mountWithTable();
      caretIntoTable(editor);
      click(tab('Tabela Layout'));
      click(byTitle('Alinhar Centralizado'));

      final cell = tableOf(editor).child(0).child(0);
      expect((cell.attrs['cell'] as Map)['verticalAlign'], 'center');
      expect((cell.attrs['word'] as Map)['vAlign'], 'center');
      expect(cell.child(0).attrs['align'], 'center');
    });
  });

  group('mini-UI contextual', () {
    void click(DomElement element) => (element as FakeDomElement).dispatchEvent(
        'click', FakeDomMouseEvent(type: 'click', target: element));

    void selectRange(int from, int to) {
      const map = OfficeDomPositionMap();
      final pages = host.querySelector('.dq-office-pages')!;
      final start = map.domPositionFor(pages, from)!;
      final end = map.domPositionFor(pages, to)!;
      adapter.setSelectionByNodes(
          start.node, start.offset, end.node, end.offset);
    }

    /// O `mouseup` que TERMINA a seleção — o gatilho da quickbar no Word.
    void finishSelection() {
      final canvas = host.querySelector('.dq-office-canvas') as FakeDomElement;
      canvas.dispatchEvent(
          'mouseup',
          FakeDomMouseEvent(
              type: 'mouseup', target: canvas, clientX: 120, clientY: 200));
    }

    test('selecionar texto abre a quickbar; colapsar fecha', () {
      mount(blocks: 3);
      expect(count('.dq-office-quickbar'), 0,
          reason: 'sem seleção não há mini toolbar');

      selectRange(1, 10);
      finishSelection();
      expect(count('.dq-office-quickbar'), 1);
      // Os controles que o Word oferece na mini toolbar.
      // O fake DOM só entende seletor simples: descemos pela subárvore.
      final bar = host.querySelector('.dq-office-quickbar')!;
      final titles = [
        for (final b in bar.querySelectorAll('.dq-office-btn'))
          b.getAttribute('title')
      ];
      expect(titles, containsAll(['Negrito (Ctrl+B)', 'Cor da Fonte']));

      selectRange(5, 5);
      finishSelection();
      expect(count('.dq-office-quickbar'), 0,
          reason: 'seleção colapsada dispensa a barra');
    });

    test('a quickbar formata a MESMA seleção e reflete o estado', () {
      final editor = mount(blocks: 3);
      selectRange(1, 10);
      finishSelection();

      final bar = host.querySelector('.dq-office-quickbar')!;
      DomElement quickbarButton(String title) {
        for (final b in bar.querySelectorAll('.dq-office-btn')) {
          if (b.getAttribute('title') == title) return b;
        }
        throw StateError('botão da quickbar não encontrado: $title');
      }

      final bold = quickbarButton('Negrito (Ctrl+B)');
      expect(bold.classes.contains('dq-office-btn-active'), isFalse);
      click(bold);

      expect(
          editor.state.doc
              .child(0)
              .firstChild!
              .marks
              .map((mark) => mark.type.name),
          contains('bold'),
          reason: 'a mini toolbar age na seleção que o usuário fez');
      expect(bold.classes.contains('dq-office-btn-active'), isTrue,
          reason: 'o botão acende pela mesma leitura de modelo da ribbon');
    });

    test('digitar dispensa a quickbar', () {
      mount(blocks: 3);
      selectRange(1, 10);
      finishSelection();
      expect(count('.dq-office-quickbar'), 1);

      final canvas = host.querySelector('.dq-office-canvas') as FakeDomElement;
      canvas.dispatchEvent('keydown',
          FakeDomKeyboardEvent(type: 'keydown', target: canvas, key: 'a'));
      expect(count('.dq-office-quickbar'), 0);
    });

    test('botão direito abre o menu do EDITOR, não o do browser', () {
      mount(blocks: 3);
      final canvas = host.querySelector('.dq-office-canvas') as FakeDomElement;
      final event = FakeDomMouseEvent(
          type: 'contextmenu', target: canvas, clientX: 80, clientY: 90);
      canvas.dispatchEvent('contextmenu', event);

      expect(event.defaultPrevented, isTrue,
          reason: 'sem preventDefault o menu nativo aparece por cima');
      expect(count('.dq-office-menu'), 1);
      final labels = [
        for (final item in host.querySelectorAll('.dq-office-menu-label'))
          item.textContent
      ];
      expect(labels, containsAll(['Recortar', 'Copiar', 'Colar', 'Negrito']));
      // Fora de tabela, os itens de tabela não existem — o menu é contextual.
      expect(labels, isNot(contains('Excluir Linha')));
    });

    test('o menu de contexto ganha os itens de tabela dentro de uma', () {
      final editor = mount(blocks: 3);
      click(host
          .querySelectorAll('.dq-office-ribbon-tab')
          .firstWhere((tab) => tab.textContent == 'Inserir'));
      click(host
          .querySelectorAll('.dq-office-btn')
          .firstWhere((button) => button.getAttribute('title') == 'Tabela'));
      click(gridCell(host, 3, 3)!);

      var tablePos = -1;
      var offset = 0;
      for (var i = 0; i < editor.state.doc.childCount; i++) {
        final child = editor.state.doc.child(i);
        if (child.type.name == 'table') {
          tablePos = offset + 4;
          break;
        }
        offset += child.nodeSize;
      }
      expect(tablePos, greaterThan(0), reason: 'a tabela foi inserida');
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, tablePos)));

      final canvas = host.querySelector('.dq-office-canvas') as FakeDomElement;
      canvas.dispatchEvent(
          'contextmenu',
          FakeDomMouseEvent(
              type: 'contextmenu', target: canvas, clientX: 10, clientY: 10));

      final labels = [
        for (final item in host.querySelectorAll('.dq-office-menu-label'))
          item.textContent
      ];
      expect(labels, containsAll(['Excluir Linha', 'Excluir Tabela']));
    });

    test('Esc fecha o popup aberto', () {
      mount(blocks: 3);
      final canvas = host.querySelector('.dq-office-canvas') as FakeDomElement;
      canvas.dispatchEvent(
          'contextmenu',
          FakeDomMouseEvent(
              type: 'contextmenu', target: canvas, clientX: 10, clientY: 10));
      expect(count('.dq-office-menu'), 1);

      (adapter.document as FakeDomDocument).dispatchEvent(
          'keydown', FakeDomKeyboardEvent(type: 'keydown', key: 'Escape'));
      expect(count('.dq-office-menu'), 0);
    });
  });

  group('paginação progressiva', () {
    OfficeWordEditor mountProgressive({int blocks = 400}) =>
        editor = OfficeWordEditor.mount(
          host: host,
          adapter: adapter,
          document: docOf(blocks),
          schema: schema,
          options: const OfficeWordEditorOptions(
            footerText: 'Página {PAGE} de {NUMPAGES}',
            progressivePagination: OfficeProgressivePagination(
              initialPages: 3,
              pagesPerSlice: 4,
            ),
          ),
        );

    test('a primeira projeção é PARCIAL e o total cresce em background',
        () async {
      final reference = mount(blocks: 400);
      final totalPages = reference.pageGraph.pages.length;
      expect(totalPages, greaterThan(6));
      editor!.dispose();

      final progressive = mountProgressive();
      expect(progressive.pageGraph.isPartial, isTrue,
          reason: 'a abertura projeta só as primeiras páginas');
      expect(progressive.pageGraph.pages.length, lessThan(totalPages));
      expect(host.getAttribute('data-dq-office-pagination'), 'partial');

      await settleAsyncFileOpen(() => !progressive.pageGraph.isPartial);
      expect(progressive.pageGraph.pages.length, totalPages,
          reason: 'as fatias completam o MESMO grafo do compose único');
      expect(host.getAttribute('data-dq-office-pagination'), 'complete');
      final status = host.querySelector('.dq-office-statusbar')!;
      expect(status.textContent, contains('de $totalPages'));
    });

    test('editar durante a paginação cancela as fatias e compõe inteiro',
        () async {
      final progressive = mountProgressive();
      expect(progressive.pageGraph.isPartial, isTrue);

      progressive.dispatch(progressive.state.tr..insertText('EDIT', 1, 1));
      expect(progressive.pageGraph.isPartial, isFalse,
          reason: 'a edição não pode conviver com um grafo sem cauda');
      expect(progressive.state.doc.textBetween(1, 5), 'EDIT');
      // As fatias antigas foram canceladas: nada muda depois delas.
      final pages = progressive.pageGraph.pages.length;
      await settleAsyncFileOpen(() => true);
      expect(progressive.pageGraph.pages.length, pages);
    });

    test('dispose no meio da paginação não deixa fatias vivas', () async {
      final progressive = mountProgressive();
      expect(progressive.pageGraph.isPartial, isTrue);
      progressive.dispose();
      editor = null;
      // Nenhuma exceção de fatia órfã nas voltas seguintes do event loop.
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    });
  });

  test('dispose devolve o host vazio', () {
    final editor = mount();
    editor.dispose();
    expect(host.firstChild, isNull);
    expect(host.classes.contains('dq-office-app'), isFalse);
  });
}
