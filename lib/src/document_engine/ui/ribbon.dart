/// A ribbon do editor Word: abas, painel de grupos, aba CONTEXTUAL de
/// tabela e o realce de estado (B aceso quando a seleção está em negrito).
///
/// Cada aba constrói seus grupos em `tabs/*.dart`; a ribbon só orquestra —
/// registro de abas, troca de painel, visibilidade contextual e reflexo do
/// estado do modelo nos controles.
library;

import 'dart:convert';

import '../../platform/dom.dart';
import '../office/run_formatting.dart';
import 'controller.dart';
import 'menu.dart';
import 'ribbon_actions.dart' as actions;
import 'table_ops.dart' as table_ops;
import 'tabs/file_tab.dart';
import 'tabs/header_footer_tab.dart';
import 'tabs/home_tab.dart';
import 'tabs/insert_tab.dart';
import 'tabs/design_tab.dart';
import 'tabs/layout_tab.dart';
import 'tabs/view_tab.dart';
import 'tabs/references_tab.dart';
import 'tabs/review_tab.dart';
import 'tabs/object_format_tab.dart';
import 'tabs/table_design_tab.dart';
import 'tabs/table_layout_tab.dart';

/// O que um builder de aba recebe: o controlador, o kit de DOM e os
/// registradores de controles com estado (botões de marca, select de
/// estilos).
final class RibbonContext {
  RibbonContext(this.controller, this.kit, this._ribbon);

  final OfficeWordController controller;
  final OfficeDomKit kit;
  final OfficeRibbon _ribbon;

  /// Botão de marca (negrito, itálico…): roda o MESMO comando do atalho e
  /// fica registrado para o realce de estado.
  DomElement markButton(String mark, String text, String title, String cssClass,
      {String? icon}) {
    final button = kit.button(
        text, title, () => _ribbon.controller.runCommand(mark),
        extraClass: cssClass, icon: icon);
    _ribbon._markButtons[mark] = button;
    return button;
  }

  void registerStyleSelect(DomElement select) {
    _ribbon._styleSelect = select;
  }

  /// Select cujo valor acompanha uma marca com atributo `value` (família e
  /// tamanho da fonte). A seleção nativa é sincronizada antes de cada ação,
  /// e o `selectionchange` atualiza estes controles sem editar o documento.
  void registerMarkValueSelect(
      String mark, DomElement select, String fallback) {
    _ribbon._markValueSelects[mark] = (element: select, fallback: fallback);
  }

  /// Combobox de fonte/tamanho: o realce de estado escreve nele o valor
  /// EFETIVO da seleção (marca → estilo do parágrafo), ou VAZIO quando a
  /// seleção mistura valores — o comportamento do Word.
  void registerInlineCombo(String mark, OfficeComboBox combo) {
    _ribbon._inlineCombos[mark] = combo;
  }

  /// Campo numérico ligado a uma chave de `attrs['style']` do parágrafo
  /// (recuos e espaçamento da aba Layout). O realce de estado escreve o
  /// valor do bloco corrente convertido para a unidade do campo:
  /// [toPoints] = pontos (espaçamento), senão centímetros (recuo).
  void registerBlockStyleField(String styleKey, DomElement input,
      {required bool toPoints}) {
    _ribbon._blockStyleFields[styleKey] = (element: input, points: toPoints);
  }

  /// Botão de uma variante de marca (subscrito/sobrescrito).
  void registerMarkValueButton(String mark, String value, DomElement button) {
    _ribbon._markValueButtons[(mark: mark, value: value)] = button;
  }

  /// Controle cujo realce NÃO vem de uma marca, de um estilo ou de uma chave
  /// de `attrs['style']` — é o caso dos botões e campos de tabela, que
  /// refletem atributos do nó `tableRow`/`tableCell` da seleção.
  ///
  /// O hook roda a cada [OfficeRibbon.refreshState] e só pode LER o modelo:
  /// a UI reflete o documento, nunca o contrário. Sem ele, cada aba
  /// contextual teria de reimplementar "o botão está aceso?" com um listener
  /// próprio de seleção.
  void registerRefresh(void Function() hook) => _ribbon._refreshHooks.add(hook);

  /// Keep keyboard focus visible in a gallery's independently clipped track,
  /// including when its group has moved into a collapsed ribbon panel.
  void revealGalleryFocus(DomElement track) {
    track.addEventListener('focusin', (event) {
      final target = event.target;
      if (target is DomElement) _ribbon._revealHorizontal(track, target);
    });
  }

  /// Cartão da GALERIA de estilos, indexado pelo `w:styleId`.
  ///
  /// Pelo ID e não pelo NOME: o nome é rótulo e muda (o menu do cartão
  /// renomeia), enquanto o id é o que o bloco carrega em `word.styleId`.
  /// Comparar nomes também quebraria em qualquer DOCX não-português, onde o
  /// "Título 1" da galeria se chama `Heading1` no modelo.
  void registerStyleCard(String styleId, DomElement card) {
    _ribbon._styleCards[styleId] = card;
  }
}

