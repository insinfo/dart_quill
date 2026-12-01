part of 'icon_font.dart';

/// Outline preserves the separation of stroked objects. Silhouette is an
/// explicit opt-in to the old union of fills, useful for solid pictograms.
enum IconMonochromeStyle { outline, silhouette }

/// Result of a deterministic build. Code points can be passed to the next
/// build to keep application mappings stable when the family is extended.
class IconFontBuild {
  IconFontBuild._(this.bytes, this.monochromeBytes, this.codePoints,
      this.family, this.glyphCount);
  final Uint8List bytes;

  /// Standalone TrueType font without COLR/CPAL, named "$family Mono".
  final Uint8List monochromeBytes;
  final Map<String, int> codePoints;
  final String family;
  final int glyphCount;

  String css(
      {String? fontUrl, String classPrefix = 'qi', bool monochrome = false}) {
    fontUrl ??= monochrome ? 'quill-icons-mono.ttf' : 'quill-icons.ttf';
    if (!RegExp(r'^[a-zA-Z][\w-]*$').hasMatch(classPrefix))
      throw ArgumentError('Invalid CSS class prefix');
    String quote(String v) =>
        '"${v.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', '\\a ')}"';
    final f = quote(monochrome ? '$family Mono' : family);
    return '@font-face{font-family:$f;src:url(${quote(fontUrl)}) format("truetype");font-style:normal;font-weight:normal;font-display:block}\n'
        '.$classPrefix{font-family:$f!important;font-style:normal;font-weight:normal;font-variant:normal;text-transform:none;line-height:1;display:inline-block;speak:none;color:var(--qi-color,inherit);font-palette:var(--$classPrefix-palette,--$classPrefix-light)}\n'
        '@font-palette-values --$classPrefix-light{font-family:$f;base-palette:0}\n'
        '${monochrome ? '' : '@font-palette-values --$classPrefix-dark{font-family:$f;base-palette:1}\n'}'
        '[data-qi-theme="light"]{--qi-color:#3b3b3b;--$classPrefix-palette:--$classPrefix-light}\n'
        '[data-qi-theme="dark"]{--qi-color:#e6e9ef;--$classPrefix-palette:--$classPrefix-dark}\n'
        '[data-qi-theme="auto"]{--qi-color:#3b3b3b;--$classPrefix-palette:--$classPrefix-light}\n'
        '@media(prefers-color-scheme:dark){[data-qi-theme="auto"]{--qi-color:#e6e9ef;--$classPrefix-palette:--$classPrefix-dark}}\n'
        '${codePoints.entries.map((e) => '.$classPrefix-${e.key}::before{content:"\\${e.value.toRadixString(16)}"}\n').join()}';
  }
}

/// Emits OpenType/TrueType outlines and optional COLR v0 / CPAL v0 colors.
/// No external libraries, platform fonts or raster tracing are used.
class IconFontBuilder {
  IconFontBuilder(
      {this.family = 'Quill Icons',
      this.unitsPerEm = 8192,
      this.darkPaletteOverrides = const {},
      this.copyright =
          'Mixed icon origins; see accompanying attribution files.'}) {
    if (family.trim().isEmpty || family.length > 100)
      throw ArgumentError('Invalid family name');
    if (unitsPerEm < 256 ||
        unitsPerEm > 16384 ||
        (unitsPerEm & (unitsPerEm - 1)) != 0)
      throw ArgumentError(
          'unitsPerEm must be a power of two from 256 through 16384');
  }
  final String family, copyright;
  final int unitsPerEm;

  /// Optional RGBA → RGBA overrides for the second CPAL palette.
  final Map<int, int> darkPaletteOverrides;

