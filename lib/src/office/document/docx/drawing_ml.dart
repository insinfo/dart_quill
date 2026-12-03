/// DrawingML do lado do LEITOR: tema, cores, estilo de forma e os efeitos de
/// texto do WordArt (`w14:*`).
///
/// Uma autoforma do Word quase nunca diz a cor que mostra: o `wps:spPr` fica
/// vazio e quem pinta é o `wps:style` (`a:fillRef`/`a:lnRef` → `accent1` do
/// TEMA, com `a:shade`). Sem resolver o tema, toda forma importada sairia
/// transparente — que é exatamente o "preservada mas invisível" de antes.
///
/// Tudo aqui devolve valores JÁ RESOLVIDOS (`#RRGGBB` + alpha), para o
/// modelo editável não precisar saber o que é um `schemeClr`; o XML original
/// continua no `word` do nó para o round-trip.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../../ce_xml.dart';

/// Cores e larguras de linha de um `a:theme`.
class DrawingTheme {
  const DrawingTheme(this.colors, {this.lineWidthsEmu = _defaultLineWidths});

  /// `dk1`, `lt1`, `dk2`, `lt2`, `accent1`…`accent6`, `hlink`, `folHlink`
  /// → `RRGGBB` maiúsculo.
  final Map<String, String> colors;

  /// `a:fmtScheme/a:lnStyleLst/a:ln/@w`, na ordem: o `idx` de `a:lnRef`
  /// é 1-based nesta lista.
  final List<int> lineWidthsEmu;

  static const _defaultLineWidths = [12700, 19050, 25400];

  /// O tema "Office" do Word 365 atual (2023+), o que o Word usa quando o
  /// pacote não traz `theme1.xml` — e o de um documento novo do editor.
  static const office = DrawingTheme({
    'dk1': '000000',
    'lt1': 'FFFFFF',
    'dk2': '0E2841',
    'lt2': 'E8E8E8',
    'accent1': '156082',
    'accent2': 'E97132',
    'accent3': '196B24',
    'accent4': '0F9ED5',
    'accent5': 'A02B93',
    'accent6': '4EA72E',
    'hlink': '467886',
    'folHlink': '96607D',
  });

  static DrawingTheme parse(String? xml) {
    if (xml == null || xml.isEmpty) return office;
    try {
      final root = XmlDocument.parse(xml).rootElement;
      XmlElement? scheme;
      for (final element in root.descendants) {
        if (element.localName == 'clrScheme') {
          scheme = element;
          break;
        }
      }
      final colors = Map<String, String>.of(office.colors);
      if (scheme != null) {
        for (final slot in scheme.childElements) {
          for (final value in slot.childElements) {
            final hex = switch (value.localName) {
              'srgbClr' => value.getAttribute('val'),
              'sysClr' =>
                value.getAttribute('lastClr') ?? _systemColor(value),
              _ => null,
            };
            if (hex != null && hex.length == 6) {
              colors[slot.localName] = hex.toUpperCase();
            }
            break;
          }
        }
      }
      final widths = <int>[];
      for (final element in root.descendants) {
        if (element.localName != 'lnStyleLst') continue;
        for (final ln in element.childElements) {
          final w = int.tryParse(ln.getAttribute('w') ?? '');
          if (w != null) widths.add(w);
        }
        break;
      }
      return DrawingTheme(colors,
          lineWidthsEmu: widths.isEmpty ? _defaultLineWidths : widths);
    } catch (_) {
      return office;
    }
  }

  String? schemeColor(String name) {
    final key = switch (name) {
      'tx1' => 'dk1',
      'tx2' => 'dk2',
      'bg1' => 'lt1',
      'bg2' => 'lt2',
      // `w14:schemeClr` usa os nomes do mapa de cores do documento.
      'dark1' => 'dk1',
      'light1' => 'lt1',
      'dark2' => 'dk2',
      'light2' => 'lt2',
      _ => name,
    };
    return colors[key];
  }
}

String? _systemColor(XmlElement element) =>
    switch (element.getAttribute('val') ?? element.getAttribute('w14:val')) {
      'windowText' || 'menuText' || 'btnText' || 'captionText' => '000000',
      'window' || 'menu' || 'btnHighlight' => 'FFFFFF',
      'btnFace' || '3dLight' => 'F0F0F0',
      'btnShadow' || 'grayText' => 'A0A0A0',
      'highlight' => '0078D7',
      _ => null,
    };

