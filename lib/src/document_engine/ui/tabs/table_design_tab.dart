/// Aba contextual "Design da Tabela" — a APARÊNCIA das células: bordas e
/// sombreamento.
///
/// As opções controlam as regiões do estilo importado, inclusive a tipografia.
/// A galeria usa as definições de tabela presentes no documento.
///
/// O que está aqui é honrado ponta a ponta: as bordas viram `w:tcBorders`
/// e o sombreamento vira `w:shd` na exportação, e os dois são lidos pelo
/// compositor na projeção.
library;

import '../../../platform/dom.dart';
import '../../office/table_style.dart';
import '../../office/style_catalog.dart';
import '../../office/builtin_table_styles.dart';
import '../table_map.dart';
import '../ribbon.dart';
import '../menu.dart';
import '../table_border_pen.dart';
import '../table_ops.dart' as ops;

/// As cores de sombreamento do Word (primeira linha da paleta padrão), com
/// "Sem cor" na frente. É a mesma paleta de realce de texto, porque no Word
/// é literalmente a mesma grade de amostras.
const List<String?> officeTableShadingColors = [
  null, // Sem cor — remove o sombreamento
  '#000000', '#c00000', '#ff0000', '#ffc000', '#ffff00', '#92d050',
  '#00b050', '#00b0f0', '#0070c0', '#002060', '#7030a0',
  '#ffffff', '#d9d9d9', '#bfbfbf', '#a6a6a6', '#808080', '#404040',
];

List<DomElement> buildTableDesignTab(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final pen = officeTableBorderPen(c);

  return [
    buildTableStyleOptions(ctx),
    buildTableStyleGallery(ctx),
    kit.group('Sombreamento', [
      kit.row([
        buildCellShadingButton(ctx),
      ]),
    ]),
    buildBorderPenControls(ctx),
    kit.group('Bordas', [
      kit.row([
        for (final (which, text, title, icon) in const [
          (ops.OfficeCellBorders.all, '⊞', 'Todas as bordas', 'border-all'),
          (ops.OfficeCellBorders.none, '⊡', 'Sem bordas', 'border-no'),
          (ops.OfficeCellBorders.outside, '▢', 'Bordas externas', 'border-out'),
          (
            ops.OfficeCellBorders.inside,
            '┼',
            'Bordas internas',
            'border-inside'
          ),
        ])
          kit.button(text, title, () => pen.apply(which), icon: icon),
      ]),
      kit.row([
        for (final (which, text, title, icon) in const [
          (ops.OfficeCellBorders.top, '▔', 'Borda superior', 'border-top'),
          (
            ops.OfficeCellBorders.bottom,
            '▁',
            'Borda inferior',
            'border-bottom'
          ),
          (ops.OfficeCellBorders.left, '▏', 'Borda esquerda', 'border-left'),
          (ops.OfficeCellBorders.right, '▕', 'Borda direita', 'border-right'),
        ])
          kit.button(text, title, () => pen.apply(which), icon: icon),
      ]),
    ]),
  ];
}

