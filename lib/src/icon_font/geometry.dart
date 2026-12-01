part of 'icon_font.dart';

class _Point {
  const _Point(this.x, this.y);
  final double x, y;
  _Point operator +(_Point p) => _Point(x + p.x, y + p.y);
  _Point operator -(_Point p) => _Point(x - p.x, y - p.y);
  _Point operator *(double k) => _Point(x * k, y * k);
  double get length => math.sqrt(x * x + y * y);
  double cross(_Point p) => x * p.y - y * p.x;
  double dot(_Point p) => x * p.x + y * p.y;
}

class _Contour {
  _Contour(this.points, {this.closed = true});
  final List<_Point> points;
  final bool closed;
}

class _Paint {
  _Paint(this.contours, this.color,
      {this.evenOdd = false, this.strokeInterior = false});
  final List<_Contour> contours;

  /// RGBA, high byte = red.
  final int color;
  final bool evenOdd;
  // The fill of an element that also has a visible stroke. In outline mode
  // it occludes earlier objects without becoming monochrome ink itself.
  final bool strokeInterior;
}

double _area(List<_Point> p) {
  var a = 0.0;
  for (var i = 0; i < p.length; i++) {
    a += p[i].cross(p[(i + 1) % p.length]);
  }
  return a / 2;
}

_Contour _positive(List<_Point> p) =>
    _Contour(_area(p) < 0 ? p.reversed.toList() : p);

List<_Point> _clean(List<_Point> input, [double epsilon = 1e-9]) {
  final p = <_Point>[];
  for (final v in input) {
    if (p.isEmpty || (p.last - v).length > epsilon) p.add(v);
  }
  if (p.length > 1 && (p.last - p.first).length <= epsilon) p.removeLast();
  return p;
}

void _cubic(
    List<_Point> out, _Point a, _Point b, _Point c, _Point d, double tolerance,
    [int depth = 0]) {
  // Distance from the control polygon to the chord bounds the Bezier error.
  final chord = d - a;
  double distance(_Point p) {
    final l2 = chord.dot(chord);
    final t = l2 == 0 ? 0.0 : ((p - a).dot(chord) / l2).clamp(0.0, 1.0);
    return (p - (a + chord * t)).length;
  }

  if (math.max(distance(b), distance(c)) <= tolerance) {
    out.add(d);
    return;
  }
  if (depth >= 24) throw FormatException('Curve subdivision limit exceeded');
  final ab = (a + b) * .5, bc = (b + c) * .5, cd = (c + d) * .5;
  final abc = (ab + bc) * .5, bcd = (bc + cd) * .5;
  final mid = (abc + bcd) * .5;
  _cubic(out, a, ab, abc, mid, tolerance, depth + 1);
  _cubic(out, mid, bcd, cd, d, tolerance, depth + 1);
}

List<_Point> _ellipse(double cx, double cy, double rx, double ry, double tol) {
  final radius = math.max(rx, ry);
  if (radius <= 0) return [];
  final n = math.max(
      12, (math.pi / math.acos((1 - tol / radius).clamp(-1.0, 1.0))).ceil());
  if (n > 100000) throw FormatException('Ellipse subdivision limit exceeded');
  return List.generate(n, (i) {
    final a = 2 * math.pi * i / n;
    return _Point(cx + rx * math.cos(a), cy + ry * math.sin(a));
  });
}

int _winding(List<_Contour> contours, _Point p) {
  var w = 0;
  for (final c in contours) {
    for (var i = 0; i < c.points.length; i++) {
      final a = c.points[i], b = c.points[(i + 1) % c.points.length];
      if (a.y <= p.y && b.y > p.y && (b - a).cross(p - a) > 0) w++;
      if (b.y <= p.y && a.y > p.y && (b - a).cross(p - a) < 0) w--;
    }
  }
  return w;
}

bool _contains(_Paint paint, _Point p) {
  final w = _winding(paint.contours, p);
  return paint.evenOdd ? w.isOdd : w != 0;
}

class _Edge {
  _Edge(this.a, this.b);
  final _Point a, b;
  final List<double> cuts = [0, 1];
}

