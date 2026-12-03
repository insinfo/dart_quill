/// Aba Layout — Margens, Orientação, Tamanho e Recuar/Espaçamento.
///
/// Os três primeiros são DROPDOWNS como no Word (item grande + as medidas
/// embaixo, e o item vigente marcado), não `<select>`s: o usuário escolhe
/// "Estreita 1,27 cm" lendo a medida, não decorando o nome. Cada escolha
/// vira `setPageSetup` e o documento REPAGINA de verdade, com conteúdo e
/// histórico intactos.
///
/// O grupo Recuar/Espaçamento usa spinners que agem sobre os blocos da
/// seleção — o mesmo caminho de `applyBlockStyle` da régua, então arrastar
/// o marcador e digitar o valor produzem exatamente a mesma transação.
library;

import '../../../platform/dom.dart';
import '../controller.dart';
import '../dialogs/page_setup_dialog.dart';
import '../menu.dart';
import '../ribbon.dart';
import '../ribbon_actions.dart' as actions;

/// Predefinições de margem do Word (em twips), na ordem do menu.
const List<({String name, int top, int bottom, int left, int right})>
    marginPresets = [
  (name: 'Normal', top: 1418, bottom: 1418, left: 1701, right: 1701),
  (name: 'Estreita', top: 720, bottom: 720, left: 720, right: 720),
  (name: 'Moderada', top: 1440, bottom: 1440, left: 1080, right: 1080),
  (name: 'Larga', top: 1440, bottom: 1440, left: 2880, right: 2880),
];

/// Papéis do menu Tamanho (twips no formato retrato).
const List<({String name, int width, int height})> paperSizes = [
  (name: 'Carta', width: 12240, height: 15840),
  (name: 'Ofício', width: 12240, height: 20160),
  (name: 'Tablóide', width: 15840, height: 24480),
  (name: 'Executivo', width: 10440, height: 15120),
  (name: 'A3', width: 16838, height: 23814),
  (name: 'A4', width: 11906, height: 16838),
  (name: 'A5', width: 8391, height: 11906),
  (name: 'B5 (JIS)', width: 10318, height: 14570),
];

List<DomElement> buildLayoutTab(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final page = kit.group('Configurar Página', [
    kit.row([
      menuButton(
          c, 'Margens', 'Margens', 'layout:margins', () => _marginEntries(c),
          icon: 'pagemargins', extraClass: 'dq-office-menuwrap-big'),
      menuButton(c, 'Orientação', 'Orientação da Página', 'layout:orientation',
          () => _orientationEntries(c),
          icon: 'pageorient', extraClass: 'dq-office-menuwrap-big'),
      menuButton(c, 'Tamanho', 'Tamanho do Papel', 'layout:size',
          () => _paperEntries(c),
          icon: 'pagesize', extraClass: 'dq-office-menuwrap-big'),
      menuButton(
          c, 'Colunas', 'Colunas', 'layout:columns', () => _columnEntries(c),
          icon: 'columns', extraClass: 'dq-office-menuwrap-big'),
      menuButton(c, 'Quebras', 'Quebras de Página e Seção', 'layout:breaks',
          () => _breakEntries(c),
          icon: 'pagebreak', extraClass: 'dq-office-menuwrap-big'),
    ]),
  ])
    ..classes.add('dq-office-layout-page');

  DomElement measurements(String title, List<DomElement> fields) {
    final column = kit.el('div', 'dq-office-layout-measures');
    column
        .append(kit.el('span', 'dq-office-layout-heading')..appendText(title));
    for (final field in fields) {
      column.append(field);
    }
    return column;
  }

  final paragraph = kit.group('Parágrafo', [
    kit.row([
      measurements('Recuar', [
        _spinner(ctx, 'À Esquerda', 'indentTwips'),
        _spinner(ctx, 'À Direita', 'rightIndentTwips'),
      ]),
      measurements('Espaçamento', [
        _spinner(ctx, 'Antes', 'spaceBeforeTwips'),
        _spinner(ctx, 'Depois', 'spaceAfterTwips'),
      ]),
    ])
  ])
    ..classes.add('dq-office-layout-paragraph');
  return [page, paragraph];
}

