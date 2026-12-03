// Propriedades de formas OfficeArt ([MS-ODRAW]) → DrawingML.
//
// Funções puras que traduzem a tabela de propriedades (FOPT) de uma forma
// em partes de `wps:spPr` / `wps:bodyPr`: geometria predefinida ou livre,
// preenchimento, linha, sombra e o "warp" de texto do WordArt. O que não
// tem equivalente é relatado pelo callback [LostEffect] (o conversor
// transforma em aviso); nada é descartado em silêncio.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'docx_xml.dart' show hex6;
import 'hwpf/office_art.dart';
import 'poifs/little_endian.dart';

/// Recebe a descrição (com `{n}`) de um efeito que foi perdido/aproximado.
typedef LostEffect = void Function(String message);

/// Leitura tipada das propriedades FOPT de uma forma (pid → valor).
class ArtProps {
  final Map<int, int> values;

  const ArtProps(this.values);

  int? operator [](int pid) => values[pid];

  bool has(int pid) => values.containsKey(pid);

  int intOr(int pid, int fallback) => values[pid] ?? fallback;

  /// Propriedade booleana de um grupo de bits: [bit] é o valor e
  /// `bit << 16` o fUse correspondente; sem fUse vale [fallback].
  bool flag(int pid, int bit, bool fallback) {
    final v = values[pid];
    if (v == null || v & (bit << 16) == 0) return fallback;
    return v & bit != 0;
  }

  /// Valor 16.16 (FixedPoint) como double.
  double fixed(int pid, double fallback) {
    final v = values[pid];
    return v == null ? fallback : v / 65536.0;
  }

  /// Rotação em graus, normalizada para [0, 360).
  double get rotation {
    final r = fixed(0x0004, 0) % 360;
    return r < 0 ? r + 360 : r;
  }

  /// fHidden (Group Shape Boolean Properties, 0x03BF bit 1).
  bool get hidden => flag(0x03BF, 0x02, false);

  bool get filled => flag(0x01BF, 0x10, true);
  bool get lined => flag(0x01FF, 0x08, true);
  bool get shadowed => flag(0x023F, 0x02, false);

  /// fc3D (3D Object Boolean Properties, 0x02BF bit 3).
  bool get threeD => flag(0x02BF, 0x08, false);
}

/// OfficeArtCOLORREF → RGB hexadecimal, ou `null` quando a cor não tem RGB
/// fixo (índice de paleta, cor de sistema sem equivalente).
///
/// Bytes: R, G, B e flags (fPaletteIndex 0x01, fPaletteRGB 0x02,
/// fSystemRGB 0x04, fSchemeIndex 0x08, fSysIndex 0x10). [fillHex] e
/// [lineHex] resolvem as cores de sistema "cor do preenchimento/da linha
/// desta forma" (0xF0/0xF1).
String? artColor(int? value, {String? fillHex, String? lineHex}) {
  if (value == null) return null;
  final flags = (value >> 24) & 0xFF;
  final rgb = hex6(((value & 0xFF) << 16) | (value & 0xFF00) | ((value >> 16) & 0xFF));
  if (flags & 0x10 != 0) {
    return switch (value & 0xFF) {
      0xF0 => fillHex,
      0xF1 => lineHex,
      0x05 => 'FFFFFF', // COLOR_WINDOW
      0x08 => '000000', // COLOR_WINDOWTEXT
      _ => null,
    };
  }
  if (flags & 0x08 != 0) {
    // Esquema de cores (herança do PowerPoint): 0 fundo, 1 texto/linhas,
    // 2 sombras, 3 título. O Word usa o esquema padrão.
    return switch (value & 0xFF) {
      0 => 'FFFFFF',
      1 => '000000',
      2 => '808080',
      3 => '000000',
      _ => null,
    };
  }
  if (flags & 0x01 != 0) return null;
  return rgb;
}

