/// Geometria das autoformas (DrawingML `a:prstGeom` / `a:custGeom`) como
/// caminhos vetoriais — a ÚNICA fonte que o DOM (SVG) e o PDF (operadores de
/// caminho) usam para desenhar uma forma. Uma seta que aponta para a direita
/// na tela aponta para a direita no PDF assinado porque os dois leem esta
/// mesma lista de comandos.
///
/// As formas usam os ajustes PADRÃO (`a:avLst` vazio) da especificação
/// `presetShapeDefinitions.xml`: é o que o Word grava quando a forma vem da
/// galeria e ninguém arrastou as alças amarelas. Ajustes personalizados
/// continuam no XML preservado e voltam intactos ao arquivo; só o DESENHO
/// usa os padrões.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../../office/document/docx/drawing_ml.dart' show drawingArcToCubics;

/// Um comando de caminho, em coordenadas locais da forma (origem no canto
/// superior esquerdo, y para baixo, mesma unidade de `w`/`h`).
sealed class ShapeCommand {
  const ShapeCommand();
}

final class ShapeMoveTo extends ShapeCommand {
  const ShapeMoveTo(this.x, this.y);
  final double x, y;
}

final class ShapeLineTo extends ShapeCommand {
  const ShapeLineTo(this.x, this.y);
  final double x, y;
}

final class ShapeCubicTo extends ShapeCommand {
  const ShapeCubicTo(this.x1, this.y1, this.x2, this.y2, this.x, this.y);
  final double x1, y1, x2, y2, x, y;
}

final class ShapeClose extends ShapeCommand {
  const ShapeClose();
}

/// Um subcaminho com o que pintar nele.
class ShapePath {
  const ShapePath(this.commands,
      {this.fill = true, this.stroke = true, this.shade = 1});

  final List<ShapeCommand> commands;
  final bool fill;
  final bool stroke;

  /// Multiplicador de luminosidade do preenchimento (`darken`/`lighten`
  /// do DrawingML): a face de cima do cubo é mais clara, a lateral mais
  /// escura. 1 = a cor da forma.
  final double shade;

  /// `d` de um `<path>` SVG.
  String get svg {
    String n(double v) {
      final r = (v * 100).round() / 100;
      return r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';
    }

    final out = StringBuffer();
    for (final c in commands) {
      switch (c) {
        case ShapeMoveTo(:final x, :final y):
          out.write('M${n(x)} ${n(y)}');
        case ShapeLineTo(:final x, :final y):
          out.write('L${n(x)} ${n(y)}');
        case ShapeCubicTo(:final x1, :final y1, :final x2, :final y2,
            :final x, :final y):
          out.write('C${n(x1)} ${n(y1)} ${n(x2)} ${n(y2)} ${n(x)} ${n(y)}');
        case ShapeClose():
          out.write('Z');
      }
    }
    return out.toString();
  }
}

/// Clareia/escurece `#RRGGBB` por [factor] (1 = igual).
String officeShadeColor(String css, double factor) {
  if (factor == 1 || !css.startsWith('#') || css.length != 7) return css;
  final rgb = [
    for (var i = 1; i < 7; i += 2) int.parse(css.substring(i, i + 2), radix: 16)
  ];
  final out = [
    for (final c in rgb)
      (factor < 1 ? c * factor : c + (255 - c) * (factor - 1))
          .round()
          .clamp(0, 255)
  ];
  return '#${out.map((c) => c.toRadixString(16).padLeft(2, '0')).join()}';
}

class _Builder {
  _Builder(this.w, this.h);

  final double w, h;
  final paths = <ShapePath>[];
  var _cmds = <ShapeCommand>[];
  double _x = 0, _y = 0, _sx = 0, _sy = 0;

  double get ss => math.min(w, h);
  double get hc => w / 2;
  double get vc => h / 2;

  void m(double x, double y) {
    _cmds.add(ShapeMoveTo(x, y));
    _x = _sx = x;
    _y = _sy = y;
  }

  void l(double x, double y) {
    _cmds.add(ShapeLineTo(x, y));
    _x = x;
    _y = y;
  }

  void c(double x1, double y1, double x2, double y2, double x, double y) {
    _cmds.add(ShapeCubicTo(x1, y1, x2, y2, x, y));
    _x = x;
    _y = y;
  }

  /// `a:arcTo`: elipse [wr]×[hr], do ângulo [st] varrendo [sw] (graus).
  void arc(double wr, double hr, double st, double sw) {
    final arc = drawingArcToCubics(_x, _y, wr, hr, st, sw);
    for (final k in arc.curves) {
      _cmds.add(ShapeCubicTo(k[0], k[1], k[2], k[3], k[4], k[5]));
    }
    _x = arc.end.$1;
    _y = arc.end.$2;
  }

  void z() {
    _cmds.add(const ShapeClose());
    _x = _sx;
    _y = _sy;
  }

  void end({bool fill = true, bool stroke = true, double shade = 1}) {
    if (_cmds.isEmpty) return;
    paths.add(ShapePath(_cmds, fill: fill, stroke: stroke, shade: shade));
    _cmds = <ShapeCommand>[];
  }

  void poly(List<(double, double)> points, {bool close = true}) {
    if (points.isEmpty) return;
    m(points.first.$1, points.first.$2);
    for (final p in points.skip(1)) {
      l(p.$1, p.$2);
    }
    if (close) z();
  }

  /// Elipse inteira centrada em ([cx],[cy]).
  void ellipse(double cx, double cy, double rx, double ry) {
    m(cx + rx, cy);
    arc(rx, ry, 0, 360);
    z();
  }

  /// Pontos relativos (0..1) → caixa.
  void rel(List<(double, double)> points, {bool close = true}) =>
      poly([for (final p in points) (p.$1 * w, p.$2 * h)], close: close);

  /// Polígono regular de [n] lados (com [inner] > 0, estrela de [n]
  /// pontas), esticado para tocar as quatro bordas da caixa — é assim que o
  /// Word desenha pentágono, heptágono e estrelas (os `hf`/`vf` da spec).
  void regular(int n, {double inner = 0, double startDeg = -90}) {
    final raw = <(double, double)>[];
    final count = inner > 0 ? n * 2 : n;
    for (var i = 0; i < count; i++) {
      final r = inner > 0 && i.isOdd ? inner : 1.0;
      final a = (startDeg + i * 360 / count) * math.pi / 180;
      raw.add((r * math.cos(a), r * math.sin(a)));
    }
    final outer = inner > 0
        ? [for (var i = 0; i < raw.length; i += 2) raw[i]]
        : raw;
    final minX = outer.map((p) => p.$1).reduce(math.min);
    final maxX = outer.map((p) => p.$1).reduce(math.max);
    final minY = outer.map((p) => p.$2).reduce(math.min);
    final maxY = outer.map((p) => p.$2).reduce(math.max);
    poly([
      for (final p in raw)
        ((p.$1 - minX) / (maxX - minX) * w, (p.$2 - minY) / (maxY - minY) * h)
    ]);
  }

