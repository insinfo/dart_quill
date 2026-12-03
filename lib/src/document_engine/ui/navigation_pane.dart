library;

import '../../platform/dom.dart';
import '../layout/dom_renderer.dart';
import '../layout/page_graph.dart';
import '../model/index.dart';
import '../state/index.dart';
import 'controller.dart';
import 'table_of_contents.dart' show officeOutlineLevelOf;
import 'view_preferences.dart';

class OfficeNavigationHeading {
  const OfficeNavigationHeading(this.position, this.level, this.text);
  final int position;
  final int level;
  final String text;
}

/// O mapa do Word inclui títulos do corpo, excluindo tabelas e caixas.
List<OfficeNavigationHeading> officeNavigationHeadings(PMNode doc) {
  final result = <OfficeNavigationHeading>[];
  doc.descendants((node, pos, parent, index) {
    if (node.type.name == 'table' || node.type.name == 'textBox') return false;
    final level = node.isTextblock ? officeOutlineLevelOf(node) : 0;
    if (level != 0) {
      result.add(OfficeNavigationHeading(pos + 1, level, node.textContent));
      return false;
    }
    return true;
  });
  return result;
}

/// Barra lateral persistente. Não pertence ao overlay dos menus: trocar
/// de aba ou clicar na página não pode fechar a navegação.
class OfficeNavigationPane {
  OfficeNavigationPane(this.controller,
      {required this.searchContent,
      required this.onClosed,
      required this.onSearchShown})
      : _kit = OfficeDomKit(controller.adapter);

  final OfficeWordController controller;
  final DomElement searchContent;
  final void Function() onClosed;
  final void Function() onSearchShown;
  final OfficeDomKit _kit;
  DomElement? _root;
  DomElement? _list;
  final Map<String, DomElement> _tabs = {};
  bool isOpen = false;
  String section = 'pages';
  PMNode? _headingDoc;
  PageGraph? _pageGraph;
  List<OfficeNavigationHeading> _headings = const [];
  final Set<int> _collapsed = {};
  final List<DomElement> _pageButtons = [];
  final Map<int, DomElement> _previews = {};

  void open([String mode = 'pages']) {
    if (!isOpen) {
      _root ??= _build();
      controller.hostElement.append(_root!);
      controller.hostElement.classes.add('dq-office-app-nav');
      officeViewPreferences(controller).refreshLayout();
      isOpen = true;
    }
    showSection(mode);
    refreshLayout();
    _syncToggle();
  }

  void _syncToggle() {
    final checkbox =
        controller.hostElement.querySelector('input[data-view-navigation]');
    if (checkbox != null) checkbox.checked = isOpen;
  }

  void close() {
    if (!isOpen) return;
    isOpen = false;
    _root?.remove();
    controller.hostElement.classes.remove('dq-office-app-nav');
    // Reorganizar as folhas antes de restaurar o foco evita o scroll nativo
    // para a geometria antiga, seguido de outra compensação no ResizeObserver.
    officeViewPreferences(controller).refreshLayout();
    _syncToggle();
    onClosed();
  }

