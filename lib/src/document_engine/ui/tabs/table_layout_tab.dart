/// Aba contextual "Tabela Layout" — a ESTRUTURA da tabela: selecionar,
/// inserir/excluir linhas e colunas, mesclar/dividir, distribuir e alinhar
/// o conteúdo na célula.
///
/// A divisão em duas abas é a do Word: aqui fica o que muda a GRADE, em
/// "Design da Tabela" fica o que muda a APARÊNCIA (bordas e sombreamento).
/// Todas as ações são as funções puras de `table_ops.dart`, as mesmas que a
/// quickbar e o menu de contexto chamam — nenhuma operação de tabela tem
/// duas implementações.
library;

import '../../../platform/dom.dart';
import '../../layout/dom_renderer.dart';
import '../../history/history.dart' show closeHistory;
import '../controller.dart';
import '../dialogs/table_properties_dialog.dart';
import '../dialogs/split_cells_dialog.dart';
import '../dialogs/table_to_text_dialog.dart';
import '../dialogs/sort_dialog.dart';
import '../dialogs/table_formula_dialog.dart';
import '../menu.dart';
import '../ribbon.dart';
import '../table_geometry.dart';
import '../table_map.dart';
import '../table_ops.dart' as ops;

List<DomElement> buildTableLayoutTab(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  void run(void Function() action) {
    c.syncSelection();
    action();
  }

  return [
    kit.group('Tabela', [
      kit.row([
        kit.button(
            'Célula',
            'Selecionar célula',
            () => run(() {
                  final from = c.activeView.state.selection.from;
                  ops.selectCellRange(c.activeView.state, c.dispatch, from, from);
                }),
            extraClass: 'dq-office-btn-labeled',
            icon: 'select-tool'),
        kit.button('Linha', 'Selecionar linha',
            () => run(() => ops.selectTableRow(c.activeView.state, c.dispatch)),
            extraClass: 'dq-office-btn-labeled'),
        kit.button('Coluna', 'Selecionar coluna',
            () => run(() => ops.selectTableColumn(c.activeView.state, c.dispatch)),
            extraClass: 'dq-office-btn-labeled'),
        kit.button('Tabela', 'Selecionar tabela',
            () => run(() => ops.selectWholeTable(c.activeView.state, c.dispatch)),
            extraClass: 'dq-office-btn-labeled'),
      ]),
      kit.row([
        kit.button('Propriedades', 'Propriedades da Tabela',
            () => run(() => openTablePropertiesDialog(c)),
            extraClass: 'dq-office-btn-labeled'),
      ]),
    ]),
    kit.group('Linhas e Colunas', [
      kit.row([
        kit.button(
            'Acima',
            'Inserir linha acima',
            () => run(() => ops.tableInsertRow(
                c.activeView.state, c.dispatch, c.schema,
                above: true)),
            extraClass: 'dq-office-btn-labeled',
            icon: 'addcell'),
        kit.button(
            'Abaixo',
            'Inserir linha abaixo',
            () => run(() => ops.tableInsertRow(
                c.activeView.state, c.dispatch, c.schema,
                above: false)),
            extraClass: 'dq-office-btn-labeled'),
        kit.button(
            'À Esquerda',
            'Inserir coluna à esquerda',
            () => run(() => ops.tableInsertColumn(
                c.activeView.state, c.dispatch, c.schema,
                before: true)),
            extraClass: 'dq-office-btn-labeled'),
        kit.button(
            'À Direita',
            'Inserir coluna à direita',
            () => run(() => ops.tableInsertColumn(
                c.activeView.state, c.dispatch, c.schema,
                before: false)),
            extraClass: 'dq-office-btn-labeled'),
      ]),
      kit.row([
        kit.button('Excluir Linha', 'Excluir linha',
            () => run(() => ops.tableDeleteRow(c.activeView.state, c.dispatch)),
            extraClass: 'dq-office-btn-labeled', icon: 'delcell'),
        kit.button('Excluir Coluna', 'Excluir coluna',
            () => run(() => ops.tableDeleteColumn(c.activeView.state, c.dispatch)),
            extraClass: 'dq-office-btn-labeled'),
        kit.button('Excluir Tabela', 'Excluir tabela',
            () => run(() => ops.tableDelete(c.activeView.state, c.dispatch)),
            extraClass: 'dq-office-btn-labeled'),
      ]),
    ]),
    kit.group('Mesclar', [
      kit.row([
        kit.button('Mesclar', 'Mesclar células',
            () => run(() => ops.mergeSelectedCells(c.activeView.state, c.dispatch)),
            extraClass: 'dq-office-btn-labeled', icon: 'merge-cells'),
        kit.button('Dividir', 'Dividir célula',
            () => run(() => openSplitCellsDialog(c)),
            extraClass: 'dq-office-btn-labeled', icon: 'rows-and-columns'),
      ]),
      kit.row([
        kit.button('Dividir Tabela', 'Dividir tabela',
            () => run(() {
              if (ops.splitTable(c.activeView.state, c.dispatch)) {
                // Isolate subsequent typing after document plugins settle.
                c.dispatch(closeHistory(c.activeView.state.tr));
              }
            }),
            extraClass: 'dq-office-btn-labeled', icon: 'rows-and-columns'),
      ]),
    ]),
    kit.group('Tamanho da Célula', [
      kit.row([
        _rowHeightSpinner(ctx),
        _columnWidthSpinner(ctx),
      ]),
      kit.row([
        kit.button('Distribuir Linhas', 'Distribuir linhas uniformemente',
            () => run(() => _distributeRows(c)),
            extraClass: 'dq-office-btn-labeled', icon: 'distribute-rows'),
        kit.button('Distribuir Colunas', 'Distribuir colunas uniformemente',
            () => run(() => _distributeColumns(c)),
            extraClass: 'dq-office-btn-labeled', icon: 'distribute-columns'),
        menuButton(c, 'AutoAjuste', 'AutoAjuste', 'table:autofit',
            () => _autoFitEntries(c),
            icon: 'advanced-ratio'),
      ]),
    ]),
    _cellAlignmentGroup(ctx),
    kit.group('Dados', [
      kit.row([
        kit.button('Classificar', 'Classificar', () => run(() => openSortDialog(c)),
            extraClass: 'dq-office-btn-labeled', icon: 'sort-ascending'),
        _repeatHeaderButton(ctx),
        kit.button('Fórmula', 'Fórmula', () => run(() => openTableFormulaDialog(c)),
            extraClass: 'dq-office-btn-labeled', icon: 'equation'),
      ]),
      kit.row([
        kit.button('Converter em Texto', 'Converter tabela em texto',
            () => run(() => openTableToTextDialog(c)),
            extraClass: 'dq-office-btn-labeled', icon: 'table-to-text'),
      ]),
    ]),
  ];
}

