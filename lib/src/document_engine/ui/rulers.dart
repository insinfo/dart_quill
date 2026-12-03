/// Réguas horizontal e vertical do editor Word.
///
/// Comportamento de referência (shell do docx_rendering / DocumentServer):
/// banda com a área útil branca sobre trilho cinza, tick de 0,25 cm, tick
/// médio de 0,5 cm, número por centímetro CONTADO A PARTIR DA MARGEM, caixa
/// de canto (seletor de tabulação) e marcadores de recuo ARRASTÁVEIS —
/// primeira linha no topo, recuo esquerdo embaixo, recuo direito na margem
/// direita.
///
/// A horizontal ocupa uma faixa própria imediatamente abaixo da ribbon. A
/// vertical fica no limite esquerdo do viewport do documento e é movida
/// para a página que contém a seleção — há uma única régua vertical ativa,
/// como no Word.
///
/// Três interações vivem aqui, e as três seguem a MESMA regra de arrasto do
/// resto do chrome (`object_adorner.dart`, `table_adorner.dart`): enquanto o
/// ponteiro se move só o ADORNO muda; a transação/repaginação sai UMA vez,
/// no `pointerup`. Repaginar a cada pixel de arrasto remontaria o DOM
/// debaixo do ponteiro e travaria o gesto num documento de 140 páginas.
///
/// 1. **Recuos** (primeira linha, esquerdo, direito) → `applyBlockStyle`.
/// 2. **Margens** — a fronteira entre o trilho cinza e a área branca é alça.
///    Arrastar grava `marginLeft`/`marginRight` via `setMarginsTwips`, que é
///    o mesmo caminho do menu Margens da aba Layout.
/// 3. **Paradas de tabulação** — o canto deixa de ser um "L" decorativo e
///    passa a girar entre esquerda/centro/direita/decimal; clicar na banda
///    cria a parada, arrastar move, arrastar para FORA da faixa remove. As
///    paradas vão em `attrs['style']['tabs']`, que é exatamente o formato
///    que o compositor lê (`LayoutComposer._nextTabStop`) — nenhuma delas é
///    um atributo decorativo.
/// 4. **Divisas de coluna de tabela** — com o cursor dentro de uma tabela, a
///    régua ganha um marcador por borda de coluna, como no Word. A posição
///    vem da PROJEÇÃO (`table_geometry.dart`), não dos atributos crus, e o
///    arrasto termina na MESMA `table_ops.setTableColumnWidth` que a alça
///    sobre a tabela usa — o mesmo gesto por dois caminhos não pode gravar
///    de dois jeitos.
library;

import '../../platform/dom.dart';
import '../model/index.dart';
import '../view/editor_view.dart';
import 'controller.dart';
import 'ribbon_actions.dart' as actions;
import 'table_geometry.dart';
import 'table_map.dart';
import 'table_ops.dart' as table_ops;

// Preserve a conversão até desenhar/gravar: arredondar cada quarto de cm
// acumula um desvio visível ao longo da régua inteira.
const double _quarterCmTwips = 1440 / 2.54 / 4;

/// Largura útil mínima que qualquer arrasto de margem/recuo preserva.
const int _minContentTwips = 567; // 1 cm

/// Deslocamento vertical (px) a partir do qual soltar o ponteiro REMOVE a
/// parada de tabulação, como no Word: arrastá-la para fora da régua a apaga.
const int _tabDropOutPx = 18;

/// Largura mínima de coluna (0,5 cm), a mesma da alça sobre a tabela: uma
/// coluna de 0 twips some da tela e não há como pegá-la de volta com o
/// ponteiro.
const int _minColumnTwips = 283;

/// Os tipos de parada que o COMPOSITOR honra, na ordem em que o canto gira.
///
/// `bar` e os pseudo-tipos "recuo de primeira linha"/"recuo pendente" do
/// Word ficam de fora de propósito: `_nextTabStop` não os conhece, e um
/// tipo que o layout ignorasse transformaria o seletor num controle que não
/// muda nada.
const List<({String val, String glyph, String title})> officeTabStopKinds = [
  (val: 'left', glyph: '└', title: 'Tabulação à esquerda'),
  (val: 'center', glyph: '┴', title: 'Tabulação centralizada'),
  (val: 'right', glyph: '┘', title: 'Tabulação à direita'),
  (val: 'decimal', glyph: '┴.', title: 'Tabulação decimal'),
];

class OfficeHorizontalRuler {
  OfficeHorizontalRuler(this.controller)
      : _kit = OfficeDomKit(controller.adapter);

  final OfficeWordController controller;
  final OfficeDomKit _kit;

  DomElement? _track;
  DomElement? _tickLayer;
  DomElement? _center;
  ({int left, int right, int width, String kind})? _context;
  (int, int)? _tickGeometry;
  int? _viewOrigin;

  int get _origin => _context?.left ?? controller.pageSetup.marginLeftTwips;
  int get _end =>
      _context?.right ??
      controller.pageSetup.widthTwips - controller.pageSetup.marginRightTwips;
  int get _usableWidth => _end - _origin;

  /// Recua o texto da caixa, não o parágrafo que contém sua âncora.
  void _enterSelectedBox() {
    final object = actions.selectedObject(controller);
    if (object?.node.type.name == 'textBox') {
      controller.textBoxSession.enter(object!.pos);
    }
  }

  Map? _currentStyle() {
    final object = actions.selectedObject(controller);
    final raw = object?.node.type.name == 'textBox'
        ? object!.node.attrs['textBoxDoc']
        : null;
    if (raw is Map) {
      final doc = PMNode.fromJSON(controller.schema, raw);
      if (doc.childCount > 0) return doc.child(0).attrs['style'] as Map?;
    }
    return controller.currentBlockStyle();
  }