  IconFontBuild build(Iterable<SvgIcon> icons,
      {Map<String, int> codePoints = const {},
      int firstCodePoint = 0xe000,
      bool color = true,
      IconMonochromeStyle monochromeStyle = IconMonochromeStyle.outline}) {
    final list = icons.toList()..sort((a, b) => a.name.compareTo(b.name));
    if (list.isEmpty) throw ArgumentError('At least one SVG is required');
    final names = <String>{};
    for (final icon in list) {
      if (!names.add(icon.name))
        throw ArgumentError('Duplicate icon ${icon.name}');
    }
    bool private(int cp) =>
        (cp >= 0xe000 && cp <= 0xf8ff) ||
        (cp >= 0xf0000 && cp <= 0xffffd) ||
        (cp >= 0x100000 && cp <= 0x10fffd);
    if (!private(firstCodePoint))
      throw ArgumentError('firstCodePoint must be in Unicode Private Use Area');
    final used = <int>{};
    for (final cp in codePoints.values) {
      if (!private(cp) || !used.add(cp))
        throw ArgumentError('Invalid or duplicate private code point $cp');
    }
    final mapping = <String, int>{};
    var next = firstCodePoint;
    for (final icon in list) {
      if (codePoints.containsKey(icon.name)) {
        mapping[icon.name] = codePoints[icon.name]!;
        continue;
      }
      while (used.contains(next)) {
        next++;
      }
      if (!private(next)) throw StateError('Private Use Area exhausted');
      mapping[icon.name] = next;
      used.add(next++);
    }
    // A square icon em with an integer baseline at every integer pixel size.
    // Fractional ascents (e.g. 7/8 em at 20 px) are rounded by some native
    // font engines, shifting the entire icon by half a pixel.
    final asc = unitsPerEm, desc = 0;
    final glyphs = <_Glyph>[
      _Glyph.fromContours([
        _Contour([
          const _Point(3, 3),
          const _Point(21, 3),
          const _Point(21, 21),
          const _Point(3, 21)
        ]),
        _Contour([
          const _Point(5, 5),
          const _Point(5, 19),
          const _Point(19, 19),
          const _Point(19, 5)
        ])
      ], unitsPerEm, asc),
      _Glyph([])
    ];
    final cmap = <int, int>{32: 1},
        layers = <int, List<(int, int)>>{},
        palette = <int>[];
    // Base glyph IDs precede all layer glyph IDs.
    for (final icon in list) {
      try {
        final outline = monochromeStyle == IconMonochromeStyle.outline;
        final mono = _boundary(
            outline ? (icon._monochromePaints ?? icon._paints) : icon._paints,
            monochrome: true,
            outline: outline);
        if (mono.isEmpty) throw FormatException('Empty monochrome silhouette');
        cmap[mapping[icon.name]!] = glyphs.length;
        glyphs.add(_Glyph.fromContours(mono, unitsPerEm, asc));
      } on FormatException catch (e) {
        throw FormatException('${icon.name}: ${e.message}');
      }
    }
    if (color) {
      final paletteIds = <int, int>{}, layerCache = <String, int>{};
      for (final icon in list) {
        final records = <(int, int)>[];
        for (final paint in icon._paints) {
          final contours = paint.evenOdd ? _boundary([paint]) : paint.contours;
          if (contours.isEmpty) continue;
          final glyph = _Glyph.fromContours(contours, unitsPerEm, asc);
          final key = base64.encode(glyph.encode());
          final id = layerCache.putIfAbsent(key, () {
            glyphs.add(glyph);
            return glyphs.length - 1;
          });
          final paletteId = paletteIds.putIfAbsent(paint.color, () {
            palette.add(paint.color);
            return palette.length - 1;
          });
          records.add((id, paletteId));
        }
        layers[cmap[mapping[icon.name]!]!] = records;
      }
    }
    if (glyphs.length > 65535 || palette.length > 65535)
      throw StateError('TrueType 16-bit count limit exceeded');
    final tables = <String, Uint8List>{};
    final glyf = _Bin(), loca = _Bin(), hmtx = _Bin();
    for (final glyph in glyphs) {
      loca.u32(glyf.length);
      glyf.bytes(glyph.encode());
      glyf.pad4();
      hmtx.u16(unitsPerEm);
      hmtx.i16(glyph.xMin);
    }
    loca.u32(glyf.length);
    tables['glyf'] = glyf.take();
    tables['loca'] = loca.take();
    tables['hmtx'] = hmtx.take();
    final bounds = <int>[
      glyphs.map((g) => g.xMin).reduce(math.min),
      glyphs.map((g) => g.yMin).reduce(math.min),
      glyphs.map((g) => g.xMax).reduce(math.max),
      glyphs.map((g) => g.yMax).reduce(math.max)
    ];
    final head = _Bin()
      ..u32(0x10000)
      ..u32(0x10000)
      ..u32(0)
      ..u32(0x5f0f3cf5)
      ..u16(3)
      ..u16(unitsPerEm);
    // Fixed valid epoch (2024-01-01), reproducible builds.
    for (var i = 0; i < 2; i++) {
      head.u32(0);
      head.u32(3786912000);
    }
    for (final b in bounds) {
      head.i16(b);
    }
    head
      ..u16(0)
      ..u16(8)
      ..i16(2)
      ..i16(1)
      ..i16(0);
    tables['head'] = head.take();
    final hhea = _Bin()
      ..u32(0x10000)
      ..i16(asc)
      ..i16(desc)
      ..i16(0)
      ..u16(unitsPerEm)
      ..i16(bounds[0])
      ..i16(unitsPerEm - bounds[2])
      ..i16(bounds[2])
      ..i16(1)
      ..i16(0)
      ..i16(0);
    for (var i = 0; i < 5; i++) {
      hhea.i16(0);
    }
    hhea.u16(glyphs.length);
    tables['hhea'] = hhea.take();
    final maxp = _Bin()
      ..u32(0x10000)
      ..u16(glyphs.length)
      ..u16(glyphs.map((g) => g.pointCount).reduce(math.max))
      ..u16(glyphs.map((g) => g.contours.length).reduce(math.max))
      ..u16(0)
      ..u16(0)
      ..u16(2);
    for (var i = 0; i < 8; i++) {
      maxp.u16(0);
    }
    tables['maxp'] = maxp.take();
    final os = _Bin()
      ..u16(4)
      ..i16(unitsPerEm)
      ..u16(400)
      ..u16(5)
      ..u16(0);
    for (final v in [
      unitsPerEm ~/ 2,
      unitsPerEm ~/ 2,
      0,
      unitsPerEm ~/ 8,
      unitsPerEm ~/ 2,
      unitsPerEm ~/ 2,
      0,
      unitsPerEm ~/ 3,
      unitsPerEm ~/ 16,
      unitsPerEm ~/ 3,
      0
    ]) {
      os.i16(v);
    }
    os.bytes([5, 0, 0, 0, 0, 0, 0, 0, 0, 0]); // PANOSE pictorial.
    os
      ..u32(0)
      ..u32(1 << 28)
      ..u32(mapping.values.any((v) => v > 0xffff) ? 1 << 26 : 0)
      ..u32(0);
    os.bytes(ascii.encode('DQIL'));
    os
      ..u16(0xc0)
      ..u16(32)
      ..u16(math.min(0xffff, mapping.values.reduce(math.max)))
      ..i16(asc)
      ..i16(desc)
      ..i16(0)
      ..u16(math.max(asc, bounds[3]))
      ..u16(math.max(-desc, -bounds[1]))
      ..u32(0)
      ..u32(0)
      ..i16(unitsPerEm ~/ 2)
      ..i16(asc)
      ..u16(0)
      ..u16(32)
      ..u16(1);
    tables['OS/2'] = os.take();
    tables['cmap'] = _makeCmap(cmap);
    tables['name'] = _makeName(family, copyright);
    final post = _Bin()
      ..u32(0x30000)
      ..u32(0)
      ..i16(-unitsPerEm ~/ 10)
      ..i16(unitsPerEm ~/ 20)
      ..u32(1);
    for (var i = 0; i < 4; i++) {
      post.u32(0);
    }
    tables['post'] = post.take();
    tables['gasp'] = (_Bin()
          ..u16(1)
          ..u16(1)
          ..u16(65535)
          ..u16(10))
        .take();
    if (color) {
      final count = layers.values.fold(0, (a, b) => a + b.length);
      if (count > 65535) throw StateError('COLR v0 layer limit exceeded');
      final colr = _Bin()
        ..u16(0)
        ..u16(layers.length)
        ..u32(14)
        ..u32(14 + layers.length * 6)
        ..u16(count);
      var start = 0;
      for (final e in layers.entries) {
        colr
          ..u16(e.key)
          ..u16(start)
          ..u16(e.value.length);
        start += e.value.length;
      }
      for (final e in layers.values) {
        for (final r in e) {
          colr
            ..u16(r.$1)
            ..u16(r.$2);
        }
      }
      tables['COLR'] = colr.take();
      if (palette.length * 2 > 65535) {
        throw StateError('Two CPAL palettes exceed the color record limit');
      }
      final cpal = _Bin()
        ..u16(0)
        ..u16(palette.length)
        ..u16(2)
        ..u16(palette.length * 2)
        ..u32(16)
        ..u16(0)
        ..u16(palette.length);
      for (final c in [
        ...palette,
        ...palette.map((c) => darkPaletteOverrides[c] ?? _darkColor(c))
      ]) {
        cpal
          ..u8((c >> 8) & 255)
          ..u8((c >> 16) & 255)
          ..u8((c >> 24) & 255)
          ..u8(c & 255);
      }
      tables['CPAL'] = cpal.take();
    }
    final bytes = _sfnt(tables);
    final monochromeTables = Map<String, Uint8List>.of(tables)
      ..remove('COLR')
      ..remove('CPAL');
    monochromeTables['name'] = _makeName('$family Mono', copyright);
    return IconFontBuild._(bytes, _sfnt(monochromeTables),
        Map.unmodifiable(mapping), family, glyphs.length);
  }
}

