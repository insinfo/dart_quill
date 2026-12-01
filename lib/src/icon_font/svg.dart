part of 'icon_font.dart';

/// Parsed vector icon. Coordinates are normalized to a centered 24 × 24 em.
/// Unsupported SVG features throw instead of silently losing artwork.
class SvgIcon {
  SvgIcon._(this.name, this._paints, this.tolerance, this._monochromePaints);
  final String name;
  final List<_Paint> _paints;
  final List<_Paint>? _monochromePaints;

  /// Maximum curve flattening error in the normalized 24-unit design space.
  final double tolerance;

  factory SvgIcon.parse(String name, String svg,
      {double tolerance = .002, String? monochromeSvg}) {
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]*$').hasMatch(name)) {
      throw ArgumentError.value(name, 'name', 'Expected an icon identifier');
    }
    if (!tolerance.isFinite || tolerance < .0001 || tolerance > .1) {
      throw ArgumentError.value(tolerance, 'tolerance', 'Use .0001 through .1');
    }
    try {
      return SvgIcon._(name, _parseSvg(svg, tolerance), tolerance,
          monochromeSvg == null ? null : _parseSvg(monochromeSvg, tolerance));
    } on FormatException catch (e) {
      throw FormatException('$name: ${e.message}');
    }
  }
}

class _Matrix {
  const _Matrix(this.a, this.b, this.c, this.d, this.e, this.f);
  static const identity = _Matrix(1, 0, 0, 1, 0, 0);
  final double a, b, c, d, e, f;
  _Point apply(_Point p) =>
      _Point(a * p.x + c * p.y + e, b * p.x + d * p.y + f);
  _Matrix operator *(_Matrix m) => _Matrix(
      a * m.a + c * m.b,
      b * m.a + d * m.b,
      a * m.c + c * m.d,
      b * m.c + d * m.d,
      a * m.e + c * m.f + e,
      b * m.e + d * m.f + f);
  // Frobenius norm conservatively bounds magnification of every direction.
  double get scale => math.sqrt(a * a + b * b + c * c + d * d);
}

class _Numbers {
  _Numbers(this.input);
  final String input;
  int position = 0;
  static final number = RegExp(r'[-+]?(?:\d*\.\d+|\d+\.?\d*)(?:[eE][-+]?\d+)?');
  void space() {
    while (
        position < input.length && RegExp(r'[\s,]').hasMatch(input[position])) {
      position++;
    }
  }

  bool get done {
    space();
    return position >= input.length;
  }

  bool get hasNumber {
    space();
    return position < input.length &&
        RegExp(r'[+\-.0-9]').hasMatch(input[position]);
  }

  double read() {
    space();
    final m = number.matchAsPrefix(input, position);
    if (m == null)
      throw FormatException('Expected number at $position in $input');
    position = m.end;
    final value = double.parse(m[0]!);
    if (!value.isFinite || value.abs() > 1e9)
      throw FormatException('Non-finite or excessive coordinate');
    return value;
  }

  int flag() {
    space();
    if (position >= input.length || !'01'.contains(input[position]))
      throw FormatException('Arc flag must be 0 or 1');
    return int.parse(input[position++]);
  }
}

List<double> _numbers(String text) {
  final s = _Numbers(text), out = <double>[];
  while (!s.done) {
    out.add(s.read());
  }
  return out;
}

double _number(String value) {
  final values = _numbers(value);
  if (values.length != 1) throw FormatException('Expected scalar: $value');
  return values.single;
}