  void _updateContext() {
    final setup = controller.pageSetup;
    var left = setup.marginLeftTwips;
    var right = setup.widthTwips - setup.marginRightTwips;
    var kind = 'page';
    final pageIndex = controller.headerFooter.isActive
        ? controller.headerFooter.pageIndex
        : controller.view.visiblePageIndex;
    final pages = controller.view.host.querySelectorAll('.dq-office-page');
    final page = pages
        .where((e) => e.getAttribute('data-page') == '$pageIndex')
        .firstOrNull;
    final surface =
        controller.activeView.host.querySelector('.dq-office-page-content');
    final surfaceBounds = surface == null || page == null
        ? null
        : controller.adapter.getElementBounds(surface, relativeTo: page);
    _viewOrigin = surfaceBounds == null
        ? setup.marginLeftTwips
        : ((surfaceBounds['left'] as num) / controller.pxPerTwip).round();
    final state = controller.activeView.state;
    final object = actions.selectedObject(controller);
    final session = controller.textBoxSession;
    final node = session.isActive ? session.boxRef?.node : object?.node;
    final pos = session.isActive ? session.boxRef?.pos : object?.pos;
    if (node?.type.name == 'textBox') {
      final owner =
          session.isActive ? session.ownerView : controller.activeView;
      final element = owner.host
          .querySelectorAll('.dq-office-text-box')
          .where((e) => e.getAttribute('data-doc-pos') == '$pos')
          .firstOrNull;
      final bounds = element == null || page == null
          ? null
          : controller.adapter.getElementBounds(element, relativeTo: page);
      if (bounds != null) {
        final x = ((bounds['left'] as num) / controller.pxPerTwip).round();
        final width = ((bounds['width'] as num) / controller.pxPerTwip).round();
        left = x + (node!.attrs['insetLeft'] as num? ?? 0).round();
        right = x + width - (node.attrs['insetRight'] as num? ?? 0).round();
        kind = 'textBox';
      }
    }
    final map = OfficeTableMap.at(state.doc, state.selection.from);
    final cell = map?.cellAt(state.selection.from);
    if (cell != null) {
      final element = controller.activeView.host
          .querySelectorAll('.dq-office-table-cell')
          .where((e) => e.getAttribute('data-doc-pos') == '${cell.pos + 1}')
          .firstOrNull;
      final bounds = element == null || page == null
          ? null
          : controller.adapter.getElementBounds(element, relativeTo: page);
      if (bounds != null) {
        final x = ((bounds['left'] as num) / controller.pxPerTwip).round();
        final width = ((bounds['width'] as num) / controller.pxPerTwip).round();
        left = x +
            (int.tryParse(
                    element!.getAttribute('data-margin-left-twips') ?? '') ??
                0);
        right = x +
            width -
            (int.tryParse(
                    element.getAttribute('data-margin-right-twips') ?? '') ??
                0);
        kind = 'tableCell';
      }
    }
    final width = pageIndex < controller.view.pageGraph.pages.length
        ? controller.view.pageGraph.pages[pageIndex].setup.widthTwips
        : setup.widthTwips;
    _context = (left: left, right: right, width: width, kind: kind);
    _center?.setAttribute('data-ruler-context', kind);
    _center?.setAttribute('data-ruler-origin-twips', '$left');
    final bounds = page == null || _track == null
        ? null
        : controller.adapter.getElementBounds(page, relativeTo: _track);
    if (bounds != null) {
      _center?.setAttribute(
          'style',
          'width:${width * controller.pxPerTwip}px;'
              'margin:0;left:${bounds['left']}px;');
    }
    _paintTicks(width, left);
  }

  void _paintTicks(int width, int origin) {
    if (_tickLayer == null || _tickGeometry == (width, origin)) return;
    _tickGeometry = (width, origin);
    _kit.clear(_tickLayer!);
    for (var q = (-origin / _quarterCmTwips).ceil();
        origin + q * _quarterCmTwips < width;
        q++) {
      final twips = origin + q * _quarterCmTwips;
      if (q == 0) continue;
      final number = q % 4 == 0;
      final mark = _kit.el(
          'span',
          number
              ? 'dq-office-ruler-number'
              : q.isEven
                  ? 'dq-office-ruler-tick dq-office-ruler-tick-half'
                  : 'dq-office-ruler-tick');
      mark.setAttribute('style', 'left:${twips * controller.pxPerTwip}px;');
      if (number) mark.appendText('${(q ~/ 4).abs()}');
      _tickLayer!.append(mark);
    }
  }

  DomElement? _content;
  DomElement? _tabLayer;
  DomElement? _tableLayer;
  DomElement? _corner;
  DomElement? _guide;

  DomElement? _first;
  DomElement? _left;
  DomElement? _right;
  DomElement? _marginLeft;
  DomElement? _marginRight;

  /// Tipo de parada armado no canto. Sobrevive à reconstrução da régua
  /// (zoom/geometria refazem o DOM, não o estado do seletor).
  int _tabKindIndex = 0;

  /// Drag de marcador de recuo em curso: tipo, X inicial e valor inicial.
  ({String kind, num startX, int startTwips})? _drag;

  /// Drag de MARGEM em curso. `startTwips` é a margem do lado arrastado.
  ({bool left, num startX, int startTwips})? _marginDrag;

  /// Drag de PARADA em curso. `index` é a posição na lista completa de
  /// `style['tabs']` (inclusive as entradas `clear`, que não têm marcador
  /// mas continuam contando).
  ({int index, num startX, num startY, int startTwips})? _tabDrag;

  /// Arrasto de DIVISA DE COLUNA em curso. `startWidthTwips` é a largura da
  /// coluna à esquerda da divisa — é ela que o gesto redimensiona.
  ({
    int tablePos,
    int columnIndex,
    num startX,
    int startWidthTwips,
    int startEdgeTwips,
  })? _columnDrag;

