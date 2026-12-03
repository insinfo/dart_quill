/// Inserir → Formas e Inserir → WordArt, e a formatação da forma
/// selecionada (Formato da Forma).
///
/// Formas e WordArt são o MESMO nó `textBox` da caixa de texto, com a
/// geometria em `shape` e os efeitos do texto na marca `textEffect`. Assim
/// mover, redimensionar, a disposição do texto, a edição in-place do texto
/// da forma, a paginação, o PDF e a exportação DOCX já valem para elas sem
/// um segundo caminho.
///
/// Como na caixa de texto nova (`text_box_insert.dart`), uma forma nova
/// nasce SEM `word`: a exportação gera o `wps:wsp` dos atributos, então o
/// que está na tela é o que vai para o arquivo.
library;

import '../../platform/dom.dart';
import '../../office/document/docx/drawing_ml.dart'
    show DrawingTheme, resolveTextEffects, w14Namespace;
import '../layout/shape_geometry.dart';
import '../model/index.dart';
import '../state/index.dart';
import 'controller.dart';
import 'ribbon_actions.dart' as actions;

/// Uma entrada da galeria de formas.
typedef OfficeShapeKind = ({
  String preset,
  String name,
  String? headEnd,
  String? tailEnd,
});

OfficeShapeKind _k(String preset, String name,
        {String? headEnd, String? tailEnd}) =>
    (preset: preset, name: name, headEnd: headEnd, tailEnd: tailEnd);

/// Preset especial da galeria: a Caixa de Texto (abre a edição).
const String officeTextBoxShapePreset = 'textBox';

