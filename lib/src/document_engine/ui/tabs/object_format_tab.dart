/// Aba contextual "Formato de Imagem" / "Formato da Forma" — a faixa que o
/// Word abre quando um objeto está selecionado.
///
/// **A regra do plano vale aqui como em todo o resto: nenhum controle grava
/// um atributo que o compositor ignora.** Por isso a aba é curta e cada
/// controle foi conferido contra `layout/layout_composer.dart` e
/// `layout/dom_renderer.dart`:
///
/// * **Tamanho** (`width`/`height` em twips) — é o que a alça de
///   redimensionamento já grava, pela MESMA função
///   (`ribbon_actions.setObjectSizeTwips`). O spinner e a alça não podem ter
///   dois caminhos: só um deles preservaria a seleção do nó.
/// * **Alinhar** — `positionHAlign` na caixa de texto (o renderer o lê em
///   `_renderTextBox`) e alinhamento do PARÁGRAFO na imagem em linha, que são
///   os dois comportamentos do Word.
/// * **Disposição do texto** — abre o MESMO menu do popover do objeto
///   (`ui/layout_options.dart`), com os modos que o compositor não honra
///   visíveis e desabilitados, com o motivo escrito.
///
/// * **Formas e WordArt** (só quando o objeto é uma forma/caixa): Alterar
///   Forma, Preenchimento, Contorno (cor, espessura, traços, setas),
///   Estilos de WordArt e Girar. Todos gravam atributos que o compositor
///   desenha (`layout/shape_geometry.dart`) e que a exportação leva ao XML
///   — inclusive o de uma forma IMPORTADA, operado por cirurgia
///   (`docx_codec._textBoxRawXmlWithShape`) só quando a assinatura da
///   geometria mudou.
///
/// O que o Word tem aqui e esta aba NÃO tem, com motivo: correções, cor,
/// efeitos artísticos, moldura/estilos de imagem e recorte de IMAGEM — nada
/// disso existe no `PageGraph` (a imagem é projetada com `src`, largura e
/// altura), então cada um seria um botão que não muda um pixel.
library;

import '../../../platform/dom.dart';
import '../controller.dart';
import '../layout_options.dart';
import '../ribbon.dart';
import '../menu.dart';
import '../ribbon_actions.dart' as actions;
import '../shape_insert.dart';

/// Rótulo da aba para o objeto selecionado — o vocabulário do Word.
String officeObjectFormatTabLabel(OfficeWordController c) {
  final target = actions.selectedObject(c);
  return target?.node.type.name == 'textBox'
      ? 'Formato da Forma'
      : 'Formato de Imagem';
}

List<DomElement> buildObjectFormatTab(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  return [
    kit.group('Organizar', [
      kit.row([
        kit.button('⯇', 'Alinhar objeto à esquerda',
            () => actions.setObjectAlign(c, 'left'),
            icon: 'align-left'),
        kit.button(
            '☰', 'Centralizar objeto', () => actions.setObjectAlign(c, 'center'),
            icon: 'align-center'),
        kit.button('⯈', 'Alinhar objeto à direita',
            () => actions.setObjectAlign(c, 'right'),
            icon: 'align-right'),
      ]),
      kit.row([
        layoutOptionsButton(c),
        kit.button('Excluir', 'Excluir o objeto selecionado',
            () => actions.deleteSelectedObject(c),
            extraClass: 'dq-office-btn-labeled', icon: 'delcell'),
      ]),
    ]),
    if (officeSelectedShape(c) != null) ...[
      kit.group('Inserir Formas', [
        kit.row([_changeShapeButton(ctx)]),
      ]),
      kit.group('Estilos de Forma', [
        kit.row([
          menuButton(c, 'Preenchimento', 'Preenchimento da Forma',
              'shape:fill', () => _colorEntries(c, fill: true),
              icon: 'highlight', showLabel: true),
        ]),
        kit.row([
          menuButton(c, 'Contorno', 'Contorno da Forma', 'shape:outline',
              () => _outlineEntries(c),
              icon: 'border-out', showLabel: true),
        ]),
        kit.row([
          menuButton(c, 'Setas', 'Setas (pontas da linha)', 'shape:arrows',
              () => _arrowEntries(c),
              icon: 'insertshape', showLabel: true),
        ]),
      ]),
      kit.group('Estilos de WordArt', [
        kit.row([_wordArtStyleButton(ctx)]),
      ]),
    ],
    kit.group('Tamanho', [
      kit.row([_sizeField(ctx, isHeight: true)]),
      kit.row([_sizeField(ctx, isHeight: false), _ratioLock(ctx)]),
    ]),
    if (officeSelectedShape(c) != null)
      kit.group('Girar', [
        kit.row([
          menuButton(c, 'Girar', 'Girar Objetos', 'shape:rotate',
              () => _rotateEntries(c),
              icon: 'flip-hor', showLabel: true),
        ]),
      ]),
  ];
}