  OfficeEditorView? _columnView;
  PMNode? _columnDocument;

  String get activeTabStopKind => officeTabStopKinds[_tabKindIndex].val;

  DomElement build() {
    double px(num twips) => twips * controller.pxPerTwip;
    final setup = controller.pageSetup;

    final track = _kit.el('div', 'dq-office-ruler');
    _track = track;
    _tickGeometry = null;
    final center = _kit.el('div', 'dq-office-ruler-center');
    center.setAttribute('style', 'width:${px(setup.widthTwips)}px;');
    _center = center;

    track.append(_buildCorner());

    final band = _kit.el('div', 'dq-office-ruler-band');
    final content = _kit.el('div', 'dq-office-ruler-content');
    content.setAttribute(
        'style',
        'left:${px(setup.marginLeftTwips)}px;'
            'width:${px(setup.contentWidthTwips)}px;');
    _content = content;
    band.append(content);
    // Clicar na banda cria a parada do tipo armado no canto. O listener fica
    // na BANDA (e não no centro) porque ticks e números são irmãos dela: com
    // `pointer-events:none` no CSS deles, qualquer ponto da faixa cinza ou
    // branca chega aqui, e os marcadores (z-index maior) continuam captando
    // o próprio arrasto.
    band.addEventListener('pointerdown', _handleBandPointerDown);
    center.append(band);

    _tickLayer = _kit.el('div', 'dq-office-ruler-ticks');
    center.append(_tickLayer!);
    _paintTicks(setup.widthTwips, setup.marginLeftTwips);

    _marginLeft = _marginHandle(left: true);
    _marginRight = _marginHandle(left: false);
    center.append(_marginLeft!);
    center.append(_marginRight!);

    // As paradas ficam numa camada própria porque são reconstruídas a cada
    // mudança de seleção — sem ela, cada refresh teria de varrer os filhos
    // do centro procurando o que apagar.
    _tabLayer = _kit.el('div', 'dq-office-ruler-tabs');
    center.append(_tabLayer!);

    // As divisas de coluna também são reconstruídas a cada mudança de
    // seleção (elas só existem enquanto o cursor está numa tabela) e pela
    // mesma razão ganham camada própria.
    _tableLayer = _kit.el('div', 'dq-office-ruler-tabs dq-office-ruler-cols');
    center.append(_tableLayer!);

    _guide = _kit.el('span', 'dq-office-ruler-guide');
    _guide!.setAttribute('style', 'display:none;');
    center.append(_guide!);

    _first =
        _marker('dq-office-indent-first', 'Recuo da primeira linha', 'first');
    _left = _marker('dq-office-indent-left', 'Recuo à esquerda', 'left');
    _right = _marker('dq-office-indent-right', 'Recuo à direita', 'right');
    center.append(_first!);
    center.append(_left!);
    center.append(_right!);

    track.append(center);
    positionMarkers();
    return track;
  }

  // -- canto: o seletor de tipo de tabulação ---------------------------------

  DomElement _buildCorner() {
    final corner = _kit.el('div', 'dq-office-ruler-corner');
    corner.setAttribute('role', 'button');
    // B6: nenhum controle do chrome tira o foco (e a seleção visível) do
    // documento — girar o seletor não pode apagar a seleção que vai receber
    // a parada.
    corner.addEventListener('mousedown', (event) => event.preventDefault());
    corner.addEventListener('click', (event) {
      event.preventDefault();
      _tabKindIndex = (_tabKindIndex + 1) % officeTabStopKinds.length;
      _paintCorner();
    });
    _corner = corner;
    _paintCorner();
    return corner;
  }

  void _paintCorner() {
    final corner = _corner;
    if (corner == null) return;
    final kind = officeTabStopKinds[_tabKindIndex];
    _kit.setText(corner, kind.glyph);
    corner.setAttribute('title', kind.title);
    corner.setAttribute('aria-label', kind.title);
    corner.setAttribute('data-tab-kind', kind.val);
  }

  // -- marcadores de recuo ---------------------------------------------------

  DomElement _marker(String cssClass, String title, String kind) {
    final marker = _kit.el('span', 'dq-office-indent $cssClass');
    marker.setAttribute('title', title);
    marker.addEventListener('pointerdown', (event) {
      if (event is! DomMouseEvent) return;
      event.preventDefault();
      _enterSelectedBox();
      controller.syncSelection();
      final style = _currentStyle();
      _drag = (
        kind: kind,
        startX: event.clientX,
        startTwips: _styleInt(style, _keyOf(kind)),
      );
    });
    return marker;
  }

  static String _keyOf(String kind) => switch (kind) {
        'first' => 'firstLineIndentTwips',
        'right' => 'rightIndentTwips',
        _ => 'indentTwips',
      };

  static int _styleInt(Map? style, String key) =>
      style?[key] is num ? (style![key] as num).toInt() : 0;

  // -- alças de margem -------------------------------------------------------

  /// A fronteira cinza/branco vira alça, como no Word. Ela não pertence ao
  /// parágrafo: mexe na SEÇÃO (hoje, no documento inteiro), então o commit
  /// vai por `setMarginsTwips` e não por `applyBlockStyle`.
  DomElement _marginHandle({required bool left}) {
    final handle = _kit.el(
        'span',
        'dq-office-margin '
            '${left ? 'dq-office-margin-left' : 'dq-office-margin-right'}');
    final title = left ? 'Margem esquerda' : 'Margem direita';
    handle.setAttribute('title', title);
    handle.setAttribute('aria-label', title);
    handle.addEventListener('pointerdown', (event) {
      if (event is! DomMouseEvent) return;
      event.preventDefault();
      final setup = controller.pageSetup;
      _marginDrag = (
        left: left,
        startX: event.clientX,
        startTwips: left ? setup.marginLeftTwips : setup.marginRightTwips,
      );
    });
    return handle;
  }