  void roundRect(double x, double y, double rw, double rh, double r) {
    r = math.min(r, math.min(rw, rh) / 2);
    m(x + r, y);
    l(x + rw - r, y);
    arc(r, r, 270, 90);
    l(x + rw, y + rh - r);
    arc(r, r, 0, 90);
    l(x + r, y + rh);
    arc(r, r, 90, 90);
    l(x, y + r);
    arc(r, r, 180, 90);
    z();
  }
}

/// Os caminhos de uma forma de [w]×[h].
///
/// [customJson] (o `shapePath` do nó) vence [preset]. Preset desconhecido
/// cai no retângulo — a forma continua visível, selecionável e no lugar
/// certo, só sem o contorno exato.
List<ShapePath> officeShapePaths({
  String? preset,
  String? customJson,
  required double w,
  required double h,
  bool flipH = false,
  bool flipV = false,
}) {
  final paths = customJson != null
      ? _customPaths(customJson, w, h)
      : _presetPaths(preset ?? 'rect', w, h);
  if (!flipH && !flipV) return paths;
  double fx(double x) => flipH ? w - x : x;
  double fy(double y) => flipV ? h - y : y;
  return [
    for (final p in paths)
      ShapePath([
        for (final c in p.commands)
          switch (c) {
            ShapeMoveTo(:final x, :final y) => ShapeMoveTo(fx(x), fy(y)),
            ShapeLineTo(:final x, :final y) => ShapeLineTo(fx(x), fy(y)),
            ShapeCubicTo(:final x1, :final y1, :final x2, :final y2,
                    :final x, :final y) =>
              ShapeCubicTo(fx(x1), fy(y1), fx(x2), fy(y2), fx(x), fy(y)),
            ShapeClose() => c,
          }
      ], fill: p.fill, stroke: p.stroke, shade: p.shade),
  ];
}

List<ShapePath> _customPaths(String json, double w, double h) {
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } catch (_) {
    return _presetPaths('rect', w, h);
  }
  if (decoded is! List) return _presetPaths('rect', w, h);
  final out = <ShapePath>[];
  for (final raw in decoded) {
    if (raw is! Map) continue;
    final pw = (raw['w'] as num?)?.toDouble() ?? 0;
    final ph = (raw['h'] as num?)?.toDouble() ?? 0;
    final sx = pw > 0 ? w / pw : 1.0;
    final sy = ph > 0 ? h / ph : 1.0;
    final tokens = '${raw['d'] ?? ''}'.split(RegExp(r'\s+'));
    final cmds = <ShapeCommand>[];
    var i = 0;
    double next() =>
        i < tokens.length ? double.tryParse(tokens[i++]) ?? 0 : 0;
    while (i < tokens.length) {
      switch (tokens[i++]) {
        case 'M':
          cmds.add(ShapeMoveTo(next() * sx, next() * sy));
        case 'L':
          cmds.add(ShapeLineTo(next() * sx, next() * sy));
        case 'C':
          cmds.add(ShapeCubicTo(next() * sx, next() * sy, next() * sx,
              next() * sy, next() * sx, next() * sy));
        case 'Z':
          cmds.add(const ShapeClose());
      }
    }
    if (cmds.isEmpty) continue;
    out.add(ShapePath(cmds,
        fill: raw['fill'] != false, stroke: raw['stroke'] != false));
  }
  return out.isEmpty ? _presetPaths('rect', w, h) : out;
}

