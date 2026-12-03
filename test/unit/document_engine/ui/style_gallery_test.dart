/// F8 — a galeria DINÂMICA de estilos da aba Página Inicial.
///
/// O que estes testes protegem:
/// * a galeria mostra os estilos DO DOCUMENTO quando existe catálogo, e não
///   regride para os quatro fixos quando ele não existe;
/// * o cartão aceso é o do `w:styleId` do bloco — não o do NOME, que muda;
/// * aplicar um cartão grava as três coisas que fazem o estilo aparecer na
///   tela E no DOCX (styleId, apresentação resolvida e marcas dos runs);
/// * o diálogo só oferece propriedades que o compositor honra.
@TestOn('vm')
library;

import 'package:test/test.dart';
import 'package:dart_quill/src/office/document/docx/reader.dart' show DocxReader;

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/dialogs/style_dialog.dart';
import 'package:dart_quill/src/document_engine/ui/ribbon_actions.dart'
    as actions;
import 'package:dart_quill/src/platform/dom.dart';

import '../../../support/fake_dom.dart';
import '../../../support/test_helpers.dart';

const String _stylesXml =
    '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:docDefaults><w:rPrDefault><w:rPr>'
    '<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/>'
    '<w:sz w:val="24"/></w:rPr></w:rPrDefault></w:docDefaults>'
    '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
    '<w:name w:val="Normal"/><w:qFormat/></w:style>'
    // Ttulo1 sem qFormat e sem formatação própria: existe só para dar a
    // Nivel01 a MESMA herança do corpus real (Nivel01 → Ttulo1), que é o que
    // faz o estilo ser reconhecido como de título.
    '<w:style w:type="paragraph" w:styleId="Ttulo1">'
    '<w:name w:val="heading 1"/><w:basedOn w:val="Normal"/></w:style>'
    '<w:style w:type="paragraph" w:styleId="Nivel01">'
    '<w:name w:val="Nivel 01"/><w:basedOn w:val="Ttulo1"/><w:qFormat/>'
    '<w:pPr><w:jc w:val="center"/><w:spacing w:before="240"/></w:pPr>'
    '<w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial"/><w:b/>'
    '<w:sz w:val="28"/><w:color w:val="C00000"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="SemGaleria">'
    '<w:name w:val="Sem Galeria"/><w:basedOn w:val="Normal"/></w:style>'
    '</w:styles>';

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

  /// Um documento como o importador o produz: `word.styleId` no bloco e a
  /// apresentação já RESOLVIDA em `attrs['style']`, com as marcas dos runs
  /// achatadas da cascata. Reproduzir isso é o que torna o teste honesto —
  /// um doc "limpo" esconderia justamente o conflito marca × bloco.
  PMNode importedDoc() {
    final catalog = OfficeStyleCatalog.fromStylesXml(_stylesXml);
    PMNode block(String styleId, String text) {
      final style = catalog[styleId]!;
      return schema.node(
        styleId == 'Nivel01' ? 'heading' : 'paragraph',
        {
          if (styleId == 'Nivel01') 'level': 1,
          'word': {'styleId': styleId},
          'style': catalog.blockStyleOf(styleId),
        },
        Fragment.from([
          schema.text(text, [
            schema.marks['font']!.create(
                {'value': style.formatting.family ?? 'Times New Roman'}),
            schema.marks['size']!.create(
                {'value': '${(style.formatting.sizePt ?? 12).round()}pt'}),
            if (style.formatting.bold == true) schema.marks['bold']!.create(),
          ]),
        ]),
      );
    }

    return schema.node(
        'doc',
        null,
        Fragment.from([
          block('Nivel01', 'DO OBJETO'),
          block('Normal', 'Texto do corpo do documento.'),
          block('Nivel01', 'DA JUSTIFICATIVA'),
        ]));
  }

  OfficeWordEditor mount({bool withCatalog = true}) {
    final instance = editor = OfficeWordEditor.mount(
      host: host,
      adapter: adapter,
      document: withCatalog
          ? importedDoc()
          : schema.node(
              'doc',
              null,
              Fragment.from([
                schema.node(
                    'paragraph', null, Fragment.from([schema.text('oi')]))
              ])),
      schema: schema,
    );
    if (withCatalog) {
      instance.openDocument(
        importedDoc(),
        styleCatalog: OfficeStyleCatalog.fromStylesXml(_stylesXml),
      );
    }
    return instance;
  }

  List<DomElement> cards() => host.querySelectorAll('.dq-office-stylecard');
  List<String?> cardIds() =>
      [for (final card in cards()) card.getAttribute('data-style-id')];
  List<String> cardLabels() => [
        for (final label in host.querySelectorAll('.dq-office-stylecard-label'))
          label.textContent ?? ''
      ];

  DomElement cardOf(String styleId) => cards()
      .firstWhere((card) => card.getAttribute('data-style-id') == styleId);

  void click(DomElement element) => (element as FakeDomElement).dispatchEvent(
      'click', FakeDomMouseEvent(type: 'click', target: element));

  void rightClick(DomElement element) =>
      (element as FakeDomElement).dispatchEvent('contextmenu',
          FakeDomMouseEvent(type: 'contextmenu', target: element));

  DomElement menuItem(String text) => host
      .querySelectorAll('.dq-office-menu-item')
      .firstWhere((item) => (item.textContent ?? '').contains(text));

  DomElement field(String key) {
    for (final selector in const [
      '.dq-office-dialog-input',
      '.dq-office-dialog-check'
    ]) {
      for (final input in host.querySelectorAll(selector)) {
        if (input.getAttribute('data-field') == key) return input;
      }
    }
    throw StateError('campo não encontrado: $key');
  }

  DomElement footerButton(String label) => host
      .querySelectorAll('.dq-office-dialog-button')
      .firstWhere((button) => (button.textContent ?? '').contains(label));

  group('galeria', () {
    test('documento novo tem catálogo editável e títulos nomeados', () {
      final editor = mount(withCatalog: false);
      expect(editor.styleCatalog, isNotNull);
      expect(cardIds(), ['Normal', for (var i = 1; i <= 6; i++) 'Heading$i']);
      expect(
          cardLabels(), ['Normal', for (var i = 1; i <= 6; i++) 'Título $i']);
      rightClick(cardOf('Normal'));
      expect(menuItem('Modificar'), isNotNull);
    });

    test('com catálogo, os cartões são os estilos qFormat do documento', () {
      mount();
      expect(cardIds(), ['Normal', 'Nivel01'],
          reason: 'SemGaleria não tem w:qFormat e fica fora, como no Word');
      expect(cardLabels(), ['Normal', 'Nivel 01']);
    });

    test('o preview usa fonte, corpo, negrito e cor REAIS do estilo', () {
      mount();
      final sample = cardOf('Nivel01')
          .querySelectorAll('.dq-office-stylecard-sample')
          .first;
      final css = sample.getAttribute('style') ?? '';
      expect(css, contains("font-family:'Arial'"));
      expect(css, contains('font-weight:700'));
      expect(css, contains('color:#C00000'));
      expect(css, contains('text-align:center'));
      // 14 pt escalado e travado na faixa legível do cartão.
      expect(css, contains('font-size:'));
    });

    test('o cartão do estilo do bloco corrente fica aceso', () {
      final editor = mount();
      // O caret começa no primeiro bloco, que é "Nivel01".
      expect(cardOf('Nivel01').classes.contains('dq-office-stylecard-active'),
          isTrue);
      expect(cardOf('Normal').classes.contains('dq-office-stylecard-active'),
          isFalse);

      // Segundo bloco = Normal.
      final second = editor.state.doc.child(0).nodeSize + 1;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, second)));

      expect(cardOf('Normal').classes.contains('dq-office-stylecard-active'),
          isTrue);
      expect(cardOf('Nivel01').classes.contains('dq-office-stylecard-active'),
          isFalse);
    });

    /// A galeria é uma JANELA, não uma fileira: um DOCX real traz dezenas de
    /// estilos `qFormat`, e despejá-los todos na faixa fazia a ribbon crescer
    /// e nascer com uma barra de rolagem horizontal atravessando o editor —
    /// o que o Word nunca faz.
    test('os cartões vivem numa trilha recortada, com ▲ ▼ e "Mais"', () {
      mount();
      final viewport = host.querySelectorAll('.dq-office-stylegallery');
      expect(viewport, hasLength(1));
      final track = host.querySelectorAll('.dq-office-stylegallery-track');
      expect(track, hasLength(1));
      for (final card in cards()) {
        expect(card.parentNode, same(track.single),
            reason: 'nenhum cartão pode estar solto na linha da faixa');
      }
      expect(
          host.querySelectorAll('.dq-office-stylegallery-arrow'), hasLength(3));
    });

    test('"Mais" abre a galeria inteira sem roubar o realce da faixa', () {
      final editor = mount();
      final track = host.querySelector('.dq-office-stylegallery-track')!;
      DomElement trackCard(String styleId) => track
          .querySelectorAll('.dq-office-stylecard')
          .firstWhere((card) => card.getAttribute('data-style-id') == styleId);

      click(host.querySelector('.dq-office-stylegallery-more')!);

      final panel = host.querySelector('.dq-office-stylegallery-panel');
      expect(panel, isNotNull);
      expect(panel!.querySelectorAll('.dq-office-stylecard'), hasLength(2));
      // O cartão do painel nasce refletindo o estilo corrente…
      expect(
        panel
            .querySelectorAll('.dq-office-stylecard')
            .where((c) => c.classes.contains('dq-office-stylecard-active'))
            .length,
        1,
      );

      // …mas quem o realce de ESTADO continua atualizando é o cartão da
      // faixa: o mapa é indexado por styleId, e registrar os dois faria o
      // cartão descartável do painel substituir o permanente.
      final second = editor.state.doc.child(0).nodeSize + 1;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, second)));

      expect(trackCard('Normal').classes.contains('dq-office-stylecard-active'),
          isTrue);
      expect(
          trackCard('Nivel01').classes.contains('dq-office-stylecard-active'),
          isFalse);
    });
  });

  group('aplicar', () {
    test('clicar num cartão grava styleId, apresentação E marcas do run', () {
      final editor = mount();
      final second = editor.state.doc.child(0).nodeSize + 1;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, second)));

      click(cardOf('Nivel01'));

      final block = editor.state.doc.child(1);
      expect((block.attrs['word'] as Map)['styleId'], 'Nivel01');
      final style = block.attrs['style'] as Map;
      expect(style['wordStyleId'], 'Nivel01');
      expect(style['family'], 'Arial');
      expect(style['sizePt'], 14);
      expect(style['align'], 'center');
      // A marca do run tinha a fonte do estilo ANTIGO; sem trocá-la o
      // compositor continuaria desenhando Times (a marca ganha do bloco).
      final marks = {
        for (final mark in block.firstChild!.marks)
          mark.type.name: mark.attrs['value']
      };
      expect(marks['font'], 'Arial');
      expect(marks['size'], '14pt');
    });

    test('um estilo de título transforma o parágrafo em heading', () {
      final editor = mount();
      final second = editor.state.doc.child(0).nodeSize + 1;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, second)));

      click(cardOf('Nivel01'));

      expect(editor.state.doc.child(1).type.name, 'heading',
          reason: 'Nivel01 é basedOn de um estilo de título');
    });

    test('formatação DIRETA divergente sobrevive à troca de estilo', () {
      final editor = mount();
      final second = editor.state.doc.child(0).nodeSize + 1;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, second)));
      // Recuo posto à mão: não é o do estilo Normal (que não declara nenhum).
      editor.applyBlockStyle({'indentTwips': 1134});

      click(cardOf('Nivel01'));

      final style = editor.state.doc.child(1).attrs['style'] as Map;
      expect(style['indentTwips'], 1134,
          reason: 'o que o usuário ajustou à mão não é da cascata');
    });
  });

  group('menu do cartão', () {
    test('o botão direito abre os quatro comandos do Word', () {
      mount();
      rightClick(cardOf('Nivel01'));
      final labels = [
        for (final item in host.querySelectorAll('.dq-office-menu-item'))
          item.textContent ?? ''
      ];
      expect(labels.length, 4);
      expect(labels[0], contains('Corresponder à Seleção'));
      expect(labels[1], contains('Modificar'));
      expect(labels[2], contains('Renomear'));
      expect(labels[3], contains('Remover da Galeria'));
    });

    test('"Remover da Galeria" tira o cartão e mantém o estilo', () {
      final editor = mount();
      rightClick(cardOf('Nivel01'));
      click(menuItem('Remover da Galeria'));

      expect(cardIds(), ['Normal']);
      expect(editor.styleCatalog!['Nivel01'], isNotNull,
          reason: 'remover da GALERIA não pode apagar a definição');
      expect(editor.isDirty, isTrue);
    });

    test('renomear troca o rótulo sem mexer no id dos parágrafos', () {
      final editor = mount();
      rightClick(cardOf('Nivel01'));
      click(menuItem('Renomear'));
      field('name').value = 'Nível 1 — Seção';
      click(footerButton('OK'));

      expect(cardLabels(), ['Normal', 'Nível 1 — Seção']);
      expect(cardIds(), ['Normal', 'Nivel01']);
      expect((editor.state.doc.child(0).attrs['word'] as Map)['styleId'],
          'Nivel01');
    });

    test('"Atualizar para Corresponder à Seleção" leva a formatação do bloco',
        () {
      final editor = mount();
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, 1)));
      editor.applyBlockStyle({'spaceAfterTwips': 300});

      rightClick(cardOf('Nivel01'));
      click(menuItem('Corresponder à Seleção'));

      expect(editor.styleCatalog!['Nivel01']!.formatting.spaceAfterTwips, 300);
      // E o OUTRO parágrafo do mesmo estilo acompanha.
      final last = editor.state.doc.child(2).attrs['style'] as Map;
      expect(last['spaceAfterTwips'], 300);
    });
  });

  group('diálogo Modificar Estilo', () {
    test('só expõe propriedades que o compositor honra a partir do BLOCO', () {
      final editor = mount();
      openModifyStyleDialog(editor, 'Nivel01');
      final keys = [
        for (final selector in const [
          '.dq-office-dialog-input',
          '.dq-office-dialog-check'
        ])
          for (final input in host.querySelectorAll(selector))
            input.getAttribute('data-field'),
      ];
      expect(
          keys,
          containsAll([
            'name',
            'basedOn',
            'family',
            'size',
            'bold',
            'align',
            'indentLeft',
            'indentFirst',
            'spaceBefore',
            'spaceAfter',
            'lineSpacing',
          ]));
      // Estes três NÃO podem estar aqui: `_BlockStyle` não tem os campos, e
      // o controle mudaria o modelo sem mudar a tela.
      expect(keys, isNot(contains('color')));
      expect(keys, isNot(contains('italic')));
      expect(keys, isNot(contains('underline')));
    });

    test('base não oferece o próprio estilo nem seus descendentes', () {
      final editor = mount(withCatalog: false);
      openModifyStyleDialog(editor, 'Normal');
      final options = field('basedOn')
          .querySelectorAll('option')
          .map((o) => o.getAttribute('value'))
          .toList();
      expect(options, [officeStyleNoBase]);
      click(footerButton('Cancelar'));
      openModifyStyleDialog(editor, 'Heading1');
      final headingOptions = field('basedOn')
          .querySelectorAll('option')
          .map((o) => o.getAttribute('value'))
          .toList();
      expect(headingOptions, contains('Normal'));
      expect(headingOptions, isNot(contains('Título 1')));
    });

    test('abre com os valores RESOLVIDOS do estilo', () {
      final editor = mount();
      openModifyStyleDialog(editor, 'Nivel01');
      expect(field('name').value, 'Nivel 01');
      expect(field('family').value, 'Arial');
      expect(field('size').value, '14');
      expect(field('bold').checked, isTrue);
      expect(field('align').value, 'Centralizado');
      expect(field('spaceBefore').value, '12');
    });

    test('cancelar não toca no catálogo nem no documento', () {
      final editor = mount();
      final before = editor.state.doc.child(0).attrs['style'];
      openModifyStyleDialog(editor, 'Nivel01');
      field('family').value = 'Verdana';
      click(footerButton('Cancelar'));

      expect(editor.styleCatalog!['Nivel01']!.formatting.family, 'Arial');
      expect(editor.state.doc.child(0).attrs['style'], before);
      expect(editor.styleCatalog!.hasEdits, isFalse);
    });

    test('OK muda o catálogo E todos os parágrafos que usam o estilo', () {
      final editor = mount();
      openModifyStyleDialog(editor, 'Nivel01');
      field('family').value = 'Verdana';
      field('size').value = '18';
      click(footerButton('OK'));

      expect(editor.styleCatalog!['Nivel01']!.formatting.family, 'Verdana');
      expect(editor.styleCatalog!.hasEdits, isTrue);

      for (final index in const [0, 2]) {
        final block = editor.state.doc.child(index);
        final style = block.attrs['style'] as Map;
        expect(style['family'], 'Verdana');
        expect(style['sizePt'], 18);
        final marks = {
          for (final mark in block.firstChild!.marks)
            mark.type.name: mark.attrs['value']
        };
        expect(marks['font'], 'Verdana',
            reason: 'sem reescrever a marca, a tela não mudaria');
        expect(marks['size'], '18pt');
      }
      // O parágrafo de outro estilo não foi tocado.
      expect((editor.state.doc.child(1).attrs['style'] as Map)['family'],
          'Times New Roman');
    });

    test('o undo volta a modificação inteira numa transação', () {
      final editor = mount();
      openModifyStyleDialog(editor, 'Nivel01');
      field('family').value = 'Verdana';
      click(footerButton('OK'));

      editor.runCommand('undo');
      expect(editor.styleCatalog!['Nivel01']!.formatting.family, 'Arial');
      expect(editor.styleCatalog!.hasEdits, isFalse);

      expect(
          (editor.state.doc.child(0).attrs['style'] as Map)['family'], 'Arial');
      expect(
          (editor.state.doc.child(2).attrs['style'] as Map)['family'], 'Arial');
    });
  });

  group('estilos em cabeçalhos e rodapés', () {
    test('propaga variantes, preserva formatação direta e desfaz/refaz', () {
      final editor = mount();
      final original = importedDoc();
      editor.openDocument(original,
          header: original,
          footer: original,
          headerVariants: {
            'default': original,
            'first': original,
            'even': original
          },
          footerVariants: {
            'default': original,
            'first': original,
            'even': original
          },
          titlePage: true,
          evenAndOddHeaders: true,
          styleCatalog: OfficeStyleCatalog.fromStylesXml(_stylesXml));
      openModifyStyleDialog(editor, 'Normal');
      field('family').value = 'Cambria';
      field('size').value = '15';
      click(footerButton('OK'));

      void check(String family, num size) {
        for (final header in [true, false]) {
          for (var page = 0; page < 3; page++) {
            final region = editor.regionForPage(page, isHeader: header).doc!;
            final normal = region.child(1);
            expect((normal.attrs['style'] as Map)['family'], family);
            expect((normal.attrs['style'] as Map)['sizePt'], size);
            expect(
                normal.firstChild!.marks
                    .firstWhere((m) => m.type.name == 'font')
                    .attrs['value'],
                family);
            // Nivel01 declara fonte/tamanho próprios, apesar de derivar de Normal.
            expect(
                (region.firstChild!.attrs['style'] as Map)['family'], 'Arial');
            expect(region.textContent, original.textContent);
          }
        }
      }

      check('Cambria', 15);
      editor.runCommand('undo');
      check('Times New Roman', 12);
      editor.runCommand('redo');
      check('Cambria', 15);
      final saved = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      for (final json in [
        ...saved.snapshot.headers.values,
        ...saved.snapshot.footers.values
      ]) {
        final doc = PMNode.fromJSON(schema, json);
        expect((doc.child(1).attrs['style'] as Map)['family'], 'Cambria');
        expect(doc.textContent, original.textContent);
      }
      expect(saved.snapshot.headers, isNotEmpty);
      expect(saved.snapshot.footers, isNotEmpty);
    });

    test('preserva alinhamento explícito legado ao modificar Normal', () {
      final editor = mount(withCatalog: false);
      final region = schema.node(
          'doc',
          null,
          Fragment.from([
            schema.node('paragraph', {'align': 'center'},
                Fragment.from([schema.text('Cabeçalho centralizado')]))
          ]));
      editor.openDocument(editor.state.doc, header: region, footer: region);
      openModifyStyleDialog(editor, 'Normal');
      field('size').value = '15';
      click(footerButton('OK'));
      for (final header in [true, false]) {
        final block =
            editor.regionForPage(0, isHeader: header).doc!.firstChild!;
        expect((block.attrs['style'] as Map)['align'], 'center');
        expect((block.attrs['style'] as Map)['sizePt'], 15);
      }
      editor.runCommand('undo');
      expect(
          (editor
              .regionForPage(0, isHeader: true)
              .doc!
              .firstChild!
              .attrs['style'] as Map)['align'],
          'center');
    });

    test('região aberta conserva seleção e texto editado no undo global', () {
      final editor = mount();
      editor.openDocument(importedDoc(),
          header: importedDoc(),
          styleCatalog: OfficeStyleCatalog.fromStylesXml(_stylesXml));
      editor.headerFooter.enter(header: true, pageIndex: 0);
      final region = editor.activeView;
      final pos = region.state.doc.firstChild!.nodeSize + 1;
      region.dispatch(region.state.tr
        ..setSelection(TextSelection.create(region.state.doc, pos)));
      openModifyStyleDialog(editor, 'Normal');
      field('family').value = 'Cambria';
      click(footerButton('OK'));
      expect(identical(editor.activeView, region), isTrue);
      expect(region.state.selection.from, pos);
      expect((region.state.doc.child(1).attrs['style'] as Map)['family'],
          'Cambria');
      region.dispatch(region.state.tr..insertText('Texto preservado '));
      // Desfazer segue a ordem global, mesmo chamado pela view do corpo.
      editor.view.runCommand('undo');
      expect(
          region.state.doc.textContent, isNot(contains('Texto preservado ')));
      expect((region.state.doc.child(1).attrs['style'] as Map)['family'],
          'Cambria');
      editor.runCommand('undo');
      expect(
          (editor.regionForPage(0, isHeader: true).doc!.child(1).attrs['style']
              as Map)['family'],
          'Times New Roman');
      editor.runCommand('redo');
      editor.runCommand('redo');
      expect(editor.headerFooter.isActive, isTrue);
      expect(editor.activeView.state.doc.textContent,
          contains('Texto preservado '));
      editor.headerFooter.exit();
      expect(editor.regionForPage(0, isHeader: true).doc!.textContent,
          contains('Texto preservado '));
    });
  });

  group('criar estilo', () {
    test('criar da seleção usa tamanho e negrito efetivos do título', () {
      final editor = mount(withCatalog: false);
      editor.openDocument(schema.node(
          'doc',
          null,
          Fragment.from([
            schema.node(
                'heading', {'level': 1}, Fragment.from([schema.text('Título')]))
          ])));
      openCreateStyleDialog(editor);
      expect(field('size').value, '24');
      expect(field('bold').checked, isTrue);
      click(footerButton('Cancelar'));
    });

    test('documento novo cria e exporta estilo sem importar um DOCX', () {
      final editor = mount(withCatalog: false);
      openCreateStyleDialog(editor);
      field('name').value = 'Corpo de teste';
      field('family').value = 'Verdana';
      field('size').value = '15';
      click(footerButton('OK'));
      expect(cardIds(), contains('Corpodeteste'));
      final imported =
          OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      final catalog = OfficeStyleCatalog.fromSnapshot(imported.snapshot)!;
      expect(catalog['Corpodeteste']!.formatting.family, 'Verdana');
      expect(catalog['Corpodeteste']!.formatting.sizePt, 15);
      final reopened = PMNode.fromJSON(schema, imported.snapshot.body);
      expect(actions.blockStyleId(reopened.firstChild!), 'Corpodeteste');
      expect((reopened.firstChild!.attrs['style'] as Map)['sizePt'], 15);
      editor.openDocument(schema.node(
          'doc',
          null,
          Fragment.from([
            schema.node(
                'paragraph', null, Fragment.from([schema.text('outro')]))
          ])));
      expect(editor.styleCatalog!['Corpodeteste'], isNull);
      expect(editor.styleCatalog!['Normal'], isNotNull);
    });

    test('modificar Normal atualiza parágrafos sem styleId explícito', () {
      final editor = mount(withCatalog: false);
      openModifyStyleDialog(editor, 'Normal');
      field('size').value = '16';
      click(footerButton('OK'));
      expect(
          (editor.state.doc.firstChild!.attrs['style'] as Map)['sizePt'], 16);
      final imported =
          OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      final reopened = PMNode.fromJSON(schema, imported.snapshot.body);
      expect((reopened.firstChild!.attrs['style'] as Map)['sizePt'], 16);
    });

    test('nasce da seleção, entra na galeria e o bloco o adota', () {
      final editor = mount();
      final second = editor.state.doc.child(0).nodeSize + 1;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, second)));

      openCreateStyleDialog(editor);
      field('name').value = 'Meu Corpo';
      field('size').value = '13';
      click(footerButton('OK'));

      final created = editor.styleCatalog!['MeuCorpo'];
      expect(created, isNotNull,
          reason: 'o id do Word cai os não-alfanuméricos');
      expect(created!.inGallery, isTrue);
      expect(cardIds(), contains('MeuCorpo'));
      expect((editor.state.doc.child(1).attrs['word'] as Map)['styleId'],
          'MeuCorpo');
      expect((editor.state.doc.child(1).attrs['style'] as Map)['sizePt'], 13);
    });
  });

  test('alterar estilo solicita as novas faces antes de reabrir DOCX',
      () async {
    final requested = <String>[];
    final instance = editor = OfficeWordEditor.mount(
      host: host,
      adapter: adapter,
      schema: schema,
      document: schema.node(
          'doc',
          null,
          Fragment.from([
            schema.node(
                'paragraph', null, Fragment.from([schema.text('Texto')]))
          ])),
      options: OfficeWordEditorOptions(fontLoader: (request) async {
        requested.add(request.family);
        return null;
      }),
    );
    openModifyStyleDialog(instance, 'Normal');
    field('family').value = 'Cambria';
    click(footerButton('OK'));
    await Future<void>.delayed(Duration.zero);
    expect(requested, contains('Cambria'));
  });

  test('modificar base atualiza título derivado, exporta e desfaz juntos', () {
    final editor = mount(withCatalog: false);
    editor.openDocument(schema.node(
        'doc',
        null,
        Fragment.from([
          schema.node(
              'heading', {'level': 1}, Fragment.from([schema.text('Título')])),
          for (var section = 1; section <= 24; section++) ...[
            schema.node('heading', {'level': 2},
                Fragment.from([schema.text('$section. Seção $section')])),
            for (var i = 1; i <= 24; i++)
              schema.node(
                  'paragraph',
                  null,
                  Fragment.from([
                    schema.text(
                        'Parágrafo $i da seção $section. O texto existe para '
                        'ocupar a largura útil da página e forçar a quebra de linha a '
                        'trabalhar com a métrica real da fonte — a mesma autoridade '
                        'usada na geração do PDF.')
                  ]))
          ],
        ])));
    openModifyStyleDialog(editor, 'Normal');
    field('family').value = 'Cambria';
    field('size').value = '15';
    click(footerButton('OK'));
    expect(editor.styleCatalog!['Heading1']!.formatting.family, 'Cambria');
    expect(editor.styleCatalog!['Heading1']!.formatting.sizePt, 24);
    final heading = editor.state.doc.firstChild!;
    expect((heading.attrs['style'] as Map)['family'], 'Cambria');
    expect((heading.attrs['style'] as Map)['sizePt'], 24);
    final saved = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
    final reopened = PMNode.fromJSON(schema, saved.snapshot.body);
    expect((reopened.firstChild!.attrs['style'] as Map)['family'], 'Cambria');
    final afterGraph =
        LayoutComposer(setup: editor.pageSetup, fonts: editor.fontSet)
            .compose(reopened);
    List<Object?> geometry(PageGraph graph) => [
          for (final page in graph.pages)
            for (final block in page.fragments.whereType<BlockFragment>())
              [
                block.yTwips,
                for (final line in block.lines)
                  [
                    line.heightTwips,
                    for (final segment in line.segments)
                      [segment.text, segment.style.family, segment.style.sizePt]
                  ]
              ]
        ];
    expect(geometry(afterGraph), geometry(editor.view.pageGraph));
    editor.runCommand('undo');
    expect(editor.styleCatalog!['Heading1']!.formatting.family, 'Arial');
    expect(editor.state.doc.firstChild!.attrs['style'], isNull);
    editor.runCommand('redo');
    expect((editor.state.doc.firstChild!.attrs['style'] as Map)['family'],
        'Cambria');
  });

  group('histórico do catálogo', () {
    test('criar estilo e aplicar formam uma operação reversível', () {
      final editor = mount(withCatalog: false);
      final before = editor.state.doc;
      openCreateStyleDialog(editor);
      field('name').value = 'Corpo reversível';
      field('size').value = '15';
      click(footerButton('OK'));
      final created = editor.state.doc;
      expect(editor.styleCatalog!['Corporeversvel'], isNotNull);
      editor.runCommand('undo');
      expect(editor.state.doc.eq(before), isTrue);
      expect(editor.styleCatalog!['Corporeversvel'], isNull);
      expect(editor.styleCatalog!.hasEdits, isFalse);
      editor.runCommand('redo');
      expect(editor.state.doc.eq(created), isTrue);
      expect(editor.styleCatalog!['Corporeversvel']!.formatting.sizePt, 15);
    });

    test('renomear e remover da galeria têm desfazer e refazer próprios', () {
      final editor = mount(withCatalog: false);
      actions.renameCatalogStyle(editor, 'Heading1', 'Título alterado');
      actions.removeStyleFromGallery(editor, 'Heading1');
      expect(cardIds(), isNot(contains('Heading1')));
      editor.runCommand('undo');
      expect(cardLabels(), contains('Título alterado'));
      editor.runCommand('undo');
      expect(cardLabels(), contains('Título 1'));
      expect(editor.styleCatalog!.hasEdits, isFalse);
      editor.runCommand('redo');
      expect(cardLabels(), contains('Título alterado'));
      editor.runCommand('redo');
      expect(cardIds(), isNot(contains('Heading1')));
    });

    test('desfazer Normal restaura definição no DOCX e não agrupa digitação',
        () {
      final editor = mount(withCatalog: false);
      openModifyStyleDialog(editor, 'Normal');
      field('size').value = '16';
      click(footerButton('OK'));
      editor.view.dispatch(editor.state.tr..insertText('novo '));
      editor.runCommand('undo');
      expect(editor.state.doc.textContent, 'oi');
      expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 16);
      editor.runCommand('undo');
      expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 12);
      final result =
          OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      expect(
          OfficeStyleCatalog.fromSnapshot(result.snapshot)!['Normal']!
              .formatting
              .sizePt,
          12);
      editor.runCommand('redo');
      expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 16);
    });
  });

  group('ações sem chrome', () {
    test('currentStyleId cai no default do catálogo quando o bloco não diz',
        () {
      final editor = mount();
      final plain = schema.node(
          'doc',
          null,
          Fragment.from([
            schema.node('paragraph', null, Fragment.from([schema.text('x')]))
          ]));
      editor.openDocument(plain,
          styleCatalog: OfficeStyleCatalog.fromStylesXml(_stylesXml));
      expect(actions.currentStyleId(editor), 'Normal');
    });
  });
  group('Limpar Toda a Formatação', () {
    test('trecho herda estilo e preserva realce e link', () {
      final editor = mount();
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, 1, 3))
        ..addMark(1, 3, schema.marks['italic']!.create())
        ..addMark(1, 3, schema.marks['size']!.create({'value': '30pt'}))
        ..addMark(1, 3, schema.marks['background']!.create({'value': '#ffff00'}))
        ..addMark(1, 3, schema.marks['link']!.create({'href': 'https://example.com'})));
      actions.clearFormatting(editor);
      final first = editor.state.doc.firstChild!;
      expect(first.type.name, 'heading');
      expect(first.attrs['word']['styleId'], 'Nivel01');
      final marks = first.firstChild!.marks;
      expect(schema.marks['italic']!.isInSet(marks), isNull);
      expect(schema.marks['bold']!.isInSet(marks), isNotNull);
      expect(schema.marks['size']!.isInSet(marks)!.attrs['value'], '14pt');
      expect(schema.marks['color']!.isInSet(marks)!.attrs['value'], '#C00000');
      expect(schema.marks['background']!.isInSet(marks)!.attrs['value'], '#ffff00');
      expect(schema.marks['link']!.isInSet(marks)!.attrs['href'], 'https://example.com');
      expect(editor.state.selection.from, 1);
      expect(editor.state.selection.to, 3);
    });

    test('parágrafo inteiro volta a Normal sem apagar seção e desfaz junto', () async {
      final editor = mount();
      const section = '<w:sectPr><w:type w:val="continuous"/></w:sectPr>';
      final first = editor.state.doc.firstChild!;
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, 1, first.nodeSize - 1))
        ..setNodeMarkup(0, null, {
          ...first.attrs,
          'style': {...first.attrs['style'] as Map, 'sectionBreak': true, 'indentTwips': 999},
          'word': {'styleId': 'Nivel01', 'sectionBreakXml': section,
            'jc': 'center', 'keepNext': true, 'outlineLvl': 0},
        })
        ..addMark(1, 3, schema.marks['background']!.create({'value': '#ffff00'})));
      // Exercita o caminho de edição sobre um DOCX importado, inclusive
      // a remoção das propriedades antigas do XML do parágrafo.
      final codec = OfficeDocxCodec(schema: schema);
      final package = DocxReader.read(editor.exportDocx()).package;
      package.setPartString('word/styles.xml', _stylesXml);
      final source = package.save();
      final sourceSnapshot = codec.import(source).snapshot;
      editor.openDocument(PMNode.fromJSON(schema, sourceSnapshot.body),
          sourceDocxBytes: source, sourceMap: sourceSnapshot.sourceMap,
          styleCatalog: OfficeStyleCatalog.fromSnapshot(sourceSnapshot));
      editor.view.dispatch(editor.state.tr..setSelection(
          TextSelection.create(editor.state.doc, 1, first.nodeSize - 1)));
      final before = editor.state.doc;
      actions.clearFormatting(editor);
      final cleared = editor.state.doc.firstChild!;
      expect(cleared.type.name, 'paragraph');
      expect(cleared.attrs['word'], {'styleId': 'Normal', 'sectionBreakXml': section});
      expect(cleared.attrs['style']['sectionBreak'], isTrue);
      expect(cleared.attrs['style']['indentTwips'], isNull);
      expect(cleared.attrs['style']['family'], 'Times New Roman');
      expect(cleared.attrs['style']['sizePt'], 12);
      expect(cleared.textContent, first.textContent);
      final imported = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      final reopened = PMNode.fromJSON(schema, imported.snapshot.body).firstChild!;
      expect(reopened.type.name, 'paragraph');
      expect(reopened.attrs['word']['styleId'], 'Normal');
      expect(reopened.attrs['word']['sectionBreakXml'], contains('continuous'));
      expect(schema.marks['background']!.isInSet(reopened.firstChild!.marks), isNotNull);
      final asyncSnapshot = codec.import(await editor.exportDocxAsync()).snapshot;
      expect(PMNode.fromJSON(schema, asyncSnapshot.body).firstChild!.type.name, 'paragraph');
      editor.runCommand('undo');
      expect(editor.state.doc.eq(before), isTrue);
    });

    test('cursor limpa palavra e estilo, conserva formatação direta vizinha', () {
      final editor = mount();
      final catalog = OfficeStyleCatalog.fromStylesXml(_stylesXml.replaceAll('<w:b/>', '<w:b w:val="0"/>'));
      editor.openDocument(schema.node('doc', null, Fragment.from([
        schema.node('heading', {'level': 1, 'word': {'styleId': 'Nivel01'},
          'style': catalog.blockStyleOf('Nivel01')}, Fragment.from([
          schema.text('alfa ', [schema.marks['bold']!.create(),
            schema.marks['font']!.create({'value': 'Arial'}),
            schema.marks['color']!.create({'value': '#C00000'})]),
          schema.text('beta', [schema.marks['italic']!.create(),
            schema.marks['background']!.create({'value': '#ffff00'})]),
        ]))
      ])), styleCatalog: catalog);
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, 8)));
      actions.clearFormatting(editor);
      final first = editor.state.doc.firstChild!;
      expect(first.type.name, 'paragraph');
      expect(schema.marks['bold']!.isInSet(first.firstChild!.marks), isNotNull);
      expect(schema.marks['color']!.isInSet(first.firstChild!.marks), isNull);
      expect(schema.marks['font']!.isInSet(first.firstChild!.marks)!.attrs['value'], 'Times New Roman');
      expect(schema.marks['italic']!.isInSet(first.lastChild!.marks), isNull);
      expect(schema.marks['background']!.isInSet(first.lastChild!.marks), isNotNull);
      expect(editor.state.selection.from, 8);
      expect(editor.state.selection.empty, isTrue);
    });
  });

}