  /// O valor da margem arrastada, com o limite do Word: as duas margens
  /// somadas nunca engolem a área útil.
  int _marginValue(({bool left, num startX, int startTwips}) drag, num x) {
    final delta = ((x - drag.startX) / controller.pxPerTwip).round();
    final setup = controller.pageSetup;
    final other = drag.left ? setup.marginRightTwips : setup.marginLeftTwips;
    final limit = setup.widthTwips - other - _minContentTwips;
    final value = drag.startTwips + (drag.left ? delta : -delta);
    return value.clamp(0, limit < 0 ? 0 : limit);
  }

  // -- paradas de tabulação --------------------------------------------------

  /// As paradas do parágrafo corrente, normalizadas e ORDENADAS.
  ///
  /// As entradas `clear` (o "apagar a parada herdada do estilo" do OOXML)
  /// são preservadas: `_nextTabStop` as usa para pular posições da malha
  /// padrão, então descartá-las mudaria o layout de documentos importados.
  List<Map<String, dynamic>> currentTabStops() {
    final raw = _currentStyle()?['tabs'];
    if (raw is! List) return const [];
    final stops = <Map<String, dynamic>>[
      for (final entry in raw)
        if (entry is Map && entry['posTwips'] is num)
          {
            'val': '${entry['val'] ?? 'left'}',
            'posTwips': (entry['posTwips'] as num).toInt(),
            if (entry['leader'] != null) 'leader': '${entry['leader']}',
          },
    ];
    stops
        .sort((a, b) => (a['posTwips'] as int).compareTo(b['posTwips'] as int));
    return stops;
  }

  void _commitTabStops(List<Map<String, dynamic>> stops) {
    stops
        .sort((a, b) => (a['posTwips'] as int).compareTo(b['posTwips'] as int));
    controller.applyBlockStyle({'tabs': stops});
  }

  /// clientX → twips CONTADOS A PARTIR DA MARGEM ESQUERDA, que é a unidade
  /// de `w:tab/@pos` e a que `_nextTabStop` compara.
  int _tabPositionAt(num clientX) {
    final center = _center;
    if (center == null) return 0;
    final bounds = controller.adapter.getElementBounds(center);
    final originPx = bounds == null ? 0.0 : (bounds['left'] as num).toDouble();
    final fromPageLeft = (clientX - originPx) / controller.pxPerTwip;
    return fromPageLeft.round() - _origin;
  }

  /// Encaixa na malha visível (0,25 cm) e mantém a parada dentro da área
  /// útil: uma parada fora dela nunca seria alcançada por um TAB.
  int _snapTabPosition(int twips) {
    final snapped =
        ((twips / _quarterCmTwips).round() * _quarterCmTwips).round();
    return snapped.clamp(0, _usableWidth < 0 ? 0 : _usableWidth);
  }

  void _handleBandPointerDown(DomEvent event) {
    if (event is! DomMouseEvent) return;
    event.preventDefault();
    _enterSelectedBox();
    controller.syncSelection();
    if (!controller.viewReady) return;
    final position = _snapTabPosition(_tabPositionAt(event.clientX));
    final stops = List<Map<String, dynamic>>.from(currentTabStops());
    // Clicar em cima de uma parada existente a redefine para o tipo armado,
    // em vez de empilhar duas paradas no mesmo ponto.
    final existing = stops.indexWhere((stop) => stop['posTwips'] == position);
    if (existing >= 0) {
      stops[existing] = {...stops[existing], 'val': activeTabStopKind};
    } else {
      stops.add({'val': activeTabStopKind, 'posTwips': position});
    }
    _commitTabStops(stops);
  }

  void _renderTabStops({({int index, int twips})? override}) {
    final layer = _tabLayer;
    if (layer == null) return;
    _kit.clear(layer);
    if (!controller.viewReady) return;
    double px(num twips) => twips * controller.pxPerTwip;
    final marginLeft = _origin;
    final stops = currentTabStops();
    for (var i = 0; i < stops.length; i++) {
      final stop = stops[i];
      final val = '${stop['val']}'.toLowerCase();
      if (val == 'clear') continue;
      final kind = officeTabStopKinds.firstWhere((k) => k.val == val,
          orElse: () => officeTabStopKinds.first);
      final position = override != null && override.index == i
          ? override.twips
          : stop['posTwips'] as int;
      final marker = _kit.el('span', 'dq-office-tabstop');
      marker.setAttribute('style', 'left:${px(marginLeft + position)}px;');
      marker.setAttribute('title', kind.title);
      marker.setAttribute('data-tab-kind', kind.val);
      marker.setAttribute('data-tab-pos', '$position');
      marker.appendText(kind.glyph);
      marker.addEventListener('pointerdown', (event) {
        if (event is! DomMouseEvent) return;
        event.preventDefault();
        controller.syncSelection();
        _enterSelectedBox();
        _tabDrag = (
          index: i,
          startX: event.clientX,
          startY: event.clientY,
          startTwips: stop['posTwips'] as int,
        );
      });
      layer.append(marker);
    }
  }

  int _tabDragValue(
          ({int index, num startX, num startY, int startTwips}) drag, num x) =>
      _snapTabPosition(
          drag.startTwips + ((x - drag.startX) / controller.pxPerTwip).round());

  // -- divisas de coluna de tabela -------------------------------------------