class OfficeRibbon {
  OfficeRibbon(this.controller) : kit = OfficeDomKit(controller.adapter) {
    _restorePreferences();
  }

  static const preferenceKey = 'dart_quill.office.ribbon.v1';

  final OfficeWordController controller;
  final OfficeDomKit kit;

  /// As abas que só existem com a seleção dentro de uma tabela. São DUAS,
  /// como no Word: a estrutura ("Tabela Layout") e a aparência ("Design da
  /// Tabela") são grupos grandes demais para caber numa aba só.
  static const List<String> tableTabKeys = ['tableDesign', 'tableLayout'];

  /// A aba de OBJETO (imagem ou caixa de texto selecionada). O rótulo troca
  /// com o tipo do objeto, como no Word ("Formato de Imagem" × "Formato da
  /// Forma"), e por isso ele é escrito em [refreshContextual], não na
  /// construção.
  static const String objectTabKey = 'objectFormat';

  /// Todas as abas que nascem escondidas e aparecem por CONTEXTO: as duas de
  /// tabela, a de cabeçalho/rodapé e a de objeto.
  static const List<String> contextualTabKeys = [
    ...tableTabKeys,
    'headerfooter',
    objectTabKey,
  ];

  final Map<String, DomElement> _tabs = {};
  final Map<String, DomElement> _markButtons = {};
  final Map<String, ({DomElement element, String fallback})> _markValueSelects =
      {};
  final Map<String, OfficeComboBox> _inlineCombos = {};
  final Map<String, ({DomElement element, bool points})> _blockStyleFields = {};
  final Map<({String mark, String value}), DomElement> _markValueButtons = {};
  final Map<String, DomElement> _styleCards = {};
  final List<void Function()> _refreshHooks = [];
  DomElement? _styleSelect;
  DomElement? _root;
  DomElement? _displayOptions;
  bool _singleLine = false;
  String _displayMode = 'automatic';
  int _automaticWidth = -1;
  int _automaticHeight = -1;
  bool _tabsOnly = false;
  bool _temporary = false;
  DomEventListener? _outsidePointerDown;
  DomEventListener? _displayKeyDown;
  DomElement? _body;
  DomElement? _viewport;
  DomElement? _leftPaddle;
  DomElement? _rightPaddle;
  DomElement? _tabOverflow;
  DomElement? _tabBar;
  int _layoutWidth = -1;
  String _tabLayoutKey = '';
  final List<DomElement> _groups = [];

  /// A aba em exibição — para [rebuildActiveTab] refazer a MESMA aba quando
  /// o catálogo de estilos muda por fora de uma transação.
  String _activeTabKey = 'home';

  /// Estado anterior da sessão de cabeçalho/rodapé — a aba contextual só é
  /// forçada na TRANSIÇÃO para ativa.
  bool _headerFooterWasActive = false;
  bool _tableWasActive = false;

  /// O mesmo, para a seleção de objeto; e o rótulo em exibição na aba dele.
  bool _objectWasSelected = false;
  String _objectTabLabel = 'Formato de Imagem';