_Matrix _transform(String text) {
  var matrix = _Matrix.identity, end = 0;
  for (final m in RegExp(r'([A-Za-z]+)\s*\(([^)]*)\)').allMatches(text)) {
    if (text
        .substring(end, m.start)
        .replaceAll(RegExp(r'[\s,]'), '')
        .isNotEmpty) throw FormatException('Invalid transform');
    end = m.end;
    final v = _numbers(m[2]!);
    _Matrix t;
    switch (m[1]) {
      case 'matrix':
        if (v.length != 6) throw FormatException('matrix needs 6 values');
        t = _Matrix(v[0], v[1], v[2], v[3], v[4], v[5]);
      case 'translate':
        if (v.isEmpty || v.length > 2)
          throw FormatException('translate needs 1 or 2 values');
        t = _Matrix(1, 0, 0, 1, v[0], v.length == 2 ? v[1] : 0);
      case 'scale':
        if (v.isEmpty || v.length > 2)
          throw FormatException('scale needs 1 or 2 values');
        t = _Matrix(v[0], 0, 0, v.length == 2 ? v[1] : v[0], 0, 0);
      case 'rotate':
        if (v.length != 1 && v.length != 3)
          throw FormatException('rotate needs 1 or 3 values');
        final a = v[0] * math.pi / 180, c = math.cos(a), s = math.sin(a);
        t = _Matrix(c, s, -s, c, 0, 0);
        if (v.length == 3)
          t = _Matrix(1, 0, 0, 1, v[1], v[2]) *
              t *
              _Matrix(1, 0, 0, 1, -v[1], -v[2]);
      case 'skewX':
        if (v.length != 1) throw FormatException('skewX needs 1 value');
        t = _Matrix(1, 0, math.tan(v[0] * math.pi / 180), 1, 0, 0);
      case 'skewY':
        if (v.length != 1) throw FormatException('skewY needs 1 value');
        t = _Matrix(1, math.tan(v[0] * math.pi / 180), 0, 1, 0, 0);
      default:
        throw FormatException('Unsupported transform ${m[1]}');
    }
    matrix = matrix * t;
  }
  if (text.substring(end).trim().isNotEmpty)
    throw FormatException('Invalid transform');
  return matrix;
}

int? _color(String input, double opacity) {
  var s = input.trim().toLowerCase();
  if (s == 'none') return null;
  const named = {
    'black': '#000000',
    'white': '#ffffff',
    'red': '#ff0000',
    'green': '#008000',
    'blue': '#0000ff',
    'transparent': '#00000000'
  };
  s = named[s] ?? s;
  int value;
  if (RegExp(r'^#[0-9a-f]{3,4}$').hasMatch(s))
    s = '#${s.substring(1).split('').map((c) => '$c$c').join()}';
  if (RegExp(r'^#[0-9a-f]{6}$').hasMatch(s)) {
    value = (int.parse(s.substring(1), radix: 16) << 8) | 255;
  } else if (RegExp(r'^#[0-9a-f]{8}$').hasMatch(s)) {
    value = int.parse(s.substring(1), radix: 16);
  } else {
    throw FormatException(
        'Unsupported color $input; use solid hexadecimal RGB/RGBA');
  }
  return (value & 0xffffff00) | ((value & 255) * opacity).round().clamp(0, 255);
}