/// As categorias da galeria Formas, na ordem e com os nomes do Word em
/// português.
final List<(String, List<OfficeShapeKind>)> officeShapeCatalog = [
  ('Linhas', [
    _k('line', 'Linha'),
    _k('line', 'Seta', tailEnd: 'triangle'),
    _k('line', 'Seta Dupla', headEnd: 'triangle', tailEnd: 'triangle'),
    _k('bentConnector3', 'Conector: Angulado'),
    _k('bentConnector3', 'Conector: Seta Angulada', tailEnd: 'triangle'),
    _k('bentConnector3', 'Conector: Seta Dupla Angulada',
        headEnd: 'triangle', tailEnd: 'triangle'),
    _k('curvedConnector3', 'Conector: Curvo'),
    _k('curvedConnector3', 'Conector: Seta Curva', tailEnd: 'triangle'),
    _k('curvedConnector3', 'Conector: Seta Dupla Curva',
        headEnd: 'triangle', tailEnd: 'triangle'),
  ]),
  ('Retângulos', [
    _k('rect', 'Retângulo'),
    _k('roundRect', 'Retângulo: Cantos Arredondados'),
    _k('snip1Rect', 'Retângulo: Canto Recortado'),
    _k('snip2SameRect', 'Retângulo: Cantos do Mesmo Lado Recortados'),
    _k('snip2DiagRect', 'Retângulo: Cantos Diagonais Recortados'),
    _k('snipRoundRect', 'Retângulo: Canto Recortado e Arredondado'),
    _k('round1Rect', 'Retângulo: Canto Arredondado'),
    _k('round2SameRect', 'Retângulo: Cantos Arredondados do Mesmo Lado'),
    _k('round2DiagRect', 'Retângulo: Cantos Diagonais Arredondados'),
  ]),
  ('Formas Básicas', [
    _k(officeTextBoxShapePreset, 'Caixa de Texto'),
    _k('ellipse', 'Elipse'),
    _k('triangle', 'Triângulo Isósceles'),
    _k('rtTriangle', 'Triângulo Retângulo'),
    _k('parallelogram', 'Paralelogramo'),
    _k('trapezoid', 'Trapezoide'),
    _k('diamond', 'Losango'),
    _k('pentagon', 'Pentágono Regular'),
    _k('hexagon', 'Hexágono'),
    _k('heptagon', 'Heptágono'),
    _k('octagon', 'Octógono'),
    _k('decagon', 'Decágono'),
    _k('dodecagon', 'Dodecágono'),
    _k('pie', 'Parcial Circular'),
    _k('chord', 'Corda'),
    _k('teardrop', 'Lágrima'),
    _k('frame', 'Moldura'),
    _k('halfFrame', 'Meia Moldura'),
    _k('corner', 'Forma de L'),
    _k('diagStripe', 'Faixa Diagonal'),
    _k('plus', 'Cruz'),
    _k('plaque', 'Placa'),
    _k('can', 'Cilindro'),
    _k('cube', 'Cubo'),
    _k('bevel', 'Bisel'),
    _k('donut', 'Círculo: Vazio'),
    _k('noSmoking', 'Símbolo "Não"'),
    _k('blockArc', 'Arco Grosso'),
    _k('foldedCorner', 'Retângulo: Dobrado'),
    _k('smileyFace', 'Rosto Feliz'),
    _k('heart', 'Coração'),
    _k('lightningBolt', 'Raio'),
    _k('sun', 'Sol'),
    _k('moon', 'Lua'),
    _k('cloud', 'Nuvem'),
    _k('arc', 'Arco'),
    _k('bracketPair', 'Colchete Duplo'),
    _k('bracePair', 'Chave Dupla'),
    _k('leftBracket', 'Colchete Esquerdo'),
    _k('rightBracket', 'Colchete Direito'),
    _k('leftBrace', 'Chave Esquerda'),
    _k('rightBrace', 'Chave Direita'),
  ]),
  ('Setas Largas', [
    _k('rightArrow', 'Seta: para a Direita'),
    _k('leftArrow', 'Seta: para a Esquerda'),
    _k('upArrow', 'Seta: para Cima'),
    _k('downArrow', 'Seta: para Baixo'),
    _k('leftRightArrow', 'Seta: para a Esquerda e para a Direita'),
    _k('upDownArrow', 'Seta: para Cima e para Baixo'),
    _k('quadArrow', 'Seta: em Quatro Direções'),
    _k('leftRightUpArrow', 'Seta: em Três Direções'),
    _k('bentArrow', 'Seta: Dobrada'),
    _k('uturnArrow', 'Seta: em U'),
    _k('leftUpArrow', 'Seta: para a Esquerda e para Cima'),
    _k('bentUpArrow', 'Seta: Dobrada para Cima'),
    _k('curvedRightArrow', 'Seta: Curvada para a Direita'),
    _k('curvedLeftArrow', 'Seta: Curvada para a Esquerda'),
    _k('curvedUpArrow', 'Seta: Curvada para Cima'),
    _k('curvedDownArrow', 'Seta: Curvada para Baixo'),
    _k('stripedRightArrow', 'Seta: Listrada para a Direita'),
    _k('notchedRightArrow', 'Seta: Entalhada para a Direita'),
    _k('homePlate', 'Seta: Pentágono'),
    _k('chevron', 'Seta: Divisa'),
    _k('rightArrowCallout', 'Texto Explicativo: Seta para a Direita'),
    _k('downArrowCallout', 'Texto Explicativo: Seta para Baixo'),
    _k('leftArrowCallout', 'Texto Explicativo: Seta para a Esquerda'),
    _k('upArrowCallout', 'Texto Explicativo: Seta para Cima'),
    _k('circularArrow', 'Seta: Circular'),
  ]),
  ('Formas de Equação', [
    _k('mathPlus', 'Sinal de Adição'),
    _k('mathMinus', 'Sinal de Subtração'),
    _k('mathMultiply', 'Sinal de Multiplicação'),
    _k('mathDivide', 'Sinal de Divisão'),
    _k('mathEqual', 'Igual'),
    _k('mathNotEqual', 'Diferente'),
  ]),
  ('Fluxograma', [
    _k('flowChartProcess', 'Fluxograma: Processo'),
    _k('flowChartAlternateProcess', 'Fluxograma: Processo Alternativo'),
    _k('flowChartDecision', 'Fluxograma: Decisão'),
    _k('flowChartInputOutput', 'Fluxograma: Dados'),
    _k('flowChartPredefinedProcess', 'Fluxograma: Processo Predefinido'),
    _k('flowChartInternalStorage', 'Fluxograma: Armazenamento Interno'),
    _k('flowChartDocument', 'Fluxograma: Documento'),
    _k('flowChartMultidocument', 'Fluxograma: Vários Documentos'),
    _k('flowChartTerminator', 'Fluxograma: Terminação'),
    _k('flowChartPreparation', 'Fluxograma: Preparação'),
    _k('flowChartManualInput', 'Fluxograma: Entrada Manual'),
    _k('flowChartManualOperation', 'Fluxograma: Operação Manual'),
    _k('flowChartConnector', 'Fluxograma: Conector'),
    _k('flowChartOffpageConnector', 'Fluxograma: Conector Fora de Página'),
    _k('flowChartPunchedCard', 'Fluxograma: Cartão'),
    _k('flowChartPunchedTape', 'Fluxograma: Fita Perfurada'),
    _k('flowChartSummingJunction', 'Fluxograma: Junção de Soma'),
    _k('flowChartOr', 'Fluxograma: Ou'),
    _k('flowChartCollate', 'Fluxograma: Agrupar'),
    _k('flowChartSort', 'Fluxograma: Classificar'),
    _k('flowChartExtract', 'Fluxograma: Extrair'),
    _k('flowChartMerge', 'Fluxograma: Mesclar'),
    _k('flowChartOnlineStorage', 'Fluxograma: Dados Armazenados'),
    _k('flowChartDelay', 'Fluxograma: Atraso'),
    _k('flowChartMagneticTape',
        'Fluxograma: Armazenamento de Acesso Sequencial'),
    _k('flowChartMagneticDisk', 'Fluxograma: Disco Magnético'),
    _k('flowChartMagneticDrum', 'Fluxograma: Armazenamento de Acesso Direto'),
    _k('flowChartDisplay', 'Fluxograma: Exibir'),
  ]),
  ('Estrelas e Faixas', [
    _k('irregularSeal1', 'Explosão: 8 Pontos'),
    _k('irregularSeal2', 'Explosão: 14 Pontos'),
    _k('star4', 'Estrela: 4 Pontas'),
    _k('star5', 'Estrela: 5 Pontas'),
    _k('star6', 'Estrela: 6 Pontas'),
    _k('star7', 'Estrela: 7 Pontas'),
    _k('star8', 'Estrela: 8 Pontas'),
    _k('star10', 'Estrela: 10 Pontas'),
    _k('star12', 'Estrela: 12 Pontas'),
    _k('star16', 'Estrela: 16 Pontas'),
    _k('star24', 'Estrela: 24 Pontas'),
    _k('star32', 'Estrela: 32 Pontas'),
    _k('ribbon2', 'Faixa: Inclinada para Cima'),
    _k('ribbon', 'Faixa: Inclinada para Baixo'),
    _k('verticalScroll', 'Pergaminho: Vertical'),
    _k('horizontalScroll', 'Pergaminho: Horizontal'),
    _k('wave', 'Onda'),
    _k('doubleWave', 'Onda Dupla'),
  ]),
  ('Textos Explicativos', [
    _k('wedgeRectCallout', 'Balão de Fala: Retângulo'),
    _k('wedgeRoundRectCallout',
        'Balão de Fala: Retângulo com Cantos Arredondados'),
    _k('wedgeEllipseCallout', 'Balão de Fala: Oval'),
    _k('cloudCallout', 'Balão de Pensamento: Nuvem'),
    _k('borderCallout1', 'Texto Explicativo: Linha'),
    _k('accentCallout1', 'Texto Explicativo: Linha com Barra de Ênfase'),
    _k('callout1', 'Texto Explicativo: Linha sem Borda'),
  ]),
];