List<ShapePath> _presetPaths(String preset, double w, double h) {
  final b = _Builder(w, h);
  final ss = b.ss, hc = b.hc, vc = b.vc;
  switch (preset) {
    // ---- Linhas e conectores ----
    case 'line' || 'straightConnector1':
      b.m(0, 0);
      b.l(w, h);
      b.end(fill: false);
    case 'bentConnector2':
      b.poly([(0, 0), (w, 0), (w, h)], close: false);
      b.end(fill: false);
    case 'bentConnector3' || 'bentConnector4' || 'bentConnector5':
      b.poly([(0, 0), (hc, 0), (hc, h), (w, h)], close: false);
      b.end(fill: false);
    case 'curvedConnector2':
      b.m(0, 0);
      b.c(w / 2, 0, w, h / 2, w, h);
      b.end(fill: false);
    case 'curvedConnector3' || 'curvedConnector4' || 'curvedConnector5':
      b.m(0, 0);
      b.c(w / 4, 0, hc, h / 4, hc, vc);
      b.c(hc, h * 3 / 4, w * 3 / 4, h, w, h);
      b.end(fill: false);
    case 'arc':
      b.m(hc, 0);
      b.arc(hc, vc, 270, 90);
      b.end(fill: false);

    // ---- Retângulos ----
    case 'roundRect' || 'flowChartAlternateProcess':
      b.roundRect(0, 0, w, h, ss * .16667);
      b.end();
    case 'snip1Rect':
      final d = ss * .16667;
      b.poly([(0, 0), (w - d, 0), (w, d), (w, h), (0, h)]);
      b.end();
    case 'snip2SameRect':
      final d = ss * .16667;
      b.poly([(d, 0), (w - d, 0), (w, d), (w, h), (0, h), (0, d)]);
      b.end();
    case 'snip2DiagRect':
      final d = ss * .16667;
      b.poly([(0, 0), (w - d, 0), (w, d), (w, h), (d, h), (0, h - d)]);
      b.end();
    case 'snipRoundRect':
      final d = ss * .16667;
      b.m(d, 0);
      b.l(w - d, 0);
      b.l(w, d);
      b.l(w, h);
      b.l(0, h);
      b.l(0, d);
      b.arc(d, d, 180, 90);
      b.z();
      b.end();
    case 'round1Rect':
      final d = ss * .16667;
      b.m(0, 0);
      b.l(w - d, 0);
      b.arc(d, d, 270, 90);
      b.l(w, h);
      b.l(0, h);
      b.z();
      b.end();
    case 'round2SameRect':
      final d = ss * .16667;
      b.m(d, 0);
      b.l(w - d, 0);
      b.arc(d, d, 270, 90);
      b.l(w, h);
      b.l(0, h);
      b.l(0, d);
      b.arc(d, d, 180, 90);
      b.z();
      b.end();
    case 'round2DiagRect':
      final d = ss * .16667;
      b.m(d, 0);
      b.l(w, 0);
      b.l(w, h - d);
      b.arc(d, d, 0, 90);
      b.l(0, h);
      b.l(0, d);
      b.arc(d, d, 180, 90);
      b.z();
      b.end();

    // ---- Formas básicas ----
    case 'ellipse' || 'flowChartConnector':
      b.ellipse(hc, vc, hc, vc);
      b.end();
    case 'triangle' || 'flowChartExtract':
      b.poly([(hc, 0), (w, h), (0, h)]);
      b.end();
    case 'flowChartMerge':
      b.poly([(0, 0), (w, 0), (hc, h)]);
      b.end();
    case 'rtTriangle':
      b.poly([(0, 0), (w, h), (0, h)]);
      b.end();
    case 'parallelogram':
      final x = ss * .25;
      b.poly([(x, 0), (w, 0), (w - x, h), (0, h)]);
      b.end();
    case 'flowChartInputOutput':
      b.poly([(w / 5, 0), (w, 0), (w * 4 / 5, h), (0, h)]);
      b.end();
    case 'trapezoid':
      final x = ss * .25;
      b.poly([(0, h), (x, 0), (w - x, 0), (w, h)]);
      b.end();
    case 'flowChartManualOperation':
      b.poly([(0, 0), (w, 0), (w * 4 / 5, h), (w / 5, h)]);
      b.end();
    case 'diamond' || 'flowChartDecision':
      b.poly([(hc, 0), (w, vc), (hc, h), (0, vc)]);
      b.end();
    case 'pentagon':
      b.regular(5);
      b.end();
    case 'hexagon':
      final x = ss * .25;
      b.poly([(0, vc), (x, 0), (w - x, 0), (w, vc), (w - x, h), (x, h)]);
      b.end();
    case 'flowChartPreparation':
      b.poly([(0, vc), (w / 5, 0), (w * 4 / 5, 0), (w, vc),
        (w * 4 / 5, h), (w / 5, h)]);
      b.end();
    case 'heptagon':
      b.regular(7);
      b.end();
    case 'octagon':
      final x = ss * .29289;
      b.poly([(x, 0), (w - x, 0), (w, x), (w, h - x), (w - x, h), (x, h),
        (0, h - x), (0, x)]);
      b.end();
    case 'decagon':
      b.regular(10, startDeg: 0);
      b.end();
    case 'dodecagon':
      b.regular(12, startDeg: -75);
      b.end();
    case 'pie':
      b.m(hc, vc);
      b.l(w, vc);
      b.arc(hc, vc, 0, 270);
      b.z();
      b.end();
    case 'chord':
      final a0 = 45 * math.pi / 180;
      b.m(hc + hc * math.cos(a0), vc + vc * math.sin(a0));
      b.arc(hc, vc, 45, 225);
      b.z();
      b.end();
    case 'teardrop':
      b.m(0, vc);
      b.arc(hc, vc, 180, 90);
      b.l(w, 0);
      b.l(w, vc);
      b.arc(hc, vc, 0, 180);
      b.z();
      b.end();
    case 'frame':
      final t = ss * .125;
      b.poly([(0, 0), (w, 0), (w, h), (0, h)]);
      b.poly([(t, t), (t, h - t), (w - t, h - t), (w - t, t)]);
      b.end();
    case 'halfFrame':
      final t = ss / 3 * .333;
      b.poly([(0, 0), (w, 0), (w - t * w / h, t), (t, t), (t, h - t * h / w),
        (0, h)]);
      b.end();
    case 'corner':
      final t = ss * .5;
      b.poly([(0, 0), (t, 0), (t, h - t), (w, h - t), (w, h), (0, h)]);
      b.end();
    case 'diagStripe':
      final x = w * .5, y = h * .5;
      b.poly([(0, y), (x, 0), (w, 0), (0, h)]);
      b.end();
    case 'plus' || 'cross':
      final t = ss * .25;
      b.poly([(t, 0), (w - t, 0), (w - t, t), (w, t), (w, h - t),
        (w - t, h - t), (w - t, h), (t, h), (t, h - t), (0, h - t), (0, t),
        (t, t)]);
      b.end();
    case 'plaque':
      final d = ss * .16667;
      b.m(d, 0);
      b.l(w - d, 0);
      b.arc(d, d, 180, -90);
      b.l(w, h - d);
      b.arc(d, d, 270, -90);
      b.l(d, h);
      b.arc(d, d, 0, -90);
      b.l(0, d);
      b.arc(d, d, 90, -90);
      b.z();
      b.end();
    case 'can' || 'flowChartMagneticDisk':
      final ry = preset == 'can' ? ss * .25 / 2 : h / 6;
      b.m(0, ry);
      b.arc(hc, ry, 180, -180);
      b.l(w, h - ry);
      b.arc(hc, ry, 0, 180);
      b.z();
      b.end();
      b.ellipse(hc, ry, hc, ry);
      b.end(shade: 1.3);
    case 'cube':
      final d = ss * .25;
      b.poly([(0, d), (w - d, d), (w - d, h), (0, h)]);
      b.end();
      b.poly([(0, d), (d, 0), (w, 0), (w - d, d)]);
      b.end(shade: 1.3);
      b.poly([(w - d, d), (w, 0), (w, h - d), (w - d, h)]);
      b.end(shade: .7);
    case 'bevel':
      final d = ss * .125;
      b.poly([(d, d), (w - d, d), (w - d, h - d), (d, h - d)]);
      b.end();
      b.poly([(0, 0), (w, 0), (w - d, d), (d, d)]);
      b.end(shade: 1.3);
      b.poly([(w, 0), (w, h), (w - d, h - d), (w - d, d)]);
      b.end(shade: .7);
      b.poly([(0, h), (d, h - d), (w - d, h - d), (w, h)]);
      b.end(shade: .6);
      b.poly([(0, 0), (d, d), (d, h - d), (0, h)]);
      b.end(shade: 1.15);
    case 'donut':
      final t = ss * .25;
      b.ellipse(hc, vc, hc, vc);
      b.m(hc + hc - t, vc);
      b.arc(hc - t, vc - t, 0, -360);
      b.z();
      b.end();
    case 'noSmoking':
      final t = ss * .1875;
      b.ellipse(hc, vc, hc, vc);
      final ri = hc - t, rj = vc - t;
      // As duas metades do anel interno, cortadas pela faixa diagonal.
      final g = t / 2;
      for (final side in [1, -1]) {
        final a0 = side == 1 ? -45 + 180 : -45;
        final p0 = a0 * math.pi / 180;
        b.m(hc + ri * math.cos(p0) + side * g * .7,
            vc + rj * math.sin(p0) + side * g * .7);
        b.arc(ri, rj, a0.toDouble(), -180 + 2 * g / ss * 57);
        b.z();
      }
      b.end();
    case 'blockArc':
      final t = ss * .25;
      b.m(0, vc);
      b.arc(hc, vc, 180, 180);
      b.l(w - t, vc);
      b.arc(hc - t, vc - t, 0, -180);
      b.z();
      b.end();
    case 'foldedCorner':
      final d = ss * .16667;
      b.poly([(0, 0), (w, 0), (w, h - d), (w - d, h), (0, h)]);
      b.end();
      b.poly([(w - d, h), (w - d + d / 5, h - d + d / 5), (w, h - d)]);
      b.end(shade: .8);
    case 'smileyFace':
      b.ellipse(hc, vc, hc, vc);
      b.end();
      final ex = w * .1, ey = h * .1;
      b.ellipse(w * .34, h * .37, ex / 2, ey / 2);
      b.ellipse(w * .66, h * .37, ex / 2, ey / 2);
      b.end(shade: .8);
      b.m(w * .23, h * .72);
      b.c(w * .4, h * .86, w * .6, h * .86, w * .77, h * .72);
      b.end(fill: false);
    case 'heart':
      final dx1 = w * 49 / 48, dx2 = w * 10 / 48, y1 = -h / 3;
      b.m(hc, h / 4);
      b.c(hc + dx2, y1, hc + dx1, h / 4, hc, h);
      b.c(hc - dx1, h / 4, hc - dx2, y1, hc, h / 4);
      b.z();
      b.end();
    case 'lightningBolt':
      b.rel([
        (.39, 0), (.58, .3), (.5, .33), (.76, .58), (.68, .61), (1, 1),
        (.42, .68), (.52, .65), (.22, .45), (.32, .41), (0, .2),
      ]);
      b.end();
    case 'sun':
      final r = ss * .25;
      b.ellipse(hc, vc, r * w / ss, r * h / ss);
      for (var i = 0; i < 8; i++) {
        final a = i * math.pi / 4;
        final da = math.pi / 16;
        (double, double) at(double radius, double angle) =>
            (hc + radius * hc * math.cos(angle), vc + radius * vc * math.sin(angle));
        b.poly([at(1, a), at(.62, a - da), at(.62, a + da)]);
      }
      b.end();
    case 'moon':
      b.m(w, 0);
      b.arc(w, vc, 270, -180);
      b.c(w * .25, h * .85, w * .25, h * .15, w, 0);
      b.z();
      b.end();
    case 'cloud' || 'cloudCallout':
      _cloud(b, 0, 0, w, preset == 'cloud' ? h : h * .82);
      b.end();
      if (preset == 'cloudCallout') {
        b.ellipse(w * .25, h * .9, ss * .045, ss * .045);
        b.ellipse(w * .15, h * .97, ss * .025, ss * .025);
        b.end();
      }
    case 'bracketPair':
      final d = ss * .16667;
      b.m(d, h);
      b.arc(d, d, 90, 90);
      b.l(0, d);
      b.arc(d, d, 180, 90);
      b.m(w - d, 0);
      b.arc(d, d, 270, 90);
      b.l(w, h - d);
      b.arc(d, d, 0, 90);
      b.end(fill: false);
    case 'bracePair':
      final d = ss * .083;
      b.m(d * 2, h);
      b.arc(d, d, 90, 90);
      b.l(d, vc + d);
      b.arc(d, d, 0, -90);
      b.arc(d, d, 90, -90);
      b.l(d, d);
      b.arc(d, d, 180, 90);
      b.m(w - d * 2, 0);
      b.arc(d, d, 270, 90);
      b.l(w - d, vc - d);
      b.arc(d, d, 180, -90);
      b.arc(d, d, 270, -90);
      b.l(w - d, h - d);
      b.arc(d, d, 0, 90);
      b.end(fill: false);
    case 'leftBracket':
      final d = math.min(w, h * .08333);
      b.m(w, h);
      b.arc(w, d, 90, 90);
      b.l(0, d);
      b.arc(w, d, 180, 90);
      b.end(fill: false);
    case 'rightBracket':
      final d = math.min(w, h * .08333);
      b.m(0, 0);
      b.arc(w, d, 270, 90);
      b.l(w, h - d);
      b.arc(w, d, 0, 90);
      b.end(fill: false);
    case 'leftBrace':
      final d = h * .08333, hw = w / 2;
      b.m(w, h);
      b.arc(hw, d, 90, 90);
      b.l(hw, vc + d);
      b.arc(hw, d, 0, -90);
      b.arc(hw, d, 90, -90);
      b.l(hw, d);
      b.arc(hw, d, 180, 90);
      b.end(fill: false);
    case 'rightBrace':
      final d = h * .08333, hw = w / 2;
      b.m(0, 0);
      b.arc(hw, d, 270, 90);
      b.l(hw, vc - d);
      b.arc(hw, d, 180, -90);
      b.arc(hw, d, 270, -90);
      b.l(hw, h - d);
      b.arc(hw, d, 0, 90);
      b.end(fill: false);

    // ---- Setas largas ----
    case 'rightArrow' || 'leftArrow' || 'upArrow' || 'downArrow':
      final vertical = preset == 'upArrow' || preset == 'downArrow';
      final len = vertical ? h : w, thick = vertical ? w : h;
      final head = math.min(ss * .5, len);
      final shaft = thick * .25;
      var pts = [
        (0.0, thick / 2 - shaft), (len - head, thick / 2 - shaft),
        (len - head, 0.0), (len, thick / 2), (len - head, thick),
        (len - head, thick / 2 + shaft), (0.0, thick / 2 + shaft),
      ];
      pts = _orient(pts, preset, len);
      b.poly(pts);
      b.end();
    case 'leftRightArrow' || 'upDownArrow':
      final vertical = preset == 'upDownArrow';
      final len = vertical ? h : w, thick = vertical ? w : h;
      final head = math.min(ss * .5, len / 2);
      final shaft = thick * .25;
      var pts = [
        (0.0, thick / 2), (head, 0.0), (head, thick / 2 - shaft),
        (len - head, thick / 2 - shaft), (len - head, 0.0), (len, thick / 2),
        (len - head, thick), (len - head, thick / 2 + shaft),
        (head, thick / 2 + shaft), (head, thick),
      ];
      if (vertical) pts = [for (final p in pts) (p.$2, p.$1)];
      b.poly(pts);
      b.end();
    case 'quadArrow':
      final a = ss * .225, hd = ss * .225, t = ss * .1125;
      b.poly([
        (0, vc), (hd, vc - a), (hd, vc - t), (hc - t, vc - t), (hc - t, hd),
        (hc - a, hd), (hc, 0), (hc + a, hd), (hc + t, hd), (hc + t, vc - t),
        (w - hd, vc - t), (w - hd, vc - a), (w, vc), (w - hd, vc + a),
        (w - hd, vc + t), (hc + t, vc + t), (hc + t, h - hd), (hc + a, h - hd),
        (hc, h), (hc - a, h - hd), (hc - t, h - hd), (hc - t, vc + t),
        (hd, vc + t), (hd, vc + a),
      ]);
      b.end();
    case 'leftRightUpArrow':
      final a = ss * .225, hd = ss * .225, t = ss * .1125;
      final base = h - a;
      b.poly([
        (0, base), (hd, base - a), (hd, base - t), (hc - t, base - t),
        (hc - t, hd), (hc - a, hd), (hc, 0), (hc + a, hd), (hc + t, hd),
        (hc + t, base - t), (w - hd, base - t), (w - hd, base - a), (w, base),
        (w - hd, h), (w - hd, base + t), (hd, base + t), (hd, h),
      ]);
      b.end();
    case 'bentArrow':
      final t = ss * .25, hd = ss * .25;
      final y = hd;
      b.m(0, h);
      b.l(0, y + t);
      b.arc(t * 1.5, t * 1.5, 180, 90);
      b.l(w - hd, y - t / 2);
      b.l(w - hd, 0);
      b.l(w, y + t / 2);
      b.l(w - hd, y + t * 1.5);
      b.l(w - hd, y + t / 2 + t / 2);
      b.l(t * 1.5, y + t);
      b.arc(t / 2, t / 2, 270, -90);
      b.l(t, h);
      b.z();
      b.end();
    case 'uturnArrow':
      final t = ss * .25, hd = ss * .25;
      final r = (w - hd - t) / 2 + t / 2;
      b.m(0, h);
      b.l(0, r);
      b.arc(r, r, 180, 180);
      b.l(2 * r, h * .7);
      b.l(2 * r + hd / 2 - t / 2 + t / 2, h * .7);
      b.l(2 * r - t / 2, h);
      b.l(2 * r - t - hd / 2, h * .7);
      b.l(2 * r - t, h * .7);
      b.l(2 * r - t, r);
      b.arc(r - t, r - t, 0, -180);
      b.l(t, h);
      b.z();
      b.end();
    case 'leftUpArrow':
      final a = ss * .25, t = ss * .125;
      b.poly([
        (0, h - a), (a, h - 2 * a), (a, h - a - t), (w - a - t, h - a - t),
        (w - a - t, a), (w - 2 * a, a), (w - a, 0), (w, a), (w - a + t, a),
        (w - a + t, h - a + t), (a, h - a + t), (a, h),
      ]);
      b.end();
    case 'bentUpArrow':
      final a = ss * .25, t = ss * .125;
      b.poly([
        (0, h - 2 * t), (w - a - t, h - 2 * t), (w - a - t, a),
        (w - 2 * a, a), (w - a, 0), (w, a), (w - a + t, a), (w - a + t, h),
        (0, h),
      ]);
      b.end();
    case 'curvedRightArrow' || 'curvedLeftArrow' || 'curvedUpArrow' ||
          'curvedDownArrow':
      // Uma faixa curva de espessura constante com ponta de seta.
      final horizontal =
          preset == 'curvedRightArrow' || preset == 'curvedLeftArrow';
      const steps = 16;
      const t = .22;
      // Desenho paramétrico simples: arco de 0..1 com ponta.
      final outer = <(double, double)>[], inner = <(double, double)>[];
      for (var i = 0; i <= steps; i++) {
        final s = i / steps * .78;
        final a = math.pi * (1 - s);
        outer.add((s, .5 - .5 * math.sin(a)));
        inner.add((s, .5 - (.5 - t) * math.sin(a)));
      }
      final shape = <(double, double)>[
        ...outer,
        (.78, -.05), (1, .25), (.78, .62),
        ...inner.reversed,
      ];
      var mapped = [
        for (final p in shape) (p.$1, (p.$2 + .05) / 1.05)
      ];
      if (preset == 'curvedLeftArrow' || preset == 'curvedUpArrow') {
        mapped = [for (final p in mapped) (1 - p.$1, p.$2)];
      }
      if (!horizontal) {
        mapped = [for (final p in mapped) (p.$2, p.$1)];
      }
      b.rel(mapped);
      b.end();
    case 'stripedRightArrow':
      final head = ss * .5, shaft = h * .25;
      b.poly([
        (w * .1, vc - shaft), (w - head, vc - shaft), (w - head, 0), (w, vc),
        (w - head, h), (w - head, vc + shaft), (w * .1, vc + shaft),
      ]);
      b.poly([(0, vc - shaft), (w * .03, vc - shaft), (w * .03, vc + shaft),
        (0, vc + shaft)]);
      b.poly([(w * .05, vc - shaft), (w * .08, vc - shaft),
        (w * .08, vc + shaft), (w * .05, vc + shaft)]);
      b.end();
    case 'notchedRightArrow':
      final head = ss * .5, shaft = h * .25, notch = ss * .25;
      b.poly([
        (0, vc - shaft), (w - head, vc - shaft), (w - head, 0), (w, vc),
        (w - head, h), (w - head, vc + shaft), (0, vc + shaft), (notch, vc),
      ]);
      b.end();
    case 'homePlate':
      final d = ss * .5;
      b.poly([(0, 0), (w - d, 0), (w, vc), (w - d, h), (0, h)]);
      b.end();
    case 'chevron':
      final d = ss * .5;
      b.poly([(0, 0), (w - d, 0), (w, vc), (w - d, h), (0, h), (d, vc)]);
      b.end();
    case 'rightArrowCallout' || 'leftArrowCallout' || 'upArrowCallout' ||
          'downArrowCallout':
      final vertical =
          preset == 'upArrowCallout' || preset == 'downArrowCallout';
      final len = vertical ? h : w, thick = vertical ? w : h;
      final body = len * .65, head = math.min(ss * .25, len - body);
      final shaft = thick * .125, a = thick * .25;
      var pts = [
        (0.0, 0.0), (body, 0.0), (body, thick / 2 - shaft),
        (len - head, thick / 2 - shaft), (len - head, thick / 2 - a),
        (len, thick / 2), (len - head, thick / 2 + a),
        (len - head, thick / 2 + shaft), (body, thick / 2 + shaft),
        (body, thick), (0.0, thick),
      ];
      pts = _orient(pts, preset.replaceAll('Callout', ''), len);
      b.poly(pts);
      b.end();
    case 'circularArrow':
      final t = ss * .125;
      b.m(t / 2, vc);
      b.arc(hc - t / 2, vc - t / 2, 180, 160);
      b.l(w, vc - t * 1.6);
      b.l(w - t * .6, vc + t * .6);
      b.l(w - t * 3, vc - t * .9);
      b.arc(hc - t * 1.5, vc - t * 1.5, 340, -160);
      b.z();
      b.end();

    // ---- Fluxograma ----
    case 'flowChartPredefinedProcess':
      b.poly([(0, 0), (w, 0), (w, h), (0, h)]);
      b.end();
      b.m(w / 8, 0);
      b.l(w / 8, h);
      b.m(w * 7 / 8, 0);
      b.l(w * 7 / 8, h);
      b.end(fill: false);
    case 'flowChartInternalStorage':
      b.poly([(0, 0), (w, 0), (w, h), (0, h)]);
      b.end();
      b.m(w / 8, 0);
      b.l(w / 8, h);
      b.m(0, h / 8);
      b.l(w, h / 8);
      b.end(fill: false);
    case 'flowChartDocument':
      b.m(0, 0);
      b.l(w, 0);
      b.l(w, h * .83);
      b.c(w * .5, h * .83, w * .5, h * 1.08, 0, h * .91);
      b.z();
      b.end();
    case 'flowChartMultidocument':
      final o = w * .1;
      b.poly([(o * 2, 0), (w, 0), (w, h * .65), (w - o, h * .66),
        (w - o, h * .1), (o * 2, h * .1)]);
      b.end(shade: .85);
      b.poly([(o, h * .1), (w - o, h * .1), (w - o, h * .75), (w - o * 2, h * .76),
        (w - o * 2, h * .2), (o, h * .2)]);
      b.end(shade: .92);
      b.m(0, h * .2);
      b.l(w - o * 2, h * .2);
      b.l(w - o * 2, h * .85);
      b.c(w * .45, h * .85, w * .4, h * 1.08, 0, h * .93);
      b.z();
      b.end();
    case 'flowChartTerminator':
      b.roundRect(0, 0, w, h, math.min(h / 2, w / 2));
      b.end();
    case 'flowChartManualInput':
      b.poly([(0, h / 5), (w, 0), (w, h), (0, h)]);
      b.end();
    case 'flowChartOffpageConnector':
      b.poly([(0, 0), (w, 0), (w, h * .8), (hc, h), (0, h * .8)]);
      b.end();
    case 'flowChartPunchedCard':
      b.poly([(w / 5, 0), (w, 0), (w, h), (0, h), (0, h / 5)]);
      b.end();
    case 'flowChartPunchedTape':
      b.m(0, h * .1);
      b.c(w * .25, h * .3, w * .25, -h * .1, hc, h * .1);
      b.c(w * .75, h * .3, w * .75, -h * .1, w, h * .1);
      b.l(w, h * .9);
      b.c(w * .75, h * .7, w * .75, h * 1.1, hc, h * .9);
      b.c(w * .25, h * .7, w * .25, h * 1.1, 0, h * .9);
      b.z();
      b.end();
    case 'flowChartSummingJunction' || 'flowChartOr':
      b.ellipse(hc, vc, hc, vc);
      b.end();
      final k = math.sqrt1_2;
      if (preset == 'flowChartOr') {
        b.m(hc, 0);
        b.l(hc, h);
        b.m(0, vc);
        b.l(w, vc);
      } else {
        b.m(hc - hc * k, vc - vc * k);
        b.l(hc + hc * k, vc + vc * k);
        b.m(hc + hc * k, vc - vc * k);
        b.l(hc - hc * k, vc + vc * k);
      }
      b.end(fill: false);
    case 'flowChartCollate':
      b.poly([(0, 0), (w, 0), (0, h), (w, h)]);
      b.end();
    case 'flowChartSort':
      b.poly([(hc, 0), (w, vc), (hc, h), (0, vc)]);
      b.end();
      b.m(0, vc);
      b.l(w, vc);
      b.end(fill: false);
    case 'flowChartOnlineStorage':
      b.m(w / 6, 0);
      b.l(w, 0);
      b.arc(w / 6, vc, 270, -180);
      b.l(w / 6, h);
      b.arc(w / 6, vc, 90, 180);
      b.z();
      b.end();
    case 'flowChartDelay':
      b.m(0, 0);
      b.l(hc, 0);
      b.arc(hc, vc, 270, 180);
      b.l(0, h);
      b.z();
      b.end();
    case 'flowChartMagneticTape':
      b.m(hc, h);
      b.arc(hc, vc, 90, 90);
      b.arc(hc, vc, 180, 90);
      b.arc(hc, vc, 270, 90);
      b.arc(hc, vc, 0, 45);
      b.l(w, h * .85);
      b.l(w, h);
      b.z();
      b.end();
    case 'flowChartMagneticDrum':
      final rx = w / 6;
      b.m(rx, 0);
      b.l(w - rx, 0);
      b.arc(rx, vc, 270, 180);
      b.l(rx, h);
      b.arc(rx, vc, 90, 180);
      b.z();
      b.end();
      b.m(w - rx, h);
      b.arc(rx, vc, 90, 180);
      b.end(fill: false);
    case 'flowChartDisplay':
      b.m(0, vc);
      b.l(w / 6, 0);
      b.l(w * 5 / 6, 0);
      b.arc(w / 6, vc, 270, 180);
      b.l(w / 6, h);
      b.z();
      b.end();

    // ---- Estrelas e faixas ----
    case 'star4':
      b.regular(4, inner: .25);
      b.end();
    case 'star5':
      b.regular(5, inner: .382);
      b.end();
    case 'star6':
      b.regular(6, inner: .577);
      b.end();
    case 'star7':
      b.regular(7, inner: .6);
      b.end();
    case 'star8':
      b.regular(8, inner: .75);
      b.end();
    case 'star10':
      b.regular(10, inner: .85);
      b.end();
    case 'star12':
      b.regular(12, inner: .75);
      b.end();
    case 'star16' || 'star24' || 'star32':
      b.regular(int.parse(preset.substring(4)), inner: .75);
      b.end();
    case 'irregularSeal1':
      b.rel(const [
        (.48, .24), (.62, 0), (.64, .21), (.84, .11), (.76, .32), (1, .34),
        (.84, .48), (.98, .63), (.77, .62), (.84, .83), (.63, .72),
        (.6, .98), (.48, .76), (.36, .88), (.33, .72), (.12, .8), (.21, .62),
        (0, .55), (.17, .45), (.03, .26), (.27, .32), (.3, .06),
      ]);
      b.end();
    case 'irregularSeal2':
      b.rel(const [
        (.53, .21), (.68, .07), (.69, .25), (.86, .19), (.81, .34), (.99, .37),
        (.85, .48), (1, .6), (.78, .63), (.85, .8), (.65, .73), (.6, .97),
        (.47, .79), (.33, .97), (.32, .78), (.12, .86), (.19, .67), (0, .62),
        (.14, .5), (.03, .37), (.21, .34), (.15, .14), (.35, .22), (.4, .02),
      ]);
      b.end();
    case 'wave' || 'doubleWave':
      final a = h * (preset == 'wave' ? .125 : .0625);
      b.m(0, a);
      b.c(w / 3, -a * 2 + a, w * 2 / 3, a * 3, w, a);
      b.l(w, h - a);
      b.c(w * 2 / 3, h - a * 3, w / 3, h + a, 0, h - a);
      b.z();
      b.end();
    case 'ribbon2' || 'ribbon':
      final top = preset == 'ribbon2';
      final t = h * .125, e = w / 8;
      final pts = <(double, double)>[
        (0, h - t), (e, h / 2), (0, t * 2), (e * 2, t * 2), (e * 2, t),
        (w - e * 2, t), (w - e * 2, t * 2), (w, t * 2), (w - e, h / 2),
        (w, h - t), (w - e * 2, h - t), (w - e * 2, h), (e * 2, h),
        (e * 2, h - t),
      ];
      b.poly(top ? pts : [for (final p in pts) (p.$1, h - p.$2)]);
      b.end();
    case 'verticalScroll' || 'horizontalScroll':
      final d = ss * .125;
      b.roundRect(0, 0, w, h, d);
      b.end();
      if (preset == 'horizontalScroll') {
        b.m(0, d * 2);
        b.l(w, d * 2);
      } else {
        b.m(d * 2, 0);
        b.l(d * 2, h);
      }
      b.end(fill: false);

    // ---- Balões (textos explicativos) ----
    case 'wedgeRectCallout' || 'wedgeRoundRectCallout' ||
          'wedgeEllipseCallout':
      final tipX = hc - w * .20833, tipY = vc + h * .625;
      if (preset == 'wedgeEllipseCallout') {
        b.m(hc - hc * .25, vc + vc * .97);
        b.l(tipX, tipY);
        b.l(hc - hc * .55, vc + vc * .83);
        b.arc(hc, vc, 146, -326);
        b.z();
      } else {
        final r = preset == 'wedgeRoundRectCallout' ? ss * .16667 : 0.0;
        b.m(r, 0);
        b.l(w - r, 0);
        if (r > 0) b.arc(r, r, 270, 90);
        b.l(w, h - r);
        if (r > 0) b.arc(r, r, 0, 90);
        b.l(w * .58, h);
        b.l(tipX, tipY);
        b.l(w * .17, h);
        b.l(r, h);
        if (r > 0) b.arc(r, r, 90, 90);
        b.l(0, r);
        if (r > 0) b.arc(r, r, 180, 90);
        b.z();
      }
      b.end();
    case 'borderCallout1' || 'callout1' || 'accentCallout1' ||
          'accentBorderCallout1':
      b.poly([(0, 0), (w, 0), (w, h), (0, h)]);
      b.end(stroke: preset != 'callout1' && preset != 'accentCallout1');
      b.m(-w * .08333, h * .1875);
      b.l(-w * .38333, h * 1.125);
      b.end(fill: false);

    // ---- Equação ----
    case 'mathPlus':
      final t = ss * .2352 / 2, a = ss * .735 / 2;
      b.poly([(hc - t, vc - a), (hc + t, vc - a), (hc + t, vc - t),
        (hc + a, vc - t), (hc + a, vc + t), (hc + t, vc + t), (hc + t, vc + a),
        (hc - t, vc + a), (hc - t, vc + t), (hc - a, vc + t), (hc - a, vc - t),
        (hc - t, vc - t)]);
      b.end();
    case 'mathMinus':
      final t = h * .2352 / 2;
      b.poly([(w * .13, vc - t), (w * .87, vc - t), (w * .87, vc + t),
        (w * .13, vc + t)]);
      b.end();
    case 'mathMultiply':
      final t = ss * .2352 / 2 * math.sqrt2;
      final a = ss * .36;
      b.poly([
        (hc - a, vc - a + t), (hc - a + t, vc - a), (hc, vc - t),
        (hc + a - t, vc - a), (hc + a, vc - a + t), (hc + t, vc),
        (hc + a, vc + a - t), (hc + a - t, vc + a), (hc, vc + t),
        (hc - a + t, vc + a), (hc - a, vc + a - t), (hc - t, vc),
      ]);
      b.end();
    case 'mathDivide':
      final t = h * .2352 / 2, r = h * .1176 / 2 + t / 2;
      b.poly([(w * .13, vc - t), (w * .87, vc - t), (w * .87, vc + t),
        (w * .13, vc + t)]);
      b.ellipse(hc, vc - t - r * 1.6, r, r);
      b.ellipse(hc, vc + t + r * 1.6, r, r);
      b.end();
    case 'mathEqual' || 'mathNotEqual':
      final t = h * .2352 / 2, g = h * .1176 / 2;
      b.poly([(w * .13, vc - g - 2 * t), (w * .87, vc - g - 2 * t),
        (w * .87, vc - g), (w * .13, vc - g)]);
      b.poly([(w * .13, vc + g), (w * .87, vc + g), (w * .87, vc + g + 2 * t),
        (w * .13, vc + g + 2 * t)]);
      if (preset == 'mathNotEqual') {
        b.poly([(w * .62, h * .08), (w * .7, h * .12), (w * .38, h * .92),
          (w * .3, h * .88)]);
      }
      b.end();

    default:
      b.poly([(0, 0), (w, 0), (w, h), (0, h)]);
      b.end();
  }
  return b.paths;
}