  /// Redesenha os marcadores de coluna da tabela da seleção.
  ///
  /// Fora de tabela a camada fica VAZIA: um marcador que não corresponde a
  /// nenhuma divisa visível seria pior que marcador nenhum. As posições vêm
  /// do `PageGraph` (a grade que o compositor resolveu), então o marcador
  /// cai exatamente sobre a linha desenhada na página.
  void _renderTableColumns({({int index, int twips})? override}) {
    final layer = _tableLayer;
    if (layer == null) return;
    _kit.clear(layer);
    if (!controller.viewReady) return;
    final state = controller.activeView.state;
    final map = OfficeTableMap.at(state.doc, state.selection.from);
    if (map == null || map.columns == 0) return;
    final edges = officeTableColumnEdges(
        controller.activeView.pageGraph, map.tablePos,
        columns: map.columns);
    if (edges.isEmpty) return;

    final marginLeft = _viewOrigin ?? controller.pageSetup.marginLeftTwips;
    for (var i = 0; i < edges.length; i++) {
      final edge =
          override != null && override.index == i ? override.twips : edges[i];
      final marker = _kit.el('span', 'dq-office-colmark');
      marker.setAttribute(
          'style', 'left:${(marginLeft + edge) * controller.pxPerTwip}px;');
      marker.setAttribute('title', 'Mover a divisa da coluna ${i + 1}');
      marker.setAttribute('data-column', '$i');
      marker.setAttribute('data-edge-twips', '$edge');
      final startWidth = edges[i] - (i == 0
          ? officeTableLeftTwips(controller.activeView.pageGraph, map.tablePos)
          : edges[i - 1]);
      marker.addEventListener('pointerdown', (event) {
        if (event is! DomMouseEvent || event.button != 0) return;
        event.preventDefault();
        _columnView = controller.activeView;
        _columnDocument = state.doc;
        _columnDrag = (
          tablePos: map.tablePos,
          columnIndex: i,
          startX: event.clientX,
          startWidthTwips: startWidth,
          startEdgeTwips: edges[i],
        );
        _previewGuide(marginLeft + edges[i]);
      });
      layer.append(marker);
    }
  }

  /// A largura da coluna arrastada, com o mesmo piso da alça sobre a tabela.
  int _columnDragWidth(
    ({
      int tablePos,
      int columnIndex,
      num startX,
      int startWidthTwips,
      int startEdgeTwips,
    }) drag,
    num x,
  ) {
    final delta = ((x - drag.startX) / controller.pxPerTwip).round();
    final width = drag.startWidthTwips + delta;
    return width < _minColumnTwips ? _minColumnTwips : width;
  }

  // -- laço de ponteiro ------------------------------------------------------

  /// Chamado pelo orquestrador nos pointermove/pointerup do canvas E da
  /// faixa da régua — o arrasto começa na régua, que é irmã do canvas, e sem
  /// os dois registros um gesto inteiramente contido na faixa não veria
  /// nenhum `pointermove`.
  void handlePointerMove(DomEvent event) {
    if (event is! DomMouseEvent) return;
    final columnDrag = _columnDrag;
    if (columnDrag != null) {
      event.preventDefault();
      final width = _columnDragWidth(columnDrag, event.clientX);
      final edge =
          columnDrag.startEdgeTwips - columnDrag.startWidthTwips + width;
      _renderTableColumns(
          override: (index: columnDrag.columnIndex, twips: edge));
      _previewGuide(
          (_viewOrigin ?? controller.pageSetup.marginLeftTwips) + edge);
      return;
    }
    final marginDrag = _marginDrag;
    if (marginDrag != null) {
      event.preventDefault();
      _previewMargin(marginDrag, _marginValue(marginDrag, event.clientX));
      return;
    }
    final tabDrag = _tabDrag;
    if (tabDrag != null) {
      event.preventDefault();
      _renderTabStops(override: (
        index: tabDrag.index,
        twips: _tabDragValue(tabDrag, event.clientX)
      ));
      return;
    }
    final drag = _drag;
    if (drag == null) return;
    event.preventDefault();
    positionMarkers(
        override: (kind: drag.kind, twips: _dragValue(drag, event.clientX)));
  }

  void handlePointerUp(DomEvent event) {
    if (event.rawEvent.type == 'pointercancel') {
      cancelDrag();
      return;
    }
    if (event is! DomMouseEvent) return;

    final columnDrag = _columnDrag;
    if (columnDrag != null) {
      // Zerar o arrasto ANTES de aplicar, como no gesto de margem: a
      // transação repagina e reconstrói a régua inteira.
      final view = _columnView;
      final document = _columnDocument;
      cancelDrag();
      if ((event.clientX - columnDrag.startX).abs() < 2 ||
          view != controller.activeView || view?.state.doc != document) return;
      final state = controller.activeView.state;
      table_ops.setTableColumnWidth(
        state,
        // A view do CORPO, que é de quem este estado veio. `controller.dispatch`
        // segue a view ATIVA, e as duas divergem com o cabeçalho aberto — a
        // transação seria aplicada num documento que não é o dela.
        controller.activeView.dispatch,
        tablePos: columnDrag.tablePos,
        columnIndex: columnDrag.columnIndex,
        widthTwips: _columnDragWidth(columnDrag, event.clientX),
        availableTwips: officeTableAvailableWidth(controller.activeView.pageGraph, columnDrag.tablePos),
        projectedWidths: officeTableColumnWidths(
          controller.activeView.pageGraph,
          columnDrag.tablePos,
          columns: OfficeTableMap.of(state.doc, columnDrag.tablePos).columns,
        ),
      );
      return;
    }

    final marginDrag = _marginDrag;
    if (marginDrag != null) {
      // Zerar o arrasto ANTES de aplicar: `setMarginsTwips` repagina e
      // reconstrói a régua inteira, e o handler não pode voltar a mexer em
      // elementos que já saíram do documento.
      _marginDrag = null;
      _hideGuide();
      final value = _marginValue(marginDrag, event.clientX);
      final setup = controller.pageSetup;
      actions.setMarginsTwips(
        controller,
        top: setup.marginTopTwips,
        bottom: setup.marginBottomTwips,
        left: marginDrag.left ? value : setup.marginLeftTwips,
        right: marginDrag.left ? setup.marginRightTwips : value,
      );
      return;
    }

    final tabDrag = _tabDrag;
    if (tabDrag != null) {
      _tabDrag = null;
      final stops = List<Map<String, dynamic>>.from(currentTabStops());
      if (tabDrag.index >= stops.length) return;
      // Arrastar para fora da faixa REMOVE, como no Word — é o único gesto
      // de exclusão que existe sem um diálogo "Tabulações…".
      if ((event.clientY - tabDrag.startY).abs() > _tabDropOutPx) {
        stops.removeAt(tabDrag.index);
      } else {
        stops[tabDrag.index] = {
          ...stops[tabDrag.index],
          'posTwips': _tabDragValue(tabDrag, event.clientX),
        };
      }
      _commitTabStops(stops);
      return;
    }

    final drag = _drag;
    if (drag == null) return;
    _drag = null;
    controller
        .applyBlockStyle({_keyOf(drag.kind): _dragValue(drag, event.clientX)});
  }