/// Imported table styles, resolved with the same cascade as the document.
DomElement buildTableStyleGallery(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  const popup = 'table:styles';
  final viewport = kit.el('div', 'dq-office-table-gallery');
  final track = kit.el('div', 'dq-office-table-gallery-track');
  ctx.revealGalleryFocus(track);
  Map tableWord() {
    final table = OfficeTableMap.at(
            c.activeView.state.doc, c.activeView.state.selection.from)
        ?.table;
    return table?.attrs['word'] as Map? ?? {};
  }

  String colour(Object? value, String fallback) =>
      value is String && RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(value)
          ? '#${value.replaceAll('#', '')}'
          : fallback;
  DomElement card(OfficeStyleDefinition entry, {required bool register}) {
    final name = officeTableStyleDisplayName(entry.name);
    final button = kit.button('', name, () {
      c.overlay.closeGroup(popup);
      c.overlay.closeGroup('ribbon:group');
      c.syncSelection();
      final catalog = c.styleCatalog;
      if (catalog != null)
        ops.setTableStyle(c.activeView.state, c.dispatch, catalog, entry.id);
    }, extraClass: 'dq-office-table-stylecard');
    button.setAttribute('data-table-style-id', entry.id);
    button.setAttribute('aria-label', name);
    final preview = kit.el('span', 'dq-office-table-style-preview');
    preview.setAttribute('aria-hidden', 'true');
    button.append(preview);
    String? lastLook;
    var rendered = false;
    void refresh() {
      final word = tableWord();
      final selected = word['styleId'] == entry.id ||
          (word['styleId'] == null && entry.isDefault);
      button.setAttribute('aria-pressed', '$selected');
      button.classes.toggle('dq-office-stylecard-active', selected);
      final look = word['tableLookXml'] as String?;
      if (rendered && look == lastLook) return;
      rendered = true;
      lastLook = look;
      kit.clear(preview);
      final style = OfficeTableStyle(
          c.styleCatalog?.tablePresentation(entry.id) ?? {},
          word['tableLookXml'] as String?);
      for (var row = 0; row < 5; row++) {
        for (var column = 0; column < 4; column++) {
          final cell = style.cell(
              row: row,
              rowEnd: row + 1,
              rows: 5,
              column: column,
              columnEnd: column + 1,
              columns: 4);
          final sample = kit.el('span', 'dq-office-table-style-preview-cell');
          final fill = cell['shading'] is Map ? cell['shading']['fill'] : null;
          final run = cell['run'] as Map? ?? {};
          final borders = cell['borders'] as Map? ?? {};
          final tableBorders = style.table?['borders'] as Map? ?? {};
          final css = StringBuffer(
              'background:${colour(fill, '#ffffff')};color:${colour(run['color'], '#666666')};');
          for (final side in ['top', 'right', 'bottom', 'left']) {
            final exterior = side == 'top'
                ? row == 0
                : side == 'bottom'
                    ? row == 4
                    : side == 'left'
                        ? column == 0
                        : column == 3;
            final border = borders[side] ??
                tableBorders[exterior
                    ? side
                    : (side == 'top' || side == 'bottom'
                        ? 'insideH'
                        : 'insideV')];
            if (border is Map &&
                border['val'] != 'nil' &&
                border['val'] != 'none') {
              css.write(
                  'border-$side:1px solid ${colour(border['color'], '#666666')};');
            }
          }
          sample.setAttribute('style', css.toString());
          sample.appendText('—');
          preview.append(sample);
        }
      }
    }

    refresh();
    if (register) ctx.registerRefresh(refresh);
    return button;
  }

  final entries =
      c.styleCatalog?.tableStyles ?? const <OfficeStyleDefinition>[];
  for (final entry in entries) track.append(card(entry, register: true));
  if (entries.isEmpty) {
    final empty = kit.el('span', 'dq-office-table-gallery-empty');
    empty.appendText('Nenhum estilo de tabela no documento');
    track.append(empty);
  }
  viewport.append(track);
  final nav = kit.el('div', 'dq-office-stylegallery-nav');
  for (final direction in [-1, 1]) {
    nav.append(kit.button(
        direction < 0 ? '▲' : '▼',
        direction < 0
            ? 'Estilos de tabela anteriores'
            : 'Próximos estilos de tabela',
        () => track.scrollBy(direction * track.clientWidth.toDouble(), 0),
        extraClass: 'dq-office-stylegallery-arrow'));
  }
  nav.append(kit.button('⌄', 'Mais estilos de tabela', () {
    if (c.overlay.closeGroup(popup)) return;
    final panel = kit.el('div', 'dq-office-table-gallery-panel');
    panel.setAttribute('role', 'group');
    panel.setAttribute('aria-label', 'Estilos de Tabela');
    for (final entry in entries) panel.append(card(entry, register: false));
    if (entries.isEmpty)
      panel.appendText('Nenhum estilo de tabela no documento');
    panel.addEventListener('keydown', (event) {
      if (event is! DomKeyboardEvent || event.key != 'Escape') return;
      event.preventDefault();
      event.stopPropagation();
      c.overlay.closeGroup(popup);
      final trigger =
          viewport.querySelector('[title="Mais estilos de tabela"]');
      if (trigger != null) c.adapter.focus(trigger);
    });
    c.overlay.open(popup, panel, anchor: viewport, allowInputFocus: true);
    final first = panel.querySelector('button');
    if (first != null) c.adapter.focus(first);
  }, extraClass: 'dq-office-stylegallery-arrow'));
  viewport.append(nav);
  final group = kit.group('Estilos de Tabela', [
    kit.row([viewport])
  ]);
  group.setAttribute('data-single-line-collapse', 'true');
  return group;
}

/// The six appearance flags are independent from repeating a print header.
DomElement buildTableStyleOptions(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  DomElement check(String label, OfficeTableStyleOption option) {
    final wrap =
        kit.el('label', 'dq-office-view-check dq-office-table-style-check');
    final input = kit.el('input', '');
    input.setAttribute('type', 'checkbox');
    input.setAttribute('data-table-style-option', option.name);
    input.setAttribute('aria-label', label);
    void refresh() {
      final table = OfficeTableMap.at(
              c.activeView.state.doc, c.activeView.state.selection.from)
          ?.table;
      final word = table?.attrs['word'];
      input.checked = OfficeTableStyle(
              const {}, word is Map ? word['tableLookXml'] as String? : null)
          .optionEnabled(option);
      if (table == null) {
        input.setAttribute('disabled', 'disabled');
      } else {
        input.removeAttribute('disabled');
      }
    }

    input.addEventListener('change', (_) {
      final enabled = input.checked;
      c.syncSelection();
      ops.setTableStyleOption(c.activeView.state, c.dispatch, option, enabled);
      refresh();
    });
    wrap.append(input);
    wrap.appendText(label);
    ctx.registerRefresh(refresh);
    refresh();
    return wrap;
  }

  final group = kit.group('Opções de Estilo da Tabela', [
    kit.row([
      check('Linha de Cabeçalho', OfficeTableStyleOption.headerRow),
      check('Primeira Coluna', OfficeTableStyleOption.firstColumn)
    ]),
    kit.row([
      check('Linha de Totais', OfficeTableStyleOption.totalRow),
      check('Última Coluna', OfficeTableStyleOption.lastColumn)
    ]),
    kit.row([
      check('Linhas em Tiras', OfficeTableStyleOption.bandedRows),
      check('Colunas em Tiras', OfficeTableStyleOption.bandedColumns)
    ]),
  ]);
  group.setAttribute('data-single-line-collapse', 'true');
  return group;
}

/// Botão de sombreamento com paleta.
///
/// É o mesmo popup de `buildPaletteButton` (`home_tab.dart`) — grade de
/// amostras no overlay, clicar de novo fecha, a amostra riscada limpa. O que
/// muda é o destinatário: lá a cor vira uma MARCA sobre o texto, aqui vira
/// atributo da CÉLULA, então a função não pôde ser reusada como está.
DomElement buildCellShadingButton(RibbonContext ctx) {
  final kit = ctx.kit;
  final c = ctx.controller;
  final wrap = kit.el('span', 'dq-office-colorwrap');
  const group = 'palette:cellShading';

  DomElement buildPalette() {
    final palette = kit.el('div', 'dq-office-palette');
    for (final color in officeTableShadingColors) {
      final swatch = kit.el('button',
          'dq-office-swatch${color == null ? ' dq-office-swatch-none' : ''}');
      swatch.setAttribute('type', 'button');
      swatch.setAttribute('title', color ?? 'Sem cor');
      if (color != null) swatch.setAttribute('style', 'background:$color;');
      swatch.addEventListener('click', (event) {
        event.preventDefault();
        c.overlay.closeGroup(group);
        c.syncSelection();
        ops.setCellShading(c.activeView.state, c.dispatch, color);
      });
      palette.append(swatch);
    }
    return palette;
  }

  wrap.append(kit.button('▩', 'Sombreamento', () {
    if (c.overlay.closeGroup(group)) return;
    c.overlay.open(group, buildPalette(), anchor: wrap);
  }, icon: 'paracolor'));
  return wrap;
}

/// Word's pen controls choose formatting for subsequent border commands.
/// Styles offered here have matching DOM and PDF renderers.
DomElement buildBorderPenControls(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final pen = officeTableBorderPen(c);
  const styles = {
    'nil': 'Sem borda',
    'single': 'Simples',
    'dotted': 'Pontilhado',
    'dashed': 'Tracejado (intervalo grande)',
    'double': 'Duplo',
  };
  const weights = {
    2: '¼ pt',
    4: '½ pt',
    6: '¾ pt',
    8: '1 pt',
    12: '1 ½ pt',
    18: '2 ¼ pt',
    24: '3 pt',
    36: '4 ½ pt',
    48: '6 pt',
  };
  DomElement choice(String title, String group, String Function() label,
      List<OfficeMenuEntry> Function(void Function()) entries) {
    final wrap = kit.el('span', 'dq-office-menuwrap');
    late final DomElement button;
    void refresh() => kit.setText(button, label());
    button = kit.button(
        label(), title, () => openMenu(c, group, wrap, entries(refresh)),
        extraClass: 'dq-office-btn-menu dq-office-btn-labeled');
    wrap.append(button);
    ctx.registerRefresh(refresh);
    return wrap;
  }

  final style = choice(
      'Estilo de Caneta',
      'table:pen-style',
      () => styles[pen.style] ?? 'Simples',
      (refresh) => [
            for (final entry in styles.entries)
              OfficeMenuEntry(
                  label: entry.value,
                  checked: pen.style == entry.key,
                  preview: (kit) {
                    final line = kit.el('span', '');
                    final css = switch (entry.key) {
                      'nil' => 'none',
                      'single' => 'solid',
                      _ => entry.key,
                    };
                    line.setAttribute('style',
                        'display:block;width:48px;border-top:3px $css currentColor;');
                    return line;
                  },
                  onSelect: () {
                    pen.style = entry.key;
                    pen.setPainting(true);
                    refresh();
                  }),
          ]);
  final weight = choice(
      'Espessura da Caneta',
      'table:pen-width',
      () => weights[pen.sizeEighths] ?? '½ pt',
      (refresh) => [
            for (final entry in weights.entries)
              OfficeMenuEntry(
                  label: entry.value,
                  checked: pen.sizeEighths == entry.key,
                  preview: (kit) {
                    final line = kit.el('span', '');
                    line.setAttribute('style',
                        'display:block;width:48px;border-top:${entry.key / 8}pt solid currentColor;');
                    return line;
                  },
                  onSelect: () {
                    pen.sizeEighths = entry.key;
                    pen.setPainting(true);
                    refresh();
                  }),
          ]);
  final color = choice(
      'Cor da Caneta',
      'table:pen-color',
      () => pen.color == 'auto' ? 'Cor: Automático' : 'Cor: #${pen.color}',
      (refresh) => [
            for (final value in <String>[
              'auto',
              ...officeTableShadingColors
                  .whereType<String>()
                  .map((c) => c.substring(1).toUpperCase())
            ])
              OfficeMenuEntry(
                  label: value == 'auto' ? 'Automático' : '#$value',
                  checked: pen.color == value,
                  preview: (kit) {
                    final swatch = kit.el('span', '');
                    swatch.setAttribute('style',
                        'display:block;width:18px;height:18px;border:1px solid #888;background:${value == 'auto' ? '#000000' : '#$value'};');
                    return swatch;
                  },
                  onSelect: () {
                    pen.color = value;
                    pen.setPainting(true);
                    refresh();
                  }),
          ]);
  final painter = kit.button('Pincel de Borda', 'Pincel de Borda',
      () => pen.setPainting(!pen.painting),
      icon: 'copystyle', extraClass: 'dq-office-btn-labeled');
  void refreshPainter() {
    painter.setAttribute('aria-pressed', '${pen.painting}');
    painter.classes.toggle('dq-office-btn-active', pen.painting);
  }

  ctx.registerRefresh(refreshPainter);
  refreshPainter();
  return kit.group('Desenhar Bordas', [
    kit.row([style, painter]),
    kit.row([weight, color])
  ]);
}