/// Planar boundary extraction. Splits at intersections, then retains only
/// edges separating filled and empty regions. This resolves even-odd holes,
/// overlapping strokes and white knockout layers before writing monochrome.
List<_Contour> _boundary(List<_Paint> paints,
    {bool monochrome = false, bool outline = true}) {
  final edges = <_Edge>[];
  for (final paint in paints) {
    for (final c in paint.contours) {
      for (var i = 0; i < c.points.length; i++) {
        final a = c.points[i], b = c.points[(i + 1) % c.points.length];
        if ((b - a).length > 1e-8) edges.add(_Edge(a, b));
      }
    }
  }
  // Sweep broad phase: most curve segments never share an x interval.
  edges
      .sort((a, b) => math.min(a.a.x, a.b.x).compareTo(math.min(b.a.x, b.b.x)));
  for (var i = 0; i < edges.length; i++) {
    final e = edges[i], r = e.b - e.a;
    final xmax = math.max(e.a.x, e.b.x) + 1e-8;
    for (var j = i + 1; j < edges.length; j++) {
      final f = edges[j];
      if (math.min(f.a.x, f.b.x) > xmax) break;
      if (math.max(e.a.y, e.b.y) + 1e-8 < math.min(f.a.y, f.b.y) ||
          math.max(f.a.y, f.b.y) + 1e-8 < math.min(e.a.y, e.b.y)) continue;
      final s = f.b - f.a, q = f.a - e.a;
      final cross = r.cross(s);
      if (cross.abs() > 1e-12) {
        final t = q.cross(s) / cross, u = q.cross(r) / cross;
        if (t >= -1e-9 && t <= 1 + 1e-9 && u >= -1e-9 && u <= 1 + 1e-9) {
          e.cuts.add(t.clamp(0.0, 1.0));
          f.cuts.add(u.clamp(0.0, 1.0));
        }
      } else if (q.cross(r).abs() < 1e-9) {
        for (final p in [f.a, f.b]) {
          final t = (p - e.a).dot(r) / r.dot(r);
          if (t > 0 && t < 1) e.cuts.add(t);
        }
        for (final p in [e.a, e.b]) {
          final u = (p - f.a).dot(s) / s.dot(s);
          if (u > 0 && u < 1) f.cuts.add(u);
        }
      }
    }
  }
  bool inside(_Point p) {
    if (!monochrome) return _contains(paints.single, p);
    for (final paint in paints.reversed) {
      if ((paint.color & 255) == 0 || !_contains(paint, p)) continue;
      if (paint.color == 0xffffffff || (outline && paint.strokeInterior)) {
        return false;
      }
      return true;
    }
    return false;
  }

  String key(_Point p) => '${(p.x * 1e7).round()},${(p.y * 1e7).round()}';
  final directed = <String, (_Point, _Point)>{};
  for (final e in edges) {
    e.cuts.sort();
    final v = e.b - e.a;
    for (var k = 1; k < e.cuts.length; k++) {
      final a = e.a + v * e.cuts[k - 1], b = e.a + v * e.cuts[k];
      final len = (b - a).length;
      if (len < 1e-7) continue;
      final mid = (a + b) * .5;
      final normal =
          _Point(-(b.y - a.y), b.x - a.x) * (math.min(1e-6, len * 1e-3) / len);
      final left = inside(mid + normal), right = inside(mid - normal);
      if (left == right) continue;
      final start = left ? a : b, end = left ? b : a;
      directed['${key(start)}>${key(end)}'] = (start, end);
    }
  }
  final starts = <String, List<(_Point, _Point)>>{};
  for (final e in directed.values) {
    starts.putIfAbsent(key(e.$1), () => []).add(e);
  }
  final result = <_Contour>[];
  while (starts.isNotEmpty) {
    final firstKey = starts.keys.first;
    var current = firstKey;
    final points = <_Point>[];
    var guard = 0;
    do {
      final options = starts[current];
      if (options == null || options.isEmpty) {
        throw FormatException('Could not close outline at $current');
      }
      final e = options.removeLast();
      if (options.isEmpty) starts.remove(current);
      points.add(e.$1);
      current = key(e.$2);
      if (++guard > directed.length + 1) throw FormatException('Outline cycle');
    } while (current != firstKey);
    if (points.length >= 3 && _area(points).abs() > 1e-9)
      result.add(_Contour(points));
  }
  return result;
}