/// AutoAjuste ao conteúdo e à janela mantêm a grade dinâmica. Largura fixa
/// congela as medidas projetadas, inclusive quando não há tblGrid completo.
List<OfficeMenuEntry> _autoFitEntries(OfficeWordController c) => [
      OfficeMenuEntry(
        label: 'AutoAjuste ao Conteúdo',
        description: 'Adapta a largura das colunas ao conteúdo',
        onSelect: () => _autoFit(c, ops.OfficeTableAutoFit.content),
      ),
      OfficeMenuEntry(
        label: 'AutoAjuste à Janela',
        description:
            'Ajusta a tabela à largura disponível, mantendo a proporção '
            'entre as colunas',
        onSelect: () => _autoFit(c, ops.OfficeTableAutoFit.window),
      ),
      OfficeMenuEntry(
        label: 'Largura Fixa da Coluna',
        description: 'Congela na tabela a grade que está na tela — mudar a '
            'margem ou o papel deixa de redistribuir as colunas',
        onSelect: () => _autoFit(c, ops.OfficeTableAutoFit.fixed),
      ),
    ];

void _autoFit(OfficeWordController c, ops.OfficeTableAutoFit mode) {
  final state = c.activeView.state;
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null) return;
  final available =
      officeTableAvailableWidth(c.activeView.pageGraph, map.tablePos);
  if (available == null || available <= 0) return;
  ops.setTableAutoFit(
    state,
    c.dispatch,
    mode: mode,
    currentWidths: officeTableColumnWidths(c.activeView.pageGraph, map.tablePos,
        columns: map.columns),
    availableTwips: available,
  );
}