  /// A ribbon completa (modo word), com abas.
  DomElement build() {
    final ribbon = kit.el('div', 'dq-office-ribbon');
    _root = ribbon;
    if (_singleLine) ribbon.classes.add('dq-office-ribbon-single-line');
    if (_tabsOnly) ribbon.classes.add('dq-office-ribbon-tabs-only');

    final tabs = kit.el('div', 'dq-office-ribbon-tabs');
    _tabBar = tabs;
    for (final (key, label) in const [
      ('file', 'Arquivo'),
      ('home', 'Página Inicial'),
      ('insert', 'Inserir'),
      ('design', 'Design'),
      ('layout', 'Layout'),
      ('references', 'Referências'),
      ('review', 'Revisão'),
      ('view', 'Exibir'),
      ('tableDesign', 'Design da Tabela'),
      ('tableLayout', 'Tabela Layout'),
      ('headerfooter', 'Cabeçalho e Rodapé'),
      (objectTabKey, 'Formato de Imagem'),
    ]) {
      final tab = kit.el('button', 'dq-office-ribbon-tab');
      tab.setAttribute('type', 'button');
      tab.appendText(label);
      _tabs[key] = tab;
      if (contextualTabKeys.contains(key)) {
        // Contextual: só existe enquanto a seleção está numa tabela, ou
        // enquanto o modo cabeçalho/rodapé está aberto.
        tab.classes.add('dq-office-ribbon-tab-contextual');
        tab.classes.add('dq-office-ribbon-tab-hidden');
      }
      tab.addEventListener('mousedown', (event) => event.preventDefault());
      tab.addEventListener('click', (_) => _activateTab(key));
      tab.addEventListener('dblclick', (_) => _setTabsOnly(!_tabsOnly));
      tabs.append(tab);
    }
    _tabOverflow = kit.button('⌄', 'Mais guias', () {
      openMenu(controller, 'ribbon:tabs', _tabOverflow!, [
        for (final entry in _tabs.entries)
          if (!entry.value.classes.contains('dq-office-ribbon-tab-hidden'))
            OfficeMenuEntry(
                label: entry.value.textContent ?? entry.key,
                checked: entry.key == _activeTabKey,
                onSelect: () => _activateTab(entry.key)),
      ]);
    }, extraClass: 'dq-office-ribbon-tab-overflow');
    tabs.append(_tabOverflow!);
    ribbon.append(tabs);

    _body = kit.el('div', 'dq-office-ribbon-content');
    final viewport = kit.el('div', 'dq-office-ribbon-viewport');
    _viewport = viewport;
    viewport.append(_body!);
    _leftPaddle = kit.button(
        '‹', 'Rolar faixa para a esquerda', () => _scrollRibbon(-1),
        extraClass: 'dq-office-ribbon-paddle dq-office-ribbon-paddle-left');
    _rightPaddle = kit.button(
        '›', 'Rolar faixa para a direita', () => _scrollRibbon(1),
        extraClass: 'dq-office-ribbon-paddle dq-office-ribbon-paddle-right');
    viewport.append(_leftPaddle!);
    viewport.append(_rightPaddle!);
    _body!.addEventListener('scroll', (_) => _updatePaddles());
    _body!.addEventListener('focusin', (event) {
      final target = event.target;
      if (target is! DomElement) return;
      final body = _body!;
      final total = _groups.fold(14, (sum, group) => sum + group.offsetWidth);
      _revealHorizontal(body, target,
          leading: body.scrollLeft > 0 ? 24 : 0,
          trailing: body.scrollLeft + body.clientWidth < total - 1 ? 24 : 0);
      _updatePaddles();
    });
    _displayOptions = kit.button(
        '⌄', 'Opções de Exibição da Faixa', _openDisplayOptions,
        extraClass: 'dq-office-ribbon-display-options');
    _displayOptions!.setAttribute('aria-haspopup', 'true');
    viewport.append(_displayOptions!);
    ribbon.append(viewport);
    _outsidePointerDown = (event) {
      if (!_temporary || ribbon.contains(event.target)) return;
      // Popups/diálogos pertencem à interação com a faixa. Superfícies
      // de cabeçalho, caixas e adornos também vivem no overlay, mas são
      // documento: clicar nelas deve recolher a faixa temporária.
      DomNode? node = event.target;
      while (node != null) {
        if (node is DomElement &&
            (node.classes.contains('dq-office-popup') ||
                node.classes.contains('dq-office-dialog'))) return;
        node = node.parentNode;
      }
      _setTemporary(false);
    };
    _displayKeyDown = (event) {
      if (event is! DomKeyboardEvent ||
          event.key != 'Escape' ||
          !_temporary ||
          controller.overlay.hasOpenPopups) return;
      _setTemporary(false);
      controller.activeView.focus();
      event.preventDefault();
      event.stopPropagation();
    };
    controller.adapter.document
        .addEventListener('pointerdown', _outsidePointerDown!);
    controller.adapter.document.addEventListener('keydown', _displayKeyDown!);
    showTab('home');
    return ribbon;
  }

  void _activateTab(String key) {
    showTab(key);
    if (_tabsOnly) _setTemporary(true);
  }

  void _setTemporary(bool open) {
    _temporary = _tabsOnly && open;
    if (_temporary) {
      _root?.classes.add('dq-office-ribbon-temporary');
    } else {
      _root?.classes.remove('dq-office-ribbon-temporary');
      controller.overlay.closeGroup('ribbon:group');
    }
    for (final entry in _tabs.entries) {
      entry.value.setAttribute('aria-expanded',
          '${entry.key == _activeTabKey && (!_tabsOnly || _temporary)}');
    }
    if (_temporary) {
      _layoutWidth = -1;
      refreshLayout();
    }
  }

  void _setTabsOnly(bool enabled) {
    _displayMode = enabled ? 'tabs' : 'always';
    _savePreferences();
    _applyTabsOnly(enabled);
    refreshLayout();
    controller.activeView.focus();
  }

  void _applyTabsOnly(bool enabled) {
    _tabsOnly = enabled;
    if (enabled) {
      _root?.classes.add('dq-office-ribbon-tabs-only');
    } else {
      _root?.classes.remove('dq-office-ribbon-tabs-only');
    }
    _setTemporary(false);
    _layoutWidth = -1;
  }

  void _setSingleLine(bool enabled) {
    _singleLine = enabled;
    _automaticWidth = -1;
    _savePreferences();
    if (enabled) {
      _root?.classes.add('dq-office-ribbon-single-line');
    } else {
      _root?.classes.remove('dq-office-ribbon-single-line');
    }
    rebuildActiveTab();
    if (_tabsOnly) _setTemporary(false);
    controller.activeView.focus();
  }