  /// O valor em twips durante/apos o arrasto, com os limites do Word: nada
  /// sai da área útil e recuo esquerdo + primeira linha nunca fica negativo
  /// em relação à margem.
  int _dragValue(({String kind, num startX, int startTwips}) drag, num x) {
    final deltaTwips = ((x - drag.startX) / controller.pxPerTwip).round() *
        (drag.kind == 'right' ? -1 : 1);
    var value = drag.startTwips + deltaTwips;
    final style = _currentStyle();
    final content = _usableWidth;
    switch (drag.kind) {
      case 'left':
        final first = _styleInt(style, 'firstLineIndentTwips');
        value = value.clamp(first < 0 ? -first : 0,
            (content - _minContentTwips).clamp(0, content));
      case 'first':
        final left = _styleInt(style, 'indentTwips');
        value = value.clamp(
            -left, (content - left - _minContentTwips).clamp(-left, content));
      default: // right
        value = value.clamp(0, (content - _minContentTwips).clamp(0, content));
    }
    return value;
  }

  // -- posicionamento --------------------------------------------------------

  /// Posiciona os marcadores conforme o parágrafo corrente (ou o valor de
  /// um arrasto em curso, para feedback imediato).
  void positionMarkers({({String kind, int twips})? override}) {
    if (_left == null || !controller.viewReady) return;
    _updateContext();
    positionMargins();
    double px(int twips) => twips * controller.pxPerTwip;
    final style = _currentStyle();
    int value(String kind) => override != null && override.kind == kind
        ? override.twips
        : _styleInt(style, _keyOf(kind));

    final left = value('left');
    final first = value('first');
    final right = value('right');
    _left!.setAttribute('style', 'left:${px(_origin + left)}px;');
    _first!.setAttribute('style', 'left:${px(_origin + left + first)}px;');
    _right!.setAttribute('style', 'left:${px(_end - right)}px;');
    _renderTabStops();
    _renderTableColumns();
  }

  /// As alças de margem NÃO dependem da view: elas refletem a geometria, que
  /// já existe quando a régua é construída (antes do primeiro `mountView`).
  void positionMargins({int? leftOverride, int? rightOverride}) {
    double px(int twips) => twips * controller.pxPerTwip;
    final setup = controller.pageSetup;
    final width = _context?.width ?? setup.widthTwips;
    final left = leftOverride ?? _origin;
    final right = rightOverride ?? width - _end;
    final contextual = _context?.kind != null && _context!.kind != 'page';
    for (final handle in [_marginLeft, _marginRight]) {
      if (contextual) {
        handle?.setAttribute('hidden', 'hidden');
      } else {
        handle?.removeAttribute('hidden');
      }
    }
    _marginLeft?.setAttribute('style', 'left:${px(left)}px;');
    _marginRight?.setAttribute('style', 'left:${px(width - right)}px;');
    _content?.setAttribute(
        'style',
        'left:${px(left)}px;'
            'width:${px(width - left - right)}px;');
  }

  /// Feedback do arrasto de margem: a área branca e a guia tracejada se
  /// movem, o documento NÃO. A repaginação é uma só, no pointerup.
  void _previewMargin(
      ({bool left, num startX, int startTwips}) drag, int value) {
    positionMargins(
      leftOverride: drag.left ? value : null,
      rightOverride: drag.left ? null : value,
    );
    final setup = controller.pageSetup;
    _previewGuide(drag.left ? value : setup.widthTwips - value);
  }

  /// Cancela sem gravar a prévia no documento.
  bool cancelDrag() {
    final active = _columnDrag != null || _marginDrag != null ||
        _tabDrag != null || _drag != null;
    _columnDrag = null;
    _columnView = null;
    _columnDocument = null;
    _marginDrag = null;
    _tabDrag = null;
    _drag = null;
    _hideGuide();
    if (active) positionMarkers();
    return active;
  }

  /// Coordenadas do viewport escapam ao recorte da faixa da régua, sem
  /// deixar a linha invadir a barra de status ou outra área do editor.
  void _previewGuide(int twips) {
    final center = _center;
    final canvas = controller.hostElement.querySelector('.dq-office-canvas');
    if (center == null || canvas == null) return;
    final ruler = controller.adapter.getElementBounds(center);
    final viewport = controller.adapter.getElementBounds(canvas);
    if (ruler == null || viewport == null) return;
    final x = (ruler['left'] as num) + twips * controller.pxPerTwip;
    final top = (ruler['top'] as num) + (ruler['height'] as num);
    final bottom = (viewport['top'] as num) + (viewport['height'] as num);
    final left = viewport['left'] as num;
    if (x < left || x > left + (viewport['width'] as num)) {
      _hideGuide();
      return;
    }
    _guide?.setAttribute('style',
        'left:${x}px;top:${top}px;height:${(bottom - top).clamp(0, double.infinity)}px;');
  }