/// Uma cor resolvida: `RRGGBB` + opacidade 0..1.
class DrawingColor {
  const DrawingColor(this.hex, [this.alpha = 1]);

  final String hex;
  final double alpha;

  String get css => '#$hex';

  Map<String, Object> toJson() =>
      {'color': css, if (alpha < 1) 'alpha': _round(alpha)};
}

double _round(double value) => (value * 1000).round() / 1000;

/// Atributo de um elemento DrawingML ou `w14`: o mesmo nome com ou sem o
/// prefixo (`val` em `a:srgbClr`, `w14:val` em `w14:srgbClr`).
String? _attr(XmlElement element, String name) =>
    element.getAttribute(name) ??
    element.getAttribute('w14:$name') ??
    element.getAttribute('${element.prefix ?? ''}:$name');

XmlElement? _child(XmlElement? element, String localName) {
  if (element == null) return null;
  for (final child in element.childElements) {
    if (child.localName == localName) return child;
  }
  return null;
}

/// O primeiro elemento-cor (`srgbClr`, `schemeClr`, …) DENTRO de [parent]
/// (um `a:solidFill`, `a:fillRef`, `w14:solidFill`…), resolvido.
///
/// [placeholder] é a cor de `phClr`: dentro do tema, o `phClr` de um estilo
/// de preenchimento é a cor que o `a:fillRef` da forma escolheu.
DrawingColor? resolveDrawingColor(XmlElement? parent, DrawingTheme theme,
    {DrawingColor? placeholder}) {
  if (parent == null) return null;
  for (final color in parent.childElements) {
    final resolved = _resolveColorElement(color, theme, placeholder);
    if (resolved != null) return resolved;
  }
  return null;
}

DrawingColor? _resolveColorElement(
    XmlElement color, DrawingTheme theme, DrawingColor? placeholder) {
  String? hex;
  var alpha = 1.0;
  switch (color.localName) {
    case 'srgbClr':
      hex = _attr(color, 'val');
    case 'schemeClr':
      final name = _attr(color, 'val') ?? '';
      if (name == 'phClr') {
        hex = placeholder?.hex;
        alpha = placeholder?.alpha ?? 1;
      } else {
        hex = theme.schemeColor(name);
      }
    case 'sysClr':
      hex = _attr(color, 'lastClr') ?? _systemColor(color);
    case 'prstClr':
      hex = _presetColors[_attr(color, 'val')];
    case 'scrgbClr':
      int channel(String name) {
        final v = int.tryParse(_attr(color, name) ?? '') ?? 0;
        return (_linearToSrgb(v / 100000) * 255).round().clamp(0, 255);
      }
      hex = [channel('r'), channel('g'), channel('b')]
          .map((v) => v.toRadixString(16).padLeft(2, '0'))
          .join();
    default:
      return null;
  }
  if (hex == null || hex.length != 6) return null;
  var r = int.parse(hex.substring(0, 2), radix: 16) / 255;
  var g = int.parse(hex.substring(2, 4), radix: 16) / 255;
  var b = int.parse(hex.substring(4, 6), radix: 16) / 255;
  for (final transform in color.childElements) {
    final value = int.tryParse(_attr(transform, 'val') ?? '');
    if (value == null) continue;
    final f = value / 100000;
    switch (transform.localName) {
      case 'alpha':
        alpha = f;
      case 'shade':
        // O Office escurece no espaço LINEAR; em sRGB o mesmo `shade`
        // pareceria preto.
        r = _linearToSrgb(_srgbToLinear(r) * f);
        g = _linearToSrgb(_srgbToLinear(g) * f);
        b = _linearToSrgb(_srgbToLinear(b) * f);
      case 'tint':
        r = _linearToSrgb(1 - (1 - _srgbToLinear(r)) * f);
        g = _linearToSrgb(1 - (1 - _srgbToLinear(g)) * f);
        b = _linearToSrgb(1 - (1 - _srgbToLinear(b)) * f);
      case 'lumMod' || 'lumOff':
        final hsl = _toHsl(r, g, b);
        final l = transform.localName == 'lumMod' ? hsl.$3 * f : hsl.$3 + f;
        (r, g, b) = _fromHsl(hsl.$1, hsl.$2, l.clamp(0.0, 1.0));
      case 'satMod':
        final hsl = _toHsl(r, g, b);
        (r, g, b) = _fromHsl(hsl.$1, (hsl.$2 * f).clamp(0.0, 1.0), hsl.$3);
    }
  }
  String two(double v) =>
      (v.clamp(0.0, 1.0) * 255).round().toRadixString(16).padLeft(2, '0');
  return DrawingColor(
      '${two(r)}${two(g)}${two(b)}'.toUpperCase(), alpha.clamp(0.0, 1.0));
}