  void _restorePreferences() {
    final adapter = controller.adapter;
    if (adapter is! DomPreferenceStoreAdapter) return;
    try {
      final raw =
          (adapter as DomPreferenceStoreAdapter).readPreference(preferenceKey);
      if (raw == null) return;
      final value = jsonDecode(raw);
      if (value is! Map || value['version'] != 1) return;
      if (!['classic', 'single'].contains(value['layout']) ||
          !['automatic', 'always', 'tabs'].contains(value['display'])) return;
      _singleLine = value['layout'] == 'single';
      _displayMode = value['display'] as String;
      _tabsOnly = _displayMode == 'tabs';
    } catch (_) {
      // Private mode, blocked storage or invalid data must not block editing.
    }
  }

  void _savePreferences() {
    final adapter = controller.adapter;
    if (adapter is! DomPreferenceStoreAdapter) return;
    try {
      (adapter as DomPreferenceStoreAdapter).writePreference(
          preferenceKey,
          jsonEncode({
            'version': 1,
            'layout': _singleLine ? 'single' : 'classic',
            'display': _displayMode
          }));
    } catch (_) {
      // The current editor still retains the choice for this session.
    }
  }

  void _refreshAutomaticDisplay() {
    if (_displayMode != 'automatic' || !controller.viewReady) return;
    final host = controller.hostElement;
    final canvas = host.querySelector('.dq-office-canvas');
    if (canvas == null || host.clientWidth <= 0 || host.clientHeight <= 0)
      return;
    if (_automaticWidth == host.clientWidth &&
        _automaticHeight == host.clientHeight) return;
    _automaticWidth = host.clientWidth;
    _automaticHeight = host.clientHeight;
    // Compare the editing area with the ribbon expanded, even when it is
    // currently collapsed. This avoids a resize/expand/collapse feedback loop.
    final ribbonHeight = _singleLine ? 42 : 104;
    final expandedCanvasHeight =
        canvas.clientHeight - (_tabsOnly ? ribbonHeight : 0);
    final expandedArea = canvas.clientWidth * expandedCanvasHeight;
    final targetArea = host.clientWidth * host.clientHeight * .67;
    final collapse = expandedArea <= targetArea;
    if (collapse == _tabsOnly) return;
    controller.overlay.closeTransient();
    _applyTabsOnly(collapse);
  }

  void _openDisplayOptions() {
    openMenu(controller, 'ribbon:display', _displayOptions!, [
      const OfficeMenuEntry(label: 'Layout da faixa', enabled: false),
      OfficeMenuEntry(
          label: 'Faixa clássica',
          checked: !_singleLine,
          onSelect: () => _setSingleLine(false)),
      OfficeMenuEntry(
          label: 'Faixa de uma linha',
          checked: _singleLine,
          onSelect: () => _setSingleLine(true)),
      const OfficeMenuEntry.separator(),
      const OfficeMenuEntry(label: 'Mostrar faixa', enabled: false),
      OfficeMenuEntry(
          label: 'Sempre mostrar a faixa',
          checked: _displayMode == 'always',
          onSelect: () => _setTabsOnly(false)),
      OfficeMenuEntry(
          label: 'Mostrar somente guias',
          checked: _displayMode == 'tabs',
          onSelect: () => _setTabsOnly(true)),
      OfficeMenuEntry(
          label: 'Ajustar automaticamente',
          checked: _displayMode == 'automatic',
          onSelect: () {
            _displayMode = 'automatic';
            _automaticWidth = -1;
            _savePreferences();
            refreshLayout();
            controller.activeView.focus();
          }),
    ]);
  }

  void dispose() {
    final pointer = _outsidePointerDown;
    final key = _displayKeyDown;
    if (pointer != null)
      controller.adapter.document.removeEventListener('pointerdown', pointer);
    if (key != null)
      controller.adapter.document.removeEventListener('keydown', key);
    _outsidePointerDown = null;
    _displayKeyDown = null;
  }

  /// Um contexto de construção SEM painel de abas.
  ///
  /// É o que permite a quickbar (e qualquer outra mini-UI) usar os mesmos
  /// construtores de controle da ribbon e herdar de graça o realce de
  /// estado: os controles se registram nesta instância e [refreshState] os
  /// atualiza. Sem isto, cada mini-UI reimplementaria "o B está aceso?".
  RibbonContext contextFor() => RibbonContext(controller, kit, this);

  /// A toolbar compacta do modo flow: uma linha, sem abas.
  DomElement buildCompact() {
    final ribbon = kit.el('div', 'dq-office-ribbon');
    final content = kit.el('div', 'dq-office-ribbon-compact');
    final context = RibbonContext(controller, kit, this);
    for (final control in buildCompactControls(context)) {
      content.append(control);
    }
    ribbon.append(content);
    return ribbon;
  }