/// Cores do estilo padrão de forma do Word 365 (tema Office): preenchimento
/// `accent1`, contorno `accent1` escurecido a 15% e texto branco (`lt1`).
const String officeShapeDefaultFill = '#156082';
const String officeShapeDefaultLine = '#042433';
const String officeShapeDefaultText = '#FFFFFF';

/// 1" — o tamanho com que o Word cria uma forma num clique (sem arrastar).
const int officeShapeDefaultSizeTwips = 1440;

/// Insere a forma [kind] no cursor e a deixa SELECIONADA (com as alças e a
/// aba Formato da Forma), como o Word. Devolve a posição do nó.
int? officeInsertShape(OfficeWordController c, OfficeShapeKind kind,
    {int? widthTwips, int? heightTwips}) {
  final type = c.schema.nodes['textBox'];
  if (type == null) return null;
  final isLine = officeShapeIsLineShape(kind.preset);
  final width = widthTwips ?? officeShapeDefaultSizeTwips;
  final height = heightTwips ?? (isLine ? 0 : officeShapeDefaultSizeTwips);
  final inner = c.schema.node(
    'doc',
    null,
    Fragment.from(c.schema.node('paragraph', {'align': 'center'})),
  );
  final node = type.create({
    'text': '',
    'textBoxDoc': inner.toJSON(),
    'width': width,
    'height': height,
    'insetLeft': 144,
    'insetTop': 72,
    'insetRight': 144,
    'insetBottom': 72,
    'shape': kind.preset,
    'hasText': false,
    'borderWidth': 20,
    'borderColor': isLine ? officeShapeDefaultFill : officeShapeDefaultLine,
    'background': isLine ? null : officeShapeDefaultFill,
    'fontColor': officeShapeDefaultText,
    'verticalAnchor': 'ctr',
    'headEnd': kind.headEnd,
    'tailEnd': kind.tailEnd,
    'wrapMode': 'inFrontOfText',
  });
  return _insertAndSelect(c, node);
}