double _srgbToLinear(double c) =>
    c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _linearToSrgb(double c) => c <= 0.0031308
    ? c * 12.92
    : 1.055 * math.pow(c.clamp(0.0, 1.0), 1 / 2.4).toDouble() - 0.055;

(double, double, double) _toHsl(double r, double g, double b) {
  final max = math.max(r, math.max(g, b));
  final min = math.min(r, math.min(g, b));
  final l = (max + min) / 2;
  if (max == min) return (0, 0, l);
  final d = max - min;
  final s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  double h;
  if (max == r) {
    h = (g - b) / d + (g < b ? 6 : 0);
  } else if (max == g) {
    h = (b - r) / d + 2;
  } else {
    h = (r - g) / d + 4;
  }
  return (h / 6, s, l);
}

(double, double, double) _fromHsl(double h, double s, double l) {
  if (s == 0) return (l, l, l);
  double hue(double p, double q, double t) {
    if (t < 0) t += 1;
    if (t > 1) t -= 1;
    if (t < 1 / 6) return p + (q - p) * 6 * t;
    if (t < 1 / 2) return q;
    if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
    return p;
  }

  final q = l < 0.5 ? l * (1 + s) : l + s - l * s;
  final p = 2 * l - q;
  return (hue(p, q, h + 1 / 3), hue(p, q, h), hue(p, q, h - 1 / 3));
}

const _presetColors = {
  'black': '000000', 'white': 'FFFFFF', 'red': 'FF0000', 'green': '008000',
  'blue': '0000FF', 'yellow': 'FFFF00', 'gray': '808080', 'grey': '808080',
  'darkGray': 'A9A9A9', 'lightGray': 'D3D3D3', 'orange': 'FFA500',
  'purple': '800080', 'navy': '000080', 'teal': '008080', 'silver': 'C0C0C0',
  'maroon': '800000', 'olive': '808000', 'lime': '00FF00', 'aqua': '00FFFF',
  'cyan': '00FFFF', 'magenta': 'FF00FF', 'fuchsia': 'FF00FF',
};

/// O preenchimento de [owner] (`spPr`, `w14:textFill`, `a:rPr`…): a cor, ou
/// `none` explícito. `null` quando [owner] não declara preenchimento — o
/// chamador decide o que herdar.
({DrawingColor? color, bool declared}) drawingFillOf(
    XmlElement? owner, DrawingTheme theme) {
  if (owner == null) return (color: null, declared: false);
  for (final child in owner.childElements) {
    switch (child.localName) {
      case 'noFill':
        return (color: null, declared: true);
      case 'solidFill':
        return (color: resolveDrawingColor(child, theme), declared: true);
      case 'gradFill':
        // Gradiente → a cor do primeiro ponto. Desenhar o degradê exigiria
        // shading no PDF; a cor dominante mantém o objeto legível e na cor
        // certa.
        final stops = _child(child, 'gsLst');
        final first = stops?.childElements.firstOrNull;
        return (color: resolveDrawingColor(first, theme), declared: true);
      case 'pattFill':
        return (
          color: resolveDrawingColor(_child(child, 'fgClr'), theme),
          declared: true
        );
      case 'blipFill':
        return (color: null, declared: true);
    }
  }
  return (color: null, declared: false);
}

/// Aparência resolvida de uma autoforma: preenchimento, contorno e a cor
/// padrão do texto dentro dela.
class DrawingShapeStyle {
  const DrawingShapeStyle({
    this.fill,
    this.line,
    this.lineWidthEmu,
    this.lineDash,
    this.headEnd,
    this.tailEnd,
    this.fontColor,
  });