  /// Reconstrói a aba corrente. É o caminho de quem mexeu numa FONTE de
  /// dados da ribbon (a galeria de estilos), não no estado da seleção —
  /// [refreshState] só reflete o modelo nos controles que já existem.
  void rebuildActiveTab() {
    if (_body != null) showTab(_activeTabKey);
  }

  void showTab(String key) {
    final body = _body;
    if (body == null) return;
    _activeTabKey = key;
    _tabs.forEach((tabKey, tab) {
      tab.setAttribute(
          'aria-expanded', '${tabKey == key && (!_tabsOnly || _temporary)}');
      if (tabKey == key) {
        tab.classes.add('dq-office-ribbon-tab-active');
      } else {
        tab.classes.remove('dq-office-ribbon-tab-active');
      }
    });
    controller.overlay.closeGroup('ribbon:group');
    kit.clear(body);
    _groups.clear();
    _layoutWidth = -1;
    // A aba anterior foi descartada: qualquer popup ancorado nela (paleta,
    // lista de fontes) perdeu o âncora e não pode continuar aberto.
    controller.overlay.closeAll();
    _markButtons.clear();
    _markValueSelects.clear();
    _inlineCombos.clear();
    _blockStyleFields.clear();
    _markValueButtons.clear();
    _styleCards.clear();
    _refreshHooks.clear();
    _styleSelect = null;

    final context = RibbonContext(controller, kit, this);
    final groups = switch (key) {
      'design' => buildDesignTab(context),
      'layout' => buildLayoutTab(context),
      'view' => buildViewTab(context),
      'references' => buildReferencesTab(context),
      'review' => buildReviewTab(context),
      'insert' => buildInsertTab(context),
      'file' => buildFileTab(context),
      'tableDesign' => buildTableDesignTab(context),
      'tableLayout' => buildTableLayoutTab(context),
      'headerfooter' => buildHeaderFooterTab(context),
      objectTabKey => buildObjectFormatTab(context),
      _ =>
        _singleLine ? buildSingleLineHomeTab(context) : buildHomeTab(context),
    };
    for (final group in groups) {
      _groups.add(group);
      body.append(group);
      final label = group.getAttribute('data-group-label');
      final collapseIcon = _collapsibleGroupIcons[label];
      if (collapseIcon != null) {
        final rows = group.querySelector('.dq-office-ribbon-rows')!;
        late final DomElement trigger;
        trigger = kit.button(label!, 'Expandir $label', () {
          final wasOpen = trigger.getAttribute('aria-expanded') == 'true';
          controller.overlay.closeGroup('ribbon:group');
          if (wasOpen) return;
          final panel = kit.el('div', 'dq-office-ribbon-group-panel');
          panel.setAttribute('aria-label', label);
          final available = controller.hostElement.clientWidth - 24;
          if (available > 0)
            panel.setAttribute('style', 'max-width:${available}px;');
          panel.append(rows);
          panel.addEventListener('keydown', (event) {
            if (event is! DomKeyboardEvent || event.key != 'Escape') return;
            event.preventDefault();
            event.stopPropagation();
            controller.overlay.closeGroup('ribbon:group');
            controller.adapter.focus(trigger);
          });
          trigger.setAttribute('aria-expanded', 'true');
          controller.overlay.open('ribbon:group', panel,
              anchor: trigger, allowInputFocus: true, onClose: () {
            group.append(rows);
            trigger.setAttribute('aria-expanded', 'false');
          });
          final firstControl = panel.querySelector('input,button');
          if (firstControl != null) controller.adapter.focus(firstControl);
        },
            icon: collapseIcon,
            extraClass:
                'dq-office-btn-big dq-office-btn-labeled dq-office-ribbon-group-trigger');
        trigger.setAttribute('aria-haspopup', 'true');
        trigger.setAttribute('aria-expanded', 'false');
        group.append(trigger);
      }
    }
    refreshState();
    refreshLayout();
  }

  // Group names are not global identities: Layout's Paragraph contains
  // measurements and remains exposed, unlike Home's formatting group.
  Map<String, String> get _collapsibleGroupIcons => switch (_activeTabKey) {
        'home' => const {'Parágrafo': 'align-left', 'Fonte': 'fontcolor'},
        'insert' => const {'Cabeçalho e Rodapé': 'editheader'},
        'tableDesign' => const {'Opções de Estilo da Tabela': 'inserttable', 'Estilos de Tabela': 'inserttable'},
        'tableLayout' => const {
          'Dados': 'table-to-text',
          'Alinhamento': 'align-center',
          'Tamanho da Célula': 'advanced-ratio',
          'Mesclar': 'merge-cells',
          'Linhas e Colunas': 'rows-and-columns',
          'Tabela': 'select-tool',
        },
        _ => const {},
      };