/// Cores das paletas de forma: o tema Office e as cores padrão do Word.
const List<(String, String)> _shapeColors = [
  ('#FFFFFF', 'Branco'),
  ('#000000', 'Preto'),
  ('#E8E8E8', 'Cinza-claro'),
  ('#0E2841', 'Azul-escuro'),
  ('#156082', 'Azul-petróleo'),
  ('#E97132', 'Laranja'),
  ('#196B24', 'Verde-escuro'),
  ('#0F9ED5', 'Azul'),
  ('#A02B93', 'Roxo'),
  ('#4EA72E', 'Verde'),
  ('#C00000', 'Vermelho-escuro'),
  ('#FF0000', 'Vermelho'),
  ('#FFC000', 'Laranja-claro'),
  ('#FFFF00', 'Amarelo'),
  ('#92D050', 'Verde-claro'),
  ('#00B0F0', 'Azul-claro'),
  ('#0070C0', 'Azul médio'),
  ('#7030A0', 'Roxo-escuro'),
];

DomElement Function(OfficeDomKit kit) _swatch(String color) => (kit) {
      final swatch = kit.el('span', 'dq-office-menu-swatch');
      swatch.setAttribute('style',
          'display:inline-block;width:14px;height:14px;'
          'border:1px solid #8a8a8a;background:$color;');
      return swatch;
    };

List<OfficeMenuEntry> _colorEntries(OfficeWordController c,
    {required bool fill}) {
  final node = officeSelectedShape(c)?.node;
  final current =
      '${node?.attrs[fill ? 'background' : 'borderColor'] ?? ''}'.toUpperCase();
  return [
    for (final (color, name) in _shapeColors)
      OfficeMenuEntry(
        label: name,
        preview: _swatch(color),
        checked: current == color,
        onSelect: () => fill
            ? officeSetShapeFill(c, color)
            : officeSetShapeOutline(c, color),
      ),
    const OfficeMenuEntry.separator(),
    OfficeMenuEntry(
      label: fill ? 'Sem Preenchimento' : 'Sem Contorno',
      checked: fill
          ? node?.attrs['background'] == null
          : (node?.attrs['borderWidth'] as num? ?? 0) <= 0,
      onSelect: () =>
          fill ? officeSetShapeFill(c, null) : officeSetShapeOutline(c, null),
    ),
  ];
}

List<OfficeMenuEntry> _outlineEntries(OfficeWordController c) {
  final node = officeSelectedShape(c)?.node;
  final width = (node?.attrs['borderWidth'] as num?)?.toDouble() ?? 0;
  final dash = '${node?.attrs['lineDash'] ?? 'solid'}';
  return [
    ..._colorEntries(c, fill: false),
    const OfficeMenuEntry.separator(),
    for (final pt in const [0.25, 0.5, 0.75, 1.0, 1.5, 2.25, 3.0, 4.5, 6.0])
      OfficeMenuEntry(
        label: 'Espessura: ${_ptLabel(pt)} pt',
        checked: (width - pt * 20).abs() < .5,
        onSelect: () => officeSetShapeOutlineWeight(c, pt),
      ),
    const OfficeMenuEntry.separator(),
    for (final (value, label) in const [
      ('solid', 'Traço: Sólido'),
      ('sysDot', 'Traço: Ponto Redondo'),
      ('sysDash', 'Traço: Ponto Quadrado'),
      ('dash', 'Traço: Tracejado'),
      ('dashDot', 'Traço: Traço Ponto'),
      ('lgDash', 'Traço: Traço Longo'),
      ('lgDashDot', 'Traço: Traço Longo Ponto'),
      ('lgDashDotDot', 'Traço: Traço Longo Ponto Ponto'),
    ])
      OfficeMenuEntry(
        label: label,
        checked: dash == value,
        onSelect: () => officeSetShapeDash(c, value),
      ),
  ];
}

String _ptLabel(double pt) => pt == pt.roundToDouble()
    ? pt.toStringAsFixed(0)
    : pt.toString().replaceAll('.', ',');

List<OfficeMenuEntry> _arrowEntries(OfficeWordController c) {
  final node = officeSelectedShape(c)?.node;
  final head = node?.attrs['headEnd'], tail = node?.attrs['tailEnd'];
  OfficeMenuEntry entry(String label, String? h, String? t) => OfficeMenuEntry(
        label: label,
        checked: head == h && tail == t,
        onSelect: () => officeSetShapeArrows(c, h, t),
      );
  return [
    entry('Sem Setas', null, null),
    entry('Seta no Fim', null, 'triangle'),
    entry('Seta no Início', 'triangle', null),
    entry('Setas nas Duas Pontas', 'triangle', 'triangle'),
    entry('Seta Aberta no Fim', null, 'arrow'),
    entry('Seta Furtiva no Fim', null, 'stealth'),
    entry('Losango no Fim', null, 'diamond'),
    entry('Círculo no Fim', null, 'oval'),
    entry('Círculo e Seta', 'oval', 'triangle'),
  ];
}