  final DrawingColor? fill;
  final DrawingColor? line;
  final int? lineWidthEmu;
  final String? lineDash;
  final String? headEnd;
  final String? tailEnd;
  final DrawingColor? fontColor;
}

/// Junta `wps:spPr` (explícito) com `wps:style` (referência ao tema).
DrawingShapeStyle drawingShapeStyleOf(XmlElement wsp, DrawingTheme theme) {
  final spPr = _child(wsp, 'spPr');
  final style = _child(wsp, 'style');

  final fillRef = _child(style, 'fillRef');
  final lnRef = _child(style, 'lnRef');
  final fontRef = _child(style, 'fontRef');

  DrawingColor? fill;
  final ownFill = drawingFillOf(spPr, theme);
  if (ownFill.declared) {
    fill = ownFill.color;
  } else if (fillRef != null &&
      (int.tryParse(fillRef.getAttribute('idx') ?? '') ?? 0) > 0) {
    fill = resolveDrawingColor(fillRef, theme);
  }

  final ln = _child(spPr, 'ln');
  DrawingColor? line;
  int? lineWidth;
  final lnIdx = int.tryParse(lnRef?.getAttribute('idx') ?? '') ?? 0;
  final ownLine = drawingFillOf(ln, theme);
  if (ownLine.declared) {
    line = ownLine.color;
  } else if (lnIdx > 0) {
    line = resolveDrawingColor(lnRef, theme);
  }
  lineWidth = int.tryParse(ln?.getAttribute('w') ?? '');
  if (lineWidth == null && lnIdx > 0) {
    final widths = theme.lineWidthsEmu;
    lineWidth = widths[math.min(lnIdx, widths.length) - 1];
  }
  if (line != null && lineWidth == null) lineWidth = 9525;

  String? end(String name) {
    final type = _child(ln, name)?.getAttribute('type');
    return type == null || type == 'none' ? null : type;
  }

  return DrawingShapeStyle(
    fill: fill,
    line: line,
    lineWidthEmu: line == null ? null : lineWidth,
    lineDash: _child(ln, 'prstDash')?.getAttribute('val'),
    headEnd: end('headEnd'),
    tailEnd: end('tailEnd'),
    fontColor: resolveDrawingColor(fontRef, theme),
  );
}

/// Os efeitos de texto `w14` de um `w:rPr`, como XML verbatim (para o
/// round-trip) — `null` quando o run não tem nenhum.
///
/// Cada elemento sai com a própria declaração `xmlns:w14`: o run pode ir
/// parar numa parte cujo invólucro não declara o prefixo (uma caixa nova,
/// um cabeçalho gerado), e um prefixo não declarado faz o Word recusar o
/// arquivo inteiro.
String? textEffectsXmlOf(XmlElement? rPr) {
  if (rPr == null) return null;
  final out = StringBuffer();
  for (final child in rPr.childElements) {
    if (child.prefix != 'w14' || !_textEffectNames.contains(child.localName)) {
      continue;
    }
    final copy = XmlDocument.parse(child.toXmlString()).rootElement;
    if (copy.getAttribute('xmlns:w14') == null) {
      copy.setAttribute('xmlns:w14', w14Namespace);
    }
    out.write(copy.toXmlString());
  }
  return out.isEmpty ? null : out.toString();
}

const String w14Namespace =
    'http://schemas.microsoft.com/office/word/2010/wordml';

const _textEffectNames = {
  'glow',
  'shadow',
  'reflection',
  'textOutline',
  'textFill',
  'scene3d',
  'props3d',
};