  /// Compacta grupos antes de habilitar as setas. Mede o contêiner do
  /// editor, inclusive quando ele ocupa apenas parte da janela.
  void refreshLayout() {
    final viewport = _viewport;
    final body = _body;
    if (viewport == null || body == null) return;
    final focus = _captureLayoutFocus();
    _refreshAutomaticDisplay();
    final width = (_root?.clientWidth ?? viewport.clientWidth) - 28;
    if (width <= 0) return;
    _refreshTabs(width);
    if (_tabsOnly && !_temporary) {
      _restoreLayoutFocus(focus);
      return;
    }
    if (_layoutWidth == width) return;
    _layoutWidth = width;
    controller.overlay.closeTransient();
    body.classes.remove('dq-office-ribbon-clipboard-compact');
    body.classes.remove('dq-office-ribbon-font-compact');
    DomElement? gallery;
    for (final group in _groups) {
      group.classes.toggle('dq-office-ribbon-group-collapsed',
          _singleLine && group.getAttribute('data-single-line-collapse') == 'true');
      if (group.getAttribute('data-group-label') == 'Estilos') {
        gallery = group;
        // Cartão 92 + navegação 20 + gap 2 + padding/borda 19.
        gallery.setAttribute('style', 'width:133px;');
      }
    }
    int used() => _groups.fold(14, (sum, group) => sum + group.offsetWidth);
    if (!_singleLine) {
      if (used() > width)
        body.classes.add('dq-office-ribbon-clipboard-compact');
      if (used() > width) body.classes.add('dq-office-ribbon-font-compact');
    }
    for (final label in _collapsibleGroupIcons.keys) {
      if (used() <= width) break;
      for (final group in _groups) {
        if (group.getAttribute('data-group-label') == label) {
          group.classes.add('dq-office-ribbon-group-collapsed');
        }
      }
    }
    if (gallery != null) {
      final extraCards = ((width - used()) / 94).floor().clamp(0, 20);
      gallery.setAttribute('style', 'width:${133 + extraCards * 94}px;');
    }
    body.scrollLeft = 0;
    _updatePaddles();
    _restoreLayoutFocus(focus);
  }

  /// Capture before moving panel contents or hiding groups: both operations
  /// can reset the browser's activeElement to BODY.
  ({DomElement control, DomElement? group})? _captureLayoutFocus() {
    var control = _root?.querySelector(':focus');
    DomElement? group;
    final panel = controller.hostElement.querySelector('.dq-office-ribbon-group-panel');
    if (control == null && panel != null) {
      control = panel.querySelector(':focus') ??
          controller.overlay.focusedAnchorWithin(panel);
      if (control != null) {
        for (final candidate in _groups) {
          if (candidate.getAttribute('data-group-label') == panel.getAttribute('aria-label')) {
            group = candidate;
            break;
          }
        }
      }
    }
    if (control == null && _root != null) {
      control = controller.overlay.focusedAnchorWithin(_root!);
    }
    if (control == null) return null;
    for (final candidate in _groups) {
      if (candidate.contains(control)) group = candidate;
    }
    return (control: control, group: group);
  }

  void _restoreLayoutFocus(({DomElement control, DomElement? group})? saved) {
    if (saved == null) return; // Resizing must never steal document focus.
    var target = saved.control;
    if (_tabsOnly && !_temporary &&
        (saved.group != null || _viewport?.contains(target) == true)) {
      target = _tabs[_activeTabKey]!;
    } else if (target.offsetWidth == 0 || target.offsetHeight == 0) {
      final group = saved.group;
      if (group != null) {
        target = group.classes.contains('dq-office-ribbon-group-collapsed')
            ? group.querySelector('.dq-office-ribbon-group-trigger')!
            : group.querySelector('.dq-office-ribbon-rows input, .dq-office-ribbon-rows button')!;
      } else {
        target = (_tabOverflow?.offsetWidth ?? 0) > 0
            ? _tabOverflow! : _tabs[_activeTabKey]!;
      }
    }
    controller.adapter.focus(target);
    // Focusing the same element does not emit focusin. Re-reveal it after
    // changing gallery widths and resetting the ribbon's scroll position.
    for (final selector in ['.dq-office-stylegallery-track', '.dq-office-table-gallery-track']) {
      final track = _body?.querySelector(selector);
      if (track != null && track.contains(target)) _revealHorizontal(track, target);
    }
    if (_body?.contains(target) == true) {
      final body = _body!;
      final total = _groups.fold(14, (sum, group) => sum + group.offsetWidth);
      _revealHorizontal(body, target,
          leading: body.scrollLeft > 0 ? 24 : 0,
          trailing: body.scrollLeft + body.clientWidth < total - 1 ? 24 : 0);
      _updatePaddles();
    }
  }