/// Linhas e conectores: sem preenchimento e com altura zero.
bool officeShapeIsLineShape(String preset) =>
    preset == 'line' ||
    preset.startsWith('bentConnector') ||
    preset.startsWith('curvedConnector') ||
    preset == 'straightConnector1' ||
    preset == 'arc';

int? _insertAndSelect(OfficeWordController c, PMNode node) {
  c.syncSelection();
  final view = c.activeView;
  final tr = view.state.tr..replaceSelectionWith(node);
  final pos = tr.selection.from - 1;
  if (pos < 0 || tr.doc.nodeAt(pos)?.type != node.type) {
    view.dispatch(tr);
    return null;
  }
  tr.setSelection(NodeSelection.create(tr.doc, pos));
  view.dispatch(tr);
  return pos;
}

// ---------------------------------------------------------------------------
// WordArt
// ---------------------------------------------------------------------------

/// Um estilo da galeria WordArt: preenchimento, contorno e efeito do texto.
class OfficeWordArtStyle {
  const OfficeWordArtStyle(this.name,
      {required this.fill,
      this.outline,
      this.outlineWidthEmu = 9525,
      this.shadow = false,
      this.softShadow = false,
      this.glow,
      this.reflection = false});

  final String name;

  /// `RRGGBB` do preenchimento do texto.
  final String fill;
  final String? outline;
  final int outlineWidthEmu;
  final bool shadow;
  final bool softShadow;
  final String? glow;
  final bool reflection;

  /// Os elementos `w14` do rPr, cada um com a própria declaração de
  /// namespace (ver `textEffectsXmlOf`).
  String get xml {
    const ns = ' xmlns:w14="$w14Namespace"';
    final out = StringBuffer();
    if (glow != null) {
      out.write('<w14:glow$ns w14:rad="63500"><w14:srgbClr w14:val="$glow">'
          '<w14:alpha w14:val="60000"/></w14:srgbClr></w14:glow>');
    }
    if (shadow || softShadow) {
      out.write('<w14:shadow$ns '
          'w14:blurRad="${softShadow ? 50800 : 38100}" '
          'w14:dist="${softShadow ? 38100 : 22860}" w14:dir="5400000" '
          'w14:sx="100000" w14:sy="100000" w14:kx="0" w14:ky="0" '
          'w14:algn="tl"><w14:srgbClr w14:val="000000">'
          '<w14:alpha w14:val="${softShadow ? 60000 : 40000}"/></w14:srgbClr>'
          '</w14:shadow>');
    }
    if (reflection) {
      out.write('<w14:reflection$ns w14:blurRad="6350" w14:stA="55000" '
          'w14:stPos="0" w14:endA="300" w14:endPos="45500" w14:dist="0" '
          'w14:dir="5400000" w14:fadeDir="5400000" w14:sx="100000" '
          'w14:sy="-100000" w14:kx="0" w14:ky="0" w14:algn="bl"/>');
    }
    if (outline != null) {
      out.write('<w14:textOutline$ns w14:w="$outlineWidthEmu" '
          'w14:cap="flat" w14:cmpd="sng" w14:algn="ctr">'
          '<w14:solidFill><w14:srgbClr w14:val="$outline"/></w14:solidFill>'
          '<w14:prstDash w14:val="solid"/><w14:round/></w14:textOutline>');
    } else {
      out.write('<w14:textOutline$ns w14:w="0" w14:cap="flat" '
          'w14:cmpd="sng" w14:algn="ctr"><w14:noFill/>'
          '<w14:prstDash w14:val="solid"/><w14:round/></w14:textOutline>');
    }
    out.write('<w14:textFill$ns><w14:solidFill>'
        '<w14:srgbClr w14:val="$fill"/></w14:solidFill></w14:textFill>');
    return out.toString();
  }