/// Os efeitos `w14` já RESOLVIDOS para o desenho: o que o compositor e os
/// renderers precisam, sem saber DrawingML.
///
/// Chaves (todas opcionais): `fill` (`#RRGGBB`, ou `none` quando o
/// preenchimento é vazado), `fillAlpha`, `outline`, `outlineWidthPt`,
/// `shadow`, `shadowAlpha`, `shadowDxPt`, `shadowDyPt`, `shadowBlurPt`,
/// `glow`, `glowAlpha`, `glowRadiusPt`, `reflection` (bool).
Map<String, Object>? resolveTextEffects(String? xml, DrawingTheme theme) {
  if (xml == null || xml.isEmpty) return null;
  final XmlElement root;
  try {
    root = XmlDocument.parse(
            '<r xmlns:w14="$w14Namespace">$xml</r>')
        .rootElement;
  } catch (_) {
    return null;
  }
  final out = <String, Object>{};
  double emuPt(String? raw) => (int.tryParse(raw ?? '') ?? 0) / 12700;
  for (final effect in root.childElements) {
    switch (effect.localName) {
      case 'textFill':
        final fill = drawingFillOf(effect, theme);
        if (fill.declared) {
          if (fill.color == null) {
            out['fill'] = 'none';
          } else {
            out['fill'] = fill.color!.css;
            if (fill.color!.alpha < 1) out['fillAlpha'] = _round(fill.color!.alpha);
          }
        }
      case 'textOutline':
        final fill = drawingFillOf(effect, theme);
        if (fill.color != null) {
          out['outline'] = fill.color!.css;
          final width = emuPt(_attr(effect, 'w'));
          out['outlineWidthPt'] = _round(width > 0 ? width : 0.75);
        }
      case 'shadow':
        final color = resolveDrawingColor(effect, theme) ??
            const DrawingColor('000000', .6);
        final dist = emuPt(_attr(effect, 'dist'));
        final dir = (int.tryParse(_attr(effect, 'dir') ?? '') ?? 0) / 60000;
        out['shadow'] = color.css;
        out['shadowAlpha'] = _round(color.alpha);
        out['shadowDxPt'] = _round(dist * math.cos(dir * math.pi / 180));
        out['shadowDyPt'] = _round(dist * math.sin(dir * math.pi / 180));
        out['shadowBlurPt'] = _round(emuPt(_attr(effect, 'blurRad')));
      case 'glow':
        final color = resolveDrawingColor(effect, theme);
        if (color != null) {
          out['glow'] = color.css;
          out['glowAlpha'] = _round(color.alpha);
          out['glowRadiusPt'] = _round(emuPt(_attr(effect, 'rad')));
        }
      case 'reflection':
        out['reflection'] = true;
    }
  }
  return out.isEmpty ? null : out;
}

/// `a:custGeom` → caminhos normalizados, em JSON compacto:
/// `[{"w":W,"h":H,"fill":bool,"stroke":bool,"d":"M x y L x y C … Z"}]`,
/// com coordenadas no espaço `w`×`h` do próprio `a:path` (o renderer escala
/// para a caixa da forma).
///
/// `a:arcTo` vira curvas de Bézier aqui mesmo, porque é o único comando que
/// depende do ponto CORRENTE — e os renderers não deveriam ter de saber
/// disso.
String? customGeometryJson(XmlElement? custGeom) {
  if (custGeom == null) return null;
  final pathList = _child(custGeom, 'pathLst');
  if (pathList == null) return null;
  final paths = <Map<String, Object>>[];
  String n(double v) {
    final r = (v * 100).round() / 100;
    return r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';
  }

  for (final path in pathList.childElements) {
    if (path.localName != 'path') continue;
    final w = double.tryParse(path.getAttribute('w') ?? '') ?? 0;
    final h = double.tryParse(path.getAttribute('h') ?? '') ?? 0;
    final d = StringBuffer();
    var cx = 0.0, cy = 0.0;
    var startX = 0.0, startY = 0.0;
    List<(double, double)> points(XmlElement command) => [
          for (final pt in command.childElements)
            if (pt.localName == 'pt')
              (
                double.tryParse(pt.getAttribute('x') ?? '') ?? 0,
                double.tryParse(pt.getAttribute('y') ?? '') ?? 0,
              ),
        ];
    for (final command in path.childElements) {
      final pts = points(command);
      switch (command.localName) {
        case 'moveTo' when pts.isNotEmpty:
          (cx, cy) = pts.first;
          (startX, startY) = (cx, cy);
          d.write('M ${n(cx)} ${n(cy)} ');
        case 'lnTo' when pts.isNotEmpty:
          (cx, cy) = pts.first;
          d.write('L ${n(cx)} ${n(cy)} ');
        case 'cubicBezTo' when pts.length >= 3:
          d.write('C ${n(pts[0].$1)} ${n(pts[0].$2)} ${n(pts[1].$1)} '
              '${n(pts[1].$2)} ${n(pts[2].$1)} ${n(pts[2].$2)} ');
          (cx, cy) = pts[2];
        case 'quadBezTo' when pts.length >= 2:
          // Quadrática → cúbica (os renderers só falam cúbica).
          final c1x = cx + 2 / 3 * (pts[0].$1 - cx);
          final c1y = cy + 2 / 3 * (pts[0].$2 - cy);
          final c2x = pts[1].$1 + 2 / 3 * (pts[0].$1 - pts[1].$1);
          final c2y = pts[1].$2 + 2 / 3 * (pts[0].$2 - pts[1].$2);
          d.write('C ${n(c1x)} ${n(c1y)} ${n(c2x)} ${n(c2y)} '
              '${n(pts[1].$1)} ${n(pts[1].$2)} ');
          (cx, cy) = pts[1];
        case 'arcTo':
          final wr = double.tryParse(command.getAttribute('wR') ?? '') ?? 0;
          final hr = double.tryParse(command.getAttribute('hR') ?? '') ?? 0;
          final st =
              (double.tryParse(command.getAttribute('stAng') ?? '') ?? 0) /
                  60000;
          final sw =
              (double.tryParse(command.getAttribute('swAng') ?? '') ?? 0) /
                  60000;
          final arc = drawingArcToCubics(cx, cy, wr, hr, st, sw);
          for (final c in arc.curves) {
            d.write('C ${n(c[0])} ${n(c[1])} ${n(c[2])} ${n(c[3])} '
                '${n(c[4])} ${n(c[5])} ');
          }
          (cx, cy) = arc.end;
        case 'close':
          d.write('Z ');
          (cx, cy) = (startX, startY);
      }
    }
    if (d.isEmpty) continue;
    paths.add({
      'w': w,
      'h': h,
      'fill': path.getAttribute('fill') != 'none',
      'stroke': path.getAttribute('stroke') != '0' &&
          path.getAttribute('stroke') != 'false',
      'd': d.toString().trim(),
    });
  }
  return paths.isEmpty ? null : jsonEncode(paths);
}