/// `<a:srgbClr>` com transparência opcional (opacidade 16.16).
String _srgb(String hex, double opacity) {
  if (opacity >= 0.999) return '<a:srgbClr val="$hex"/>';
  final alpha = (opacity.clamp(0.0, 1.0) * 100000).round();
  return '<a:srgbClr val="$hex"><a:alpha val="$alpha"/></a:srgbClr>';
}

/// MSOSPT ([MS-ODRAW] 2.4.24) → ST_ShapeType. Derivado do `ShapeType` do
/// Apache POI (nativeId → nome OOXML), com os tipos sem par mapeados para o
/// mais próximo.
const Map<int, String> _presets = {
  1: 'rect', 2: 'roundRect', 3: 'ellipse', 4: 'diamond', 5: 'triangle',
  6: 'rtTriangle', 7: 'parallelogram', 8: 'trapezoid', 9: 'hexagon',
  10: 'octagon', 11: 'plus', 12: 'star5', 13: 'rightArrow',
  14: 'rightArrow', // msosptThickArrow
  15: 'homePlate', 16: 'cube',
  17: 'wedgeRoundRectCallout', // msosptBalloon
  18: 'star16', 19: 'arc', 20: 'line', 21: 'plaque', 22: 'can', 23: 'donut',
  32: 'straightConnector1', 33: 'bentConnector2', 34: 'bentConnector3',
  35: 'bentConnector4', 36: 'bentConnector5', 37: 'curvedConnector2',
  38: 'curvedConnector3', 39: 'curvedConnector4', 40: 'curvedConnector5',
  41: 'callout1', 42: 'callout2', 43: 'callout3', 44: 'accentCallout1',
  45: 'accentCallout2', 46: 'accentCallout3', 47: 'borderCallout1',
  48: 'borderCallout2', 49: 'borderCallout3', 50: 'accentBorderCallout1',
  51: 'accentBorderCallout2', 52: 'accentBorderCallout3', 53: 'ribbon',
  54: 'ribbon2', 55: 'chevron', 56: 'pentagon', 57: 'noSmoking', 58: 'star8',
  59: 'star16', 60: 'star32', 61: 'wedgeRectCallout',
  62: 'wedgeRoundRectCallout', 63: 'wedgeEllipseCallout', 64: 'wave',
  65: 'foldedCorner', 66: 'leftArrow', 67: 'downArrow', 68: 'upArrow',
  69: 'leftRightArrow', 70: 'upDownArrow', 71: 'irregularSeal1',
  72: 'irregularSeal2', 73: 'lightningBolt', 74: 'heart',
  75: 'rect', // msosptPictureFrame: moldura de imagem sem imagem
  76: 'quadArrow', 77: 'leftArrowCallout', 78: 'rightArrowCallout',
  79: 'upArrowCallout', 80: 'downArrowCallout', 81: 'leftRightArrowCallout',
  82: 'upDownArrowCallout', 83: 'quadArrowCallout', 84: 'bevel',
  85: 'leftBracket', 86: 'rightBracket', 87: 'leftBrace', 88: 'rightBrace',
  89: 'leftUpArrow', 90: 'bentUpArrow', 91: 'bentArrow', 92: 'star24',
  93: 'stripedRightArrow', 94: 'notchedRightArrow', 95: 'blockArc',
  96: 'smileyFace', 97: 'verticalScroll', 98: 'horizontalScroll',
  99: 'circularArrow',
  100: 'circularArrow', // msosptNotchedCircularArrow
  101: 'uturnArrow', 102: 'curvedRightArrow', 103: 'curvedLeftArrow',
  104: 'curvedUpArrow', 105: 'curvedDownArrow', 106: 'cloudCallout',
  107: 'ellipseRibbon', 108: 'ellipseRibbon2', 109: 'flowChartProcess',
  110: 'flowChartDecision', 111: 'flowChartInputOutput',
  112: 'flowChartPredefinedProcess', 113: 'flowChartInternalStorage',
  114: 'flowChartDocument', 115: 'flowChartMultidocument',
  116: 'flowChartTerminator', 117: 'flowChartPreparation',
  118: 'flowChartManualInput', 119: 'flowChartManualOperation',
  120: 'flowChartConnector', 121: 'flowChartPunchedCard',
  122: 'flowChartPunchedTape', 123: 'flowChartSummingJunction',
  124: 'flowChartOr', 125: 'flowChartCollate', 126: 'flowChartSort',
  127: 'flowChartExtract', 128: 'flowChartMerge',
  129: 'flowChartOfflineStorage', 130: 'flowChartOnlineStorage',
  131: 'flowChartMagneticTape', 132: 'flowChartMagneticDisk',
  133: 'flowChartMagneticDrum', 134: 'flowChartDisplay',
  135: 'flowChartDelay', 176: 'flowChartAlternateProcess',
  177: 'flowChartOffpageConnector',
  178: 'callout1', 179: 'accentCallout1', 180: 'borderCallout1',
  181: 'accentBorderCallout1', // msosptCallout90 e variantes
  182: 'leftRightUpArrow', 183: 'sun', 184: 'moon', 185: 'bracketPair',
  186: 'bracePair', 187: 'star4', 188: 'doubleWave', 189: 'actionButtonBlank',
  190: 'actionButtonHome', 191: 'actionButtonHelp',
  192: 'actionButtonInformation', 193: 'actionButtonForwardNext',
  194: 'actionButtonBackPrevious', 195: 'actionButtonEnd',
  196: 'actionButtonBeginning', 197: 'actionButtonReturn',
  198: 'actionButtonDocument', 199: 'actionButtonSound',
  200: 'actionButtonMovie',
  201: 'rect', // msosptHostControl
  202: 'rect', // msosptTextBox
};