/// Uma seta desenhada apontando para a DIREITA (`len` no eixo x) virada
/// para a direção de [preset].
List<(double, double)> _orient(
    List<(double, double)> pts, String preset, double len) {
  return switch (preset) {
    'leftArrow' => [for (final p in pts) (len - p.$1, p.$2)],
    'downArrow' => [for (final p in pts) (p.$2, p.$1)],
    'upArrow' => [for (final p in pts) (p.$2, len - p.$1)],
    _ => pts,
  };
}

/// Nuvem: uma elipse recortada em "gomos" — cada gomo é uma curva empurrada
/// para fora entre dois pontos da elipse.
void _cloud(_Builder b, double x, double y, double w, double h) {
  const lobes = 11;
  final cx = x + w / 2, cy = y + h / 2;
  final rx = w / 2 * .86, ry = h / 2 * .8;
  (double, double) at(double a, double k) =>
      (cx + rx * k * math.cos(a), cy + ry * k * math.sin(a));
  final start = at(0, 1);
  b.m(start.$1, start.$2);
  for (var i = 0; i < lobes; i++) {
    final a0 = i * 2 * math.pi / lobes;
    final a1 = (i + 1) * 2 * math.pi / lobes;
    final bulge = i.isEven ? 1.36 : 1.28;
    final c1 = at(a0 + (a1 - a0) * .1, bulge);
    final c2 = at(a1 - (a1 - a0) * .1, bulge);
    final p = at(a1, 1);
    b.c(c1.$1, c1.$2, c2.$1, c2.$2, p.$1, p.$2);
  }
  b.z();
}

