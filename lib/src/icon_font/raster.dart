part of 'icon_font.dart';

/// RGBA pixels, in unpremultiplied sRGB byte order. PNG encoding is implemented
/// in Dart, including filtering, DEFLATE, Adler-32 and CRC-32.
class IconImage {
  IconImage(this.width, this.height, {int background = 0xffffffff})
      : pixels = Uint8List(_imageLength(width, height)) {
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = (background >> 24) & 255;
      pixels[i + 1] = (background >> 16) & 255;
      pixels[i + 2] = (background >> 8) & 255;
      pixels[i + 3] = background & 255;
    }
  }
  final int width, height;
  final Uint8List pixels;
  static int _imageLength(int w, int h) {
    if (w <= 0 || h <= 0 || w * h > 64000000)
      throw ArgumentError(
          'Image dimensions must be positive and at most 64 million pixels');
    return w * h * 4;
  }

  Uint8List toPng() => _png(this);
  void _over(int x, int y, int color, double coverage) {
    if (x < 0 || y < 0 || x >= width || y >= height || coverage <= 0) return;
    final i = (y * width + x) * 4, alpha = (color & 255) / 255 * coverage;
    final dst = pixels[i + 3] / 255, combined = alpha + dst * (1 - alpha);
    if (combined <= 0) return;
    for (var c = 0; c < 3; c++) {
      final v = (color >> (24 - c * 8)) & 255;
      pixels[i + c] =
          ((v * alpha + pixels[i + c] * dst * (1 - alpha)) / combined)
              .round()
              .clamp(0, 255);
    }
    pixels[i + 3] = (combined * 255).round().clamp(0, 255);
  }
}

class _TtPoint {
  const _TtPoint(this.p, this.on);
  final _Point p;
  final bool on;
}

/// Reads a TrueType sfnt and its simple/composite quadratic outlines.
/// COLR v0 and CPAL v0/v1 are supported. Hinting bytecode is not executed;
/// antialiasing uses subpixel area integration instead of grid fitting.
class TrueTypeIconFont {
  TrueTypeIconFont(Uint8List bytes) : _bytes = Uint8List.fromList(bytes) {
    _data = ByteData.sublistView(_bytes);
    _range(0, 12);
    if (_u32(0) != 0x10000)
      throw FormatException(
          'Expected a TrueType sfnt (CFF, WOFF and collections are unsupported)');
    final count = _u16(4);
    _range(12, count * 16);
    for (var i = 0; i < count; i++) {
      final o = 12 + i * 16, tag = ascii.decode(_bytes.sublist(o, o + 4));
      final offset = _u32(o + 8), length = _u32(o + 12);
      _range(offset, length);
      if (_tables.containsKey(tag))
        throw FormatException('Duplicate font table $tag');
      _tables[tag] = (offset, length);
    }
    final head = _table('head', 54),
        maxp = _table('maxp', 6),
        hhea = _table('hhea', 36);
    if (_u32(head + 12) != 0x5f0f3cf5)
      throw FormatException('Invalid head magic');
    unitsPerEm = _u16(head + 18);
    glyphCount = _u16(maxp + 4);
    if (unitsPerEm < 16 || unitsPerEm > 16384 || glyphCount == 0)
      throw FormatException('Invalid font metrics');
    ascent = _i16(hhea + 4);
    descent = _i16(hhea + 6);
    _locFormat = _i16(head + 50);
    if (_locFormat != 0 && _locFormat != 1)
      throw FormatException('Unsupported loca format');
    _loca = _table('loca', (glyphCount + 1) * (_locFormat == 0 ? 2 : 4));
    _glyf = _table('glyf', 0);
    _readCmap();
    _readColor();
  }
  final Uint8List _bytes;
  late final ByteData _data;
  final Map<String, (int, int)> _tables = {};
  final Map<int, int> _mapping = {};
  final Map<int, List<(int, int)>> _layers = {};
  final List<List<int>> _palettes = [];
  final Map<int, List<List<_TtPoint>>> _glyphCache = {};
  late final int unitsPerEm, glyphCount, ascent, descent;
  late final int _locFormat, _loca, _glyf;
  List<int> get codePoints => _mapping.keys.toList()..sort();
  bool get hasColor => _layers.isNotEmpty;
  int get paletteCount => _palettes.length;
  int glyphIdFor(int codePoint) => _mapping[codePoint] ?? 0;