  void _hideGuide() => _guide?.setAttribute('style', 'display:none;');
}

class OfficeVerticalRuler {
  OfficeVerticalRuler(this.controller)
      : _kit = OfficeDomKit(controller.adapter);

  final OfficeWordController controller;
  final OfficeDomKit _kit;
  DomElement? _track;
  DomElement? _content;
  DomElement? _ticks;
  DomElement? _rows;
  DomElement? _guide;
  _VerticalRowDrag? _drag;
  int _pageIndex = 0;
  ({int height, int origin, int end, double scale})? _geometry;

  DomElement build() {
    final ruler = _kit.el('div', 'dq-office-vruler');
    _track = _kit.el('div', 'dq-office-vruler-track');
    _content = _kit.el('div', 'dq-office-vruler-content');
    _ticks = _kit.el('div', 'dq-office-vruler-ticks');
    _track!.append(_content!);
    _track!.append(_ticks!);
    _rows = _kit.el('div', 'dq-office-vruler-rows');
    _guide = _kit.el('div', 'dq-office-vruler-guide')
      ..setAttribute('style', 'display:none;');
    _track!.append(_rows!);
    _track!.append(_guide!);
    ruler.append(_track!);
    _geometry = null;
    update(0);
    return ruler;
  }

  /// Mantém a origem no início da área útil da página ou da caixa, usando
  /// a geometria projetada (inclusive deslocamento flutuante e zoom).
  void update(int pageIndex) {
    _pageIndex = pageIndex;
    final pages = controller.viewReady ? controller.view.pageGraph.pages : null;
    final setup = pages != null && pageIndex >= 0 && pageIndex < pages.length
        ? pages[pageIndex].setup
        : controller.pageSetup;
    var origin = setup.marginTopTwips;
    var end = setup.heightTwips - setup.marginBottomTwips;
    var kind = 'page';
    if (controller.viewReady) {
      final page = controller.view.host
          .querySelectorAll('.dq-office-page')
          .where((e) => e.getAttribute('data-page') == '$pageIndex')
          .firstOrNull;
      final session = controller.textBoxSession;
      final selected = actions.selectedObject(controller);
      final node = session.isActive ? session.boxRef?.node : selected?.node;
      final pos = session.isActive ? session.boxRef?.pos : selected?.pos;
      if (node?.type.name == 'textBox' && page != null) {
        final owner =
            session.isActive ? session.ownerView : controller.activeView;
        final element = owner.host
            .querySelectorAll('.dq-office-text-box')
            .where((e) => e.getAttribute('data-doc-pos') == '$pos')
            .firstOrNull;
        final bounds = element == null
            ? null
            : controller.adapter.getElementBounds(element, relativeTo: page);
        if (bounds != null) {
          final top = ((bounds['top'] as num) / controller.pxPerTwip).round();
          final height =
              ((bounds['height'] as num) / controller.pxPerTwip).round();
          origin = top + (node!.attrs['insetTop'] as num? ?? 0).round();
          end = top + height - (node.attrs['insetBottom'] as num? ?? 0).round();
          kind = 'textBox';
        }
      }
    }
    _track?.setAttribute('data-ruler-context', kind);
    _track?.setAttribute('data-ruler-origin-twips', '$origin');
    _track?.setAttribute('data-ruler-end-twips', '$end');
    _renderRows(pageIndex);
    final geometry = (
      height: setup.heightTwips,
      origin: origin,
      end: end,
      scale: controller.pxPerTwip
    );
    if (_track == null || _geometry == geometry) return;
    _geometry = geometry;
    double px(num twips) => twips * controller.pxPerTwip;
    _track!.setAttribute('style', 'height:${px(setup.heightTwips)}px;');
    final bandTop = origin.clamp(0, setup.heightTwips);
    final bandEnd = end.clamp(bandTop, setup.heightTwips);
    _content!.setAttribute(
        'style', 'top:${px(bandTop)}px;height:${px(bandEnd - bandTop)}px;');
    _kit.clear(_ticks!);
    for (var q = (-origin / _quarterCmTwips).ceil();
        origin + q * _quarterCmTwips < setup.heightTwips;
        q++) {
      if (q == 0) continue;
      final twips = origin + q * _quarterCmTwips;
      final number = q % 4 == 0;
      final mark = _kit.el(
          'span',
          number
              ? 'dq-office-vruler-number'
              : q.isEven
                  ? 'dq-office-vruler-tick dq-office-vruler-tick-half'
                  : 'dq-office-vruler-tick');
      mark.setAttribute('style', 'top:${px(twips)}px;');
      if (number) mark.appendText('${(q ~/ 4).abs()}');
      _ticks!.append(mark);
    }
  }