/// Geometria predefinida do tipo [spt], ou `null` (forma livre/grupo).
String? presetGeometry(int spt) {
  if (isWordArtType(spt)) return 'rect';
  return _presets[spt];
}

/// Tipos de WordArt: os antigos (msosptTextSimple…msosptTextOnRing) e os do
/// Word 97+ (msosptTextPlainText…msosptTextCanDown).
bool isWordArtType(int spt) => (spt >= 24 && spt <= 31) || (spt >= 136 && spt <= 175);

/// msosptTextPlainText…msosptTextCanDown → ST_TextShapeType, na ordem.
const List<String> _textWarps = [
  'textPlain', 'textStop', 'textTriangle', 'textTriangleInverted',
  'textChevron', 'textChevronInverted', 'textRingInside', 'textRingOutside',
  'textArchUp', 'textArchDown', 'textCircle', 'textButton',
  'textArchUpPour', 'textArchDownPour', 'textCirclePour', 'textButtonPour',
  'textCurveUp', 'textCurveDown', 'textCascadeUp', 'textCascadeDown',
  'textWave1', 'textWave2', 'textDoubleWave1', 'textWave4', 'textInflate',
  'textDeflate', 'textInflateBottom', 'textDeflateBottom', 'textInflateTop',
  'textDeflateTop', 'textDeflateInflate', 'textDeflateInflateDeflate',
  'textFadeRight', 'textFadeLeft', 'textFadeUp', 'textFadeDown',
  'textSlantUp', 'textSlantDown', 'textCanUp', 'textCanDown',
];

/// Deformação de texto (a:prstTxWarp) de um WordArt e se ela é exata.
/// Os tipos pré-Word 97 (24–31) não têm par e ficam aproximados.
(String, bool) textWarp(int spt) {
  if (spt >= 136 && spt <= 175) return (_textWarps[spt - 136], true);
  return switch (spt) {
    27 => ('textCurveUp', false),
    28 => ('textWave1', false),
    29 => ('textRingInside', false),
    30 => ('textArchUp', false),
    31 => ('textCircle', false),
    _ => ('textPlain', spt == 24),
  };
}