  void _range(int offset, int length) {
    if (offset < 0 || length < 0 || offset > _bytes.length - length)
      throw FormatException('Truncated font at offset $offset');
  }

  int _u16(int o) {
    _range(o, 2);
    return _data.getUint16(o, Endian.big);
  }

  int _i16(int o) {
    _range(o, 2);
    return _data.getInt16(o, Endian.big);
  }

  int _u32(int o) {
    _range(o, 4);
    return _data.getUint32(o, Endian.big);
  }

  int _table(String tag, int minimum) {
    final r = _tables[tag];
    if (r == null || r.$2 < minimum)
      throw FormatException('Missing or short $tag table');
    return r.$1;
  }

  void _within(String tag, int offset, int size) {
    final t = _tables[tag]!;
    if (offset < t.$1 || size < 0 || offset + size > t.$1 + t.$2)
      throw FormatException('Read outside $tag');
  }

  bool get hasValidChecksums {
    if (_checksum(_bytes) != 0xb1b0afba) return false;
    final count = _u16(4);
    for (var i = 0; i < count; i++) {
      final o = 12 + i * 16,
          tag = ascii.decode(_bytes.sublist(o, o + 4)),
          t = _tables[tag]!;
      final copy = Uint8List.fromList(_bytes.sublist(t.$1, t.$1 + t.$2));
      if (tag == 'head') ByteData.sublistView(copy).setUint32(8, 0, Endian.big);
      if (_checksum(copy) != _u32(o + 4)) return false;
    }
    return true;
  }

  void _readCmap() {
    final base = _table('cmap', 4), n = _u16(base + 2);
    _within('cmap', base + 4, n * 8);
    int? selected;
    var rank = -1;
    for (var i = 0; i < n; i++) {
      final r = base + 4 + i * 8,
          platform = _u16(r),
          encoding = _u16(r + 2),
          o = base + _u32(r + 4);
      _within('cmap', o, 2);
      final format = _u16(o);
      if (platform != 0 &&
          !(platform == 3 && (encoding == 1 || encoding == 10))) continue;
      final priority = format == 12
          ? 2
          : format == 4
              ? 1
              : -1;
      if (priority > rank) {
        rank = priority;
        selected = o;
      }
    }
    if (selected == null) throw FormatException('Missing Unicode cmap 4/12');
    final o = selected;
    if (_u16(o) == 12) {
      _within('cmap', o, 16);
      final length = _u32(o + 4), count = _u32(o + 12);
      _within('cmap', o, length);
      if (16 + count * 12 > length)
        throw FormatException('Truncated cmap groups');
      var previous = -1;
      for (var i = 0; i < count; i++) {
        final r = o + 16 + i * 12,
            start = _u32(r),
            end = _u32(r + 4),
            id = _u32(r + 8);
        if (start <= previous ||
            end < start ||
            end > 0x10ffff ||
            id + end - start >= glyphCount)
          throw FormatException('Invalid cmap group');
        for (var c = start; c <= end; c++) {
          _mapping[c] = id + c - start;
        }
        previous = end;
      }
    } else {
      _within('cmap', o, 16);
      final length = _u16(o + 2), n = _u16(o + 6) ~/ 2;
      _within('cmap', o, length);
      if (n < 1 || 16 + 8 * n > length)
        throw FormatException('Invalid cmap segments');
      for (var i = 0; i < n; i++) {
        final end = _u16(o + 14 + i * 2),
            start = _u16(o + 16 + n * 2 + i * 2),
            delta = _i16(o + 16 + n * 4 + i * 2),
            ro = o + 16 + n * 6 + i * 2,
            range = _u16(ro);
        if (end < start) throw FormatException('Invalid cmap interval');
        for (var c = start; c <= end && c < 65535; c++) {
          var id = 0;
          if (range == 0) {
            id = (c + delta) & 65535;
          } else {
            final p = ro + range + (c - start) * 2;
            if (p + 2 > o + length)
              throw FormatException('cmap glyph outside subtable');
            id = _u16(p);
            if (id != 0) id = (id + delta) & 65535;
          }
          if (id >= glyphCount)
            throw FormatException('cmap glyph outside maxp');
          _mapping[c] = id;
        }
      }
    }
  }