List<OfficeMenuEntry> _rotateEntries(OfficeWordController c) => [
      OfficeMenuEntry(
          label: 'Girar 90° para a Direita',
          onSelect: () => officeRotateShape(c, 90)),
      OfficeMenuEntry(
          label: 'Girar 90° para a Esquerda',
          onSelect: () => officeRotateShape(c, -90)),
      OfficeMenuEntry(
          label: 'Inverter Verticalmente',
          onSelect: () => officeFlipShape(c, horizontal: false)),
      OfficeMenuEntry(
          label: 'Inverter Horizontalmente',
          onSelect: () => officeFlipShape(c, horizontal: true)),
    ];

DomElement _changeShapeButton(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final wrap = kit.el('span', 'dq-office-menuwrap');
  wrap.append(kit.button('Alterar Forma', 'Alterar Forma',
      () => openShapeGallery(c, wrap,
          group: 'shape:change',
          onPick: (kind) => officeChangeShape(c, kind.preset)),
      icon: 'insertshape',
      extraClass: 'dq-office-btn-menu dq-office-btn-labeled'));
  return wrap;
}

DomElement _wordArtStyleButton(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final wrap = kit.el('span', 'dq-office-menuwrap');
  wrap.append(kit.button('Estilos Rápidos', 'Estilos de WordArt',
      () => openWordArtGallery(c, wrap,
          onPick: (style) => officeApplyWordArtStyle(c, style)),
      icon: 'fontcolor',
      extraClass: 'dq-office-btn-menu dq-office-btn-labeled'));
  return wrap;
}

/// Trava de proporção da aba (não é do modelo: é uma preferência da UI, como
/// a caixa "Bloquear taxa de proporção" do Word).
///
/// Estática porque a aba é RECONSTRUÍDA a cada troca de contexto; guardar a
/// escolha no elemento a perderia no primeiro clique fora do objeto.
bool _keepRatio = true;

DomElement _ratioLock(RibbonContext ctx) {
  final kit = ctx.kit;
  final wrap = kit.el('label', 'dq-office-checkfield');
  final input = kit.el('input', 'dq-office-checkfield-input');
  input.setAttribute('type', 'checkbox');
  // O estado mora no `value`, como nos diálogos e no painel Localizar: um
  // caminho só de leitura para todo controle, sem um ramo por tipo.
  input.value = _keepRatio ? 'true' : 'false';
  if (_keepRatio) input.setAttribute('checked', 'checked');
  input.addEventListener('change', (_) {
    _keepRatio = input.value != 'true';
    input.value = _keepRatio ? 'true' : 'false';
  });
  wrap.append(input);
  final caption = kit.el('span', 'dq-office-checkfield-label');
  caption.appendText('Proporção');
  wrap.append(caption);
  return wrap;
}

/// Altura/Largura em CENTÍMETROS, como o Word rotula os dois campos.
///
/// O valor exibido vem do modelo a cada refresh (`registerRefresh`): a UI
/// reflete o documento, e arrastar a alça tem de mudar o número aqui sem que
/// este arquivo saiba que existe uma alça.
DomElement _sizeField(RibbonContext ctx, {required bool isHeight}) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final label = isHeight ? 'Altura' : 'Largura';
  final wrap = kit.el('label', 'dq-office-spinner');
  final caption = kit.el('span', 'dq-office-spinner-label');
  caption.appendText(label);
  wrap.append(caption);

  final input = kit.el('input', 'dq-office-spinner-input');
  input.setAttribute('type', 'number');
  input.setAttribute('step', '0.1');
  input.setAttribute('min', '0.1');
  input.setAttribute('title', '$label do objeto, em cm');
  input.addEventListener('change', (_) {
    final typed = double.tryParse(input.value.replaceAll(',', '.'));
    final size = actions.objectSizeTwips(c);
    if (typed == null || typed <= 0 || size == null) return;
    final twips = (typed * 567).round();
    if (twips <= 0) return;
    // Com a proporção travada, a outra dimensão acompanha — é o
    // comportamento padrão do Word para imagem.
    final ratio = size.height / size.width;
    actions.setObjectSizeTwips(
      c,
      widthTwips: isHeight
          ? (_keepRatio ? (twips / (ratio == 0 ? 1 : ratio)).round() : null)
          : twips,
      heightTwips: isHeight ? twips : (_keepRatio ? (twips * ratio).round() : null),
    );
  });
  wrap.append(input);

  ctx.registerRefresh(() {
    final size = actions.objectSizeTwips(c);
    if (size == null) {
      input.value = '';
      return;
    }
    final cm = (isHeight ? size.height : size.width) / 567.0;
    input.value = cm.toStringAsFixed(2);
  });
  return wrap;
}