  void _renderRows(int pageIndex) {
    if (_rows == null || _drag != null) return;
    _kit.clear(_rows!);
    if (!controller.viewReady) return;
    final view = controller.activeView;
    final map = OfficeTableMap.at(view.state.doc, view.state.selection.from);
    if (map == null) return;
    final page = controller.view.host
        .querySelectorAll('.dq-office-page')
        .where((e) => e.getAttribute('data-page') == '$pageIndex')
        .firstOrNull;
    if (page == null) return;
    final pageBounds = controller.adapter.getElementBounds(page);
    if (pageBounds == null) return;
    final rowPositions = table_ops.tableRowPositions(map);
    final rowIndices = {
      for (var i = 0; i < rowPositions.length; i++) rowPositions[i]: i
    };
    // Somar os fragmentos reais evita gravar apenas a altura da última
    // página quando uma linha foi dividida. Cópias de cabeçalho não somam.
    final heights = <int, int>{};
    for (final fragment in officeTableFragments(view.pageGraph, map.tablePos)) {
      for (final row in fragment.rows) {
        if (!row.isRepeatedHeader) {
          heights.update(row.docFrom, (h) => h + row.heightTwips,
              ifAbsent: () => row.heightTwips);
        }
      }
    }
    final surface = view == controller.view ? page : view.host;
    for (final element in surface.querySelectorAll('.dq-office-table-row')) {
      final pos = int.tryParse(element.getAttribute('data-doc-from') ?? '');
      final index = rowIndices[pos] ?? -1;
      if (index < 0 || element.getAttribute('data-continues-on') == 'true') {
        continue;
      }
      final bounds =
          controller.adapter.getElementBounds(element, relativeTo: page);
      if (bounds == null) continue;
      final top = (bounds['top'] as num).toDouble();
      final bottom = top + (bounds['height'] as num).toDouble();
      if (top < -1 || bottom > (pageBounds['height'] as num) + 1) continue;
      final height = heights[pos];
      if (height == null || height <= 0) continue;
      final marker = _kit.el('span', 'dq-office-rowmark');
      marker.setAttribute('style', 'top:${bottom}px;');
      marker.setAttribute('title', 'Ajustar altura da linha ${index + 1}');
      marker.setAttribute('data-row', '$index');
      marker.setAttribute('data-row-pos', '$pos');
      marker.setAttribute('role', 'slider');
      marker.setAttribute('tabindex', '0');
      marker.setAttribute('aria-label', 'Altura da linha ${index + 1}');
      marker.setAttribute('aria-orientation', 'vertical');
      marker.setAttribute('aria-valuemin', '20');
      marker.setAttribute('aria-valuemax', '31680');
      marker.setAttribute('aria-valuenow', '$height');
      marker.setAttribute('aria-valuetext', _heightLabel(height));
      marker.addEventListener('keydown', (event) {
        if (event is! DomKeyboardEvent ||
            (event.key != 'ArrowUp' && event.key != 'ArrowDown')) return;
        event.preventDefault();
        event.stopPropagation();
        table_ops.setTableRowHeight(view.state, view.dispatch,
            rowPos: pos!,
            heightTwips:
                (height + (event.key == 'ArrowUp' ? -20 : 20)).clamp(20, 31680),
            heightRule: element.getAttribute('data-height-rule') == 'exact'
                ? 'exact'
                : 'atLeast');
        // O refresh substitui o marcador: preserve a navegação pelo teclado.
        final replacement = controller.hostElement
            .querySelectorAll('.dq-office-rowmark')
            .where((e) => e.getAttribute('data-row-pos') == '$pos')
            .firstOrNull;
        if (replacement != null) controller.adapter.focus(replacement);
      });
      marker.addEventListener('pointerdown', (event) {
        if (event is! DomMouseEvent || event.button != 0) return;
        event.preventDefault();
        _drag = _VerticalRowDrag(
            view,
            view.state.doc,
            pos!,
            event.clientY,
            height,
            bottom,
            controller.pxPerTwip,
            marker,
            element.getAttribute('data-height-rule') == 'exact'
                ? 'exact'
                : 'atLeast');
      });
      _rows!.append(marker);
    }
  }

  int _height(_VerticalRowDrag drag, num y) =>
      (drag.height + ((y - drag.startY) / drag.scale).round()).clamp(20, 31680);

  String _heightLabel(int height) =>
      '${(height * 2.54 / 1440).toStringAsFixed(2).replaceAll('.', ',')} cm';

  bool cancelDrag() {
    if (_drag == null) return false;
    _drag = null;
    _guide?.setAttribute('style', 'display:none;');
    _renderRows(_pageIndex);
    return true;
  }

  void handlePointerMove(DomEvent event) {
    final drag = _drag;
    if (drag == null || event is! DomMouseEvent) return;
    event.preventDefault();
    final height = _height(drag, event.clientY);
    final edge = drag.edge + (height - drag.height) * drag.scale;
    drag.marker.setAttribute('style', 'top:${edge}px;');
    drag.marker.setAttribute('title', 'Altura: ${_heightLabel(height)}');
    drag.marker.setAttribute('aria-valuenow', '$height');
    drag.marker.setAttribute('aria-valuetext', _heightLabel(height));
    final bounds = controller.adapter.getElementBounds(controller.hostElement);
    final width = bounds?['width'] as num? ?? 0;
    _guide?.setAttribute(
        'style', 'top:${edge}px;width:${(width - 24).clamp(0, width)}px;');
  }

  void handlePointerUp(DomEvent event) {
    final drag = _drag;
    if (drag == null || event is! DomMouseEvent) return;
    cancelDrag();
    if (event.rawEvent.type == 'pointercancel' ||
        (event.clientY - drag.startY).abs() < 2 ||
        controller.activeView != drag.view ||
        drag.view.state.doc != drag.doc) return;
    table_ops.setTableRowHeight(drag.view.state, drag.view.dispatch,
        rowPos: drag.pos,
        heightTwips: _height(drag, event.clientY),
        heightRule: drag.rule);
  }
}

final class _VerticalRowDrag {
  _VerticalRowDrag(this.view, this.doc, this.pos, this.startY, this.height,
      this.edge, this.scale, this.marker, this.rule);
  final OfficeEditorView view;
  final PMNode doc;
  final int pos;
  final num startY;
  final int height;
  final double edge;
  final double scale;
  final DomElement marker;
  final String rule;
}