  void _readColor() {
    if (!_tables.containsKey('COLR')) return;
    final colr = _table('COLR', 14), cpal = _table('CPAL', 14);
    if (_u16(colr) != 0 || _u16(cpal) > 1)
      throw FormatException('Only COLR v0 and CPAL v0/v1 supported');
    final paletteEntries = _u16(cpal + 2),
        palettes = _u16(cpal + 4),
        records = _u16(cpal + 6),
        colors = cpal + _u32(cpal + 8);
    if (palettes == 0 || paletteEntries == 0)
      throw FormatException('Invalid CPAL palette');
    _within('CPAL', cpal + 12, palettes * 2);
    _within('CPAL', colors, records * 4);
    for (var p = 0; p < palettes; p++) {
      final first = _u16(cpal + 12 + p * 2);
      if (first + paletteEntries > records)
        throw FormatException('Invalid CPAL palette range');
      _palettes.add(List.generate(paletteEntries, (i) {
        final o = colors + (first + i) * 4;
        return (_bytes[o + 2] << 24) |
            (_bytes[o + 1] << 16) |
            (_bytes[o] << 8) |
            _bytes[o + 3];
      }));
    }
    final count = _u16(colr + 2),
        bases = colr + _u32(colr + 4),
        layers = colr + _u32(colr + 8),
        layerCount = _u16(colr + 12);
    _within('COLR', bases, count * 6);
    _within('COLR', layers, layerCount * 4);
    for (var i = 0; i < count; i++) {
      final o = bases + i * 6,
          id = _u16(o),
          first = _u16(o + 2),
          n = _u16(o + 4);
      if (id >= glyphCount || first + n > layerCount)
        throw FormatException('Invalid COLR base record');
      _layers[id] = List.generate(n, (j) {
        final r = layers + (first + j) * 4,
            glyph = _u16(r),
            color = _u16(r + 2);
        if (glyph >= glyphCount || (color != 65535 && color >= paletteEntries))
          throw FormatException('Invalid COLR layer');
        return (glyph, color);
      });
    }
  }