  /// O valor da marca `textEffect`: o XML e o desenho resolvido.
  Map<String, Object?> get markValue => {
        'xml': xml,
        ...?resolveTextEffects(xml, DrawingTheme.office),
      };
}

/// Os 15 estilos da galeria WordArt do Word 365 (tema Office), na ordem da
/// grade 5×3.
const List<OfficeWordArtStyle> officeWordArtStyles = [
  OfficeWordArtStyle('Preenchimento: Preto, Cor do texto 1; Sombra',
      fill: '000000', shadow: true),
  OfficeWordArtStyle(
      'Preenchimento: Azul-petróleo escuro, Cor de destaque 1; Sombra',
      fill: '156082', shadow: true),
  OfficeWordArtStyle(
      'Preenchimento: Branco; Contorno: Laranja, Cor de destaque 2; '
      'Brilho: Laranja, Cor de destaque 2',
      fill: 'FFFFFF', outline: 'E97132', glow: 'E97132'),
  OfficeWordArtStyle(
      'Preenchimento: Branco; Contorno: Roxo, Cor de destaque 5; Sombra',
      fill: 'FFFFFF', outline: 'A02B93', shadow: true),
  OfficeWordArtStyle('Preenchimento: Azul, Cor de destaque 4; Sombra Suave',
      fill: '0F9ED5', softShadow: true),
  OfficeWordArtStyle('Preenchimento: Cinza, Cor de destaque 3; Sombra Interna',
      fill: '7F7F7F', outline: 'BFBFBF', outlineWidthEmu: 6350),
  OfficeWordArtStyle('Preenchimento: Roxo, Cor de destaque 5; Reflexo',
      fill: 'A02B93', reflection: true),
  OfficeWordArtStyle(
      'Preenchimento: Branco; Contorno: Azul, Cor de destaque 4; '
      'Brilho: Azul, Cor de destaque 4',
      fill: 'FFFFFF', outline: '0F9ED5', glow: '0F9ED5'),
  OfficeWordArtStyle(
      'Preenchimento: Branco; Contorno: Azul-petróleo, Cor de destaque 1; '
      'Sombra',
      fill: 'FFFFFF', outline: '156082', shadow: true),
  OfficeWordArtStyle('Preenchimento: Verde, Cor de destaque 6; Sombra',
      fill: '196B24', shadow: true),
  OfficeWordArtStyle(
      'Preenchimento: Preto, Cor do texto 1; Contorno: Branco, Cor do fundo '
      '1; Sombra Forte',
      fill: '000000', outline: 'FFFFFF', outlineWidthEmu: 12700,
      softShadow: true),
  OfficeWordArtStyle(
      'Preenchimento: Preto, Cor do texto 1; Contorno: Roxo, Cor de '
      'destaque 5; Sombra',
      fill: '000000', outline: 'A02B93', shadow: true),
  OfficeWordArtStyle(
      'Preenchimento: Roxo, Cor de destaque 5; Brilho: Roxo, Cor de '
      'destaque 5',
      fill: 'A02B93', glow: 'A02B93'),
  OfficeWordArtStyle(
      'Preenchimento: Branco; Contorno: Laranja, Cor de destaque 2; Reflexo',
      fill: 'FFFFFF', outline: 'E97132', reflection: true),
  OfficeWordArtStyle(
      'Preenchimento: Cinza-claro, Cor do fundo 2; Sombra Interna',
      fill: 'E8E8E8', outline: '7F7F7F', outlineWidthEmu: 6350, shadow: true),
];

/// Marcas do texto de um WordArt no estilo [style], em [sizePt].
List<Mark> officeWordArtMarks(Schema schema, OfficeWordArtStyle style,
    {double? sizePt}) {
  return [
    if (schema.marks['color'] != null)
      schema.marks['color']!.create({'value': '#${style.fill}'}),
    if (sizePt != null && schema.marks['size'] != null)
      schema.marks['size']!.create({'value': '${_trim(sizePt)}pt'}),
    if (schema.marks['textEffect'] != null)
      schema.marks['textEffect']!.create({'value': style.markValue}),
  ];
}