class _Glyph {
  _Glyph(this.contours);
  factory _Glyph.fromContours(List<_Contour> source, int em, int asc) {
    final result = <List<(int, int)>>[];
    for (final c in source) {
      final points = <(int, int)>[];
      for (final p in c.points) {
        final v = ((p.x * em / 24).round(), (asc - p.y * em / 24).round());
        if (v.$1 < -32768 || v.$1 > 32767 || v.$2 < -32768 || v.$2 > 32767)
          throw FormatException('Outline exceeds TrueType coordinate range');
        if (points.isEmpty || points.last != v) points.add(v);
      }
      if (points.length > 1 && points.first == points.last) points.removeLast();
      // Exact integer collinearity removal after quantization.
      var changed = true;
      while (changed && points.length >= 3) {
        changed = false;
        for (var i = points.length - 1; i >= 0 && points.length >= 3; i--) {
          final a = points[(i - 1 + points.length) % points.length],
              b = points[i],
              c = points[(i + 1) % points.length];
          if ((b.$1 - a.$1) * (c.$2 - b.$2) == (b.$2 - a.$2) * (c.$1 - b.$1) &&
              (b.$1 - a.$1) * (c.$1 - b.$1) + (b.$2 - a.$2) * (c.$2 - b.$2) >=
                  0) {
            points.removeAt(i);
            changed = true;
          }
        }
      }
      if (points.length >= 3) result.add(points);
    }
    final glyph = _Glyph(result);
    if (glyph.pointCount > 65535 || result.length > 32767)
      throw FormatException('Glyph complexity exceeds TrueType limits');
    return glyph;
  }
  final List<List<(int, int)>> contours;
  int get pointCount => contours.fold(0, (a, b) => a + b.length);
  Iterable<(int, int)> get points => contours.expand((c) => c);
  int get xMin => points.isEmpty ? 0 : points.map((p) => p.$1).reduce(math.min);
  int get yMin => points.isEmpty ? 0 : points.map((p) => p.$2).reduce(math.min);
  int get xMax => points.isEmpty ? 0 : points.map((p) => p.$1).reduce(math.max);
  int get yMax => points.isEmpty ? 0 : points.map((p) => p.$2).reduce(math.max);
  Uint8List encode() {
    if (contours.isEmpty) return Uint8List(0);
    final w = _Bin()
      ..i16(contours.length)
      ..i16(xMin)
      ..i16(yMin)
      ..i16(xMax)
      ..i16(yMax);
    var end = -1;
    for (final c in contours) {
      end += c.length;
      w.u16(end);
    }
    w.u16(0);
    final flags = <int>[], xs = _Bin(), ys = _Bin();
    var px = 0, py = 0;
    for (final p in points) {
      final dx = p.$1 - px, dy = p.$2 - py;
      px = p.$1;
      py = p.$2;
      var flag = 1;
      if (dx == 0) {
        flag |= 16;
      } else if (dx.abs() <= 255) {
        flag |= 2;
        if (dx > 0) flag |= 16;
        xs.u8(dx.abs());
      } else {
        xs.i16(dx);
      }
      if (dy == 0) {
        flag |= 32;
      } else if (dy.abs() <= 255) {
        flag |= 4;
        if (dy > 0) flag |= 32;
        ys.u8(dy.abs());
      } else {
        ys.i16(dy);
      }
      flags.add(flag);
    }
    // OVERLAP_SIMPLE on the first point allows overlapping stroke polygons.
    flags[0] |= 64;
    w.bytes(flags);
    w.bytes(xs.take());
    w.bytes(ys.take());
    return w.take();
  }
}