  List<List<_TtPoint>> _glyph(int id, [Set<int>? parents]) {
    if (id < 0 || id >= glyphCount) throw RangeError('Invalid glyph ID');
    if (_glyphCache.containsKey(id)) return _glyphCache[id]!;
    final visited = {...?parents};
    if (!visited.add(id) || visited.length > 32)
      throw FormatException('Cyclic or excessively nested composite');
    int location(int i) =>
        _locFormat == 0 ? _u16(_loca + i * 2) * 2 : _u32(_loca + i * 4);
    final start = location(id), end = location(id + 1);
    if (end < start || end > _tables['glyf']!.$2)
      throw FormatException('Invalid loca offset');
    if (start == end) return _glyphCache[id] = [];
    var pos = _glyf + start;
    final limit = _glyf + end;
    void need(int n) {
      if (pos + n > limit) throw FormatException('Truncated glyf $id');
    }

    int u16() {
      need(2);
      final v = _u16(pos);
      pos += 2;
      return v;
    }

    int i16() {
      need(2);
      final v = _i16(pos);
      pos += 2;
      return v;
    }

    int u8() {
      need(1);
      return _bytes[pos++];
    }

    int i8() {
      final v = u8();
      return v > 127 ? v - 256 : v;
    }

    need(10);
    final count = i16();
    pos += 8;
    final contours = <List<_TtPoint>>[];
    if (count >= 0) {
      final ends = List.generate(count, (_) => u16());
      for (var i = 1; i < ends.length; i++) {
        if (ends[i] <= ends[i - 1])
          throw FormatException('Invalid contour endpoints');
      }
      final instructionLength = u16();
      need(instructionLength);
      pos += instructionLength;
      final n = ends.isEmpty ? 0 : ends.last + 1;
      final flags = <int>[];
      while (flags.length < n) {
        final f = u8();
        flags.add(f);
        if (f & 8 != 0) {
          final repeat = u8();
          flags.addAll(List.filled(repeat, f));
        }
        if (flags.length > n)
          throw FormatException('Too many repeated glyph flags');
      }
      final xs = <int>[];
      var x = 0, y = 0;
      for (final f in flags) {
        x += f & 2 != 0
            ? (f & 16 != 0 ? 1 : -1) * u8()
            : f & 16 != 0
                ? 0
                : i16();
        xs.add(x);
      }
      final points = <_TtPoint>[];
      for (var i = 0; i < n; i++) {
        final f = flags[i];
        y += f & 4 != 0
            ? (f & 32 != 0 ? 1 : -1) * u8()
            : f & 32 != 0
                ? 0
                : i16();
        points
            .add(_TtPoint(_Point(xs[i].toDouble(), y.toDouble()), f & 1 != 0));
      }
      var previous = 0;
      for (final end in ends) {
        contours.add(points.sublist(previous, end + 1));
        previous = end + 1;
      }
    } else {
      var flags = 0, components = 0;
      do {
        if (++components > 4096)
          throw FormatException('Composite component limit');
        flags = u16();
        final child = u16(), words = flags & 1 != 0, xy = flags & 2 != 0;
        final a = words ? (xy ? i16() : u16()) : (xy ? i8() : u8()),
            b = words ? (xy ? i16() : u16()) : (xy ? i8() : u8());
        var xx = 1.0, yy = 1.0, xyScale = 0.0, yx = 0.0;
        if (flags & 8 != 0) {
          xx = yy = i16() / 16384;
        } else if (flags & 64 != 0) {
          xx = i16() / 16384;
          yy = i16() / 16384;
        } else if (flags & 128 != 0) {
          xx = i16() / 16384;
          yx = i16() / 16384;
          xyScale = i16() / 16384;
          yy = i16() / 16384;
        }
        final m = _Matrix(xx, yx, xyScale, yy, 0, 0);
        final source = _glyph(child, visited)
            .map((c) => c.map((p) => _TtPoint(m.apply(p.p), p.on)).toList())
            .toList();
        _Point shift;
        if (xy) {
          shift = _Point(a.toDouble(), b.toDouble());
          if (flags & 2048 != 0) shift = m.apply(shift);
          if (flags & 4 != 0)
            shift = _Point(shift.x.roundToDouble(), shift.y.roundToDouble());
        } else {
          final parentPoints = contours.expand((c) => c).toList(),
              childPoints = source.expand((c) => c).toList();
          if (a >= parentPoints.length || b >= childPoints.length)
            throw FormatException('Invalid composite point attachment');
          shift = parentPoints[a].p - childPoints[b].p;
        }
        contours.addAll(source
            .map((c) => c.map((p) => _TtPoint(p.p + shift, p.on)).toList()));
        if (contours.fold(0, (n, c) => n + c.length) > 1000000)
          throw FormatException('Composite point limit');
      } while (flags & 32 != 0);
      if (flags & 256 != 0) {
        final n = u16();
        need(n);
        pos += n;
      }
    }
    return _glyphCache[id] = contours;
  }

  List<_Contour> _outline(int id, double scale, double x, double baseline) {
    final out = <_Contour>[];
    for (final c in _glyph(id)) {
      if (c.isEmpty) continue;
      final expanded = <_TtPoint>[];
      for (var i = 0; i < c.length; i++) {
        expanded.add(c[i]);
        final next = c[(i + 1) % c.length];
        if (!c[i].on && !next.on)
          expanded.add(_TtPoint((c[i].p + next.p) * .5, true));
      }
      final start = expanded.indexWhere((p) => p.on);
      final ordered = [...expanded.skip(start), ...expanded.take(start)];
      _Point map(_Point p) => _Point(x + p.x * scale, baseline - p.y * scale);
      var current = map(ordered.first.p);
      final points = <_Point>[current];
      for (var i = 1; i <= ordered.length; i++) {
        final p = ordered[i % ordered.length];
        if (p.on) {
          current = map(p.p);
          points.add(current);
        } else {
          final control = map(p.p),
              end = map(ordered[(i + 1) % ordered.length].p);
          _cubic(points, current, current + (control - current) * (2 / 3),
              end + (control - end) * (2 / 3), end, .005);
          current = end;
          i++;
        }
      }
      out.add(_Contour(_clean(points)));
    }
    return out;
  }
}

/// Rasterizes the outlines read back from the TTF, not the source SVGs.
/// Horizontal pixel coverage is integrated exactly per subscanline; [samples]
/// controls vertical antialiasing (8 by default, up to 64).
class IconFontRasterizer {
  IconFontRasterizer(this.font,
      {this.samples = 8, this.theme = IconTheme.light}) {
    if (samples < 1 || samples > 64)
      throw ArgumentError('samples must be 1..64');
  }
  final TrueTypeIconFont font;
  final int samples;
  final IconTheme theme;