String _trim(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

/// Inserir → WordArt: uma caixa sem borda nem preenchimento, que cresce
/// com o texto, com "Seu texto aqui" no estilo escolhido — e já em edição,
/// com o texto selecionado para ser substituído.
int? officeInsertWordArt(OfficeWordController c, OfficeWordArtStyle style,
    {String text = 'Seu texto aqui', double sizePt = 36}) {
  final type = c.schema.nodes['textBox'];
  if (type == null) return null;
  // Largura pelo texto (a medida exata vem do compositor ao desenhar); a
  // altura é a de uma linha: `autoFit` faz a caixa acompanhar o conteúdo.
  final widthTwips = (text.length * sizePt * 0.56 * 20).round() + 288;
  final heightTwips = (sizePt * 1.22 * 20).round() + 144;
  final inner = c.schema.node(
    'doc',
    null,
    Fragment.from(c.schema.node(
      'paragraph',
      {'align': 'center'},
      c.schema.text(text, officeWordArtMarks(c.schema, style, sizePt: sizePt)),
    )),
  );
  final node = type.create({
    'text': text,
    'textBoxDoc': inner.toJSON(),
    'width': widthTwips,
    'height': heightTwips,
    'insetLeft': 144,
    'insetTop': 72,
    'insetRight': 144,
    'insetBottom': 72,
    'shape': 'rect',
    'borderWidth': 0,
    'background': null,
    'autoFit': true,
    'wrapMode': 'inFrontOfText',
  });
  final pos = _insertAndSelect(c, node);
  if (pos != null && !c.textBoxSession.isActive) {
    c.textBoxSession.enter(pos, view: c.activeView);
    final inner = c.textBoxSession.boxView;
    if (inner != null) {
      final doc = inner.state.doc;
      inner.dispatch(inner.state.tr
        ..setSelection(TextSelection.create(doc, 1, doc.content.size - 1)));
    }
  }
  return pos;
}

// ---------------------------------------------------------------------------
// Formato da Forma
// ---------------------------------------------------------------------------

/// A forma/caixa selecionada, ou null.
({int pos, PMNode node})? officeSelectedShape(OfficeWordController c) {
  final target = actions.selectedObject(c);
  if (target == null || target.node.type.name != 'textBox') return null;
  return target;
}

/// Grava [attrs] na forma selecionada, mantendo-a selecionada.
void officeSetShapeAttrs(OfficeWordController c, Map<String, Object?> attrs) {
  final target = officeSelectedShape(c);
  if (target == null) return;
  final view = c.activeView;
  final tr = view.state.tr
    ..setNodeMarkup(target.pos, null, {...target.node.attrs, ...attrs});
  tr.setSelection(NodeSelection.create(tr.doc, target.pos));
  view.dispatch(tr);
}

/// Preenchimento da Forma (`null` = Sem Preenchimento).
void officeSetShapeFill(OfficeWordController c, String? color) =>
    officeSetShapeAttrs(c, {'background': color, 'backgroundAlpha': null});

/// Contorno da Forma (`null` = Sem Contorno).
void officeSetShapeOutline(OfficeWordController c, String? color) {
  final target = officeSelectedShape(c);
  if (target == null) return;
  final width = target.node.attrs['borderWidth'];
  officeSetShapeAttrs(c, {
    'borderColor': color,
    'borderWidth':
        color == null ? 0 : (width is num && width > 0 ? width : 20),
  });
}

/// Espessura do contorno em pontos.
void officeSetShapeOutlineWeight(OfficeWordController c, double points) =>
    officeSetShapeAttrs(c, {'borderWidth': (points * 20).round()});

/// Traços (`solid`, `sysDot`, `sysDash`, `dash`, `dashDot`, `lgDash`…).
void officeSetShapeDash(OfficeWordController c, String dash) =>
    officeSetShapeAttrs(c, {'lineDash': dash == 'solid' ? null : dash});

/// Setas: pontas de início e fim (`null` = sem ponta).
void officeSetShapeArrows(
        OfficeWordController c, String? headEnd, String? tailEnd) =>
    officeSetShapeAttrs(c, {'headEnd': headEnd, 'tailEnd': tailEnd});

/// Girar ▸ 90° à direita/esquerda, Inverter Vertical/Horizontal.
void officeRotateShape(OfficeWordController c, double degrees) {
  final target = officeSelectedShape(c);
  if (target == null) return;
  final current = (target.node.attrs['rotation'] as num?)?.toDouble() ?? 0;
  var next = (current + degrees) % 360;
  if (next < 0) next += 360;
  officeSetShapeAttrs(c, {'rotation': next == 0 ? null : next});
}

void officeFlipShape(OfficeWordController c, {required bool horizontal}) {
  final target = officeSelectedShape(c);
  if (target == null) return;
  final key = horizontal ? 'flipH' : 'flipV';
  officeSetShapeAttrs(c, {key: target.node.attrs[key] == true ? null : true});
}

/// Alterar Forma: troca a geometria mantendo tamanho, cores e texto.
void officeChangeShape(OfficeWordController c, String preset) =>
    officeSetShapeAttrs(c, {'shape': preset});

/// Aplica o estilo WordArt a TODO o texto da forma selecionada (o que o
/// Word faz quando a forma, e não um trecho, está selecionada).
void officeApplyWordArtStyle(
    OfficeWordController c, OfficeWordArtStyle style) {
  final target = officeSelectedShape(c);
  if (target == null) return;
  final raw = target.node.attrs['textBoxDoc'];
  if (raw is! Map) return;
  final schema = c.schema;
  PMNode doc;
  try {
    doc = PMNode.fromJSON(schema, Map<String, dynamic>.from(raw));
  } catch (_) {
    return;
  }
  final marks = officeWordArtMarks(schema, style);
  PMNode restyle(PMNode node) {
    if (node.isText) {
      var set = node.marks
          .where((m) => m.type.name != 'color' && m.type.name != 'textEffect')
          .toList();
      for (final mark in marks) {
        set = mark.addToSet(set);
      }
      return node.mark(set);
    }
    if (node.isLeaf) return node;
    final children = <PMNode>[];
    for (var i = 0; i < node.childCount; i++) {
      children.add(restyle(node.child(i)));
    }
    return node.copy(Fragment.fromArray(children));
  }

  officeSetShapeAttrs(c, {'textBoxDoc': restyle(doc).toJSON()});
}

// ---------------------------------------------------------------------------
// Galerias
// ---------------------------------------------------------------------------

/// Ícone SVG (data URI) de [kind] para as galerias, no cinza do Word.
String officeShapeIconSrc(OfficeShapeKind kind, {double size = 22}) {
  if (kind.preset == officeTextBoxShapePreset) {
    final svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
        'width="$size" height="$size"><rect x="2.5" y="3.5" width="19" '
        'height="17" fill="#fff" stroke="#4d4d4d"/><path d="M6 8h12M6 12h12'
        'M6 16h8" stroke="#4d4d4d"/><text x="5" y="10" font-size="7" '
        'font-family="Arial" fill="#4d4d4d">A</text></svg>';
    return 'data:image/svg+xml;charset=utf-8,${Uri.encodeComponent(svg)}';
  }
  final isLine = officeShapeIsLineShape(kind.preset);
  const inset = 3.0;
  final w = size - inset * 2;
  final h = isLine ? w : size - inset * 2;
  final svg = officeShapeSvg(
    paths: officeShapePaths(preset: kind.preset, w: w, h: h),
    w: w,
    h: h,
    pad: inset,
    fill: isLine ? null : '#4D4D4D',
    stroke: '#4D4D4D',
    strokeWidth: isLine ? 1.2 : .8,
    headEnd: kind.headEnd,
    tailEnd: kind.tailEnd,
  );
  return 'data:image/svg+xml;charset=utf-8,${Uri.encodeComponent(svg)}';
}

/// A galeria Formas: categorias com a grade de ícones.
DomElement buildShapeGallery(
    OfficeWordController c, void Function(OfficeShapeKind kind) onPick,
    {bool includeTextBox = true}) {
  final kit = OfficeDomKit(c.adapter);
  final gallery = kit.el('div', 'dq-office-shapes');
  gallery.setAttribute('role', 'menu');
  for (final (title, kinds) in officeShapeCatalog) {
    final heading = kit.el('div', 'dq-office-shapes-heading');
    heading.appendText(title);
    gallery.append(heading);
    final grid = kit.el('div', 'dq-office-shapes-grid');
    for (final kind in kinds) {
      if (!includeTextBox && kind.preset == officeTextBoxShapePreset) continue;
      final cell = kit.el('button', 'dq-office-shape-cell');
      cell.setAttribute('type', 'button');
      cell.setAttribute('role', 'menuitem');
      cell.setAttribute('title', kind.name);
      cell.setAttribute('aria-label', kind.name);
      cell.setAttribute('data-shape', kind.preset);
      final icon = kit.el('img', 'dq-office-shape-icon');
      icon.setAttribute('alt', '');
      icon.setAttribute('src', officeShapeIconSrc(kind));
      cell.append(icon);
      cell.addEventListener('mousedown', (event) => event.preventDefault());
      cell.addEventListener('click', (event) {
        event.preventDefault();
        onPick(kind);
      });
      grid.append(cell);
    }
    gallery.append(grid);
  }
  return gallery;
}

/// A galeria WordArt: a letra "A" em cada um dos 15 estilos.
DomElement buildWordArtGallery(
    OfficeWordController c, void Function(OfficeWordArtStyle style) onPick) {
  final kit = OfficeDomKit(c.adapter);
  final gallery = kit.el('div', 'dq-office-wordart');
  gallery.setAttribute('role', 'menu');
  for (final style in officeWordArtStyles) {
    final cell = kit.el('button', 'dq-office-wordart-cell');
    cell.setAttribute('type', 'button');
    cell.setAttribute('role', 'menuitem');
    cell.setAttribute('title', style.name);
    cell.setAttribute('aria-label', style.name);
    final effect = style.markValue;
    final css = StringBuffer('color:#${style.fill};');
    final outline = effect['outline'];
    if (outline is String) {
      css.write('-webkit-text-stroke:1px $outline;paint-order:stroke fill;');
    }
    final shadows = <String>[];
    if (effect['glow'] is String) shadows.add('0 0 4px ${effect['glow']}');
    if (effect['shadow'] is String) shadows.add('1px 2px 2px rgba(0,0,0,.45)');
    if (style.reflection) shadows.add('0 6px 1px rgba(0,0,0,.12)');
    if (shadows.isNotEmpty) css.write('text-shadow:${shadows.join(',')};');
    final letter = kit.el('span', 'dq-office-wordart-letter');
    letter.setAttribute('style', css.toString());
    letter.appendText('A');
    cell.append(letter);
    cell.addEventListener('mousedown', (event) => event.preventDefault());
    cell.addEventListener('click', (event) {
      event.preventDefault();
      onPick(style);
    });
    gallery.append(cell);
  }
  return gallery;
}

const String officeShapesGroup = 'insert:shapes';
const String officeWordArtGroup = 'insert:wordart';

/// Abre a galeria Formas ancorada em [anchor]; o clique insere a forma (ou a
/// caixa de texto, que entra em edição).
void openShapeGallery(OfficeWordController c, DomElement anchor,
    {void Function(OfficeShapeKind kind)? onPick, String? group}) {
  final id = group ?? officeShapesGroup;
  if (c.overlay.closeGroup(id)) return;
  c.overlay.open(
    id,
    buildShapeGallery(c, (kind) {
      c.overlay.closeGroup(id);
      if (onPick != null) {
        onPick(kind);
      } else if (kind.preset == officeTextBoxShapePreset) {
        insertTextBoxFromGallery(c);
      } else {
        officeInsertShape(c, kind);
      }
    }, includeTextBox: onPick == null),
    anchor: anchor,
  );
}

/// Ganchos para a aba ligar a Caixa de Texto existente sem este arquivo
/// importar a sessão de caixa (evita o ciclo `text_box_insert` ↔ galeria).
void Function(OfficeWordController c) insertTextBoxFromGallery = (_) {};

void openWordArtGallery(OfficeWordController c, DomElement anchor,
    {void Function(OfficeWordArtStyle style)? onPick}) {
  if (c.overlay.closeGroup(officeWordArtGroup)) return;
  c.overlay.open(
    officeWordArtGroup,
    buildWordArtGallery(c, (style) {
      c.overlay.closeGroup(officeWordArtGroup);
      if (onPick != null) {
        onPick(style);
      } else {
        officeInsertWordArt(c, style);
      }
    }),
    anchor: anchor,
  );
}