  DomElement _build() {
    final root = _kit.el('aside', 'dq-office-navigation');
    root.setAttribute('aria-label', 'Painel de Navegação');
    final heading = _kit.el('div', 'dq-office-navigation-heading');
    heading.appendText('Navegação');
    heading.append(_kit.button('×', 'Fechar Painel de Navegação', close));
    root.append(heading);
    final strip = _kit.el('div', 'dq-office-navigation-tabs');
    strip.setAttribute('role', 'tablist');
    const modes = {
      'pages': 'Páginas',
      'headings': 'Títulos',
      'find': 'Localizar'
    };
    for (final entry in modes.entries) {
      final tab =
          _kit.button(entry.value, entry.value, () => showSection(entry.key));
      tab.setAttribute('role', 'tab');
      tab.addEventListener('keydown', (event) {
        if (event is! DomKeyboardEvent) return;
        final keys = modes.keys.toList();
        final i = keys.indexOf(entry.key);
        final next = switch (event.key) {
          'ArrowRight' => (i + 1) % keys.length,
          'ArrowLeft' => (i + keys.length - 1) % keys.length,
          'Home' => 0,
          'End' => keys.length - 1,
          _ => -1,
        };
        if (next < 0) return;
        event.preventDefault();
        showSection(keys[next]);
        controller.adapter.focus(_tabs[keys[next]]!);
      });
      _tabs[entry.key] = tab;
      strip.append(tab);
    }
    root.append(strip);
    _list = _kit.el('div', 'dq-office-navigation-list');
    _list!.addEventListener('scroll', (_) => _renderVisiblePreviews());
    root.append(_list!);
    root.append(searchContent);
    root.addEventListener('keydown', (event) {
      if (event is DomKeyboardEvent && event.key == 'Escape') {
        event.preventDefault();
        event.stopPropagation();
        close();
      }
    });
    return root;
  }

  void showSection(String mode) {
    section = mode;
    for (final entry in _tabs.entries) {
      entry.value.setAttribute('aria-selected', '${entry.key == mode}');
      entry.value.setAttribute('tabindex', entry.key == mode ? '0' : '-1');
    }
    searchContent.setAttribute('style', mode == 'find' ? '' : 'display:none;');
    _list?.setAttribute('style', mode == 'find' ? 'display:none;' : '');
    _headingDoc = null;
    _pageGraph = null;
    refresh();
    if (mode == 'find') onSearchShown();
  }

  void refreshLayout() {
    if (!isOpen) return;
    final host = controller.hostElement;
    final canvas = host.querySelector('.dq-office-canvas');
    final ruler = host.querySelector('.dq-office-ruler-wrap');
    final target =
        ruler != null && !host.classes.contains('dq-office-hide-rulers')
            ? ruler
            : canvas;
    final bounds = target == null
        ? null
        : controller.adapter.getElementBounds(target, relativeTo: host);
    final status = host.querySelector('.dq-office-statusbar');
    final statusBounds = status == null
        ? null
        : controller.adapter.getElementBounds(status, relativeTo: host);
    _root?.setAttribute(
        'style',
        'top:${bounds?['top'] ?? 134}px;'
            'bottom:${statusBounds?['height'] ?? 24}px;');
    _renderVisiblePreviews();
  }

  void refresh() {
    if (!isOpen || !controller.viewReady) return;
    if (section == 'headings') {
      final doc = controller.view.state.doc;
      if (!identical(doc, _headingDoc)) {
        _collapsed.clear();
        _headingDoc = doc;
        _headings = officeNavigationHeadings(doc);
        _renderHeadings();
      }
      final pos = controller.view.state.selection.from;
      final current = _headings.where((h) => h.position <= pos).lastOrNull;
      for (final item in _list!.querySelectorAll('[data-heading-pos]')) {
        item.setAttribute('aria-current',
            '${item.getAttribute('data-heading-pos') == '${current?.position}'}');
      }
    } else if (section == 'pages') {
      final graph = controller.view.pageGraph;
      if (!identical(graph, _pageGraph)) {
        _pageGraph = graph;
        _kit.clear(_list!);
        _pageButtons.clear();
        _previews.clear();
        for (final page in graph.pages) {
          final button = _kit.button(
              '', 'Página ${page.index + 1}', () => goToPage(page.index),
              extraClass: 'dq-office-navigation-page');
          button.setAttribute('data-nav-page', '${page.index}');
          final preview = _kit.el('div', 'dq-office-navigation-preview');
          preview.setAttribute('aria-hidden', 'true');
          preview.setAttribute(
              'style',
              'width:120px;'
                  'height:${120 * page.setup.heightTwips / page.setup.widthTwips}px;');
          button.append(preview);
          button.appendText('${page.index + 1}');
          _pageButtons.add(button);
          _list!.append(button);
        }
      }
      for (var i = 0; i < _pageButtons.length; i++) {
        _pageButtons[i].setAttribute(
            'aria-current', '${i == controller.view.visiblePageIndex}');
      }
      _renderVisiblePreviews();
    }
    refreshLayout();
  }