  IconImage render(int codePoint,
      {int size = 48, bool color = true, int? foreground, int background = 0}) {
    if (size < 1 || size > 4096) throw ArgumentError('size must be 1..4096');
    final image = IconImage(size, size, background: background);
    draw(image, codePoint,
        x: 0,
        y: 0,
        size: size.toDouble(),
        color: color,
        foreground: foreground);
    return image;
  }

  void draw(IconImage image, int codePoint,
      {required double x,
      required double y,
      required double size,
      bool color = true,
      int? foreground}) {
    foreground ??= theme.foreground;
    if (!x.isFinite ||
        !y.isFinite ||
        !size.isFinite ||
        size <= 0 ||
        size > 4096) throw ArgumentError('Invalid glyph position/size');
    final id = font.glyphIdFor(codePoint),
        scale = size / font.unitsPerEm,
        baseline = y + font.ascent * scale;
    final layers = color ? font._layers[id] : null;
    if (layers == null) {
      _paint(image, font._outline(id, scale, x, baseline), foreground);
    } else {
      for (final layer in layers) {
        _paint(
            image,
            font._outline(layer.$1, scale, x, baseline),
            layer.$2 == 65535
                ? foreground
                : font._palettes[
                    theme == IconTheme.dark && font.paletteCount > 1
                        ? 1
                        : 0][layer.$2]);
      }
    }
  }

  IconImage grid(List<int> codePoints,
      {int columns = 12,
      int iconSize = 48,
      int padding = 12,
      List<String>? labels,
      bool color = true,
      int? background,
      int? foreground}) {
    background ??= theme.background;
    foreground ??= theme.foreground;
    if (codePoints.isEmpty ||
        columns < 1 ||
        columns > 128 ||
        padding < 0 ||
        padding > 256 ||
        iconSize < 1 ||
        iconSize > 4096) throw ArgumentError('Invalid grid dimensions');
    if (labels != null && labels.length != codePoints.length)
      throw ArgumentError('Label count mismatch');
    final captions = labels ??
        codePoints
            .map((c) => 'U+${c.toRadixString(16).toUpperCase()}')
            .toList();
    final textWidth =
        captions.map((s) => math.min(s.length, 24) * 6).reduce(math.max);
    final cellWidth = math.max(iconSize + padding * 2, textWidth + padding * 2),
        cellHeight = iconSize + padding * 2 + 22;
    final rows = (codePoints.length / columns).ceil();
    final image = IconImage(columns * cellWidth, rows * cellHeight,
        background: background);
    for (var i = 0; i < codePoints.length; i++) {
      final left = (i % columns) * cellWidth, top = (i ~/ columns) * cellHeight;
      draw(image, codePoints[i],
          x: left + (cellWidth - iconSize) / 2,
          y: (top + padding).toDouble(),
          size: iconSize.toDouble(),
          color: color,
          foreground: foreground);
      final label = captions[i].length > 24
          ? '${captions[i].substring(0, 23)}~'
          : captions[i];
      _label(image, label, left + (cellWidth - label.length * 6) ~/ 2,
          top + padding + iconSize + 5, foreground);
      final cp = codePoints[i].toRadixString(16).toUpperCase();
      _label(image, cp, left + (cellWidth - cp.length * 6) ~/ 2,
          top + padding + iconSize + 15, theme.muted);
    }
    return image;
  }