/// O botão "Repetir Linhas de Cabeçalho", com o realce ligado ao modelo.
///
/// Ele ACENDE quando a seleção está na faixa de cabeçalho, como no Word — e
/// o realce vem de `registerRefresh`, então mover o cursor para outra tabela
/// atualiza o botão sem que esta aba tenha um listener próprio.
DomElement _repeatHeaderButton(RibbonContext ctx) {
  final c = ctx.controller;
  late final DomElement button;
  button = ctx.kit.button(
    'Repetir Linhas de Cabeçalho',
    'Repetir a(s) linha(s) de cabeçalho no topo de cada página',
    () {
      c.syncSelection();
      ops.setTableHeaderRows(c.activeView.state, c.dispatch,
          repeat: !ops.tableHeaderRowsActive(c.activeView.state));
    },
    extraClass: 'dq-office-btn-labeled',
    icon: 'menu-header',
  );
  ctx.registerRefresh(() {
    if (!c.viewReady) return;
    if (ops.tableHeaderRowsActive(c.activeView.state)) {
      button.classes.add('dq-office-btn-active');
    } else {
      button.classes.remove('dq-office-btn-active');
    }
  });
  return button;
}

/// Spinner de ALTURA da linha, em centímetros.
///
/// Grava `w:trHeight` com a regra `atLeast` — a mesma escolha de "Distribuir
/// Linhas": `exact` cortaria em silêncio o conteúdo que não coubesse. Zero
/// devolve a linha à altura automática.
DomElement _rowHeightSpinner(RibbonContext ctx) {
  final c = ctx.controller;
  return _cellSizeSpinner(
    ctx,
    'Altura',
    'Altura da linha (cm)',
    onCommit: (twips) => ops.setRowProperties(c.activeView.state, c.dispatch,
        heightTwips: twips, heightRule: 'atLeast'),
    read: () {
      final positions = ops.selectedRowPositions(c.activeView.state);
      if (positions.isEmpty) return null;
      final row = c.activeView.state.doc.nodeAt(positions.first);
      final word = row?.attrs['word'];
      final value = word is Map ? word['heightTwips'] : null;
      return value is num ? value.toInt() : 0;
    },
  );
}

/// Spinner de LARGURA da coluna, em centímetros.
///
/// O valor exibido é o PROJETADO (a largura que o compositor resolveu), e
/// não o declarado: numa tabela sem `w:tblGrid` completo os dois diferem, e
/// mostrar o declarado colocaria no campo um número que não corresponde a
/// nada na tela.
DomElement _columnWidthSpinner(RibbonContext ctx) {
  final c = ctx.controller;
  ({OfficeTableMap map, int column})? target() {
    final state = c.activeView.state;
    final map = OfficeTableMap.at(state.doc, state.selection.from);
    final cell = map?.cellAt(state.selection.from);
    if (map == null || cell == null) return null;
    return (map: map, column: cell.column);
  }

  return _cellSizeSpinner(
    ctx,
    'Largura',
    'Largura da coluna (cm)',
    onCommit: (twips) {
      final current = target();
      if (current == null || twips <= 0) return;
      ops.setTableColumnWidth(
        c.activeView.state,
        c.dispatch,
        tablePos: current.map.tablePos,
        columnIndex: current.column,
        widthTwips: twips,
        availableTwips: officeTableAvailableWidth(c.activeView.pageGraph, current.map.tablePos),
        projectedWidths: officeTableColumnWidths(
            c.activeView.pageGraph, current.map.tablePos,
            columns: current.map.columns),
      );
    },
    read: () {
      final current = target();
      if (current == null) return null;
      final widths = officeTableColumnWidths(
          c.activeView.pageGraph, current.map.tablePos,
          columns: current.map.columns);
      return current.column < widths.length ? widths[current.column] : null;
    },
  );
}

