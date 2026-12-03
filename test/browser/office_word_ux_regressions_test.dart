@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'package:characters/characters.dart';
import 'package:dart_quill/src/document_engine/history/history.dart' as history;
import 'dart:js_interop';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/dialogs/dialog.dart';
import 'package:dart_quill/src/document_engine/ui/dialogs/style_dialog.dart';
import 'package:dart_quill/src/document_engine/ui/dialogs/word_count_dialog.dart';
import 'package:dart_quill/src/document_engine/ui/dialogs/page_setup_dialog.dart';
import 'package:dart_quill/src/document_engine/ui/table_ops.dart';
import 'package:dart_quill/src/document_engine/ui/ribbon_actions.dart' as ribbon_actions;
import 'package:dart_quill/src/document_engine/ui/table_geometry.dart';
import 'package:dart_quill/src/document_engine/ui/table_of_contents.dart';
import 'package:dart_quill/src/document_engine/ui/table_formula.dart';
import 'package:dart_quill/src/document_engine/ui/view_preferences.dart';
import 'package:dart_quill/src/platform/dom.dart';
import 'package:dart_quill/src/platform/platform.dart';
import 'package:dart_quill/src/office/document/fonts/font_registry.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;
import '../support/conditional_table_fixture.dart';
import '../support/docx_namespace_fixture.dart';
import '../support/table_compatibility_fixture.dart';
import '../support/test_helpers.dart' show tocContentControlFixture, paragraphIndentOverrideFixture;

/// Regressões descobertas usando a interface real em 02/12/2026.
/// O DOM nativo é essencial: o fake não reproduz o roubo de foco por Range.
void main() {
  final schema = officeQuillSchema();
  final adapter = domBindings.adapter;
  late DomElement host;
  late web.HTMLElement nativeHost;
  late OfficeWordEditor editor;

  setUpAll(() async {
    for (final href in [
      'packages/dart_quill/assets/office_word_editor.css',
      'packages/dart_quill/assets/office_word_icons.css'
    ]) {
      final link = web.HTMLLinkElement()
        ..rel = 'stylesheet'
        ..href = href;
      final loaded = Completer<void>();
      link.addEventListener('load', ((web.Event _) => loaded.complete()).toJS);
      link.addEventListener('error',
          ((web.Event _) => loaded.completeError(StateError(href))).toJS);
      web.document.head!.append(link);
      await loaded.future;
    }
  });

  void mount(
      {int paragraphs = 3,
      OfficeWordMode mode = OfficeWordMode.word,
      OfficeProgressivePagination? progressive}) {
    host = adapter.document.createElement('div');
    adapter.document.body.append(host);
    nativeHost = web.document.body!.lastElementChild! as web.HTMLElement;
    editor = OfficeWordEditor.mount(
      host: host,
      adapter: adapter,
      schema: schema,
      options: OfficeWordEditorOptions(
          mode: mode, progressivePagination: progressive),
      document: schema.node(
          'doc',
          null,
          Fragment.from([
            for (var i = 0; i < paragraphs; i++)
              schema.node('paragraph', null,
                  Fragment.from([schema.text('alfa beta $i alfa')])),
          ])),
    );
  }

  setUp(() {
    // Existing command tests explicitly keep the ribbon pinned open.
    web.window.localStorage.setItem(OfficeRibbon.preferenceKey,
        '{"version":1,"layout":"classic","display":"always"}');
  });

  tearDown(() {
    web.window.localStorage.removeItem(OfficeRibbon.preferenceKey);
    editor.dispose();
    host.remove();
  });

  web.HTMLInputElement field(String key) =>
      nativeHost.querySelector('input[data-field="$key"]')!
          as web.HTMLInputElement;

  void input(web.HTMLInputElement field, String value) {
    field.value = value;
    field.setSelectionRange(value.length, value.length);
    field.dispatchEvent(web.Event('input', web.EventInit(bubbles: true)));
  }

  web.KeyboardEvent key(String value, {bool ctrl = false, bool shift = false}) {
    final event = web.KeyboardEvent(
        'keydown',
        web.KeyboardEventInit(
          key: value,
          ctrlKey: ctrl,
          shiftKey: shift,
          bubbles: true,
          cancelable: true,
        ));
    web.document.activeElement!.dispatchEvent(event);
    return event;
  }

  void tocDocument() {
    mount();
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph'),
      schema.node('heading', {'level': 1}, Fragment.from([schema.text('Introdução')])),
      schema.node('paragraph', null, Fragment.from([schema.text('Corpo do documento')])),
      schema.node('heading', {'level': 2, 'style': {'pageBreakBefore': true}},
          Fragment.from([schema.text('Detalhes')])),
    ])));
  }

  void ribbonOption(String label) {
    (nativeHost.querySelector('[title="Opções de Exibição da Faixa"]')!
            as web.HTMLElement)
        .click();
    final labels = nativeHost.querySelectorAll(
        '[data-popup-group="ribbon:display"] .dq-office-menu-label');
    for (var i = 0; i < labels.length; i++) {
      final item = labels.item(i)! as web.HTMLElement;
      if (item.textContent == label) {
        (item.parentElement!.parentElement! as web.HTMLElement).click();
        return;
      }
    }
    fail('Missing ribbon option: $label');
  }

  test('automatic ribbon adapts to height without oscillating or changing content', () async {
    web.window.localStorage.removeItem(OfficeRibbon.preferenceKey);
    mount(paragraphs: 1);
    nativeHost.style.width = '1000px';
    final before = editor.state.doc;
    final ribbon = nativeHost.querySelector('.dq-office-ribbon')!;
    bool collapsed() => ribbon.classList.contains('dq-office-ribbon-tabs-only');
    Future<void> resize(int height) async {
      nativeHost.style.height = '${height}px';
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    for (final height in [450, 900, 450, 900]) {
      await resize(height);
      expect(collapsed(), height == 450, reason: '$height');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(collapsed(), height == 450, reason: 'stable at $height');
    }
    ribbonOption('Sempre mostrar a faixa');
    await resize(450);
    expect(collapsed(), isFalse);
    ribbonOption('Mostrar somente guias');
    await resize(900);
    expect(collapsed(), isTrue);
    ribbonOption('Ajustar automaticamente');
    expect(collapsed(), isFalse);
    await resize(450);
    expect(collapsed(), isTrue);
    ribbonOption('Faixa de uma linha');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(collapsed(), isFalse, reason: 'single line leaves more editing area');
    expect(editor.state.doc.eq(before), isTrue);
    expect(history.undoDepth(editor.state), 0);
  });

  test('ribbon preferences survive remount without storing document data', () async {
    mount(paragraphs: 1);
    ribbonOption('Faixa de uma linha');
    ribbonOption('Mostrar somente guias');
    final saved = jsonDecode(web.window.localStorage.getItem(OfficeRibbon.preferenceKey)!);
    expect(saved, {'version': 1, 'layout': 'single', 'display': 'tabs'});
    editor.dispose();
    host.remove();
    mount(paragraphs: 2);
    final ribbon = nativeHost.querySelector('.dq-office-ribbon')!;
    expect(ribbon.classList.contains('dq-office-ribbon-single-line'), isTrue);
    expect(ribbon.classList.contains('dq-office-ribbon-tabs-only'), isTrue);
    final home = nativeHost.querySelector('.dq-office-ribbon-tab-active')! as web.HTMLElement;
    home.click();
    expect(nativeHost.querySelector('.dq-office-ribbon-viewport')!.getBoundingClientRect().height,
        inInclusiveRange(40, 48));
    expect(editor.state.doc.childCount, 2);
    expect(history.undoDepth(editor.state), 0);
    ribbonOption('Ajustar automaticamente');
    expect(jsonDecode(web.window.localStorage.getItem(OfficeRibbon.preferenceKey)!)['display'], 'automatic');
  });

  test('invalid ribbon preferences fall back to classic automatic layout', () async {
    for (final saved in ['broken json', '{"version":2,"layout":"single","display":"tabs"}',
      '{"version":1,"layout":"unknown","display":"tabs"}']) {
      web.window.localStorage.setItem(OfficeRibbon.preferenceKey, saved);
      mount(paragraphs: 1);
      nativeHost.style.height = '900px';
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final ribbon = nativeHost.querySelector('.dq-office-ribbon')!;
      expect(ribbon.classList.contains('dq-office-ribbon-single-line'), isFalse);
      expect(ribbon.classList.contains('dq-office-ribbon-tabs-only'), isFalse);
      nativeHost.style.height = '450px';
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(ribbon.classList.contains('dq-office-ribbon-tabs-only'), isTrue);
      if (saved != '{"version":1,"layout":"unknown","display":"tabs"}') {
        editor.dispose();
        host.remove();
      }
    }
  });

  test(
      'single line ribbon retains secondary commands and restores classic layout',
      () async {
    mount(paragraphs: 1);
    nativeHost.style.width = '1900px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    final before = editor.state.doc;
    ribbonOption('Faixa de uma linha');
    final content = nativeHost.querySelector('.dq-office-ribbon-content')!;
    expect(content.getBoundingClientRect().height, lessThanOrEqualTo(48));
    expect(editor.state.doc.eq(before), isTrue);
    expect(editor.state.selection.from, 1);
    expect(editor.state.selection.to, 5);
    expect(nativeHost.querySelector('[title="Sobrescrito"]'), isNull);
    final more = nativeHost.querySelector('[title="Mais opções de fonte"]')!
        as web.HTMLElement;
    more.click();
    expect(more.getAttribute('aria-expanded'), 'true');
    key('Escape');
    expect(web.document.activeElement, more);
    expect(more.getAttribute('aria-expanded'), 'false');
    more.click();
    (nativeHost.querySelector('[title="Sobrescrito"]')! as web.HTMLElement)
        .click();
    expect(
        editor.state.doc.firstChild!.firstChild!.marks
            .firstWhere((m) => m.type.name == 'script')
            .attrs['value'],
        'super');
    editor.runCommand('undo');
    expect(editor.state.doc.eq(before), isTrue);
    nativeHost.style.width = '600px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(nativeHost.querySelector('.dq-office-ribbon-more-panel'), isNull);
    ribbonOption('Faixa clássica');
    expect(content.getBoundingClientRect().height, greaterThan(90));
    expect(nativeHost.querySelectorAll('[title="Sobrescrito"]').length, 1);
    expect(nativeHost.querySelector('[title="Mais opções de fonte"]'), isNull);
    expect(editor.state.doc.eq(before), isTrue);
  });

  test('tabs only floats without shifting page and dismisses outside or Escape',
      () async {
    mount(paragraphs: 1);
    final before = editor.state.doc;
    ribbonOption('Mostrar somente guias');
    final viewport = nativeHost.querySelector('.dq-office-ribbon-viewport')!;
    expect(viewport.getBoundingClientRect().height, 0);
    final pageTop = nativeHost
        .querySelector('.dq-office-canvas')!
        .getBoundingClientRect()
        .top;
    final home = nativeHost.querySelector('.dq-office-ribbon-tab-active')!
        as web.HTMLElement;
    home.click();
    expect(viewport.getBoundingClientRect().height, greaterThan(90));
    expect(
        nativeHost
            .querySelector('.dq-office-canvas')!
            .getBoundingClientRect()
            .top,
        closeTo(pageTop, .1));
    expect(home.getAttribute('aria-expanded'), 'true');
    web.document.dispatchEvent(web.KeyboardEvent(
        'keydown', web.KeyboardEventInit(key: 'Escape', bubbles: true)));
    expect(viewport.getBoundingClientRect().height, 0);
    expect(home.getAttribute('aria-expanded'), 'false');
    home.click();
    nativeHost.querySelector('.dq-office-canvas')!.dispatchEvent(
        web.PointerEvent('pointerdown', web.PointerEventInit(bubbles: true)));
    expect(viewport.getBoundingClientRect().height, 0);
    home.click();
    final floatingDocument = web.HTMLDivElement()..contentEditable = 'true';
    nativeHost.querySelector('.dq-office-overlay')!.append(floatingDocument);
    floatingDocument.dispatchEvent(web.PointerEvent('pointerdown', web.PointerEventInit(bubbles: true)));
    expect(viewport.getBoundingClientRect().height, 0);
    floatingDocument.remove();
    home.click();
    ribbonOption('Faixa de uma linha');
    expect(viewport.getBoundingClientRect().height, 0);
    home.click();
    expect(viewport.getBoundingClientRect().height, lessThanOrEqualTo(48));
    ribbonOption('Faixa clássica');
    expect(viewport.getBoundingClientRect().height, 0);
    home.click();
    ribbonOption('Sempre mostrar a faixa');
    expect(viewport.getBoundingClientRect().height, greaterThan(90));
    expect(editor.state.doc.eq(before), isTrue);
  });
  test('ribbon responsive keeps whole style cards and exposes overflow controls', () async {
    mount(paragraphs: 1);
    for (final width in [1500, 1000, 800, 600, 420, 1500]) {
      nativeHost.style.width = '${width}px';
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final track = nativeHost.querySelector('.dq-office-stylegallery-track')!;
      final card = track.firstElementChild!;
      expect(track.clientWidth, greaterThanOrEqualTo(card.getBoundingClientRect().width), reason: '$width');
      final content = nativeHost.querySelector('.dq-office-ribbon-content')!;
      expect(content.clientWidth, lessThanOrEqualTo(width));
      final collapsed = nativeHost.querySelectorAll('.dq-office-ribbon-group-collapsed').length;
      if (width <= 600) expect(collapsed, 2);
      if (width == 1500) expect(collapsed, 0);
      if (width == 420) {
        final right = nativeHost.querySelector('.dq-office-ribbon-paddle-right')! as web.HTMLElement;
        expect(right.getBoundingClientRect().width, greaterThan(0));
        right.click();
        expect(content.scrollLeft, greaterThan(0));
        final left = nativeHost.querySelector('.dq-office-ribbon-paddle-left')! as web.HTMLElement;
        expect(left.getBoundingClientRect().width, greaterThan(0));
        left.click();
        expect(content.scrollLeft, 0);
        (nativeHost.querySelector('[title="Mais guias"]')! as web.HTMLElement).click();
        final view = [for (var n = 0; n < nativeHost.querySelectorAll('.dq-office-menu-item').length; n++) nativeHost.querySelectorAll('.dq-office-menu-item').item(n)]
            .whereType<web.HTMLElement>().firstWhere((e) => e.textContent!.contains('Exibir'));
        view.click();
        expect(nativeHost.querySelector('.dq-office-ribbon-tab-active')!.textContent, 'Exibir');
        ([for (var n = 0; n < nativeHost.querySelectorAll('.dq-office-ribbon-tab').length; n++) nativeHost.querySelectorAll('.dq-office-ribbon-tab').item(n)]
            .whereType<web.HTMLElement>().firstWhere((e) => e.textContent == 'Página Inicial')).click();
      }
    }
  });

  for (final width in [420, 1500]) {
    test('Ribbon keyboard focus reveals home gallery width=$width', () async {
      mount(paragraphs: 1);
      nativeHost.style.width = '${width}px';
      await Future<void>.delayed(const Duration(milliseconds: 80));
      editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
      final original = editor.state.doc;
      final selected = editor.state.selection;
      final depth = history.undoDepth(editor.state);
      final track = nativeHost.querySelector('.dq-office-stylegallery-track')!;
      final body = nativeHost.querySelector('.dq-office-ribbon-content')!;
      final cards = track.querySelectorAll('button');
      void reveal(int index) {
        final card = cards.item(index)! as web.HTMLElement;
        // The editor must reveal the target even when browser auto-scroll is
        // suppressed. Native Tab and Shift+Tab are also checked manually.
        card.focus(web.FocusOptions(preventScroll: true));
        final rect = card.getBoundingClientRect();
        final gallery = track.getBoundingClientRect();
        final ribbon = body.getBoundingClientRect();
        expect(rect.left, greaterThanOrEqualTo(gallery.left - 1));
        expect(rect.right, lessThanOrEqualTo(gallery.right + 1));
        final left = nativeHost.querySelector('.dq-office-ribbon-paddle-left')!.getBoundingClientRect();
        final right = nativeHost.querySelector('.dq-office-ribbon-paddle-right')!.getBoundingClientRect();
        expect(rect.left, greaterThanOrEqualTo(ribbon.left + (left.width > 0 ? 24 : 0) - 1));
        expect(rect.right, lessThanOrEqualTo(ribbon.right - (right.width > 0 ? 24 : 0) + 1));
      }
      for (var i = 0; i < cards.length; i++) reveal(i);
      expect(track.scrollLeft, greaterThan(0));
      for (var i = cards.length - 1; i >= 0; i--) reveal(i);
      expect(track.scrollLeft, 0);
      expect(editor.state.doc.eq(original), isTrue);
      expect(editor.state.selection.eq(selected), isTrue);
      expect(history.undoDepth(editor.state), depth);
    });
  }

  for (final collapsed in [false, true]) {
    test('Ribbon keyboard focus reveals table gallery collapsed=$collapsed', () async {
      mount(paragraphs: 1);
      nativeHost.style.width = '1400px';
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Inserir') tab.click();
      }
      (nativeHost.querySelector('[title="Tabela"]')! as web.HTMLElement).click();
      (nativeHost.querySelector('.dq-office-gridcell[data-rows="2"][data-columns="2"]')! as web.HTMLElement).click();
      nativeHost.style.width = collapsed ? '560px' : '1400px';
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (collapsed) {
        (nativeHost.querySelector('[title="Expandir Estilos de Tabela"]')! as web.HTMLElement).click();
      }
      final original = editor.state.doc;
      final selected = editor.state.selection;
      final depth = history.undoDepth(editor.state);
      final track = nativeHost.querySelector('.dq-office-table-gallery-track')!;
      final cards = track.querySelectorAll('[data-table-style-id]');
      expect(cards.length, 6);
      for (final index in [5, 0, 4, 1]) {
        final card = cards.item(index)! as web.HTMLElement;
        card.focus(web.FocusOptions(preventScroll: true));
        final rect = card.getBoundingClientRect();
        final bounds = track.getBoundingClientRect();
        expect(rect.left, greaterThanOrEqualTo(bounds.left - 1));
        expect(rect.right, lessThanOrEqualTo(bounds.right + 1));
      }
      if (collapsed) expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNotNull);
      expect(editor.state.doc.eq(original), isTrue);
      expect(editor.state.selection.eq(selected), isTrue);
      expect(history.undoDepth(editor.state), depth);
    });
  }

  test('Ribbon resize preserves focus across collapsed groups and panels', () async {
    mount(paragraphs: 1);
    nativeHost.style.width = '1500px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    final original = editor.state.doc;
    final selected = editor.state.selection;
    final depth = history.undoDepth(editor.state);
    final italic = nativeHost.querySelector('[title="Itálico (Ctrl+I)"]')! as web.HTMLElement;
    italic.focus(web.FocusOptions(preventScroll: true));
    nativeHost.style.width = '420px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final trigger = nativeHost.querySelector('[title="Expandir Fonte"]')! as web.HTMLElement;
    expect(web.document.activeElement, trigger);
    expect(trigger.getBoundingClientRect().width, greaterThan(0));
    nativeHost.style.width = '1500px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(web.document.activeElement, nativeHost.querySelector('.dq-office-ribbon-rows input'));
    nativeHost.style.width = '420px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    trigger.click();
    italic.focus(web.FocusOptions(preventScroll: true));
    nativeHost.style.width = '450px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNull);
    expect(web.document.activeElement, trigger);
    trigger.click();
    italic.focus(web.FocusOptions(preventScroll: true));
    nativeHost.style.width = '1500px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(web.document.activeElement, italic);
    expect(italic.getBoundingClientRect().width, greaterThan(0));
    expect(editor.state.doc.eq(original), isTrue);
    expect(editor.state.selection.eq(selected), isTrue);
    expect(history.undoDepth(editor.state), depth);
  });

  test('Ribbon resize reveals focused gallery card without stealing document focus', () async {
    mount(paragraphs: 1);
    nativeHost.style.width = '1500px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final track = nativeHost.querySelector('.dq-office-stylegallery-track')!;
    final cards = track.querySelectorAll('button');
    final card = cards.item(cards.length - 2)! as web.HTMLElement;
    card.focus(web.FocusOptions(preventScroll: true));
    for (final width in [420, 600, 1500]) {
      nativeHost.style.width = '${width}px';
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(web.document.activeElement, card);
      final rect = card.getBoundingClientRect();
      final bounds = track.getBoundingClientRect();
      expect(rect.left, greaterThanOrEqualTo(bounds.left - 1));
      expect(rect.right, lessThanOrEqualTo(bounds.right + 1));
      expect(rect.left, greaterThanOrEqualTo(nativeHost.getBoundingClientRect().left));
      expect(rect.right, lessThanOrEqualTo(nativeHost.getBoundingClientRect().left + width - 28));
    }
    editor.view.focus();
    final page = web.document.activeElement;
    nativeHost.style.width = '420px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(web.document.activeElement, page);
  });

  test('Ribbon resize returns focus to visible tabs when automatic mode hides commands', () async {
    web.window.localStorage.removeItem(OfficeRibbon.preferenceKey);
    mount(paragraphs: 1);
    nativeHost.style.width = '1500px';
    nativeHost.style.height = '900px';
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final italic = nativeHost.querySelector('[title="Itálico (Ctrl+I)"]')! as web.HTMLElement;
    italic.focus(web.FocusOptions(preventScroll: true));
    nativeHost.style.height = '450px';
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final ribbon = nativeHost.querySelector('.dq-office-ribbon')!;
    expect(ribbon.classList.contains('dq-office-ribbon-tabs-only'), isTrue);
    expect(web.document.activeElement, nativeHost.querySelector('.dq-office-ribbon-tab-active'));
    expect(history.undoDepth(editor.state), 0);
  });

  for (final palette in [false, true]) {
    for (final widths in [(1500, 1600), (1500, 420), (550, 1500), (550, 420)]) {
      test('Ribbon submenu resize restores origin palette=$palette widths=$widths', () async {
        mount(paragraphs: 1);
        nativeHost.style.width = '${widths.$1}px';
        nativeHost.style.height = '900px';
        await Future<void>.delayed(const Duration(milliseconds: 80));
        editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
        final original = editor.state.doc;
        final selected = editor.state.selection;
        final depth = history.undoDepth(editor.state);
        final group = nativeHost.querySelector('[title="Expandir Fonte"]')! as web.HTMLElement;
        if (widths.$1 < 600) group.click();
        final title = palette ? 'Opções de Cor do Realce do Texto' : 'Alternar maiúsculas/minúsculas';
        final trigger = nativeHost.querySelector('[title="$title"]')! as web.HTMLElement;
        trigger.click();
        final focusedItem = web.document.activeElement;
        expect(focusedItem, isNot(trigger));
        expect(nativeHost.querySelectorAll('.dq-office-popup').length, greaterThan(0));
        // A height-only change in pinned mode leaves the layout and popup
        // intact. Resolving its anchor must not steal focus from the submenu.
        nativeHost.style.height = '850px';
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(web.document.activeElement, focusedItem);
        nativeHost.style.width = '${widths.$2}px';
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNull);
        expect(nativeHost.querySelectorAll('.dq-office-popup').length, 0);
        expect(web.document.activeElement, widths.$2 < 600 ? group : trigger);
        final restored = web.document.activeElement!;
        expect(restored.getBoundingClientRect().width, greaterThan(0));
        expect(editor.state.doc.eq(original), isTrue);
        expect(editor.state.selection.eq(selected), isTrue);
        expect(history.undoDepth(editor.state), depth);
      });
    }
  }

  test('Insert collapses header group and retains nested commands after resize', () async {
    mount(paragraphs: 1);
    nativeHost.style.width = '600px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Inserir') tab.click();
    }
    final trigger = nativeHost.querySelector('[title="Expandir Cabeçalho e Rodapé"]')! as web.HTMLElement;
    expect(trigger.getBoundingClientRect().width, greaterThan(0));
    trigger.click();
    final panel = nativeHost.querySelector('.dq-office-ribbon-group-panel')!;
    final header = panel.querySelector('[title="Cabeçalho"]')! as web.HTMLElement;
    expect(web.document.activeElement, header);
    header.click();
    expect(nativeHost.querySelector('[aria-label="Editar Cabeçalho"]'), isNotNull);
    // Select the command via a real nested menu, then verify the region session.
    (nativeHost.querySelector('[aria-label="Editar Cabeçalho"]')! as web.HTMLElement).click();
    expect(editor.headerFooter.isActive, isTrue);
    editor.headerFooter.exit();
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Inserir') tab.click();
    }
    final reopened = nativeHost.querySelector('[title="Expandir Cabeçalho e Rodapé"]')! as web.HTMLElement;
    reopened.click();
    key('Escape');
    expect(web.document.activeElement, reopened);
    expect(reopened.getAttribute('aria-expanded'), 'false');
    reopened.click();
    nativeHost.style.width = '1500px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNull);
    expect(nativeHost.querySelectorAll('[title="Cabeçalho"]').length, 1);
    expect(nativeHost.querySelector('[title="Cabeçalho"]')!.getBoundingClientRect().width, greaterThan(0));
  });

  test('single line table alignment stays accessible at every width', () async {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [3000]}, Fragment.from(schema.node('tableRow', null,
            Fragment.from(schema.node('tableCell', null, Fragment.from(
                schema.node('paragraph', null, Fragment.from(schema.text('Alfa')))))))))));
    editor.openDocument(doc);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, 4)));
    editor.view.focus();
    final selection = editor.state.selection;
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    ribbonOption('Faixa de uma linha');
    for (final width in [2000, 1200, 600, 2000]) {
      nativeHost.style.width = '${width}px';
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final trigger = nativeHost.querySelector('[title="Expandir Alinhamento"]')! as web.HTMLElement;
      expect(trigger.getBoundingClientRect().height, greaterThan(0),
          reason: 'the 3 by 3 grid must not be clipped inside a single line');
      final triggers = nativeHost.querySelectorAll('.dq-office-ribbon-group-trigger');
      for (var i = 0; i < triggers.length; i++) {
        final button = triggers.item(i)! as web.Element;
        final box = button.getBoundingClientRect();
        if (box.height == 0) continue;
        final label = button.querySelector('.dq-office-btn-text')!.getBoundingClientRect();
        expect(label.height, lessThanOrEqualTo(14), reason: 'group names stay on one line');
        expect(label.left, greaterThanOrEqualTo(box.left));
        expect(label.right, lessThanOrEqualTo(box.right));
      }
      trigger.click();
      final panel = nativeHost.querySelector('.dq-office-ribbon-group-panel')!;
      final bounds = panel.getBoundingClientRect();
      final buttons = panel.querySelectorAll('.dq-office-cell-align-button');
      expect(buttons.length, 9);
      for (var i = 0; i < buttons.length; i++) {
        final box = (buttons.item(i)! as web.Element).getBoundingClientRect();
        expect(box.height, greaterThanOrEqualTo(24));
        expect(box.top, greaterThanOrEqualTo(bounds.top));
        expect(box.bottom, lessThanOrEqualTo(bounds.bottom));
      }
      expect(editor.state.selection.eq(selection), isTrue);
      key('Escape');
      expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNull);
      expect(web.document.activeElement, trigger);
      trigger.click();
      (nativeHost.querySelector('[title="Alinhar à Parte Inferior Direita"]')! as web.HTMLElement).click();
      expect(editor.state.doc.child(0).child(0).child(0).attrs['word']['vAlign'], 'bottom');
      expect(editor.state.doc.child(0).child(0).child(0).child(0).attrs['align'], 'right');
      expect(editor.state.selection.eq(selection), isTrue);
      editor.runCommand('undo');
      expect(editor.state.doc.eq(doc), isTrue);
    }
    ribbonOption('Faixa clássica');
    final trigger = nativeHost.querySelector('[title="Expandir Alinhamento"]')!;
    expect(trigger.getBoundingClientRect().height, 0);
    expect(nativeHost.querySelector('.dq-office-cell-align-grid')!.getBoundingClientRect().height,
        greaterThanOrEqualTo(72));
    expect(editor.state.doc.eq(doc), isTrue);
  });

  test('Table Layout collapses whole groups and alignment popup preserves editing', () async {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [3000, 3000]}, Fragment.from(schema.node('tableRow', null,
            Fragment.from([for (final text in ['Alfa', 'Beta']) schema.node('tableCell', null,
                Fragment.from(schema.node('paragraph', null, Fragment.from(schema.text(text)))))]))))));
    editor.openDocument(doc);
    final map = OfficeTableMap.of(doc, 0);
    editor.view.dispatch(editor.state.tr..setSelection(CellSelection.create(doc,
        map.cells.first.pos, map.cells.last.pos, map.cells.map((c) => c.pos).toList())));
    editor.view.focus();
    final selection = editor.state.selection;
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    for (final width in [2000, 800, 420, 2000, 600]) {
      nativeHost.style.width = '${width}px';
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final collapsed = nativeHost.querySelectorAll('.dq-office-ribbon-group-collapsed').length;
      if (width == 2000) expect(collapsed, 0);
      if (width <= 800) expect(collapsed, greaterThan(1));
      expect(nativeHost.querySelectorAll('.dq-office-cell-align-button').length, 9);
      expect(editor.state.selection.eq(selection), isTrue);
    }
    final trigger = nativeHost.querySelector('[title="Expandir Alinhamento"]')! as web.HTMLElement;
    expect(trigger.getBoundingClientRect().width, greaterThan(0));
    trigger.click();
    var panel = nativeHost.querySelector('.dq-office-ribbon-group-panel')!;
    expect(panel.querySelectorAll('.dq-office-cell-align-button').length, 9);
    expect(panel.getBoundingClientRect().width, lessThanOrEqualTo(600));
    expect(web.document.activeElement, panel.querySelector('.dq-office-cell-align-button'));
    key('Escape');
    expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNull);
    expect(web.document.activeElement, trigger);
    expect(editor.state.doc.eq(doc), isTrue);
    trigger.click();
    panel = nativeHost.querySelector('.dq-office-ribbon-group-panel')!;
    (panel.querySelector('[title="Alinhar à Parte Inferior Direita"]')! as web.HTMLElement).click();
    expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNull);
    expect(editor.state.selection.eq(selection), isTrue);
    final aligned = editor.state.doc;
    for (var i = 0; i < 2; i++) {
      final cell = aligned.child(0).child(0).child(i);
      expect(cell.attrs['word']['vAlign'], 'bottom');
      expect(cell.child(0).attrs['align'], 'right');
    }
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(aligned), isTrue);
    trigger.click();
    nativeHost.style.width = '2000px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNull);
    expect(nativeHost.querySelectorAll('.dq-office-cell-align-button').length, 9);
    expect(nativeHost.querySelector('[title="Alinhar à Parte Inferior Direita"]')!
        .getAttribute('aria-pressed'), 'true');
  });

  test('Layout keeps paragraph measurements visible and scrollable at narrow widths', () async {
    mount(paragraphs: 1);
    final before = editor.state.doc;
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Layout') tab.click();
    }
    for (final width in [600, 420, 1500]) {
      nativeHost.style.width = '${width}px';
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(nativeHost.querySelector('[title="Expandir Parágrafo"]'), isNull);
      final group = nativeHost.querySelector('.dq-office-layout-paragraph')!;
      expect(group.classList.contains('dq-office-ribbon-group-collapsed'), isFalse);
      expect(group.querySelectorAll('input').length, 4);
      expect(group.querySelector('input')!.getBoundingClientRect().width, greaterThan(0));
      if (width == 420) {
        final right = nativeHost.querySelector('.dq-office-ribbon-paddle-right')! as web.HTMLElement;
        right.click();
        expect(nativeHost.querySelector('.dq-office-ribbon-content')!.scrollLeft, greaterThan(0));
      }
    }
    expect(editor.state.doc.eq(before), isTrue);
  });

  for (final group in ['Fonte', 'Parágrafo']) {
    for (final mode in ['wide', 'collapsed', 'tabsOnly']) {
      test('Ribbon submenu Escape restores $group focus mode=$mode', () async {
        mount(paragraphs: 1);
        nativeHost.style.width = mode == 'wide' ? '1600px' : '550px';
        await Future<void>.delayed(const Duration(milliseconds: 80));
        editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
        final original = editor.state.doc;
        final selected = editor.state.selection;
        final depth = history.undoDepth(editor.state);
        if (mode == 'tabsOnly') {
          ribbonOption('Mostrar somente guias');
          (nativeHost.querySelector('.dq-office-ribbon-tab-active')! as web.HTMLElement).click();
        }
        final groupTrigger = nativeHost.querySelector('[title="Expandir $group"]')! as web.HTMLElement;
        if (mode != 'wide') groupTrigger.click();
        final title = group == 'Fonte' ? 'Alternar maiúsculas/minúsculas'
            : 'Espaçamento entre Linhas e Parágrafos';
        final trigger = nativeHost.querySelector('[title="$title"]')! as web.HTMLElement;
        trigger.click();
        expect(nativeHost.querySelector('[role="menu"]'), isNotNull);
        expect(key('Escape').defaultPrevented, isTrue);
        expect(nativeHost.querySelector('[role="menu"]'), isNull);
        if (mode == 'wide') {
          expect(web.document.activeElement!.classList.contains('dq-office-page-content'), isTrue);
        } else {
          expect(web.document.activeElement, trigger);
        }
        if (mode != 'wide') {
          expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNotNull);
          expect(groupTrigger.getAttribute('aria-expanded'), 'true');
        }
        // Synthetic key events do not run a native button's default click.
        // Activate the restored control; real Enter is checked manually.
        trigger.click();
        expect(nativeHost.querySelector('[role="menu"]'), isNotNull);
        key('ArrowDown');
        key('Escape');
        if (mode == 'wide') {
          expect(web.document.activeElement!.classList.contains('dq-office-page-content'), isTrue);
        } else {
          expect(web.document.activeElement, trigger);
        }
        if (mode != 'wide') {
          key('Escape');
          expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'), isNull);
          expect(web.document.activeElement, groupTrigger);
          expect(groupTrigger.getAttribute('aria-expanded'), 'false');
        }
        if (mode == 'tabsOnly') {
          final viewport = nativeHost.querySelector('.dq-office-ribbon-viewport')!;
          expect(viewport.getBoundingClientRect().height, greaterThan(0));
          key('Escape');
          expect(viewport.getBoundingClientRect().height, 0);
        }
        expect(editor.state.doc.eq(original), isTrue);
        expect(editor.state.selection.eq(selected), isTrue);
        expect(history.undoDepth(editor.state), depth);
      });
    }
  }

  test('collapsed font panel preserves selection, nested palette and restores controls', () async {
    mount(paragraphs: 1);
    nativeHost.style.width = '550px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    final font = nativeHost.querySelector('[title="Expandir Fonte"]')! as web.HTMLElement;
    font.click();
    final panel = nativeHost.querySelector('.dq-office-ribbon-group-panel')!;
    (panel.querySelector('[title="Negrito (Ctrl+B)"]')! as web.HTMLElement).click();
    expect(editor.state.doc.firstChild!.firstChild!.marks.any((m) => m.type.name == 'bold'), isTrue);
    final size = panel.querySelector('.dq-office-font-size')! as web.HTMLInputElement;
    final pointer = web.PointerEvent('pointerdown', web.PointerEventInit(bubbles: true, cancelable: true));
    size.dispatchEvent(pointer);
    expect(pointer.defaultPrevented, isFalse);
    size.value = '18';
    size.dispatchEvent(web.Event('change', web.EventInit(bubbles: true)));
    expect(editor.state.doc.firstChild!.firstChild!.marks.firstWhere((m) => m.type.name == 'size').attrs['value'], '18pt');
    (panel.querySelector('[title="Opções de Cor do Realce do Texto"]')! as web.HTMLElement).click();
    final swatch = nativeHost.querySelector('[data-popup-group="palette:background"] button[title="#00ff00"]')! as web.HTMLElement;
    swatch.dispatchEvent(web.PointerEvent('pointerdown', web.PointerEventInit(bubbles: true)));
    swatch.click();
    expect(editor.state.doc.firstChild!.firstChild!.marks.firstWhere((m) => m.type.name == 'background').attrs['value'], '#00ff00');
    nativeHost.style.width = '1500px';
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(nativeHost.querySelectorAll('.dq-office-ribbon-group-panel').length, 0);
    expect(nativeHost.querySelectorAll('.dq-office-font-size').length, 1);
    final restored = nativeHost.querySelector('.dq-office-font-size')! as web.HTMLInputElement;
    expect(restored.getBoundingClientRect().width, greaterThan(0));
    expect(restored.value, '18');
  });

  for (final defaultNamespace in [false, true]) {
    test('DOCX namespace alias default=$defaultNamespace renders and exports edits', () async {
      mount();
      final codec = OfficeDocxCodec(schema: schema);
      final bytes = docxNamespaceFixture('q', defaultNamespace: defaultNamespace);
      final imported = await codec.importAsync(bytes, includePackageResources: false);
      editor.openDocument(PMNode.fromJSON(schema, imported.snapshot.body),
          sourceDocxBytes: bytes, sourceMap: imported.snapshot.sourceMap,
          styleCatalog: imported.styleCatalog);
      final run = nativeHost.querySelector('.dq-office-run')!;
      expect(run.textContent, 'Prefixo alternativo');
      final style = web.window.getComputedStyle(run);
      expect(style.color, 'rgb(0, 112, 192)');
      expect(int.parse(style.fontWeight), greaterThanOrEqualTo(600));
      final original = editor.state.doc;
      editor.view.dispatch(editor.state.tr..insertText('EDITADO ', 1));
      final edited = editor.state.doc;
      final saved = await editor.exportDocxAsync();
      final reopened = await codec.importAsync(saved, includePackageResources: false);
      expect(PMNode.fromJSON(schema, reopened.snapshot.body).textContent, edited.textContent);
      editor.runCommand('undo');
      expect(editor.state.doc.toJSON(), original.toJSON());
      editor.runCommand('redo');
      expect(editor.state.doc.toJSON(), edited.toJSON());
    });
  }

  test('estilo condicional de tabela repinta ao inserir linha e preserva DOCX', () async {
    mount();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableFixture();
    final snapshot = (await codec.importAsync(bytes)).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, snapshot.body),
        sourceDocxBytes: bytes, sourceMap: snapshot.sourceMap);
    List<String> colours() {
      final cells = nativeHost.querySelectorAll('.dq-office-table-cell');
      return [for (var i = 0; i < cells.length; i++)
        web.window.getComputedStyle(cells.item(i)! as web.Element).backgroundColor];
    }
    final original = colours();
    expect(original.take(3), ['rgb(244, 177, 131)', 'rgb(91, 155, 213)', 'rgb(91, 155, 213)']);
    expect(original[4], 'rgb(217, 226, 243)');
    expect(original[11], 'rgb(255, 255, 0)');
    final doc = editor.state.doc;
    final secondRowText = 1 + doc.firstChild!.firstChild!.nodeSize + 3;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, secondRowText)));
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    (nativeHost.querySelector('button[title="Inserir linha acima"]')! as web.HTMLElement).click();
    expect(colours(), hasLength(18));
    expect(colours()[4], 'rgb(217, 226, 243)');
    expect(colours()[7], 'rgb(255, 255, 255)');
    editor.runCommand('undo');
    expect(colours(), original);
    editor.runCommand('redo');
    final after = colours();
    final saved = await editor.exportDocxAsync();
    final reopened = (await codec.importAsync(saved)).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, reopened.body),
        sourceDocxBytes: saved, sourceMap: reopened.sourceMap);
    expect(colours(), after);
  });

  test('texto herdado da tabela aparece na faixa, aceita negrito e salva', () async {
    mount();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, snapshot.body),
        sourceDocxBytes: bytes, sourceMap: snapshot.sourceMap);
    web.CSSStyleDeclaration firstStyle() => web.window.getComputedStyle(
        nativeHost.querySelector('.dq-office-table-cell .dq-office-run')!);
    expect(firstStyle().fontFamily, contains('Courier New'));
    expect(firstStyle().fontSize, '24px');
    expect(firstStyle().fontWeight, '700');
    expect(firstStyle().color, 'rgb(0, 32, 96)');
    final doc = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, 4, 9)));
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Página Inicial') tab.click();
    }
    expect((nativeHost.querySelector('[aria-label="Fonte"]')! as web.HTMLInputElement).value, 'Courier New');
    (nativeHost.querySelector('button[title="Negrito (Ctrl+B)"]')! as web.HTMLElement).click();
    expect(firstStyle().fontWeight, '400');
    editor.runCommand('undo');
    expect(firstStyle().fontWeight, '700');
    editor.runCommand('redo');
    expect(firstStyle().fontWeight, '400');
    final saved = await editor.exportDocxAsync();
    final reopened = codec.import(saved).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, reopened.body),
        sourceDocxBytes: saved, sourceMap: reopened.sourceMap);
    expect(firstStyle().fontWeight, '400');
    expect(firstStyle().fontFamily, contains('Courier New'));
    expect(firstStyle().fontSize, '24px');
  });

  for (final mode in [null, 15]) {
    for (final context in ['corpo', 'cabeçalho', 'caixa']) {
      test('new table inherits document compatibility $mode in $context', () async {
        mount(paragraphs: 1);
        final codec = OfficeDocxCodec(schema: schema);
        final bytes = tableCompatibilityFixture(mode);
        final imported = await codec.importAsync(bytes, includePackageResources: false);
        final doc = PMNode.fromJSON(schema, imported.snapshot.body);
        expect(doc.attrs['compatibilityMode'], mode ?? 12);
        editor.openDocument(doc, sourceDocxBytes: bytes,
            sourceMap: imported.snapshot.sourceMap, styleCatalog: imported.styleCatalog);
        if (context == 'cabeçalho') editor.headerFooter.enter(header: true, pageIndex: 0);
        if (context == 'caixa') insertTextBox(editor);
        final before = editor.activeView.state.doc;
        ribbon_actions.insertTable(editor, 2, 2);
        PMNode selectedTable() => OfficeTableMap.at(editor.activeView.state.doc,
            editor.activeView.state.selection.from)!.table;
        expect(selectedTable().attrs['word']['compatibilityMode'], mode ?? 12);
        final table = editor.activeView.pageGraph.pages.first.fragments
            .whereType<TableFragment>().single;
        expect(table.rows.first.cells.first.xTwips, mode == 15 ? 0 : -108);
        editor.runCommand('undo');
        expect(editor.activeView.state.doc.toJSON(), before.toJSON());
        editor.runCommand('redo');
        expect(selectedTable().attrs['word']['compatibilityMode'], mode ?? 12);
        if (context == 'cabeçalho') editor.headerFooter.exit();
        if (context == 'caixa') editor.textBoxSession.exit();
        final saved = await editor.exportDocxAsync();
        final reopened = codec.import(saved).snapshot;
        expect(PMNode.fromJSON(schema, reopened.body).attrs['compatibilityMode'], mode ?? 12);
        // Opening a body-only document resets the mode, including after a
        // header or text-box session in a legacy DOCX.
        editor.openDocument(schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
        ribbon_actions.insertTable(editor, 1, 1);
        expect(selectedTable().attrs['word']['compatibilityMode'], 15);
      });
    }
  }

  for(final context in ['colunas','caixa','célula']) {
    test('largura da tabela nova respeita o contexto de $context', () {
      mount(paragraphs:1);
      if(context=='colunas') editor.setPageSetup(editor.pageSetup.copyWith(columnCount:2,columnSpacingTwips:720));
      if(context=='caixa') insertTextBox(editor);
      int expected;
      if(context=='célula') {
        ribbon_actions.insertTable(editor,2,2);
        final outer=OfficeTableMap.at(editor.state.doc,editor.state.selection.from)!;
        final cell=officeTableCellBox(editor.activeView.pageGraph,outer.cells.first.pos)!;
        expected=cell.widthTwips-cell.marginLeftTwips-cell.marginRightTwips;
      } else {
        expected=editor.activeView.pageGraph.pages.first.setup.columnWidthTwips;
      }
      ribbon_actions.insertTable(editor,2,3);
      final table=OfficeTableMap.at(editor.activeView.state.doc,editor.activeView.state.selection.from)!;
      expect(table.columns,3,reason:'o cursor deve entrar na tabela recém-inserida');
      expect((table.table.attrs['colWidths'] as List).cast<int>().reduce((a,b)=>a+b),expected);
      expect(officeTableColumnWidths(editor.activeView.pageGraph,table.tablePos,columns:3).reduce((a,b)=>a+b),expected);
    });
  }

  test('tabela nova usa grade Word e oferece seis estilos básicos persistentes', () async {
    mount(paragraphs:1); nativeHost.style.width='1400px';
    final tabs=nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for(var i=0;i<tabs.length;i++) { final tab=tabs.item(i)! as web.HTMLElement; if(tab.textContent=='Inserir') tab.click(); }
    (nativeHost.querySelector('[title="Tabela"]')! as web.HTMLElement).click();
    (nativeHost.querySelector('.dq-office-gridcell[data-rows="3"][data-columns="3"]')! as web.HTMLElement).click();
    final map=OfficeTableMap.at(editor.state.doc,editor.state.selection.from)!;
    expect(map.rows,3); expect(map.columns,3);
    final widths=(map.table.attrs['colWidths'] as List).cast<int>();
    expect(widths.length,3);
    expect(widths.reduce((a,b)=>a+b),editor.pageSetup.contentWidthTwips);
    expect(map.table.firstChild!.firstChild!.attrs['word']['width']['value'],widths.first);
    expect(map.table.attrs['word']['styleId'],'TableGrid');
    expect(nativeHost.querySelector('[data-table-style-id="TableGrid"]')!.getAttribute('aria-pressed'),'true');
    for(final option in ['headerRow','firstColumn','bandedRows']) expect((nativeHost.querySelector('[data-table-style-option="$option"]')! as web.HTMLInputElement).checked,true);
    expect((nativeHost.querySelector('[data-table-style-option="bandedColumns"]')! as web.HTMLInputElement).checked,false);
    editor.dispatch(editor.state.tr..insertText('Cabeçalho',map.cells.first.pos+2));
    (nativeHost.querySelector('[title="Mais estilos de tabela"]')! as web.HTMLElement).click();
    final panel=nativeHost.querySelector('.dq-office-table-gallery-panel')!;
    expect(panel.querySelectorAll('[data-table-style-id]').length,6);
    final plain=panel.querySelector('[data-table-style-id="PlainTable4"]')! as web.HTMLElement;
    expect(plain.getAttribute('aria-label'),'Tabela Simples 4'); plain.click();
    final first=nativeHost.querySelector('.dq-office-table-cell')!;
    expect(web.window.getComputedStyle(first).borderTopStyle,'none');
    expect(web.window.getComputedStyle(first.querySelector('.dq-office-run')!).fontWeight,'700');
    final middle=nativeHost.querySelectorAll('.dq-office-table-cell').item(4)! as web.Element;
    expect(web.window.getComputedStyle(middle).backgroundColor,'rgb(242, 242, 242)');
    editor.runCommand('undo');
    expect(nativeHost.querySelector('[data-table-style-id="TableGrid"]')!.getAttribute('aria-pressed'),'true');
    editor.runCommand('redo');
    final bytes=await editor.exportDocxAsync(); final imported=OfficeDocxCodec(schema:schema).import(bytes);
    editor.openDocument(PMNode.fromJSON(schema,imported.snapshot.body),sourceDocxBytes:bytes,sourceMap:imported.snapshot.sourceMap,styleCatalog:imported.styleCatalog);
    int? tablePos; editor.state.doc.descendants((node,pos,_,__) {if(node.type.name=='table') tablePos ??= pos; return true;});
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,tablePos!+4)));
    expect(nativeHost.querySelector('[data-table-style-id="PlainTable4"]')!.getAttribute('aria-pressed'),'true');
    expect(OfficeTableMap.at(editor.state.doc,editor.state.selection.from)!.table.attrs['colWidths'],widths);
    expect(nativeHost.querySelectorAll('[data-table-style-id]').length,6);
    expect(web.window.getComputedStyle(nativeHost.querySelector('.dq-office-table-cell .dq-office-run')!).fontWeight,'700');
  });

  test('galeria de tabela aplica definição completa e acompanha desfazer e DOCX', () async {
    mount(); nativeHost.style.width='1400px';
    final codec=OfficeDocxCodec(schema:schema); final bytes=conditionalTableTextFixture(); final imported=codec.import(bytes);
    editor.openDocument(PMNode.fromJSON(schema,imported.snapshot.body),sourceDocxBytes:bytes,sourceMap:imported.snapshot.sourceMap,styleCatalog:imported.styleCatalog);
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,4)));
    web.HTMLElement card(String id)=>nativeHost.querySelector('[data-table-style-id="$id"]')! as web.HTMLElement;
    expect(card('ConditionalExample').getAttribute('aria-pressed'),'true');
    card('ConditionalBase').click();
    expect(card('ConditionalBase').getAttribute('aria-pressed'),'true');
    final cells=nativeHost.querySelectorAll('.dq-office-table-cell');
    web.Element cell(int n)=>cells.item(n)! as web.Element;
    expect(web.window.getComputedStyle(cell(1)).backgroundColor,'rgb(217, 226, 243)');
    expect(web.window.getComputedStyle(cell(11)).backgroundColor,'rgb(255, 255, 0)');
    expect(web.window.getComputedStyle(cell(0).querySelector('.dq-office-run')!).fontSize,'18.67px');
    expect(web.window.getComputedStyle(cell(1).querySelector('.dq-office-run')!).fontFamily,contains('Arial'));
    expect(web.window.getComputedStyle(cell(1).querySelector('.dq-office-run')!).fontStyle,'italic');
    editor.runCommand('undo'); expect(card('ConditionalExample').getAttribute('aria-pressed'),'true');
    editor.runCommand('redo'); expect(card('ConditionalBase').getAttribute('aria-pressed'),'true');
    final saved=await editor.exportDocxAsync(); final reopened=codec.import(saved);
    editor.openDocument(PMNode.fromJSON(schema,reopened.snapshot.body),sourceDocxBytes:saved,sourceMap:reopened.snapshot.sourceMap,styleCatalog:reopened.styleCatalog);
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,4)));
    expect(card('ConditionalBase').getAttribute('aria-pressed'),'true');
    expect(nativeHost.querySelectorAll('[data-table-style-id]').length,2);
  });

  for(final box in [false,true]) {
    test('galeria de tabela atua no ${box ? 'texto da caixa' : 'cabeçalho'}', () {
      mount(); nativeHost.style.width='1400px';
      final imported=OfficeDocxCodec(schema:schema).import(conditionalTableTextFixture());
      final content=PMNode.fromJSON(schema,imported.snapshot.body);
      editor.openDocument(content,styleCatalog:imported.styleCatalog);
      final before=editor.state.doc;
      if(box) { insertTextBox(editor); } else { editor.headerFooter.enter(header:true,pageIndex:0); }
      final bodyAfterOpening=editor.state.doc;
      final view=editor.activeView;
      view.dispatch(view.state.tr..replaceWith(0,view.state.doc.content.size,content.content));
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc,4)));
      (nativeHost.querySelector('[data-table-style-id="ConditionalBase"]')! as web.HTMLElement).click();
      expect(view.state.doc.firstChild!.attrs['word']['styleId'],'ConditionalBase');
      expect(view.state.doc.firstChild!.firstChild!.firstChild!.firstChild!.attrs['style']['sizePt'],14);
      expect(editor.state.doc.eq(bodyAfterOpening),true);
      expect(before.firstChild!.attrs['word']['styleId'],'ConditionalExample');
    });
  }

  test('galeria de tabela recolhe sem cortar cartões e permite teclado no painel', () async {
    mount();
    final imported=OfficeDocxCodec(schema:schema).import(conditionalTableTextFixture());
    editor.openDocument(PMNode.fromJSON(schema,imported.snapshot.body),styleCatalog:imported.styleCatalog);
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,4)));
    for(final single in [false,true]) {
      nativeHost.style.width=single ? '1400px' : '560px';
      if(single) ribbonOption('Faixa de uma linha');
      await Future<void>.delayed(const Duration(milliseconds:80));
      final trigger=nativeHost.querySelector('[title="Expandir Estilos de Tabela"]')! as web.HTMLElement;
      expect(trigger.getBoundingClientRect().height,greaterThan(0)); trigger.click();
      final group=nativeHost.querySelector('.dq-office-ribbon-group-panel')!;
      final card=group.querySelector('[data-table-style-id="ConditionalBase"]')! as web.HTMLElement;
      expect(card.getBoundingClientRect().width,greaterThanOrEqualTo(70));
      (group.querySelector('[title="Mais estilos de tabela"]')! as web.HTMLElement).click();
      final panel=nativeHost.querySelector('.dq-office-table-gallery-panel')!;
      expect(panel.querySelectorAll('button').length,2);
      expect(panel.contains(web.document.activeElement),true);
      expect(key('Escape').defaultPrevented,true);
      expect(nativeHost.querySelector('.dq-office-table-gallery-panel'),isNull);
      expect((web.document.activeElement as web.Element).getAttribute('title'),'Mais estilos de tabela');
      expect(key('Escape').defaultPrevented,true);
      expect(web.document.activeElement,trigger);
      trigger.click();
      (nativeHost.querySelector('.dq-office-ribbon-group-panel [data-table-style-id="ConditionalBase"]')! as web.HTMLElement).click();
      expect(editor.state.doc.firstChild!.attrs['word']['styleId'],'ConditionalBase');
      expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'),isNull);
    }
  });

  test('opções de estilo da tabela atualizam aparência, histórico e DOCX', () async {
    mount();
    nativeHost.style.width = '1400px';
    final codec = OfficeDocxCodec(schema:schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    editor.openDocument(PMNode.fromJSON(schema,snapshot.body),sourceDocxBytes:bytes,sourceMap:snapshot.sourceMap);
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,4)));
    web.HTMLInputElement check(String option) => nativeHost.querySelector('[data-table-style-option="$option"]')! as web.HTMLInputElement;
    final defaults = {'headerRow':true,'totalRow':false,'firstColumn':true,'lastColumn':false,'bandedRows':true,'bandedColumns':false};
    for(final entry in defaults.entries) expect(check(entry.key).checked,entry.value);
    web.Element cell(int index) => nativeHost.querySelectorAll('.dq-office-table-cell').item(index)! as web.Element;
    check('headerRow').click();
    expect(check('headerRow').checked,false);
    expect(web.window.getComputedStyle(cell(0).querySelector('.dq-office-run')!).fontSize,'18.67px');
    expect(web.window.getComputedStyle(cell(1)).backgroundColor,'rgb(217, 226, 243)');
    check('bandedRows').click();
    expect(web.window.getComputedStyle(cell(1)).backgroundColor,'rgb(255, 255, 255)');
    expect(web.window.getComputedStyle(cell(11)).backgroundColor,'rgb(255, 255, 0)');
    editor.runCommand('undo');
    expect(check('bandedRows').checked,true);
    expect(check('headerRow').checked,false);
    editor.runCommand('undo');
    expect(check('headerRow').checked,true);
    editor.runCommand('redo');
    for(final entry in defaults.entries) {
      if(check(entry.key).checked) check(entry.key).click();
    }
    final saved=await editor.exportDocxAsync();
    final reopened=codec.import(saved).snapshot;
    editor.openDocument(PMNode.fromJSON(schema,reopened.body),sourceDocxBytes:saved,sourceMap:reopened.sourceMap);
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,4)));
    for(final option in defaults.keys) expect(check(option).checked,false);
  });

  for(final box in [false,true]) {
    test('opções de estilo da tabela atuam no ${box ? 'texto da caixa' : 'cabeçalho'}', () {
      mount(paragraphs:1);
      nativeHost.style.width='1400px';
      final codec=OfficeDocxCodec(schema:schema);
      final content=PMNode.fromJSON(schema,codec.import(conditionalTableTextFixture()).snapshot.body);
      if(box) { insertTextBox(editor); } else { editor.headerFooter.enter(header:true,pageIndex:0); }
      final view=editor.activeView;
      view.dispatch(view.state.tr..replaceWith(0,view.state.doc.content.size,content.content));
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc,4)));
      final check=nativeHost.querySelector('[data-table-style-option="headerRow"]')! as web.HTMLInputElement;
      expect(check.checked,true);
      check.click();
      expect(view.state.doc.firstChild!.firstChild!.firstChild!.firstChild!.attrs['style']['sizePt'],14);
      expect(check.checked,false);
      expect(editor.state.doc.textContent,contains('alfa beta'));
    });
  }

  test('opções de estilo continuam acessíveis na faixa compacta e de uma linha', () async {
    mount();
    final codec=OfficeDocxCodec(schema:schema);
    editor.openDocument(PMNode.fromJSON(schema,codec.import(conditionalTableTextFixture()).snapshot.body));
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,4)));
    for(final single in [false,true]) {
      nativeHost.style.width=single ? '1400px' : '560px';
      if(single) ribbonOption('Faixa de uma linha');
      await Future<void>.delayed(const Duration(milliseconds:80));
      final trigger=nativeHost.querySelector('[title="Expandir Opções de Estilo da Tabela"]')! as web.HTMLElement;
      expect(trigger.getBoundingClientRect().height,greaterThan(0));
      trigger.click();
      final panel=nativeHost.querySelector('.dq-office-ribbon-group-panel')!;
      expect(panel.querySelectorAll('input[type="checkbox"]').length,6);
      final check=panel.querySelector('[data-table-style-option="headerRow"]')! as web.HTMLInputElement;
      final before=check.checked;
      check.click();
      expect(check.checked,!before);
      check.focus();
      expect(key('Escape').defaultPrevented,true);
      expect(nativeHost.querySelector('.dq-office-ribbon-group-panel'),isNull);
      expect(web.document.activeElement,trigger);
    }
  });

  test('inserir linha atualiza tipografia herdada, digitação e histórico', () async {
    mount();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, snapshot.body),
        sourceDocxBytes: bytes, sourceMap: snapshot.sourceMap);
    web.CSSStyleDeclaration runStyle(int cell) => web.window.getComputedStyle(
        (nativeHost.querySelectorAll('.dq-office-table-cell').item(cell)! as web.Element)
            .querySelector('.dq-office-run')!);
    void insertAbove() {
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      (nativeHost.querySelector('button[title="Inserir linha acima"]')! as web.HTMLElement).click();
    }
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    expect(runStyle(0).fontSize, '24px');
    insertAbove();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(editor.state.selection, isA<CellSelection>());
    expect((editor.state.selection as CellSelection).cellPositions, hasLength(3));
    expect(nativeHost.querySelectorAll('.dq-office-cellmark').length, 3);
    expect(editor.state.doc.firstChild!.firstChild!.attrs['word']['heightTwips'], 600);
    final insertedCell = nativeHost.querySelector('.dq-office-table-cell')!;
    expect(insertedCell.getBoundingClientRect().height, greaterThanOrEqualTo(40));
    expect(runStyle(3).fontSize, '18.67px');
    expect(runStyle(3).fontWeight, '400');
    expect(runStyle(3).fontStyle, 'italic');
    expect(runStyle(3).color, 'rgb(156, 0, 6)');
    expect(runStyle(4).fontFamily, contains('Arial'));
    expect(runStyle(4).fontSize, '13.33px');
    editor.runCommand('undo');
    expect(runStyle(0).fontSize, '24px');
    editor.runCommand('redo');
    expect(runStyle(3).fontSize, '18.67px');
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4))..insertText('Novo'));
    expect(runStyle(0).fontSize, '24px');
    insertAbove();
    expect(runStyle(3).fontSize, '18.67px');
    final saved = await editor.exportDocxAsync();
    final reopened = codec.import(saved).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, reopened.body),
        sourceDocxBytes: saved, sourceMap: reopened.sourceMap);
    expect(runStyle(3).fontSize, '18.67px');
    expect(runStyle(3).color, 'rgb(156, 0, 6)');
    expect(nativeHost.textContent, contains('Novo'));
  });

  for (final box in [false, true]) {
    test('tipografia condicional acompanha inserção no ${box ? 'texto da caixa' : 'cabeçalho'}', () {
      mount(paragraphs:1);
      final codec = OfficeDocxCodec(schema: schema);
      final content = PMNode.fromJSON(schema, codec.import(conditionalTableTextFixture()).snapshot.body);
      if (box) {
        insertTextBox(editor);
      } else {
        editor.headerFooter.enter(header:true, pageIndex:0);
      }
      final view = editor.activeView;
      view.dispatch(view.state.tr..replaceWith(0, view.state.doc.content.size, content.content));
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 4)));
      tableInsertRow(view.state, view.dispatch, schema, above:true);
      final p = view.state.doc.firstChild!.child(1).firstChild!.firstChild!;
      expect(p.firstChild!.marks.firstWhere((m) => m.type.name == 'size').attrs['value'], '14pt');
      final surface = nativeHost.querySelector(box ? '.dq-office-tb-surface' : '.dq-office-hf-surface')!;
      final cell = surface.querySelectorAll('.dq-office-table-cell').item(3)! as web.Element;
      expect(web.window.getComputedStyle(cell.querySelector('.dq-office-run')!).fontSize, '18.67px');
      expect(editor.state.doc.textContent, contains('alfa beta'));
    });
  }

  test('sumário SDT importado projeta entradas e atualiza pelo diálogo', () async {
    mount();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = tocContentControlFixture();
    final snapshot = (await codec.importAsync(bytes, includePackageResources: false)).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, snapshot.body),
        sourceDocxBytes: bytes, sourceMap: snapshot.sourceMap);
    expect(nativeHost.querySelectorAll('.dq-office-toc-result').length, 2);
    expect(nativeHost.querySelector('.dq-office-toc-result')!.textContent, contains('Título original'));
    final range = officeTableOfContents(editor.state.doc).single;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, range.from + 4)));
    editor.view.focus();
    expect(key('F9').defaultPrevented, isTrue);
    field('entire').click();
    (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement).click();
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
    final reopened = PMNode.fromJSON(schema, codec.import(await editor.exportDocxAsync()).snapshot.body);
    expect(officeTableOfContents(reopened), hasLength(1));
    expect(officeTableOfContents(reopened).single.titleFrom, 0);
    expect(nativeHost.querySelector('.dq-office-toc-result')!.textContent, contains('Título original'));
  });

  test('recuo zerado na célula não herda primeira linha fora da borda', () async {
    mount();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = paragraphIndentOverrideFixture();
    final imported = await codec.importAsync(bytes, includePackageResources: false);
    editor.openDocument(PMNode.fromJSON(schema, imported.snapshot.body),
        sourceDocxBytes: bytes, sourceMap: imported.snapshot.sourceMap,
        styleCatalog: imported.styleCatalog);
    double verify() {
      final cell = nativeHost.querySelector('.dq-office-table-cell')!;
      final run = cell.querySelector('.dq-office-run')!;
      final margin = num.parse(cell.getAttribute('data-margin-left-twips')!) / 15;
      final delta = run.getBoundingClientRect().left - cell.getBoundingClientRect().left;
      expect(delta, closeTo(margin, 1), reason: 'o texto deve começar dentro da célula');
      expect(run.textContent, 'Texto dentro da célula');
      return delta;
    }
    final before = verify();
    final saved = await editor.exportDocxAsync();
    final reopened = await codec.importAsync(saved, includePackageResources: false);
    editor.openDocument(PMNode.fromJSON(schema, reopened.snapshot.body),
        sourceDocxBytes: saved, sourceMap: reopened.snapshot.sourceMap,
        styleCatalog: reopened.styleCatalog);
    expect(verify(), before);
  });

  void clickButton(String title) =>
      (nativeHost.querySelector('button[title="$title"]')! as web.HTMLElement).click();

  test('Sem cor suprime o estilo da tabela, preserva seleção e desfaz', () async {
    mount();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableFixture();
    final snapshot = (await codec.importAsync(bytes)).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    editor.openDocument(doc, sourceDocxBytes: bytes, sourceMap: snapshot.sourceMap);
    final map = OfficeTableMap.of(doc, 0);
    final targets = map.cellsIn(fromRow: 0, toRow: 0, fromColumn: 1, toColumn: 2);
    final selected = CellSelection.create(doc, targets.first.pos, targets.last.pos,
        [for (final c in targets) c.pos]);
    editor.view.dispatch(editor.state.tr..setSelection(selected));
    editor.view.focus();
    String colour(int i) => web.window.getComputedStyle(
        nativeHost.querySelectorAll('.dq-office-table-cell').item(i)! as web.Element).backgroundColor;
    expect(colour(1), 'rgb(91, 155, 213)');
    clickButton('Sombreamento');
    clickButton('Sem cor');
    expect(editor.state.selection.eq(selected), isTrue);
    expect(colour(0), 'rgb(244, 177, 131)');
    expect(colour(1), 'rgba(0, 0, 0, 0)');
    expect(colour(2), 'rgba(0, 0, 0, 0)');
    expect(colour(4), 'rgb(217, 226, 243)');
    expect(nativeHost.querySelector('.dq-office-palette'), isNull);
    final cleared = editor.state.doc;
    editor.runCommand('undo');
    expect(editor.state.doc.eq(doc), isTrue);
    expect(colour(1), 'rgb(91, 155, 213)');
    editor.runCommand('redo');
    expect(editor.state.doc.eq(cleared), isTrue);
    expect(editor.state.selection.eq(selected), isTrue);
    final saved = await editor.exportDocxAsync();
    final reopened = (await codec.importAsync(saved)).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, reopened.body),
        sourceDocxBytes: saved, sourceMap: reopened.sourceMap);
    expect(colour(0), 'rgb(244, 177, 131)');
    expect(colour(1), 'rgba(0, 0, 0, 0)');
    expect(colour(2), 'rgba(0, 0, 0, 0)');
  });

  test('menu Aa oferece cinco opções e preserva marcas, parágrafos e desfazer', () {
    mount(paragraphs: 1);
    final original = schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([
        schema.text('oLÁ ', [schema.marks['bold']!.create()]),
        schema.text('MUNDO. nOVA FRASE!', [schema.marks['background']!.create({'value': '#ffff00'})]),
      ])),
      schema.node('paragraph', null, Fragment.from([schema.text('OUTRO PARÁGRAFO')])),
    ]));
    for (final example in const [
      ('Primeira letra da frase em maiúscula.', 'Olá mundo. Nova frase!', 'Outro parágrafo'),
      ('minúscula', 'olá mundo. nova frase!', 'outro parágrafo'),
      ('MAIÚSCULAS', 'OLÁ MUNDO. NOVA FRASE!', 'OUTRO PARÁGRAFO'),
      ('Colocar Cada Palavra em Maiúscula.', 'Olá Mundo. Nova Frase!', 'Outro Parágrafo'),
      ('aLTERNAR mAIÚSC./mINÚSC.', 'Olá mundo. Nova frase!', 'outro parágrafo'),
    ]) {
      editor.openDocument(original);
      editor.view.dispatch(editor.state.tr..setSelection(
        TextSelection.create(editor.state.doc, 1, editor.state.doc.content.size - 1)));
      clickButton('Alternar maiúsculas/minúsculas');
      final items = nativeHost.querySelectorAll('[role="menuitem"]');
      expect(items.length, 5);
      final item = nativeHost.querySelector('[role="menuitem"][aria-label="${example.$1}"]')! as web.HTMLElement;
      item.click();
      expect(editor.state.doc.childCount, 2);
      expect(editor.state.doc.child(0).textContent, example.$2);
      expect(editor.state.doc.child(1).textContent, example.$3);
      expect(editor.state.doc.child(0).child(0).marks.single.type.name, 'bold');
      expect(editor.state.doc.child(0).child(1).marks.single.type.name, 'background');
      expect(editor.state.selection.empty, isFalse);
      expect(nativeHost.querySelector('[role="menu"]'), isNull);
      clickButton('Desfazer (Ctrl+Z)');
      expect(editor.state.doc.toJSON(), original.toJSON());
    }
  });

  for (final region in [false, true]) {
    test('limpar formatação mantém realce e distingue trecho no ${region ? 'cabeçalho' : 'corpo'}', () {
      mount(paragraphs: 1);
      final content = schema.node('doc', null, Fragment.from([
        schema.node('heading', {'level': 1}, Fragment.from([
          schema.text('alfa beta', [
            schema.marks['size']!.create({'value': '30pt'}),
            schema.marks['italic']!.create(),
            schema.marks['color']!.create({'value': '#ff0000'}),
            schema.marks['background']!.create({'value': '#ffff00'}),
          ])
        ]))
      ]));
      if (region) {
        editor.headerFooter.enter(header: true, pageIndex: 0);
        final view = editor.activeView;
        view.dispatch(view.state.tr..replaceWith(0, view.state.doc.content.size, content.content));
      } else {
        editor.openDocument(content);
      }
      final view = editor.activeView;
      final body = editor.state.doc;
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i) as web.HTMLElement;
        if (tab.textContent == 'Página Inicial') tab.click();
      }
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 1, 5)));
      clickButton('Limpar Toda a Formatação');
      web.Element run() => nativeHost.querySelector(
          '${region ? '.dq-office-hf-surface' : '.dq-office-pages'} .dq-office-run')!;
      expect(view.state.doc.firstChild!.type.name, 'heading');
      var style = web.window.getComputedStyle(run());
      expect(style.fontSize, '32px');
      expect(style.fontWeight, '700');
      expect(style.fontStyle, 'normal');
      expect(style.backgroundColor, 'rgb(255, 255, 0)');
      expect(style.color, 'rgb(0, 0, 0)');
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 1, 10)));
      clickButton('Limpar Toda a Formatação');
      expect(view.state.doc.firstChild!.type.name, 'paragraph');
      style = web.window.getComputedStyle(run());
      expect(style.fontSize, '16px');
      expect(style.fontWeight, '400');
      expect(style.backgroundColor, 'rgb(255, 255, 0)');
      expect(view.state.doc.textContent, 'alfa beta');
      if (region) expect(editor.state.doc, same(body));
    });
  }

  test('desligar negrito herdado muda DOM e permanece desligado no DOCX', () async {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('heading', {'level': 1}, Fragment.from([schema.text('Título herdado')])),
    ])));
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 7)));
    final button = nativeHost.querySelector('button[title="Negrito (Ctrl+B)"]')! as web.HTMLElement;
    expect(button.classList.contains('dq-office-btn-active'), isTrue);
    button.click();
    expect(button.classList.contains('dq-office-btn-active'), isFalse);
    expect(web.window.getComputedStyle(nativeHost.querySelector('.dq-office-run')!).fontWeight, '400');
    final codec = OfficeDocxCodec(schema: schema);
    final saved = await editor.exportDocxAsync();
    final imported = codec.import(saved).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, imported.body), sourceDocxBytes: saved, sourceMap: imported.sourceMap);
    expect(web.window.getComputedStyle(nativeHost.querySelector('.dq-office-run')!).fontWeight, '400');
    final runs = nativeHost.querySelectorAll('.dq-office-run');
    expect(web.window.getComputedStyle(runs.item(runs.length - 1)! as web.Element).fontWeight, '700');
  });

  test('negrito misto usa primeiro trecho e botão só acende na seleção uniforme', () {
    mount(paragraphs: 1);
    for (final firstBold in [false, true]) {
      editor.openDocument(schema.node('doc', null, Fragment.from([
        schema.node('paragraph', null, Fragment.from([
          schema.text('alfa ', firstBold ? [schema.marks['bold']!.create()] : []),
          schema.text('beta', firstBold ? [] : [schema.marks['bold']!.create()]),
        ])),
      ])));
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 10)));
      final button = nativeHost.querySelector('button[title="Negrito (Ctrl+B)"]')! as web.HTMLElement;
      expect(button.classList.contains('dq-office-btn-active'), isFalse);
      editor.view.focus();
      expect(key('b', ctrl: true).defaultPrevented, isTrue);
      final runs = nativeHost.querySelectorAll('.dq-office-run');
      for (var i = 0; i < runs.length; i++) {
        expect(web.window.getComputedStyle(runs.item(i)! as web.Element).fontWeight, firstBold ? '400' : '700');
      }
      expect(button.classList.contains('dq-office-btn-active'), !firstBold);
    }
  });

  test('Shift F3 repete ciclo do Word sem perder seleção nem marcas', () {
    mount(paragraphs: 1);
    for (final example in const [
      ('uma frase de teste', 'Uma Frase De Teste'),
      ('uma frase, outra frase', 'Uma Frase, Outra Frase'),
      ('uma frase. outra frase!', 'Uma frase. Outra frase!'),
      ('uma frase\noutra frase', 'Uma frase\nOutra frase'),
    ]) {
      final original = schema.node('doc', null, Fragment.from([
        for (final text in example.$1.split('\n'))
          schema.node('paragraph', null, Fragment.from([
            schema.text(text, [schema.marks['bold']!.create()]),
          ])),
      ]));
      editor.openDocument(original);
      editor.view.dispatch(editor.state.tr..setSelection(
          TextSelection.create(editor.state.doc, 1, editor.state.doc.content.size - 1)));
      editor.view.focus();
      for (final expected in [example.$2, example.$1.toUpperCase(), example.$1]) {
        expect(key('F3', shift: true).defaultPrevented, isTrue);
        expect(editor.state.doc.textBetween(0, editor.state.doc.content.size,
            blockSeparator: '\n'), expected);
        expect(editor.state.doc.firstChild!.firstChild!.marks.single.type.name, 'bold');
        expect(editor.state.selection.empty, isFalse);
      }
      clickButton('Desfazer (Ctrl+Z)');
      expect(editor.state.doc.textBetween(0, editor.state.doc.content.size,
          blockSeparator: '\n'), example.$1.toUpperCase());
    }
    final font = nativeHost.querySelector('input[aria-label="Fonte"]')! as web.HTMLElement;
    font.focus();
    final before = editor.state.doc.toJSON();
    expect(key('F3', shift: true).defaultPrevented, isFalse);
    expect(editor.state.doc.toJSON(), before);
  });

  test('Shift F3 dentro da caixa edita só a palavra e conserva caret', () {
    mount(paragraphs: 1);
    insertTextBox(editor);
    final view = editor.activeView;
    view.dispatch(view.state.tr..insertText('uma palavra aqui'));
    view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 6)));
    final body = editor.state.doc.toJSON();
    view.focus();
    expect(key('F3', shift: true).defaultPrevented, isTrue);
    expect(view.state.doc.textContent, 'uma Palavra aqui');
    expect(view.state.selection.empty, isTrue);
    expect(view.state.selection.from, 6);
    expect(editor.state.doc.toJSON(), body);
    expect(key('F3', shift: true).defaultPrevented, isTrue);
    expect(view.state.doc.textContent, 'uma PALAVRA aqui');
    expect(view.state.selection.from, 6);
  });

  test('paleta navega por teclado, inclui preto e Escape devolve foco', () {
    mount(paragraphs: 1);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    final dropdown = nativeHost.querySelector('button[title="Opções de Cor do Realce do Texto"]')! as web.HTMLElement;
    dropdown.focus();
    expect(key('ArrowDown').defaultPrevented, isTrue);
    expect(web.document.activeElement!.getAttribute('aria-label'), 'Amarelo');
    expect(key('ArrowRight').defaultPrevented, isTrue);
    expect(web.document.activeElement!.getAttribute('aria-label'), 'Verde brilhante');
    expect(key('Enter').defaultPrevented, isTrue);
    expect(nativeHost.querySelector('.dq-office-palette'), isNull);
    expect(web.window.getComputedStyle(nativeHost.querySelector('.dq-office-run')!).backgroundColor, 'rgb(0, 255, 0)');
    dropdown.click();
    expect(web.document.activeElement!.getAttribute('aria-label'), 'Verde brilhante');
    key('End');
    expect(web.document.activeElement!.getAttribute('aria-label'), 'Preto');
    key(' ');
    expect(web.window.getComputedStyle(nativeHost.querySelector('.dq-office-run')!).backgroundColor, 'rgb(0, 0, 0)');
    dropdown.click();
    key('Home');
    expect(web.document.activeElement!.getAttribute('aria-label'), 'Sem cor');
    key('Enter');
    expect(web.window.getComputedStyle(nativeHost.querySelector('.dq-office-run')!).backgroundColor, 'rgba(0, 0, 0, 0)');
    final before = editor.state.doc.toJSON();
    dropdown.click();
    key('ArrowDown');
    key('Escape');
    expect(nativeHost.querySelector('.dq-office-palette'), isNull);
    expect(web.document.activeElement, dropdown);
    expect(editor.state.doc.toJSON(), before);
  });

  for (final nested in [false, true]) {
    test('content auto-fit remains dynamic and round-trips ${nested ? 'nested' : 'body'} table', () {
      mount(paragraphs: 1);
      PMNode p(String value) => schema.node('paragraph', null, Fragment.from([schema.text(value)]));
      PMNode cell(PMNode value) => schema.node('tableCell', null, Fragment.from([value]));
      final table = schema.node('table', {'colWidths': [3000, 3000]}, Fragment.from([
        schema.node('tableRow', null, Fragment.from([cell(p('A')), cell(p('Texto de exemplo'))]))
      ]));
      final outer = nested ? schema.node('table', {'colWidths': [2000, 7000]}, Fragment.from([
        schema.node('tableRow', null, Fragment.from([cell(p('Fora')), cell(table)]))
      ])) : table;
      editor.openDocument(schema.node('doc', null, Fragment.from([outer, schema.node('paragraph')])));
      int textPosition() {
        var found = 0;
        editor.state.doc.descendants((node, pos, parent, index) {
          if (node.isText && node.text!.startsWith('A')) found = pos;
          return true;
        });
        return found;
      }
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, textPosition())));
      editor.view.focus();
      void layoutTab() {
        final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
        for (var i = 0; i < tabs.length; i++) {
          final tab = tabs.item(i)! as web.HTMLElement;
          if (tab.textContent == 'Tabela Layout') tab.click();
        }
      }
      void fit(String label) {
        layoutTab();
        (nativeHost.querySelector('[title="AutoAjuste"]')! as web.HTMLElement).click();
        final labels = nativeHost.querySelectorAll('.dq-office-menu-label');
        for (var i = 0; i < labels.length; i++) {
          final item = labels.item(i)! as web.HTMLElement;
          if (item.textContent == label) {
            (item.parentElement!.parentElement! as web.HTMLElement).click();
            return;
          }
        }
        fail('Missing menu entry $label');
      }
      double width() {
        final tables = nativeHost.querySelectorAll('[role="table"]');
        return (tables.item(nested ? 1 : 0)! as web.Element).getBoundingClientRect().width;
      }
      final original = editor.state.doc;
      final originalWidth = width();
      fit('AutoAjuste ao Conteúdo');
      final fitted = editor.state.doc;
      final compactWidth = width();
      expect(compactWidth, lessThan(originalWidth));
      editor.view.dispatch(editor.state.tr..insertText(' palavra maior', textPosition() + 1));
      expect(width(), greaterThan(compactWidth));
      key('z', ctrl: true);
      expect(editor.state.doc.eq(fitted), isTrue);
      key('z', ctrl: true);
      expect(editor.state.doc.eq(original), isTrue);
      key('y', ctrl: true);
      key('y', ctrl: true);
      final grown = width();
      final loaded = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      editor.openDocument(PMNode.fromJSON(schema, loaded.snapshot.body));
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, textPosition())));
      editor.view.focus();
      expect(width(), closeTo(grown, 1));
      layoutTab();
      (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
      (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
      expect(OfficeTableMap.at(editor.state.doc, textPosition())!.table.attrs['word']['layout'], 'autofit',
          reason: 'confirming unchanged column width must not turn off content fitting');
      fit('Largura Fixa da Coluna');
      final frozen = width();
      editor.view.dispatch(editor.state.tr..insertText(' muito mais conteúdo', textPosition() + 1));
      expect(width(), closeTo(frozen, 0.1));
      if (nested) expect(editor.state.doc.child(0).attrs['colWidths'], [2000, 7000]);
    });
  }

  for (final nested in [false, true]) {
    test('window auto-fit follows ${nested ? 'parent cell' : 'page'} geometry and survives DOCX', () {
      mount(paragraphs: 1);
      PMNode p(String value) => schema.node('paragraph', null, Fragment.from([schema.text(value)]));
      PMNode cell(PMNode value) => schema.node('tableCell', null, Fragment.from([value]));
      final table = schema.node('table', {'colWidths': [1000, 2000]}, Fragment.from([
        schema.node('tableRow', null, Fragment.from([cell(p('Dentro')), cell(p('Vizinha'))]))
      ]));
      final outer = nested ? schema.node('table', {'colWidths': [2000, 4000]}, Fragment.from([
        schema.node('tableRow', null, Fragment.from([cell(p('Fora')), cell(table)]))
      ])) : table;
      editor.openDocument(schema.node('doc', null, Fragment.from([outer, schema.node('paragraph')])));
      int position() {
        var found = 0;
        editor.state.doc.descendants((node, pos, parent, index) {
          if (node.isText && node.text == 'Dentro') found = pos;
          return true;
        });
        return found;
      }
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, position())));
      editor.view.focus();
      void fit(String label) {
        final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
        for (var i = 0; i < tabs.length; i++) {
          final tab = tabs.item(i)! as web.HTMLElement;
          if (tab.textContent == 'Tabela Layout') tab.click();
        }
        (nativeHost.querySelector('[title="AutoAjuste"]')! as web.HTMLElement).click();
        final labels = nativeHost.querySelectorAll('.dq-office-menu-label');
        for (var i = 0; i < labels.length; i++) {
          final item = labels.item(i)! as web.HTMLElement;
          if (item.textContent == label) {
            (item.parentElement!.parentElement! as web.HTMLElement).click();
            return;
          }
        }
        fail('Missing menu entry $label');
      }
      double width() => (nativeHost.querySelectorAll('[role="table"]').item(nested ? 1 : 0)! as web.Element).getBoundingClientRect().width;
      void resize(bool wide) {
        if (nested) {
          setTableColumnWidth(editor.state, editor.view.dispatch,
              tablePos: 0, columnIndex: 1, widthTwips: wide ? 6000 : 4000);
        } else {
          editor.setPageSetup(editor.pageSetup.copyWith(
              widthTwips: wide ? 16838 : 11906, heightTwips: wide ? 11906 : 16838));
        }
      }
      final original = editor.state.doc;
      fit('AutoAjuste à Janela');
      final compact = width();
      key('z', ctrl: true);
      expect(editor.state.doc.eq(original), isTrue);
      key('y', ctrl: true);
      resize(true);
      final grown = width();
      expect(grown, greaterThan(compact + 50));
      resize(false);
      expect(width(), closeTo(compact, 0.1));
      resize(true);
      final imported = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      editor.openDocument(PMNode.fromJSON(schema, imported.snapshot.body));
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, position())));
      editor.view.focus();
      expect(width(), closeTo(grown, 1));
      fit('Largura Fixa da Coluna');
      final frozen = width();
      if (nested) {
        setTableColumnWidth(editor.state, editor.view.dispatch, tablePos: 0, columnIndex: 1, widthTwips: 6500);
      } else {
        editor.setPageSetup(editor.pageSetup.copyWith(widthTwips: 18000));
      }
      expect(width(), closeTo(frozen, 0.1));
    });
  }

  for (final inHeader in [false, true]) {
    test('table measurements use containing cell in ${inHeader ? 'header' : 'body'}', () {
      mount(paragraphs: 1);
      PMNode p(String text) => schema.node('paragraph', null, Fragment.from([schema.text(text)]));
      PMNode cell(List<PMNode> children) => schema.node('tableCell', null, Fragment.from(children));
      final inner = schema.node('table', {'colWidths': [800, 1600]}, Fragment.from([
        schema.node('tableRow', null, Fragment.from([cell([p('Inner')]), cell([p('Other')])]))
      ]));
      final doc = schema.node('doc', null, Fragment.from([
        schema.node('table', {'colWidths': [3000, 4000]}, Fragment.from([
          schema.node('tableRow', null, Fragment.from([cell([p('Outside')]), cell([inner])]))
        ])), schema.node('paragraph')
      ]));
      final body = editor.state.doc;
      if (inHeader) {
        editor.headerFooter.enter(header: true, pageIndex: 0);
        final view = editor.activeView;
        view.dispatch(view.state.tr..replaceWith(0, view.state.doc.content.size, doc.content));
      } else {
        editor.openDocument(doc);
      }
      final view = editor.activeView;
      var pos = 0;
      var tablePos = 0;
      view.state.doc.descendants((node, at, parent, index) {
        if (node.type.name == 'table' && node.textContent == 'InnerOther') tablePos = at;
        if (node.isText && node.text == 'Inner') pos = at;
        return true;
      });
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, pos)));
      view.focus();
      void clickTitle(String title) => (nativeHost.querySelector('[title="$title"]')! as web.HTMLElement).click();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      final width = nativeHost.querySelector('input[title="Largura da coluna (cm)"]')! as web.HTMLInputElement;
      expect(double.parse(width.value), closeTo(800 / 567, 0.01));
      clickTitle('Propriedades da Tabela');
      expect(double.parse(field('columnWidth').value), closeTo(800 / 567, 0.01));
      key('Escape');
      clickTitle('AutoAjuste');
      final labels = nativeHost.querySelectorAll('.dq-office-menu-label');
      for (var i = 0; i < labels.length; i++) {
        final label = labels.item(i)! as web.HTMLElement;
        if (label.textContent == 'AutoAjuste à Janela') {
          (label.parentElement!.parentElement! as web.HTMLElement).click();
          break;
        }
      }
      List<int> widths() => (view.state.doc.nodeAt(tablePos)!.attrs['colWidths'] as List).cast<int>();
      expect(widths(), [1293, 2587]);
      expect(view.state.doc.child(0).attrs['colWidths'], [3000, 4000]);
      clickTitle('Distribuir colunas uniformemente');
      expect(widths(), [1940, 1940]);
      if (inHeader) expect(editor.state.doc.eq(body), isTrue);
      final saved = view.state.doc;
      final codec = OfficeDocxCodec(schema: schema);
      final loaded = codec.import(editor.exportDocx()).snapshot;
      final savedJson = inHeader ? jsonEncode(loaded.headers) : jsonEncode(loaded.body);
      expect(savedJson, contains('1940'));
      expect(saved.textContent, contains('InnerOther'));
    });
  }


  for (final vertical in [false, true]) {
    test('Split Cells dialog ${vertical ? 'rows' : 'columns'} validates, cancels and preserves DOCX geometry', () async {
      mount(paragraphs: 1);
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final data = web.DataTransfer()..setData('text/html',
          '<table border="1" width="500"><tr><td><p>Primeiro</p><p>Segundo</p><p>Terceiro</p></td><td>Vizinha</td></tr>'
          '<tr><td>Inferior</td><td>Final</td></tr></table>');
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
      editor.openDocument(PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body));
      final original = editor.state.doc;
      var position = 0;
      original.descendants((node, pos, parent, index) {
        if (node.isText && node.text == 'Primeiro') position = pos;
        return true;
      });
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, position)));
      editor.view.focus();
      final splitTabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < splitTabs.length; i++) {
        final tab = splitTabs.item(i)!;
        if (tab.textContent == 'Tabela Layout') (tab as web.HTMLElement).click();
      }
      void open() => (nativeHost.querySelector('[title="Dividir célula"]')! as web.HTMLElement).click();
      open();
      expect(field('splitColumns').value, '2');
      expect(field('splitRows').value, '1');
      expect(field('mergeBeforeSplit').disabled, isTrue);
      expect(web.document.activeElement, field('splitColumns'));
      key('Tab');
      expect(web.document.activeElement, field('splitRows'));
      key('Tab');
      expect(web.document.activeElement!.textContent, 'Cancelar');
      key('Escape');
      expect(nativeHost.querySelector('[role="dialog"]'), isNull);
      expect(editor.state.doc.eq(original), isTrue);
      open();
      field('splitColumns').value = '0';
      key('Enter');
      expect(nativeHost.querySelector('[role="alert"]')!.textContent, contains('entre 1 e 63'));
      expect(editor.state.doc.eq(original), isTrue);
      field('splitColumns').value = vertical ? '1' : '2';
      field('splitRows').value = vertical ? '3' : '1';
      key('Enter');
      expect(nativeHost.querySelector('[role="dialog"]'), isNull);
      final result = editor.state.doc;
      final table = result.child(0);
      expect(table.childCount, vertical ? 4 : 2);
      expect(table.child(0).childCount, vertical ? 2 : 3);
      expect(table.textContent, original.child(0).textContent);
      expect(nativeHost.textContent, contains('Vizinha'));
      key('z', ctrl: true);
      expect(editor.state.doc.eq(original), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(result), isTrue);
      final loaded = PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
      editor.openDocument(loaded);
      expect(loaded.child(0).childCount, vertical ? 4 : 2);
      expect(loaded.child(0).textContent, table.textContent);
      if (vertical) {
        expect(loaded.child(0).child(2).child(1).attrs['word']['vMerge'], 'continue');
      } else {
        expect(loaded.child(0).child(1).child(0).attrs['word']['gridSpan'], 2);
      }
    });
  }


  for (final whole in [false, true]) {
    for (final merge in [false, true]) {
      test('Split multiple cells ${whole ? 'rectangle' : 'row'} merge=$merge matches Word dialog and DOCX', () async {
        mount(paragraphs: 1);
        editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
        editor.view.focus();
        final data = web.DataTransfer()..setData('text/html',
            '<table border="1" width="500"><tr><td>Alfa</td><td>Beta</td></tr>'
            '<tr><td>Gama</td><td>Delta</td></tr></table>');
        web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
            web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
        editor.openDocument(PMNode.fromJSON(schema,
            OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body));
        final original = editor.state.doc;
        var position = 0;
        original.descendants((node, pos, parent, index) {
          if (node.isText && node.text == 'Alfa') position = pos;
          return true;
        });
        editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, position)));
        editor.view.focus();
        if (whole) {
          selectWholeTable(editor.state, editor.view.dispatch);
        } else {
          selectTableRow(editor.state, editor.view.dispatch);
        }
        final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
        for (var i = 0; i < tabs.length; i++) {
          final tab = tabs.item(i)! as web.HTMLElement;
          if (tab.textContent == 'Tabela Layout') tab.click();
        }
        (nativeHost.querySelector('[title="Dividir célula"]')! as web.HTMLElement).click();
        expect(field('splitColumns').value, '4');
        expect(field('splitRows').value, whole ? '2' : '1');
        expect(field('mergeBeforeSplit').checked, isTrue);
        expect(field('mergeBeforeSplit').disabled, isFalse);
        field('splitColumns').value = '6';
        field('splitRows').value = '4';
        field('mergeBeforeSplit').click();
        expect(field('splitColumns').value, '2');
        expect(field('splitRows').value, '1');
        expect(field('splitRows').disabled, whole);
        field('splitColumns').focus();
        key('Tab');
        expect(web.document.activeElement, field(whole ? 'mergeBeforeSplit' : 'splitRows'));
        field('mergeBeforeSplit').click();
        expect(field('splitColumns').value, '4');
        expect(field('splitRows').value, whole ? '2' : '1');
        expect(field('splitRows').disabled, isFalse);
        if (!merge) field('mergeBeforeSplit').click();
        key('Enter');
        expect(nativeHost.querySelector('[role="dialog"]'), isNull);
        final result = editor.state.doc;
        final table = result.child(0);
        expect(table.childCount, 2);
        expect(table.child(0).childCount, 4);
        expect(table.textContent, 'AlfaBetaGamaDelta');
        expect(table.child(0).children.map((cell) => cell.textContent), merge
            ? (whole ? ['Alfa', 'Beta', 'Gama', 'Delta'] : ['Alfa', 'Beta', '', ''])
            : ['Alfa', '', 'Beta', '']);
        expect(table.child(1).textContent, whole && merge ? '' : 'GamaDelta');
        key('z', ctrl: true);
        expect(editor.state.doc.eq(original), isTrue);
        key('y', ctrl: true);
        expect(editor.state.doc.eq(result), isTrue);
        final loaded = PMNode.fromJSON(schema,
            OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
        expect(loaded.child(0).child(0).childCount, 4);
        expect(loaded.child(0).textContent, table.textContent);
      });
    }
  }

  test('Split Cells treats OOXML vertical continuations as one logical selected cell', () {
    mount(paragraphs: 1);
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final data = web.DataTransfer()..setData('text/html',
        '<table><tr><td rowspan="2">Alfa</td><td>Beta</td></tr><tr><td>Delta</td></tr></table>');
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    final map = OfficeTableMap.at(editor.state.doc, 4)!;
    final cells = map.cells.where((cell) => cell.column == 0).map((cell) => cell.pos).toList();
    editor.view.dispatch(editor.state.tr..setSelection(CellSelection.create(
        editor.state.doc, cells.first, cells.last, cells)));
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    (nativeHost.querySelector('[title="Dividir célula"]')! as web.HTMLElement).click();
    expect(field('mergeBeforeSplit').disabled, isTrue);
    expect(field('mergeBeforeSplit').checked, isFalse);
    expect(field('splitColumns').value, '2');
    expect(field('splitRows').value, '1');
  });


  test('HTML row heights survive visible paste, external copy, undo and DOCX', () async {
    mount(paragraphs: 1);
    final original = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    void paste(String html) {
      final data = web.DataTransfer()..setData('text/html', html);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    }
    paste('<table style="width:400px"><tr style="height:100px"><td>Alfa</td><td>Beta</td></tr>'
        '<tr style="height:40pt"><td>Gama</td><td>Delta</td></tr></table>');
    final result = editor.state.doc;
    final rows = nativeHost.querySelectorAll('.dq-office-table-row');
    expect((rows.item(0)! as web.Element).getBoundingClientRect().height, closeTo(100, 1));
    expect((rows.item(1)! as web.Element).getBoundingClientRect().height, closeTo(40 * 4 / 3, 1));
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(result), isTrue);
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final copied = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('copy',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: copied)));
    final external = copied.getData('text/html').replaceFirst(RegExp(r' data-dq-office-slice="[^"]*"'), '');
    expect(external, matches(r'height:75(?:\.0)?pt'));
    expect(external, matches(r'height:40(?:\.0)?pt'));
    paste(external);
    final doc = editor.state.doc;
    expect(doc.child(0).child(0).attrs['word']['heightTwips'], 1500);
    expect(doc.child(0).child(1).attrs['word']['heightTwips'], 800);
    final loaded = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema)
        .import(await editor.exportDocxAsync()).snapshot.body);
    expect(loaded.child(0).child(0).attrs['word']['heightTwips'], 1500);
    expect(loaded.child(0).child(1).attrs['word']['heightTwips'], 800);
    expect(loaded.textContent, result.textContent);
  });

  for (final percent in [false, true]) {
    test('manual column spinner retains Word AutoFit percent=$percent across undo and DOCX', () {
      mount(paragraphs: 1);
      final doc = schema.node('doc', null, Fragment.from([
        schema.node('table', {
          'colWidths': [400, 400, 400],
          'word': {'width': {'type': percent ? 'pct' : 'auto', 'value': percent ? 2500 : 0}},
        }, Fragment.from([
          schema.node('tableRow', null, Fragment.from([
            for (var c = 0; c < 3; c++) schema.node('tableCell', null, Fragment.from([
              schema.node('paragraph', {'style': {'family': 'Arial', 'sizePt': 12}},
                  Fragment.from([schema.text('CABECALHO c$c')])),
            ])),
          ])),
        ])),
      ]));
      editor.openDocument(doc);
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
      editor.view.focus();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      List<int> widths() => officeTableColumnWidths(editor.view.pageGraph, 0, columns: 3);
      final before = widths();
      final spinner = nativeHost.querySelector('input[title="Largura da coluna (cm)"]')! as web.HTMLInputElement;
      spinner.focus();
      spinner.value = '1';
      spinner.dispatchEvent(web.Event('change', web.EventInit(bubbles: true)));
      final after = widths();
      expect(after.first, greaterThan(567));
      expect(after.skip(1), orderedEquals(before.skip(1)));
      expect(editor.state.doc.child(0).attrs['word']['layout'], 'autofit');
      if (percent) expect(editor.state.doc.child(0).attrs['word']['width']['type'], 'pct');
      final edited = editor.state.doc;
      editor.view.focus();
      key('z', ctrl: true);
      expect(editor.state.doc.eq(doc), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(edited), isTrue);
      final imported = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      editor.openDocument(PMNode.fromJSON(schema, imported.snapshot.body));
      for (var c = 0; c < 3; c++) expect(widths()[c], closeTo(after[c], 2));
      expect(editor.state.doc.textContent, doc.textContent);
      expect(editor.state.doc.child(0).attrs['word']['layout'], 'autofit');
    });
  }

  for (final distribute in [false, true]) {
    test('Delta table fixed command persists through DOCX distribute=$distribute', () {
      mount(paragraphs: 1);
      final doc = importQuillDelta([
        for (final width in [160, 40, 100]) {'insert': '\n', 'attributes': {'table-col': {'width': '$width'}}},
        for (var i = 0; i < 3; i++) ...[
          {'insert': ['CABECALHO', 'X', 'Y'][i], 'attributes': {'font': 'Arial', 'size': '12pt'}},
          {'insert': '\n', 'attributes': {'table-cell-block': 'c$i', 'table-cell': {'data-row': 'r0'}}},
        ],
      ], schema).doc;
      expect(doc.child(0).attrs['word'], isNull);
      editor.openDocument(doc);
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
      editor.view.focus();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      if (distribute) {
        (nativeHost.querySelector('[title="Distribuir colunas uniformemente"]')! as web.HTMLElement).click();
      } else {
        (nativeHost.querySelector('[title="AutoAjuste"]')! as web.HTMLElement).click();
        final labels = nativeHost.querySelectorAll('.dq-office-menu-label');
        for (var i = 0; i < labels.length; i++) {
          final label = labels.item(i)! as web.HTMLElement;
          if (label.textContent == 'Largura Fixa da Coluna') {
            (label.parentElement!.parentElement! as web.HTMLElement).click();
            break;
          }
        }
      }
      final expected = officeTableColumnWidths(editor.view.pageGraph, 0, columns: 3);
      expect(editor.state.doc.child(0).attrs['word']['layout'], 'fixed');
      final edited = editor.state.doc;
      editor.view.focus();
      key('z', ctrl: true);
      expect(editor.state.doc.eq(doc), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(edited), isTrue);
      final imported = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
      editor.openDocument(PMNode.fromJSON(schema, imported.snapshot.body));
      expect(editor.state.doc.child(0).attrs['word']['layout'], 'fixed');
      expect(officeTableColumnWidths(editor.view.pageGraph, 0, columns: 3), expected);
      expect(editor.state.doc.textContent, doc.textContent);
    });
  }

  test('Split Delta merged cell preserves grid borders, colors, history and DOCX', () async {
    mount(paragraphs: 1);
    final doc = importQuillDelta([
      for (var i = 0; i < 3; i++) {'insert': '\n', 'attributes': {'table-col': {'width': '100'}}},
      {'insert': 'Mesclada'},
      {'insert': '\n', 'attributes': {'table-cell-block': 'm', 'table-cell': {
        'data-row': 'r0', 'colspan': 2, 'rowspan': 2, 'background': '#FFFF00'}}},
      {'insert': 'A'},
      {'insert': '\n', 'attributes': {'table-cell-block': 'a', 'table-cell': {'data-row': 'r0'}}},
      {'insert': 'B'},
      {'insert': '\n', 'attributes': {'table-cell-block': 'b', 'table-cell': {'data-row': 'r1'}}},
    ], schema).doc;
    editor.openDocument(doc);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    editor.view.focus();
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    (nativeHost.querySelector('[title="Dividir célula"]')! as web.HTMLElement).click();
    field('splitRows').value = '2';
    key('Enter');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
    final result = editor.state.doc;
    expect(result.child(0).child(0).childCount, 3);
    expect(result.child(0).child(1).childCount, 3);
    expect(result.child(0).attrs['colWidths'], [1500, 1500, 1500]);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(result), isTrue);
    final loaded = PMNode.fromJSON(schema,
        OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
    editor.openDocument(loaded);
    expect(loaded.textContent, doc.textContent);
    final table = editor.view.pageGraph.pages.single.fragments.whereType<TableFragment>().single;
    for (final row in table.rows) {
      for (var c = 0; c < row.cells.length; c++) {
        final cell = row.cells[c];
        expect(cell.widthTwips, 1500);
        expect(cell.borders.top!.isVisible, isTrue);
        expect(cell.borders.right!.widthTwips, 15);
        if (c < 2) expect(cell.backgroundColor, '#FFFF00');
      }
    }
  });

  for (final delta in [true, false]) {
    test('Table Properties ${delta ? 'Delta' : 'styled Word'} changes only edited fields', () async {
      mount(paragraphs: 1);
      final deltaDoc = importQuillDelta([
        for (var i = 0; i < 2; i++) {'insert': '\n', 'attributes': {'table-col': {'width': '100'}}},
        for (var r = 0; r < 2; r++)
          for (var c = 0; c < 2; c++) ...[
            {'insert': 'R${r}C$c'},
            {'insert': '\n', 'attributes': {'table-cell-block': 'c$r$c', 'table-cell': {'data-row': 'r$r'}}},
          ],
      ], schema).doc;
      final table = deltaDoc.child(0);
      final wordTable = table.type.create({...table.attrs, 'word': {
        'layout': 'fixed',
        'stylePresentation': {'table': {'cellMargins': {
          'left': {'type': 'dxa', 'value': 160},
          'top': {'type': 'dxa', 'value': 80},
        }}},
      }}, Fragment.from([
        for (var r = 0; r < 2; r++) table.child(r).type.create({
          ...table.child(r).attrs,
          'word': {'heightTwips': 600 + r * 300, 'heightRule': 'atLeast'},
        }, Fragment.from([
          for (var c = 0; c < 2; c++) table.child(r).child(c).type.create({
            ...table.child(r).child(c).attrs,
            'word': {'vAlign': c == 0 ? 'center' : 'bottom', 'margins': {
              'right': {'type': 'dxa', 'value': 200 + c * 50},
            }},
          }, table.child(r).child(c).content),
        ])),
      ]));
      final doc = delta ? deltaDoc : deltaDoc.copy(Fragment.from([wordTable]));
      editor.openDocument(doc);
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
      editor.view.focus();
      selectWholeTable(editor.state, editor.view.dispatch);
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      void open() => (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
      void apply() => (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
      open();
      expect(field('tableMarginLeft').value, delta ? '0.11' : '0.28');
      expect(field('tableMarginTop').value, delta ? '0.11' : '0.14');
      expect(field('tableMarginRight').value, delta ? '0.11' : '0.19',
          reason: 'table default must not display the selected cell override');
      apply();
      expect(editor.state.doc.eq(doc), isTrue, reason: 'unchanged dialog is a no-op');
      open();
      field('tableMarginLeft').value = '0.5';
      apply();
      final result = editor.state.doc;
      expect(result.child(0).attrs['word']['cellMargins']['left']['value'], 284);
      expect(result.child(0).content.eq(doc.child(0).content), isTrue,
          reason: 'table margin cannot rewrite cells, row heights or alignment');
      expect(result.child(0).attrs['colWidths'], doc.child(0).attrs['colWidths']);
      final rendered = editor.view.pageGraph.pages.single.fragments.whereType<TableFragment>().single;
      for (final row in rendered.rows) {
        for (final cell in row.cells) {
          expect(cell.marginLeftTwips, 284);
          expect(cell.marginTopTwips, delta ? 60 : 80);
          if (delta) expect(cell.borders.top!.isVisible, isTrue);
        }
      }
      key('z', ctrl: true);
      expect(editor.state.doc.eq(doc), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(result), isTrue);
      if (delta) {
        final loaded = PMNode.fromJSON(schema,
            OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
        editor.openDocument(loaded);
        final savedTable = editor.view.pageGraph.pages.single.fragments.whereType<TableFragment>().single;
        for (final row in savedTable.rows) {
          for (final cell in row.cells) {
            expect(cell.widthTwips, 1500);
            expect(cell.marginLeftTwips, 284);
            expect(cell.marginTopTwips, 60);
            expect(cell.marginRightTwips, 60);
            expect(cell.borders.top!.widthTwips, 15);
          }
        }
      }
    });
  }

  test('Table Properties alignment disables indent and preserves it through DOCX and undo', () async {
    mount(paragraphs: 1);
    final doc = importQuillDelta([
      for (var i = 0; i < 2; i++) {'insert': '\n', 'attributes': {'table-col': {'width': '100'}}},
      for (var c = 0; c < 2; c++) ...[
        {'insert': 'C$c'},
        {'insert': '\n', 'attributes': {'table-cell-block': 'c$c', 'table-cell': {'data-row': 'r0'}}},
      ],
    ], schema).doc;
    editor.openDocument(doc);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    editor.view.focus();
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    void open() => (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
    void apply() => (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
    open();
    expect(field('tableAlignLeft').checked, isTrue);
    expect(field('tableIndent').disabled, isFalse);
    field('tableIndent').value = '-1';
    apply();
    expect(editor.state.doc.child(0).attrs['word']['indentTwips'], -567);
    final indented = editor.state.doc;
    open();
    field('tableAlignCenter').click();
    expect(field('tableIndent').disabled, isTrue);
    key('Escape');
    expect(editor.state.doc.eq(indented), isTrue);
    for (final side in ['Center', 'Right', 'Left']) {
      final previous = editor.state.doc;
      open();
      field('tableAlign$side').click();
      expect(field('tableIndent').disabled, side != 'Left');
      expect(field('tableIndent').value, '-1');
      apply();
      final graph = editor.view.pageGraph;
      final available = officeTableAvailableWidth(graph, 0)!;
      final expected = side == 'Left' ? -567 :
          side == 'Center' ? (available - 3000) ~/ 2 : available - 3000;
      expect(officeTableFragments(graph, 0).single.rows.first.cells.first.xTwips, expected);
      final current = editor.state.doc;
      key('z', ctrl: true);
      expect(editor.state.doc.eq(previous), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(current), isTrue);
      final imported = PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
      editor.openDocument(imported);
      expect(officeTableFragments(editor.view.pageGraph, 0).single.rows.first.cells.first.xTwips, expected);
      expect(imported.child(0).attrs['word']['indentTwips'], -567);
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
      editor.view.focus();
      final refreshed = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < refreshed.length; i++) {
        final tab = refreshed.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
    }
  });

  test('Table preferred width converts units, validates, cancels and undoes removal', () async {
    mount(paragraphs: 1);
    final doc = importQuillDelta([
      for (var i = 0; i < 2; i++) {'insert': '\n', 'attributes': {'table-col': {'width': '100'}}},
      for (var c = 0; c < 2; c++) ...[
        {'insert': 'C$c'},
        {'insert': '\n', 'attributes': {'table-cell-block': 'c$c', 'table-cell': {'data-row': 'r0'}}},
      ],
    ], schema).doc;
    editor.openDocument(doc);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, 4)));
    editor.view.focus();
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    void open() => (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
    void apply() => (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
    web.HTMLSelectElement unit() => nativeHost.querySelector('[data-field="tableWidthUnit"]')! as web.HTMLSelectElement;
    void changeUnit(String value) {
      unit().value = value;
      unit().dispatchEvent(web.Event('change', web.EventInit(bubbles: true)));
    }
    final original = editor.state.doc;
    final available = officeTableAvailableWidth(editor.view.pageGraph, 0)!;
    open();
    expect(field('tablePreferredWidthEnabled').checked, isFalse);
    expect(field('tablePreferredWidth').disabled, isTrue);
    expect(unit().disabled, isTrue);
    apply();
    expect(editor.state.doc.eq(original), isTrue);
    open();
    field('tablePreferredWidthEnabled').click();
    expect(field('tablePreferredWidth').disabled, isFalse);
    expect(unit().disabled, isFalse);
    field('tablePreferredWidth').value = '10';
    changeUnit('Percentual');
    expect(double.parse(field('tablePreferredWidth').value), closeTo(567000 / available, .01));
    changeUnit('Centímetros');
    expect(double.parse(field('tablePreferredWidth').value), closeTo(10, .01));
    key('Escape');
    expect(editor.state.doc.eq(original), isTrue);
    open();
    field('tablePreferredWidthEnabled').click();
    apply();
    expect(nativeHost.querySelector('.dq-office-dialog-primary'), isNotNull);
    expect(editor.state.doc.eq(original), isTrue);
    changeUnit('Percentual');
    field('tablePreferredWidth').value = '50';
    apply();
    final changed = editor.state.doc;
    expect(changed.child(0).attrs['word']['width'], {'type': 'pct', 'value': 2500});
    final widths = officeTableColumnWidths(editor.view.pageGraph, 0, columns: 2);
    expect(widths.reduce((a, b) => a + b), (available / 2).round());
    open();
    expect(field('tablePreferredWidth').value, '50');
    expect(unit().value, 'Percentual');
    field('tablePreferredWidthEnabled').click();
    expect(field('tablePreferredWidth').disabled, isTrue);
    apply();
    expect(editor.state.doc.child(0).attrs['word']['width']['type'], 'auto');
    expect(officeTableColumnWidths(editor.view.pageGraph, 0, columns: 2), widths);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(changed), isTrue);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('Table and column width preferences stay independent across dialog and DOCX', () async {
    mount(paragraphs: 1);
    final doc = importQuillDelta([
      for (final width in [40, 160, 100]) {'insert': '\n', 'attributes': {'table-col': {'width': '$width'}}},
      for (var c = 0; c < 3; c++) ...[
        {'insert': 'X'},
        {'insert': '\n', 'attributes': {'table-cell-block': 'c$c', 'table-cell': {'data-row': 'r0'}}},
      ],
    ], schema).doc;
    editor.openDocument(doc);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, 4)));
    editor.view.focus();
    void layoutTab() {
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
    }
    void open() => (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
    void apply() => (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
    layoutTab();
    final original = editor.state.doc;
    open();
    field('tablePreferredWidthEnabled').click();
    field('tablePreferredWidth').value = '12';
    field('columnWidth').value = '3';
    apply();
    final changed = editor.state.doc;
    final widths = officeTableColumnWidths(editor.view.pageGraph, 0, columns: 3);
    expect(widths.reduce((a, b) => a + b), 6804);
    expect(widths.first, closeTo(2067, 2));
    open();
    expect(field('tablePreferredWidth').value, '12');
    expect(field('columnWidth').value, '3');
    apply();
    expect(editor.state.doc.eq(changed), isTrue);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    key('y', ctrl: true);
    final imported = PMNode.fromJSON(schema,
        OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
    editor.openDocument(imported);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(imported, 4)));
    editor.view.focus();
    layoutTab();
    open();
    expect(field('tablePreferredWidth').value, '12');
    expect(field('columnWidth').value, '3');
    key('Escape');
    expect(officeTableColumnWidths(editor.view.pageGraph, 0, columns: 3), widths);
  });

  test('Table Properties applies columns before circular navigation', () async {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from([
      schema.node('table', {'colWidths': [2268, 2268, 2268], 'word': {
        'layout': 'fixed', 'width': {'type': 'dxa', 'value': 6804},
      }}, Fragment.from([schema.node('tableRow', null, Fragment.from([
        for (var c = 0; c < 3; c++) schema.node('tableCell', {'word': {
          'width': {'type': 'dxa', 'value': 1500},
        }}, Fragment.from([schema.node('paragraph', null, Fragment.from([schema.text('X')]))])),
      ]))])),
    ]));
    editor.openDocument(doc);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, 4)));
    editor.view.focus();
    void expectColumn(int index) {
      final selection = editor.state.selection;
      expect(selection, isA<CellSelection>());
      final map = OfficeTableMap.at(editor.state.doc, selection.from)!;
      expect((selection as CellSelection).cellPositions,
          [map.cellCovering(0, index)!.pos]);
    }
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    void open() {
      (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
      final tabs = nativeHost.querySelectorAll('.dq-office-dialog-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Coluna') tab.click();
      }
    }
    web.HTMLElement action(String name) => nativeHost.querySelector('[data-field="$name"]')! as web.HTMLElement;
    String current() => nativeHost.querySelector('[data-field="currentColumn"]')!.textContent!;
    void apply() => (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
    final original = editor.state.doc;
    open();
    action('previousColumn').click();
    expect(current(), '3 de 3');
    expect(web.document.activeElement, field('columnWidth'));
    action('nextColumn').click();
    expect(current(), '1 de 3');
    expect(editor.state.doc.eq(original), isTrue);
    field('columnWidth').value = '2';
    action('nextColumn').focus();
    key('Enter');
    final firstApplied = editor.state.doc;
    expect(firstApplied.eq(original), isFalse);
    expect(current(), '2 de 3');
    field('columnWidth').value = '4';
    action('nextColumn').click();
    final secondApplied = editor.state.doc;
    field('columnWidth').value = '3';
    key('Escape');
    expect(editor.state.doc.eq(secondApplied), isTrue);
    expectColumn(2);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(firstApplied), isTrue);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    key('y', ctrl: true);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(secondApplied), isTrue);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    open();
    field('columnWidth').value = '0';
    action('nextColumn').click();
    expect(current(), '1 de 3');
    expect(nativeHost.querySelector('[role="alert"]')!.textContent, contains('coluna 1'));
    expect(editor.state.doc.eq(secondApplied), isTrue);
    field('columnWidth').value = '2';
    action('previousColumn').click();
    field('columnWidth').value = '3';
    apply();
    expectColumn(2);
    final changed = editor.state.doc;
    key('z', ctrl: true);
    expect(editor.state.doc.eq(secondApplied), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(changed), isTrue);
    final loaded = PMNode.fromJSON(schema,
        OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
    expect(loaded.child(0).attrs['word']['width']['value'], 6804);
    for (var c = 0; c < 3; c++) {
      expect(loaded.child(0).child(0).child(c).attrs['word']['width']['value'], [1134, 2268, 1701][c]);
    }
  });

  for (final inHeader in [false, true]) {
    for (final nested in [false, true]) {
      test('Column dialog highlights ${nested ? 'nested' : 'top-level'} selection in ${inHeader ? 'header' : 'body'} without dirtying', () {
        mount(paragraphs: 1);
        PMNode cell(List<PMNode> children) => schema.node('tableCell', null, Fragment.from(children));
        final table = schema.node('table', {'colWidths': [1500, 1500, 1500]}, Fragment.from([
          for (var r = 0; r < 2; r++) schema.node('tableRow', null, Fragment.from([
            for (var c = 0; c < 3; c++) cell([schema.node('paragraph', null, Fragment.from([schema.text('X$r$c')]))]),
          ])),
        ]));
        final doc = schema.node('doc', null, Fragment.from([
          if (nested) schema.node('table', {'colWidths': [7000]}, Fragment.from([
            schema.node('tableRow', null, Fragment.from([cell([table])])),
          ])) else table,
        ]));
        if (inHeader) {
          editor.headerFooter.enter(header: true, pageIndex: 0);
          final view = editor.activeView;
          view.dispatch(view.state.tr..replaceWith(0, view.state.doc.content.size, doc.content));
        } else {
          editor.openDocument(doc);
        }
        final view = editor.activeView;
        final original = view.state.doc;
        final body = editor.state.doc;
        var pos = 0;
        original.descendants((node, at, parent, index) {
          if (node.isText && node.text == 'X00') pos = at;
          return true;
        });
        view.dispatch(view.state.tr..setSelection(TextSelection.create(original, pos)));
        view.focus();
        final depth = history.undoDepth(view.state);
        final dirty = editor.isDirty;
        final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
        for (var i = 0; i < tabs.length; i++) {
          final tab = tabs.item(i)! as web.HTMLElement;
          if (tab.textContent == 'Tabela Layout') tab.click();
        }
        (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
        (nativeHost.querySelector('[data-tab="Coluna"]')! as web.HTMLElement).click();
        (nativeHost.querySelector('[data-field="nextColumn"]')! as web.HTMLElement).click();
        final selection = view.state.selection as CellSelection;
        final map = OfficeTableMap.at(original, pos)!;
        expect(selection.cellPositions, [for (var r = 0; r < 2; r++) map.cellCovering(r, 1)!.pos]);
        final marks = nativeHost.querySelectorAll('.dq-office-cellmark');
        expect(marks.length, 2);
        for (var i = 0; i < 2; i++) {
          final marked = (marks.item(i)! as web.HTMLElement).getBoundingClientRect();
          final cell = nativeHost.querySelector('.dq-office-table-cell[data-doc-from="${selection.cellPositions[i]}"]')! as web.HTMLElement;
          final bounds = cell.getBoundingClientRect();
          expect(marked.left, closeTo(bounds.left, 1));
          expect(marked.top, closeTo(bounds.top, 1));
          expect(marked.width, closeTo(bounds.width, 1));
        }
        expect(web.document.activeElement, field('columnWidth'));
        expect(view.state.doc.eq(original), isTrue);
        expect(editor.isDirty, dirty);
        expect(history.undoDepth(view.state), depth);
        key('Escape');
        expect(view.state.selection, isA<CellSelection>());
        expect((view.state.selection as CellSelection).cellPositions, selection.cellPositions);
        expect(nativeHost.querySelectorAll('.dq-office-cellmark').length, 2);
        expect(history.undoDepth(view.state), depth);
        if (inHeader) expect(editor.state.doc.eq(body), isTrue);
      });
    }
  }

  test('Column percentage unit preserves raw preferences, navigation, cancellation and undo', () {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from([
      schema.node('table', {'colWidths': [1512, 3024, 2268],
        'word': {'layout': 'fixed', 'width': {'type': 'dxa', 'value': 6804}}}, Fragment.from([
        schema.node('tableRow', null, Fragment.from([
          for (final width in [1134, 2268, 1701]) schema.node('tableCell', {
            'word': {'width': {'type': 'dxa', 'value': width}}}, Fragment.from([
            schema.node('paragraph', null, Fragment.from([schema.text('X')]))])),
        ])),
      ])),
    ]));
    editor.openDocument(doc);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, 4)));
    editor.view.focus();
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    void open() {
      (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
      (nativeHost.querySelector('[data-tab="Coluna"]')! as web.HTMLElement).click();
    }
    void apply() => (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
    void next() => (nativeHost.querySelector('[data-field="nextColumn"]')! as web.HTMLElement).click();
    web.HTMLSelectElement unit() => nativeHost.querySelector('[data-field="columnWidthUnit"]')! as web.HTMLSelectElement;
    void changeUnit(String value) {
      unit().value = value;
      unit().dispatchEvent(web.Event('change', web.EventInit(bubbles: true)));
    }
    open();
    expect(field('columnWidth').value, '2');
    changeUnit('Percentual');
    expect(field('columnWidth').value, '16.7');
    field('columnWidth').value = '25';
    next();
    expect(field('columnWidth').value, '44.4');
    next();
    expect(field('columnWidth').value, '33.3');
    next();
    expect(field('columnWidth').value, '25');
    key('Escape');
    expect(editor.state.doc.eq(doc), isFalse);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
    open();
    expect(unit().value, 'Centímetros');
    changeUnit('Percentual');
    field('columnWidth').value = '25';
    next();
    field('columnWidth').value = '50';
    apply();
    final result = editor.state.doc;
    expect(officeTableColumnWidths(editor.view.pageGraph, 0, columns: 3), [1701, 3402, 1701]);
    for (var c = 0; c < 3; c++) {
      expect(result.child(0).child(0).child(c).attrs['word']['width'],
          {'type': 'pct', 'value': [1250, 2500, 1667][c]});
    }
    open();
    expect(unit().value, 'Percentual');
    expect(field('columnWidth').value, '50.0');
    next();
    expect(field('columnWidth').value, '33.3');
    apply();
    expect(editor.state.doc.eq(result), isTrue, reason: 'Rounded display must not rewrite 1667 as 1665');
    open();
    field('columnWidth').value = '0';
    apply();
    expect(nativeHost.querySelector('.dq-office-dialog'), isNotNull);
    expect(editor.state.doc.eq(result), isTrue);
    field('columnWidth').value = '33.3';
    changeUnit('Centímetros');
    expect(double.parse(field('columnWidth').value), closeTo(4, .01));
    key('Escape');
    expect(editor.state.doc.eq(result), isTrue);
    key('z', ctrl: true);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
    key('y', ctrl: true);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(result), isTrue);
  });

  for (final revisited in [false, true]) {
    test('Column preferred width checkbox ${revisited ? 'revisited' : 'direct'} matches Word and cancels cleanly', () {
      mount(paragraphs: 1);
      final doc = schema.node('doc', null, Fragment.from([
        schema.node('table', {'colWidths': [1701, 3402, 1701],
          'word': {'layout': 'fixed', 'width': {'type': 'dxa', 'value': 6804}}}, Fragment.from([
          schema.node('tableRow', null, Fragment.from([
            for (final value in [1250, 2500, 1667]) schema.node('tableCell', {
              'word': {'width': {'type': 'pct', 'value': value}}}, Fragment.from([
              schema.node('paragraph', null, Fragment.from([schema.text('X')]))])),
          ])),
        ])),
      ]));
      editor.openDocument(doc);
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, 4)));
      editor.view.focus();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      void open() {
        (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
        (nativeHost.querySelector('[data-tab="Coluna"]')! as web.HTMLElement).click();
      }
      void apply() => (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
      web.HTMLSelectElement unit() => nativeHost.querySelector('[data-field="columnWidthUnit"]')! as web.HTMLSelectElement;
      open();
      expect(field('columnWidthEnabled').checked, isTrue);
      field('columnWidthEnabled').click();
      expect(field('columnWidth').disabled, isTrue);
      expect(unit().disabled, isTrue);
      key('Escape');
      expect(editor.state.doc.eq(doc), isTrue);
      open();
      field('columnWidthEnabled').click();
      field('columnWidthEnabled').click();
      expect(field('columnWidth').disabled, isFalse);
      expect(unit().disabled, isFalse);
      apply();
      expect(editor.state.doc.eq(doc), isTrue);
      open();
      field('columnWidthEnabled').click();
      if (revisited) {
        (nativeHost.querySelector('[data-field="nextColumn"]')! as web.HTMLElement).click();
        expect(field('columnWidthEnabled').checked, isTrue);
        expect(field('columnWidth').value, '50.0');
        (nativeHost.querySelector('[data-field="previousColumn"]')! as web.HTMLElement).click();
        expect(field('columnWidthEnabled').checked, isTrue);
        expect(field('columnWidth').value, '3');
        expect(unit().value, 'Centímetros');
      }
      apply();
      final changed = editor.state.doc;
      expect(officeTableColumnWidths(editor.view.pageGraph, 0, columns: 3), [1134, 3402, 2268]);
      expect(changed.child(0).child(0).child(0).attrs['word']['width'],
          {'type': 'dxa', 'value': revisited ? 1701 : 1134});
      open();
      expect(field('columnWidthEnabled').checked, isTrue);
      expect(field('columnWidth').value, revisited ? '3' : '2');
      expect(unit().value, 'Centímetros');
      (nativeHost.querySelector('[data-field="nextColumn"]')! as web.HTMLElement).click();
      expect(unit().value, 'Percentual');
      expect(field('columnWidth').value, '50.0');
      (nativeHost.querySelector('[data-field="previousColumn"]')! as web.HTMLElement).click();
      expect(unit().value, 'Centímetros');
      apply();
      expect(editor.state.doc.eq(changed), isTrue);
      key('z', ctrl: true);
      if (revisited) key('z', ctrl: true);
      expect(editor.state.doc.eq(doc), isTrue);
      key('y', ctrl: true);
      if (revisited) key('y', ctrl: true);
      expect(editor.state.doc.eq(changed), isTrue);
    });
  }

  test('HTML minimum row grows with content while Word exact height stays fixed', () {
    mount(paragraphs: 1);
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final data = web.DataTransfer()..setData('text/html',
        '<table><tr style="height:15pt"><td>A<br>B<br>C</td></tr>'
        '<tr style="height:15pt;mso-height-rule:exactly"><td>D<br>E<br>F</td></tr></table>');
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    final rows = nativeHost.querySelectorAll('.dq-office-table-row');
    expect((rows.item(0)! as web.Element).getBoundingClientRect().height, greaterThan(40));
    expect((rows.item(1)! as web.Element).getBoundingClientRect().height, closeTo(20, 1));
    expect(editor.state.doc.child(0).child(0).attrs['word']['heightRule'], 'atLeast');
    expect(editor.state.doc.child(0).child(1).attrs['word']['heightRule'], 'exact');
    expect(editor.state.doc.textContent, contains('F'));
  });

  test('HTML cells follow Word vertical defaults and row overrides on screen', () async {
    mount(paragraphs: 1);
    final original = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    void paste(String html) {
      final data = web.DataTransfer()..setData('text/html', html);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    }
    paste('<table style="width:500px"><tr style="height:80px">'
        '<td>Padrão</td><td style="vertical-align:top">Topo</td>'
        '<td style="vertical-align:bottom">Base</td></tr>'
        '<tr valign="bottom" style="height:80px"><td>Linha base</td>'
        '<td style="vertical-align:middle">Centro explícito</td>'
        '<td style="vertical-align:top">Topo explícito</td></tr></table>');
    final expected = ['center', 'top', 'bottom', 'bottom', 'center', 'top'];
    void verifyPositions() {
      final cells = nativeHost.querySelectorAll('[role="cell"]');
      expect(cells.length, 6);
      for (var i = 0; i < cells.length; i++) {
        final cell = cells.item(i)! as web.Element;
        final bounds = cell.getBoundingClientRect();
        final run = cell.querySelector('.dq-office-run')!.getBoundingClientRect();
        final above = run.top - bounds.top;
        final below = bounds.bottom - run.bottom;
        if (expected[i] == 'center') {
          expect(above, greaterThan(15));
          expect((above - below).abs(), lessThan(8));
        } else if (expected[i] == 'top') {
          expect(below - above, greaterThan(25));
        } else {
          expect(above - below, greaterThan(25));
        }
      }
    }
    verifyPositions();
    final pasted = editor.state.doc;
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(pasted), isTrue);
    verifyPositions();
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final copied = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('copy',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: copied)));
    paste(copied.getData('text/html').replaceFirst(RegExp(r' data-dq-office-slice="[^"]*"'), ''));
    verifyPositions();
    final loaded = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema)
        .import(await editor.exportDocxAsync()).snapshot.body);
    var index = 0;
    loaded.child(0).forEach((row, _, __) => row.forEach((cell, _, __) {
      expect(cell.attrs['word']['vAlign'], expected[index++]);
    }));
    expect(loaded.textContent, pasted.textContent);
  });

  test('cell direction cycles, edits on rotated axes and survives undo and DOCX', () async {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [1800, 1800]}, Fragment.from(schema.node('tableRow',
            {'word': {'heightTwips': 2400}}, Fragment.from([
      for (final text in ['Ab😀cd', 'Outra célula']) schema.node('tableCell', null,
          Fragment.from(schema.node('paragraph', null, Fragment.from(schema.text(text)))))
    ]))))));
    editor.openDocument(doc);
    final map = OfficeTableMap.of(doc, 0);
    editor.view.dispatch(editor.state.tr..setSelection(CellSelection.create(doc,
        map.cells.first.pos, map.cells.last.pos, map.cells.map((c) => c.pos).toList())));
    editor.view.focus();
    final selection = editor.state.selection;
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    for (final direction in ['tbRl', 'btLr', 'lrTb']) {
      final trigger = nativeHost.querySelector('[title="Expandir Alinhamento"]') as web.HTMLElement?;
      if (trigger != null && trigger.getBoundingClientRect().width > 0 &&
          nativeHost.querySelector('.dq-office-ribbon-group-panel') == null) {
        trigger.click();
      }
      final before = editor.state.doc;
      (nativeHost.querySelector('[title="Direção do Texto"]')! as web.HTMLElement).click();
      final after = editor.state.doc;
      expect(editor.state.selection.eq(selection), isTrue);
      final icons = nativeHost.querySelectorAll('.dq-office-cell-align-icon');
      expect(icons.length, 9);
      for (var i = 0; i < icons.length; i++) {
        final line = (icons.item(i)! as web.Element).querySelector('.dq-office-cell-align-lines > span')!;
        final bounds = line.getBoundingClientRect();
        expect(direction == 'lrTb' ? bounds.width > bounds.height : bounds.height > bounds.width, isTrue,
            reason: 'alignment glyph follows the cell direction');
      }
      (double, double) iconCenter(int index) {
        final icon = icons.item(index)! as web.Element;
        final box = icon.getBoundingClientRect();
        final line = icon.querySelector('.dq-office-cell-align-lines > span:nth-child(2)')!.getBoundingClientRect();
        return (line.left + line.width / 2 - box.left, line.top + line.height / 2 - box.top);
      }
      expect(iconCenter(0).$1, lessThan(iconCenter(2).$1), reason: 'top-left remains physically left of top-right');
      expect(iconCenter(0).$2, lessThan(iconCenter(6).$2), reason: 'top-left remains above bottom-left');
      for (final name in ['cell-text-direction', 'cell-margins']) {
        final icon = nativeHost.querySelector('.dq-icon-$name')!;
        final content = web.window.getComputedStyle(icon, '::before').content;
        expect(content, isNot(anyOf('none', 'normal', '""')));
        expect(icon.getBoundingClientRect().width, greaterThan(0));
      }
      for (var i = 0; i < 2; i++) {
        expect(after.child(0).child(0).child(i).attrs['word']['textDirection'], direction);
        final cell = nativeHost.querySelectorAll('[role="cell"]').item(i)! as web.Element;
        final run = cell.querySelector('.dq-office-run')!.getBoundingClientRect();
        expect(direction == 'lrTb' ? run.width > run.height : run.height > run.width, isTrue);
      }
      key('z', ctrl: true);
      expect(editor.state.doc.eq(before), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(after), isTrue);
      if (direction != 'lrTb') {
        final corners = <String, (double, double)>{};
        for (final label in ['Alinhar à Parte Superior Esquerda',
            'Alinhar à Parte Superior Direita', 'Alinhar à Parte Inferior Esquerda',
            'Alinhar à Parte Inferior Direita']) {
          (nativeHost.querySelector('[title="$label"]')! as web.HTMLElement).click();
          final run = nativeHost.querySelector('[role="cell"] .dq-office-run')!.getBoundingClientRect();
          corners[label] = (run.left, run.top);
          expect(nativeHost.querySelector('[title="$label"]')!.getAttribute('aria-pressed'), 'true');
        }
        expect(corners['Alinhar à Parte Superior Esquerda']!.$1,
            lessThan(corners['Alinhar à Parte Superior Direita']!.$1));
        expect(corners['Alinhar à Parte Superior Esquerda']!.$2,
            lessThan(corners['Alinhar à Parte Inferior Esquerda']!.$2));
      }
    }
    (nativeHost.querySelector('[title="Direção do Texto"]')! as web.HTMLElement).click();
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    editor.view.focus();
    key('ArrowDown');
    expect(editor.state.selection.head, 5);
    key('ArrowDown');
    expect(editor.state.selection.head, 6);
    key('ArrowDown', shift: true);
    expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to), '😀');
    web.document.activeElement!.dispatchEvent(web.InputEvent('beforeinput',
        web.InputEventInit(bubbles: true, cancelable: true, inputType: 'insertText', data: 'X')));
    expect(editor.state.doc.child(0).child(0).child(0).textContent, 'AbXcd');
    expect(editor.state.doc.child(0).child(0).child(1).textContent, 'Outra célula');
    (nativeHost.querySelector('[title="Direção do Texto"]')! as web.HTMLElement).click();
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    editor.view.focus();
    key('ArrowUp');
    expect(editor.state.selection.head, 5);
    key('ArrowDown');
    expect(editor.state.selection.head, 4);
    final loaded = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema)
        .import(await editor.exportDocxAsync()).snapshot.body);
    expect(loaded.child(0).child(0).child(0).attrs['word']['textDirection'], 'btLr');
    expect(loaded.textContent, editor.state.doc.textContent);
  });

  test('vertical arrows leave rotated cells for the next row or body', () async {
    mount(paragraphs: 1);
    PMNode paragraph(String text) => schema.node('paragraph', null,
        Fragment.from(schema.text(text)));
    for (final direction in ['tbRl', 'btLr']) {
      final doc = schema.node('doc', null, Fragment.from([
        paragraph('Antes'),
        schema.node('table', {'colWidths': [1800]}, Fragment.from([
          for (final text in ['Primeira', 'Segunda'])
            schema.node('tableRow', {'word': {'heightTwips': 2400}},
                Fragment.from(schema.node('tableCell', {'word': {
                  'textDirection': direction,
                }}, Fragment.from(paragraph(text)))))
        ])),
        paragraph('Depois'),
      ]));
      editor.openDocument(doc);
      final map = OfficeTableMap.of(doc, doc.child(0).nodeSize);
      int edge(OfficeTableCell cell, bool bottom) => cell.pos + 2 +
          ((bottom == (direction == 'tbRl')) ? cell.node.child(0).content.size : 0);
      void caret(int pos) {
        editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, pos)));
        editor.view.focus();
      }
      caret(edge(map.cells.first, true));
      key('ArrowDown');
      expect(editor.state.selection.head, edge(map.cells.last, false));
      caret(edge(map.cells.last, false));
      key('ArrowUp');
      expect(editor.state.selection.head, edge(map.cells.first, true));
      caret(edge(map.cells.first, false));
      key('ArrowUp');
      expect(editor.state.selection.headRes.parent.textContent, 'Antes');
      caret(edge(map.cells.last, true));
      key('ArrowDown', shift: true);
      expect(editor.state.selection.anchor, edge(map.cells.last, true));
      expect(editor.state.selection.headRes.parent.textContent, 'Depois');
      expect(editor.state.doc.eq(doc), isTrue);
    }
  });

  test('down from a terminal rotated table creates an editable body exit', () async {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [1800]}, Fragment.from(schema.node('tableRow', null,
          Fragment.from(schema.node('tableCell', {'word': {'textDirection': 'tbRl'}},
            Fragment.from(schema.node('paragraph', null, Fragment.from(schema.text('Fim')))))))))));
    editor.openDocument(doc);
    final cell = OfficeTableMap.of(doc, 0).cells.single;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, cell.pos + 5)));
    editor.view.focus();
    key('ArrowDown');
    expect(editor.state.doc.childCount, 2);
    expect(editor.state.doc.lastChild!.type.name, 'paragraph');
    expect(editor.state.selection.head, doc.content.size + 1);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
  });

  test('horizontal arrows cross rotated cells and select whole cells with Shift', () async {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [1200, 1200, 1800, 2400], 'word': {'layout': 'fixed'}},
        Fragment.from(schema.node('tableRow', {'word': {'heightTwips': 2400}},
            Fragment.from([
      for (final direction in ['tbRl', 'btLr', 'lrTb'])
        schema.node('tableCell', {'cell': {'colspan': direction == 'tbRl' ? 2 : 1},
          'word': {'textDirection': direction, 'vAlign': 'center'}},
            Fragment.from(schema.node('paragraph', {'align': 'center'},
                Fragment.from(schema.text('ABCDEF'))))),
    ]))))));
    editor.openDocument(doc);
    final map = OfficeTableMap.of(doc, 0);
    final first = map.cells[0].pos + 2;
    final second = map.cells[1].pos + 2;
    final third = map.cells[2].pos + 2;
    for (final zoom in [0.75, 1.25]) {
      editor.setZoom(zoom);
      for (final start in [first, second]) {
        double? x;
        for (final offset in [0, 3, 6]) {
          final point = const OfficeDomPositionMap().domPositionFor(editor.view.host, start + offset)!;
          final rect = adapter.getRangeBounds(point.node, point.offset, point.node, point.offset)!;
          expect(rect['width'] as num, greaterThan(1));
          expect(rect['height'] as num, lessThanOrEqualTo(1));
          final left = (rect['left'] as num).toDouble();
          if (x != null) expect(left, closeTo(x, 1), reason: 'end caret stays in its visual column');
          x = left;
        }
      }
    }
    editor.setZoom(1);
    void caret(int position) {
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, position)));
      editor.view.focus();
    }
    caret(first + 3);
    key('ArrowRight');
    expect(editor.state.selection.head, second);
    caret(second + 3);
    key('ArrowLeft');
    expect(editor.state.selection.head, first + 3);
    caret(first + 3);
    key('ArrowLeft');
    expect(editor.state.selection.head, first + 3, reason: 'no cell to the left');
    key('ArrowRight', shift: true);
    expect(editor.state.selection, isA<CellSelection>());
    final cells = editor.state.selection as CellSelection;
    expect(cells.anchorCellPos, map.cells.first.pos);
    expect(cells.headCellPos, map.cells[1].pos);
    expect(cells.cellPositions, [map.cells.first.pos, map.cells[1].pos]);
    caret(second + 3);
    key('ArrowRight');
    expect(editor.state.selection.head, third);
    expect(editor.state.doc.eq(doc), isTrue);
  });

  test('Shift across rotated cells clears with Delete and removes columns with Backspace', () async {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [1200, 1200, 3000], 'word': {'layout': 'fixed'}},
        Fragment.from(schema.node('tableRow', {'word': {'heightTwips': 2400}},
            Fragment.from([
      for (final item in [('tbRl', 'Primeira'), ('btLr', 'Segunda'), ('lrTb', 'Terceira')])
        schema.node('tableCell', {'word': {'textDirection': item.$1}},
            Fragment.from(schema.node('paragraph', null, Fragment.from(schema.text(item.$2))))),
    ]))))));
    editor.openDocument(doc);
    final map = OfficeTableMap.of(doc, 0);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, map.cells.first.pos + 5)));
    editor.view.focus();
    key('ArrowRight', shift: true);
    expect(editor.state.selection, isA<CellSelection>());
    final selected = editor.state.selection;
    final copied = selectedCellsSlice(editor.state)!;
    expect(copied.content.firstChild!.child(0).childCount, 2);
    expect(copied.content.firstChild!.textContent, 'PrimeiraSegunda');
    expect(key('Delete').defaultPrevented, isTrue);
    final cleared = editor.state.doc;
    expect(cleared.child(0).child(0).childCount, 3);
    expect(cleared.child(0).child(0).child(0).textContent, '');
    expect(cleared.child(0).child(0).child(1).textContent, '');
    expect(cleared.child(0).child(0).child(2).textContent, 'Terceira');
    expect(cleared.child(0).child(0).child(0).attrs, doc.child(0).child(0).child(0).attrs);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
    expect(editor.state.selection.eq(selected), isTrue);
    expect(key('Backspace').defaultPrevented, isTrue);
    final removed = editor.state.doc;
    expect(removed.child(0).child(0).childCount, 1);
    expect(removed.child(0).attrs['colWidths'], [3000]);
    expect(removed.child(0).textContent, 'Terceira');
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(removed), isTrue);
    key('z', ctrl: true);
    for (final type in ['deleteContentForward', 'deleteContentBackward']) {
      web.document.activeElement!.dispatchEvent(web.InputEvent('beforeinput',
          web.InputEventInit(bubbles: true, cancelable: true, inputType: type)));
      expect(editor.state.doc.eq(type == 'deleteContentForward' ? cleared : removed), isTrue);
      key('z', ctrl: true);
      expect(editor.state.doc.eq(doc), isTrue);
    }
  });

  test('Shift extends and contracts forward cell rectangles on the origin cell axes', () {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [1200, 1200, 3000]}, Fragment.from([
      for (var row = 0; row < 2; row++)
        schema.node('tableRow', {'word': {'heightTwips': 2400}}, Fragment.from([
          for (final direction in ['tbRl', 'btLr', 'lrTb'])
            schema.node('tableCell', {'word': {'textDirection': direction}}, Fragment.from(
                schema.node('paragraph', null, Fragment.from(schema.text('Texto $row $direction'))))),
        ])),
    ]))));
    editor.openDocument(doc);
    final map = OfficeTableMap.of(doc, 0);
    void expectCells(int anchor, int head, List<int> indices) {
      final selection = editor.state.selection;
      expect(selection, isA<CellSelection>());
      selection as CellSelection;
      expect(selection.anchorCellPos, map.cells[anchor].pos);
      expect(selection.headCellPos, map.cells[head].pos);
      expect(selection.cellPositions, [for (final i in indices) map.cells[i].pos]);
      expect(editor.state.doc.eq(doc), isTrue, reason: 'extending selection must not change table contents');
    }
    void start(int index) {
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, map.cells[index].pos + 5)));
      editor.view.focus();
      key('ArrowRight', shift: true);
      expectCells(index, index + 1, [index, index + 1]);
    }
    start(0);
    expect(key('ArrowDown', shift: true).defaultPrevented, isTrue);
    expectCells(0, 2, [0, 1, 2]);
    key('ArrowUp', shift: true);
    expectCells(0, 1, [0, 1]);
    key('ArrowUp', shift: true);
    expectCells(0, 0, [0]);
    key('ArrowDown', shift: true);
    expectCells(0, 1, [0, 1]);
    key('ArrowLeft', shift: true);
    expectCells(0, 4, [0, 1, 3, 4]);
    key('ArrowRight', shift: true);
    expectCells(0, 1, [0, 1]);
    start(1);
    key('ArrowDown', shift: true);
    expectCells(1, 1, [1]);
    key('ArrowUp', shift: true);
    expectCells(1, 2, [1, 2]);
    key('ArrowRight', shift: true);
    expectCells(1, 5, [1, 2, 4, 5]);
    key('ArrowLeft', shift: true);
    expectCells(1, 2, [1, 2]);
  });

  test('typing over keyboard-selected cells replaces only the first cell without a text quickbar', () {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [1200, 1200, 3000], 'word': {'layout': 'fixed'}},
        Fragment.from(schema.node('tableRow', {'word': {'heightTwips': 2400}},
            Fragment.from([
      for (final item in [('tbRl', 'Primeira'), ('btLr', 'Segunda'), ('lrTb', 'Terceira')])
        schema.node('tableCell', {'word': {'textDirection': item.$1}}, Fragment.from([
          schema.node('paragraph', null, Fragment.from(schema.text(item.$2))),
          if (item.$1 == 'tbRl') schema.node('paragraph', null,
              Fragment.from(schema.text('Outro parágrafo'))),
        ])),
    ]))))));
    editor.openDocument(doc);
    final map = OfficeTableMap.of(doc, 0);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, map.cells.first.pos + 5)));
    editor.view.focus();
    key('ArrowRight', shift: true);
    web.document.activeElement!.dispatchEvent(web.KeyboardEvent('keyup',
        web.KeyboardEventInit(key: 'ArrowRight', shiftKey: true, bubbles: true)));
    expect(editor.state.selection, isA<CellSelection>());
    expect((editor.state.selection as CellSelection).cellPositions.length, 2);
    expect(nativeHost.querySelector('.dq-office-quickbar'), isNull,
        reason: 'Word does not open the text mini toolbar for keyboard-selected cells');
    final selected = editor.state.selection;
    for (final text in ['Novo', '!']) {
      web.document.activeElement!.dispatchEvent(web.InputEvent('beforeinput',
          web.InputEventInit(bubbles: true, cancelable: true, inputType: 'insertText', data: text)));
    }
    final changed = editor.state.doc;
    final first = changed.child(0).child(0).child(0);
    expect(first.textContent, 'Novo!');
    expect(first.childCount, 1);
    expect(first.attrs, doc.child(0).child(0).child(0).attrs);
    expect(changed.child(0).attrs, doc.child(0).attrs);
    expect(changed.child(0).child(0).childCount, 3);
    for (var i = 1; i < 3; i++) {
      expect(changed.child(0).child(0).child(i).eq(doc.child(0).child(0).child(i)), isTrue);
    }
    expect(editor.state.selection, isA<TextSelection>());
    expect(editor.state.selection.empty, isTrue);
    expect(editor.state.selection.head, map.cells.first.pos + 7);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
    expect(editor.state.selection.eq(selected), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(changed), isTrue);
  });

  test('nine cell positions project both axes and undo together', () async {
    mount(paragraphs: 1);
    final p = schema.node('paragraph', {'style': {'align': 'justify'}},
        Fragment.from(schema.text('Alfa', [schema.mark('bold')])));
    final doc = schema.node('doc', null, Fragment.from(schema.node('table',
        {'colWidths': [3000, 3000], 'word': {'layout': 'fixed'}},
        Fragment.from(schema.node('tableRow', {'word': {'heightTwips': 1800, 'heightRule': 'atLeast'}},
            Fragment.from([for (var i = 0; i < 2; i++) schema.node('tableCell', null, Fragment.from(p))]))))));
    editor.openDocument(doc);
    final map = OfficeTableMap.of(doc, 0);
    editor.view.dispatch(editor.state.tr..setSelection(CellSelection.create(doc,
        map.cells.first.pos, map.cells.last.pos, map.cells.map((c) => c.pos).toList())));
    editor.view.focus();
    final selection = editor.state.selection;
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    final positions = <String, (double, double)>{};
    for (final (vertical, horizontal, label) in [
      ('top', 'left', 'Alinhar à Parte Superior Esquerda'),
      ('top', 'center', 'Alinhar Centralizado à Parte Superior'),
      ('top', 'right', 'Alinhar à Parte Superior Direita'),
      ('center', 'left', 'Alinhar Centralizado à Esquerda'),
      ('center', 'center', 'Alinhar Centralizado'),
      ('center', 'right', 'Alinhar Centralizado à Direita'),
      ('bottom', 'left', 'Alinhar à Parte Inferior Esquerda'),
      ('bottom', 'center', 'Alinhar Centralizado à Parte Inferior'),
      ('bottom', 'right', 'Alinhar à Parte Inferior Direita'),
    ]) {
      final before = editor.state.doc;
      // A preceding ribbon field must not retain keyboard focus after aligning.
      (nativeHost.querySelector('input[title="Altura da linha (cm)"]')! as web.HTMLElement).focus();
      (nativeHost.querySelector('[title="$label"]')! as web.HTMLElement).click();
      final after = editor.state.doc;
      expect(editor.state.selection.eq(selection), isTrue);
      expect(after.textContent, doc.textContent);
      expect(nativeHost.querySelectorAll('.dq-office-cell-align-button[aria-pressed="true"]').length, 1);
      expect(nativeHost.querySelector('[title="$label"]')!.getAttribute('aria-pressed'), 'true');
      final cells = nativeHost.querySelectorAll('[role="cell"]');
      for (var i = 0; i < cells.length; i++) {
        final cell = cells.item(i)! as web.Element;
        final rect = cell.getBoundingClientRect();
        final run = cell.querySelector('.dq-office-run')!.getBoundingClientRect();
        expect(run.left, greaterThanOrEqualTo(rect.left));
        expect(run.right, lessThanOrEqualTo(rect.right + 1));
        expect(run.top, greaterThanOrEqualTo(rect.top));
        expect(run.bottom, lessThanOrEqualTo(rect.bottom + 1));
        if (i == 0) positions['$vertical/$horizontal'] = (run.left, run.top);
      }
      key('z', ctrl: true);
      expect(editor.state.doc.eq(before), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(after), isTrue);
    }
    expect(positions['top/left']!.$1, lessThan(positions['top/center']!.$1));
    expect(positions['top/center']!.$1, lessThan(positions['top/right']!.$1));
    expect(positions['top/left']!.$2, lessThan(positions['center/left']!.$2));
    expect(positions['center/left']!.$2, lessThan(positions['bottom/left']!.$2));
    final loaded = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema)
        .import(await editor.exportDocxAsync()).snapshot.body);
    loaded.descendants((node, pos, parent, index) {
      if (node.type.name == 'tableCell') expect(node.attrs['word']['vAlign'], 'bottom');
      if (node.type.name == 'paragraph') expect(node.attrs['style']['align'], 'right');
      if (node.isText) expect(node.marks.any((m) => m.type.name == 'bold'), isTrue);
      return true;
    });
  });

  for (final useQuickbar in [false, true]) {
    test('table shading keeps rectangle across colors, clearing and undo quickbar=$useQuickbar', () async {
      mount(paragraphs: 1);
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final data = web.DataTransfer()..setData('text/html',
          '<table border="1"><tr><td>Alfa</td><td>Beta</td></tr><tr><td>Gama</td><td>Delta</td></tr></table>');
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
      final cells = <int>[];
      editor.state.doc.descendants((node, pos, parent, index) {
        if (node.type.name == 'tableCell') cells.add(pos);
        return true;
      });
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, cells.first + 2)));
      editor.view.focus();
      (nativeHost.querySelector('[title="Selecionar tabela"]')! as web.HTMLElement).click();
      final original = editor.state.doc;
      final selected = editor.state.selection;
      expect(selected, isA<CellSelection>());
      void choose(String color) {
        final candidates = nativeHost.querySelectorAll('[title="Sombreamento"]');
        (candidates.item(useQuickbar ? candidates.length - 1 : 0)! as web.HTMLElement).click();
        (nativeHost.querySelector('[title="$color"]')! as web.HTMLElement).click();
        expect(editor.state.selection.eq(selected), isTrue);
        expect((editor.state.selection as CellSelection).cellPositions, cells);
      }
      choose('#ffff00');
      final yellow = editor.state.doc;
      choose('#00b0f0');
      final blue = editor.state.doc;
      for (final pos in cells) {
        expect(blue.nodeAt(pos)!.attrs['cell']['background'], '#00b0f0');
      }
      final rendered = nativeHost.querySelectorAll('[role="cell"]');
      for (var i = 0; i < rendered.length; i++) {
        expect(web.window.getComputedStyle(rendered.item(i)! as web.Element).backgroundColor, 'rgb(0, 176, 240)');
      }
      key('z', ctrl: true);
      expect(editor.state.doc.eq(yellow), isTrue);
      expect(editor.state.selection.eq(selected), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(blue), isTrue);
      choose('Sem cor');
      for (final pos in cells) {
        expect(editor.state.doc.nodeAt(pos)!.attrs['cell']['background'], 'transparent');
      }
      key('z', ctrl: true);
      expect(editor.state.doc.eq(blue), isTrue);
      expect(editor.state.selection.eq(selected), isTrue);
      expect(editor.state.doc.textContent, original.textContent);
      // Esc belongs to the active border tool, not selectParentNode. The
      // rectangle must remain the target of the next formatting command.
      (nativeHost.querySelector('[title="Espessura da Caneta"]')! as web.HTMLElement).click();
      (nativeHost.querySelector('[role="menuitem"][aria-label="3 pt"]')! as web.HTMLElement).click();
      key('Escape');
      expect(nativeHost.querySelector('.dq-office-border-painter'), isNull);
      expect(editor.state.selection.eq(selected), isTrue);
      choose('#00b0f0');
      final loaded = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema)
          .import(await editor.exportDocxAsync()).snapshot.body);
      var count = 0;
      loaded.descendants((node, pos, parent, index) {
        if (node.type.name == 'tableCell') {
          expect(node.attrs['word']['shading']['fill'], '00B0F0');
          count++;
        }
        return true;
      });
      expect(count, 4);
    });
  }

  for (final cancel in [false, true]) {
    test('border painter drag shared edges, persistent mode and cancel=$cancel', () async {
      mount(paragraphs: 1);
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final data = web.DataTransfer()..setData('text/html',
          '<table border="1"><tr><td>Alfa</td><td>Beta</td></tr><tr><td>Gama</td><td>Delta</td></tr></table>');
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
      final positions = <int>[];
      editor.state.doc.descendants((node, pos, parent, index) {
        if (node.type.name == 'tableCell') positions.add(pos);
        return true;
      });
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, positions.first + 2)));
      editor.view.focus();
      void click(String selector) => (nativeHost.querySelector(selector)! as web.HTMLElement).click();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Design da Tabela') tab.click();
      }
      final original = editor.state.doc;
      click('[title="Espessura da Caneta"]');
      click('[role="menuitem"][aria-label="3 pt"]');
      expect(nativeHost.querySelector('[title="Pincel de Borda"]')!.getAttribute('aria-pressed'), 'true');
      final first = nativeHost.querySelector('[data-doc-from="${positions.first}"][role="cell"]')!.getBoundingClientRect();
      final last = nativeHost.querySelector('[data-doc-from="${positions[2]}"][role="cell"]')!.getBoundingClientRect();
      void pointer(web.EventTarget target, String type, num y) {
        target.dispatchEvent(web.PointerEvent(type, web.PointerEventInit(
            bubbles: true, cancelable: true, button: 0,
            clientX: first.right.round(), clientY: y.round())));
      }
      pointer(nativeHost.querySelector('.dq-office-border-painter')!, 'pointerdown', first.top + 4);
      expect(nativeHost.querySelectorAll('.dq-office-border-preview').length, greaterThan(0));
      pointer(web.document, 'pointermove', last.bottom - 4);
      expect(editor.state.doc.eq(original), isTrue);
      if (cancel) {
        key('Escape');
        pointer(web.document, 'pointerup', last.bottom - 4);
        expect(editor.state.doc.eq(original), isTrue);
        expect(nativeHost.querySelector('.dq-office-border-painter'), isNull);
        expect(nativeHost.querySelector('.dq-office-border-preview'), isNull);
        click('[title="Pincel de Borda"]');
        pointer(nativeHost.querySelector('.dq-office-border-painter')!, 'pointerdown', first.top + 4);
        pointer(web.document, 'pointercancel', last.bottom - 4);
        expect(editor.state.doc.eq(original), isTrue);
        expect(nativeHost.querySelector('.dq-office-border-preview'), isNull);
        return;
      }
      pointer(web.document, 'pointerup', last.bottom - 4);
      final painted = editor.state.doc;
      expect(painted.eq(original), isFalse);
      expect(painted.textContent, original.textContent);
      for (var i = 0; i < positions.length; i++) {
        final node = painted.nodeAt(positions[i])!;
        final side = i.isEven ? 'right' : 'left';
        expect(node.attrs['word']['borders'][side]['sizeEighths'], 24);
        expect(node.attrs['word']['borders']['top'], (original.nodeAt(positions[i])!.attrs['word']?['borders'] as Map?)?['top']);
      }
      expect(nativeHost.querySelector('.dq-office-border-preview'), isNull);
      expect(nativeHost.querySelector('[title="Pincel de Borda"]')!.getAttribute('aria-pressed'), 'true');
      key('Escape');
      expect(nativeHost.querySelector('.dq-office-border-painter'), isNull);
      key('z', ctrl: true);
      expect(editor.state.doc.eq(original), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(painted), isTrue);
      final loaded = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema)
          .import(await editor.exportDocxAsync()).snapshot.body);
      final borders = <dynamic>[];
      loaded.descendants((node, pos, parent, index) {
        if (node.type.name == 'tableCell') borders.add(node.attrs['word']['borders']);
        return true;
      });
      for (var i = 0; i < borders.length; i++) {
        expect(borders[i][i.isEven ? 'right' : 'left']['sizeEighths'], 24);
      }
    });
  }

  for (final (label, style) in [('Simples', 'solid'), ('Pontilhado', 'dotted'),
      ('Tracejado (intervalo grande)', 'dashed'), ('Duplo', 'double')]) {
    test('table border pen $label keeps rectangle and persists through undo and DOCX', () async {
      mount(paragraphs: 1);
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final data = web.DataTransfer()..setData('text/html',
          '<table border="1"><tr><td>Alfa</td><td>Beta</td></tr><tr><td>Gama</td><td>Delta</td></tr></table>');
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
      final cells = <int>[];
      editor.state.doc.descendants((node, pos, parent, index) {
        if (node.type.name == 'tableCell') cells.add(pos);
        return true;
      });
      editor.view.dispatch(editor.state.tr..setSelection(CellSelection.create(
          editor.state.doc, cells.first, cells.last, cells)));
      editor.view.focus();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Design da Tabela') tab.click();
      }
      final original = editor.state.doc;
      void click(String selector) => (nativeHost.querySelector(selector)! as web.HTMLElement).click();
      void choose(String title, String label) {
        click('[title="$title"]');
        click('[role="menuitem"][aria-label="$label"]');
      }
      choose('Estilo de Caneta', label);
      choose('Espessura da Caneta', '3 pt');
      choose('Cor da Caneta', '#C00000');
      expect(editor.state.doc.eq(original), isTrue);
      click('[title="Todas as bordas"]');
      final result = editor.state.doc;
      expect(editor.state.selection, isA<CellSelection>());
      expect((editor.state.selection as CellSelection).cellPositions.length, 4);
      final rendered = nativeHost.querySelector('[role="cell"]')!;
      var css = web.window.getComputedStyle(rendered.querySelector('.dq-office-cell-borders')!);
      expect(css.borderTopStyle, style);
      expect(css.borderTopWidth, style == 'double' ? '12px' : '4px');
      expect(css.borderTopColor, 'rgb(192, 0, 0)');
      final cellRect = rendered.getBoundingClientRect();
      final runRect = rendered.querySelector('.dq-office-run')!.getBoundingClientRect();
      final halfBorder = style == 'double' ? 6 : 2;
      expect(runRect.left, greaterThanOrEqualTo(cellRect.left + halfBorder - 0.1));
      expect(runRect.right, lessThanOrEqualTo(cellRect.right - halfBorder + 0.1));

      key('z', ctrl: true);
      expect(editor.state.doc.eq(original), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(result), isTrue);
      click('[title="Sem bordas"]');
      final cleared = editor.state.doc;
      cleared.descendants((node, pos, parent, index) {
        if (node.type.name == 'tableCell') expect(node.attrs['word']['borders']['top']['val'], 'nil');
        return true;
      });
      key('z', ctrl: true);
      expect(editor.state.doc.eq(result), isTrue);
      final loaded = PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
      loaded.descendants((node, pos, parent, index) {
        if (node.type.name == 'tableCell') {
          final border = node.attrs['word']['borders']['top'];
          expect(border['sizeEighths'], 24);
          expect(border['color'], 'C00000');
          expect(border['val'], style == 'solid' ? 'single' : style);
        }
        return true;
      });
      // Tool settings survive undo/redo and changing the ribbon tab.
      click('[title="Espessura da Caneta"]');
      expect(nativeHost.querySelector('[role="menuitem"][aria-label="3 pt"]')!.classList.contains('dq-office-menu-item-checked'), isTrue);
      key('Escape');
    });
  }

  for (final mode in ['textTabs', 'textParagraphs', 'textCommas', 'textOther']) {
    test('Convert Text to Table dialog $mode keeps styles, undo, widths and DOCX', () async {
      mount(paragraphs: 1);
      final delimiter = mode == 'textCommas' ? ';' : mode == 'textOther' ? '|' : '\t';
      final original = schema.node('doc', null, Fragment.from([
        schema.node('paragraph', null, Fragment.from(schema.text('Alfa${delimiter}Beta', [schema.mark('bold')]))),
        schema.node('paragraph', null, Fragment.from(schema.text('Gama${delimiter}Delta'))),
      ]));
      editor.openDocument(original);
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      void open() {
        final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
        for (var i = 0; i < tabs.length; i++) {
          final tab = tabs.item(i)! as web.HTMLElement;
          if (tab.textContent == 'Inserir') tab.click();
        }
        (nativeHost.querySelector('[title="Tabela"]')! as web.HTMLElement).click();
        (nativeHost.querySelector('[title="Converter texto em tabela"]')! as web.HTMLElement).click();
      }
      open();
      expect(field('textRows').disabled, isTrue);
      key('Escape');
      expect(editor.state.doc.eq(original), isTrue);
      open();
      if (mode == 'textOther') {
        input(field('textOtherCharacter'), '||');
        key('Enter');
        expect(nativeHost.querySelector('[role="alert"]')!.textContent, contains('único caractere'));
        input(field('textOtherCharacter'), '|');
      } else {
        field(mode).click();
      }
      field('textColumns').value = '3';
      field('textColumns').dispatchEvent(web.Event('input', web.EventInit(bubbles: true)));
      expect(field('textRows').value, mode == 'textParagraphs' ? '1' : '2');
      final fit = mode == 'textOther' ? 'textContent' : mode == 'textCommas' ? 'textWindow' : 'textFixed';
      field(fit).click();
      expect(field('textColumnWidth').disabled, fit != 'textFixed');
      if (fit == 'textFixed') input(field('textColumnWidth'), '2,5');
      key('Enter');
      expect(nativeHost.querySelector('[role="dialog"]'), isNull);
      final result = editor.state.doc;
      final table = result.firstChild!;
      expect(table.type.name, 'table');
      expect(table.childCount, mode == 'textParagraphs' ? 1 : 2);
      expect(table.child(0).childCount, 3);
      expect(table.child(0).child(0).textContent, mode == 'textParagraphs' ? 'Alfa\tBeta' : 'Alfa');
      expect(table.child(0).child(0).firstChild!.firstChild!.marks.any((m) => m.type.name == 'bold'), isTrue);
      expect(editor.state.selection, isA<CellSelection>());
      key('z', ctrl: true);
      expect(editor.state.doc.eq(original), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(result), isTrue);
      final loaded = PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body).firstChild!;
      expect(loaded.textContent, table.textContent);
      expect(loaded.childCount, table.childCount);
      final word = loaded.attrs['word'] as Map;
      expect((word['width'] as Map)['type'], fit == 'textContent' ? 'auto' : fit == 'textWindow' ? 'pct' : 'dxa');
      if (fit == 'textFixed') expect((word['width'] as Map)['value'], 4251);
    });
  }

  for (final mode in ['convertTabs', 'convertParagraphs', 'convertCommas', 'convertOther']) {
    test('Convert Table to Text dialog $mode preserves marks, selection and DOCX', () async {
      mount(paragraphs: 1);
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final data = web.DataTransfer()..setData('text/html',
          '<table border="1"><tr><td><p><b>Alfa</b></p><p>Segundo</p></td><td>Beta</td></tr>'
          '<tr><td>Gama</td><td>Delta</td></tr></table>');
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
      editor.openDocument(PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body));
      final original = editor.state.doc;
      var position = 0;
      original.descendants((node, pos, parent, index) {
        if (node.isText && node.text == 'Alfa') position = pos;
        return true;
      });
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, position)));
      editor.view.focus();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      void open() => (nativeHost.querySelector('[title="Converter tabela em texto"]')! as web.HTMLElement).click();
      open();
      expect(field('convertTabs').checked, isTrue);
      expect(field('convertNested').disabled, isTrue);
      key('Escape');
      expect(editor.state.doc.eq(original), isTrue);
      open();
      if (mode == 'convertOther') {
        input(field('convertOtherText'), '##');
        expect(field('convertOther').checked, isTrue);
        key('Enter');
        expect(nativeHost.querySelector('[role="alert"]')!.textContent, contains('único caractere'));
        input(field('convertOtherText'), '|');
      } else {
        field(mode).click();
      }
      key('Enter');
      expect(nativeHost.querySelector('[role="dialog"]'), isNull);
      expect(nativeHost.querySelector('[role="table"]'), isNull);
      final result = editor.state.doc;
      String plain(PMNode node) => node.textBetween(0, node.content.size,
          blockSeparator: '\n', leafText: (node) => node.type.name == 'tab' ? '\t' : '');
      final separator = switch (mode) {
        'convertParagraphs' => '\n', 'convertCommas' => '; ', 'convertOther' => '|', _ => '\t',
      };
      expect(plain(result).trim(), 'Alfa\nSegundo${separator}Beta\nGama${separator}Delta');
      expect(result.child(0).child(0).marks.any((mark) => mark.type.name == 'bold'), isTrue);
      expect(editor.state.selection.empty, isFalse);
      key('z', ctrl: true);
      expect(editor.state.doc.eq(original), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(result), isTrue);
      final loaded = PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
      expect(plain(loaded).trim(), plain(result).trim());
      expect(loaded.child(0).child(0).marks.any((mark) => mark.type.name == 'bold'), isTrue);
    });
  }


  for (final nested in [false, true]) {
    test('unsized HTML ${nested ? 'nested' : 'body'} table fits content dynamically and through DOCX', () async {
      mount(paragraphs: 1);
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final inner = '<table border="1"><tr><td>A</td><td>Beta</td></tr>'
          '<tr><td>Gama</td><td>Delta</td></tr></table>';
      final data = web.DataTransfer()..setData('text/html', nested
          ? '<table width="600"><tr><td>$inner</td><td>Vizinha</td></tr></table>' : inner);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
      int position() {
        var result = 0;
        editor.state.doc.descendants((node, pos, parent, index) {
          if (node.isText && node.text!.startsWith('A')) result = pos;
          return true;
        });
        return result;
      }
      double width() => (nativeHost.querySelectorAll('[role="table"]').item(nested ? 1 : 0)! as web.Element)
          .getBoundingClientRect().width;
      final compact = width();
      expect(compact, lessThan(180));
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, position() + 1)));
      editor.view.focus();
      editor.view.dispatch(editor.state.tr..insertText(' texto mais comprido'));
      final grown = width();
      expect(grown, greaterThan(compact + 40));
      key('z', ctrl: true);
      expect(width(), closeTo(compact, 0.1));
      key('y', ctrl: true);
      final loaded = PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
      editor.openDocument(loaded);
      expect(width(), closeTo(grown, 1));
      expect(OfficeTableMap.at(editor.state.doc, position())!.table.attrs['word']['width']['type'], 'auto');
    });
  }

  test('nested tables render, navigate and retain content in DOCX', () {
    mount(paragraphs: 1);
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final data = web.DataTransfer()..setData('text/html',
        '<table><tr><td><p>Antes</p><table><tr><td>Um</td><td>Dois</td></tr>'
        '<tr><td>Três</td><td>Quatro</td></tr></table><p>Depois</p></td>'
        '<td>Vizinha</td></tr></table>');
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    expect(nativeHost.querySelectorAll('[role="table"]').length, 2);
    expect(nativeHost.querySelectorAll('[role="cell"]').length, 6);
    var position = 0;
    editor.state.doc.descendants((node, pos, parent, index) {
      if (node.isText && node.text == 'Um') position = pos;
      return true;
    });
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, position)));
    editor.view.focus();
    expect(nativeHost.querySelectorAll('.dq-office-colmark').length, 2);
    expect(nativeHost.querySelectorAll('.dq-office-rowmark').length, 2);
    expect(officeWordStatistics(editor).lines, 7);
    editor.view.dispatch(editor.state.tr..insertText('Novo '));
    expect(nativeHost.textContent, contains('Novo Um'));
    key('Tab');
    expect(editor.state.selection.fromRes.parent.textContent, 'Dois');
    selectTableRow(editor.state, editor.view.dispatch);
    expect(officeWordStatistics(editor).words, 3);
    expect(officeWordStatistics(editor).lines, 2);
    final loaded = PMNode.fromJSON(schema,
        OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body);
    editor.openDocument(loaded);
    expect(nativeHost.querySelectorAll('[role="table"]').length, 2);
    expect(nativeHost.textContent, contains('Novo Um'));
    expect(nativeHost.textContent, contains('Vizinha'));
  });

  for (final nested in [false, true]) {
    test('Split Table ribbon separates ${nested ? 'nested' : 'body'} table, restores focus and round-trips DOCX', () {
      mount(paragraphs: 1);
      final html = '<table width="400"><tr><td>Alfa</td><td>Beta</td></tr>'
          '<tr><td style="background-color: yellow"><b>Gama</b></td><td>Delta</td></tr>'
          '<tr><td>Epsilon</td><td>Zeta</td></tr></table>';
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final data = web.DataTransfer()..setData('text/html', nested
          ? '<table width="600"><tr><td>$html</td><td>Vizinha</td></tr></table>' : html);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
      // Exercise imported row/cell provenance, not just fresh model nodes.
      editor.openDocument(PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body));
      final original = editor.state.doc;
      var position = 0;
      original.descendants((node, pos, parent, index) {
        if (node.isText && node.text == 'Gama') position = pos;
        return true;
      });
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, position)));
      editor.view.focus();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      (nativeHost.querySelector('[title="Dividir tabela"]')! as web.HTMLElement).click();
      final split = editor.state.doc;
      expect(nativeHost.querySelectorAll('[role="table"]').length, nested ? 3 : 2);
      expect(split.textContent, original.textContent);
      expect(editor.state.selection.fromRes.parent.type.name, 'paragraph');
      expect(editor.state.selection.fromRes.parent.textContent, '');
      web.document.activeElement!.dispatchEvent(web.InputEvent('beforeinput',
          web.InputEventInit(bubbles: true, cancelable: true, inputType: 'insertText', data: 'Separador')));
      expect(editor.state.selection.fromRes.parent.textContent, 'Separador');
      expect(nativeHost.textContent, contains('Separador'));
      key('z', ctrl: true);
      expect(editor.state.doc.textContent, split.textContent);
      expect(editor.state.doc.eq(split), isTrue);
      key('z', ctrl: true);
      expect(editor.state.doc.eq(original), isTrue);
      key('y', ctrl: true);
      expect(editor.state.doc.eq(split), isTrue);
      final loaded = PMNode.fromJSON(schema,
          OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body);
      editor.openDocument(loaded);
      expect(nativeHost.querySelectorAll('[role="table"]').length, nested ? 3 : 2);
      expect(editor.state.doc.textContent, original.textContent);
      final container = nested ? loaded.child(0).child(0).child(0) : loaded;
      final upper = container.child(0), lower = container.child(2);
      expect(upper.childCount, 1);
      expect(lower.childCount, 2);
      expect(lower.child(0).textContent, 'GamaDelta');
      expect(lower.attrs['colWidths'], upper.attrs['colWidths']);
      expect(lower.child(0).child(0).child(0).child(0).marks.any((m) => m.type.name == 'bold'), isTrue);
      expect((lower.child(0).child(0).attrs['cell'] as Map)['background'].toString().toLowerCase(), '#ffff00');
    });
  }

  for (final nested in [false, true]) {
    test('HTML ${nested ? 'nested' : 'body'} cell shading and combined merges survive DOCX and editing', () async {
      mount(paragraphs: 1);
      final table = '<table width="450"><tr>'
          '<td colspan="2" rowspan="2" style="background-color: yellow; vertical-align: bottom">Mesclada</td>'
          '<td style="background-color: rgb(20,100,200); vertical-align: middle">Azul</td></tr>'
          '<tr><td style="background-color:#00ff00; vertical-align:top">Verde</td></tr></table>';
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final data = web.DataTransfer()..setData('text/html', nested
          ? '<table width="600"><tr><td>$table</td><td>Vizinha</td></tr></table>' : table);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste', web.ClipboardEventInit(
          bubbles: true, cancelable: true, clipboardData: data)));
      web.Element cell(String text) {
        final nodes = nativeHost.querySelectorAll('[role="cell"]');
        return [for (var i = 0; i < nodes.length; i++) nodes.item(i)! as web.Element]
            .singleWhere((n) => n.textContent == text);
      }
      List<double> check() {
        final a = cell('Mesclada'), b = cell('Azul'), c = cell('Verde');
        expect(web.window.getComputedStyle(a).backgroundColor, 'rgb(255, 255, 0)');
        expect(web.window.getComputedStyle(b).backgroundColor, 'rgb(20, 100, 200)');
        expect(web.window.getComputedStyle(c).backgroundColor, 'rgb(0, 255, 0)');
        final ar = a.getBoundingClientRect(), br = b.getBoundingClientRect(), cr = c.getBoundingClientRect();
        expect(ar.height, closeTo(br.height + cr.height, 1));
        expect(ar.width, closeTo(br.width * 2, 1));
        expect(br.left, closeTo(cr.left, 1));
        return [ar.width, ar.height, br.width, br.height, cr.width, cr.height];
      }
      final before = check();
      final saved = editor.exportDocx();
      editor.openDocument(PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema).import(saved).snapshot.body));
      final after = check();
      for (var i = 0; i < before.length; i++) expect(after[i], closeTo(before[i], 1));
      var position = 0;
      editor.state.doc.descendants((node, pos, parent, index) {
        if (node.isText && node.text == 'Azul') position = pos;
        return true;
      });
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, position)));
      editor.view.focus();
      web.document.activeElement!.dispatchEvent(web.InputEvent('beforeinput', web.InputEventInit(
          bubbles: true, cancelable: true, inputType: 'insertText', data: 'Novo ')));
      expect(cell('Novo Azul'), isNotNull);
      key('z', ctrl: true);
      check();
      final again = await editor.exportDocxAsync();
      editor.openDocument(PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema).import(again).snapshot.body));
      check();
    });
  }

  for (final singleRow in [false, true]) {
    test('long nested ${singleRow ? 'row' : 'table'} paginates and remains editable after DOCX', () {
      mount(paragraphs: 1);
      final inner = singleRow
          ? '<tr><td>${[for (var i = 1; i <= 65; i++) '<p>Linha interna $i</p>'].join()}</td></tr>'
          : [for (var i = 1; i <= 65; i++) '<tr><td>Linha interna $i</td><td>Valor $i</td></tr>'].join();
      final html = '<table width="500"><tr><td width="350"><p>Antes</p><table width="330">$inner</table><p>Depois</p></td><td width="150">Vizinha</td></tr></table>';
      editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
      editor.view.focus();
      final data = web.DataTransfer()..setData('text/html', html);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste', web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
      void checkProjection() {
        expect(editor.view.pageGraph.pages.length, greaterThan(1));
        final blocks = nativeHost.querySelectorAll('.dq-office-block');
        final texts = [for (var i = 0; i < blocks.length; i++) blocks.item(i)!.textContent];
        for (var i = 1; i <= 65; i++) {
          expect(texts.where((t) => t == 'Linha interna $i'), hasLength(1));
        }
        for (final value in ['Antes', 'Depois', 'Vizinha']) {
          expect(texts.where((t) => t == value), hasLength(1));
        }
        final tables = nativeHost.querySelectorAll('[role="table"]');
        for (var i = 0; i < tables.length; i++) {
          final table = tables.item(i)! as web.Element;
          final page = table.closest('.dq-office-page')!;
          expect(table.getBoundingClientRect().bottom, lessThanOrEqualTo(page.getBoundingClientRect().bottom + 1));
        }
      }
      checkProjection();
      var position = 0;
      editor.state.doc.descendants((node, pos, parent, index) {
        if (node.isText && node.text == 'Linha interna 55') position = pos;
        return true;
      });
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, position)));
      editor.view.focus();
      expect(editor.view.pageGraph.positionMap.pageOf(position), greaterThan(0));
      web.document.activeElement!.dispatchEvent(web.InputEvent('beforeinput', web.InputEventInit(
          bubbles: true, cancelable: true, inputType: 'insertText', data: 'Editado ')));
      expect(nativeHost.textContent, contains('Editado Linha interna 55'));
      key('z', ctrl: true);
      checkProjection();
      final reopened = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body);
      editor.openDocument(reopened);
      checkProjection();
    });
  }

  test('table paste clips excess rows and repeats non-divisible sources', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('table', null, Fragment.from([
        for (final texts in [['Alfa', 'Beta'], ['Gama', 'Delta'], ['Fim', 'Vizinho']])
          schema.node('tableRow', null, Fragment.from([
            for (final text in texts) schema.node('tableCell', null, Fragment.from([
              schema.node('paragraph', null, Fragment.from([schema.text(text)]))
            ]))
          ]))
      ])), schema.node('paragraph')
    ])));
    final original = editor.state.doc;
    final map = OfficeTableMap.of(original, 0);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, 4)));
    editor.view.focus();
    selectTableColumn(editor.state, editor.view.dispatch);
    void paste(String value, {bool html = false}) {
      final data = web.DataTransfer()..setData(html ? 'text/html' : 'text/plain', value);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    }
    paste('<table><tr><td>Um</td></tr><tr><td>Dois</td></tr></table>', html: true);
    expect(editor.state.doc.child(0).textContent, 'UmBetaDoisDeltaUmVizinho');
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    selectCellRange(editor.state, editor.view.dispatch,
        map.cellCovering(0, 0)!.pos + 2, map.cellCovering(1, 0)!.pos + 2);
    paste('Um\r\nDois\r\n');
    expect(editor.state.doc.child(0).textContent, 'UmBetaDoisDeltaFimVizinho');
    expect(nativeHost.querySelectorAll('[role="cell"]').length, 6);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    paste('<table><tr><td>Um</td></tr><tr><td>Dois</td></tr><tr><td>Três</td></tr></table>', html: true);
    expect(editor.state.doc.child(0).textContent, 'UmBetaDoisDeltaFimVizinho');
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.child(0).textContent, 'UmBetaDoisDeltaFimVizinho');
  });

  test('paste text and smaller tables fill selected cells without erasing neighbors', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('table', null, Fragment.from([
        for (final texts in [['Alfa', 'Beta'], ['Gama', 'Delta']])
          schema.node('tableRow', null, Fragment.from([
            for (final text in texts) schema.node('tableCell', null, Fragment.from([
              schema.node('paragraph', null, Fragment.from([schema.text(text)]))
            ]))
          ]))
      ])), schema.node('paragraph')
    ])));
    final original = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, 4)));
    editor.view.focus();
    selectTableColumn(editor.state, editor.view.dispatch);
    void paste(String value, {bool html = false}) {
      final data = web.DataTransfer()..setData(html ? 'text/html' : 'text/plain', value);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    }
    paste('Comum');
    expect(editor.state.doc.child(0).textContent, 'ComumBetaComumDelta');
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    paste('Um\nDois');
    expect(editor.state.doc.child(0).textContent, 'UmBetaDoisDelta');
    key('z', ctrl: true);
    paste('<table><tr><td><b>Único</b></td></tr></table>', html: true);
    expect(editor.state.doc.child(0).textContent, 'ÚnicoBetaÚnicoDelta');
    expect(editor.state.doc.child(0).child(1).child(0).child(0).child(0).marks
        .any((mark) => mark.type.name == 'bold'), isTrue);
    key('z', ctrl: true);
    selectWholeTable(editor.state, editor.view.dispatch);
    paste('A\tB\nC\tD');
    expect(editor.state.doc.child(0).textContent, 'ABCD');
    expect(nativeHost.querySelectorAll('[role="table"]').length, 1);
    expect(nativeHost.querySelectorAll('[role="cell"]').length, 4);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.child(0).textContent, 'ABCD');
  });

  test('paste fills selected column and inserts complete rows like Word', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('table', null, Fragment.from([
        for (final texts in [['Alfa', 'Beta'], ['Gama', 'Delta']])
          schema.node('tableRow', null, Fragment.from([
            for (final text in texts) schema.node('tableCell', null, Fragment.from([
              schema.node('paragraph', null, Fragment.from([schema.text(text)]))
            ]))
          ]))
      ])), schema.node('paragraph')
    ])));
    final original = editor.state.doc;
    void paste(String html) {
      final data = web.DataTransfer()..setData('text/html', html);
      web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
          web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    }
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, 4)));
    editor.view.focus();
    selectTableColumn(editor.state, editor.view.dispatch);
    paste('<table><tr><td><b>Um</b></td></tr><tr><td>Dois</td></tr></table>');
    final result = editor.state.doc;
    expect(result.child(0).textContent, 'UmBetaDoisDelta');
    expect(result.child(0).childCount, 2);
    expect(result.child(0).child(0).child(0).child(0).child(0).marks
        .any((mark) => mark.type.name == 'bold'), isTrue);
    expect(nativeHost.querySelectorAll('[role="table"]').length, 1);
    expect(nativeHost.querySelectorAll('[role="cell"]').length, 4);
    expect(nativeHost.textContent, contains('Dois'));
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    expect(editor.state.selection, isA<CellSelection>());
    key('y', ctrl: true);
    expect(editor.state.doc.eq(result), isTrue);
    expect(editor.state.selection, isA<CellSelection>());
    selectTableRow(editor.state, editor.view.dispatch);
    paste('<table><tr><td>Novo</td><td>Par</td></tr></table>');
    expect(editor.state.doc.child(0).childCount, 3);
    expect(editor.state.doc.child(0).textContent, 'NovoParUmBetaDoisDelta');
    expect(nativeHost.querySelectorAll('[role="cell"]').length, 6);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(result), isTrue);
  });

  test('row selection survives native selection and copies/cuts every cell', () async {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('table', null, Fragment.from([
        for (final texts in [['Alfa', 'Beta'], ['Gama', 'Delta']])
          schema.node('tableRow', null, Fragment.from([
            for (final text in texts) schema.node('tableCell', null, Fragment.from([
              schema.node('paragraph', null, Fragment.from([schema.text(text)]))
            ]))
          ]))
      ])), schema.node('paragraph')
    ])));
    final original = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, 4)));
    editor.view.focus();
    void tab(String label) {
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final item = tabs.item(i) as web.HTMLElement;
        if (item.textContent == label) item.click();
      }
    }
    tab('Tabela Layout');
    (nativeHost.querySelector('[title="Selecionar linha"]')! as web.HTMLElement).click();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    editor.view.syncSelectionFromDom();
    expect(editor.state.selection, isA<CellSelection>());
    final copied = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('copy',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: copied)));
    expect(copied.getData('text/plain'), 'Alfa\tBeta');
    expect(copied.getData('text/html'), contains('<table'));
    final cut = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('cut',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: cut)));
    expect(cut.getData('text/plain'), 'Alfa\tBeta');
    expect(editor.state.doc.child(0).childCount, 1);
    expect(editor.state.doc.child(0).textContent, 'GamaDelta');
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    // The ribbon follows exactly the same structural operation.
    selectTableRow(editor.state, editor.view.dispatch);
    tab('Página Inicial');
    (nativeHost.querySelector('[title="Recortar (Ctrl+X)"]')! as web.HTMLElement).click();
    expect(editor.state.doc.child(0).textContent, 'GamaDelta');
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('ribbon cut and internal paste form separate undo steps from typing', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([schema.text('baseabc')]))
    ])));
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 8)));
    editor.view.dispatch(editor.state.tr..insertText('X'));
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 5, 8)));
    editor.view.focus();
    (nativeHost.querySelector('[title="Recortar (Ctrl+X)"]')! as web.HTMLElement).click();
    expect(editor.state.doc.textContent, 'baseX');
    editor.view.dispatch(editor.state.tr..insertText('Y'));
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, 'baseX');
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, 'baseabcX');
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, 'baseabc');
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 8)));
    editor.view.focus();
    (nativeHost.querySelector('[title^="Colar (conteúdo copiado"]')! as web.HTMLElement).click();
    expect(editor.state.doc.textContent, 'baseabcabc');
    editor.view.dispatch(editor.state.tr..insertText('Z'));
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, 'baseabcabc');
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, 'baseabc');
    key('y', ctrl: true);
    expect(editor.state.doc.textContent, 'baseabcabc');
    key('y', ctrl: true);
    expect(editor.state.doc.textContent, 'baseabcabcZ');
  });

  test('external nested lists keep separate editable items and per-level numbering', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
    editor.view.focus();
    final data = web.DataTransfer()..setData('text/html',
        '<ol><li>Primeiro<ol type="a"><li>Alfa</li><li>Beta</li></ol></li>'
        '<li>Segundo</li></ol>');
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data)));
    expect(editor.state.doc.childCount, 4);
    List<String> markers() => [for (var i = 0; i < nativeHost.querySelectorAll('.dq-office-marker').length; i++)
      nativeHost.querySelectorAll('.dq-office-marker').item(i)!.textContent!.trim()];
    expect(markers(), ['1.', 'a.', 'b.', '2.']);
    final second = editor.state.doc.child(0).nodeSize + 1;
    editor.view.dispatch(editor.state.tr..insertText(' editado', second + 4));
    expect(editor.state.doc.child(1).textContent, 'Alfa editado');
    expect(markers(), ['1.', 'a.', 'b.', '2.']);
    key('z', ctrl: true);
    expect(editor.state.doc.child(1).textContent, 'Alfa');
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final copied = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('copy',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: copied)));
    expect(copied.getData('text/plain'), '1. Primeiro\n\ta. Alfa\n\tb. Beta\n2. Segundo');
    expect(copied.getData('text/html'), contains('<ol type="a">'));
  });

  test('external table formatting keeps header exceptions alignment and absolute width', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
    editor.view.focus();
    final incoming = web.DataTransfer()..setData('text/html',
        '<table style="width:360pt"><tr><th>Produto</th>'
        '<th style="font-weight:normal;text-align:left">Valor</th></tr>'
        '<tr><td><p style="text-align:center">Centro</p></td>'
        '<td align="right">123,45</td></tr></table><p style="text-align:right">Assinatura</p>');
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: incoming)));
    final table = nativeHost.querySelector('[role="table"]')!;
    expect(double.parse((table as web.HTMLElement).style.width.replaceAll('px', '')), closeTo(480, 1));
    final cells = table.querySelectorAll('[role="cell"]');
    final first = cells.item(0) as web.Element;
    final custom = cells.item(1) as web.Element;
    expect(web.window.getComputedStyle(first.querySelector('.dq-office-run')!).fontWeight, '700');
    expect(web.window.getComputedStyle(custom.querySelector('.dq-office-run')!).fontWeight, '400');
    final aligns = <String>[];
    for (var i = 0; i < cells.length; i++) {
      aligns.add(web.window.getComputedStyle((cells.item(i) as web.Element).querySelector('.dq-office-line')!).textAlign);
    }
    expect(aligns, ['center', 'left', 'center', 'right']);
    expect(editor.state.doc.lastChild!.attrs['align'], 'right');
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final copied = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('copy',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: copied)));
    expect(copied.getData('text/html'), contains('text-align:right'));
    expect(copied.getData('text/html'), contains('width:360pt'));
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, isEmpty);
  });

  test('external table clipboard preserves merged cells and supports editing and undo', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
    editor.view.focus();
    final incoming = web.DataTransfer()..setData('text/html',
        '<table><tr><th colspan="2">Cabeçalho</th></tr>'
        '<tr><td rowspan="2">Grupo</td><td>Primeiro</td></tr>'
        '<tr><td>Segundo</td></tr></table>');
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: incoming)));
    expect(nativeHost.querySelectorAll('[role="table"]').length, 1);
    expect(nativeHost.querySelectorAll('[role="cell"]:not([aria-hidden="true"])').length, 4);
    final table = editor.state.doc.firstChild!;
    expect(table.type.name, 'table');
    expect(table.childCount, 3);
    expect(table.child(2).child(0).attrs['word']['vMerge'], 'continue');
    final end = editor.state.selection.head;
    editor.view.dispatch(editor.state.tr..insertText(' editável', end));
    expect(editor.state.doc.textContent, contains('Segundo editável'));
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final copied = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('copy',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: copied)));
    expect(copied.getData('text/plain'), 'Cabeçalho\t\nGrupo\tPrimeiro\n\tSegundo editável');
    final external = copied.getData('text/html').replaceFirst(RegExp(r' data-dq-office-slice="[^"]*"'), '');
    expect(external, contains('<td rowspan="2" style="vertical-align:middle">'));
    expect(external, contains('<th colspan="2" style="vertical-align:middle">'));
    expect(external, contains('<p style="font-family:&quot;Arial&quot;;font-size:12pt">'));
    editor.openDocument(schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
    editor.view.focus();
    final again = web.DataTransfer()..setData('text/html', external);
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste',
        web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: again)));
    expect(nativeHost.querySelectorAll('[role="cell"]:not([aria-hidden="true"])').length, 4);
    expect(editor.state.doc.textContent, contains('Segundo editável'));
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, isEmpty);
    expect(nativeHost.querySelector('[role="table"]'), isNull);
  });

  test('external clipboard keeps inline colors fonts and manual line breaks in rendered text', () {
    mount(paragraphs: 1);
    final source = schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([
        schema.text('Colorido', [schema.marks['color']!.create({'value': '#c00000'}), schema.marks['background']!.create({'value': '#ffff00'}), schema.marks['font']!.create({'value': 'Times New Roman'}), schema.marks['size']!.create({'value': '18'})]),
        schema.node('hardBreak'), schema.text('Linha dois'),
      ])),
    ]));
    editor.openDocument(source);
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    editor.view.focus();
    final copied = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('copy', web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: copied)));
    expect(copied.getData('text/plain'), 'Colorido\nLinha dois');
    final external = copied.getData('text/html').replaceFirst(RegExp(r' data-dq-office-slice="[^"]*"'), '');
    editor.openDocument(schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
    editor.view.focus();
    final incoming = web.DataTransfer()..setData('text/html', external);
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent('paste', web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: incoming)));
    final run = nativeHost.querySelector('.dq-office-run')!;
    final style = web.window.getComputedStyle(run);
    expect(style.color, 'rgb(192, 0, 0)');
    expect(style.backgroundColor, 'rgb(255, 255, 0)');
    expect(style.fontFamily, contains('Times New Roman'));
    expect(style.fontSize, '24px');
    final plain = web.window.getComputedStyle(nativeHost.querySelectorAll('.dq-office-run').item(1) as web.Element);
    expect(plain.fontFamily, contains('Arial'));
    expect(plain.fontSize, '16px');
    expect(nativeHost.querySelectorAll('.dq-office-page-content .dq-office-line').length, 2);
    expect(editor.state.doc.firstChild!.child(1).type.name, 'hardBreak');
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, isEmpty);
  });

  test('copy and cut use model content for backward selection between page editables', () {
    mount(paragraphs: 350);
    final original = editor.state.doc;
    final line = editor.view.host.querySelector('.dq-office-page[data-page="0"] .dq-office-page-content')!.querySelectorAll('.dq-office-line').last;
    final edge = const OfficeDomPositionMap().modelPositionAt(line, line.childNodes.length)!;
    final next = Selection.findFrom(original.resolve(original.resolve(edge).after()), 1, true)!.head;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, next + 4, edge - 4)));
    editor.view.focus();
    final data = web.DataTransfer();
    final copy = web.ClipboardEvent('copy', web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data));
    web.document.activeElement!.dispatchEvent(copy);
    expect(copy.defaultPrevented, isTrue);
    expect(data.getData('text/plain'), 'alfa\nalfa');
    expect(editor.state.doc.eq(original), isTrue);
    expect(editor.state.selection.anchor, next + 4);
    final cut = web.ClipboardEvent('cut', web.ClipboardEventInit(bubbles: true, cancelable: true, clipboardData: data));
    web.document.activeElement!.dispatchEvent(cut);
    expect(cut.defaultPrevented, isTrue);
    expect(data.getData('text/plain'), 'alfa\nalfa');
    expect(editor.state.doc.content.size, original.content.size - (next + 4 - (edge - 4)));
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('backward native selection retains its anchor through projection and repeated word navigation', () {
    mount(paragraphs: 350);
    nativeHost.style.height = '600px';
    const map = OfficeDomPositionMap();
    final first = map.domPositionFor(editor.view.host, 1)!;
    final last = map.domPositionFor(editor.view.host, 5)!;
    (adapter as DomDirectionalSelectionAdapter).setDirectionalSelection(last.node, last.offset, first.node, first.offset);
    expect(editor.view.syncSelectionFromDom(), isTrue);
    expect(editor.state.selection.anchor, 5);
    expect(editor.state.selection.head, 1);
    editor.view.reproject();
    expect(adapter.getNativeSelectionRange()!.isBackward, isTrue);
    // Reversing the same range must update direction even though its
    // normalized from/to offsets have not changed.
    final forwardStart = map.domPositionFor(editor.view.host, 1)!;
    final forwardEnd = map.domPositionFor(editor.view.host, 5)!;
    (adapter as DomDirectionalSelectionAdapter).setDirectionalSelection(forwardStart.node, forwardStart.offset, forwardEnd.node, forwardEnd.offset);
    expect(editor.view.syncSelectionFromDom(), isTrue);
    expect(editor.state.selection.anchor, 1);
    expect(editor.state.selection.head, 5);
    final line = editor.view.host.querySelector('.dq-office-page[data-page="0"] .dq-office-page-content')!.querySelectorAll('.dq-office-line').last;
    final edge = map.modelPositionAt(line, line.childNodes.length)!;
    final next = Selection.findFrom(editor.state.doc.resolve(editor.state.doc.resolve(edge).after()), 1, true)!.head;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, next)));
    editor.view.focus();
    expect(key('ArrowLeft', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, next);
    expect(editor.state.selection.head, edge - 4);
    expect(adapter.getNativeSelectionRange()!.isBackward, isTrue);
    expect(key('ArrowLeft', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, next);
    expect(editor.state.selection.head, lessThan(edge - 4));
    final range = adapter.getNativeSelectionRange()!;
    expect(range.isBackward, isTrue);
    expect(map.modelPositionAt(range.endContainer, range.endOffset), next);
    editor.view.syncSelectionFromDom();
    expect(editor.state.selection.anchor, next);
  });

  test('word arrows bridge paginated paragraphs and preserve Shift anchor', () {
    mount(paragraphs: 350, progressive: const OfficeProgressivePagination(initialPages: 1, pagesPerSlice: 1));
    nativeHost.style.height = '600px';
    final original = editor.state.doc;
    final line = editor.view.host.querySelector('.dq-office-page[data-page="0"] .dq-office-page-content')!.querySelectorAll('.dq-office-line').last;
    final edge = const OfficeDomPositionMap().modelPositionAt(line, line.childNodes.length)!;
    final next = Selection.findFrom(original.resolve(original.resolve(edge).after()), 1, true)!.head;
    void place(int pos) {
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, pos)));
      editor.view.focus();
    }
    place(edge);
    expect(key('ArrowRight', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, edge);
    expect(editor.state.selection.head, next);
    expect(editor.pageGraph.isPartial, isTrue);
    expect(key('ArrowLeft', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, edge);
    expect(editor.state.selection.head, edge - 4);
    // Within an editable, normal native word movement is not intercepted.
    place(next + 5);
    expect(key('ArrowRight', ctrl: true).defaultPrevented, isFalse);
    if ((adapter.platform ?? '').toLowerCase().contains('mac')) {
      place(edge);
      final mac = web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'ArrowRight', altKey: true, shiftKey: true, bubbles: true, cancelable: true));
      web.document.activeElement!.dispatchEvent(mac);
      expect(mac.defaultPrevented, isTrue);
      expect(editor.state.selection.head, next + 4);
      expect(editor.state.selection.anchor, edge);
    }
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('word spanning visual pages is traversed as a whole with its formatting intact', () {
    mount(paragraphs: 1, progressive: const OfficeProgressivePagination(initialPages: 1, pagesPerSlice: 1));
    nativeHost.style.height = '600px';
    final word = List.filled(900, 'ac\u0327a\u0303o').join() + 'd’água';
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([
        schema.text(word.substring(0, 500), [schema.marks['bold']!.create()]),
        schema.text(word.substring(500) + ' fim'),
      ])),
    ])));
    final original = editor.state.doc;
    final line = editor.view.host.querySelector('.dq-office-page[data-page="0"] .dq-office-page-content')!.querySelectorAll('.dq-office-line').last;
    final edge = const OfficeDomPositionMap().modelPositionAt(line, line.childNodes.length)!;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, edge - 2)));
    editor.view.focus();
    expect(key('ArrowRight', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.head, word.length + 2);
    expect(editor.state.selection.anchor, edge - 2);
    expect(editor.pageGraph.positionMap.pageOf(editor.state.selection.head), greaterThan(0));
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, word.length)));
    editor.view.focus();
    expect(key('ArrowLeft', ctrl: true).defaultPrevented, isTrue);
    expect(editor.state.selection.head, 1);
    if ((adapter.platform ?? '').toLowerCase().contains('mac')) {
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, edge - 2)));
      editor.view.focus();
      final mac = web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'ArrowRight', altKey: true, bubbles: true, cancelable: true));
      web.document.activeElement!.dispatchEvent(mac);
      expect(mac.defaultPrevented, isTrue);
      expect(editor.state.selection.head, word.length + 1);
    }
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('word bridge keeps apostrophes and emoji whole and respects reserved modifiers', () {
    mount(paragraphs: 1);
    for (final token in ['d’água', 'ac\u0327a\u0303o', '👩🏽‍💻', '🇧🇷']) {
      final first = schema.node('paragraph', null, Fragment.from([schema.text('alfa ' + token)]));
      editor.openDocument(schema.node('doc', null, Fragment.from([
        first,
        schema.node('paragraph', {'style': {'pageBreakBefore': true}}, Fragment.from([schema.text('... ' + token + ', fim')])),
      ])));
      final original = editor.state.doc;
      final next = first.nodeSize + 1;
      void place(int pos) {
        editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, pos)));
        editor.view.focus();
      }
      place(next);
      expect(key('ArrowLeft', ctrl: true).defaultPrevented, isTrue);
      expect(editor.state.selection.head, 6, reason: token);
      place(first.nodeSize - 1);
      for (final modifiers in [(ctrl: true, alt: true, meta: false, ime: false), (ctrl: false, alt: false, meta: true, ime: false), (ctrl: true, alt: false, meta: false, ime: true)]) {
        final event = web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'ArrowRight', ctrlKey: modifiers.ctrl, altKey: modifiers.alt, metaKey: modifiers.meta, isComposing: modifiers.ime, bubbles: true, cancelable: true));
        web.document.activeElement!.dispatchEvent(event);
        expect(event.defaultPrevented, isFalse);
        expect(editor.state.selection.head, first.nodeSize - 1);
      }
      if ((adapter.platform ?? '').toLowerCase().contains('mac')) {
        final mac = web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'ArrowRight', altKey: true, bubbles: true, cancelable: true));
        web.document.activeElement!.dispatchEvent(mac);
        expect(mac.defaultPrevented, isTrue);
        expect(editor.state.selection.head, next + 4 + token.length, reason: token);
      }
      expect(editor.state.doc.eq(original), isTrue);
    }
  });

  test('keyboard selection whose start scrolled away does not put a quickbar on the ribbon', () {
    mount(paragraphs: 350);
    nativeHost.style.height = '600px';
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1)));
    editor.view.focus();
    key('PageDown', shift: true);
    web.document.activeElement!.dispatchEvent(web.KeyboardEvent('keyup',
        web.KeyboardEventInit(key: 'PageDown', shiftKey: true, bubbles: true)));
    expect(editor.state.selection.empty, isFalse);
    expect(nativeHost.querySelector('.dq-office-quickbar'), isNull);
    // A visible selection still offers its formatting controls.
    key('Home', ctrl: true);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    editor.view.focus();
    (nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement).scrollTop = 0;
    web.document.activeElement!.dispatchEvent(web.KeyboardEvent('keyup',
        web.KeyboardEventInit(key: 'ArrowRight', shiftKey: true, bubbles: true)));
    final bar = nativeHost.querySelector('.dq-office-quickbar');
    expect(bar, isNotNull);
    expect(bar!.getBoundingClientRect().top,
        greaterThanOrEqualTo(nativeHost.querySelector('.dq-office-canvas')!.getBoundingClientRect().top));
  });

  test('page shortcuts reach page starts during partial pagination and preserve Shift anchor', () {
    mount(paragraphs: 350, progressive: const OfficeProgressivePagination(initialPages: 1, pagesPerSlice: 1));
    nativeHost.style.height = '600px';
    final original = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, 5)));
    editor.view.focus();
    expect(editor.pageGraph.isPartial, isTrue);
    expect(key('PageDown', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, 5);
    final page = editor.view.host.querySelector('.dq-office-page[data-page="1"] .dq-office-page-content')!;
    final line = page.querySelector('.dq-office-line')!;
    final start = const OfficeDomPositionMap().modelPositionAt(line, 0)!;
    expect(editor.state.selection.head, start);
    expect(editor.pageGraph.isPartial, isTrue);
    final canvas = nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement;
    expect(canvas.scrollTop, closeTo(editor.view.projectedPageTop(1), 2));
    expect(key('PageUp', ctrl: true).defaultPrevented, isTrue);
    expect(editor.state.selection.head, Selection.atStart(original).head);
    expect(editor.state.selection.empty, isTrue);
    // The macOS variant runs the same document-scoped operation.
    final mac = web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'PageDown', metaKey: true, bubbles: true, cancelable: true));
    web.document.activeElement!.dispatchEvent(mac);
    expect(mac.defaultPrevented, isTrue);
    expect(editor.state.selection.head, start);
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('PageDown moves a viewport with its caret and PageUp reduces Shift selection at each zoom', () {
    mount(paragraphs: 350);
    nativeHost.style.height = '600px';
    final original = editor.state.doc;
    for (final zoom in [0.75, 1.25]) {
      editor.setZoom(zoom);
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(original, 5)));
      editor.view.focus();
      final canvas = nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement;
      canvas.scrollTop = 0;
      final map = const OfficeDomPositionMap();
      final initial = map.domPositionFor(editor.view.host, 5)!;
      final initialRect = adapter.getRangeBounds(initial.node, initial.offset, initial.node, initial.offset)!;
      expect(key('PageDown', shift: true).defaultPrevented, isTrue);
      expect(editor.state.selection.head, greaterThan(5));
      expect(editor.state.selection.anchor, 5);
      final range = adapter.getNativeSelectionRange()!;
      final moved = adapter.getRangeBounds(range.endContainer, range.endOffset, range.endContainer, range.endOffset)!;
      final delta = (moved['top'] as num) + canvas.scrollTop - (initialRect['top'] as num);
      expect(delta, closeTo(canvas.clientHeight - 48, 40), reason: 'one viewport at $zoom');
      final viewport = canvas.getBoundingClientRect();
      expect((moved['top'] as num).toDouble(), greaterThanOrEqualTo(viewport.top));
      expect((moved['bottom'] as num).toDouble(), lessThanOrEqualTo(viewport.bottom));
      expect(key('PageUp', shift: true).defaultPrevented, isTrue);
      expect(editor.state.selection.head, 5);
      expect(editor.state.selection.empty, isTrue);
    }
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('screen navigation crosses page editables without splitting graphemes', () {
    mount(paragraphs: 1);
    final text = List.filled(1800, 'a\u0301 👩🏽‍💻 🇧🇷 palavra ').join();
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([schema.text(text)])),
    ])));
    nativeHost.style.height = '600px';
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1)));
    editor.view.focus();
    final boundaries = <int>{1};
    var offset = 1;
    for (final cluster in text.characters) { offset += cluster.length; boundaries.add(offset); }
    var previous = 1;
    for (var i = 0; i < 5; i++) {
      expect(key('PageDown').defaultPrevented, isTrue);
      expect(editor.state.selection.head, greaterThan(previous));
      expect(boundaries.contains(editor.state.selection.head), isTrue);
      previous = editor.state.selection.head;
    }
    expect(editor.pageGraph.positionMap.pageOf(previous), greaterThan(0));
    expect(editor.state.doc.textContent, text);
  });

  test('arrows cross page editables and Shift keeps the anchor', () {
    mount(paragraphs: 350, progressive: const OfficeProgressivePagination(initialPages: 1, pagesPerSlice: 1));
    expect(editor.pageGraph.isPartial, isTrue);
    nativeHost.style.height = '600px';
    final original = editor.state.doc;
    final page = editor.view.host.querySelector('.dq-office-page[data-page="0"] .dq-office-page-content')!;
    final last = page.querySelectorAll('.dq-office-line').last;
    final edge = const OfficeDomPositionMap().modelPositionAt(last, last.childNodes.length)!;
    final next = Selection.findFrom(original.resolve(original.resolve(edge).after()), 1, true)!.head;
    void place(int pos) {
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, pos)));
      editor.view.focus();
    }
    place(edge);
    expect(key('ArrowRight').defaultPrevented, isTrue);
    expect(editor.state.selection.head, next);
    expect(key('ArrowLeft').defaultPrevented, isTrue);
    expect(editor.state.selection.head, edge);
    expect(key('ArrowRight', shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, edge);
    expect(editor.state.selection.head, next);
    key('ArrowLeft', shift: true);
    expect(editor.state.selection.empty, isTrue);
    // Vertical movement lands on the adjacent page's visual row.
    place(edge - 4);
    expect(key('ArrowDown').defaultPrevented, isTrue);
    expect(editor.pageGraph.positionMap.pageOf(editor.state.selection.head), 1);
    final down = editor.state.selection.head;
    expect(key('ArrowUp', shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, down);
    expect(editor.pageGraph.positionMap.pageOf(editor.state.selection.head), 0);
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('page crossing advances whole Unicode graphemes inside a split paragraph', () {
    mount(paragraphs: 1);
    final text = List.filled(550, 'a\u0301 👩🏽‍💻 🇧🇷 palavra ').join();
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([schema.text(text)])),
    ])));
    final first = editor.view.host.querySelector('.dq-office-page[data-page="0"] .dq-office-page-content')!;
    final line = first.querySelectorAll('.dq-office-line').last;
    final edge = const OfficeDomPositionMap().modelPositionAt(line, line.childNodes.length)!;
    final boundaries = <int>[1];
    for (final cluster in text.characters) { boundaries.add(boundaries.last + cluster.length); }
    final expected = boundaries.firstWhere((pos) => pos > edge);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, edge)));
    editor.view.focus();
    expect(key('ArrowRight', shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.head, expected);
    expect(editor.state.selection.anchor, edge);
    expect(editor.state.doc.textContent, text);
  });

  test('vertical page crossing handles a split paragraph boundary and preserves zoom', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([schema.text(List.filled(1800, 'palavra ').join())])),
    ])));
    nativeHost.style.height = '600px';
    for (final zoom in [0.75, 1.25]) {
      editor.setZoom(zoom);
      final first = editor.view.host.querySelector('.dq-office-page[data-page="0"] .dq-office-page-content')!;
      final line = first.querySelectorAll('.dq-office-line').last;
      final start = const OfficeDomPositionMap().modelPositionAt(line, 0)!;
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, start)));
      editor.view.focus();
      final lineText = line.querySelector('.dq-office-run')!.childNodes.first;
      adapter.setSelectionByNodes(lineText, 0, lineText, 0);
      expect(key('ArrowDown').defaultPrevented, isTrue, reason: 'down at zoom $zoom');
      final range = adapter.getNativeSelectionRange()!;
      expect(const OfficeDomPositionMap().pageIndexOf(range.startContainer), 1);
      final position = adapter.getRangeBounds(range.startContainer, range.startOffset, range.startContainer, range.startOffset)!;
      final viewport = nativeHost.querySelector('.dq-office-canvas')!.getBoundingClientRect();
      expect((position['top'] as num).toDouble(), greaterThanOrEqualTo(viewport.top));
      expect((position['bottom'] as num).toDouble(), lessThanOrEqualTo(viewport.bottom));
      expect(key('ArrowUp').defaultPrevented, isTrue, reason: 'up at zoom $zoom');
      expect(editor.state.selection.head, start);
    }
  });

  test('paragraph shortcuts cross cells and hard breaks without changing content', () {
    mount(paragraphs: 1);
    PMNode p(String text) => schema.node('paragraph', null, Fragment.from([schema.text(text)]));
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([schema.text('primeira linha'), schema.node('hardBreak'), schema.text('segunda linha')])),
      schema.node('paragraph'),
      schema.node('table', null, Fragment.from([
        schema.node('tableRow', null, Fragment.from([
          schema.node('tableCell', null, Fragment.from([p('um'), p('ainda um')])),
          schema.node('tableCell', null, Fragment.from([p('dois')])),
        ])),
        schema.node('tableRow', null, Fragment.from([
          schema.node('tableCell', null, Fragment.from([p('três')])),
          schema.node('tableCell', null, Fragment.from([p('quatro')])),
        ])),
      ])),
      p('depois'),
    ])));
    final before = editor.state.doc;
    final starts = <int>[];
    before.descendants((node, pos, parent, index) {
      if (node.isTextblock) starts.add(pos + 1);
      return !node.isTextblock;
    });
    void place(int pos) {
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, pos)));
      editor.view.focus();
    }
    place(5);
    expect(key('ArrowUp', ctrl: true).defaultPrevented, isTrue);
    expect(editor.state.selection.head, starts.first);
    for (final start in starts.skip(1)) {
      expect(key('ArrowDown', ctrl: true).defaultPrevented, isTrue);
      expect(editor.state.selection.head, start);
    }
    key('ArrowDown', ctrl: true);
    expect(editor.state.selection.head, Selection.atEnd(before).head);
    key('ArrowDown', ctrl: true);
    expect(editor.state.selection.head, Selection.atEnd(before).head);
    key('ArrowUp', ctrl: true);
    expect(editor.state.selection.head, starts.last);
    for (final start in starts.reversed.skip(1)) {
      key('ArrowUp', ctrl: true);
      expect(editor.state.selection.head, start);
    }
    key('ArrowUp', ctrl: true);
    expect(editor.state.selection.head, starts.first);
    place(starts[2] + 1);
    final anchor = editor.state.selection.anchor;
    key('ArrowDown', ctrl: true, shift: true);
    expect(editor.state.selection.head, starts[3]);
    expect(editor.state.selection.anchor, anchor);
    key('ArrowUp', ctrl: true, shift: true);
    expect(editor.state.selection.head, starts[2]);
    expect(editor.state.selection.anchor, anchor);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, starts[2] + 1, starts[4] + 1)));
    key('ArrowUp', ctrl: true);
    expect(editor.state.selection.head, starts[2]);
    expect(editor.state.selection.empty, isTrue);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, starts[4] + 1, starts[2] + 1)));
    key('ArrowDown', ctrl: true);
    expect(editor.state.selection.head, starts[5]);
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    key('ArrowUp', ctrl: true);
    expect(editor.state.selection.head, starts.first);
    expect(editor.state.selection.empty, isTrue);
    editor.view.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    key('ArrowDown', ctrl: true);
    expect(editor.state.selection.head, Selection.atEnd(before).head);
    expect(editor.state.selection.empty, isTrue);
    expect(editor.state.doc.eq(before), isTrue);
  });

  test('paragraph navigation composes the next slice and reveals the destination', () {
    mount(paragraphs: 350, progressive: const OfficeProgressivePagination(initialPages: 1, pagesPerSlice: 1));
    nativeHost.style.height = '600px';
    final starts = <int>[];
    editor.state.doc.descendants((node, pos, parent, index) {
      if (node.isTextblock) starts.add(pos + 1);
      return !node.isTextblock;
    });
    final nextBlock = editor.pageGraph.resume!.blockIndex;
    final initialPages = editor.pageGraph.pages.length;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, starts[nextBlock - 1])));
    editor.view.focus();
    expect(key('ArrowDown', ctrl: true).defaultPrevented, isTrue);
    expect(editor.state.selection.head, starts[nextBlock]);
    expect(editor.pageGraph.pages.length, greaterThan(initialPages));
    expect(editor.pageGraph.isPartial, isTrue);
    final position = const OfficeDomPositionMap().domPositionFor(editor.view.host, editor.state.selection.head)!;
    final bounds = adapter.getRangeBounds(position.node, position.offset, position.node, position.offset)!;
    final canvas = nativeHost.querySelector('.dq-office-canvas')!.getBoundingClientRect();
    expect((bounds['top'] as num).toDouble(), greaterThanOrEqualTo(canvas.top));
    expect((bounds['bottom'] as num).toDouble(), lessThanOrEqualTo(canvas.bottom));
  });

  test('Mac paragraph shortcuts select inside text boxes and ignore IME and fields', () {
    mount(paragraphs: 1);
    insertTextBox(editor);
    final view = editor.activeView;
    view.dispatch(view.state.tr..insertText('primeiro'));
    view.dispatch(view.state.tr..split(9));
    view.dispatch(view.state.tr..insertText('segundo', 11));
    view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 4)));
    view.focus();
    web.KeyboardEvent mac(String key, {bool shift = false, bool composing = false}) {
      final e = web.KeyboardEvent('keydown', web.KeyboardEventInit(key: key,
          metaKey: true, shiftKey: shift, isComposing: composing, bubbles: true, cancelable: true));
      web.document.activeElement!.dispatchEvent(e);
      return e;
    }
    expect(mac('ArrowDown', composing: true).defaultPrevented, isFalse);
    expect(view.state.selection.head, 4);
    expect(mac('ArrowDown', shift: true).defaultPrevented, isTrue);
    expect(view.state.selection.anchor, 4);
    expect(view.state.selection.head, 11);
    expect(mac('ArrowUp', shift: true).defaultPrevented, isTrue);
    expect(view.state.selection.anchor, 4);
    expect(view.state.selection.head, 1);
    expect(editor.textBoxSession.isActive, isTrue);
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Página Inicial') tab.click();
    }
    (nativeHost.querySelector('input[aria-label="Fonte"]')! as web.HTMLElement).focus();
    mac('ArrowDown'); // The font combobox may handle its own arrow key.
    expect(view.state.selection.head, 1);
  });

  for (final zoom in [1.0, 1.5]) {
    for (final mac in [false, true]) {
      test('short document end and typing keep caret visible zoom=$zoom mac=$mac', () async {
        mount(paragraphs: 2);
        nativeHost.style.height = '600px';
        editor.setZoom(zoom);
        editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 3)));
        editor.view.focus();
        final canvas = nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement;
        canvas.scrollTop = 0;
        final before = canvas.scrollTop;
        final event = web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'End',
            ctrlKey: !mac, metaKey: mac, bubbles: true, cancelable: true));
        web.document.activeElement!.dispatchEvent(event);
        expect(event.defaultPrevented, isTrue);
        expect(editor.state.selection.head, Selection.atEnd(editor.state.doc).head);
        expect(canvas.scrollTop, before, reason: 'visible caret must not move the viewport');
        for (var i = 0; i < 3; i++) {
          web.document.activeElement!.dispatchEvent(web.InputEvent('beforeinput',
              web.InputEventInit(bubbles: true, cancelable: true, inputType: 'insertText', data: '!')));
          await Future<void>.delayed(const Duration(milliseconds: 20));
          final position = const OfficeDomPositionMap().domPositionFor(editor.view.host, editor.state.selection.head)!;
          final bounds = adapter.getRangeBounds(position.node, position.offset, position.node, position.offset)!;
          final viewport = canvas.getBoundingClientRect();
          expect((bounds['top'] as num).toDouble(), greaterThanOrEqualTo(viewport.top));
          expect((bounds['bottom'] as num).toDouble(), lessThanOrEqualTo(viewport.bottom));
          expect(canvas.scrollTop, before, reason: 'typing must not focus-scroll the whole page');
        }
        expect(editor.state.doc.textContent, endsWith('!!!'));
      });
    }
  }

  for (final inHeader in [false, true]) {
    for (final automatic in [false, true]) {
      test('Row properties navigation commits before moving header=$inHeader automatic=$automatic', () async {
        mount(paragraphs: 1);
        final table = schema.node('table', {'colWidths': [2268, 2268]}, Fragment.from([
          for (var r = 0; r < 3; r++) schema.node('tableRow', {'word': {
            'heightTwips': [567, 850, 1134][r], 'heightRule': r == 1 ? 'exact' : 'atLeast',
          }}, Fragment.from([
            for (var c = 0; c < 2; c++) schema.node('tableCell', null, Fragment.from([
              schema.node('paragraph', null, Fragment.from([schema.text('R$r C$c')])),
            ])),
          ])),
        ]));
        if (inHeader) {
          editor.headerFooter.enter(header: true, pageIndex: 0);
          final v = editor.activeView;
          v.dispatch(v.state.tr..replaceWith(0, v.state.doc.content.size, Fragment.from([table])));
        } else {
          editor.openDocument(schema.node('doc', null, Fragment.from([table])));
        }
        final view = editor.activeView;
        view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 4)));
        view.focus();
        final original = view.state.doc;
        final depth = history.undoDepth(view.state);
        final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
        for (var i = 0; i < tabs.length; i++) {
          final tab = tabs.item(i)! as web.HTMLElement;
          if (tab.textContent == 'Tabela Layout') tab.click();
        }
        void action(String name) => (nativeHost.querySelector('[data-field="$name"]')! as web.HTMLElement).click();
        void open() {
          (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
          (nativeHost.querySelector('[data-tab="Linha"]')! as web.HTMLElement).click();
        }
        String current() => nativeHost.querySelector('[data-field="currentRow"]')!.textContent!;
        Map word(int row) => view.state.doc.child(0).child(row).attrs['word'] as Map;
        open();
        expect(field('rowHeightEnabled').checked, isTrue);
        input(field('rowHeight'), '1,2');
        key('Escape');
        expect(view.state.doc.eq(original), isTrue);
        open();
        action('previousRow');
        expect(current(), '3 de 3');
        action('nextRow');
        expect(current(), '1 de 3');
        expect(history.undoDepth(view.state), depth);
        if (automatic) {
          action('rowHeightEnabled');
          expect(field('rowHeight').disabled, isTrue);
          expect((nativeHost.querySelector('[data-field="rowHeightRule"]')! as web.HTMLSelectElement).disabled, isTrue);
          action('repeatHeader');
          action('nextRow');
          expect(word(0).containsKey('heightTwips'), isFalse);
          expect(word(0)['tblHeader'], isTrue);
          expect(field('repeatHeader').disabled, isTrue);
          action('previousRow');
          expect(field('rowHeightEnabled').checked, isFalse);
          expect(field('rowHeight').value, '0');
          action('nextRow');
          input(field('rowHeight'), '-1');
          action('nextRow');
          expect(current(), '2 de 3');
          expect(nativeHost.querySelector('[role="alert"]')!.textContent, contains('altura válida'));
          expect(word(1)['heightTwips'], 850);
          input(field('rowHeight'), '1.5');
          action('rowHeightEnabled');
          (nativeHost.querySelector('.dq-office-dialog-primary')! as web.HTMLElement).click();
          expect(word(1).containsKey('heightTwips'), isFalse);
        } else {
          input(field('rowHeight'), '1,2');
          action('nextRow');
          expect(word(0)['heightTwips'], 680);
          expect(double.parse(field('rowHeight').value), 1.5);
          expect((nativeHost.querySelector('[data-field="rowHeightRule"]')! as web.HTMLSelectElement).value, 'Exatamente');
          input(field('rowHeight'), '1,7');
          action('nextRow');
          expect(word(1)['heightTwips'], 964);
          input(field('rowHeight'), '2.2');
          key('Escape');
          expect(word(2)['heightTwips'], 1134);
          final map = OfficeTableMap.of(view.state.doc, 0);
          expect((view.state.selection as CellSelection).cellPositions,
              [map.cellCovering(2, 0)!.pos, map.cellCovering(2, 1)!.pos]);
        }
        final edited = view.state.doc;
        expect(history.undoDepth(view.state), depth + 2);
        editor.runCommand('undo');
        expect(word(1)['heightTwips'], 850);
        editor.runCommand('undo');
        expect(view.state.doc.eq(original), isTrue);
        editor.runCommand('redo');
        editor.runCommand('redo');
        expect(view.state.doc.eq(edited), isTrue);
        final snapshot = OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot;
        final restored = inHeader ? OfficeDocxCodec.regionOf(snapshot.headers, schema)! : PMNode.fromJSON(schema, snapshot.body);
        for (var r = 0; r < 3; r++) {
          final restoredWord = restored.child(0).child(r).attrs['word'] as Map;
          for (final key in ['heightTwips', 'heightRule', 'tblHeader']) {
            expect(key == 'tblHeader' ? restoredWord[key] == true : restoredWord[key],
                key == 'tblHeader' ? word(r)[key] == true : word(r)[key]);
          }
        }
      });
    }
  }

  for (final inHeader in [false, true]) {
    test('Column navigation commits percentages before Cancel header=$inHeader', () async {
      mount(paragraphs: 1);
      final table = schema.node('table', {'colWidths': [1701, 3402, 1701],
        'word': {'layout': 'fixed', 'width': {'type': 'dxa', 'value': 6804}}}, Fragment.from([
        schema.node('tableRow', null, Fragment.from([
          for (final width in [1250, 2500, 1667]) schema.node('tableCell', {
            'word': {'width': {'type': 'pct', 'value': width}}}, Fragment.from([
            schema.node('paragraph', null, Fragment.from([schema.text('X')]))])),
        ])),
      ]));
      if (inHeader) {
        editor.headerFooter.enter(header: true, pageIndex: 0);
        final v = editor.activeView;
        v.dispatch(v.state.tr..replaceWith(0, v.state.doc.content.size, Fragment.from([table])));
      } else {
        editor.openDocument(schema.node('doc', null, Fragment.from([table])));
      }
      final view = editor.activeView;
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 4)));
      view.focus();
      final original = view.state.doc;
      final depth = history.undoDepth(view.state);
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Tabela Layout') tab.click();
      }
      void action(String name) => (nativeHost.querySelector('[data-field="$name"]')! as web.HTMLElement).click();
      void open() {
        (nativeHost.querySelector('[title="Propriedades da Tabela"]')! as web.HTMLElement).click();
        (nativeHost.querySelector('[data-tab="Coluna"]')! as web.HTMLElement).click();
      }
      open();
      field('columnWidth').value = '30';
      key('Escape');
      expect(view.state.doc.eq(original), isTrue);
      open();
      field('columnWidth').value = '30';
      action('nextColumn');
      final first = view.state.doc;
      expect(officeTableColumnWidths(view.pageGraph, 0, columns: 3), [2041, 3402, 1361]);
      field('columnWidth').value = '40';
      action('nextColumn');
      final second = view.state.doc;
      expect(officeTableColumnWidths(view.pageGraph, 0, columns: 3), [2041, 2722, 2041]);
      field('columnWidth').value = '20';
      key('Escape');
      expect(view.state.doc.eq(second), isTrue);
      expect(history.undoDepth(view.state), depth + 2);
      editor.runCommand('undo');
      expect(view.state.doc.eq(first), isTrue);
      editor.runCommand('undo');
      expect(view.state.doc.eq(original), isTrue);
      editor.runCommand('redo');
      editor.runCommand('redo');
      expect(view.state.doc.eq(second), isTrue);
      final imported = OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot;
      final loaded = inHeader ? OfficeDocxCodec.regionOf(imported.headers, schema)!
          : PMNode.fromJSON(schema, imported.body);
      final loadedTable = loaded.child(0);
      expect(loadedTable.attrs['colWidths'], [2041, 2722, 2041]);
      for (var c = 0; c < 3; c++) {
        expect(loadedTable.child(0).child(c).attrs['word']['width'],
            {'type': 'pct', 'value': [1500, 2000, 1667][c]});
      }
    });
  }

  test('document boundary shortcuts reveal the real tail and preserve selection anchor', () async {
    mount(paragraphs: 350, progressive: const OfficeProgressivePagination(initialPages: 1, pagesPerSlice: 1));
    nativeHost.style.height = '600px';
    final initial = editor.state.doc;
    expect(editor.pageGraph.isPartial, isTrue);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 6)));
    editor.view.focus();
    expect(key('End', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, 6);
    expect(editor.state.selection.head, Selection.atEnd(initial).head);
    expect(editor.pageGraph.isPartial, isFalse);
    final canvas = nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement;
    expect(canvas.scrollTop, greaterThan(600));
    final end = const OfficeDomPositionMap().domPositionFor(editor.view.host, editor.state.selection.head)!;
    final bounds = adapter.getRangeBounds(end.node, end.offset, end.node, end.offset)!;
    final viewport = canvas.getBoundingClientRect();
    expect((bounds['top'] as num).toDouble(), greaterThanOrEqualTo(viewport.top));
    expect((bounds['bottom'] as num).toDouble(), lessThanOrEqualTo(viewport.bottom));
    expect(key('Home', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.selection.anchor, 6);
    expect(editor.state.selection.head, 1);
    expect(canvas.scrollTop, lessThan(200));
    expect(key('End', ctrl: true).defaultPrevented, isTrue);
    expect(editor.state.selection.empty, isTrue);
    expect(editor.state.selection.head, Selection.atEnd(initial).head);
    final macHome = web.KeyboardEvent('keydown', web.KeyboardEventInit(
        key: 'Home', metaKey: true, bubbles: true, cancelable: true));
    web.document.activeElement!.dispatchEvent(macHome);
    expect(macHome.defaultPrevented, isTrue);
    expect(editor.state.selection.head, 1);
    await Future<void>.delayed(Duration.zero);
    expect(editor.state.doc.eq(initial), isTrue);
    expect(editor.state.selection.head, 1);
    // A toolbar field retains its own caret shortcuts.
    (nativeHost.querySelector('input[aria-label="Fonte"]')! as web.HTMLElement).focus();
    expect(key('End', ctrl: true).defaultPrevented, isFalse);
    expect(editor.state.selection.head, 1);
  });

  test('document boundary shortcuts stay in header and text box roots', () {
    mount(paragraphs: 10);
    final body = editor.state.doc;
    void endAndStart() {
      final view = editor.activeView;
      view.dispatch(view.state.tr..setSelection(TextSelection.create(view.state.doc, 3)));
      view.focus();
      expect(key('End', ctrl: true).defaultPrevented, isTrue);
      expect(view.state.selection.head, Selection.atEnd(view.state.doc).head);
      expect(key('Home', ctrl: true, shift: true).defaultPrevented, isTrue);
      expect(view.state.selection.head, 1);
      expect(view.state.selection.anchor, Selection.atEnd(view.state.doc).head);
    }
    editor.headerFooter.enter(header: true, pageIndex: 0);
    editor.activeView.dispatch(editor.activeView.state.tr..insertText('cabeçalho de teste'));
    endAndStart();
    expect(editor.state.doc.eq(body), isTrue);
    editor.headerFooter.exit();
    insertTextBox(editor);
    editor.activeView.dispatch(editor.activeView.state.tr..insertText('texto dentro da caixa'));
    endAndStart();
    expect(editor.textBoxSession.isActive, isTrue);
  });

  test('format painter copies effective formatting, preserves links and repeats until Escape', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('heading', {'level': 1, 'style': {'family': 'Courier New', 'sizePt': 20}},
          Fragment.from([schema.text('Fonte')])),
      schema.node('paragraph', null, Fragment.from([
        schema.text('destino', [schema.marks['link']!.create({'href': 'https://example.com/target'})]),
        schema.text(' outro terceiro'),
      ])),
    ])));
    void select(int from, int to) => editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, from, to)));
    void stroke(int from, int to) {
      select(from, to);
      nativeHost.querySelector('.dq-office-page-content')!.dispatchEvent(
        web.MouseEvent('mouseup', web.MouseEventInit(bubbles: true)));
    }
    final button = nativeHost.querySelector('[data-format-painter]')! as web.HTMLElement;
    select(1, 6);
    button.click();
    expect(button.getAttribute('aria-pressed'), 'true');
    stroke(8, 15);
    final target = editor.state.doc.child(1).firstChild!;
    expect(target.marks.any((m) => m.type.name == 'bold'), isTrue);
    expect(target.marks.firstWhere((m) => m.type.name == 'size').attrs['value'], '20pt');
    expect(target.marks.firstWhere((m) => m.type.name == 'font').attrs['value'], 'Courier New');
    expect(target.marks.firstWhere((m) => m.type.name == 'link').attrs['href'], 'https://example.com/target');
    expect(editor.state.doc.child(1).type.name, 'paragraph');
    expect(button.getAttribute('aria-pressed'), 'false');
    select(1, 6);
    button.click(); button.click();
    button.dispatchEvent(web.MouseEvent('dblclick', web.MouseEventInit(bubbles: true)));
    stroke(16, 21);
    final beforeLast = editor.state.doc;
    stroke(22, 30);
    expect(button.getAttribute('aria-pressed'), 'true');
    editor.runCommand('undo');
    expect(editor.state.doc.eq(beforeLast), isTrue);
    editor.view.focus(); key('Escape');
    expect(button.getAttribute('aria-pressed'), 'false');
    // Plain source explicitly turns inherited heading bold off.
    select(22, 30); button.click(); stroke(1, 6);
    final opaque = editor.state.doc.firstChild!.firstChild!.marks.firstWhere((m) => m.type.name == 'opaqueAttrs');
    expect((opaque.attrs['attrs'] as Map)['wordBold'], isFalse);
  });

  test('format copy shortcuts transfer paragraph formatting only with paragraph terminator', () {
    mount(paragraphs: 1);
    final doc = schema.node('doc', null, Fragment.from([
      schema.node('paragraph', {'id': 'source', 'align': 'center', 'style': {'indentTwips': 720}},
          Fragment.from([schema.text('fonte', [schema.marks['italic']!.create()])])),
      schema.node('paragraph', {'id': 'target', 'style': {'sectionBreak': true}, 'word': {'sectionBreakXml': '<section-test/>'}},
          Fragment.from([schema.text('alvo')])),
    ]));
    editor.openDocument(doc);
    void shortcut(String value, {bool mac = false}) {
      editor.view.focus();
      final event = web.KeyboardEvent('keydown', web.KeyboardEventInit(key: value,
          ctrlKey: !mac, metaKey: mac, altKey: true, bubbles: true, cancelable: true));
      web.document.activeElement!.dispatchEvent(event);
      expect(event.defaultPrevented, isTrue);
    }
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 8)));
    shortcut('c');
    expect(nativeHost.classList.contains('dq-office-format-painter'), isFalse);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 8, 12)));
    shortcut('v', mac: true);
    final target = editor.state.doc.child(1);
    expect(target.attrs['id'], 'target');
    expect(target.attrs['align'], 'center');
    expect((target.attrs['style'] as Map)['indentTwips'], 720);
    expect((target.attrs['style'] as Map)['sectionBreak'], isTrue);
    expect((target.attrs['word'] as Map)['sectionBreakXml'], '<section-test/>');
    expect(target.firstChild!.marks.any((m) => m.type.name == 'italic'), isTrue);
    editor.runCommand('undo');
    expect(editor.state.doc.eq(doc), isTrue);
  });

  test('format painter reaches header and box and does not leak to another editor', () {
    mount(paragraphs: 1);
    editor.view.dispatch(editor.state.tr..addMark(1, 5, schema.marks['bold']!.create()));
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    (nativeHost.querySelector('[data-format-painter]')! as web.HTMLElement).click();
    final secondHost = adapter.document.createElement('div');
    adapter.document.body.append(secondHost);
    final second = OfficeWordEditor.mount(host: secondHost, adapter: adapter, schema: schema,
        document: schema.node('doc', null, Fragment.from([schema.node('paragraph', null, Fragment.from([schema.text('segundo')]))])));
    try {
      second.view.dispatch(second.state.tr..setSelection(TextSelection.create(second.state.doc, 1, 8)));
      final nativeSecond = web.document.body!.lastElementChild!;
      nativeSecond.querySelector('.dq-office-page-content')!.dispatchEvent(web.MouseEvent('mouseup', web.MouseEventInit(bubbles: true)));
      expect(second.state.doc.firstChild!.firstChild!.marks, isEmpty);
    } finally { second.dispose(); secondHost.remove(); }
    editor.headerFooter.enter(header: true, pageIndex: 0);
    editor.activeView.dispatch(editor.activeView.state.tr..insertText('cabecalho'));
    editor.activeView.dispatch(editor.activeView.state.tr..setSelection(TextSelection.create(editor.activeView.state.doc, 1, 10)));
    nativeHost.querySelector('.dq-office-hf-surface [contenteditable="true"]')!.dispatchEvent(web.MouseEvent('mouseup', web.MouseEventInit(bubbles: true)));
    expect(editor.activeView.state.doc.firstChild!.firstChild!.marks.any((m) => m.type.name == 'bold'), isTrue);
    void home() {
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Página Inicial') tab.click();
      }
    }
    home();
    final painter = nativeHost.querySelector('[data-format-painter]')! as web.HTMLElement;
    painter.dispatchEvent(web.MouseEvent('dblclick', web.MouseEventInit(bubbles: true)));
    editor.headerFooter.exit();
    insertTextBox(editor);
    editor.activeView.dispatch(editor.activeView.state.tr..insertText('caixa'));
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Página Inicial') tab.click();
    }
    editor.activeView.dispatch(editor.activeView.state.tr..setSelection(TextSelection.create(editor.activeView.state.doc, 1, 6)));
    nativeHost.querySelector('.dq-office-tb-surface [contenteditable="true"]')!.dispatchEvent(web.MouseEvent('mouseup', web.MouseEventInit(bubbles: true)));
    expect(editor.activeView.state.doc.firstChild!.firstChild!.marks.any((m) => m.type.name == 'bold'), isTrue);
    expect(nativeHost.classList.contains('dq-office-format-painter'), isTrue);
    editor.activeView.focus(); key('Escape');
    expect(editor.textBoxSession.isActive, isTrue);
    expect(nativeHost.classList.contains('dq-office-format-painter'), isFalse);
  });

  test('continuous highlight paints separate selections, erases and cancels without typing marks', () {
    mount(paragraphs: 1);
    final initial = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1)));
    clickButton('Cor do Realce do Texto');
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isTrue);
    expect(nativeHost.querySelector('[data-highlight-tool]')!.getAttribute('aria-pressed'), 'true');
    expect(editor.state.storedMarks, isNull);
    expect(editor.state.doc.eq(initial), isTrue);
    void stroke(int from, int to) {
      editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, from, to)));
      nativeHost.querySelector('.dq-office-page-content')!.dispatchEvent(
          web.MouseEvent('mouseup', web.MouseEventInit(bubbles: true)));
    }
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    nativeHost.querySelector('.dq-office-page-content')!.dispatchEvent(
        web.MouseEvent('mouseup', web.MouseEventInit(bubbles: true, button: 2)));
    expect(editor.state.doc.eq(initial), isTrue, reason: 'right click is not a highlighting stroke');
    stroke(1, 5);
    final first = editor.state.doc;
    stroke(6, 10);
    expect(editor.state.doc.firstChild!.child(0).marks.single.type.name, 'background');
    expect(editor.state.doc.firstChild!.child(2).marks.single.type.name, 'background');
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isTrue);
    editor.runCommand('undo');
    expect(editor.state.doc.eq(first), isTrue);
    editor.runCommand('undo');
    expect(editor.state.doc.eq(initial), isTrue);
    editor.runCommand('redo');
    clickButton('Opções de Cor do Realce do Texto');
    clickButton('Sem cor');
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isTrue);
    stroke(1, 5);
    expect(editor.state.doc.eq(initial), isTrue);
    clickButton('Opções de Cor do Realce do Texto');
    clickButton('Parar de Realçar (Esc)');
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isFalse);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1)));
    clickButton('Cor do Realce do Texto');
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isTrue);
    editor.view.focus();
    key('Escape');
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isFalse);
    expect(nativeHost.querySelector('[data-highlight-tool]')!.getAttribute('aria-pressed'), 'false');
    stroke(6, 10);
    expect(editor.state.doc.eq(initial), isTrue);
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1)));
    clickButton('Cor do Realce do Texto');
    clickButton('Cor do Realce do Texto');
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isFalse);
  });

  test('continuous highlight operates in header and text box and Escape stays inside box', () {
    mount(paragraphs: 1);
    editor.headerFooter.enter(header: true, pageIndex: 0);
    editor.activeView.dispatch(editor.activeView.state.tr..insertText('cabecalho teste'));
    void home() {
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == 'Página Inicial') tab.click();
      }
    }
    home();
    clickButton('Cor do Realce do Texto');
    editor.activeView.dispatch(editor.activeView.state.tr
      ..setSelection(TextSelection.create(editor.activeView.state.doc, 1, 10)));
    nativeHost.querySelector('.dq-office-hf-surface [contenteditable="true"]')!.dispatchEvent(
      web.MouseEvent('mouseup', web.MouseEventInit(bubbles: true)));
    expect(editor.activeView.state.doc.firstChild!.firstChild!.marks.any((m) => m.type.name == 'background'), isTrue);
    editor.activeView.focus();
    key('Escape');
    editor.headerFooter.exit();
    final pos = insertTextBox(editor)!;
    editor.activeView.dispatch(editor.activeView.state.tr..insertText('caixa teste'));
    home();
    clickButton('Cor do Realce do Texto');
    editor.activeView.dispatch(editor.activeView.state.tr
      ..setSelection(TextSelection.create(editor.activeView.state.doc, 1, 6)));
    nativeHost.querySelector('.dq-office-tb-surface [contenteditable="true"]')!.dispatchEvent(
      web.MouseEvent('mouseup', web.MouseEventInit(bubbles: true)));
    expect(editor.activeView.state.doc.firstChild!.firstChild!.marks.any((m) => m.type.name == 'background'), isTrue);
    editor.activeView.focus();
    key('Escape');
    expect(editor.textBoxSession.isActive, isTrue);
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isFalse);
    key('Escape');
    expect(editor.textBoxSession.isActive, isFalse);
    expect(editor.state.doc.nodeAt(pos), isNotNull);
    home();
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1)));
    clickButton('Cor do Realce do Texto');
    editor.openDocument(schema.node('doc', null, Fragment.from([schema.node('paragraph')])));
    expect(nativeHost.classList.contains('dq-office-highlight-painter'), isFalse);
  });

  test('paleta de realce pinta seleção, remove cor e desfaz', () {
    mount(paragraphs: 1);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    clickButton('Opções de Cor do Realce do Texto');
    clickButton('#ffff00');
    web.Element firstRun() => nativeHost.querySelector('.dq-office-run')!;
    expect(firstRun().textContent, 'alfa');
    expect(web.window.getComputedStyle(firstRun()).backgroundColor, 'rgb(255, 255, 0)');
    clickButton('Opções de Cor do Realce do Texto');
    clickButton('Sem cor');
    expect(web.window.getComputedStyle(firstRun()).backgroundColor, 'rgba(0, 0, 0, 0)');
    clickButton('Desfazer (Ctrl+Z)');
    expect(web.window.getComputedStyle(firstRun()).backgroundColor, 'rgb(255, 255, 0)');
    clickButton('Opções de Cor do Realce do Texto');
    clickButton('#00ff00');
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 6, 10)));
    clickButton('Cor do Realce do Texto');
    final green = nativeHost.querySelectorAll('.dq-office-run');
    expect((green.item(2)! as web.Element).textContent, 'beta');
    expect(web.window.getComputedStyle(green.item(2)! as web.Element).backgroundColor, 'rgb(0, 255, 0)');
    expect(editor.state.doc.textContent, 'alfa beta 0 alfa');
  });

  test('botões de sobrescrito e subscrito mudam geometria e desfazer restaura', () {
    mount();
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', {'id': 'script-test', 'style': {
        'family': 'Arial', 'sizePt': 20,
      }}, Fragment.from([schema.text('x2 H2O')])),
    ])));
    final original = editor.state.doc.toJSON();
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 2, 3)));
    clickButton('Sobrescrito');
    final runs = nativeHost.querySelectorAll('[data-node-id="script-test"] .dq-office-run');
    final normal = (runs.item(0)! as web.Element).getBoundingClientRect();
    final raised = (runs.item(1)! as web.Element).getBoundingClientRect();
    expect(raised.height, lessThan(normal.height));
    expect(raised.top, lessThan(normal.top));
    expect(raised.bottom, lessThan(normal.bottom));
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 5, 6)));
    clickButton('Subscrito');
    final sub = nativeHost.querySelectorAll('[data-node-id="script-test"] .dq-office-run').item(3)! as web.Element;
    expect(sub.getBoundingClientRect().top, greaterThan(normal.top));
    expect(sub.getBoundingClientRect().height, lessThan(normal.height));
    clickButton('Desfazer (Ctrl+Z)');
    clickButton('Desfazer (Ctrl+Z)');
    expect(editor.state.doc.toJSON(), original);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 2, 3)));
    editor.view.focus();
    expect(key('+', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.doc.firstChild!.child(1).marks
        .any((m) => m.type.name == 'script' && m.attrs['value'] == 'super'), isTrue);
    expect(key('_', ctrl: true, shift: true).defaultPrevented, isTrue);
    expect(editor.state.doc.firstChild!.child(1).marks
        .any((m) => m.type.name == 'script' && m.attrs['value'] == 'sub'), isTrue);
  });

  test('imagem inline acompanha baseline e recorta espaçamento exato', () {
    mount();
    editor.openDocument(schema.node('doc', null, Fragment.from([
      for (final rule in ['auto', 'exact'])
        schema.node('paragraph', {'id': 'image-$rule', 'style': {
          'family': 'Arial', 'sizePt': 10, 'lineTwips': 240, 'lineRule': rule,
        }}, Fragment.from([
          schema.text('Aa '),
          schema.node('image', {'src': 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
            'width': 600, 'height': 900}),
          schema.text(' gyp'),
        ])),
    ])));
    final before = editor.state.doc.toJSON();
    for (final zoom in [1.0, .57, 1.5]) {
      editor.setZoom(zoom);
      for (final rule in ['auto', 'exact']) {
        final line = nativeHost.querySelector('[data-node-id="image-$rule"] .dq-office-line')!;
        final image = line.querySelector('img')!.getBoundingClientRect();
        final range = web.document.createRange()
          ..selectNodeContents(line.querySelector('.dq-office-run')!);
        final text = range.getBoundingClientRect();
        expect(image.bottom - text.top, closeTo(FontRegistry.instance.lookup('Arial')!.ascentPx(10) * 4 / 3 * zoom, 1.1),
            reason: 'texto próximo da base da imagem, não do topo ou centro');
        final bounds = line.getBoundingClientRect();
        if (rule == 'auto') {
          expect(image.top, closeTo(bounds.top, .1));
          expect(text.bottom, lessThanOrEqualTo(bounds.bottom + 1));
        } else {
          expect(image.top, lessThan(bounds.top));
          expect(web.window.getComputedStyle(line).overflow, 'clip');
          expect(image.bottom, lessThanOrEqualTo(bounds.bottom));
        }
      }
    }
    expect(editor.state.doc.toJSON(), before);
  });

  test('zoom reduzido mantém a linha da tabela e o texto na mesma escala', () {
    mount();
    final paragraph = schema.node('paragraph', {'id': 'zoom-cell', 'style': {
      'family': 'Arial', 'sizePt': 10, 'bold': true,
    }}, Fragment.from([schema.text('CLASSIFICAÇÃO')]));
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('table', null, Fragment.from([
        schema.node('tableRow', null, Fragment.from([
          schema.node('tableCell', null, Fragment.from([paragraph])),
        ])),
      ])),
    ])));
    final before = editor.state.doc.toJSON();
    double textOffset(double zoom) {
      editor.setZoom(zoom);
      final line = nativeHost.querySelector('[data-node-id="zoom-cell"] .dq-office-line')!;
      final range = web.document.createRange()
        ..selectNodeContents(line.querySelector('.dq-office-run')!);
      final text = range.getBoundingClientRect();
      final bounds = line.getBoundingClientRect();
      expect(text.bottom, lessThanOrEqualTo(bounds.bottom + 1),
          reason: 'o texto não deve atravessar a borda inferior com zoom $zoom');
      return text.top - bounds.top;
    }
    final original = textOffset(1);
    for (final zoom in [.57, .3, .75, 1.5, 2.0]) {
      // Chromium rounds font bounding boxes to CSS pixels at small sizes.
      expect(textOffset(zoom), closeTo(original * zoom, 1.1));
    }
    expect(editor.state.doc.toJSON(), before,
        reason: 'zoom altera a projeção, não o conteúdo');
  });

  test('lista sem recuo separa o número e célula estreita mantém a frase', () {
    mount();
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', {'id': 'zero-number', 'style': {
        'family': 'Arial', 'sizePt': 10, 'marker': '1.1. ',
        'markerSuffix': 'tab', 'indentTwips': 0, 'firstLineIndentTwips': 0,
      }}, Fragment.from([schema.text('Texto numerado que ocupa mais de uma linha.')])),
      schema.node('paragraph', {'id': 'rounding-phrase', 'style': {
        'family': 'Arial', 'sizePt': 10, 'align': 'justify',
      }}, Fragment.from([schema.text(
        'Migração / Implantação / Capacitação / Treinamento',
        [schema.marks['letterSpacing']!.create({'twips': -2})],
      )])),
    ])), setup: const PageSetupTwips(
      widthTwips: 2015, heightTwips: 10000,
      marginTopTwips: 0, marginBottomTwips: 0,
      marginLeftTwips: 0, marginRightTwips: 0,
    ));
    final numbered = nativeHost.querySelector('[data-node-id="zero-number"]')!;
    final marker = numbered.querySelector('.dq-office-marker')!;
    final firstText = numbered.querySelector('.dq-office-run')!;
    expect(firstText.getBoundingClientRect().left - marker.getBoundingClientRect().left,
        closeTo(708 / 15, .1));
    final markerRange = web.document.createRange()..selectNodeContents(marker);
    expect(firstText.getBoundingClientRect().left,
        greaterThan(markerRange.getBoundingClientRect().right));
    final phrase = nativeHost.querySelector('[data-node-id="rounding-phrase"]')!;
    final lines = phrase.querySelectorAll('.dq-office-line');
    expect(lines.length, 3);
    expect(lines.item(0)!.textContent!.trimRight(), 'Migração / Implantação');
    // The model retains a trailing separator for selection mapping; measure
    // the painted words, not that separator beyond the justified line edge.
    final textNode = (lines.item(0)! as web.Element)
        .querySelector('.dq-office-run')!.firstChild!;
    final range = web.document.createRange()
      ..setStart(textNode, 0)
      ..setEnd(textNode, textNode.textContent!.trimRight().length);
    expect(range.getBoundingClientRect().right,
        lessThanOrEqualTo(phrase.getBoundingClientRect().right + 1));
  });

  test('tabulação direita alinha as quatro variantes de três famílias', () {
    mount();
    editor.openDocument(schema.node('doc', null, Fragment.from([
      for (final family in ['Arial', 'Times New Roman', 'Courier New'])
        for (final variant in [(false, false), (true, false), (false, true), (true, true)])
          schema.node('paragraph', {'style': {
            'family': family, 'sizePt': 14,
            'tabs': [{'posTwips': 8500, 'val': 'right'}],
          }}, Fragment.from([schema.text('MMMMiiii\t23', [
            if (variant.$1) schema.marks['bold']!.create(),
            if (variant.$2) schema.marks['italic']!.create(),
          ])])),
    ])));
    final nodes = nativeHost.querySelectorAll('.dq-office-run');
    final numbers = List.generate(nodes.length, (i) => nodes.item(i)! as web.Element)
        .where((e) => e.textContent == '23').toList();
    expect(numbers, hasLength(12));
    final right = numbers.first.getBoundingClientRect().right;
    for (final number in numbers) {
      expect(number.getBoundingClientRect().right, closeTo(right, .25),
          reason: '${web.window.getComputedStyle(number).fontFamily} ${web.window.getComputedStyle(number).fontWeight} ${web.window.getComputedStyle(number).fontStyle}');
    }
  });

  test('sumário mantém fonte, cor e recuo por nível após atualizar e reabrir', () async {
    mount();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = tocContentControlFixture(customTocStyles: true);
    final imported = await codec.importAsync(bytes, includePackageResources: false);
    editor.openDocument(PMNode.fromJSON(schema, imported.snapshot.body),
        sourceDocxBytes: bytes, sourceMap: imported.snapshot.sourceMap,
        styleCatalog: imported.styleCatalog);
    List<Object> appearance(String label) {
      final nodes = nativeHost.querySelectorAll('.dq-office-toc-result [data-link]');
      final element = List.generate(nodes.length, (i) => nodes.item(i)! as web.Element)
          .firstWhere((e) => e.textContent == label);
      final style = web.window.getComputedStyle(element);
      return [style.fontFamily, style.fontSize, style.color, style.fontStyle,
        style.fontWeight, element.getBoundingClientRect().left,
        element.getBoundingClientRect().right];
    }
    final level1 = appearance('Título original');
    final level2 = appearance('Detalhes');
    final page2 = appearance('2');
    final page3 = appearance('3');
    expect((page2.last as num) - (page3.last as num), closeTo(0, .25),
        reason: 'tabulações direitas devem terminar no mesmo ponto, mesmo com fontes distintas');
    expect(level1[0], contains('Times New Roman'));
    expect(level1[2], 'rgb(112, 48, 160)');
    expect(level2[2], 'rgb(0, 128, 64)');
    expect(level2[3], 'italic');
    openUpdateTocDialog(editor);
    field('entire').click();
    (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement).click();
    expect(appearance('Título original'), level1);
    expect(appearance('Detalhes'), level2);
    expect(appearance('2'), page2);
    expect(appearance('3'), page3);
    final saved = await editor.exportDocxAsync();
    final reopened = await codec.importAsync(saved, includePackageResources: false);
    editor.openDocument(PMNode.fromJSON(schema, reopened.snapshot.body),
        sourceDocxBytes: saved, sourceMap: reopened.snapshot.sourceMap,
        styleCatalog: reopened.styleCatalog);
    expect(appearance('Título original'), level1);
    expect(appearance('Detalhes'), level2);
    expect(appearance('2'), page2);
    expect(appearance('3'), page3);
  });

  for (final sample in [
    (type: 'Texto', input: ['Banana', 'Árvore', 'abacate', '10', '2'], output: ['10', '2', 'abacate', 'Árvore', 'Banana']),
    (type: 'Número', input: ['10', '2', '1,5', '-4', 'texto'], output: ['texto', '-4', '1,5', '2', '10']),
    (type: 'Data', input: ['03/12/2026', '02/01/2027', '10/02/2026'], output: ['10/02/2026', '03/12/2026', '02/01/2027']),
  ]) {
    test('Classificar ${sample.type} follows Word order, preserves marks and undo', () async {
      mount(paragraphs: 1);
      editor.openDocument(schema.node('doc', null, Fragment.from([
        for (var i = 0; i < sample.input.length; i++) schema.node('paragraph',
          {'style': {'indentTwips': i * 100}}, Fragment.from([
            schema.text(sample.input[i], i == 0 ? [schema.marks['italic']!.create()] : []),
          ])),
      ])));
      final original = editor.state.doc;
      clickButton('Classificar');
      expect((nativeHost.querySelector('select[data-field="type0"]')! as web.HTMLSelectElement).value, sample.type);
      expect((nativeHost.querySelector('select[data-field="field1"]')! as web.HTMLSelectElement).disabled, isTrue);
      key('Enter');
      final sorted = editor.state.doc;
      expect([for (var i = 0; i < sorted.childCount; i++) sorted.child(i).textContent], sample.output);
      final moved = [for (var i = 0; i < sorted.childCount; i++) sorted.child(i)].singleWhere((n) => n.textContent == sample.input.first);
      expect(moved.eq(original.firstChild!), isTrue);
      editor.runCommand('undo');
      expect(editor.state.doc.eq(original), isTrue);
      editor.runCommand('redo');
      expect(editor.state.doc.eq(sorted), isTrue);
      final reopened = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
      expect([for (var i = 0; i < reopened.childCount; i++) reopened.child(i).textContent], sample.output);
    });
  }

  test('Classificar options cancel preserves primary settings and document', () {
    mount(paragraphs: 2);
    final original = editor.state.doc;
    clickButton('Classificar');
    field('descending0').click();
    (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
    expect(nativeHost.querySelector('[role="dialog"]')!.getAttribute('aria-label'), 'Opções de Classificação');
    field('case').click();
    key('Escape');
    expect(nativeHost.querySelector('[role="dialog"]')!.getAttribute('aria-label'), 'Classificar Texto');
    expect(field('descending0').checked, isTrue);
    (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
    expect(field('case').checked, isFalse);
    key('Escape');
    key('Escape');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('Classificar comma fields uses secondary numeric key and preserves header', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      for (final text in ['Nome,Valor', 'B,2', 'A,10', 'A,2']) schema.node('paragraph', null, Fragment.from([schema.text(text)])),
    ])));
    clickButton('Classificar');
    (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
    (nativeHost.querySelector('select[data-field="delimiter"]')! as web.HTMLSelectElement).value = 'Vírgulas';
    key('Enter');
    (nativeHost.querySelector('select[data-field="field0"]')! as web.HTMLSelectElement).value = 'Campo 1';
    (nativeHost.querySelector('select[data-field="field0"]')! as web.HTMLSelectElement).dispatchEvent(web.Event('change', web.EventInit(bubbles: true)));
    expect((nativeHost.querySelector('select[data-field="field1"]')! as web.HTMLSelectElement).disabled, isFalse);
    (nativeHost.querySelector('select[data-field="field1"]')! as web.HTMLSelectElement).value = 'Campo 2';
    (nativeHost.querySelector('select[data-field="type1"]')! as web.HTMLSelectElement).value = 'Número';
    field('header').click();
    key('Enter');
    expect([for (var i = 0; i < editor.state.doc.childCount; i++) editor.state.doc.child(i).textContent], ['Nome,Valor', 'A,2', 'A,10', 'B,2']);
  });

  PMNode sortTableFixture({bool merged = false}) => schema.node('table', {
    'colWidths': [2400, 1800], 'word': {'tableLayout': 'fixed'},
  }, Fragment.from([
    for (final row in [
      ['Nome', 'Quantidade'], ['Banana', '10'], ['Abacate', '2'], ['Banana', '3'],
    ]) schema.node('tableRow', null, Fragment.from([
      for (var c = 0; c < row.length; c++) schema.node('tableCell',
        {'cell': {if (merged && row[0] == 'Nome' && c == 0) 'colspan': 2, 'background': '#ffeecc'}},
        Fragment.from(schema.node('paragraph', null, Fragment.from([
          schema.text(row[c], row[c] == '10' ? [schema.mark('bold')] : []),
        ])))),
    ])),
  ]));
  void openTableSort({String tabName = 'Tabela Layout'}) {
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == tabName) tab.click();
    }
    clickButton('Classificar');
  }
  void sortSelect(String field, String value) {
    final select = nativeHost.querySelector('select[data-field="$field"]')! as web.HTMLSelectElement;
    select.value = value;
    select.dispatchEvent(web.Event('change', web.EventInit(bubbles: true)));
  }
  PMNode formulaDocument() => schema.node('doc', null, Fragment.from(schema.node('table', null, Fragment.from([
    for (final row in [['Valor','Total'], ['10','2'], ['20','3'], ['','']])
      schema.node('tableRow', null, Fragment.from([
        for (final text in row) schema.node('tableCell', null, Fragment.from(schema.node('paragraph', null,
            text.isEmpty ? null : Fragment.from(schema.text(text)))))
      ]))
  ]))));
  void mountFormula() {
    mount(paragraphs: 1);
    editor.openDocument(formulaDocument());
    final cell = OfficeTableMap.of(editor.state.doc, 0).cellCovering(3, 0)!;
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, cell.pos + 2)));
  }
  void openFormula() {
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i)! as web.HTMLElement;
      if (tab.textContent == 'Tabela Layout') tab.click();
    }
    clickButton('Fórmula');
  }
  test('Fórmula table dialog inserts, edits, undoes and roundtrips a genuine Word field', () async {
    mountFormula();
    final original = editor.state.doc;
    openFormula();
    expect(field('formula').value, '=SUM(ABOVE)');
    field('format').value = '0,00';
    key('Enter');
    var f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom, f.resultTo), '30,00');
    openFormula();
    expect(field('formula').value, '=SUM(ABOVE)');
    expect(field('format').value, '0,00');
    field('formula').value = '=SUM(A2:A3)+B2*B3';
    key('Enter');
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom, f.resultTo), '36,00');
    final calculated = editor.state.doc;
    editor.runCommand('undo');
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom, f.resultTo), '30,00');
    editor.runCommand('undo');
    expect(editor.state.doc.eq(original), isTrue);
    editor.runCommand('redo'); editor.runCommand('redo');
    expect(editor.state.doc.eq(calculated), isTrue);
    final codec = OfficeDocxCodec(schema: schema);
    final reopened = PMNode.fromJSON(schema, codec.import(await editor.exportDocxAsync()).snapshot.body);
    f = officeFormulaFields(reopened).single;
    expect(f.expression, '=SUM(A2:A3)+B2*B3');
    expect(f.numberFormat, '0,00');
    expect(reopened.textBetween(f.resultFrom, f.resultTo), '36,00');
  });
  test('Fórmula custom pictures preserve Word currency and quoted text through DOCX', () async {
    mountFormula();
    openFormula();
    field('formula').value = '=-1234,56789';
    const picture = "R\$ #.##0,000;(R\$ #.##0,000);'zero'";
    field('format').value = picture;
    key('Enter');
    var f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), r'(R$ 1.234,568)');
    openFormula();
    expect(field('format').value, picture);
    field('formula').value = '=0'; key('Enter');
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), 'zero');
    editor.runCommand('undo');
    final reopened = PMNode.fromJSON(schema, OfficeDocxCodec(schema:schema).import(await editor.exportDocxAsync()).snapshot.body);
    f = officeFormulaFields(reopened).single;
    expect(f.numberFormat, picture);
    expect(reopened.textBetween(f.resultFrom,f.resultTo), r'(R$ 1.234,568)');
    openFormula();
    field('formula').value = '=1/8'; field('format').value = '0,0%'; key('Enter');
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), '0,1%');
  });
  test('Fórmula blank zero cache survives F9, undo, reopening and DOCX', () async {
    mountFormula();
    openFormula();
    field('formula').value = '=A2-10'; field('format').value = '0;(0);'; key('Enter');
    var f = officeFormulaFields(editor.state.doc).single;
    expect(f.resultFrom, f.resultTo);
    openFormula();
    expect(field('formula').value, '=A2-10');
    expect(field('format').value, '0;(0);'); key('Escape');
    final reopened = PMNode.fromJSON(schema, OfficeDocxCodec(schema:schema).import(await editor.exportDocxAsync()).snapshot.body);
    f = officeFormulaFields(reopened).single;
    expect(f.resultFrom, f.resultTo);
    final a2 = OfficeTableMap.of(editor.state.doc,0).cellCovering(1,0)!;
    editor.dispatch(editor.state.tr..insertText('12',a2.pos+2,a2.pos+4));
    f = officeFormulaFields(editor.state.doc).single;
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,f.resultFrom)));
    editor.view.focus(); key('F9');
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), '2');
    editor.runCommand('undo');
    f = officeFormulaFields(editor.state.doc).single;
    expect(f.resultFrom, f.resultTo);
    editor.runCommand('redo');
    editor.dispatch(editor.state.tr..insertText('10',a2.pos+2,a2.pos+4));
    f = officeFormulaFields(editor.state.doc).single;
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,f.resultFrom)));
    editor.view.focus(); key('F9');
    f = officeFormulaFields(editor.state.doc).single;
    expect(f.resultFrom, f.resultTo);
  });
  test('Fórmula invalid numeric picture leaves document and dialog intact', () {
    mountFormula();
    final original = editor.state.doc;
    openFormula();
    field('format').value = '0;0,0,0'; key('Enter');
    expect(nativeHost.querySelector('[role="dialog"]')!.textContent, contains('Formato de número inválido'));
    expect(editor.state.doc.eq(original), isTrue);
    key('Escape');
  });
  test('Fórmula whole row and column ranges survive dialog, F9, undo and DOCX', () async {
    mountFormula();
    openFormula();
    field('formula').value = '=SUM(A:A)+SUM(2:3)';
    field('format').value = '0,00';
    key('Enter');
    var f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), '65,00');
    final a2 = OfficeTableMap.of(editor.state.doc, 0).cellCovering(1,0)!;
    editor.dispatch(editor.state.tr..insertText('15', a2.pos+2, a2.pos+4));
    f = officeFormulaFields(editor.state.doc).single;
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,f.resultFrom)));
    editor.view.focus();
    expect(key('F9').defaultPrevented, isTrue);
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), '75,00');
    editor.runCommand('undo');
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), '65,00');
    editor.runCommand('redo');
    final reopened = PMNode.fromJSON(schema, OfficeDocxCodec(schema:schema).import(await editor.exportDocxAsync()).snapshot.body);
    f = officeFormulaFields(reopened).single;
    expect(f.expression, '=SUM(A:A)+SUM(2:3)');
    expect(reopened.textBetween(f.resultFrom,f.resultTo), '75,00');
  });
  test('Fórmula whole column includes newly inserted rows when updated', () {
    mountFormula();
    openFormula();
    field('formula').value = '=SUM(A:A)';
    key('Enter');
    tableInsertRow(editor.state, editor.dispatch, schema, above:true);
    final cell = OfficeTableMap.of(editor.state.doc,0).cellCovering(3,0)!;
    editor.dispatch(editor.state.tr..insertText('5',cell.pos+2));
    var f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), '30');
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,f.resultFrom)));
    editor.view.focus();
    expect(key('F9').defaultPrevented, isTrue);
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom,f.resultTo), '35');
    expect(f.expression, '=SUM(A:A)');
    expect(OfficeTableMap.of(editor.state.doc,0).rows, 5);
  });
  test('Fórmula invalid input and Escape preserve cell; function inserts at caret', () {
    mountFormula();
    final original = editor.state.doc;
    openFormula();
    field('formula').value = '=1/0';
    key('Enter');
    expect(nativeHost.querySelector('[role="dialog"]')!.textContent, contains('Divisão por zero'));
    expect(editor.state.doc.eq(original), isTrue);
    field('formula').value = '=1+';
    field('formula').setSelectionRange(3,3);
    sortSelect('function','SUM');
    expect(field('formula').value, '=1+SUM()');
    expect(field('formula').selectionStart, 7);
    expect(web.document.activeElement, field('formula'));
    field('formula').select();
    sortSelect('function', 'AVERAGE');
    expect(field('formula').value, '=AVERAGE()');
    expect(field('formula').selectionStart, 9);
    key('Escape');
    expect(editor.state.doc.eq(original), isTrue);
  });
  test('Fórmula F9 updates selected cache after input change and undo preserves field code', () {
    mountFormula();
    openFormula(); key('Enter');
    final input = OfficeTableMap.of(editor.state.doc, 0).cellCovering(1,0)!;
    editor.dispatch(editor.state.tr..insertText('15', input.pos+2, input.pos+4));
    var f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom, f.resultTo), '30');
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, f.resultFrom)));
    editor.view.focus();
    expect(key('F9').defaultPrevented, isTrue);
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom, f.resultTo), '35');
    expect(f.expression, '=SUM(ABOVE)');
    editor.runCommand('undo');
    f = officeFormulaFields(editor.state.doc).single;
    expect(editor.state.doc.textBetween(f.resultFrom, f.resultTo), '30');
    expect(OfficeTableMap.of(editor.state.doc, 0).cellCovering(1,0)!.node.textContent, '15');
  });
  test('Fórmula table selection F9 recalculates dependent fields and preserves formatting', () {
    mountFormula();
    editor.dispatch(editor.state.tr..setStoredMarks([schema.mark('bold')]));
    applyOfficeFormula(editor, '=SUM(ABOVE)', '0,00');
    final b4 = OfficeTableMap.of(editor.state.doc, 0).cellCovering(3,1)!;
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, b4.pos+2)));
    applyOfficeFormula(editor, '=A4*2', '0,00');
    final a2 = OfficeTableMap.of(editor.state.doc, 0).cellCovering(1,0)!;
    editor.dispatch(editor.state.tr..insertText('15', a2.pos+2, a2.pos+4));
    final cells = OfficeTableMap.of(editor.state.doc, 0).cells;
    editor.dispatch(editor.state.tr..setSelection(CellSelection.create(editor.state.doc,
        cells.first.pos, cells.last.pos, cells.map((c)=>c.pos).toList())));
    editor.view.focus();
    expect(key('F9').defaultPrevented, isTrue);
    final fields = officeFormulaFields(editor.state.doc);
    expect(fields.map((f)=>editor.state.doc.textBetween(f.resultFrom,f.resultTo)), ['35,00','70,00']);
    expect(editor.state.doc.nodeAt(fields.first.resultFrom)!.marks.any((m)=>m.type.name=='bold'), isTrue);
  });

  test('Classificar table sorts complete numeric rows with header, formatting, undo and DOCX', () async {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from(sortTableFixture())));
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    final original = editor.state.doc;
    openTableSort();
    expect(nativeHost.querySelector('[role="dialog"]')!.getAttribute('aria-label'), 'Classificar');
    expect(field('header').checked, isTrue);
    sortSelect('field0', 'Quantidade');
    expect((nativeHost.querySelector('select[data-field="type0"]')! as web.HTMLSelectElement).value, 'Número');
    key('Enter');
    final sorted = editor.state.doc;
    expect(sorted.firstChild!.children.map((row) => row.textContent), ['NomeQuantidade', 'Abacate2', 'Banana3', 'Banana10']);
    expect(sorted.firstChild!.attrs, original.firstChild!.attrs);
    expect(sorted.firstChild!.child(3).eq(original.firstChild!.child(1)), isTrue);
    expect(editor.state.selection, isA<CellSelection>());
    editor.runCommand('undo');
    expect(editor.state.doc.eq(original), isTrue);
    editor.runCommand('redo');
    expect(editor.state.doc.eq(sorted), isTrue);
    final reopened = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
    expect(reopened.firstChild!.children.map((row) => row.textContent), ['NomeQuantidade', 'Abacate2', 'Banana3', 'Banana10']);
    expect(reopened.firstChild!.child(3).child(1).firstChild!.firstChild!.marks.any((m) => m.type.name == 'bold'), isTrue);
    expect(reopened.firstChild!.attrs['colWidths'], [2400, 1800]);
  });
  test('Classificar table header toggle preserves columns, multi-key order and options cancellation', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from(sortTableFixture())));
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    openTableSort(tabName: 'Página Inicial');
    sortSelect('field0', 'Nome');
    sortSelect('field1', 'Quantidade');
    field('descending1').click();
    field('noHeader').click();
    expect((nativeHost.querySelector('select[data-field="field1"]')! as web.HTMLSelectElement).value, 'Coluna 2');
    field('header').click();
    expect((nativeHost.querySelector('select[data-field="field1"]')! as web.HTMLSelectElement).value, 'Quantidade');
    (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
    field('case').click();
    key('Escape');
    expect(field('descending1').checked, isTrue);
    key('Enter');
    expect(editor.state.doc.firstChild!.children.map((row) => row.textContent), ['NomeQuantidade', 'Abacate2', 'Banana10', 'Banana3']);
  });
  test('Classificar table selected middle rows preserves all surrounding rows and paragraphs', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from(schema.text('Antes'))),
      sortTableFixture(), schema.node('paragraph', null, Fragment.from(schema.text('Depois'))),
    ])));
    final tablePos = editor.state.doc.firstChild!.nodeSize;
    final map = OfficeTableMap.of(editor.state.doc, tablePos);
    final cells = map.cells.where((cell) => cell.row == 1 || cell.row == 2).toList();
    editor.dispatch(editor.state.tr..setSelection(CellSelection.create(editor.state.doc,
        cells.first.pos, cells.last.pos, cells.map((cell) => cell.pos).toList())));
    final original = editor.state.doc;
    openTableSort();
    expect(field('header').disabled, isTrue);
    expect(field('noHeader').checked, isTrue);
    sortSelect('field0', 'Coluna 2');
    key('Enter');
    expect(editor.state.doc.child(1).children.map((row) => row.textContent), ['NomeQuantidade', 'Abacate2', 'Banana10', 'Banana3']);
    expect(editor.state.doc.firstChild!.eq(original.firstChild!), isTrue);
    expect(editor.state.doc.lastChild!.eq(original.lastChild!), isTrue);
    editor.runCommand('undo');
    expect(editor.state.doc.eq(original), isTrue);
    expect((editor.state.selection as CellSelection).cellPositions, cells.map((cell) => cell.pos));
  });
  test('Classificar table without header reprojects positional typography and preserves direct marks', () async {
    mount(paragraphs: 1);
    final bytes = conditionalTableTextFixture();
    final imported = OfficeDocxCodec(schema: schema).import(bytes);
    editor.openDocument(PMNode.fromJSON(schema, imported.snapshot.body),
        sourceDocxBytes: bytes, sourceMap: imported.snapshot.sourceMap);
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    final original = editor.state.doc;
    final firstStyle = original.firstChild!.child(0).child(0).firstChild!.attrs['style'];
    openTableSort();
    field('noHeader').click();
    field('descending0').click();
    key('Enter');
    final sorted = editor.state.doc;
    expect(sorted.firstChild!.child(0).child(0).textContent, original.firstChild!.lastChild!.child(0).textContent);
    expect(sorted.firstChild!.child(0).child(0).firstChild!.attrs['style'], firstStyle);
    final direct = sorted.firstChild!.lastChild!.child(1).firstChild!.firstChild!;
    expect(direct.text, 'Exceção direta');
    expect(direct.marks.any((m) => m.type.name == 'bold'), isFalse);
    editor.runCommand('undo');
    expect(editor.state.doc.eq(original), isTrue);
    editor.runCommand('redo');
    expect(editor.state.doc.eq(sorted), isTrue);
    final reopened = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
    expect(reopened.firstChild!.child(0).child(0).textContent, sorted.firstChild!.child(0).child(0).textContent);
    expect(reopened.firstChild!.lastChild!.child(1).textContent, 'Exceção direta');
  });

  for (final only in [true, false]) {
    test('Classificar column-only=$only preserves scope, formatting, history and DOCX', () async {
      mount(paragraphs: 1);
      editor.openDocument(schema.node('doc', null, Fragment.from(sortTableFixture())));
      final map = OfficeTableMap.of(editor.state.doc, 0);
      editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc,
          map.cells.firstWhere((cell) => cell.column == 1).pos + 2)));
      selectTableColumn(editor.state, editor.dispatch);
      final original = editor.state.doc;
      openTableSort();
      expect((nativeHost.querySelector('select[data-field="field0"]')! as web.HTMLSelectElement).value, 'Quantidade');
      expect((nativeHost.querySelector('select[data-field="type0"]')! as web.HTMLSelectElement).value, 'Número');
      if (only) sortSelect('field0', 'Nome'); // Outside the selected strip.
      (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
      expect(field('onlyColumns').disabled, isFalse);
      expect(field('onlyColumns').checked, isFalse);
      if (only) field('onlyColumns').click();
      key('Enter');
      final options = nativeHost.querySelectorAll('select[data-field="field0"] option');
      expect(options.length, only ? 1 : 2);
      expect((nativeHost.querySelector('select[data-field="type0"]')! as web.HTMLSelectElement).value, 'Número');
      key('Enter');
      final sorted = editor.state.doc;
      final texts = only ? ['NomeQuantidade', 'Banana2', 'Abacate3', 'Banana10']
          : ['NomeQuantidade', 'Abacate2', 'Banana3', 'Banana10'];
      expect(sorted.firstChild!.children.map((row) => row.textContent), texts);
      expect(sorted.firstChild!.child(3).child(1).eq(original.firstChild!.child(1).child(1)), isTrue);
      final selected = editor.state.selection as CellSelection;
      expect(selected.cellPositions.length, 4);
      final sortedMap = OfficeTableMap.of(sorted, 0);
      expect(selected.cellPositions.every((pos) => sortedMap.cellAt(pos)!.column == 1), isTrue);
      editor.runCommand('undo');
      expect(editor.state.doc.eq(original), isTrue);
      editor.runCommand('redo');
      expect(editor.state.doc.eq(sorted), isTrue);
      final reopened = PMNode.fromJSON(schema, OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync()).snapshot.body);
      expect(reopened.firstChild!.children.map((row) => row.textContent), texts);
      expect(reopened.firstChild!.child(3).child(1).firstChild!.firstChild!.marks.any((m) => m.type.name == 'bold'), isTrue);
    });
  }
  test('Classificar column-only cancel discards option and leaves original selection intact', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from(sortTableFixture())));
    final map = OfficeTableMap.of(editor.state.doc, 0);
    final cells = map.cells.where((cell) => cell.column == 1).toList();
    editor.dispatch(editor.state.tr..setSelection(CellSelection.create(editor.state.doc,
        cells.first.pos, cells.last.pos, cells.map((cell) => cell.pos).toList())));
    final original = editor.state.doc;
    openTableSort();
    (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
    field('onlyColumns').click();
    key('Escape');
    (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
    expect(field('onlyColumns').checked, isFalse);
    key('Escape');
    key('Escape');
    expect(editor.state.doc.eq(original), isTrue);
    expect((editor.state.selection as CellSelection).cellPositions, cells.map((cell) => cell.pos));
  });
  test('Classificar column-only is disabled with caret and enabled for partial column rectangle', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from(sortTableFixture())));
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    openTableSort();
    (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
    expect(field('onlyColumns').disabled, isTrue);
    key('Escape'); key('Escape');
    final map = OfficeTableMap.of(editor.state.doc, 0);
    final cells = map.cells.where((cell) => cell.column == 1 && cell.row > 0 && cell.row < 3).toList();
    editor.dispatch(editor.state.tr..setSelection(CellSelection.create(editor.state.doc,
        cells.first.pos, cells.last.pos, cells.map((cell) => cell.pos).toList())));
    openTableSort();
    (nativeHost.querySelector('button[data-field="options"]')! as web.HTMLElement).click();
    expect(field('onlyColumns').disabled, isFalse);
    field('onlyColumns').click(); key('Enter'); key('Enter');
    expect(editor.state.doc.firstChild!.children.map((row) => row.textContent), ['NomeQuantidade', 'Banana2', 'Abacate10', 'Banana3']);
    expect((editor.state.selection as CellSelection).cellPositions.length, 2);
  });

  test('Classificar merged table shows Word warning and leaves document untouched', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from(sortTableFixture(merged: true))));
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 4)));
    final original = editor.state.doc;
    openTableSort();
    expect(nativeHost.querySelector('[role="dialog"]')!.textContent, contains('Não é possível classificar uma tabela que contém células mescladas.'));
    expect(nativeHost.querySelector('select[data-field="field0"]'), isNull);
    clickButton('OK');
    expect(editor.state.doc.eq(original), isTrue);
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
  });

  test('Classificar selected paragraphs does not move surrounding text', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      for (final text in ['Início', 'Z', 'A', 'Fim']) schema.node('paragraph', null, Fragment.from([schema.text(text)])),
    ])));
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 9, 15)));
    clickButton('Classificar');
    key('Enter');
    expect([for (var i = 0; i < editor.state.doc.childCount; i++) editor.state.doc.child(i).textContent], ['Início', 'A', 'Z', 'Fim']);
  });

  for (final level in [1, 2, 3]) {
    test('Adicionar Texto level=$level updates TOC, undo and DOCX', () async {
      mount(paragraphs: 1);
      editor.openDocument(schema.node('doc', null, Fragment.from([
        schema.node('paragraph'),
        schema.node('paragraph', null, Fragment.from([
          schema.text('Texto do sumário', [schema.marks['italic']!.create()]),
        ])),
      ])));
      editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 3)));
      final original = editor.state.doc;
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      (List.generate(tabs.length, (i) => tabs.item(i))
          .firstWhere((e) => e!.textContent == 'Referências') as web.HTMLElement).click();
      clickButton('Adicionar Texto');
      expect(nativeHost.querySelector('.dq-office-menu-item-checked')!.getAttribute('aria-label'), 'Não Mostrar no Sumário');
      for (var i = 0; i < level; i++) key('ArrowDown');
      key('Enter');
      final heading = editor.state.doc.child(1);
      expect(heading.type.name, 'heading');
      expect(heading.attrs['level'], level);
      expect(heading.textContent, 'Texto do sumário');
      expect(heading.firstChild!.marks.any((m) => m.type.name == 'italic'), isTrue);
      final included = editor.state.doc;
      editor.runCommand('undo');
      expect(editor.state.doc.eq(original), isTrue);
      editor.runCommand('redo');
      expect(editor.state.doc.eq(included), isTrue);
      final imported = OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync());
      final reopened = PMNode.fromJSON(schema, imported.snapshot.body);
      expect(reopened.child(1).type.name, 'heading');
      expect(reopened.child(1).attrs['level'], level);
      clickButton('Adicionar Texto');
      expect(nativeHost.querySelector('.dq-office-menu-item-checked')!.getAttribute('aria-label'), 'Nível $level');
      (nativeHost.querySelector('[aria-label="Não Mostrar no Sumário"]')! as web.HTMLElement).click();
      expect(editor.state.doc.child(1).type.name, 'paragraph');
      expect(editor.state.doc.child(1).textContent, 'Texto do sumário');
      final removed = OfficeDocxCodec(schema: schema).import(await editor.exportDocxAsync());
      expect(PMNode.fromJSON(schema, removed.snapshot.body).child(1).type.name, 'paragraph');
      editor.runCommand('undo');
      expect(editor.state.doc.eq(included), isTrue);
      editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1)));
      insertOfficeToc(editor);
      final range = officeTableOfContents(editor.state.doc).single;
      expect(editor.state.doc.textBetween(range.from, range.to), contains('Texto do sumário'));
    });
  }

  for (final level in [1, 2, 3]) {
    test('Adicionar Texto preserves custom styles at level $level and on removal', () async {
      mount(paragraphs: 1);
      final catalog = OfficeStyleCatalog.newDocument();
      catalog.upsert(const OfficeStyleDefinition(
        id: 'EstiloAuditoria', name: 'Estilo Auditoria', type: 'paragraph',
        basedOn: 'Normal',
        formatting: OfficeStyleFormatting(family: 'Arial', sizePt: 12, bold: false),
        preview: OfficeStylePreview(italic: true),
      ));
      editor.openDocument(schema.node('doc', null, Fragment.from([
        schema.node('paragraph'),
        schema.node('paragraph', {
          'word': {'styleId': 'EstiloAuditoria'},
          'style': {'family': 'Arial', 'sizePt': 12, 'bold': false, 'indentTwips': 360},
        }, Fragment.from([schema.text('Texto personalizado', [schema.marks['italic']!.create()])])),
      ])), styleCatalog: catalog);
      editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 3)));
      final original = editor.state.doc;
      ribbon_actions.applyTocHeadingLevel(editor, level);
      final included = editor.state.doc;
      final block = included.child(1);
      expect(block.attrs['word']['styleId'], 'EstiloAuditoria');
      expect(block.attrs['word']['outlineLvl'], level - 1);
      expect(block.attrs['style'], original.child(1).attrs['style']);
      expect(block.content.eq(original.child(1).content), isTrue);
      expect(officeOutlineLevelOf(block), level);
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      (List.generate(tabs.length, (i) => tabs.item(i))
          .firstWhere((e) => e!.textContent == 'Referências') as web.HTMLElement).click();
      clickButton('Adicionar Texto');
      expect(nativeHost.querySelector('.dq-office-menu-item-checked')!.getAttribute('aria-label'), 'Nível $level');
      (nativeHost.querySelector('[aria-label="Não Mostrar no Sumário"]')! as web.HTMLElement).click();
      expect(officeOutlineLevelOf(editor.state.doc.child(1)), 0);
      expect(editor.state.doc.child(1).attrs['word']['styleId'], 'EstiloAuditoria');
      expect(editor.state.doc.child(1).content.eq(original.child(1).content), isTrue);
      final codec = OfficeDocxCodec(schema: schema);
      final excludedDoc = PMNode.fromJSON(schema, codec.import(await editor.exportDocxAsync()).snapshot.body);
      expect(officeOutlineLevelOf(excludedDoc.child(1)), 0);
      expect(excludedDoc.child(1).attrs['word']['styleId'], 'EstiloAuditoria');
      editor.runCommand('undo');
      expect(editor.state.doc.eq(included), isTrue);
      editor.runCommand('undo');
      expect(editor.state.doc.eq(original), isTrue);
      editor.runCommand('redo');
      expect(editor.state.doc.eq(included), isTrue);
      final reopened = PMNode.fromJSON(schema, codec.import(await editor.exportDocxAsync()).snapshot.body);
      expect(officeOutlineLevelOf(reopened.child(1)), level);
      expect(reopened.child(1).attrs['word']['styleId'], 'EstiloAuditoria');
      expect(reopened.child(1).firstChild!.marks.any((m) => m.type.name == 'italic'), isTrue);
      editor.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, 1)));
      insertOfficeToc(editor);
      final range = officeTableOfContents(editor.state.doc).single;
      expect(editor.state.doc.textBetween(range.from, range.to), contains('Texto personalizado'));
    });
  }

  test('Adicionar Texto preserves custom style inside mixed selection in one undo', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([schema.text('Normal')])),
      schema.node('paragraph', {'word': {'styleId': 'EstiloAuditoria'}}, Fragment.from([schema.text('Personalizado')])),
    ])));
    editor.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    final original = editor.state.doc;
    ribbon_actions.applyTocHeadingLevel(editor, 2);
    expect(editor.state.doc.firstChild!.attrs['word']['styleId'], 'Heading2');
    expect(editor.state.doc.child(1).attrs['word']['styleId'], 'EstiloAuditoria');
    expect(officeOutlineLevelOf(editor.state.doc.child(1)), 2);
    editor.runCommand('undo');
    expect(editor.state.doc.eq(original), isTrue);
  });

  test('Adicionar Texto applies to a mixed paragraph selection in one undo', () {
    mount(paragraphs: 2);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('heading', {'level': 1}, Fragment.from([schema.text('Primeiro')])),
      schema.node('paragraph', null, Fragment.from([schema.text('Segundo')])),
    ])));
    editor.dispatch(editor.state.tr..setSelection(AllSelection(editor.state.doc)));
    final original = editor.state.doc;
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    (List.generate(tabs.length, (i) => tabs.item(i))
        .firstWhere((e) => e!.textContent == 'Referências') as web.HTMLElement).click();
    clickButton('Adicionar Texto');
    expect(nativeHost.querySelector('.dq-office-menu-item-checked'), isNull);
    (nativeHost.querySelector('[aria-label="Nível 3"]')! as web.HTMLElement).click();
    expect(editor.state.doc.child(0).attrs['level'], 3);
    expect(editor.state.doc.child(1).attrs['level'], 3);
    editor.runCommand('undo');
    expect(editor.state.doc.eq(original), isTrue);
  });

  for (final missing in [false, true]) {
    test('Adicionar Texto resolves localized or missing styles missing=$missing', () {
      mount(paragraphs: 1);
      final saved = OfficeStyleCatalog.newDocument().toHistoryJson();
      final styles = (saved['styles'] as List).cast<Map>();
      if (missing) {
        styles.removeWhere((style) => style['id'] != 'Normal');
      } else {
        for (final style in styles) {
          if (style['id'] == 'Heading2') style['id'] = 'Ttulo2';
        }
      }
      saved['styles'] = styles;
      editor.openDocument(editor.state.doc, styleCatalog: OfficeStyleCatalog.fromHistoryJson(saved));
      final before = editor.state.doc;
      ribbon_actions.applyTocHeadingLevel(editor, 2);
      expect(editor.state.doc.firstChild!.attrs['word']['styleId'], missing ? 'Heading2' : 'Ttulo2');
      expect(editor.state.doc.firstChild!.attrs['level'], 2);
      editor.runCommand('undo');
      expect(editor.state.doc.eq(before), isTrue);
      if (missing) expect(editor.styleCatalog!['Heading2'], isNull);
      editor.runCommand('redo');
      expect(editor.state.doc.firstChild!.attrs['level'], 2);
    });
  }

  test('sumário na ribbon atualiza por F9 e desfaz em uma etapa', () {
    tocDocument();
    final original = editor.state.doc;
    final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    (List.generate(tabs.length, (i) => tabs.item(i))
        .firstWhere((e) => e!.textContent == 'Referências') as web.HTMLElement).click();
    expect((nativeHost.querySelector('button[title="Atualizar Sumário"]')!
        as web.HTMLButtonElement).disabled, isTrue);
    clickButton('Sumário');
    (nativeHost.querySelector('[role="menuitem"]')! as web.HTMLElement).click();
    final range = officeTableOfContents(editor.state.doc).single;
    expect(editor.state.doc.textBetween(range.from, range.to), contains('Detalhes\t2'));
    final inserted = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, range.from + 4)));
    editor.view.focus();
    expect(key('F9').defaultPrevented, isTrue);
    expect(nativeHost.querySelector('[role="dialog"]')!.getAttribute('aria-label'), 'Atualizar Sumário');
    expect(field('pagesOnly').checked, isTrue);
    key('Escape');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
    key('z', ctrl: true);
    expect(editor.state.doc.eq(original), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.eq(inserted), isTrue);
    editor.view.dispatch(editor.state.tr..setSelection(Selection.atEnd(editor.state.doc)));
    editor.view.focus();
    expect(key('F9').defaultPrevented, isFalse, reason: 'F9 fora do campo não atualiza um sumário distante');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
  });

  test('sumário preserva visual e links após DOCX e navega por Ctrl+clique', () async {
    tocDocument();
    insertOfficeToc(editor);
    editor.openDocument(PMNode.fromJSON(schema,
        OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot.body));
    final link = nativeHost.querySelector('.dq-office-toc-result [data-link]')!;
    expect(web.window.getComputedStyle(link).textDecorationLine, 'none');
    final nodes = nativeHost.querySelectorAll('.dq-office-toc-result [data-link]');
    final links = List.generate(nodes.length, (i) => nodes.item(i)! as web.Element);
    final details = links.firstWhere((e) => e.textContent == 'Detalhes');
    final href = details.getAttribute('data-link');
    final event = web.MouseEvent('click', web.MouseEventInit(bubbles: true, cancelable: true, ctrlKey: true));
    details.dispatchEvent(event);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(event.defaultPrevented, isTrue);
    expect(editor.state.selection.fromRes.parent.textContent, 'Detalhes');
    expect(editor.pageGraph.positionMap.pageOf(editor.state.selection.from), 1);
    expect(href, startsWith('#_TocDq'));
    expect(nativeHost.querySelector('.dq-office-toc-result'), isNotNull,
        reason: 'a classe sobrevive à projeção disparada pela seleção');
  });

  test('sumário personalizado sem páginas respeita níveis e cancelar', () {
    tocDocument();
    final original = editor.state.doc;
    openCustomTocDialog(editor);
    field('levels').value = '1';
    field('pages').checked = false;
    (nativeHost.querySelector('[aria-label="Cancelar"]')! as web.HTMLElement).click();
    expect(editor.state.doc.eq(original), isTrue);
    openCustomTocDialog(editor);
    field('levels').value = '1';
    field('pages').checked = false;
    (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement).click();
    final range = officeTableOfContents(editor.state.doc).single;
    expect(range.options.pageNumbers, isFalse);
    expect(range.options.levels, 1);
    expect(editor.state.doc.textBetween(range.from, range.to), 'Introdução');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
  });

  test('sumário oferece Atualizar Campo no contexto e preserva foco do diálogo', () {
    tocDocument();
    insertOfficeToc(editor);
    final range = officeTableOfContents(editor.state.doc).single;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(editor.state.doc, range.from + 4)));
    editor.view.focus();
    nativeHost.querySelector('.dq-office-toc-result')!.dispatchEvent(
        web.MouseEvent('contextmenu', web.MouseEventInit(bubbles: true, cancelable: true, clientX: 100, clientY: 150)));
    final items = nativeHost.querySelectorAll('[role="menuitem"]');
    final update = List.generate(items.length, (i) => items.item(i)! as web.HTMLElement)
        .firstWhere((e) => e.textContent!.contains('Atualizar Campo'));
    update.click();
    expect(nativeHost.querySelectorAll('[role="dialog"]').length, 1);
    expect(key('F9').defaultPrevented, isFalse);
    expect(nativeHost.querySelectorAll('[role="dialog"]').length, 1);
    key('Escape');
    expect(editor.state.selection.from, range.from + 4);
  });

  test('Ctrl+Z e Ctrl+Y restauram definição e parágrafos do estilo', () {
    mount();
    openModifyStyleDialog(editor, 'Normal');
    field('size').value = '16';
    (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement)
        .click();
    expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 16);
    editor.view.focus();
    key('z', ctrl: true);
    expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 12);
    final saved = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
    expect(
        OfficeStyleCatalog.fromSnapshot(saved.snapshot)!['Normal']!
            .formatting
            .sizePt,
        12);
    openModifyStyleDialog(editor, 'Normal');
    expect(field('size').value, '12');
    (nativeHost.querySelector('[aria-label="Cancelar"]')! as web.HTMLElement)
        .click();
    editor.view.focus();
    key('y', ctrl: true);
    expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 16);
    expect((editor.state.doc.firstChild!.attrs['style'] as Map)['sizePt'], 16);
  });

  test('estilo atualiza cabeçalho e rodapé na tela e pelo undo global', () {
    mount();
    final region = schema.node(
        'doc',
        null,
        Fragment.from([
          schema.node('paragraph', {'align': 'center'},
              Fragment.from([schema.text('Região centralizada')]))
        ]));
    editor.openDocument(editor.state.doc, header: region, footer: region);
    void check(num points) {
      for (final region in ['header', 'footer']) {
        final element =
            nativeHost.querySelector('.dq-office-$region .dq-office-run')!;
        expect(element.textContent, 'Região centralizada');
        expect(
            double.parse(web.window
                .getComputedStyle(element)
                .fontSize
                .replaceAll('px', '')),
            closeTo(points * 96 / 72, 0.1));
        final bounds = element.getBoundingClientRect();
        final page = nativeHost
            .querySelector('.dq-office-page')!
            .getBoundingClientRect();
        expect((bounds.left + bounds.right) / 2,
            closeTo((page.left + page.right) / 2, 1));
      }
    }

    check(12);
    openModifyStyleDialog(editor, 'Normal');
    field('size').value = '15';
    (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement)
        .click();
    check(15);
    editor.view.focus();
    key('z', ctrl: true);
    check(12);
    key('y', ctrl: true);
    check(15);
    editor.headerFooter.enter(header: true, pageIndex: 0);
    openModifyStyleDialog(editor, 'Normal');
    field('size').value = '18';
    (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement)
        .click();
    final live =
        nativeHost.querySelector('.dq-office-hf-surface .dq-office-run')!;
    expect(web.window.getComputedStyle(live).fontSize, '24px');
    expect(editor.headerFooter.isActive, isTrue);
    editor.headerFooter.exit();
    check(18);
  });

  for (final header in [true, false]) {
    test(
        'Ctrl+Z/Ctrl+Y continuam após reabrir ${header ? 'cabeçalho' : 'rodapé'}',
        () {
      mount();
      final region = schema.node(
          'doc',
          null,
          Fragment.from([
            schema.node(
                'paragraph', null, Fragment.from([schema.text('original')]))
          ]));
      editor.openDocument(editor.state.doc, header: region, footer: region);
      final body = editor.state.doc;
      editor.headerFooter.enter(header: header, pageIndex: 0);
      web.document.activeElement!.dispatchEvent(web.InputEvent(
          'beforeinput',
          web.InputEventInit(
              bubbles: true,
              cancelable: true,
              inputType: 'insertText',
              data: 'novo ')));
      editor.headerFooter.exit();
      editor.headerFooter.enter(header: header, pageIndex: 0);
      expect(editor.activeView.state.doc.textContent, 'novo original');
      key('z', ctrl: true);
      expect(editor.activeView.state.doc.textContent, 'original');
      editor.headerFooter.exit();
      editor.headerFooter.enter(header: header, pageIndex: 0);
      key('y', ctrl: true);
      expect(editor.activeView.state.doc.textContent, 'novo original');
      expect(editor.state.doc.eq(body), isTrue);
      final surface = nativeHost.querySelector('.dq-office-hf-surface')!;
      expect(surface.contains(web.window.getSelection()!.anchorNode), isTrue);
    });
  }

  test('atalhos percorrem corpo e cabeçalho em ordem sem refocar entre eventos',
      () {
    mount(paragraphs: 100);
    nativeHost.style.height = '650px';
    void type(String text) =>
        web.document.activeElement!.dispatchEvent(web.InputEvent(
            'beforeinput',
            web.InputEventInit(
                bubbles: true,
                cancelable: true,
                inputType: 'insertText',
                data: text)));
    editor.view.focus();
    type('corpo novo ');
    editor.headerFooter.enter(header: true, pageIndex: 0);
    type('cabeçalho novo');
    editor.headerFooter.exit();
    editor.view.focus();
    key('z', ctrl: true);
    expect(editor.headerFooter.isActive, isTrue);
    expect(editor.activeView.state.doc.textContent, '');
    key('z', ctrl: true);
    expect(editor.headerFooter.isActive, isFalse);
    expect(editor.state.doc.textContent, isNot(contains('corpo novo')));
    key('y', ctrl: true);
    expect(editor.state.doc.textContent, contains('corpo novo'));
    key('z', ctrl: true, shift: true);
    expect(editor.headerFooter.isActive, isTrue);
    expect(editor.activeView.state.doc.textContent, 'cabeçalho novo');
    final run = nativeHost
        .querySelector('.dq-office-hf-surface .dq-office-run')!
        .getBoundingClientRect();
    final canvas =
        nativeHost.querySelector('.dq-office-canvas')!.getBoundingClientRect();
    expect(run.top, greaterThanOrEqualTo(canvas.top));
    expect(run.bottom, lessThanOrEqualTo(canvas.bottom));
    expect(
        nativeHost
            .querySelector('.dq-office-hf-surface')!
            .contains(web.window.getSelection()!.anchorNode),
        isTrue);
  });

  test(
      'desfazer estilo a partir do cabeçalho mantém os próximos atalhos ativos',
      () {
    mount();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    editor.activeView
        .dispatch(editor.activeView.state.tr..insertText('cabeçalho'));
    openModifyStyleDialog(editor, 'Normal');
    field('size').value = '18';
    (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement)
        .click();
    key('z', ctrl: true);
    expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 12);
    key('z', ctrl: true);
    expect(editor.regionForPage(0, isHeader: true).doc!.textContent, '');
    key('y', ctrl: true);
    expect(
        editor.regionForPage(0, isHeader: true).doc!.textContent, 'cabeçalho');
    key('y', ctrl: true);
    expect(editor.styleCatalog!['Normal']!.formatting.sizePt, 18);
  });

  test('listas do diálogo gravam fonte, base, alinhamento e entrelinha', () {
    mount();
    openCreateStyleDialog(editor);
    input(field('name'), 'Corpo novo');
    void select(String name, String value) {
      final control = nativeHost.querySelector('select[data-field="$name"]')!
          as web.HTMLSelectElement;
      control.value = value;
      control.dispatchEvent(web.Event('change', web.EventInit(bubbles: true)));
    }

    select('family', 'Verdana');
    select('basedOn', 'Normal');
    select('align', 'Centralizado');
    select('lineSpacing', 'Duplo');
    field('size').value = '15';
    (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement)
        .click();
    final definition = editor.styleCatalog!['Corponovo']!;
    expect(definition.formatting.family, 'Verdana');
    expect(definition.basedOn, 'Normal');
    expect(definition.formatting.align, 'center');
    expect(definition.formatting.lineTwips, 480);
    final result = OfficeDocxCodec(schema: schema).import(editor.exportDocx());
    final saved =
        OfficeStyleCatalog.fromSnapshot(result.snapshot)!['Corponovo']!;
    expect(saved.formatting.family, 'Verdana');
    expect(saved.formatting.align, 'center');
    expect(saved.formatting.sizePt, 15);
    expect(saved.formatting.lineTwips, 480);
    expect(saved.basedOn, 'Normal');
    openModifyStyleDialog(editor, 'Corponovo');
    final family = host
        .querySelectorAll('select')
        .firstWhere((e) => e.getAttribute('data-field') == 'family');
    family.value = 'Cambria';
    expect(
        (nativeHost.querySelector('select[data-field="family"]')!
                as web.HTMLSelectElement)
            .value,
        'Cambria');
  });

  test('trocar variante mantém foco na região e DOCX reabre com texto e flags',
      () async {
    mount();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    editor.activeView
        .dispatch(editor.activeView.state.tr..insertText('Cabeçalho padrão'));
    (nativeHost.querySelector('.dq-office-hf-titlepage')! as web.HTMLElement)
        .click();
    expect(editor.headerFooter.regionRef!.variant, 'first');
    expect(editor.activeView.state.doc.textContent, isEmpty);
    final surface = nativeHost.querySelector('.dq-office-hf-surface')!;
    expect(surface.contains(web.document.activeElement), isTrue);
    editor.activeView
        .dispatch(editor.activeView.state.tr..insertText('Primeira página'));
    (nativeHost.querySelector('.dq-office-hf-evenodd')! as web.HTMLElement)
        .click();
    expect(editor.activeView.state.doc.textContent, 'Primeira página');
    editor.headerFooter.goTo(header: false);
    editor.activeView
        .dispatch(editor.activeView.state.tr..insertText('Rodapé da primeira'));
    // Save while the header/footer editing session is still active.
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = await editor.exportDocxAsync();
    final snapshot = codec.import(bytes).snapshot;
    final headers = OfficeDocxCodec.regionVariantsOf(snapshot.headers, schema);
    final footers = OfficeDocxCodec.regionVariantsOf(snapshot.footers, schema);
    expect(headers['default']!.textContent, 'Cabeçalho padrão');
    expect(headers['first']!.textContent, 'Primeira página');
    expect(footers['first']!.textContent, 'Rodapé da primeira');
    editor.openDocument(PMNode.fromJSON(schema, snapshot.body),
        setup: OfficeDocxCodec.pageSetupOf(snapshot),
        sourceDocxBytes: bytes,
        sourceMap: snapshot.sourceMap,
        headerVariants: headers,
        footerVariants: footers,
        titlePage: OfficeDocxCodec.titlePageOf(snapshot),
        evenAndOddHeaders: OfficeDocxCodec.evenAndOddHeadersOf(snapshot));
    expect(nativeHost.querySelector('.dq-office-header')!.textContent,
        'Primeira página');
    expect(nativeHost.querySelector('.dq-office-footer')!.textContent,
        'Rodapé da primeira');
    editor.headerFooter.enter(header: true, pageIndex: 0);
    expect(editor.titlePage, isTrue);
    expect(editor.evenAndOddHeaders, isTrue);
    (nativeHost.querySelector('.dq-office-hf-titlepage')! as web.HTMLElement)
        .click();
    expect(editor.activeView.state.doc.textContent, 'Cabeçalho padrão');
  });

  for (final tabCase in [('Arquivo', 5), ('Design', 3)]) {
    test(
        '${tabCase.$1} carrega glifos e mantém rótulos visíveis sem sobreposição',
        () async {
      mount();
      final tabs = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs.item(i)! as web.HTMLElement;
        if (tab.textContent == tabCase.$1) tab.click();
      }
      await web.document.fonts.load('28px "Quill Icons"').toDart;
      expect(web.document.fonts.check('28px "Quill Icons"'), isTrue);
      final buttons =
          nativeHost.querySelectorAll('.dq-office-ribbon-group .dq-office-btn');
      expect(buttons.length, tabCase.$2);
      for (final width in [560, 1100]) {
        nativeHost.style.width = '${width}px';
        double? previousRight;
        double? previousTop;
        for (var i = 0; i < buttons.length; i++) {
          final button = buttons.item(i)! as web.HTMLElement;
          final icon = button.querySelector('.dq-icon')!;
          final label = button.querySelector('.dq-office-btn-text')!;
          final glyph = web.window.getComputedStyle(icon, '::before').content;
          expect(glyph, isNot(anyOf('none', 'normal', '""')));
          final bounds = button.getBoundingClientRect();
          final iconBounds = icon.getBoundingClientRect();
          final labelBounds = label.getBoundingClientRect();
          expect(iconBounds.width, 28);
          expect(iconBounds.height, 28);
          expect(labelBounds.width, greaterThan(0));
          expect(labelBounds.height, greaterThan(0));
          expect(iconBounds.bottom, lessThanOrEqualTo(labelBounds.top));
          expect(labelBounds.left, greaterThanOrEqualTo(bounds.left));
          expect(labelBounds.right, lessThanOrEqualTo(bounds.right));
          expect(labelBounds.bottom, lessThanOrEqualTo(bounds.bottom));
          if (previousRight != null) {
            expect(bounds.left, greaterThanOrEqualTo(previousRight));
            expect(bounds.top, previousTop);
          }
          previousRight = bounds.right;
          previousTop = bounds.top;
          expect(button.getAttribute('aria-label'), isNotEmpty);
        }
      }
    });
  }

  test('busca mantém foco e caret ao digitar, navegar e reprojetar', () async {
    mount(paragraphs: 120);
    final before = editor.state.doc;
    officeFindPanel(editor).open();
    final query = field('find');
    for (final value in ['a', 'al', 'alf', 'alfa']) {
      input(query, value);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(web.document.activeElement, query);
      expect(query.selectionStart, value.length);
      expect(query.selectionEnd, value.length);
    }
    expect(officeFindPanel(editor).matches, hasLength(240));
    key('Enter');
    expect(officeFindPanel(editor).currentIndex, 1);
    expect(web.document.activeElement, query);
    key('Enter', shift: true);
    expect(officeFindPanel(editor).currentIndex, 0);
    // A paginação/rolagem posterior à consulta também escreve seleção.
    editor.setZoom(1.2);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(web.document.activeElement, query);
    expect(editor.state.doc, same(before));
    key('Escape');
    expect(officeFindPanel(editor).isOpen, isFalse);
    expect((web.document.activeElement as web.HTMLElement).isContentEditable,
        isTrue);
  });

  test('navegação mantém painel, geometria e busca ao trocar abas', () async {
    mount(paragraphs: 120);
    final before = editor.state.doc;
    nativeHost.style.height = '700px';
    final pane = officeFindPanel(editor);
    pane.openNavigation();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final canvas = nativeHost.querySelector('.dq-office-canvas')!;
    final ruler = nativeHost.querySelector('.dq-office-ruler-wrap')!;
    final nav = nativeHost.querySelector('.dq-office-navigation')!;
    expect(canvas.getBoundingClientRect().left,
        closeTo(nav.getBoundingClientRect().right, 1));
    expect(ruler.getBoundingClientRect().left,
        closeTo(canvas.getBoundingClientRect().left, 1));
    expect(
        nativeHost
            .querySelectorAll('.dq-office-navigation-preview .dq-office-page')
            .length,
        greaterThan(0));
    pane.navigation.goToPage(1);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(canvas.scrollTop, greaterThan(100));
    expect(editor.view.visiblePageIndex, 1);
    pane.open();
    input(field('find'), 'alfa');
    expect(nativeHost.querySelectorAll('.dq-office-find-result').length, 50);
    (nativeHost.querySelector('.dq-office-find-result')! as web.HTMLElement)
        .click();
    expect(editor.state.selection.empty, isFalse);
    (nativeHost.querySelectorAll('.dq-office-ribbon-tab').item(4)
            as web.HTMLElement)
        .click();
    expect(pane.isOpen, isTrue);
    expect(field('find').value, 'alfa');
    pane.close();
    expect(nativeHost.classList.contains('dq-office-app-nav'), isFalse);
    expect(editor.state.doc, same(before));
  });

  test('mapa de títulos exclui títulos de tabelas e navega sem editar', () {
    mount();
    PMNode heading(String text, int level) => schema.node(
        'heading', {'level': level}, Fragment.from([schema.text(text)]));
    final first = heading('Introdução', 1);
    final second = heading('Detalhes', 2);
    final last = heading('Conclusão', 1);
    final table = schema.node(
        'table',
        null,
        Fragment.from([
          schema.node(
              'tableRow',
              null,
              Fragment.from([
                schema.node('tableCell', null,
                    Fragment.from([heading('Dentro da tabela', 1)]))
              ]))
        ]));
    editor.openDocument(
        schema.node('doc', null, Fragment.from([first, second, table, last])));
    final pane = officeFindPanel(editor);
    pane.openNavigation(section: 'headings');
    expect(nativeHost.querySelectorAll('[data-heading-pos]').length, 3);
    (nativeHost.querySelector('button[title="Recolher Introdução"]')!
            as web.HTMLElement)
        .click();
    expect(nativeHost.querySelectorAll('[data-heading-pos]').length, 2);
    (nativeHost.querySelector('button[title="Conclusão"]')! as web.HTMLElement)
        .click();
    expect(editor.state.selection.from,
        first.nodeSize + second.nodeSize + table.nodeSize + 1);
    expect(pane.isOpen, isTrue);
  });

  test('painel em somente leitura permite buscar sem substituir', () {
    mount(mode: OfficeWordMode.view);
    final before = editor.state.doc;
    final panel = officeFindPanel(editor);
    panel.open(withReplace: true);
    input(field('find'), 'alfa');
    expect(panel.matches, isNotEmpty);
    expect(panel.isReplaceVisible, isFalse);
    expect(nativeHost.querySelector('.dq-office-find-toggle-replace'), isNull);
    field('replace').value = 'alterado';
    panel.replaceCurrent();
    expect(panel.replaceAll(), 0);
    expect(editor.state.doc, same(before));
  });

  test('contagem detalhada respeita seleção e fecha sem alterar documento', () {
    mount();
    final before = editor.state.doc;
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1, 10)));
    openWordCountDialog(editor);
    expect(nativeHost.querySelector('output[data-field="words"]')!.textContent,
        '2');
    expect(
        nativeHost
            .querySelector('output[data-field="characters"]')!
            .textContent,
        '8');
    expect(
        nativeHost
            .querySelector('output[data-field="charactersWithSpaces"]')!
            .textContent,
        '9');
    expect(
        nativeHost
            .querySelector('output[data-field="paragraphs"]')!
            .textContent,
        '1');
    expect(nativeHost.querySelector('output[data-field="lines"]')!.textContent,
        '1');
    key('Tab');
    expect(
        (web.document.activeElement as web.HTMLElement).textContent, 'Fechar');
    key('Enter');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
    expect(editor.state.doc, same(before));
    expect(editor.state.selection.from, 1);
    expect(editor.state.selection.to, 10);
  });

  test('contagem de linhas não inclui linha anterior à seleção', () {
    mount();
    editor.openDocument(schema.node(
        'doc',
        null,
        Fragment.from([
          schema.node(
              'paragraph',
              null,
              Fragment.from(
                  [schema.text(List.filled(100, 'palavra').join(' '))]))
        ])));
    final block =
        editor.view.pageGraph.pages.first.fragments.first as BlockFragment;
    expect(block.lines.length, greaterThan(1));
    final second = block.lines[1];
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc,
          block.docPos + second.charStart, block.docPos + second.charEnd)));
    expect(officeWordStatistics(editor).lines, 1);
  });

  test('contagem de células usa todas as faixas sem incluir células intermediárias', () {
    mount(paragraphs: 1);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      schema.node('table', null, Fragment.from([
        for (final texts in [['Alfa', 'Beta'], ['Gama', 'Delta']])
          schema.node('tableRow', null, Fragment.from([
            for (final text in texts) schema.node('tableCell', null, Fragment.from([
              schema.node('paragraph', null, Fragment.from([schema.text(text)]))
            ]))
          ]))
      ])), schema.node('paragraph')
    ])));
    final doc = editor.state.doc;
    editor.view.dispatch(editor.state.tr..setSelection(TextSelection.create(doc, 4)));
    selectTableRow(editor.state, editor.view.dispatch);
    final row = officeWordStatistics(editor);
    expect(row.values, {'pages': 1, 'words': 2, 'characters': 8,
      'charactersWithSpaces': 8, 'paragraphs': 2, 'lines': 2});
    expect(nativeHost.querySelector('[aria-label="Contar Palavras"]')!.textContent,
        '4 palavras', reason: 'Word keeps the document total for structural cell selection');
    selectTableColumn(editor.state, editor.view.dispatch);
    final column = officeWordStatistics(editor);
    expect(column.words, 2);
    expect(column.characters, 8);
    expect(column.paragraphs, 2);
    expect(column.lines, 2);
    openWordCountDialog(editor);
    expect(nativeHost.querySelector('[data-field="words"]')!.textContent, '2');
    key('Escape');
    expect(editor.state.doc.eq(doc), isTrue);
    selectWholeTable(editor.state, editor.view.dispatch);
    expect(officeWordStatistics(editor).words, 4);
    expect(officeWordStatistics(editor).lines, 4);
  });

  test('contagem inclui caixa selecionada e permite excluí-la do total', () {
    mount();
    final pos = insertTextBox(editor, enterEditing: false)!;
    final node = editor.state.doc.nodeAt(pos)!;
    editor.view.dispatch(editor.state.tr
      ..setNodeMarkup(pos, null, {
        ...node.attrs,
        'text': 'um dois',
        'textBoxDoc': null,
      }));
    editor.view.dispatch(editor.state.tr
      ..setSelection(NodeSelection.create(editor.state.doc, pos)));
    expect(officeWordStatistics(editor).words, 2);
    expect(officeWordStatistics(editor).paragraphs, 1);
    expect(officeWordStatistics(editor).lines, 1);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1)));
    final withBoxes = officeWordStatistics(editor);
    final withoutBoxes = officeWordStatistics(editor, includeTextBoxes: false);
    expect(withBoxes.words - withoutBoxes.words, 2);
    expect(
        withBoxes.charactersWithSpaces - withoutBoxes.charactersWithSpaces, 7);
  });

  test('substituir preserva o foco do campo e desfazer restaura o texto', () {
    mount();
    final before = editor.state.doc.textContent;
    officeFindPanel(editor).open(withReplace: true);
    input(field('find'), 'alfa');
    final replacement = field('replace')..focus();
    replacement.value = 'teste';
    key('Enter');
    expect(web.document.activeElement, replacement);
    expect(editor.state.doc.textContent, startsWith('teste beta'));
    officeFindPanel(editor).close();
    editor.runCommand('undo');
    expect(editor.state.doc.textContent, before);
  });

  test('modal foca endereço, contém Tab e Shift+Tab e Escape retorna ao texto',
      () {
    mount();
    final before = editor.state.doc;
    openLinkDialog(editor);
    expect(web.document.activeElement, field('href'));
    final cancel = nativeHost.querySelector('button[title="Cancelar"]')!;
    final apply = nativeHost.querySelector('button[title="Aplicar"]')!;
    key('Tab');
    expect(web.document.activeElement, cancel);
    key('Tab');
    expect(web.document.activeElement, apply);
    key('Tab');
    expect(web.document.activeElement, field('text'));
    key('Tab', shift: true);
    expect(web.document.activeElement, apply);
    key('Escape');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
    expect(editor.state.doc, same(before));
    expect((web.document.activeElement as web.HTMLElement).isContentEditable,
        isTrue);
  });

  test('Enter confirma link uma vez; Cancelar com Enter não aplica', () {
    mount();
    openLinkDialog(editor);
    field('text').value = 'exemplo';
    field('href').value = 'https://example.com';
    key('Enter');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
    expect(editor.state.doc.textContent, startsWith('exemplo'));
    expect(officeLinkAt(editor.state)?.href, 'https://example.com');
    editor.runCommand('undo');
    expect(editor.state.doc.textContent, startsWith('alfa'));
    openLinkDialog(editor);
    field('text').value = 'não inserir';
    field('href').value = 'https://example.com';
    key('Tab'); // Cancelar.
    key('Enter');
    expect(editor.state.doc.textContent, isNot(contains('não inserir')));
  });

  test('Ctrl+Tab troca abas do diálogo sem perder campos ou aplicar', () {
    mount();
    var applied = 0;
    OfficeDialog(
      controller: editor,
      title: 'Teste de abas',
      fields: const [
        OfficeDialogField(
            key: 'first', label: 'Primeiro', kind: 'text', group: 'A'),
        OfficeDialogField(
            key: 'second', label: 'Segundo', kind: 'text', group: 'B'),
      ],
      onApply: (_) => applied++,
    ).open();
    field('first').value = 'preservado';
    key('Tab', ctrl: true);
    expect(
        nativeHost
            .querySelector('[data-tab="B"]')!
            .getAttribute('aria-selected'),
        'true');
    key('Tab');
    expect(web.document.activeElement, field('second'));
    key('Tab', ctrl: true, shift: true);
    expect(field('first').value, 'preservado');
    expect(applied, 0);
    key('Escape');
  });

  for (final context in ['corpo', 'cabeçalho', 'caixa']) {
    test('digitar após Ctrl+A mantém caret após cada inserção ($context)',
        () async {
      mount(paragraphs: 120);
      if (context == 'cabeçalho') {
        editor.headerFooter.enter(header: true, pageIndex: 0);
        editor.activeView
            .dispatch(editor.activeView.state.tr..insertText('Texto anterior'));
      } else if (context == 'caixa') {
        insertTextBox(editor, enterEditing: true);
        editor.activeView
            .dispatch(editor.activeView.state.tr..insertText('Texto anterior'));
      }
      final view = editor.activeView;
      view.focus();
      key('a', ctrl: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(view.state.selection, isA<AllSelection>());
      var expected = '';
      for (final chunk in ['T', 'es', 'te', ' 😀']) {
        web.document.activeElement!.dispatchEvent(web.InputEvent(
            'beforeinput',
            web.InputEventInit(
                inputType: 'insertText',
                data: chunk,
                bubbles: true,
                cancelable: true)));
        expected += chunk;
        expect(view.state.doc.textContent, expected);
        expect(view.state.selection.from, 1 + expected.length,
            reason:
                'o caret deve ficar após o texto, incluindo wrappers criados pelo replace');
        expect(view.readNativeSelection(),
            (from: 1 + expected.length, to: 1 + expected.length));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
  }

  for (final inputType in ['insertParagraph', 'insertLineBreak']) {
    test('quebra após Ctrl+A permite continuar digitando ($inputType)',
        () async {
      mount(paragraphs: 120);
      editor.activeView.focus();
      key('a', ctrl: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      web.document.activeElement!.dispatchEvent(web.InputEvent(
          'beforeinput',
          web.InputEventInit(
              inputType: inputType, bubbles: true, cancelable: true)));
      expect(editor.state.doc.textContent, isEmpty);
      expect(editor.state.selection.empty, isTrue);
      expect(editor.state.selection.fromRes.parent.inlineContent, isTrue);
      web.document.activeElement!.dispatchEvent(web.InputEvent(
          'beforeinput',
          web.InputEventInit(
              inputType: 'insertText',
              data: 'Novo texto',
              bubbles: true,
              cancelable: true)));
      expect(editor.state.doc.textContent, 'Novo texto');
      expect(editor.state.doc.lastChild!.textContent, 'Novo texto');
      final selection = editor.state.selection;
      expect(editor.view.readNativeSelection(),
          (from: selection.from, to: selection.to));
      if (inputType == 'insertLineBreak') {
        expect(editor.state.doc.childCount, 1);
        expect(editor.state.doc.firstChild!.firstChild!.type.name, 'hardBreak');
      }
    });
  }

  test('Ctrl+A cria seleção nativa total e Backspace apaga com undo', () async {
    mount(paragraphs: 120);
    final before = editor.state.doc.textContent;
    editor.activeView.focus();
    key('a', ctrl: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(editor.state.selection, isA<AllSelection>());
    expect(web.document.getSelection()!.isCollapsed, isFalse);
    expect(editor.view.readNativeSelection(),
        (from: 0, to: editor.state.doc.content.size));
    expect((web.document.activeElement as web.HTMLElement).isContentEditable,
        isTrue);
    final deletion = key('Backspace');
    if (!deletion.defaultPrevented) {
      web.document.activeElement!.dispatchEvent(web.InputEvent(
          'beforeinput',
          web.InputEventInit(
              inputType: 'deleteContentBackward',
              bubbles: true,
              cancelable: true)));
    }
    expect(editor.state.doc.textContent, isEmpty);
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, before);
  });
  test('Ctrl+D abre Fonte e Enter confirma no texto selecionado', () {
    mount();
    editor.activeView.focus();
    editor.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    final event = key('d', ctrl: true);
    expect(event.defaultPrevented, isTrue);
    expect(
        nativeHost.querySelector('[role="dialog"]')!.getAttribute('aria-label'),
        'Fonte');
    final size = field('size')..focus();
    size.value = '18';
    key('Enter');
    expect(nativeHost.querySelector('[role="dialog"]'), isNull);
    expect(editor.state.doc.rangeHasMark(1, 5, schema.marks['size']!), isTrue);
    editor.runCommand('undo');
    expect(editor.state.doc.rangeHasMark(1, 5, schema.marks['size']!), isFalse);
  });
  test('medidas de página aparecem e confirmar sem editar não arredonda twips',
      () {
    mount();
    final before = editor.pageSetup;
    openPageSetupDialog(editor);
    for (final key in [
      'marginTop',
      'marginBottom',
      'marginLeft',
      'marginRight',
      'width',
      'height',
      'headerDistance',
      'footerDistance'
    ]) {
      expect(field(key).value, isNotEmpty, reason: key);
      expect(double.tryParse(field(key).value), isNotNull, reason: key);
      expect(field(key).step, '0.1');
    }
    key('Enter');
    expect(editor.pageSetup.widthTwips, before.widthTwips);
    expect(editor.pageSetup.heightTwips, before.heightTwips);
    expect(editor.pageSetup.marginTopTwips, before.marginTopTwips);
    expect(editor.pageSetup.headerDistanceTwips, before.headerDistanceTwips);
  });

  test('orientação pela ribbon desfaz e refaz mantendo o foco após repaginar',
      () {
    mount();
    editor.view.focus();
    final buttons = nativeHost.querySelectorAll('button');
    for (var i = 0; i < buttons.length; i++) {
      final button = buttons.item(i)!;
      if (button.textContent == 'Layout') (button as web.HTMLElement).click();
    }
    (nativeHost.querySelector('button[title="Orientação da Página"]')!
            as web.HTMLElement)
        .click();
    (nativeHost.querySelector('[role="menuitem"][aria-label="Paisagem"]')!
            as web.HTMLElement)
        .click();
    expect(editor.pageSetup.widthTwips, 16838);
    key('z', ctrl: true);
    expect(editor.pageSetup.widthTwips, 11906);
    key('y', ctrl: true);
    expect(editor.pageSetup.widthTwips, 16838);
    expect((web.document.activeElement as web.HTMLElement).isContentEditable,
        isTrue);
    web.document.activeElement!.dispatchEvent(web.InputEvent(
        'beforeinput',
        web.InputEventInit(
            bubbles: true,
            cancelable: true,
            inputType: 'insertText',
            data: 'depois ')));
    expect(editor.state.doc.textContent, startsWith('depois alfa'));
    key('z', ctrl: true);
    expect(editor.state.doc.textContent, startsWith('alfa'));
    expect(editor.pageSetup.widthTwips, 16838);
  });

  test('página larga e zoom mantêm ambas as bordas alcançáveis por rolagem',
      () {
    mount();
    nativeHost.style.width = '800px';
    nativeHost.style.height = '650px';
    editor.setPageSetup(
        editor.pageSetup.copyWith(widthTwips: 16838, heightTwips: 11906));
    final canvas =
        nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement;
    void checkEdges() {
      canvas.scrollLeft = 0;
      final page = nativeHost.querySelector('.dq-office-page')!;
      final left = page.getBoundingClientRect().left;
      final bounds = canvas.getBoundingClientRect();
      expect(left - bounds.left, greaterThanOrEqualTo(25));
      expect(canvas.scrollWidth, greaterThan(canvas.clientWidth));
      canvas.scrollLeft = canvas.scrollWidth.toDouble();
      expect(page.getBoundingClientRect().right,
          lessThanOrEqualTo(bounds.left + canvas.clientWidth));
      canvas.scrollLeft = 0;
    }

    checkEdges();
    editor.setZoom(2);
    checkEdges();
    editor.setZoom(1);
    editor.runCommand('undo');
    expect(editor.pageSetup.widthTwips, 11906);
    checkEdges();
    // Ao ampliar a janela, a folha volta a ficar centralizada.
    nativeHost.style.width = '1300px';
    final page =
        nativeHost.querySelector('.dq-office-page')!.getBoundingClientRect();
    final bounds = canvas.getBoundingClientRect();
    expect((page.left - bounds.left) - (canvas.clientWidth - page.width) / 2,
        closeTo(0, 1));
  });

  test('diálogo aplica margem e distância como uma operação reversível', () {
    mount();
    final before = editor.pageSetup;
    editor.view.focus();
    openPageSetupDialog(editor);
    field('marginLeft').value = '3';
    field('headerDistance').value = '1';
    key('Enter');
    expect(editor.pageSetup.marginLeftTwips, 1701);
    expect(editor.pageSetup.headerDistanceTwips, 567);
    key('z', ctrl: true);
    expect(editor.pageSetup.marginLeftTwips, before.marginLeftTwips);
    expect(editor.pageSetup.headerDistanceTwips, before.headerDistanceTwips);
    key('y', ctrl: true);
    expect(editor.pageSetup.marginLeftTwips, 1701);
    expect(editor.pageSetup.headerDistanceTwips, 567);
    openPageSetupDialog(editor);
    field('marginLeft').value = '4';
    key('Escape');
    key('z', ctrl: true);
    expect(editor.pageSetup.marginLeftTwips, before.marginLeftTwips);
  });

  for (final header in [true, false]) {
    test('margem recompõe região aberta e mantém caret, cabeçalho=$header', () {
      mount();
      final region = schema.node(
          'doc',
          null,
          Fragment.from([
            schema.node(
                'paragraph',
                null,
                Fragment.from(
                    [schema.text(List.filled(24, 'texto de teste').join(' '))]))
          ]));
      editor.openDocument(editor.state.doc, header: region, footer: region);
      editor.headerFooter.enter(header: header, pageIndex: 0);
      final view = editor.activeView;
      final selection = view.state.selection;
      final count = nativeHost
          .querySelectorAll('.dq-office-hf-surface .dq-office-line')
          .length;
      editor.setPageSetup(editor.pageSetup
          .copyWith(marginLeftTwips: 4000, marginRightTwips: 4000));
      expect(editor.activeView, same(view));
      expect(view.state.selection, same(selection));
      expect(
          nativeHost
              .querySelectorAll('.dq-office-hf-surface .dq-office-line')
              .length,
          greaterThan(count));
      expect(
          nativeHost
              .querySelector('.dq-office-hf-surface')!
              .contains(web.window.getSelection()!.anchorNode),
          isTrue);
      web.document.activeElement!.dispatchEvent(web.InputEvent(
          'beforeinput',
          web.InputEventInit(
              bubbles: true,
              cancelable: true,
              inputType: 'insertText',
              data: 'continua ')));
      expect(editor.activeView.state.doc.textContent, startsWith('continua '));
      key('z', ctrl: true);
      expect(editor.activeView.state.doc.textContent, region.textContent);
      key('z', ctrl: true);
      expect(editor.pageSetup.marginLeftTwips, 1134);
      key('y', ctrl: true);
      key('y', ctrl: true);
      expect(editor.activeView.state.doc.textContent, startsWith('continua '));
      expect(
          nativeHost
              .querySelector('.dq-office-hf-surface')!
              .contains(web.window.getSelection()!.anchorNode),
          isTrue);
    });
  }

  test('margem com caixa no cabeçalho mantém seleção nativa e aceita texto',
      () {
    mount();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    final pos = insertTextBox(editor)!;
    editor.dispatch(editor.activeView.state.tr..insertText('caixa'));
    editor.setPageSetup(editor.pageSetup.copyWith(marginLeftTwips: 2500));
    expect(
        nativeHost
            .querySelector('.dq-office-tb-surface')!
            .contains(web.window.getSelection()!.anchorNode),
        isTrue);
    web.document.activeElement!.dispatchEvent(web.InputEvent(
        'beforeinput',
        web.InputEventInit(
            bubbles: true,
            cancelable: true,
            inputType: 'insertText',
            data: ' preservada')));
    key('Escape');
    expect(editor.headerFooter.regionView!.state.doc.nodeAt(pos)!.attrs['text'],
        'caixa preservada');
  });

  for (final header in [true, false]) {
    for (final box in [false, true]) {
      test(
          'região distante aguarda paginação sem trocar página ou perder foco, cabeçalho=$header, caixa=$box',
          () async {
        mount(
            paragraphs: 300,
            progressive: const OfficeProgressivePagination(
                initialPages: 1, pagesPerSlice: 1));
        while (editor.pageGraph.isPartial)
          await Future<void>.delayed(const Duration(milliseconds: 10));
        final oldPage = editor.pageGraph.pages.length - 1;
        expect(oldPage, greaterThan(3));
        editor.headerFooter.enter(header: header, pageIndex: oldPage);
        final anchor = editor.headerFooter.bodyAnchor!;
        final bodySelection = editor.state.selection;
        if (box) insertTextBox(editor);
        editor.dispatch(editor.activeView.state.tr..insertText('antes'));
        final view = editor.activeView;
        editor.setPageSetup(editor.pageSetup.copyWith(heightTwips: 22000));
        expect(editor.pageGraph.isPartial, isTrue);
        expect(
            nativeHost
                .querySelector('.dq-office-hf-surface')!
                .classList
                .contains('dq-office-hf-offscreen'),
            isTrue);
        if (box)
          expect(
              nativeHost
                  .querySelector('.dq-office-tb-surface')!
                  .classList
                  .contains('dq-office-tb-offscreen'),
              isTrue);
        while (editor.pageGraph.isPartial)
          await Future<void>.delayed(const Duration(milliseconds: 10));
        final page = editor.pageGraph.positionMap.pageOf(anchor);
        expect(editor.headerFooter.pageIndex, page);
        expect(page, lessThan(oldPage));
        expect(editor.state.selection.toJSON(), bodySelection.toJSON());
        expect(editor.activeView, same(view));
        final surface = nativeHost.querySelector(
            box ? '.dq-office-tb-surface' : '.dq-office-hf-surface')!;
        expect(
            surface.classList.contains(
                box ? 'dq-office-tb-offscreen' : 'dq-office-hf-offscreen'),
            isFalse);
        expect(surface.contains(web.document.activeElement), isTrue);
        expect(surface.contains(web.window.getSelection()!.anchorNode), isTrue);
        final canvasBounds = nativeHost
            .querySelector('.dq-office-canvas')!
            .getBoundingClientRect();
        final textBounds =
            surface.querySelector('.dq-office-line')!.getBoundingClientRect();
        expect(textBounds.top, greaterThanOrEqualTo(canvasBounds.top));
        expect(textBounds.bottom, lessThanOrEqualTo(canvasBounds.bottom));
        expect(
            nativeHost
                .querySelector('.dq-office-hf-surface')!
                .getAttribute('data-dq-office-region-page'),
            '$page');
        web.document.activeElement!.dispatchEvent(web.InputEvent(
            'beforeinput',
            web.InputEventInit(
                bubbles: true,
                cancelable: true,
                inputType: 'insertText',
                data: ' depois')));
        expect(editor.activeView.state.doc.textContent, 'antes depois');
        key('z', ctrl: true);
        expect(editor.activeView.state.doc.textContent, 'antes');
        final selection = view.state.selection.toJSON();
        for (final redo in [false, true]) {
          key(redo ? 'y' : 'z', ctrl: true);
          while (editor.pageGraph.isPartial) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(editor.headerFooter.isActive, isTrue);
          expect(editor.headerFooter.isHeader, header);
          expect(editor.headerFooter.pageIndex, redo ? page : oldPage);
          expect(editor.textBoxSession.isActive, box);
          expect(editor.activeView, same(view));
          expect(view.state.selection.toJSON(), selection);
          expect(surface.contains(web.document.activeElement), isTrue);
          expect(
              surface.contains(web.window.getSelection()!.anchorNode), isTrue);
          final canvas = nativeHost
              .querySelector('.dq-office-canvas')!
              .getBoundingClientRect();
          final line =
              surface.querySelector('.dq-office-line')!.getBoundingClientRect();
          expect(line.top, greaterThanOrEqualTo(canvas.top));
          expect(line.bottom, lessThanOrEqualTo(canvas.bottom));
        }
        key('y', ctrl: true);
        expect(view.state.doc.textContent, 'antes depois');
        web.document.activeElement!.dispatchEvent(web.InputEvent(
            'beforeinput',
            web.InputEventInit(
                bubbles: true,
                cancelable: true,
                inputType: 'insertText',
                data: ' continua')));
        expect(view.state.doc.textContent, 'antes depois continua');
      });
    }
  }

  void mountSections() {
    mount();
    final portrait = const PageSetupTwips();
    final landscape = portrait.copyWith(
        widthTwips: portrait.heightTwips, heightTwips: portrait.widthTwips);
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
                  Fragment.from([schema.text('antes')])),
              schema.node(
                  'paragraph', null, Fragment.from([schema.text('depois')])),
            ])),
        setup: portrait,
        sections: [landscape, portrait]);
  }

  List<int> savedWidths() => OfficeDocxCodec.pageSetupsOf(
          OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot)
      .map((s) => s.widthTwips)
      .toList();

  for (final beforeInput in [true, false]) {
    for (final backward in [true, false]) {
      test(
          '${backward ? 'Backspace' : 'Delete'} real une seções com geometria seguinte, undo e redo, beforeinput=$beforeInput',
          () {
        mountSections();
        editor.view.dispatch(editor.state.tr
          ..setSelection(TextSelection.create(editor.state.doc,
              editor.state.doc.child(0).nodeSize + (backward ? 1 : -1))));
        editor.view.focus();
        if (beforeInput) {
          web.document.activeElement!.dispatchEvent(web.InputEvent(
              'beforeinput',
              web.InputEventInit(
                  bubbles: true,
                  cancelable: true,
                  inputType: backward
                      ? 'deleteContentBackward'
                      : 'deleteContentForward')));
        } else {
          expect(
              key(backward ? 'Backspace' : 'Delete').defaultPrevented, isTrue);
        }
        expect(editor.state.doc.textContent, 'antesdepois');
        expect(savedWidths(), [11906]);
        final rect = nativeHost
            .querySelector('.dq-office-page')!
            .getBoundingClientRect();
        expect(rect.height, greaterThan(rect.width));
        key('z', ctrl: true);
        expect(savedWidths(), [16838, 11906]);
        key('y', ctrl: true);
        expect(savedWidths(), [11906]);
        expect(
            nativeHost
                .querySelector('.dq-office-pages')!
                .contains(web.window.getSelection()!.anchorNode),
            isTrue);
      });
    }
  }
  test('Enter real mantém somente uma fronteira na seção', () {
    mountSections();
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 3)));
    editor.view.focus();
    web.document.activeElement!.dispatchEvent(web.InputEvent(
        'beforeinput',
        web.InputEventInit(
            bubbles: true, cancelable: true, inputType: 'insertParagraph')));
    expect(savedWidths(), [16838, 11906]);
    expect(editor.state.doc.childCount, 3);
    key('z', ctrl: true);
    expect(editor.state.doc.childCount, 2);
    key('y', ctrl: true);
    expect(savedWidths(), [16838, 11906]);
  });

  test('clipboard nativo leva quebra e geometria para outro documento', () {
    mountSections();
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(
          editor.state.doc, 1, editor.state.doc.child(0).nodeSize + 1)));
    editor.view.focus();
    final data = web.DataTransfer();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent(
        'copy',
        web.ClipboardEventInit(
            bubbles: true, cancelable: true, clipboardData: data)));
    expect(data.getData('text/html'), contains('officeCopiedSectionSetup'));
    editor.openDocument(
        schema.node(
            'doc',
            null,
            Fragment.from([
              schema.node(
                  'paragraph', null, Fragment.from([schema.text('destino')]))
            ])),
        setup: const PageSetupTwips());
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1)));
    editor.view.focus();
    web.document.activeElement!.dispatchEvent(web.ClipboardEvent(
        'paste',
        web.ClipboardEventInit(
            bubbles: true, cancelable: true, clipboardData: data)));
    expect(savedWidths(), [16838, 11906]);
    expect(editor.state.doc.textContent, 'antesdestino');
    key('z', ctrl: true);
    expect(savedWidths(), [11906]);
    key('y', ctrl: true);
    expect(savedWidths(), [16838, 11906]);
  });

  test('opção de primeira página no cabeçalho participa dos atalhos globais',
      () {
    mount();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    editor.dispatch(editor.activeView.state.tr..insertText('cabeçalho'));
    (nativeHost.querySelector('.dq-office-hf-titlepage')! as web.HTMLElement)
        .click();
    expect(editor.titlePage, isTrue);
    expect(editor.activeView.state.doc.textContent, '');
    key('z', ctrl: true);
    expect(editor.titlePage, isFalse);
    key('z', ctrl: true);
    expect(editor.regionForPage(0, isHeader: true).doc!.textContent, '');
    key('y', ctrl: true);
    key('y', ctrl: true);
    expect(editor.titlePage, isTrue);
    expect(
        editor.regionForPage(1, isHeader: true).doc!.textContent, 'cabeçalho');
  });

  test('Tab na tabela importada mantém altura, tipografia e foco da linha nova', () async {
    mount();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    editor.openDocument(PMNode.fromJSON(schema, snapshot.body),
        sourceDocxBytes: bytes, sourceMap: snapshot.sourceMap);
    final original = editor.state.doc;
    final last = OfficeTableMap.of(original, 0).cells.last;
    editor.dispatch(editor.state.tr..setSelection(TextSelection.create(original, last.pos + 2)));
    editor.activeView.focus();
    expect(key('Tab').defaultPrevented, isTrue);
    await Future<void>.delayed(const Duration(milliseconds:60));
    expect(editor.state.doc.firstChild!.childCount, 6);
    expect(editor.state.selection, isA<TextSelection>());
    expect(editor.state.selection.from, original.firstChild!.nodeSize + 2);
    final newRow = editor.state.doc.firstChild!.lastChild!;
    expect(newRow.attrs['word']['heightTwips'], 600);
    expect(newRow.firstChild!.firstChild!.attrs['style']['sizePt'], 14);
    expect(newRow.firstChild!.firstChild!.attrs['style']['align'], 'right');
    final ids = <String>{};
    editor.state.doc.descendants((node, _, __, ___) {
      final id = node.attrs['id'];
      if (id is String) expect(ids.add(id), isTrue);
      return true;
    });
    final cell = nativeHost.querySelectorAll('.dq-office-table-cell').item(15)! as web.Element;
    expect(cell.getBoundingClientRect().height, greaterThanOrEqualTo(40));
    expect(key('Tab',shift:true).defaultPrevented, isTrue);
    expect(OfficeTableMap.of(editor.state.doc,0).cellAt(editor.state.selection.from)!.pos,last.pos);
    key('z',ctrl:true);
    expect(editor.state.doc.firstChild!.childCount, 5);
    key('y',ctrl:true);
    expect(editor.state.doc.firstChild!.childCount, 6);
    final saved = await editor.exportDocxAsync();
    final reopened = PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
    expect(reopened.firstChild!.lastChild!.attrs['word']['heightTwips'], 600);
  });

  test('contagem separa parágrafos e células; Tab acrescenta linha com undo',
      () {
    mount();
    PMNode p(String text) =>
        schema.node('paragraph', null, Fragment.from([schema.text(text)]));
    PMNode cell(String text) =>
        schema.node('tableCell', null, Fragment.from([p(text)]));
    final table = schema.node(
        'table',
        null,
        Fragment.from([
          schema.node(
              'tableRow', null, Fragment.from([cell('três'), cell('quatro')])),
        ]));
    editor.openDocument(
        schema.node('doc', null, Fragment.from([p('um'), p('dois'), table])));
    expect(nativeHost.querySelector('.dq-office-statusbar')!.textContent,
        contains('4 palavras'));
    final tablePos =
        editor.state.doc.child(0).nodeSize + editor.state.doc.child(1).nodeSize;
    final before = editor.state.doc;
    expect(tableAppendRow(editor.state, editor.dispatch, tablePos: tablePos),
        isTrue);
    expect(editor.state.doc.child(2).childCount, 2);
    expect(editor.state.doc.child(2).child(1).childCount, 2);
    editor.runCommand('undo');
    expect(editor.state.doc.eq(before), isTrue);
  });

  test('selecionar caixa preserva o alvo do duplo clique e Escape grava texto',
      () {
    mount();
    final pos = insertTextBox(editor, enterEditing: false)!;
    editor.openDocument(editor.state.doc);
    final box = nativeHost.querySelector('.dq-office-text-box')!;
    box.dispatchEvent(web.MouseEvent(
        'pointerdown', web.MouseEventInit(bubbles: true, cancelable: true)));
    expect(editor.state.selection, isA<NodeSelection>());
    expect(box.isConnected, isTrue,
        reason: 'remontar no pointerdown impede o dblclick real');
    expect(nativeHost.querySelector('.dq-office-node-selection'), isNotNull);
    box.dispatchEvent(web.MouseEvent(
        'dblclick', web.MouseEventInit(bubbles: true, cancelable: true)));
    expect(editor.textBoxSession.isActive, isTrue);
    final view = editor.activeView;
    expect(view, same(editor.textBoxSession.boxView));
    view.dispatch(view.state.tr..insertText('Texto editado dentro da caixa'));
    view.focus();
    key('Escape');
    expect(editor.textBoxSession.isActive, isFalse);
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'],
        'Texto editado dentro da caixa');
    expect(editor.state.selection, isA<NodeSelection>());
    editor.runCommand('undo');
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], '');
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, pos + 1)));
    expect(nativeHost.querySelector('.dq-office-node-selection'), isNull);
  });

  test('clique fora da caixa grava texto e devolve seleção ao corpo', () {
    mount();
    final pos = insertTextBox(editor, enterEditing: true)!;
    editor.activeView
        .dispatch(editor.activeView.state.tr..insertText('texto preservado'));
    expect(nativeHost.classList.contains('dq-office-app-hf'), isFalse);
    expect(nativeHost.querySelectorAll('.dq-office-objhandle').length, 8);
    final lines =
        nativeHost.querySelectorAll('.dq-office-canvas .dq-office-line');
    final target = lines.item(lines.length - 1)! as web.Element;
    final bounds = target.getBoundingClientRect();
    target.dispatchEvent(web.MouseEvent(
        'pointerdown',
        web.MouseEventInit(
            bubbles: true,
            cancelable: true,
            clientX: bounds.left.round() + 2,
            clientY: bounds.top.round() + 5)));
    expect(editor.textBoxSession.isActive, isFalse);
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'texto preservado');
    expect(editor.activeView, same(editor.view));
    expect(editor.state.selection.from, greaterThan(pos + 1));
    editor.dispatch(editor.state.tr..insertText('fora '));
    expect(editor.state.doc.textContent, contains('fora '));
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'texto preservado');
  });

  for (final inHeader in [false, true]) {
    test(
        'modificar estilo com caixa aberta ${inHeader ? 'no cabeçalho' : 'no corpo'} mantém digitação',
        () async {
      mount(
          paragraphs: 160,
          progressive: const OfficeProgressivePagination(
              initialPages: 1, pagesPerSlice: 1));
      if (inHeader) editor.headerFooter.enter(header: true, pageIndex: 0);
      final pos = insertTextBox(editor, enterEditing: true)!;
      void type(String value) {
        web.document.activeElement!.dispatchEvent(web.InputEvent(
            'beforeinput',
            web.InputEventInit(
                bubbles: true,
                cancelable: true,
                inputType: 'insertText',
                data: value)));
      }

      type('antes ');
      final beforePos = editor.activeView.state.selection.from;
      openModifyStyleDialog(editor, 'Normal');
      field('size').value = '18';
      (nativeHost.querySelector('[aria-label="Aplicar"]')! as web.HTMLElement)
          .click();
      final surface = nativeHost.querySelector('.dq-office-tb-surface')!;
      expect(surface.contains(web.document.activeElement), isTrue);
      expect(editor.activeView.state.selection.from, beforePos);
      expect(
          web.window
              .getComputedStyle(surface.querySelector('.dq-office-run')!)
              .fontSize,
          '24px');
      while (editor.view.pageGraph.isPartial) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final content = surface.querySelector('.dq-office-page-content')!;
      expect(surface.scrollTop, 0);
      expect(content.getBoundingClientRect().top,
          closeTo(surface.getBoundingClientRect().top, 1));
      expect(surface.contains(web.window.getSelection()!.anchorNode), isTrue);
      type('depois');
      expect(editor.activeView.state.doc.textContent, 'antes depois');
      editor.setZoom(1.25);
      editor.activeView.focus();
      key('Escape');
      final root = inHeader
          ? editor.regionForPage(0, isHeader: true).doc!
          : editor.state.doc;
      expect(root.nodeAt(pos)!.attrs['text'], 'antes depois');
      final inner =
          PMNode.fromJSON(schema, root.nodeAt(pos)!.attrs['textBoxDoc'] as Map);
      expect((inner.firstChild!.attrs['style'] as Map)['sizePt'], 18);
    });
  }

  test('controles de fonte preservam edição da caixa; alça encerra e seleciona',
      () {
    mount();
    final pos = insertTextBox(editor, enterEditing: true)!;
    editor.activeView
        .dispatch(editor.activeView.state.tr..insertText('na caixa'));
    final font = nativeHost.querySelector('input[aria-label="Fonte"]')!;
    font.dispatchEvent(
        web.MouseEvent('pointerdown', web.MouseEventInit(bubbles: true)));
    expect(editor.textBoxSession.isActive, isTrue);
    final handle = nativeHost.querySelector('.dq-office-objhandle-se')!;
    final bounds = handle.getBoundingClientRect();
    handle.dispatchEvent(web.MouseEvent(
        'pointerdown',
        web.MouseEventInit(
            bubbles: true,
            cancelable: true,
            clientX: bounds.left.round(),
            clientY: bounds.top.round())));
    nativeHost.dispatchEvent(web.MouseEvent(
        'pointerup',
        web.MouseEventInit(
            bubbles: true,
            clientX: bounds.left.round(),
            clientY: bounds.top.round())));
    expect(editor.textBoxSession.isActive, isFalse);
    expect(editor.state.selection, isA<NodeSelection>());
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'na caixa');
  });

  test(
      'caixa do cabeçalho sai por clique em imagem e duplo clique volta ao corpo',
      () {
    mount();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    final region = editor.headerFooter.regionView!;
    final image = schema.node('image',
        {'src': 'data:image/png;base64,AAAA', 'width': 720, 'height': 720});
    region.dispatch(region.state.tr..insert(1, image));
    final pos = insertTextBox(editor, enterEditing: true)!;
    editor.activeView.dispatch(
        editor.activeView.state.tr..insertText('cabeçalho preservado'));
    final picture =
        nativeHost.querySelector('.dq-office-hf-surface .dq-office-image')!;
    picture.dispatchEvent(web.MouseEvent(
        'pointerdown', web.MouseEventInit(bubbles: true, cancelable: true)));
    expect(editor.textBoxSession.isActive, isFalse);
    expect(editor.headerFooter.isActive, isTrue);
    expect(region.state.selection, isA<NodeSelection>());
    expect((region.state.selection as NodeSelection).node.type.name, 'image');
    expect(region.state.doc.nodeAt(pos)!.attrs['text'], 'cabeçalho preservado');
    final content =
        nativeHost.querySelector('.dq-office-canvas .dq-office-line')!;
    expect(web.window.getComputedStyle(content).pointerEvents, isNot('none'));
    final bounds = content.getBoundingClientRect();
    content.dispatchEvent(web.MouseEvent(
        'dblclick',
        web.MouseEventInit(
            bubbles: true,
            cancelable: true,
            clientX: bounds.left.round() + 2,
            clientY: bounds.top.round() + 5)));
    expect(editor.headerFooter.isActive, isFalse);
    expect(editor.activeView, same(editor.view));
    expect((web.document.activeElement as web.HTMLElement).isContentEditable,
        isTrue);
  });

  for (final inHeader in [false, true]) {
    test(
        'atalhos reabrem caixa e preservam grupos internos, cabeçalho=$inHeader',
        () {
      mount();
      if (inHeader) editor.headerFooter.enter(header: true, pageIndex: 0);
      final pos = insertTextBox(editor)!;
      void type(String text) =>
          web.document.activeElement!.dispatchEvent(web.InputEvent(
              'beforeinput',
              web.InputEventInit(
                  bubbles: true,
                  cancelable: true,
                  inputType: 'insertText',
                  data: text)));
      type('primeiro');
      editor.dispatch(history.closeHistory(editor.activeView.state.tr));
      type(' segundo');
      key('Escape');
      if (inHeader) editor.headerFooter.exit();
      editor.view.focus();
      type('corpo ');
      key('z', ctrl: true);
      key('z', ctrl: true);
      expect(editor.textBoxSession.isActive, isTrue);
      expect(editor.activeView.state.doc.textContent, 'primeiro');
      final surface = nativeHost.querySelector('.dq-office-tb-surface')!;
      expect(surface.contains(web.window.getSelection()!.anchorNode), isTrue);
      key('z', ctrl: true);
      expect(editor.activeView.state.doc.textContent, '');
      key('y', ctrl: true);
      key('z', ctrl: true, shift: true);
      expect(editor.activeView.state.doc.textContent, 'primeiro segundo');
      expect(
          editor.textBoxSession.ownerView.state.doc.nodeAt(pos)!.attrs['text'],
          'primeiro segundo');
      expect(
          nativeHost
              .querySelector('.dq-office-tb-surface')!
              .contains(web.window.getSelection()!.anchorNode),
          isTrue);
      type(' terceiro');
      key('Escape');
      final owner = inHeader ? editor.headerFooter.regionView! : editor.view;
      expect(owner.state.doc.nodeAt(pos)!.attrs['text'],
          'primeiro segundo terceiro');
    });
  }

  test('Escape e Ctrl+Z separam texto da caixa de sua inserção', () {
    mount();
    final pos = insertTextBox(editor)!;
    final view = editor.activeView;
    view.dispatch(view.state.tr..insertText('texto para desfazer'));
    key('Escape');
    expect(editor.textBoxSession.isActive, isFalse);
    expect(editor.state.selection, isA<NodeSelection>());
    key('z', ctrl: true);
    expect(editor.state.doc.nodeAt(pos)?.type.name, 'textBox');
    expect(editor.state.doc.nodeAt(pos)?.attrs['text'], '');
    expect(nativeHost.querySelector('.dq-office-text-box'), isNotNull);
    key('z', ctrl: true);
    expect(nativeHost.querySelector('.dq-office-text-box'), isNull);
    key('y', ctrl: true);
    key('y', ctrl: true);
    web.document.activeElement!.dispatchEvent(web.KeyboardEvent(
        'keyup',
        web.KeyboardEventInit(
            key: 'Z', metaKey: true, shiftKey: true, bubbles: true)));
    expect(nativeHost.querySelector('.dq-office-quickbar'), isNull,
        reason: 'Cmd+Shift+Z não é um gesto de seleção textual');
    expect(editor.state.doc.nodeAt(pos)?.attrs['text'], 'texto para desfazer');
    expect(nativeHost.querySelector('.dq-office-text-box')!.textContent,
        contains('texto para desfazer'));
  });

  test('menu de margens navega por teclado e mostra miniaturas', () {
    mount();
    final buttons = nativeHost.querySelectorAll('button');
    for (var i = 0; i < buttons.length; i++) {
      final button = buttons.item(i)! as web.HTMLButtonElement;
      if (button.textContent == 'Layout') {
        button.click();
        break;
      }
    }
    (nativeHost.querySelector('button[title="Margens"]')!
            as web.HTMLButtonElement)
        .click();
    expect(nativeHost.querySelectorAll('.dq-office-page-preview').length, 4);
    expect(web.document.activeElement!.getAttribute('aria-label'), 'Normal');
    key('ArrowDown');
    expect(web.document.activeElement!.getAttribute('aria-label'), 'Estreita');
    key('Enter');
    expect(editor.pageSetup.marginLeftTwips, 720);
    expect(nativeHost.querySelector('[role="menu"]'), isNull);
  });

  test('caixa no cabeçalho grava ao exportar e ao fechar a região', () {
    mount();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    final pos = insertTextBox(editor, enterEditing: false)!;
    final box =
        nativeHost.querySelector('.dq-office-hf-surface .dq-office-text-box')!;
    box.dispatchEvent(web.MouseEvent(
        'pointerdown', web.MouseEventInit(bubbles: true, cancelable: true)));
    box.dispatchEvent(web.MouseEvent(
        'contextmenu', web.MouseEventInit(bubbles: true, cancelable: true)));
    final editText = nativeHost
        .querySelector('[role="menuitem"][aria-label="Editar Texto"]');
    expect(editText, isNotNull,
        reason: 'botão direito também funciona no cabeçalho');
    (editText! as web.HTMLElement).click();
    expect(editor.textBoxSession.isActive, isTrue);
    final view = editor.activeView;
    view.dispatch(view.state.tr..insertText('Texto da caixa no cabeçalho'));
    editor.exportDocx();
    expect(editor.textBoxSession.isActive, isTrue);
    expect(editor.headerFooter.regionView!.state.doc.nodeAt(pos)!.attrs['text'],
        'Texto da caixa no cabeçalho');
    expect(
        (web.document.activeElement as web.Element)
            .closest('.dq-office-tb-surface'),
        isNotNull);
    view.dispatch(view.state.tr..insertText(' atualizado'));
    editor.headerFooter.exit();
    expect(editor.textBoxSession.isActive, isFalse);
    final header = editor.regionForPage(0, isHeader: true).doc!;
    expect(header.nodeAt(pos)!.attrs['text'],
        'Texto da caixa no cabeçalho atualizado');
  });

  test('Zoom tem presets e mantém estado, seleção e texto da caixa', () {
    mount();
    final pos = insertTextBox(editor)!;
    final boxView = editor.activeView;
    boxView.dispatch(boxView.state.tr..insertText('um dois três'));
    final before = boxView.state;
    openZoomDialog(editor);
    final preset = nativeHost.querySelector('input[data-field="zoom150"]')!
        as web.HTMLInputElement;
    preset.click();
    expect(field('percentage').value, '150');
    key('Enter');
    expect(editor.zoom, 1.5);
    expect(editor.activeView, same(boxView));
    expect(editor.activeView.state, same(before));
    expect(
        nativeHost.querySelector('.dq-office-zoom-label')!.textContent, '150%');
    expect(
        nativeHost
            .querySelector('.dq-office-ruler-center')!
            .getAttribute('data-ruler-context'),
        'textBox');
    editor.textBoxSession.exit();
    expect(editor.state.doc.nodeAt(pos)!.attrs['text'], 'um dois três');
    openZoomDialog(editor);
    field('percentage').value = '300';
    field('percentage')
        .dispatchEvent(web.Event('input', web.EventInit(bubbles: true)));
    key('Tab', shift: true);
    expect(web.document.activeElement, field('zoom200'));
    key('Escape');
    expect(editor.zoom, 1.5);
  });

  test('status conta texto selecionado, caixa e retorna ao total', () {
    mount(paragraphs: 1);
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1, 5)));
    expect(nativeHost.querySelector('.dq-office-statusbar')!.textContent,
        contains('1 palavra'));
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, 1)));
    expect(nativeHost.querySelector('.dq-office-statusbar')!.textContent,
        contains('4 palavras'));
    final pos = insertTextBox(editor)!;
    final view = editor.activeView;
    view.dispatch(view.state.tr..insertText('texto da caixa'));
    view.dispatch(view.state.tr..setSelection(AllSelection(view.state.doc)));
    expect(nativeHost.querySelector('.dq-office-statusbar')!.textContent,
        contains('3 palavras'));
    editor.textBoxSession.exit();
    editor.view.dispatch(editor.state.tr
      ..setSelection(NodeSelection.create(editor.state.doc, pos)));
    expect(nativeHost.querySelector('.dq-office-statusbar')!.textContent,
        contains('3 palavras'));
  });

  test('redimensionar viewport realinha moldura, superfície e régua', () async {
    mount();
    nativeHost.style.width = '1100px';
    nativeHost.style.height = '650px';
    editor.headerFooter.enter(header: true, pageIndex: 0);
    insertTextBox(editor, enterEditing: false);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    for (final width in ['900px', '1200px']) {
      nativeHost.style.width = width;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final page = nativeHost
          .querySelector('.dq-office-pages > .dq-office-page')!
          .getBoundingClientRect();
      for (final selector in [
        '.dq-office-hf-frame',
        '.dq-office-hf-surface',
        '.dq-office-ruler-center'
      ]) {
        final rect =
            nativeHost.querySelector(selector)!.getBoundingClientRect();
        expect(rect.left, closeTo(page.left, 0.2), reason: selector);
        expect(rect.width, closeTo(page.width, 0.2), reason: selector);
      }
    }
  });

  test('caixa movida para margem superior não perde texto por recorte', () {
    mount();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    final pos = insertTextBox(editor)!;
    final boxView = editor.activeView;
    boxView
        .dispatch(boxView.state.tr..insertText('Texto preservado na margem'));
    editor.textBoxSession.exit();
    final owner = editor.activeView;
    final node = owner.state.doc.nodeAt(pos)!;
    owner.dispatch(owner.state.tr
      ..setNodeMarkup(
          pos, null, {...node.attrs, 'offsetY': -300, 'height': 1800}));
    final surface = nativeHost
        .querySelector('.dq-office-hf-surface')!
        .getBoundingClientRect();
    final content = nativeHost
        .querySelector('.dq-office-hf-surface .dq-office-text-box-content')!
        .getBoundingClientRect();
    expect(content.top, greaterThanOrEqualTo(surface.top));
    expect(content.bottom, lessThanOrEqualTo(surface.bottom + 1));
    expect(nativeHost.querySelector('.dq-office-hf-surface')!.textContent,
        contains('Texto preservado'));
  });

  test('Várias Páginas mantém grafo, edição, histórico e volta a Uma Página', () async {
    mount(paragraphs: 300);
    nativeHost.style.width = '1100px';
    nativeHost.style.height = '850px';
    final graph = editor.pageGraph;
    final doc = editor.state.doc;
    final prefs = officeViewPreferences(editor);
    prefs.fitMultiplePages();
    editor.setZoom(0.5);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(editor.view.pageColumns, 2);
    final pages = nativeHost.querySelector('.dq-office-pages')!;
    final first = pages.children.item(0)!.getBoundingClientRect();
    final second = pages.children.item(1)!.getBoundingClientRect();
    final third = pages.children.item(2)!.getBoundingClientRect();
    expect(second.top, closeTo(first.top, 0.1));
    expect(second.left, greaterThan(first.right));
    expect(third.top, greaterThan(first.bottom));
    expect(editor.pageGraph, same(graph));
    expect(editor.state.doc, same(doc));
    final entry = graph.positionMap.entries.firstWhere((e) => e.pageIndex == 1);
    editor.view.dispatch(editor.state.tr..setSelection(
        TextSelection.create(editor.state.doc, entry.docPosStart)));
    editor.view.focus();
    final surface = pages.children.item(1)!.querySelector('[contenteditable]')!;
    surface.dispatchEvent(web.InputEvent('beforeinput', web.InputEventInit(
        bubbles: true, cancelable: true, inputType: 'insertText', data: 'NOVO ')));
    expect(editor.state.doc.textContent, contains('NOVO '));
    expect(nativeHost.querySelector('.dq-office-status-item')!.textContent,
        startsWith('Página 2 de '));
    key('z', ctrl: true);
    expect(editor.state.doc.eq(doc), isTrue);
    key('y', ctrl: true);
    expect(editor.state.doc.textContent, contains('NOVO '));
    prefs.fitPage();
    expect(editor.view.pageColumns, 1);
    expect(prefs.multiplePages, isFalse);
    expect(pages.children.item(1)!.getBoundingClientRect().top,
        greaterThan(pages.children.item(0)!.getBoundingClientRect().bottom));
  });

  test('grade virtualizada monta folhas visíveis e navega para linha correta', () async {
    mount(paragraphs: 800);
    nativeHost.style.width = '1100px';
    nativeHost.style.height = '850px';
    final prefs = officeViewPreferences(editor);
    prefs.fitMultiplePages();
    editor.setZoom(0.3);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(editor.view.pageColumns, 4);
    final canvas = nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement;
    final pages = nativeHost.querySelector('.dq-office-pages')!;
    officeFindPanel(editor).navigation.goToPage(10);
    canvas.dispatchEvent(web.Event('scroll'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pages.children.item(10)!.getBoundingClientRect().top,
        closeTo(canvas.getBoundingClientRect().top, 1));
    expect(editor.view.visiblePageIndex, 10);
    expect(editor.view.mountedWindow!.contains(11), isTrue);
    expect(editor.view.mountedWindow!.contains(14), isTrue);
    final ruler = nativeHost.querySelector('.dq-office-vruler-slot')!.getBoundingClientRect();
    expect(ruler.top, closeTo(pages.children.item(10)!.getBoundingClientRect().top, 1));
    nativeHost.style.width = '650px';
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(editor.view.pageColumns, 2);
    expect(canvas.scrollWidth, lessThanOrEqualTo(canvas.clientWidth + 1));
  });

  test('Várias Páginas alinha seções mistas e cabeçalho da folha direita', () async {
    mount();
    nativeHost.style.width = '1100px';
    nativeHost.style.height = '850px';
    const portrait = PageSetupTwips();
    final landscape = portrait.copyWith(widthTwips: portrait.heightTwips,
        heightTwips: portrait.widthTwips);
    editor.openDocument(schema.node('doc', null, Fragment.from([
      for (var i = 0; i < 6; i++) schema.node('paragraph',
          i == 5 ? null : {'style': {'sectionBreak': true}},
          Fragment.from([schema.text('Seção $i')]))
    ])), setup: portrait,
        sections: [landscape, portrait, landscape, portrait, portrait, landscape]);
    officeViewPreferences(editor).fitMultiplePages();
    editor.setZoom(0.4);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(editor.view.pageColumns, 2);
    final pages = nativeHost.querySelector('.dq-office-pages')!;
    final first = pages.children.item(0)!.getBoundingClientRect();
    final second = pages.children.item(1)!.getBoundingClientRect();
    final third = pages.children.item(2)!.getBoundingClientRect();
    expect(first.height, lessThan(second.height));
    expect(third.top, closeTo(second.bottom + 26, 0.2));
    editor.headerFooter.enter(header: true, pageIndex: 1);
    expect(nativeHost.querySelector('.dq-office-status-item')!.textContent,
        startsWith('Página 2 de '));
    final frame = nativeHost.querySelector('.dq-office-hf-frame')!.getBoundingClientRect();
    expect(frame.left, closeTo(second.left, 0.2));
    expect(frame.width, closeTo(second.width, 0.2));
    final pos = insertTextBox(editor)!;
    editor.activeView.dispatch(editor.activeView.state.tr..insertText('caixa à direita'));
    expect(nativeHost.querySelector('.dq-office-tb-surface')!.getBoundingClientRect().left,
        greaterThanOrEqualTo(second.left));
    expect(nativeHost.querySelector('.dq-office-ruler-center')!
        .getAttribute('data-ruler-context'), 'textBox');
    editor.textBoxSession.exit();
    expect(editor.activeView.state.doc.nodeAt(pos)!.attrs['text'], 'caixa à direita');
  });

  for (final multiple in [false, true]) {
  test('fechar navegação mantém a página escolhida, várias=$multiple', () async {
    mount(paragraphs: 2000);
    expect(editor.pageGraph.pages.length, greaterThan(26));
    nativeHost.style.width = '835px';
    nativeHost.style.height = '850px';
    if (multiple) officeViewPreferences(editor).fitMultiplePages();
    editor.setZoom(0.46);
    final slider = nativeHost.querySelector('.dq-office-zoom-slider')! as web.HTMLInputElement;
    expect(slider.value, '46');
    final pane = officeFindPanel(editor);
    pane.openNavigation();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(editor.view.pageColumns, 1);
    pane.navigation.goToPage(23);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(editor.view.visiblePageIndex, 23);
    pane.close();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(editor.view.pageColumns, multiple ? 2 : 1);
    expect(editor.view.visiblePageIndex, 23);
    final canvas = nativeHost.querySelector('.dq-office-canvas')!.getBoundingClientRect();
    final page = nativeHost.querySelector('.dq-office-pages > [data-page="23"]')!.getBoundingClientRect();
    expect(page.top, closeTo(canvas.top, 1));
    if (multiple) {
      officeViewPreferences(editor).fitPage();
      openZoomDialog(editor);
      field('multiple').click();
      key('Enter');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(editor.pageGraph.positionMap.pageOf(editor.state.selection.from), 23);
      expect(editor.view.visiblePageIndex, 23);
    }
  });

  }

  test('Zoom oferece Várias páginas sem aplicar ao cancelar', () {
    mount(paragraphs: 300);
    nativeHost.style.width = '1100px';
    final prefs = officeViewPreferences(editor);
    openZoomDialog(editor);
    field('multiple').click();
    key('Escape');
    expect(prefs.multiplePages, isFalse);
    expect(editor.zoom, 1);
    openZoomDialog(editor);
    field('multiple').click();
    key('Enter');
    expect(prefs.multiplePages, isTrue);
    expect(editor.view.pageColumns, greaterThanOrEqualTo(2));
    openZoomDialog(editor);
    expect(field('multiple').checked, isTrue);
    key('Escape');
  });

  test('Exibir altera só apresentação e Escape sai do Foco', () {
    mount();
    final doc = editor.state.doc;
    final preferences = officeViewPreferences(editor);
    preferences.setRuler(false);
    preferences.setGrid(true);
    expect(nativeHost.classList.contains('dq-office-hide-rulers'), isTrue);
    expect(nativeHost.classList.contains('dq-office-show-grid'), isTrue);
    preferences.setFocus(true);
    key('Escape');
    expect(preferences.focusMode, isFalse);
    expect(editor.state.doc, same(doc));
  });
  test('tabela ativa Design ao entrar e respeita aba manual dentro dela', () {
    mount();
    PMNode p(String text) => schema.node('paragraph', null,
        Fragment.from([schema.text(text)]));
    final table = schema.node('table', {'grid': [2400, 2400]}, Fragment.from([
      schema.node('tableRow', null, Fragment.from([
        for (final text in ['um', 'dois'])
          schema.node('tableCell', {'width': 2400}, Fragment.from([p(text)]))
      ]))
    ]));
    editor.openDocument(schema.node('doc', null,
        Fragment.from([p('fora'), table, p('depois')])));
    String active() => nativeHost.querySelector('.dq-office-ribbon-tab-active')!.textContent!;
    void select(int pos) => editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, pos)));
    select(10);
    expect(active(), 'Design da Tabela');
    final home = nativeHost.querySelectorAll('.dq-office-ribbon-tab');
    for (var i = 0; i < home.length; i++) {
      final tab = home.item(i) as web.HTMLElement;
      if (tab.textContent == 'Página Inicial') tab.click();
    }
    select(11);
    expect(active(), 'Página Inicial');
    select(1);
    select(10);
    expect(active(), 'Design da Tabela');
    select(1);
    expect(active(), 'Página Inicial');
  });

  for (final zoom in [1.0, 1.5]) {
    test('guia de coluna aparece ao pressionar, acompanha e cancela, zoom $zoom', () {
      mount();
      nativeHost.style.height = '700px';
      nativeHost.style.width = '650px';
      PMNode p(String text) => schema.node('paragraph', null,
          Fragment.from([schema.text(text)]));
      final table = schema.node('table', {'grid': [2400, 2400]}, Fragment.from([
        schema.node('tableRow', null, Fragment.from([
          for (final text in ['um', 'dois'])
            schema.node('tableCell', {'width': 2400}, Fragment.from([p(text)]))
        ]))
      ]));
      editor.openDocument(schema.node('doc', null, Fragment.from([table, p('fora')])));
      editor.view.dispatch(editor.state.tr
        ..setSelection(TextSelection.create(editor.state.doc, 4)));
      editor.setZoom(zoom);
      final canvas = nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement;
      canvas.scrollLeft = 35;
      canvas.dispatchEvent(web.Event('scroll'));
      final before = editor.state.doc;
      web.HTMLElement marker() => nativeHost.querySelector('.dq-office-colmark')! as web.HTMLElement;
      final bounds = marker().getBoundingClientRect();
      final x = ((bounds.left + bounds.right) / 2).round();
      final y = ((bounds.top + bounds.bottom) / 2).round();
      void pointer(web.EventTarget target, String type, int at) => target.dispatchEvent(
          web.MouseEvent(type, web.MouseEventInit(clientX: at, clientY: y,
              bubbles: true, cancelable: true)));
      web.HTMLElement guide() => nativeHost.querySelector('.dq-office-ruler-guide')! as web.HTMLElement;
      pointer(marker(), 'pointerdown', x);
      expect(web.window.getComputedStyle(guide()).display, isNot('none'));
      expect(web.window.getComputedStyle(guide()).borderLeftStyle, 'dashed');
      final line = guide().getBoundingClientRect();
      expect(line.left, closeTo(x, 1));
      expect(line.bottom, closeTo(canvas.getBoundingClientRect().bottom, 1));
      expect(line.height, greaterThan(200));
      pointer(nativeHost, 'pointermove', x + 30);
      expect(guide().getBoundingClientRect().left, closeTo(x + 30, 1));
      expect(editor.state.doc, same(before));
      pointer(web.document, 'pointercancel', x + 30);
      expect(editor.state.doc, same(before));
      expect(guide().style.display, 'none');
      pointer(marker(), 'pointerdown', x);
      pointer(nativeHost, 'pointermove', x + 30);
      nativeHost.dispatchEvent(web.KeyboardEvent('keydown',
          web.KeyboardEventInit(key: 'Escape', bubbles: true, cancelable: true)));
      pointer(web.document, 'pointerup', x + 30);
      expect(editor.state.doc, same(before));
      pointer(marker(), 'pointerdown', x);
      pointer(web.document, 'pointerup', x);
      expect(editor.state.doc, same(before));
      pointer(marker(), 'pointerdown', x);
      pointer(nativeHost, 'pointermove', x + 30);
      pointer(web.document, 'pointerup', x + 30);
      expect(editor.state.doc, isNot(same(before)));
      expect(guide().style.display, 'none');
      expect(editor.state.doc.textContent, before.textContent);
    });
  }

  test('régua usa origem da célula e volta às margens fora da tabela', () {
    mount();
    PMNode p(String text) =>
        schema.node('paragraph', null, Fragment.from([schema.text(text)]));
    PMNode cell(String text) =>
        schema.node('tableCell', {'width': 2400}, Fragment.from([p(text)]));
    final first = cell('primeira');
    final table = schema.node(
        'table',
        {
          'grid': [2400, 2400]
        },
        Fragment.from([
          schema.node('tableRow', null, Fragment.from([first, cell('segunda')]))
        ]));
    editor.openDocument(
        schema.node('doc', null, Fragment.from([table, p('fora da tabela')])));
    final pos = 2 + first.nodeSize + 1;
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, pos)));
    final ruler = nativeHost.querySelector('.dq-office-ruler-center')!;
    expect(ruler.getAttribute('data-ruler-context'), 'tableCell');
    final cellElement = nativeHost
        .querySelectorAll('.dq-office-table-cell')
        .item(1) as web.Element;
    final bounds = cellElement.getBoundingClientRect();
    final page =
        nativeHost.querySelector('.dq-office-page')!.getBoundingClientRect();
    final margin =
        int.parse(cellElement.getAttribute('data-margin-left-twips')!);
    final origin = int.parse(ruler.getAttribute('data-ruler-origin-twips')!);
    expect(origin,
        closeTo((bounds.left - page.left) / editor.pxPerTwip + margin, 1));
    expect(nativeHost.querySelectorAll('.dq-office-colmark').length, 2);
    editor.view.dispatch(editor.state.tr
      ..setSelection(
          TextSelection.create(editor.state.doc, table.nodeSize + 1)));
    expect(ruler.getAttribute('data-ruler-context'), 'page');
    expect(ruler.getAttribute('data-ruler-origin-twips'),
        '${editor.pageSetup.marginLeftTwips}');
  });

  for (final region in [false, true]) {
    test(
        'régua redimensiona linha no ${region ? 'cabeçalho' : 'corpo'} e salva DOCX',
        () {
      mount();
      PMNode p(String text) =>
          schema.node('paragraph', null, Fragment.from([schema.text(text)]));
      final table = schema.node(
          'table',
          {
            'grid': [2400, 2400]
          },
          Fragment.from([
            for (var i = 0; i < 3; i++)
              schema.node(
                  'tableRow',
                  null,
                  Fragment.from([
                    for (var j = 0; j < 2; j++)
                      schema.node('tableCell', {'width': 2400},
                          Fragment.from([p('célula $i $j')]))
                  ])),
          ]));
      final doc = schema.node('doc', null, Fragment.from([table, p('fora')]));
      if (region) {
        editor.headerFooter.enter(header: true, pageIndex: 0);
        final view = editor.activeView;
        view.dispatch(view.state.tr
          ..replaceWith(0, view.state.doc.content.size, doc.content));
      } else {
        editor.openDocument(doc);
      }
      final view = editor.activeView;
      view.dispatch(
          view.state.tr..setSelection(TextSelection.create(view.state.doc, 4)));
      editor.setZoom(1.5);
      final before = view.state.doc;
      web.HTMLElement getMarker() =>
          nativeHost.querySelector('.dq-office-rowmark')! as web.HTMLElement;
      var marker = getMarker();
      final row = nativeHost.querySelector(
          '${region ? '.dq-office-hf-surface' : '.dq-office-pages'} .dq-office-table-row')!;
      final bounds = marker.getBoundingClientRect();
      expect((bounds.top + bounds.bottom) / 2,
          closeTo(row.getBoundingClientRect().bottom, 1));
      expect(nativeHost.querySelectorAll('.dq-office-rowmark').length, 3);
      final start = ((bounds.top + bounds.bottom) / 2).round();
      final x = ((bounds.left + bounds.right) / 2).round();
      void pointer(web.EventTarget target, String type, int y,
              {int button = 0}) =>
          target.dispatchEvent(web.MouseEvent(
              type,
              web.MouseEventInit(
                  clientX: x,
                  clientY: y,
                  button: button,
                  bubbles: true,
                  cancelable: true)));
      // Cliques sem movimento e cancelamento não criam altura explícita.
      pointer(marker, 'pointerdown', start);
      pointer(web.document, 'pointerup', start);
      expect(view.state.doc, same(before));
      marker = getMarker();
      pointer(marker, 'pointerdown', start);
      pointer(nativeHost, 'pointermove', start + 40);
      expect(view.state.doc, same(before));
      pointer(web.document, 'pointercancel', start + 40);
      expect(view.state.doc, same(before));
      marker = getMarker();
      pointer(marker, 'pointerdown', start);
      pointer(nativeHost, 'pointermove', start + 40);
      nativeHost.dispatchEvent(web.KeyboardEvent(
          'keydown',
          web.KeyboardEventInit(
              key: 'Escape', bubbles: true, cancelable: true)));
      pointer(web.document, 'pointerup', start + 40);
      expect(view.state.doc, same(before));
      marker = getMarker();
      pointer(marker, 'pointerdown', start, button: 2);
      pointer(web.document, 'pointerup', start + 40);
      expect(view.state.doc, same(before));
      final originalHeight = int.parse(row.getAttribute('data-height-twips')!);
      pointer(marker, 'pointerdown', start);
      pointer(nativeHost, 'pointermove', start + 40);
      expect(view.state.doc, same(before));
      pointer(web.document, 'pointerup', start + 40);
      final height = originalHeight + (40 / editor.pxPerTwip).round();
      expect(view.state.doc.child(0).child(0).attrs['word']['heightTwips'],
          height);
      expect(view.state.doc.child(0).child(1), before.child(0).child(1));
      expect(view.state.selection.from, 4);
      final changedMarker = nativeHost
          .querySelector('.dq-office-rowmark')!
          .getBoundingClientRect();
      expect((changedMarker.top + changedMarker.bottom) / 2,
          closeTo((bounds.top + bounds.bottom) / 2 + 40, 1));
      final snapshot =
          OfficeDocxCodec(schema: schema).import(editor.exportDocx()).snapshot;
      final saved = region
          ? OfficeDocxCodec.regionVariantsOf(
              snapshot.headers, schema)['default']!
          : PMNode.fromJSON(schema, snapshot.body);
      expect(saved.child(0).child(0).attrs['word']['heightTwips'], height);
      expect(saved.textContent, before.textContent);
      view.focus();
      key('z', ctrl: true);
      expect(view.state.doc.toJSON(), before.toJSON());
      getMarker().focus();
      key('ArrowDown');
      expect(view.state.doc.child(0).child(0).attrs['word']['heightTwips'],
          originalHeight + 20);
      expect(web.document.activeElement, getMarker());
    });
  }

  test(
      'marcadores de linha seguem a página selecionada e desaparecem fora da tabela',
      () {
    mount();
    final paragraph =
        schema.node('paragraph', null, Fragment.from([schema.text('linha')]));
    final row = schema.node(
        'tableRow',
        {
          'word': {'heightTwips': 480, 'heightRule': 'atLeast'}
        },
        Fragment.from([
          schema.node('tableCell', null, Fragment.from([paragraph]))
        ]));
    final table =
        schema.node('table', null, Fragment.from(List.filled(70, row)));
    editor.openDocument(
        schema.node('doc', null, Fragment.from([table, paragraph])));
    final pos = 4 + 69 * row.nodeSize;
    editor.view.dispatch(editor.state.tr
      ..setSelection(TextSelection.create(editor.state.doc, pos)));
    editor.setZoom(1.25);
    final slot = nativeHost.querySelector('.dq-office-vruler-slot')!;
    final index = int.parse(slot.getAttribute('data-page')!);
    expect(index, greaterThan(0));
    final page =
        nativeHost.querySelector('.dq-office-page[data-page="$index"]')!;
    final markers = nativeHost.querySelectorAll('.dq-office-rowmark');
    expect(markers.length, greaterThan(0));
    expect(markers.length, lessThan(70));
    for (var i = 0; i < markers.length; i++) {
      final marker = markers.item(i)! as web.Element;
      final rowPos = marker.getAttribute('data-row-pos');
      final rowElement =
          page.querySelector('.dq-office-table-row[data-doc-from="$rowPos"]')!;
      final rect = marker.getBoundingClientRect();
      expect((rect.top + rect.bottom) / 2,
          closeTo(rowElement.getBoundingClientRect().bottom, 1));
    }
    editor.view.dispatch(editor.state.tr
      ..setSelection(
          TextSelection.create(editor.state.doc, table.nodeSize + 1)));
    expect(nativeHost.querySelectorAll('.dq-office-rowmark').length, 0);
  });
  test('régua vertical acompanha caixa selecionada e editada, zoom e rolagem',
      () {
    mount();
    nativeHost.style.height = '650px';
    editor.headerFooter.enter(header: true, pageIndex: 0);
    final pos = insertTextBox(editor, enterEditing: false)!;
    final owner = editor.activeView;
    final box = owner.state.doc.nodeAt(pos)!;
    final resized = owner.state.tr
      ..setNodeMarkup(pos, null, {
        ...box.attrs,
        'height': 1800,
        'offsetY': 120,
        'insetTop': 90,
        'insetBottom': 120,
      });
    resized.setSelection(NodeSelection.create(resized.doc, pos));
    owner.dispatch(resized);
    final before = owner.state.doc;
    void verify() {
      final object = nativeHost
          .querySelector('.dq-office-hf-surface .dq-office-text-box')!;
      final bounds = object.getBoundingClientRect();
      final band = nativeHost
          .querySelector('.dq-office-vruler-content')!
          .getBoundingClientRect();
      final track = nativeHost.querySelector('.dq-office-vruler-track')!;
      expect(track.getAttribute('data-ruler-context'), 'textBox');
      expect(band.top, closeTo(bounds.top + 90 * editor.pxPerTwip, 0.2));
      expect(band.bottom, closeTo(bounds.bottom - 120 * editor.pxPerTwip, 0.2));
    }

    verify();
    editor.textBoxSession.enter(pos, view: owner);
    verify();
    editor.setZoom(1.5);
    verify();
    final canvas =
        nativeHost.querySelector('.dq-office-canvas')! as web.HTMLElement;
    canvas.scrollTop = 60;
    canvas.dispatchEvent(web.Event('scroll'));
    verify();
    expect(owner.state.doc, same(before),
        reason: 'réguas não alteram o documento');
    editor.headerFooter.exit();
    expect(
        nativeHost
            .querySelector('.dq-office-vruler-track')!
            .getAttribute('data-ruler-context'),
        'page');
  });

  test('régua vertical usa página do cabeçalho e centímetros desde a margem',
      () {
    mount(paragraphs: 120);
    editor.headerFooter.enter(header: true, pageIndex: 1);
    expect(
        nativeHost
            .querySelector('.dq-office-vruler-slot')!
            .getAttribute('data-page'),
        '1');
    final setup = editor.pageGraph.pages[1].setup;
    final track = nativeHost.querySelector('.dq-office-vruler-track')!;
    final origin = int.parse(track.getAttribute('data-ruler-origin-twips')!);
    expect(origin, setup.marginTopTwips);
    final numbers = nativeHost.querySelectorAll('.dq-office-vruler-number');
    var checked = false;
    for (var i = 0; i < numbers.length; i++) {
      final number = numbers.item(i)! as web.HTMLElement;
      final y = double.parse(number.style.top.replaceAll('px', ''));
      if (number.textContent == '1' && y > origin * editor.pxPerTwip) {
        expect(y, closeTo((origin + 1440 / 2.54) * editor.pxPerTwip, 0.01));
        checked = true;
      }
    }
    expect(checked, isTrue);
  });

  test('arrastar recuo da caixa selecionada altera seu texto, não a âncora',
      () {
    mount();
    final pos = insertTextBox(editor, enterEditing: false)!;
    editor.view.dispatch(editor.state.tr
      ..setSelection(NodeSelection.create(editor.state.doc, pos)));
    final before = editor.state.doc;
    final marker = nativeHost.querySelector('.dq-office-indent-left')!;
    final rect = marker.getBoundingClientRect();
    marker.dispatchEvent(web.MouseEvent(
        'pointerdown',
        web.MouseEventInit(
            bubbles: true, cancelable: true, clientX: rect.left.round())));
    expect(editor.textBoxSession.isActive, isTrue);
    nativeHost.querySelector('.dq-office-ruler-wrap')!.dispatchEvent(
        web.MouseEvent(
            'pointerup',
            web.MouseEventInit(
                bubbles: true, clientX: (rect.left + 10).round())));
    expect(editor.activeView.state.doc.child(0).attrs['style']['indentTwips'],
        150);
    expect(editor.state.doc, same(before));
  });

  test('selecionar imagem mantém contagem do documento', () {
    mount();
    final image = schema.node('image',
        {'src': 'data:image/png;base64,AAAA', 'width': 1440, 'height': 720});
    editor.openDocument(schema.node(
        'doc',
        null,
        Fragment.from([
          schema.node('paragraph', null,
              Fragment.from([schema.text('um dois '), image]))
        ])));
    editor.view.dispatch(editor.state.tr
      ..setSelection(NodeSelection.create(editor.state.doc, 9)));
    expect(nativeHost.querySelector('.dq-office-statusbar')!.textContent,
        contains('2 palavras'));
  });
  test('redimensionar pelo canto mantém a borda oposta e não rola cabeçalho',
      () async {
    mount();
    editor.headerFooter.enter(header: true, pageIndex: 0);
    final pos = insertTextBox(editor)!;
    editor.activeView.dispatch(
        editor.activeView.state.tr..insertText('Texto visível após arrastar'));
    editor.textBoxSession.exit();
    final owner = editor.activeView;
    final tr = owner.state.tr
      ..setNodeMarkup(pos, null,
          {...owner.state.doc.nodeAt(pos)!.attrs, 'positionHAlign': 'right'});
    tr.setSelection(NodeSelection.create(tr.doc, pos));
    owner.dispatch(tr);
    web.DOMRect rect() => nativeHost
        .querySelector('.dq-office-hf-surface .dq-office-text-box')!
        .getBoundingClientRect();
    final beforeDoc = owner.state.doc;
    final before = rect();
    final handle = nativeHost.querySelector('[data-handle="nw"]')!;
    final grip = handle.getBoundingClientRect();
    handle.dispatchEvent(web.MouseEvent(
        'pointerdown',
        web.MouseEventInit(
            bubbles: true,
            cancelable: true,
            clientX: grip.left.round(),
            clientY: grip.top.round())));
    nativeHost.querySelector('.dq-office-overlay')!.dispatchEvent(
        web.MouseEvent(
            'pointerup',
            web.MouseEventInit(
                bubbles: true,
                clientX: grip.left.round() - 30,
                clientY: grip.top.round() - 15)));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final after = rect();
    expect(after.left, closeTo(before.left - 30, 0.2));
    expect(after.top, closeTo(before.top - 15, 0.2));
    expect(after.right, closeTo(before.right, 0.2));
    expect(after.bottom, closeTo(before.bottom, 0.2));
    final surface = nativeHost.querySelector('.dq-office-hf-surface')!;
    expect(surface.scrollTop, 0);
    expect(
        after.top, greaterThanOrEqualTo(surface.getBoundingClientRect().top));
    expect(surface.textContent, contains('Texto visível após arrastar'));
    editor.runCommand('undo');
    expect(owner.state.doc.eq(beforeDoc), isTrue);
  });
}