List<_Contour> _stroke(
    List<_Contour> paths,
    double width,
    String cap,
    String join,
    double miterLimit,
    List<double> dash,
    double offset,
    double tol) {
  final out = <_Contour>[];
  final radius = width / 2;
  void disc(_Point p) =>
      out.add(_positive(_ellipse(p.x, p.y, radius, radius, tol)));
  for (final source in paths) {
    for (final path in _dashed(source, dash, offset)) {
      final p = _clean(path.points);
      if (p.length < 2) {
        if (p.isNotEmpty && cap == 'round') disc(p.first);
        if (p.isNotEmpty && cap == 'square') {
          final a = p.first;
          out.add(_positive([
            _Point(a.x - radius, a.y - radius),
            _Point(a.x + radius, a.y - radius),
            _Point(a.x + radius, a.y + radius),
            _Point(a.x - radius, a.y + radius)
          ]));
        }
        continue;
      }
      final count = path.closed ? p.length : p.length - 1;
      for (var i = 0; i < count; i++) {
        var a = p[i], b = p[(i + 1) % p.length];
        final d = (b - a) * (1 / (b - a).length);
        final n = _Point(-d.y, d.x) * radius;
        if (!path.closed && cap == 'square') {
          if (i == 0) a = a - d * radius;
          if (i == count - 1) b = b + d * radius;
        }
        out.add(_positive([a + n, b + n, b - n, a - n]));
      }
      if (!path.closed && cap == 'round') {
        disc(p.first);
        disc(p.last);
      }
      for (var i = path.closed ? 0 : 1;
          i < (path.closed ? p.length : p.length - 1);
          i++) {
        final a = p[(i - 1 + p.length) % p.length],
            b = p[i],
            c = p[(i + 1) % p.length];
        final d1 = (b - a) * (1 / (b - a).length),
            d2 = (c - b) * (1 / (c - b).length);
        final cross = d1.cross(d2);
        if (cross.abs() < 1e-10) continue;
        if (join == 'round') {
          disc(b);
          continue;
        }
        final sign = cross > 0 ? -1.0 : 1.0;
        final n1 = _Point(-d1.y, d1.x) * (radius * sign),
            n2 = _Point(-d2.y, d2.x) * (radius * sign);
        final q1 = b + n1, q2 = b + n2;
        final m = q1 + d1 * ((q2 - q1).cross(d2) / cross);
        if (join == 'miter' && (m - b).length <= radius * miterLimit) {
          out.add(_positive([b, q1, m, q2]));
        } else {
          out.add(_positive([b, q1, q2]));
        }
      }
    }
  }
  return out;
}

List<_Contour> _dashed(_Contour source, List<double> pattern, double offset) {
  if (pattern.isEmpty) return [source];
  final dash = pattern.length.isOdd ? [...pattern, ...pattern] : pattern;
  final total = dash.fold(0.0, (a, b) => a + b);
  if (total == 0) return [source];
  var phase = ((offset % total) + total) % total;
  var index = 0;
  while (phase >= dash[index]) {
    phase -= dash[index];
    index = (index + 1) % dash.length;
  }
  var remaining = dash[index] - phase;
  final result = <_Contour>[];
  var current = <_Point>[];
  void flush() {
    if (current.length > 1) result.add(_Contour(current, closed: false));
    current = [];
  }

  final p = source.points;
  for (var i = 0; i < (source.closed ? p.length : p.length - 1); i++) {
    final a = p[i], b = p[(i + 1) % p.length], d = b - a;
    final length = d.length;
    var position = 0.0;
    while (position < length - 1e-10) {
      final step = math.min(remaining, length - position);
      if (index.isEven && step > 1e-12) {
        if (current.isEmpty) current.add(a + d * (position / length));
        current.add(a + d * ((position + step) / length));
      }
      position += step;
      remaining -= step;
      if (remaining < 1e-10) {
        if (index.isEven) flush();
        index = (index + 1) % dash.length;
        remaining = dash[index];
      }
    }
  }
  flush();
  if (source.closed &&
      result.length > 1 &&
      (result.first.points.first - p.first).length < 1e-8 &&
      (result.last.points.last - p.first).length < 1e-8) {
    final last = result.removeLast();
    result[0] = _Contour([...last.points, ...result.first.points.skip(1)],
        closed: false);
  }
  return result;
}