/// `a:prstGeom` com os ajustes que têm tradução direta.
///
/// Convertidos: o raio do retângulo arredondado (o adjustValue do OfficeArt
/// é uma fração, de 21600, do lado menor — a mesma grandeza do `adj` do
/// DrawingML, de 100000) e a espessura do corpo/comprimento da ponta das
/// setas simples. Os demais ajustes têm semântica própria por forma e são
/// relatados. [cx]/[cy] é o tamanho da forma (qualquer unidade).
String presetGeometryXml(String prst, int spt, ArtProps props, LostEffect lost,
    {int cx = 1, int cy = 1}) {
  String gd(String name, num value) =>
      '<a:gd name="$name" fmla="val ${value.round().clamp(0, 100000)}"/>';
  final a1 = props[0x0147];
  final a2 = props[0x0148];
  final hasOther = [for (var pid = 0x0149; pid <= 0x0150; pid++) pid].any(props.has);
  final ss = math.max(1, math.min(cx.abs(), cy.abs()));
  var avLst = '<a:avLst/>';
  var mapped = a1 == null && a2 == null;
  if (!hasOther && (a1 != null || a2 != null)) {
    switch (spt) {
      case 2:
        if (a2 == null) {
          avLst = '<a:avLst>${gd('adj', math.min(50000, a1! * 100000 / 21600))}</a:avLst>';
          mapped = true;
        }
      case 13 || 66 || 67 || 68:
        // msosptArrow/LeftArrow/DownArrow/UpArrow: adjust = onde a ponta
        // começa (eixo da seta), adjust2 = borda do corpo (eixo transversal),
        // ambos em 21600 avos. DrawingML: adj1 = espessura do corpo em
        // fração do lado transversal, adj2 = comprimento da ponta em fração
        // do lado menor.
        final horizontal = spt == 13 || spt == 66;
        final along = horizontal ? cx.abs() : cy.abs();
        final head = a1 ?? (spt == 13 || spt == 67 ? 16200 : 5400);
        final edge = a2 ?? 5400;
        final headLength = spt == 13 || spt == 67 ? 21600 - head : head;
        avLst = '<a:avLst>${gd('adj1', (21600 - 2 * edge) * 100000 / 21600)}'
            '${gd('adj2', along * headLength / 21600 * 100000 / ss)}</a:avLst>';
        mapped = true;
    }
  }
  if (!mapped && !isWordArtType(spt) && spt != 202 && spt != 75) {
    lost('{n} forma(s) com ajustes de geometria (pontas de seta, cantos, '
        'chanfros) foram desenhadas com as proporções padrão.');
  }
  return '<a:prstGeom prst="$prst">$avLst</a:prstGeom>';
}