  void _scrollRibbon(int direction) {
    final body = _body!;
    controller.overlay.closeTransient();
    body.scrollBy(
        direction * (body.clientWidth - 64).clamp(100, 600).toDouble(), 0);
    _updatePaddles();
  }

  void _revealHorizontal(DomElement viewport, DomElement target,
      {int leading = 0, int trailing = 0}) {
    final bounds = controller.adapter.getElementBounds(viewport);
    final focused = controller.adapter.getElementBounds(target);
    if (bounds == null || focused == null || viewport.clientWidth <= 0) return;
    final left = (bounds['left'] as num).toDouble() + leading;
    final right = (bounds['right'] as num).toDouble() - trailing;
    final start = (focused['left'] as num).toDouble();
    final end = (focused['right'] as num).toDouble();
    final delta = start < left ? start - left : end > right ? end - right : 0.0;
    // Instant scrolling is intentional: the parent ribbon must measure the
    // already-revealed card when the same focus event bubbles from a gallery.
    if (delta != 0) viewport.scrollBy(delta, 0);
  }

  void _updatePaddles() {
    final body = _body!;
    final total = _groups.fold(14, (sum, group) => sum + group.offsetWidth);
    _leftPaddle?.setAttribute(
        'style', body.scrollLeft > 0 ? '' : 'display:none;');
    _rightPaddle?.setAttribute('style',
        body.scrollLeft + body.clientWidth < total - 1 ? '' : 'display:none;');
  }

  void _refreshTabs(int width) {
    final bar = _tabBar;
    if (bar == null) return;
    final key = '$width:$_activeTabKey:' +
        _tabs.entries
            .where((entry) =>
                !entry.value.classes.contains('dq-office-ribbon-tab-hidden'))
            .map((entry) => '${entry.key}:${entry.value.textContent}')
            .join('|');
    if (_tabLayoutKey == key) return;
    _tabLayoutKey = key;
    var used = 48;
    var overflow = false;
    // A guia ativa continua visível; o menu dá acesso a todas as guias.
    for (final tab in _tabs.values) {
      tab.classes.remove('dq-office-ribbon-tab-overflowed');
    }
    final active = _tabs[_activeTabKey];
    used += active?.offsetWidth ?? 0;
    for (final tab in _tabs.values) {
      if (tab == active || tab.classes.contains('dq-office-ribbon-tab-hidden'))
        continue;
      used += tab.offsetWidth;
      if (used > width) {
        tab.classes.add('dq-office-ribbon-tab-overflowed');
        overflow = true;
      }
    }
    _tabOverflow?.setAttribute('style', overflow ? '' : 'display:none;');
  }

  /// A shell é CONTEXTUAL: as duas abas de tabela existem enquanto a
  /// seleção está numa tabela, e a de "Cabeçalho e Rodapé" segue a sessão de
  /// edição da região. Todas somem fora do contexto — voltando para Página
  /// Inicial se a que sumiu estava ativa.
  void refreshContextual() {
    if (!controller.viewReady) return;
    // A view ATIVA: uma tabela dentro do cabeçalho/rodapé em edição é uma
    // tabela como qualquer outra, e as abas dela têm de aparecer. Com a view
    // do corpo fixa aqui, editar o rodapé em tabela (o timbre do TR é um)
    // deixava o usuário sem nenhum comando de tabela.
    final inTable = table_ops.tableDepthOf(controller.activeView.state) != null;
    for (final key in tableTabKeys) {
      final tab = _tabs[key];
      if (tab != null) _setContextualVisible(tab, inTable);
    }

    if (inTable && !_tableWasActive) showTab('tableDesign');
    _tableWasActive = inTable;

    // Aba de OBJETO: existe enquanto há imagem/caixa selecionada, e o rótulo
    // segue o tipo — o Word chama a mesma faixa de "Formato de Imagem" ou
    // "Formato da Forma" conforme o que está selecionado.
    final objectTab = _tabs[objectTabKey];
    if (objectTab != null) {
      final target = actions.selectedObject(controller);
      if (target != null) {
        final label = officeObjectFormatTabLabel(controller);
        if (_objectTabLabel != label) {
          _objectTabLabel = label;
          kit.setText(objectTab, label);
          // A aba visível descreve o objeto ERRADO enquanto não é refeita:
          // trocar de uma imagem para uma caixa muda o rótulo e os controles.
          if (_activeTabKey == objectTabKey) showTab(objectTabKey);
        }
      }
      _setContextualVisible(objectTab, target != null);
      // Selecionar um objeto TROCA a aba, como no Word. Só na transição, para
      // não impedir o usuário de olhar outra aba com o objeto selecionado.
      if (target != null && !_objectWasSelected) showTab(objectTabKey);
      _objectWasSelected = target != null;
    }

    final region = _tabs['headerfooter'];
    if (region == null) return;
    final active = controller.headerFooter.isActive;
    _setContextualVisible(region, active);
    // Entrar no modo TROCA a aba, como no Word — o usuário não deveria ter de
    // procurar os comandos de cabeçalho depois do duplo clique. Só na
    // TRANSIÇÃO: forçar a aba a cada refresh impediria olhar outra aba com o
    // modo aberto.
    if (active && !_headerFooterWasActive) showTab('headerfooter');
    _headerFooterWasActive = active;
  }