List<_Paint> _parseSvg(String svg, double tolerance) {
  if (svg.length > 8000000 ||
      RegExp(r'<!DOCTYPE|<!ENTITY', caseSensitive: false).hasMatch(svg))
    throw FormatException('DTD/entities or excessive SVG size');
  final token = RegExp(r'<!--[\s\S]*?-->|<\?[\s\S]*?\?>|<[^>]*>');
  final attrs =
      RegExp('([A-Za-z_][\\w:.-]*)\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')');
  const inherited = {
    'fill',
    'fill-rule',
    'stroke',
    'stroke-width',
    'stroke-linecap',
    'stroke-linejoin',
    'stroke-miterlimit',
    'stroke-dasharray',
    'stroke-dashoffset',
    'fill-opacity',
    'stroke-opacity'
  };
  const allowed = {
    'xmlns',
    'width',
    'height',
    'viewBox',
    'version',
    'd',
    'x',
    'y',
    'rx',
    'ry',
    'r',
    'cx',
    'cy',
    'x1',
    'y1',
    'x2',
    'y2',
    'points',
    'fill',
    'fill-rule',
    'stroke',
    'stroke-width',
    'stroke-linecap',
    'stroke-linejoin',
    'stroke-miterlimit',
    'stroke-dasharray',
    'stroke-dashoffset',
    'opacity',
    'fill-opacity',
    'stroke-opacity',
    'id',
    'transform'
  };
  final stack = <({String tag, Map<String, String> style, _Matrix matrix})>[];
  final paints = <_Paint>[];
  var seenRoot = false, rootClosed = false, last = 0;
  for (final tokenMatch in token.allMatches(svg)) {
    if (svg.substring(last, tokenMatch.start).trim().isNotEmpty &&
        (stack.isEmpty || !{'title', 'desc'}.contains(stack.last.tag)))
      throw FormatException('Unexpected text');
    last = tokenMatch.end;
    var t = tokenMatch[0]!;
    if (t.startsWith('<!--') || t.startsWith('<?')) continue;
    if (t.startsWith('</')) {
      final tag = t.substring(2, t.length - 1).trim();
      if (stack.isEmpty || stack.last.tag != tag)
        throw FormatException('Unbalanced XML $tag');
      stack.removeLast();
      if (tag == 'svg') rootClosed = true;
      continue;
    }
    final self = t.endsWith('/>');
    t = t.substring(1, t.length - (self ? 2 : 1)).trim();
    final tagMatch = RegExp(r'^[A-Za-z][\w:-]*').firstMatch(t);
    if (tagMatch == null) throw FormatException('Invalid XML tag');
    final tag = tagMatch[0]!;
    if (!{
      'svg',
      'g',
      'title',
      'desc',
      'path',
      'rect',
      'circle',
      'ellipse',
      'line',
      'polygon',
      'polyline'
    }.contains(tag)) throw FormatException('Unsupported SVG element $tag');
    final a = <String, String>{};
    var pos = tagMatch.end;
    for (final m in attrs.allMatches(t, pos)) {
      if (t.substring(pos, m.start).trim().isNotEmpty)
        throw FormatException('Invalid XML attribute');
      final k = m[1]!;
      if (!allowed.contains(k))
        throw FormatException('Unsupported SVG attribute $k');
      if (a.containsKey(k)) throw FormatException('Duplicate attribute $k');
      a[k] = m[2] ?? m[3]!;
      pos = m.end;
    }
    if (t.substring(pos).trim().isNotEmpty)
      throw FormatException('Malformed SVG attributes');
    if (rootClosed) throw FormatException('Multiple SVG roots');
    var matrix = stack.isEmpty ? _Matrix.identity : stack.last.matrix;
    final style = <String, String>{if (stack.isNotEmpty) ...stack.last.style};
    for (final k in inherited) {
      if (a.containsKey(k)) style[k] = a[k]!;
    }
    if (tag == 'svg') {
      if (seenRoot || stack.isNotEmpty)
        throw FormatException('Nested SVG is not supported');
      seenRoot = true;
      final v = _numbers(a['viewBox'] ?? '');
      if (v.length != 4 || v[2] <= 0 || v[3] <= 0)
        throw FormatException('Expected a positive viewBox');
      final scale = 24 / math.max(v[2], v[3]);
      matrix = _Matrix(
          scale,
          0,
          0,
          scale,
          (24 - v[2] * scale) / 2 - v[0] * scale,
          (24 - v[3] * scale) / 2 - v[1] * scale);
    } else if (!seenRoot || stack.isEmpty) {
      throw FormatException('Expected SVG root');
    }
    matrix = matrix * _transform(a['transform'] ?? '');
    if (matrix.scale > 1e6 || matrix.scale < 1e-12)
      throw FormatException('Degenerate or excessive transform');
    double opacity(String? value) {
      final v = _number(value ?? '1');
      if (v < 0 || v > 1) throw FormatException('Opacity outside 0..1');
      return v;
    }

    final alpha = opacity(a['opacity']);
    if ({'svg', 'g'}.contains(tag) && alpha != 1)
      throw FormatException('Group opacity requires isolation; unsupported');
    if (!{'svg', 'g', 'title', 'desc'}.contains(tag)) {
      final tol = tolerance / matrix.scale;
      final paths = _shape(tag, a, tol);
      List<_Contour> map(List<_Contour> cs) => cs
          .map((c) =>
              _Contour(c.points.map(matrix.apply).toList(), closed: c.closed))
          .toList();
      final fill = _color(
          style['fill'] ?? '#000000', alpha * opacity(style['fill-opacity']));
      final rule = style['fill-rule'] ?? 'nonzero';
      if (rule != 'nonzero' && rule != 'evenodd')
        throw FormatException('Unknown fill rule $rule');
      final stroke = _color(
          style['stroke'] ?? 'none', alpha * opacity(style['stroke-opacity']));
      if (alpha != 1 && fill != null && stroke != null)
        throw FormatException(
            'Element opacity with fill and stroke requires isolation');
      if (fill != null && (fill & 255) > 0) {
        final cs = map(paths).where((c) => c.points.length >= 3).toList();
        if (cs.isNotEmpty)
          paints.add(_Paint(cs, fill,
              evenOdd: rule == 'evenodd',
              strokeInterior: stroke != null &&
                  (stroke & 255) > 0 &&
                  _number(style['stroke-width'] ?? '1') > 0));
      }
      if (stroke != null && (stroke & 255) > 0) {
        final w = _number(style['stroke-width'] ?? '1');
        final cap = style['stroke-linecap'] ?? 'butt',
            join = style['stroke-linejoin'] ?? 'miter';
        if (!{'round', 'butt', 'square'}.contains(cap) ||
            !{'round', 'bevel', 'miter'}.contains(join))
          throw FormatException('Unsupported stroke cap/join');
        final limit = _number(style['stroke-miterlimit'] ?? '4');
        if (w < 0 || limit < 1)
          throw FormatException('Invalid stroke width/miter limit');
        final dash = style['stroke-dasharray'] == null ||
                style['stroke-dasharray'] == 'none'
            ? <double>[]
            : _numbers(style['stroke-dasharray']!);
        if (dash.any((n) => n < 0))
          throw FormatException('Negative stroke dash');
        if (w > 0)
          paints.add(_Paint(
              map(_stroke(paths, w, cap, join, limit, dash,
                  _number(style['stroke-dashoffset'] ?? '0'), tol)),
              stroke));
      }
    }
    if (!self)
      stack.add((tag: tag, style: style, matrix: matrix));
    else if (tag == 'svg') rootClosed = true;
  }
  if (!seenRoot || stack.isNotEmpty || svg.substring(last).trim().isNotEmpty)
    throw FormatException('Incomplete SVG');
  if (paints.isEmpty) throw FormatException('SVG contains no visible geometry');
  return paints;
}