/// `a:custGeom` de uma forma livre (msosptNotPrimitive) a partir de
/// pVertices/pSegmentInfo ([MS-ODRAW] 2.3.6.x, MSOPATHINFO), ou `null`
/// quando o caminho usa fórmulas ou segmentos sem tradução.
String? customGeometryXml(Uint8List data, ArtRecord sp, ArtProps props) {
  final vertices = arrayElements(complexProperty(data, sp, 0x0145));
  if (vertices == null || vertices.isEmpty) return null;
  final points = <(int, int)>[];
  for (final v in vertices) {
    if (v.length == 4) {
      final x = LittleEndian.getUShort(v, 0);
      final y = LittleEndian.getUShort(v, 2);
      // 0x8000+ referencia uma fórmula (guia): sem suporte.
      if (x >= 0x8000 || y >= 0x8000) return null;
      points.add((x, y));
    } else if (v.length == 8) {
      points.add((LittleEndian.getInt(v, 0), LittleEndian.getInt(v, 4)));
    } else {
      return null;
    }
  }
  final left = props.intOr(0x0140, 0);
  final top = props.intOr(0x0141, 0);
  final right = props.intOr(0x0142, 21600);
  final bottom = props.intOr(0x0143, 21600);
  final w = math.max(1, right - left);
  final h = math.max(1, bottom - top);
  String pt((int, int) p) => '<a:pt x="${p.$1 - left}" y="${p.$2 - top}"/>';

  final segments = arrayElements(complexProperty(data, sp, 0x0146));
  final path = StringBuffer();
  var fill = true;
  var stroke = true;
  var next = 0;
  var hasPoint = false;
  bool take(int count, void Function(List<(int, int)>) write) {
    if (next + count > points.length) return false;
    write(points.sublist(next, next + count));
    next += count;
    return true;
  }

  if (segments == null || segments.isEmpty) {
    // Sem segmentos: polilinha pelos vértices; shapePath ímpar fecha.
    path.write('<a:moveTo>${pt(points.first)}</a:moveTo>');
    for (final p in points.skip(1)) {
      path.write('<a:lnTo>${pt(p)}</a:lnTo>');
    }
    if (props.intOr(0x0144, 1).isOdd) path.write('<a:close/>');
  } else {
    for (final segment in segments) {
      if (segment.length < 2) return null;
      final info = LittleEndian.getUShort(segment, 0);
      final type = info >> 13;
      final count = info & 0x1FFF;
      switch (type) {
        case 0: // msopathLineTo
          for (var i = 0; i < math.max(1, count); i++) {
            final ok = take(1, (p) {
              path.write(hasPoint
                  ? '<a:lnTo>${pt(p[0])}</a:lnTo>'
                  : '<a:moveTo>${pt(p[0])}</a:moveTo>');
              hasPoint = true;
            });
            if (!ok) return null;
          }
        case 1: // msopathCurveTo
          for (var i = 0; i < math.max(1, count); i++) {
            if (!hasPoint) return null;
            final ok = take(3, (p) => path.write(
                '<a:cubicBezTo>${pt(p[0])}${pt(p[1])}${pt(p[2])}</a:cubicBezTo>'));
            if (!ok) return null;
          }
        case 2: // msopathMoveTo
          final ok = take(1, (p) => path.write('<a:moveTo>${pt(p[0])}</a:moveTo>'));
          if (!ok) return null;
          hasPoint = true;
        case 3: // msopathClose
          path.write('<a:close/>');
        case 4: // msopathEnd
          break;
        case 5: // msopathEscape
          final code = (info >> 8) & 0x1F;
          final used = info & 0xFF;
          if (code == 10) {
            fill = false;
          } else if (code == 11) {
            stroke = false;
          } else if (code != 0 && code != 12 && code != 13 && code != 14 &&
              code != 15 && code != 16 && code != 17 && code != 18 &&
              code != 19 && code != 20) {
            // Arcos e quadrantes elípticos: geometria que não é traduzida.
            return null;
          }
          next += used;
        case 6: // msopathClientEscape
          next += info & 0xFF;
        default:
          return null;
      }
    }
  }
  if (path.isEmpty) return null;
  return '<a:custGeom><a:avLst/><a:gdLst/><a:ahLst/><a:cxnLst/>'
      '<a:rect l="0" t="0" r="r" b="b"/><a:pathLst>'
      '<a:path w="$w" h="$h"${fill ? '' : ' fill="none"'}${stroke ? '' : ' stroke="0"'}>'
      '$path</a:path></a:pathLst></a:custGeom>';
}