class _Bin {
  final List<int> _data = [];
  int get length => _data.length;
  void u8(int v) {
    _data.add(v & 255);
  }

  void u16(int v) {
    if (v < 0 || v > 65535) throw RangeError('uint16 overflow: $v');
    _data.addAll([(v >> 8) & 255, v & 255]);
  }

  void i16(int v) {
    if (v < -32768 || v > 32767) throw RangeError('int16 overflow: $v');
    u16(v & 65535);
  }

  void u32(int v) {
    _data.addAll([(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]);
  }

  void bytes(Iterable<int> v) {
    _data.addAll(v);
  }

  void pad4() {
    while (length % 4 != 0) {
      u8(0);
    }
  }

  Uint8List take() => Uint8List.fromList(_data);
}

int _checksum(Uint8List bytes) {
  var sum = 0;
  for (var i = 0; i < bytes.length; i += 4) {
    var v = 0;
    for (var j = 0; j < 4; j++) {
      v = v * 256 + (i + j < bytes.length ? bytes[i + j] : 0);
    }
    sum = (sum + v) % 4294967296;
  }
  return sum;
}

Uint8List _sfnt(Map<String, Uint8List> tables) {
  final tags = tables.keys.toList()..sort();
  var power = 1, selector = 0;
  while (power * 2 <= tags.length) {
    power *= 2;
    selector++;
  }
  final header = _Bin()
    ..u32(0x10000)
    ..u16(tags.length)
    ..u16(power * 16)
    ..u16(selector)
    ..u16(tags.length * 16 - power * 16);
  var offset = 12 + tags.length * 16, headOffset = 0;
  for (final tag in tags) {
    final table = tables[tag]!;
    header
      ..bytes(ascii.encode(tag))
      ..u32(_checksum(table))
      ..u32(offset)
      ..u32(table.length);
    if (tag == 'head') headOffset = offset;
    offset += (table.length + 3) & ~3;
  }
  for (final tag in tags) {
    header.bytes(tables[tag]!);
    header.pad4();
  }
  final result = header.take();
  ByteData.sublistView(result).setUint32(headOffset + 8,
      (0xb1b0afba - _checksum(result)) % 4294967296, Endian.big);
  return result;
}

Uint8List _makeCmap(Map<int, int> mappings) {
  final entries = mappings.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final bmp = entries.where((e) => e.key < 65535).toList();
  final n = bmp.length + 1;
  if (16 + n * 8 > 65535) throw StateError('cmap format 4 overflow');
  var power = 1, selector = 0;
  while (power * 2 <= n) {
    power *= 2;
    selector++;
  }
  final four = _Bin()
    ..u16(4)
    ..u16(16 + n * 8)
    ..u16(0)
    ..u16(n * 2)
    ..u16(power * 2)
    ..u16(selector)
    ..u16(n * 2 - power * 2);
  for (final e in bmp) {
    four.u16(e.key);
  }
  four
    ..u16(65535)
    ..u16(0);
  for (final e in bmp) {
    four.u16(e.key);
  }
  four.u16(65535);
  for (final e in bmp) {
    four.u16((e.value - e.key) & 65535);
  }
  four.u16(1);
  for (var i = 0; i < n; i++) {
    four.u16(0);
  }
  final twelve = _Bin()
    ..u16(12)
    ..u16(0)
    ..u32(16 + 12 * entries.length)
    ..u32(0)
    ..u32(entries.length);
  for (final e in entries) {
    twelve
      ..u32(e.key)
      ..u32(e.key)
      ..u32(e.value);
  }
  return (_Bin()
        ..u16(0)
        ..u16(3)
        ..u16(0)
        ..u16(4)
        ..u32(28 + four.length)
        ..u16(3)
        ..u16(1)
        ..u32(28)
        ..u16(3)
        ..u16(10)
        ..u32(28 + four.length)
        ..bytes(four.take())
        ..bytes(twelve.take()))
      .take();
}

Uint8List _makeName(String family, String copyright) {
  final postscript = family.replaceAll(RegExp('[^A-Za-z0-9-]'), '');
  final values = <int, String>{
    0: copyright,
    1: family,
    2: 'Regular',
    3: '$family;1.000',
    4: family,
    5: 'Version 1.000',
    6: postscript.isEmpty ? 'QuillIcons' : postscript,
    13: 'See accompanying icon license and attribution files. Microsoft Fluent portions: MIT.'
  };
  final data = _Bin(), records = _Bin();
  for (final e in values.entries) {
    final b = _Bin();
    for (final unit in e.value.codeUnits) {
      b.u16(unit);
    }
    records
      ..u16(3)
      ..u16(1)
      ..u16(0x409)
      ..u16(e.key)
      ..u16(b.length)
      ..u16(data.length);
    data.bytes(b.take());
  }
  return (_Bin()
        ..u16(0)
        ..u16(values.length)
        ..u16(6 + records.length)
        ..bytes(records.take())
        ..bytes(data.take()))
      .take();
}