  void _setContextualVisible(DomElement tab, bool visible) {
    if (visible) {
      tab.classes.remove('dq-office-ribbon-tab-hidden');
      return;
    }
    tab.classes.add('dq-office-ribbon-tab-hidden');
    if (tab.classes.contains('dq-office-ribbon-tab-active')) showTab('home');
  }

  /// Acende os botões conforme a seleção. Leitura pura do estado: a UI
  /// reflete o modelo, nunca o contrário.
  void refreshState() {
    if (!controller.viewReady) return;
    // A view ATIVA: com o modo cabeçalho/rodapé aberto, o N aceso tem de
    // descrever a seleção que está dentro da região, não a que ficou parada
    // no corpo.
    final state = controller.activeView.state;
    final selection = state.selection;

    bool activeFor(String name) {
      final type = controller.schema.marks[name];
      if (type == null) return false;
      if (officeBooleanRunProperties.containsKey(name)) {
        if (selection.empty) {
          return officeRunFlag(name, state.storedMarks ?? selection.fromRes.marks(),
              inherited: name == 'bold' && officeInheritedBold(selection.fromRes.parent));
        }
        var seen = false;
        var all = true;
        for (final range in selection.ranges) {
          state.doc.nodesBetween(range.fromRes.pos, range.toRes.pos, (node, pos, parent, index) {
            if (node.isText && node.text!.trim().isNotEmpty) {
              seen = true;
              all = all && officeRunFlag(name, node.marks,
                  inherited: name == 'bold' && officeInheritedBold(parent));
            }
            return true;
          });
        }
        return seen && all;
      }
      if (selection.empty) {
        // No caret valem as storedMarks — o que a PRÓXIMA digitação usará.
        final marks = state.storedMarks ?? selection.fromRes.marks();
        return marks.any((mark) => mark.type == type);
      }
      return state.doc.rangeHasMark(selection.from, selection.to, type);
    }

    _markButtons.forEach((name, button) {
      if (activeFor(name)) {
        button.classes.add('dq-office-btn-active');
      } else {
        button.classes.remove('dq-office-btn-active');
      }
    });

    String? markValue(String name) {
      final type = controller.schema.marks[name];
      if (type == null) return null;
      final marks = selection.empty
          ? (state.storedMarks ?? selection.fromRes.marks())
          : state.doc.resolve(selection.from + 1).marks();
      for (final mark in marks) {
        if (mark.type == type) return mark.attrs['value'] as String?;
      }
      return null;
    }

    _markValueSelects.forEach((name, control) {
      var value = markValue(name) ?? control.fallback;
      if (name == 'size') value = value.replaceAll('pt', '');
      control.element.value = value;
    });

    // Fonte/tamanho: valor EFETIVO (marca direta → cascata de estilos do
    // documento) e VAZIO em seleção mista, como o Word mostra.
    _inlineCombos.forEach((name, combo) {
      combo.setValue(actions.effectiveInlineValue(controller, name));
    });

    if (_blockStyleFields.isNotEmpty) {
      final blockStyle = controller.currentBlockStyle();
      _blockStyleFields.forEach((key, field) {
        final raw = blockStyle?[key];
        final twips = raw is num ? raw.toDouble() : 0.0;
        final value = field.points ? twips / 20 : twips / 567;
        // Sem casas decimais quando o valor é redondo — "0" e não "0.00",
        // que é o que o Word mostra nesses spinners.
        field.element.value = value == value.roundToDouble()
            ? '${value.round()}'
            : value.toStringAsFixed(2);
      });
    }

    _markValueButtons.forEach((key, button) {
      if (markValue(key.mark) == key.value) {
        button.classes.add('dq-office-btn-active');
      } else {
        button.classes.remove('dq-office-btn-active');
      }
    });

    final block = selection.fromRes.parent;
    final level = block.type.name == 'heading' ? block.attrs['level'] : null;
    final current =
        level is int && level >= 1 && level <= 3 ? 'Título $level' : 'Normal';

    final style = _styleSelect;
    if (style != null) style.value = current;

    // O cartão aceso é o do ESTILO do bloco, resolvido pelo id — o nome do
    // cartão pode ter sido trocado pelo menu de contexto e não identifica
    // mais nada.
    final currentStyleId = actions.currentStyleId(controller);
    _styleCards.forEach((styleId, card) {
      if (styleId == currentStyleId) {
        card.classes.add('dq-office-stylecard-active');
      } else {
        card.classes.remove('dq-office-stylecard-active');
      }
    });

    for (final hook in _refreshHooks) {
      hook();
    }
  }
}