List<_Contour> _shape(String tag, Map<String, String> a, double tol) {
  double n(String k, [double fallback = 0]) =>
      a[k] == null ? fallback : _number(a[k]!);
  switch (tag) {
    case 'path':
      return _path(a['d'] ?? '', tol);
    case 'line':
      return [
        _Contour([_Point(n('x1'), n('y1')), _Point(n('x2'), n('y2'))],
            closed: false)
      ];
    case 'polygon':
    case 'polyline':
      final v = _numbers(a['points'] ?? '');
      if (v.length.isOdd) throw FormatException('Odd polygon coordinate count');
      return [
        _Contour([for (var i = 0; i < v.length; i += 2) _Point(v[i], v[i + 1])],
            closed: tag == 'polygon')
      ];
    case 'circle':
    case 'ellipse':
      final rx = tag == 'circle' ? n('r') : n('rx'),
          ry = tag == 'circle' ? n('r') : n('ry');
      if (rx < 0 || ry < 0) throw FormatException('Negative radius');
      return rx == 0 || ry == 0
          ? []
          : [_Contour(_ellipse(n('cx'), n('cy'), rx, ry, tol))];
    case 'rect':
      final x = n('x'), y = n('y'), w = n('width'), h = n('height');
      if (w < 0 || h < 0 || n('rx') < 0 || n('ry') < 0)
        throw FormatException('Negative rect size/radius');
      if (w == 0 || h == 0) return [];
      final rx = math.min(n('rx', n('ry')), w / 2),
          ry = math.min(n('ry', n('rx')), h / 2);
      if (rx == 0 || ry == 0)
        return [
          _Contour([
            _Point(x, y),
            _Point(x + w, y),
            _Point(x + w, y + h),
            _Point(x, y + h)
          ])
        ];
      return _path(
          'M${x + rx} $y H${x + w - rx} A$rx $ry 0 0 1 ${x + w} ${y + ry} V${y + h - ry} A$rx $ry 0 0 1 ${x + w - rx} ${y + h} H${x + rx} A$rx $ry 0 0 1 $x ${y + h - ry} V${y + ry} A$rx $ry 0 0 1 ${x + rx} $y Z',
          tol);
    default:
      throw FormatException('Unknown shape $tag');
  }
}