/// O par de spinners de "Tamanho da Célula": rótulo, campo em cm e o mesmo
/// laço de reflexo do modelo dos spinners da aba Layout.
DomElement _cellSizeSpinner(
  RibbonContext ctx,
  String label,
  String title, {
  required void Function(int twips) onCommit,
  required int? Function() read,
}) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final wrap = kit.el('label', 'dq-office-spinner');
  final caption = kit.el('span', 'dq-office-spinner-label');
  caption.appendText(label);
  wrap.append(caption);

  final input = kit.el('input', 'dq-office-spinner-input');
  input.setAttribute('type', 'number');
  input.setAttribute('step', '0.1');
  input.setAttribute('min', '0');
  input.setAttribute('title', title);
  input.addEventListener('change', (_) {
    final typed = double.tryParse(input.value.replaceAll(',', '.'));
    if (typed == null || typed < 0) return;
    c.syncSelection();
    onCommit((typed * 567).round());
  });
  wrap.append(input);

  ctx.registerRefresh(() {
    if (!c.viewReady) return;
    final twips = read();
    if (twips == null) {
      input.value = '';
      return;
    }
    final value = twips / 567.0;
    input.value = value == value.roundToDouble()
        ? '${value.round()}'
        : value.toStringAsFixed(2);
  });
  return wrap;
}

/// Distribui as colunas preservando a largura da tabela.
///
/// A projeção fornece a largura efetiva, inclusive em tabelas aninhadas e
/// regiões de cabeçalho/rodapé.
void _distributeColumns(OfficeWordController c) {
  final state = c.activeView.state;
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null) return;
  ops.distributeTableColumns(
    state,
    c.dispatch,
    projectedWidths: officeTableColumnWidths(
        c.activeView.pageGraph, map.tablePos,
        columns: map.columns),
  );
}

/// Distribui as linhas pela altura MEDIDA na projeção.
///
/// A altura real de uma linha sem `w:trHeight` é o conteúdo dela depois de
/// composto — não existe no modelo. O renderer já publica `data-height-twips`
/// em cada linha projetada, então a medida vem daí em vez de um segundo
/// cálculo de layout no chrome, que divergiria do que o usuário vê.
///
/// Sem projeção (nenhuma linha medida) o botão não faz nada: distribuir por
/// um palpite espremeria a tabela.
void _distributeRows(OfficeWordController c) {
  final state = c.activeView.state;
  final map = OfficeTableMap.at(state.doc, state.selection.from);
  if (map == null) return;
  final positions = ops.tableRowPositions(map).toSet();
  if (positions.isEmpty) return;

  var total = 0;
  var measured = 0;
  for (final element
      in c.activeView.host.querySelectorAll('.$officeCssPrefix-table-row')) {
    // A cópia de um cabeçalho repetido projeta a MESMA linha de novo; contá-la
    // dobraria a altura dela na média.
    if (element.getAttribute('data-repeated-header') == 'true') continue;
    final pos = int.tryParse(element.getAttribute('data-doc-from') ?? '');
    if (pos == null || !positions.contains(pos)) continue;
    final height =
        int.tryParse(element.getAttribute('data-height-twips') ?? '');
    if (height == null || height <= 0) continue;
    total += height;
    measured++;
  }
  if (measured == 0) return;
  // Linhas partidas entre páginas aparecem em mais de um fragmento; a soma
  // continua sendo a altura total da tabela, então dividir pelo NÚMERO DE
  // LINHAS (e não de fragmentos) preserva a altura da tabela.
  ops.distributeTableRows(
    state,
    c.dispatch,
    heightTwips: total ~/ positions.length,
  );
}