  void _renderHeadings() {
    _kit.clear(_list!);
    if (_headings.isEmpty) {
      _list!.appendText(
          'Aplique estilos de título ao documento para vê-los aqui.');
      return;
    }
    int? hiddenLevel;
    for (var i = 0; i < _headings.length; i++) {
      final item = _headings[i];
      if (hiddenLevel != null && item.level > hiddenLevel) continue;
      hiddenLevel = null;
      final row = _kit.el('div', 'dq-office-navigation-heading-row');
      row.setAttribute('style', 'padding-left:${(item.level - 1) * 14}px;');
      final children =
          i + 1 < _headings.length && _headings[i + 1].level > item.level;
      if (children) {
        final collapsed = _collapsed.contains(item.position);
        final toggle = _kit.button(collapsed ? '▸' : '▾',
            '${collapsed ? 'Expandir' : 'Recolher'} ${item.text}', () {
          if (!_collapsed.add(item.position)) _collapsed.remove(item.position);
          _renderHeadings();
        });
        toggle.setAttribute('aria-expanded', '${!collapsed}');
        row.append(toggle);
        if (collapsed) hiddenLevel = item.level;
      }
      final button = _kit.button(item.text.isEmpty ? '(Sem título)' : item.text,
          item.text, () => goToPosition(item.position));
      button.setAttribute('data-heading-pos', '${item.position}');
      row.append(button);
      _list!.append(row);
    }
  }

  void _renderVisiblePreviews() {
    if (!isOpen || section != 'pages' || _list == null || _pageGraph == null)
      return;
    final visible = controller.adapter.getElementBounds(_list!);
    if (visible == null) return;
    final top = (visible['top'] as num).toDouble() - 240;
    final bottom = top + (visible['height'] as num).toDouble() + 480;
    for (var i = 0; i < _pageButtons.length; i++) {
      final bounds = controller.adapter.getElementBounds(_pageButtons[i]);
      if (bounds == null) continue;
      final y = (bounds['top'] as num).toDouble();
      final near = y + (bounds['height'] as num) >= top && y <= bottom;
      final slot =
          _pageButtons[i].querySelector('.dq-office-navigation-preview')!;
      if (near && !_previews.containsKey(i)) {
        final page = _pageGraph!.pages[i];
        final renderer = PageGraphDomRenderer(
            document: controller.adapter.document,
            editable: false,
            pxPerPt: 96 / 72);
        final preview = renderer.renderPage(page);
        preview.setAttribute('inert', '');
        preview.setAttribute(
            'style',
            '${preview.getAttribute('style')}'
                'transform-origin:0 0;transform:scale(${1800 / page.setup.widthTwips});');
        _previews[i] = preview;
        slot.append(preview);
      } else if (!near) {
        _previews.remove(i)?.remove();
      }
    }
  }

  void goToPosition(int position) {
    if (controller.textBoxSession.isActive) controller.textBoxSession.exit();
    if (controller.headerFooter.isActive) controller.headerFooter.exit();
    final view = controller.view;
    final pos = position.clamp(0, view.state.doc.content.size);
    view.dispatch(view.state.tr
      ..setSelection(Selection.near(view.state.doc.resolve(pos))));
    controller.revealSelection();
    view.focus();
    refresh();
  }

  void goToPage(int index) {
    final entries = controller.view.pageGraph.positionMap.entries;
    final entry = entries.where((e) => e.pageIndex == index).firstOrNull;
    if (entry != null) goToPosition(entry.docPosStart);
    // Inclusive folhas vazias e folhas que começam com continuação de tabela.
    final canvas = controller.hostElement.querySelector('.dq-office-canvas');
    if (canvas != null) {
      final top = index == 0 ? 0.0 : controller.view.projectedPageTop(index);
      canvas.scrollTop = top.round();
    }
  }
}