/// Pontas de linha (`a:headEnd`/`a:tailEnd`) do PRIMEIRO caminho aberto de
/// [paths], com [lineWidth] na mesma unidade da forma.
///
/// O tamanho é o "médio" do Word: três vezes a espessura do traço, com um
/// mínimo para que uma linha fina ainda mostre a ponta.
List<ShapePath> officeLineEnds(
  List<ShapePath> paths, {
  String? headEnd,
  String? tailEnd,
  required double lineWidth,
  double minSize = 0,
}) {
  if ((headEnd == null || headEnd == 'none') &&
      (tailEnd == null || tailEnd == 'none')) {
    return const [];
  }
  final path = paths.where((p) => p.stroke).firstOrNull;
  if (path == null || path.commands.length < 2) return const [];
  final points = <(double, double)>[];
  final controls = <(double, double)>[];
  for (final c in path.commands) {
    switch (c) {
      case ShapeMoveTo(:final x, :final y) || ShapeLineTo(:final x, :final y):
        points.add((x, y));
        controls.add((x, y));
      case ShapeCubicTo(:final x1, :final y1, :final x2, :final y2,
          :final x, :final y):
        controls
          ..add((x1, y1))
          ..add((x2, y2));
        points.add((x, y));
        controls.add((x, y));
      case ShapeClose():
        break;
    }
  }
  if (points.length < 2) return const [];
  final size = math.max(lineWidth * 3, minSize);
  final out = <ShapePath>[];

  // Direção da ponta: do penúltimo ponto de CONTROLE distinto até a ponta.
  (double, double) before(List<(double, double)> list, (double, double) tip) {
    for (var i = list.length - 2; i >= 0; i--) {
      final p = list[i];
      if ((p.$1 - tip.$1).abs() > 1e-6 || (p.$2 - tip.$2).abs() > 1e-6) {
        return p;
      }
    }
    return (tip.$1 - 1, tip.$2);
  }

  void add(String? type, (double, double) tip, (double, double) from) {
    if (type == null || type == 'none') return;
    final dx = tip.$1 - from.$1, dy = tip.$2 - from.$2;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len == 0) return;
    final ux = dx / len, uy = dy / len; // para a frente
    final px = -uy, py = ux; // perpendicular
    (double, double) p(double along, double across) => (
          tip.$1 + ux * along + px * across,
          tip.$2 + uy * along + py * across,
        );
    final cmds = <ShapeCommand>[];
    void poly(List<(double, double)> pts) {
      cmds.add(ShapeMoveTo(pts.first.$1, pts.first.$2));
      for (final q in pts.skip(1)) {
        cmds.add(ShapeLineTo(q.$1, q.$2));
      }
      cmds.add(const ShapeClose());
    }

    switch (type) {
      case 'arrow':
        // Ponta aberta (só traço).
        final a = p(-size, size / 2), b = p(-size, -size / 2);
        out.add(ShapePath([
          ShapeMoveTo(a.$1, a.$2),
          ShapeLineTo(tip.$1, tip.$2),
          ShapeLineTo(b.$1, b.$2),
        ], fill: false));
        return;
      case 'stealth':
        poly([tip, p(-size, size / 2), p(-size * .6, 0), p(-size, -size / 2)]);
      case 'diamond':
        poly([p(size / 2, 0), p(0, size / 2), p(-size / 2, 0),
          p(0, -size / 2)]);
      case 'oval':
        final r = size / 2;
        const k = .5523;
        final c = tip;
        (double, double) q(double a, double b) =>
            (c.$1 + ux * a + px * b, c.$2 + uy * a + py * b);
        final pts = [q(r, 0), q(0, r), q(-r, 0), q(0, -r)];
        cmds.add(ShapeMoveTo(pts[0].$1, pts[0].$2));
        for (var i = 0; i < 4; i++) {
          final a = pts[i], b = pts[(i + 1) % 4];
          // Tangentes perpendiculares ao raio.
          final (ax, ay) = (a.$1 - c.$1, a.$2 - c.$2);
          final (bx, by) = (b.$1 - c.$1, b.$2 - c.$2);
          cmds.add(ShapeCubicTo(
            a.$1 + bx * k, a.$2 + by * k,
            b.$1 + ax * k, b.$2 + ay * k,
            b.$1, b.$2,
          ));
        }
        cmds.add(const ShapeClose());
      default: // triangle
        poly([tip, p(-size, size / 2), p(-size, -size / 2)]);
    }
    out.add(ShapePath(cmds, stroke: false, shade: -1));
  }

  final head = points.first;
  final headFrom = controls.length > 1 ? controls[1] : points[1];
  add(headEnd, head, headFrom);
  final tail = points.last;
  add(tailEnd, tail, before(controls, tail));
  return out;
}