/// A 3 × 3 grid communicates the two axes without ambiguous arrow glyphs.
DomElement _cellAlignmentGroup(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final grid = kit.el('div', 'dq-office-cell-align-grid');
  grid.setAttribute('role', 'group');
  grid.setAttribute('aria-label', 'Alinhamento do conteúdo das células');
  for (final (vertical, horizontal, label) in const [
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
    final button = kit.button('', label, () {
      c.syncSelection();
      if (ops.setCellContentAlignment(c.activeView.state, c.dispatch,
          vertical, horizontal)) {
        c.dispatch(closeHistory(c.activeView.state.tr));
        c.overlay.closeGroup('ribbon:group');
        c.activeView.focus();
      }
    }, extraClass: 'dq-office-cell-align-button');
    button.setAttribute('aria-label', label);
    final icon = kit.el('span', 'dq-office-cell-align-icon');
    icon.setAttribute('aria-hidden', 'true');
    icon.setAttribute('data-vertical', vertical);
    icon.setAttribute('data-horizontal', horizontal);
    final lines = kit.el('span', 'dq-office-cell-align-lines');
    for (var i = 0; i < 3; i++) lines.append(kit.el('span', ''));
    icon.append(lines);
    button.append(icon);
    void refresh() {
      final scope = ops.tableFormatScope(c.activeView.state);
      var selected = scope != null && scope.cells.isNotEmpty;
      // Mixed directions have no single visual axis; use the neutral
      // horizontal preview until the selection has a common direction.
      final directions = <String>{};
      for (final cell in scope?.cells ?? <OfficeTableCell>[]) {
        final word = cell.node.attrs['word'];
        final direction = word is Map ? word['textDirection'] : null;
        directions.add(direction == 'tbRl' || direction == 'btLr'
            ? direction as String : 'lrTb');
      }
      final direction = directions.length == 1 ? directions.single : 'lrTb';
      final (iconVertical, iconHorizontal) =
          ops.cellLogicalAlignment(vertical, horizontal, direction);
      icon.setAttribute('data-vertical', iconVertical);
      icon.setAttribute('data-horizontal', iconHorizontal);
      icon.setAttribute('data-text-direction', direction);
      if (scope != null) {
        for (final cell in scope.cells) {
          final presentation = cell.node.attrs['cell'];
          final word = cell.node.attrs['word'];
          final v = (presentation is Map ? presentation['verticalAlign'] : null) ??
              (word is Map ? word['vAlign'] : null) ?? 'top';
          final (expectedVertical, expectedHorizontal) = ops.cellLogicalAlignment(
              vertical, horizontal, word is Map ? word['textDirection'] : null);
          if ((v == 'middle' ? 'center' : v) != expectedVertical) selected = false;
          cell.node.descendants((node, pos, parent, index) {
            if (!node.isTextblock) return true;
            final style = node.attrs['style'];
            final h = (style is Map ? style['align'] : null) ?? node.attrs['align'] ?? 'left';
            if (h != expectedHorizontal) selected = false;
            return false;
          });
        }
      }
      button.setAttribute('aria-pressed', '$selected');
      button.classes.toggle('dq-office-btn-active', selected);
    }
    ctx.registerRefresh(refresh);
    refresh();
    grid.append(button);
  }
  final extras = kit.el('div', 'dq-office-cell-align-extras');
  extras.append(kit.button('Direção do Texto', 'Direção do Texto', () {
    c.syncSelection();
    final scope = ops.tableFormatScope(c.activeView.state);
    if (scope == null || scope.cells.isEmpty) return;
    final word = scope.cells.first.node.attrs['word'];
    final current = word is Map ? word['textDirection'] : null;
    final next = switch (current) { 'tbRl' => 'btLr', 'btLr' => 'lrTb', _ => 'tbRl' };
    if (ops.setCellTextDirection(c.activeView.state, c.dispatch, next)) {
      c.dispatch(closeHistory(c.activeView.state.tr));
      c.activeView.focus();
    }
  }, extraClass: 'dq-office-btn-labeled dq-office-btn-big',
      icon: 'cell-text-direction'));
  extras.append(kit.button('Margens da Célula', 'Margens internas da célula (w:tcMar)', () {
    c.syncSelection();
    openTablePropertiesDialog(c, initialGroup: officeCellTab);
  }, extraClass: 'dq-office-btn-labeled dq-office-btn-big',
      icon: 'cell-margins'));
  final group = kit.group('Alinhamento', [kit.row([grid, extras])]);
  // The spatial grid needs three rows even when the ribbon uses one line.
  group.setAttribute('data-single-line-collapse', 'true');
  return group;
}