List<_Contour> _path(String d, double tol) {
  final s = _Numbers(d), out = <_Contour>[];
  var p = const _Point(0, 0), start = p, lastC = p, lastQ = p;
  var points = <_Point>[], command = '', previous = '';
  void flush(bool closed) {
    if (points.isNotEmpty) out.add(_Contour(_clean(points), closed: closed));
    points = [];
  }

  while (!s.done) {
    if (!s.hasNumber)
      command = s.input[s.position++];
    else if (command.isEmpty || command.toUpperCase() == 'Z')
      throw FormatException('Missing path command');
    final upper = command.toUpperCase(), relative = command != upper;
    if (!'MLHVCSQTAZ'.contains(upper) || command.length != 1)
      throw FormatException('Unknown path command $command');
    if (out.isEmpty && points.isEmpty && upper != 'M')
      throw FormatException('Path must begin with M');
    _Point point() {
      final x = s.read(), y = s.read();
      return _Point(x + (relative ? p.x : 0), y + (relative ? p.y : 0));
    }

    if (points.isEmpty && upper != 'M') points.add(p);
    switch (upper) {
      case 'M':
        flush(false);
        p = point();
        start = p;
        points.add(p);
        command = relative ? 'l' : 'L';
      case 'L':
        p = point();
        points.add(p);
      case 'H':
        p = _Point(s.read() + (relative ? p.x : 0), p.y);
        points.add(p);
      case 'V':
        p = _Point(p.x, s.read() + (relative ? p.y : 0));
        points.add(p);
      case 'C':
        final b = point(), c = point(), end = point();
        _cubic(points, p, b, c, end, tol);
        lastC = c;
        p = end;
      case 'S':
        final b = {'C', 'S'}.contains(previous) ? p * 2 - lastC : p,
            c = point(),
            end = point();
        _cubic(points, p, b, c, end, tol);
        lastC = c;
        p = end;
      case 'Q':
        final q = point(), end = point();
        _cubic(points, p, p + (q - p) * (2 / 3), end + (q - end) * (2 / 3), end,
            tol);
        lastQ = q;
        p = end;
      case 'T':
        final q = {'Q', 'T'}.contains(previous) ? p * 2 - lastQ : p,
            end = point();
        _cubic(points, p, p + (q - p) * (2 / 3), end + (q - end) * (2 / 3), end,
            tol);
        lastQ = q;
        p = end;
      case 'A':
        final rx = s.read(),
            ry = s.read(),
            angle = s.read(),
            large = s.flag(),
            sweep = s.flag(),
            end = point();
        _arc(points, p, end, rx.abs(), ry.abs(), angle, large == 1, sweep == 1,
            tol);
        p = end;
      case 'Z':
        flush(true);
        p = start;
        command = '';
    }
    previous = upper;
    if (points.length > 1000000)
      throw FormatException('Path point limit exceeded');
  }
  flush(false);
  return out;
}

void _arc(List<_Point> points, _Point a, _Point b, double rx, double ry,
    double degrees, bool large, bool sweep, double tol) {
  if ((a - b).length < 1e-12) return;
  if (rx == 0 || ry == 0) {
    points.add(b);
    return;
  }
  final angle = degrees * math.pi / 180,
      c = math.cos(angle),
      s = math.sin(angle);
  final dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2;
  final x = c * dx + s * dy, y = -s * dx + c * dy;
  final lambda = x * x / (rx * rx) + y * y / (ry * ry);
  if (lambda > 1) {
    final scale = math.sqrt(lambda);
    rx *= scale;
    ry *= scale;
  }
  final denominator = rx * rx * y * y + ry * ry * x * x;
  final factor = (large == sweep ? -1.0 : 1.0) *
      math.sqrt(math.max(0, (rx * rx * ry * ry - denominator) / denominator));
  final cxp = factor * rx * y / ry, cyp = -factor * ry * x / rx;
  final cx = c * cxp - s * cyp + (a.x + b.x) / 2,
      cy = s * cxp + c * cyp + (a.y + b.y) / 2;
  final u = _Point((x - cxp) / rx, (y - cyp) / ry),
      v = _Point((-x - cxp) / rx, (-y - cyp) / ry);
  final begin = math.atan2(u.y, u.x);
  var delta = math.atan2(u.cross(v), u.dot(v));
  if (!sweep && delta > 0) delta -= 2 * math.pi;
  if (sweep && delta < 0) delta += 2 * math.pi;
  final step = 2 * math.acos((1 - tol / math.max(rx, ry)).clamp(-1.0, 1.0));
  final count = math.max(1, (delta.abs() / step).ceil());
  if (count > 100000) throw FormatException('Arc subdivision limit exceeded');
  for (var i = 1; i <= count; i++) {
    final t = begin + delta * i / count;
    points.add(i == count
        ? b
        : _Point(cx + c * rx * math.cos(t) - s * ry * math.sin(t),
            cy + s * rx * math.cos(t) + c * ry * math.sin(t)));
  }
}