/// Miniatura da folha e da área útil, com proporções das medidas reais.
DomElement _pagePreview(
  OfficeDomKit kit, {
  int width = 11906,
  int height = 16838,
  int top = 1418,
  int bottom = 1418,
  int left = 1701,
  int right = 1701,
  int columns = 1,
}) {
  final preview = kit.el('span', 'dq-office-page-preview');
  final landscape = width > height;
  preview.setAttribute('style',
      'width:${landscape ? 38 : 28}px;height:${landscape ? 28 : 38}px;');
  final body = kit.el('span', 'dq-office-page-preview-body');
  body.setAttribute(
      'style',
      'top:${100 * top / height}%;bottom:${100 * bottom / height}%;'
          'left:${100 * left / width}%;right:${100 * right / width}%;');
  for (var i = 0; i < columns; i++) {
    body.append(kit.el('span', 'dq-office-page-preview-column'));
  }
  preview.append(body);
  return preview;
}

/// O menu Margens, com a medida de cada predefinição e o ✓ na vigente.
List<OfficeMenuEntry> _marginEntries(OfficeWordController c) {
  final setup = c.pageSetup;
  return [
    for (final preset in marginPresets)
      OfficeMenuEntry(
        label: preset.name,
        preview: (kit) => _pagePreview(kit,
            top: preset.top,
            bottom: preset.bottom,
            left: preset.left,
            right: preset.right),
        description:
            'Superior: ${_cm(preset.top)}, Inferior: ${_cm(preset.bottom)}, '
            'Esquerda: ${_cm(preset.left)}, Direita: ${_cm(preset.right)}',
        checked: setup.marginTopTwips == preset.top &&
            setup.marginBottomTwips == preset.bottom &&
            setup.marginLeftTwips == preset.left &&
            setup.marginRightTwips == preset.right,
        onSelect: () => actions.setMarginsTwips(
          c,
          top: preset.top,
          bottom: preset.bottom,
          left: preset.left,
          right: preset.right,
        ),
      ),
    const OfficeMenuEntry.separator(),
    OfficeMenuEntry(
      label: 'Margens Personalizadas…',
      onSelect: () => openPageSetupDialog(c),
    ),
  ];
}

List<OfficeMenuEntry> _orientationEntries(OfficeWordController c) {
  final portrait = c.pageSetup.heightTwips >= c.pageSetup.widthTwips;
  return [
    OfficeMenuEntry(
      label: 'Retrato',
      preview: (kit) => _pagePreview(kit),
      checked: portrait,
      onSelect: () => actions.setOrientation(c, portrait: true),
    ),
    OfficeMenuEntry(
      label: 'Paisagem',
      preview: (kit) => _pagePreview(kit, width: 16838, height: 11906),
      checked: !portrait,
      onSelect: () => actions.setOrientation(c, portrait: false),
    ),
  ];
}

List<OfficeMenuEntry> _paperEntries(OfficeWordController c) {
  final setup = c.pageSetup;
  final shorter = setup.widthTwips < setup.heightTwips
      ? setup.widthTwips
      : setup.heightTwips;
  final longer = setup.widthTwips < setup.heightTwips
      ? setup.heightTwips
      : setup.widthTwips;
  return [
    for (final paper in paperSizes)
      OfficeMenuEntry(
        label: paper.name,
        preview: (kit) =>
            _pagePreview(kit, width: paper.width, height: paper.height),
        description: '${_cm(paper.width)} x ${_cm(paper.height)}',
        // A comparação ignora a orientação: A4 paisagem continua sendo A4.
        checked: shorter == paper.width && longer == paper.height,
        onSelect: () => actions.setPaperTwips(c, paper.width, paper.height),
      ),
    const OfficeMenuEntry.separator(),
    OfficeMenuEntry(
      label: 'Mais Tamanhos de Papel…',
      onSelect: () => openPageSetupDialog(c, focusPaper: true),
    ),
  ];
}

/// O menu Quebras.
///
/// "Próxima Página" cria seção de verdade: marca o bloco e insere a entrada
/// correspondente em `sections` (B3 resolvido). As outras três continuam
/// desabilitadas, cada uma pelo seu motivo — o compositor FECHA a página em
/// toda fronteira de seção (`layout_composer.dart:1480`), então uma quebra
/// "Contínua" sairia da tela como quebra de página, e não existe no motor a
/// noção de completar a paridade com página em branco de que Par/Ímpar
/// dependem. Um item que grava o atributo e desenha outra coisa é pior que
/// um item desabilitado com o motivo escrito.
List<OfficeMenuEntry> _breakEntries(OfficeWordController c) {
  const continuous = 'O compositor sempre fecha a página na fronteira de '
      'seção — sairia como quebra de página';
  const parity = 'Requer página em branco automática de paridade (não '
      'implementada no compositor)';
  return [
    OfficeMenuEntry(
      label: 'Página',
      description: 'O conteúdo depois do cursor abre a página seguinte',
      icon: 'pagebreak',
      onSelect: () => actions.insertPageBreak(c),
    ),
    OfficeMenuEntry(
      label: 'Coluna',
      description: 'Num documento de uma coluna, salta para a próxima página',
      onSelect: () => actions.insertHardBreak(c, 'column'),
    ),
    OfficeMenuEntry(
      label: 'Disposição do Texto',
      description: 'Termina a linha sem terminar o parágrafo',
      onSelect: () => actions.insertHardBreak(c, 'textWrapping'),
    ),
    const OfficeMenuEntry.separator(),
    OfficeMenuEntry(
      label: 'Próxima Página',
      description: 'Começa uma seção nova na página seguinte, com a mesma '
          'geometria — daí em diante Margens e Orientação valem só para ela',
      icon: 'pagebreak',
      onSelect: () => actions.insertSectionBreak(c),
    ),
    const OfficeMenuEntry(
      label: 'Contínua',
      description: continuous,
      enabled: false,
    ),
    const OfficeMenuEntry(
      label: 'Página Par',
      description: parity,
      enabled: false,
    ),
    const OfficeMenuEntry(
      label: 'Página Ímpar',
      description: parity,
      enabled: false,
    ),
  ];
}

