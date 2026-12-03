@TestOn('vm')
library;

import 'dart:convert';
import 'package:dart_quill/src/document_engine/commands/commands.dart'
    as commands;
import 'package:test/test.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/page_settings_history.dart';
import 'package:dart_quill/src/document_engine/ui/ribbon_actions.dart'
    as actions;
import 'package:dart_quill/src/platform/dom.dart';
import '../../../support/test_helpers.dart';

void main() {
  final schema = officeQuillSchema();
  late OfficeWordEditor editor;
  late DomElement host;
  PMNode doc(String text) => schema.node(
      'doc',
      null,
      Fragment.from([
        schema.node('paragraph', null,
            text.isEmpty ? Fragment.empty : Fragment.from([schema.text(text)]))
      ]));
  setUpAll(initializeFakeDom);
  setUp(() {
    host = testAdapter.document.createElement('div');
    testAdapter.document.body.append(host);
    editor = OfficeWordEditor.mount(
        host: host,
        adapter: testAdapter,
        document: doc('corpo'),
        schema: schema,
        options: const OfficeWordEditorOptions(
            headerText: 'padrão', footerText: 'rodapé'));
  });
  tearDown(() {
    editor.dispose();
    host.remove();
  });
  void type(String text) =>
      editor.dispatch(editor.activeView.state.tr..insertText(text));
  void undo() => expect(editor.runCommand('undo'), isTrue);
  void redo() => expect(editor.runCommand('redo'), isTrue);

  test('texto, margens, orientação e texto desfazem e refazem em ordem', () {
    final original = editor.pageSetup;
    type('antes ');
    editor.setPageSetup(original.copyWith(marginLeftTwips: 1800));
    actions.setOrientation(editor, portrait: false);
    type('depois ');
    undo();
    expect(editor.state.doc.textContent, 'antes corpo');
    undo();
    expect(editor.pageSetup.widthTwips, original.widthTwips);
    expect(editor.pageSetup.marginLeftTwips, 1800);
    undo();
    expect(editor.pageSetup.marginLeftTwips, original.marginLeftTwips);
    undo();
    expect(editor.state.doc.textContent, 'corpo');
    expect(editor.runCommand('undo'), isFalse);
    for (var i = 0; i < 4; i++) redo();
    expect(editor.state.doc.textContent, 'antes depois corpo');
    expect(editor.pageSetup.widthTwips, original.heightTwips);
    expect(editor.pageSetup.marginLeftTwips, 1800);
    expect(editor.pageGraph.pages.first.setup.widthTwips, original.heightTwips);
  });

  test('confirmar valores iguais não cria evento nem descarta redo', () {
    final original = editor.pageSetup;
    editor.setPageSetup(original.copyWith(marginLeftTwips: 1700));
    undo();
    editor.setPageSetup(original.copyWith());
    editor.setHeaderFooterFlags(titlePage: false, evenAndOddHeaders: false);
    redo();
    expect(editor.pageSetup.marginLeftTwips, 1700);
    undo();
    expect(editor.runCommand('undo'), isFalse);
  });

  test('quebra de seção desfaz texto e geometria no mesmo evento', () {
    final original = editor.state.doc;
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 3)));
    expect(actions.insertSectionBreak(editor), isTrue);
    expect(editor.pageGraph.pages.length, 2);
    actions.setOrientation(editor, portrait: false);
    expect(editor.pageGraph.pages.last.setup.widthTwips,
        greaterThan(editor.pageGraph.pages.first.setup.widthTwips));
    undo();
    undo();
    expect(editor.state.doc.eq(original), isTrue);
    expect(editor.pageGraph.pages.length, 1);
    expect(editor.runCommand('undo'), isFalse);
    redo();
    redo();
    expect(editor.pageGraph.pages.length, 2);
    expect(editor.pageGraph.pages.last.setup.widthTwips, 16838);
    undo();
    undo();
    // Sem uma seção fantasma: uma orientação nova afeta a página inteira.
    actions.setOrientation(editor, portrait: false);
    expect(editor.pageGraph.pages.single.setup.widthTwips, 16838);
  });

  test('quebra de seção não é permitida dentro do cabeçalho ou caixa', () {
    editor.headerFooter.enter(header: true, pageIndex: 0);
    expect(actions.insertSectionBreak(editor), isFalse);
    expect(editor.activeView.state.doc.textContent, 'padrão');
    insertTextBox(editor);
    expect(actions.insertSectionBreak(editor), isFalse);
  });

  test('opções de variantes preservam conteúdo e histórico do cabeçalho padrão',
      () {
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('novo ');
    editor.setHeaderFooterFlags(titlePage: true);
    expect(editor.activeView.state.doc.textContent, '');
    type('primeira');
    editor.setHeaderFooterFlags(titlePage: false);
    expect(editor.activeView.state.doc.textContent, 'novo padrão');
    undo();
    expect(editor.titlePage, isTrue);
    undo();
    expect(editor.activeView.state.doc.textContent, '');
    undo();
    expect(editor.titlePage, isFalse);
    undo();
    expect(editor.activeView.state.doc.textContent, 'padrão');
    for (var i = 0; i < 4; i++) redo();
    expect(editor.titlePage, isFalse);
    editor.setHeaderFooterFlags(titlePage: true);
    expect(
        editor.regionForPage(0, isHeader: true).doc!.textContent, 'primeira');
    expect(editor.regionForPage(1, isHeader: true).doc!.textContent,
        'novo padrão');
  });

  test('alteração de margem a partir da caixa não perde texto ou undo interno',
      () {
    final original = editor.pageSetup;
    final pos = insertTextBox(editor)!;
    type('caixa');
    editor.setPageSetup(original.copyWith(marginTopTwips: 1800));
    expect(editor.textBoxSession.isActive, isTrue);
    type(' depois');
    editor.textBoxSession.exit();
    undo();
    expect(editor.activeView.state.doc.textContent, 'caixa');
    undo();
    expect(editor.pageSetup.marginTopTwips, original.marginTopTwips);
    undo();
    expect(editor.activeView.state.doc.textContent, '');
    for (var i = 0; i < 3; i++) redo();
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'caixa depois');
    expect(editor.pageSetup.marginTopTwips, 1800);
  });

  for (final header in [true, false]) {
    for (final box in [false, true]) {
      test(
          'histórico de geometria preserva região e seleção, cabeçalho=$header, caixa=$box',
          () {
        type('corpo anterior ');
        editor.headerFooter.enter(header: header, pageIndex: 0);
        if (box) insertTextBox(editor);
        type('antes ');
        final active = editor.activeView;
        final selection = active.state.selection.toJSON();
        final original = editor.pageSetup;
        editor.setPageSetup(original.copyWith(marginLeftTwips: 2400));
        type('depois ');
        undo();
        undo();
        expect(editor.headerFooter.isActive, isTrue);
        expect(editor.headerFooter.isHeader, header);
        expect(editor.textBoxSession.isActive, box);
        expect(editor.activeView, same(active));
        expect(active.state.selection.toJSON(), selection);
        expect(editor.pageSetup.marginLeftTwips, original.marginLeftTwips);
        expect(active.state.doc.textContent, startsWith('antes '));
        redo();
        expect(editor.activeView, same(active));
        expect(active.state.selection.toJSON(), selection);
        expect(editor.pageSetup.marginLeftTwips, 2400);
        redo();
        expect(active.state.doc.textContent, startsWith('antes depois '));
        undo();
        undo();
        undo();
        if (box) undo(); // Inserção do objeto pertence à região.
        undo(); // Edição real do corpo deve mudar o contexto.
        expect(editor.headerFooter.isActive, isFalse);
        expect(editor.state.doc.textContent, 'corpo');
      });
    }
  }

  test('histórico de quebra de seção volta ao corpo mesmo com região aberta',
      () {
    final original = editor.state.doc;
    expect(actions.insertSectionBreak(editor), isTrue);
    editor.headerFooter.enter(header: true, pageIndex: 1);
    undo();
    expect(editor.headerFooter.isActive, isFalse);
    expect(editor.state.doc.eq(original), isTrue);
  });

  void threeSections() {
    final portrait = const PageSetupTwips();
    final landscape = portrait.copyWith(
        widthTwips: portrait.heightTwips,
        heightTwips: portrait.widthTwips,
        marginLeftTwips: 2300);
    final narrow = portrait.copyWith(widthTwips: 8391, heightTwips: 11906);
    editor.openDocument(
        schema.node(
            'doc',
            null,
            Fragment.from([
              schema.node(
                  'paragraph',
                  {
                    'style': {'sectionBreak': true}
                  },
                  Fragment.from([schema.text('primeiro')])),
              schema.node(
                  'paragraph',
                  {
                    'style': {'sectionBreak': true}
                  },
                  Fragment.from([schema.text('segundo')])),
              schema.node(
                  'paragraph', null, Fragment.from([schema.text('terceiro')])),
            ])),
        setup: narrow,
        sections: [portrait, landscape, narrow]);
  }

  List<PageSetupTwips> exportedSections() => OfficeDocxCodec.pageSetupsOf(
      OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot);

  for (final join in [false, true]) {
    test('excluir fronteira adota seção seguinte e preserva undo, juntar=$join',
        () {
      threeSections();
      final original = editor.state.doc;
      final firstSize = original.child(0).nodeSize;
      if (join) {
        editor.view.dispatch(editor.state.tr
          ..setSelection(
              TextSelection.create(editor.state.doc, firstSize + 1)));
        expect(
            commands.joinBackward(editor.state, editor.view.dispatch), isTrue);
      } else {
        editor.view.dispatch(editor.state.tr..delete(0, firstSize));
      }
      expect(exportedSections().map((s) => s.widthTwips), [16838, 8391]);
      expect(editor.pageGraph.pages.first.setup.widthTwips, 16838);
      undo();
      expect(editor.state.doc.eq(original), isTrue);
      expect(exportedSections().map((s) => s.widthTwips), [11906, 16838, 8391]);
      redo();
      expect(exportedSections().map((s) => s.widthTwips), [16838, 8391]);
    });
  }

  test('Enter dentro de parágrafo final da seção não duplica fronteira', () {
    threeSections();
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 4)));
    expect(commands.splitBlock(editor.state, editor.view.dispatch), isTrue);
    expect(exportedSections(), hasLength(3));
    expect((editor.state.doc.child(0).attrs['style'] as Map?)?['sectionBreak'],
        isNot(true));
    expect((editor.state.doc.child(1).attrs['style'] as Map?)?['sectionBreak'],
        isTrue);
    undo();
    expect(editor.state.doc.childCount, 3);
    redo();
    expect(exportedSections(), hasLength(3));
  });

  test('copiar seção inteira leva sua geometria ao colar em outra seção', () {
    threeSections();
    final from = editor.state.doc.child(0).nodeSize;
    final to = from + editor.state.doc.child(1).nodeSize;
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, from, to)));
    actions.copySelection(editor);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 0)));
    actions.pasteInternal(editor);
    expect(exportedSections().map((s) => s.widthTwips),
        [16838, 11906, 16838, 8391]);
    undo();
    expect(exportedSections(), hasLength(3));
    redo();
    expect(exportedSections().map((s) => s.widthTwips),
        [16838, 11906, 16838, 8391]);
  });

  test('apagar todas as fronteiras usa última seção e permite desfazer tudo',
      () {
    threeSections();
    editor.view.dispatch(
        editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.dispatch(editor.state.tr..insertText('substituído'));
    expect(exportedSections().map((s) => s.widthTwips), [8391]);
    expect(editor.pageSetup.widthTwips, 8391);
    undo();
    expect(exportedSections().map((s) => s.widthTwips), [11906, 16838, 8391]);
    redo();
    expect(editor.state.doc.textContent, 'substituído');
    expect(exportedSections(), hasLength(1));
  });

  test('copiar palavras do parágrafo com fronteira não copia a quebra', () {
    threeSections();
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 2, 5)));
    actions.copySelection(editor);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(
          editor.state.doc, editor.state.doc.content.size - 1)));
    actions.pasteInternal(editor);
    expect(exportedSections().map((s) => s.widthTwips), [11906, 16838, 8391]);
    expect(editor.state.doc.textContent, endsWith('terceirorim'));
  });

  test('colagem em outro documento leva geometria da seção copiada', () {
    threeSections();
    final from = editor.state.doc.child(0).nodeSize;
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(
          editor.state.doc, from, from + editor.state.doc.child(1).nodeSize)));
    actions.copySelection(editor);
    editor.openDocument(doc('destino'), setup: const PageSetupTwips());
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 0)));
    actions.pasteInternal(editor);
    expect(exportedSections().map((s) => s.widthTwips), [16838, 11906]);
    undo();
    expect(exportedSections(), hasLength(1));
    expect(editor.state.doc.textContent, 'destino');
  });

  for (final bytesPath in [false, true]) {
    test(
        'apagar última fronteira importada não ressuscita XML antigo, bytes=$bytesPath',
        () async {
      threeSections();
      final codec = OfficeDocxCodec(schema: schema);
      final bytes = editor.exportDocx();
      final snapshot = codec.import(bytes).snapshot;
      editor.openDocument(PMNode.fromJSON(schema, snapshot.body),
          setup: OfficeDocxCodec.pageSetupOf(snapshot),
          sections: OfficeDocxCodec.pageSetupsOf(snapshot),
          sourceSnapshot: bytesPath ? null : snapshot,
          sourceDocxBytes: bytesPath ? bytes : null,
          sourceMap: bytesPath ? snapshot.sourceMap : null);
      for (var i = 0; i < 2; i++) {
        editor.view.dispatch(editor.state.tr
          ..setSelection(TextSelection.create(
              editor.state.doc, editor.state.doc.child(0).nodeSize + 1)));
        expect(commands.joinBackward(editor.state, editor.view.dispatch), isTrue);
      }
      expect(exportedSections().map((s) => s.widthTwips), [8391]);
      final asyncSnapshot = codec.import(await editor.exportDocxAsync()).snapshot;
      expect(OfficeDocxCodec.pageSetupsOf(asyncSnapshot)
          .map((s) => s.widthTwips), [8391]);
      expect(editor.state.doc.textContent, 'primeirosegundoterceiro');
    });
  }

  test('DOCX preserva orientação e margens da seção intermediária criada na UI',
      () {
    final original = editor.pageSetup;
    expect(actions.insertSectionBreak(editor), isTrue);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1)));
    editor.setPageSetup(original.copyWith(
        widthTwips: original.heightTwips,
        heightTwips: original.widthTwips,
        marginLeftTwips: 2400));
    final codec = OfficeDocxCodec(schema: schema);
    final snapshot = codec.import(editor.exportDocx()).snapshot;
    final sections = OfficeDocxCodec.pageSetupsOf(snapshot);
    expect(sections, hasLength(2));
    expect(sections.first.widthTwips, original.heightTwips);
    expect(sections.first.marginLeftTwips, 2400);
    expect(sections.last.widthTwips, original.widthTwips);
    final reopened = PMNode.fromJSON(schema, snapshot.body);
    expect((reopened.child(0).attrs['style'] as Map)['sectionBreak'], isTrue);
  });

  test('DOCX exporta orientação e flags restaurados após undo e redo', () {
    final codec = OfficeDocxCodec(schema: schema);
    final source = codec.import(editor.exportDocx());
    editor.openDocument(PMNode.fromJSON(schema, source.snapshot.body),
        setup: OfficeDocxCodec.pageSetupOf(source.snapshot),
        sourceSnapshot: source.snapshot);
    actions.setOrientation(editor, portrait: false);
    editor.setHeaderFooterFlags(titlePage: true, evenAndOddHeaders: true);
    undo();
    undo();
    final restored = codec.import(editor.exportDocx());
    expect(OfficeDocxCodec.pageSetupOf(restored.snapshot).widthTwips, 11906);
    expect(OfficeDocxCodec.titlePageOf(restored.snapshot), isFalse);
    expect(OfficeDocxCodec.evenAndOddHeadersOf(restored.snapshot), isFalse);
    redo();
    redo();
    final changed = codec.import(editor.exportDocx());
    expect(OfficeDocxCodec.pageSetupOf(changed.snapshot).widthTwips, 16838);
    expect(OfficeDocxCodec.titlePageOf(changed.snapshot), isTrue);
    expect(OfficeDocxCodec.evenAndOddHeadersOf(changed.snapshot), isTrue);
    expect(officePageSettingsKey.getState(editor.state)!.headerFooterFlagsDirty,
        isTrue);
  });

  test('step serializado conserva decoração, grade, colunas e distâncias', () {
    final before = officePageSettingsKey.getState(editor.state)!;
    final next = before.copyWith(
        setup: before.setup.copyWith(
            documentGridLinePitchTwips: 280,
            documentGridType: 'lines',
            columnCount: 2,
            columnSpacingTwips: 900,
            headerDistanceTwips: 400,
            footerDistanceTwips: 500,
            pageColor: '#EEEEEE',
            pageBorders: const BlockBorders(
                left: TableBorder(
                    style: 'double', widthTwips: 30, color: '#123456')),
            pageBorderSpacePt: 12,
            watermark: const OfficePageWatermark(text: 'MINUTA')));
    final step = OfficePageSettingsStep(before, next);
    final restored =
        Step.fromJSON(schema, jsonDecode(jsonEncode(step.toJSON())))
            as OfficePageSettingsStep;
    expect(restored.after.sameAs(next), isTrue);
    expect(
        (restored.invert(editor.state.doc) as OfficePageSettingsStep)
            .after
            .sameAs(before),
        isTrue);
    editor.setPageSetup(next.setup);
    undo();
    expect(editor.pageSetup.pageBorders, isNull);
    expect(editor.pageSetup.watermark, isNull);
    redo();
    expect(editor.pageSetup.watermark!.text, 'MINUTA');
    expect(editor.pageSetup.pageBorders!.left!.style, 'double');
  });

  test('desfazer margem de seção intermediária preserva o anexo em paisagem',
      () {
    final portrait = editor.pageSetup;
    final landscape = portrait.copyWith(widthTwips: 16838, heightTwips: 11906);
    editor.openDocument(
        schema.node(
            'doc',
            null,
            Fragment.from([
              schema.node(
                  'paragraph',
                  {
                    'style': {'sectionBreak': true}
                  },
                  Fragment.from([schema.text('capa')])),
              schema.node(
                  'paragraph',
                  {
                    'style': {'sectionBreak': true}
                  },
                  Fragment.from([schema.text('corpo')])),
              doc('anexo').firstChild!,
            ])),
        setup: landscape,
        sections: [portrait, portrait, landscape]);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 7)));
    editor.setPageSetup(portrait.copyWith(marginLeftTwips: 2000));
    expect(editor.pageGraph.pages[1].setup.marginLeftTwips, 2000);
    undo();
    expect(editor.pageGraph.pages[1].setup.marginLeftTwips,
        portrait.marginLeftTwips);
    expect(editor.pageGraph.pages.last.setup.widthTwips, 16838);
    redo();
    expect(editor.pageGraph.pages[1].setup.marginLeftTwips, 2000);
    expect(editor.pageGraph.pages.first.setup.marginLeftTwips,
        portrait.marginLeftTwips);
    expect(editor.pageGraph.pages.last.setup.widthTwips, 16838);
  });

  for (final header in [true, false]) {
    test('configuração usa a seção da região ativa, cabeçalho=$header', () {
      final first = editor.pageSetup;
      final second = first.copyWith(widthTwips: 16838, heightTwips: 11906);
      editor.openDocument(
          schema.node(
              'doc',
              null,
              Fragment.from([
                schema.node(
                    'paragraph',
                    {
                      'style': {'sectionBreak': true}
                    },
                    Fragment.from([schema.text('capa')])),
                doc('anexo').firstChild!,
              ])),
          setup: second,
          sections: [first, second],
          header: doc('cabeçalho'),
          footer: doc('rodapé'));
      expect(editor.state.selection.from, 1);
      editor.headerFooter.enter(header: header, pageIndex: 1);
      expect(editor.pageSetup.widthTwips, 16838);
      editor.setPageSetup(editor.pageSetup.copyWith(marginLeftTwips: 2200));
      expect(editor.pageGraph.pages.first.setup.marginLeftTwips,
          first.marginLeftTwips);
      expect(editor.pageGraph.pages.last.setup.marginLeftTwips, 2200);
      expect(
          editor.headerFooter.regionView!.pageGraph.pages.first.setup
              .marginLeftTwips,
          2200);
      expect(
          editor
              .headerFooter.regionView!.pageGraph.pages.first.setup.widthTwips,
          16838);
      undo();
      expect(editor.pageGraph.pages.last.setup.marginLeftTwips,
          first.marginLeftTwips);
      redo();
      expect(editor.pageGraph.pages.last.setup.marginLeftTwips, 2200);
    });
  }

  test(
      'margens recompõem cabeçalho aberto sem trocar estado, seleção ou histórico',
      () {
    final header = doc(List.filled(30, 'texto do cabeçalho').join(' '));
    editor.openDocument(doc('corpo'), header: header);
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('novo ');
    final view = editor.activeView;
    final state = view.state;
    int lines() => view.pageGraph.pages
        .expand((p) => p.fragments)
        .whereType<BlockFragment>()
        .fold(0, (sum, f) => sum + f.lines.length);
    final before = lines();
    editor.setPageSetup(editor.pageSetup
        .copyWith(marginLeftTwips: 4000, marginRightTwips: 4000));
    expect(editor.activeView, same(view));
    expect(view.state, same(state));
    expect(lines(), greaterThan(before));
    undo();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    expect(editor.activeView.state.doc.textContent, startsWith('novo '));
    undo();
    expect(editor.activeView.state.doc.textContent, header.textContent);
    redo();
    redo();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    expect(editor.activeView.state.doc.textContent, startsWith('novo '));
    expect(editor.activeView.pageGraph.pages.first.setup.marginLeftTwips, 4000);
  });

  test('recompor região dona mantém edição e seleção da caixa aberta', () {
    editor.headerFooter.enter(header: true, pageIndex: 0);
    final pos = insertTextBox(editor)!;
    type('dentro');
    final box = editor.activeView;
    final state = box.state;
    final owner = editor.textBoxSession.ownerView;
    editor.setPageSetup(editor.pageSetup.copyWith(marginLeftTwips: 2300));
    expect(editor.activeView, same(box));
    expect(box.state, same(state));
    expect(editor.textBoxSession.ownerView, same(owner));
    expect(owner.nativeSelectionEnabled, isFalse);
    expect(owner.pageGraph.pages.first.setup.marginLeftTwips, 2300);
    type(' depois');
    editor.textBoxSession.exit();
    expect(editor.headerFooter.regionView!.state.doc.nodeAt(pos)!.attrs['text'],
        'dentro depois');
  });

  for (final header in [true, false]) {
    test(
        'região segue o conteúdo quando a seção perde páginas, cabeçalho=$header',
        () {
      const small = PageSetupTwips(
          heightTwips: 4000,
          marginTopTwips: 500,
          marginBottomTwips: 500,
          headerDistanceTwips: 100,
          footerDistanceTwips: 100);
      final appendix = small.copyWith(widthTwips: 16838, heightTwips: 11906);
      final paragraphs = [
        for (var i = 0; i < 40; i++)
          schema.node(
              'paragraph',
              i == 39
                  ? {
                      'style': {'sectionBreak': true}
                    }
                  : null,
              Fragment.from([
                schema.text(
                    'Parágrafo $i com várias palavras para ocupar linhas na primeira seção do documento.')
              ])),
        doc('anexo').firstChild!
      ];
      editor.openDocument(schema.node('doc', null, Fragment.from(paragraphs)),
          setup: appendix,
          sections: [small, appendix],
          header: doc('cabeçalho'),
          footer: doc('rodapé'));
      final oldPage = editor.pageGraph.pages.length - 2;
      expect(oldPage, greaterThan(2));
      final bodySelection = editor.state.selection;
      editor.headerFooter.enter(header: header, pageIndex: oldPage);
      final anchor = editor.headerFooter.bodyAnchor!;
      final view = editor.activeView;
      type('preservado ');
      editor.setPageSetup(editor.pageSetup.copyWith(heightTwips: 16838));
      final newPage = editor.pageGraph.positionMap.pageOf(anchor);
      expect(newPage, lessThan(oldPage));
      expect(editor.headerFooter.pageIndex, newPage);
      expect(editor.activeView, same(view));
      expect(editor.state.selection.toJSON(), bodySelection.toJSON());
      expect(
          editor.activeView.state.doc.textContent, startsWith('preservado '));
      expect(editor.view.mountedWindow!.contains(newPage), isTrue);
      editor.setPageSetup(editor.pageSetup.copyWith(marginLeftTwips: 2300));
      expect(editor.pageGraph.pages.first.setup.marginLeftTwips, 2300);
      expect(editor.pageGraph.pages.last.setup.marginLeftTwips,
          small.marginLeftTwips);
      expect(editor.pageGraph.pages.last.setup.widthTwips, appendix.widthTwips);
    });
  }

  test('outro documento começa sem operações de configuração anteriores', () {
    editor.setPageSetup(editor.pageSetup.copyWith(marginLeftTwips: 1900));
    editor.openDocument(doc('novo'), setup: const PageSetupTwips());
    expect(editor.runCommand('undo'), isFalse);
    expect(editor.runCommand('redo'), isFalse);
    expect(editor.pageSetup.marginLeftTwips, 1134);
  });
}