  void _paint(IconImage image, List<_Contour> contours, int color) {
    if (contours.isEmpty || (color & 255) == 0) return;
    final edges = <(double, double, double, double)>[];
    var minY = double.infinity, maxY = double.negativeInfinity;
    for (final c in contours) {
      for (var i = 0; i < c.points.length; i++) {
        final a = c.points[i], b = c.points[(i + 1) % c.points.length];
        if ((a.y - b.y).abs() < 1e-12) continue;
        edges.add((a.x, a.y, b.x, b.y));
        minY = math.min(minY, math.min(a.y, b.y));
        maxY = math.max(maxY, math.max(a.y, b.y));
      }
    }
    if (edges.isEmpty) return;
    final first = math.max(0, minY.floor()),
        last = math.min(image.height, maxY.ceil());
    final coverage = Float64List(image.width);
    for (var y = first; y < last; y++) {
      coverage.fillRange(0, coverage.length, 0);
      for (var sub = 0; sub < samples; sub++) {
        final scan = y + (sub + .5) / samples,
            intersections = <(double, int)>[];
        for (final e in edges) {
          if (scan >= math.min(e.$2, e.$4) && scan < math.max(e.$2, e.$4))
            intersections.add((
              e.$1 + (scan - e.$2) * (e.$3 - e.$1) / (e.$4 - e.$2),
              e.$4 > e.$2 ? 1 : -1
            ));
        }
        intersections.sort((a, b) => a.$1.compareTo(b.$1));
        var winding = 0;
        var previous = 0.0;
        for (final hit in intersections) {
          if (winding != 0) {
            final a = previous.clamp(0.0, image.width.toDouble()),
                b = hit.$1.clamp(0.0, image.width.toDouble());
            for (var x = a.floor(); x < b.ceil(); x++) {
              if (x >= 0 && x < image.width)
                coverage[x] += math.max(
                        0, math.min(b, x + 1.0) - math.max(a, x.toDouble())) /
                    samples;
            }
          }
          winding += hit.$2;
          previous = hit.$1;
        }
      }
      for (var x = 0; x < image.width; x++) {
        if (coverage[x] > 0)
          image._over(x, y, color, coverage[x].clamp(0.0, 1.0));
      }
    }
  }
}

// A deliberately small embedded 5x7 label alphabet; no system font dependency.
const _labelFont = {
  'A': '0E11111F111111',
  'B': '1E11111E11111E',
  'C': '0E11101010110E',
  'D': '1E11111111111E',
  'E': '1F10101E10101F',
  'F': '1F10101E101010',
  'G': '0E11101711110F',
  'H': '1111111F111111',
  'I': '0E04040404040E',
  'J': '0702020212120C',
  'K': '11121418141211',
  'L': '1010101010101F',
  'M': '111B1515111111',
  'N': '11191513111111',
  'O': '0E11111111110E',
  'P': '1E11111E101010',
  'Q': '0E11111115120D',
  'R': '1E11111E141211',
  'S': '0F10100E01011E',
  'T': '1F040404040404',
  'U': '1111111111110E',
  'V': '11111111110A04',
  'W': '11111115151B11',
  'X': '11110A040A1111',
  'Y': '11110A04040404',
  'Z': '1F01020408101F',
  '0': '0E11131519110E',
  '1': '040C040404040E',
  '2': '0E11010204081F',
  '3': '1E01010601011E',
  '4': '02060A121F0202',
  '5': '1F10101E01011E',
  '6': '0E10101E11110E',
  '7': '1F010204080808',
  '8': '0E11110E11110E',
  '9': '0E11110F01010E',
  '-': '0000001F000000',
  '_': '0000000000001F',
  '+': '0004041F040400',
  '.': '00000000000C0C',
  '~': '00000D12000000',
  ' ': '00000000000000',
  '?': '0E110204040004',
  ':': '000C0C000C0C00'
};
void _label(IconImage image, String text, int x, int y, int color) {
  for (final unit in text.toUpperCase().split('')) {
    final pattern = _labelFont[unit] ?? _labelFont['?']!;
    for (var row = 0; row < 7; row++) {
      final bits =
          int.parse(pattern.substring(row * 2, row * 2 + 2), radix: 16);
      for (var col = 0; col < 5; col++) {
        if (bits & (1 << (4 - col)) != 0)
          image._over(x + col, y + row, color, 1);
      }
    }
    x += 6;
  }
}

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final b in bytes) {
    crc ^= b;
    for (var k = 0; k < 8; k++) {
      crc = (crc >>> 1) ^ ((crc & 1) != 0 ? 0xedb88320 : 0);
    }
  }
  return (crc ^ 0xffffffff).toUnsigned(32);
}