/// `a:prstDash` → padrão traço/espaço em MÚLTIPLOS da espessura da linha
/// (a unidade do próprio DrawingML). `null` = contínuo.
List<double>? officeDashPattern(String? dash) => switch (dash) {
      'dash' => const [4, 3],
      'sysDash' => const [3, 1],
      'sysDot' => const [1, 1],
      'dot' => const [1, 3],
      'lgDash' => const [8, 3],
      'dashDot' => const [4, 3, 1, 3],
      'lgDashDot' => const [8, 3, 1, 3],
      'lgDashDotDot' => const [8, 3, 1, 3, 1, 3],
      'sysDashDot' => const [3, 1, 1, 1],
      'sysDashDotDot' => const [3, 1, 1, 1, 1, 1],
      _ => null,
    };

/// A forma inteira como SVG autônomo (`<img src="data:image/svg+xml,…">`
/// no DOM): [w]×[h] em px, com [pad] de folga em volta para o traço e as
/// pontas de seta não serem cortados.
String officeShapeSvg({
  required List<ShapePath> paths,
  required double w,
  required double h,
  required double pad,
  String? fill,
  double fillAlpha = 1,
  String? stroke,
  double strokeWidth = 0,
  String? lineDash,
  String? headEnd,
  String? tailEnd,
}) {
  String n(double v) {
    final r = (v * 100).round() / 100;
    return r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';
  }

  final out = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" '
      'viewBox="${n(-pad)} ${n(-pad)} ${n(w + 2 * pad)} ${n(h + 2 * pad)}" '
      'width="${n(w + 2 * pad)}" height="${n(h + 2 * pad)}">');
  final dash = officeDashPattern(lineDash);
  final dashAttr = dash == null || strokeWidth <= 0
      ? ''
      : ' stroke-dasharray="${dash.map((d) => n(d * strokeWidth)).join(' ')}"';
  final hasStroke = stroke != null && strokeWidth > 0;
  for (final p in paths) {
    final f = p.fill && fill != null ? officeShadeColor(fill, p.shade) : null;
    final s = p.stroke && hasStroke ? stroke : null;
    if (f == null && s == null) continue;
    out.write('<path d="${p.svg}" fill-rule="evenodd" '
        'fill="${f ?? 'none'}"'
        '${f != null && fillAlpha < 1 ? ' fill-opacity="${n(fillAlpha)}"' : ''}'
        ' stroke="${s ?? 'none'}"'
        '${s == null ? '' : ' stroke-width="${n(strokeWidth)}" '
            'stroke-linejoin="round"$dashAttr'}/>');
  }
  if (hasStroke) {
    for (final end in officeLineEnds(paths,
        headEnd: headEnd,
        tailEnd: tailEnd,
        lineWidth: strokeWidth,
        minSize: 6)) {
      out.write('<path d="${end.svg}" '
          'fill="${end.fill ? stroke : 'none'}" '
          'stroke="${end.fill ? 'none' : stroke}" '
          'stroke-width="${n(strokeWidth)}" stroke-linejoin="round"/>');
    }
  }
  out.write('</svg>');
  return out.toString();
}