/// O menu Colunas.
///
/// O compositor passou a fazer fluxo de jornal — a coluna 1 enche até o
/// rodapé e o texto continua no topo da coluna 2, na MESMA página — então
/// estes itens mudam o desenho de verdade. A contagem vale para a SEÇÃO do
/// cursor, como no Word, e é gravada em `w:cols/@num`.
///
/// "À Esquerda" e "À Direita" são as duas colunas DESIGUAIS do Word (uma
/// estreita e uma larga). Ficam desabilitadas porque o modelo de geometria
/// só descreve colunas de largura igual — `PageSetupTwips.columnWidthTwips`
/// divide a área útil pela contagem. Habilitá-las produziria duas colunas
/// iguais com o nome errado, que é pior que um item honesto.
List<OfficeMenuEntry> _columnEntries(OfficeWordController c) {
  final current = c.pageSetup.columns;
  const unequal = 'Exige colunas de larguras DIFERENTES; a geometria só '
      'modela colunas iguais';
  return [
    for (final option in const [
      (count: 1, label: 'Uma'),
      (count: 2, label: 'Duas'),
      (count: 3, label: 'Três'),
    ])
      OfficeMenuEntry(
        label: option.label,
        description: option.count == 1
            ? 'O texto ocupa a largura inteira da área útil'
            : 'O texto enche uma coluna e continua no topo da seguinte, na '
                'mesma página',
        checked: current == option.count,
        onSelect: () => actions.setColumnCount(c, option.count),
      ),
    const OfficeMenuEntry.separator(),
    const OfficeMenuEntry(
        label: 'À Esquerda', description: unequal, enabled: false),
    const OfficeMenuEntry(
        label: 'À Direita', description: unequal, enabled: false),
  ];
}

/// Spinner de recuo/espaçamento em CENTÍMETROS (recuos) ou PONTOS
/// (espaçamento), como o Word rotula os dois grupos.
DomElement _spinner(RibbonContext ctx, String label, String styleKey) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final isSpacing = styleKey.startsWith('space');
  final wrap = kit.el('label', 'dq-office-spinner');
  final caption = kit.el('span', 'dq-office-spinner-label');
  caption.appendText(label);
  wrap.append(caption);

  final input = kit.el('input', 'dq-office-spinner-input');
  input.setAttribute('type', 'number');
  input.setAttribute('step', isSpacing ? '2' : '0.25');
  input.setAttribute('min', '0');
  input.setAttribute('title', label);
  input.setAttribute('aria-label', '$label, ${isSpacing ? 'pt' : 'cm'}');
  input.addEventListener('change', (_) {
    final typed = double.tryParse(input.value.replaceAll(',', '.'));
    if (typed == null || typed < 0) return;
    c.syncSelection();
    // Espaçamento em pontos → twips (1 pt = 20 twips); recuo em cm → twips.
    final twips = isSpacing ? (typed * 20).round() : (typed * 567).round();
    c.applyBlockStyle({styleKey: twips});
  });
  wrap.append(input);
  wrap.append(kit.el('span', 'dq-office-spinner-unit')
    ..appendText(isSpacing ? 'pt' : 'cm'));
  ctx.registerBlockStyleField(styleKey, input, toPoints: isSpacing);
  return wrap;
}

/// twips → "2,5 cm" (uma casa, vírgula decimal — o formato do Word em pt-BR).
String _cm(int twips) {
  final value = twips / 1440.0 * 2.54;
  final rounded = (value * 100).round() / 100;
  return '${rounded.toStringAsFixed(2).replaceAll('.', ',')} cm';
}