/// Preenchimento (`a:noFill`/`a:solidFill`/`a:gradFill`) da forma.
String fillXml(ArtProps props, LostEffect lost, {bool defaultFilled = true}) {
  final filled = props.flag(0x01BF, 0x10, defaultFilled);
  if (!filled) return '<a:noFill/>';
  final color = artColor(props[0x0181]) ?? 'FFFFFF';
  final opacity = props.fixed(0x0182, 1);
  final type = props.intOr(0x0180, 0);
  if (type >= 4 && type <= 8) {
    // Gradientes (shade*): duas paradas entre fillColor e fillBackColor;
    // fillFocus 100 inverte, 50 espelha. fillAngle 0 é vertical e gira no
    // sentido anti-horário; no DrawingML 90° é de cima para baixo e o
    // ângulo cresce no sentido horário. Variantes radiais viram lineares.
    final back = artColor(props[0x0183], fillHex: color) ?? 'FFFFFF';
    final backOpacity = props.fixed(0x0184, 1);
    final focus = props.intOr(0x018C, 0);
    final angle = props.fixed(0x018B, 0);
    final ang = (((90 - angle) % 360 + 360) % 360 * 60000).round();
    final a = _srgb(color, opacity);
    final b = _srgb(back, backOpacity);
    final stops = focus.abs() >= 100
        ? '<a:gs pos="0">$b</a:gs><a:gs pos="100000">$a</a:gs>'
        : focus.abs() == 50
            ? '<a:gs pos="0">$a</a:gs><a:gs pos="50000">$b</a:gs><a:gs pos="100000">$a</a:gs>'
            : '<a:gs pos="0">$a</a:gs><a:gs pos="100000">$b</a:gs>';
    lost('{n} preenchimento(s) em gradiente foram aproximados por um '
        'gradiente linear de duas cores (direção e foco podem diferir).');
    return '<a:gradFill rotWithShape="1"><a:gsLst>$stops</a:gsLst>'
        '<a:lin ang="$ang" scaled="0"/></a:gradFill>';
  }
  if (type >= 1 && type <= 3) {
    lost('{n} preenchimento(s) com padrão, textura ou imagem foram '
        'convertidos na cor sólida principal.');
  }
  return '<a:solidFill>${_srgb(color, opacity)}</a:solidFill>';
}

const _dashes = {
  1: 'sysDash', 2: 'sysDot', 3: 'sysDashDot', 4: 'sysDashDotDot', 5: 'dot',
  6: 'dash', 7: 'lgDash', 8: 'dashDot', 9: 'lgDashDot', 10: 'lgDashDotDot',
};
const _arrowheads = ['none', 'triangle', 'stealth', 'diamond', 'oval', 'arrow'];
const _arrowSizes = ['sm', 'med', 'lg'];

/// Contorno (`a:ln`) da forma.
String lineXml(ArtProps props, LostEffect lost, {bool defaultLine = true}) {
  final lined = props.flag(0x01FF, 0x08, defaultLine);
  if (!lined) return '<a:ln><a:noFill/></a:ln>';
  var width = props.intOr(0x01CB, 9525);
  if (width < 0) width = 9525;
  final color = artColor(props[0x01C0]) ?? '000000';
  final opacity = props.fixed(0x01C1, 1);
  final b = StringBuffer('<a:ln w="$width"');
  switch (props.intOr(0x01D7, 2)) {
    case 0:
      b.write(' cap="rnd"');
    case 1:
      b.write(' cap="sq"');
    default:
      b.write(' cap="flat"');
  }
  final cmpd = switch (props.intOr(0x01CD, 0)) {
    1 => 'dbl',
    2 => 'thickThin',
    3 => 'thinThick',
    4 => 'tri',
    _ => null,
  };
  if (cmpd != null) b.write(' cmpd="$cmpd"');
  b.write('><a:solidFill>${_srgb(color, opacity)}</a:solidFill>');
  if (props.intOr(0x01C4, 0) != 0) {
    lost('{n} linha(s) com padrão, textura ou imagem foram convertidas em '
        'linha sólida.');
  }
  final dash = _dashes[props.intOr(0x01CE, 0)];
  if (dash != null) b.write('<a:prstDash val="$dash"/>');
  b.write(switch (props.intOr(0x01D6, 2)) {
    0 => '<a:bevel/>',
    1 => '<a:miter lim="800000"/>',
    _ => '<a:round/>',
  });
  String end(String tag, int typePid, int widthPid, int lengthPid) {
    final type = props.intOr(typePid, 0);
    if (type <= 0 || type >= _arrowheads.length) return '';
    final w = _arrowSizes[props.intOr(widthPid, 1).clamp(0, 2)];
    final len = _arrowSizes[props.intOr(lengthPid, 1).clamp(0, 2)];
    return '<a:$tag type="${_arrowheads[type]}" w="$w" len="$len"/>';
  }

  b.write(end('headEnd', 0x01D0, 0x01D2, 0x01D3));
  b.write(end('tailEnd', 0x01D1, 0x01D4, 0x01D5));
  b.write('</a:ln>');
  return b.toString();
}