/// `a:arcTo` a partir do ponto corrente: a elipse de raios [wr]×[hr] em
/// que o ponto corrente está no ângulo [startDeg], varrendo [sweepDeg]
/// (graus, sentido horário em coordenadas de tela). Devolve as cúbicas
/// (`[c1x,c1y,c2x,c2y,x,y]`) e o ponto final.
({List<List<double>> curves, (double, double) end}) drawingArcToCubics(
    double x, double y, double wr, double hr, double startDeg,
    double sweepDeg) {
  if (wr <= 0 || hr <= 0 || sweepDeg == 0) {
    return (curves: const [], end: (x, y));
  }
  // Ângulo da ELIPSE (o `stAng` do DrawingML é o ângulo visual).
  double param(double deg) {
    final a = deg * math.pi / 180;
    return math.atan2(wr * math.sin(a), hr * math.cos(a));
  }

  final t0 = param(startDeg);
  final t1 = param(startDeg + sweepDeg);
  var sweep = t1 - t0;
  // Mantém o sentido e a volta inteira do `swAng` original.
  final turns = (sweepDeg / 360).truncate();
  if (sweepDeg > 0 && sweep <= 0) sweep += 2 * math.pi;
  if (sweepDeg < 0 && sweep >= 0) sweep -= 2 * math.pi;
  sweep += turns * 2 * math.pi;
  final cx = x - wr * math.cos(t0);
  final cy = y - hr * math.sin(t0);
  final segments = math.max(1, (sweep.abs() / (math.pi / 2)).ceil());
  final step = sweep / segments;
  final k = 4 / 3 * math.tan(step / 4);
  final curves = <List<double>>[];
  var a = t0;
  for (var i = 0; i < segments; i++) {
    final b = a + step;
    final p0x = cx + wr * math.cos(a), p0y = cy + hr * math.sin(a);
    final p3x = cx + wr * math.cos(b), p3y = cy + hr * math.sin(b);
    curves.add([
      p0x - k * wr * math.sin(a),
      p0y + k * hr * math.cos(a),
      p3x + k * wr * math.sin(b),
      p3y - k * hr * math.cos(b),
      p3x,
      p3y,
    ]);
    a = b;
  }
  final last = curves.last;
  return (curves: curves, end: (last[4], last[5]));
}