Uint8List _png(IconImage image) {
  final out = _Bin()..bytes([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, Uint8List data) {
    final body = Uint8List.fromList([...ascii.encode(type), ...data]);
    out
      ..u32(data.length)
      ..bytes(body)
      ..u32(_crc32(body));
  }

  chunk(
      'IHDR',
      (_Bin()
            ..u32(image.width)
            ..u32(image.height)
            ..bytes([8, 6, 0, 0, 0]))
          .take());
  chunk('sRGB', Uint8List.fromList([0]));
  final stride = image.width * 4,
      filtered = Uint8List((stride + 1) * image.height);
  for (var y = 0; y < image.height; y++) {
    final start = y * (stride + 1);
    filtered[start] = 1; // Sub filter.
    for (var x = 0; x < stride; x++) {
      filtered[start + 1 + x] = (image.pixels[y * stride + x] -
              (x >= 4 ? image.pixels[y * stride + x - 4] : 0)) &
          255;
    }
  }
  chunk('IDAT', _deflate(filtered));
  chunk('IEND', Uint8List(0));
  return out.take();
}

/// Zlib-wrapped fixed Huffman DEFLATE with greedy 32 KiB LZ77 matching.
Uint8List _deflate(Uint8List input) {
  final out = _Bin()..bytes([0x78, 0x01]);
  var bits = 0, bitCount = 0;
  void write(int value, int count) {
    bits |= value << bitCount;
    bitCount += count;
    while (bitCount >= 8) {
      out.u8(bits & 255);
      bits >>>= 8;
      bitCount -= 8;
    }
  }

  int reverse(int value, int n) {
    var r = 0;
    for (var i = 0; i < n; i++) {
      r = (r << 1) | (value & 1);
      value >>= 1;
    }
    return r;
  }

  void symbol(int s) {
    if (s <= 143) {
      write(reverse(0x30 + s, 8), 8);
    } else if (s <= 255) {
      write(reverse(0x190 + s - 144, 9), 9);
    } else if (s <= 279) {
      write(reverse(s - 256, 7), 7);
    } else {
      write(reverse(0xc0 + s - 280, 8), 8);
    }
  }

  const lengthBase = [
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    13,
    15,
    17,
    19,
    23,
    27,
    31,
    35,
    43,
    51,
    59,
    67,
    83,
    99,
    115,
    131,
    163,
    195,
    227,
    258
  ];
  const lengthExtra = [
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    1,
    1,
    1,
    1,
    2,
    2,
    2,
    2,
    3,
    3,
    3,
    3,
    4,
    4,
    4,
    4,
    5,
    5,
    5,
    5,
    0
  ];
  const distanceBase = [
    1,
    2,
    3,
    4,
    5,
    7,
    9,
    13,
    17,
    25,
    33,
    49,
    65,
    97,
    129,
    193,
    257,
    385,
    513,
    769,
    1025,
    1537,
    2049,
    3073,
    4097,
    6145,
    8193,
    12289,
    16385,
    24577
  ];
  const distanceExtra = [
    0,
    0,
    0,
    0,
    1,
    1,
    2,
    2,
    3,
    3,
    4,
    4,
    5,
    5,
    6,
    6,
    7,
    7,
    8,
    8,
    9,
    9,
    10,
    10,
    11,
    11,
    12,
    12,
    13,
    13
  ];
  final last = Int32List(65536)..fillRange(0, 65536, -1);
  int hash(int p) =>
      ((input[p] * 251 + input[p + 1]) * 251 + input[p + 2]) & 65535;
  write(3, 3); // BFINAL=1, BTYPE=01.
  var p = 0;
  while (p < input.length) {
    var length = 0, distance = 0;
    if (p + 2 < input.length) {
      final h = hash(p), prior = last[h];
      last[h] = p;
      if (prior >= 0 && p - prior <= 32768) {
        final limit = math.min(258, input.length - p);
        while (length < limit && input[prior + length] == input[p + length]) {
          length++;
        }
        distance = p - prior;
      }
    }
    if (length >= 3) {
      var li = lengthBase.length - 1;
      while (lengthBase[li] > length) {
        li--;
      }
      symbol(257 + li);
      write(length - lengthBase[li], lengthExtra[li]);
      var di = distanceBase.length - 1;
      while (distanceBase[di] > distance) {
        di--;
      }
      write(reverse(di, 5), 5);
      write(distance - distanceBase[di], distanceExtra[di]);
      for (var i = 1; i < length && p + i + 2 < input.length; i++) {
        last[hash(p + i)] = p + i;
      }
      p += length;
    } else {
      symbol(input[p++]);
    }
  }
  symbol(256);
  if (bitCount > 0) out.u8(bits & 255);
  var a = 1, b = 0;
  for (final value in input) {
    a = (a + value) % 65521;
    b = (b + a) % 65521;
  }
  out.u32(b * 65536 + a);
  return out.take();
}