/// Sombra deslocada (`a:effectLst/a:outerShdw`), ou vazio.
String effectsXml(ArtProps props, LostEffect lost) {
  if (props.threeD) {
    lost('{n} forma(s) com efeito 3D foram convertidas como formas planas.');
  }
  if (!props.shadowed) return '';
  final type = props.intOr(0x0200, 0);
  if (type != 0) {
    lost('{n} sombra(s) em perspectiva/dupla foram convertidas em sombra '
        'simples deslocada.');
  }
  final color = artColor(props[0x0201]) ?? '808080';
  final opacity = props.fixed(0x0204, 1);
  final dx = props.intOr(0x0205, 25400);
  final dy = props.intOr(0x0206, 25400);
  final dist = math.sqrt(dx * dx + dy * dy).round();
  var dir = (math.atan2(dy, dx) * 180 / math.pi);
  if (dir < 0) dir += 360;
  return '<a:effectLst><a:outerShdw dist="$dist" dir="${(dir * 60000).round()}" '
      'algn="ctr" rotWithShape="0">${_srgb(color, opacity)}</a:outerShdw></a:effectLst>';
}

/// Atributos de `wps:bodyPr` de uma forma com texto: recuos, ancoragem,
/// direção, quebra e ajuste automático.
String bodyPrXml(ArtProps props, {String extra = '', String inner = ''}) {
  int emu(int pid, int fallback) {
    final v = props[pid];
    return v == null || v < 0 ? fallback : v;
  }

  final anchorText = props.intOr(0x0087, 0);
  final anchor = switch (anchorText) {
    1 || 4 => 'ctr',
    2 || 5 || 7 || 9 => 'b',
    _ => 't',
  };
  final centered = anchorText == 3 || anchorText == 4 || anchorText == 5 ||
      anchorText == 8 || anchorText == 9;
  final vert = switch (props.intOr(0x0088, 0)) {
    1 || 3 || 5 => 'vert',
    2 => 'vert270',
    _ => 'horz',
  };
  final wrap = props.intOr(0x0085, 0) == 2 ? 'none' : 'square';
  final fit = props.flag(0x00BF, 0x02, false) ? '<a:spAutoFit/>' : '<a:noAutofit/>';
  return '<wps:bodyPr rot="0" vert="$vert" wrap="$wrap" '
      'lIns="${emu(0x0081, 91440)}" tIns="${emu(0x0082, 45720)}" '
      'rIns="${emu(0x0083, 91440)}" bIns="${emu(0x0084, 45720)}" '
      'anchor="$anchor" anchorCtr="${centered ? 1 : 0}"$extra>$inner$fit</wps:bodyPr>';
}

/// `a:xfrm` com rotação (60000 avos de grau) e espelhamentos.
String xfrmXml(int cx, int cy, {double rotation = 0, bool flipH = false, bool flipV = false}) {
  final rot = (rotation * 60000).round() % 21600000;
  return '<a:xfrm${rot != 0 ? ' rot="$rot"' : ''}'
      '${flipH ? ' flipH="1"' : ''}${flipV ? ' flipV="1"' : ''}>'
      '<a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>';
}

/// No OfficeArt, uma forma girada entre 45° e 135° (ou 225° e 315°) grava
/// a âncora com largura e altura trocadas em volta do centro; o DrawingML
/// guarda o retângulo sem rotação. Devolve `true` quando é preciso destrocar.
bool anchorIsSwapped(double rotation) =>
    (rotation >= 45 && rotation < 135) || (rotation >= 225 && rotation < 315);
