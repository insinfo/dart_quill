@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_icon_font.dart';
import 'package:dart_quill/src/office/document/fonts/truetype.dart' as existing;
import 'package:test/test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">$body</svg>';
IconFontBuild build(String body, {bool color = true}) =>
    IconFontBuilder().build([SvgIcon.parse('test', svg(body))], color: color);
IconImage render(String body, {bool color = true, int size = 48}) {
  final result = build(body);
  return IconFontRasterizer(TrueTypeIconFont(result.bytes), samples: 32)
      .render(result.codePoints['test']!, size: size, color: color);
}

List<int> pixel(IconImage image, int x, int y) => image.pixels
    .sublist((y * image.width + x) * 4, (y * image.width + x) * 4 + 4);

void main() {
  test(
      'valid sfnt checksums and metadata readable by existing independent reader',
      () {
    final result = build('<circle cx="12" cy="12" r="8" fill="#0078D4"/>');
    final font = TrueTypeIconFont(result.bytes),
        other = existing.TrueTypeFont.parse(result.bytes);
    expect(font.hasValidChecksums, isTrue);
    expect(other.unitsPerEm, 8192);
    expect(other.familyName, 'Quill Icons');
    expect(other.glyphIdFor(result.codePoints['test']!),
        font.glyphIdFor(result.codePoints['test']!));
    expect(font.hasColor, isTrue);
    final broken = Uint8List.fromList(result.bytes);
    broken[broken.length - 1] ^= 1;
    expect(TrueTypeIconFont(broken).hasValidChecksums, isFalse);
  });
  test('nonzero and evenodd nested contours have distinct semantics', () {
    const d = 'M2 2H22V22H2Z M7 7H17V17H7Z';
    expect(pixel(render('<path d="$d" fill-rule="evenodd"/>'), 24, 24)[3], 0);
    expect(pixel(render('<path d="$d" fill-rule="nonzero"/>'), 24, 24)[3], 255);
    expect(
        pixel(render('<path d="$d" fill-rule="evenodd"/>', color: false), 24,
            24)[3],
        0);
  });
  test('evenodd overlapping contours become holes, not merely nested winding',
      () {
    const body = '<path fill-rule="evenodd" d="M2 2H15V20H2Z M9 5H22V22H9Z"/>';
    final image = render(body);
    expect(pixel(image, 24, 24)[3], 0);
    expect(pixel(image, 8, 12)[3], 255);
    expect(pixel(image, 40, 32)[3], 255);
  });
  test('white knockout and later paint survive monochrome boundary extraction',
      () {
    const body =
        '<rect x="2" y="2" width="20" height="20" fill="#000000"/><circle cx="12" cy="12" r="7" fill="white"/><rect x="10" y="10" width="4" height="4" fill="#0078D4"/>';
    final image = render(body, color: false);
    expect(pixel(image, 16, 24)[3], 0);
    expect(pixel(image, 24, 24)[3], 255);
    expect(pixel(image, 6, 6)[3], 255);
  });
  test('transparent layer uses source-over compositing', () {
    final image = render(
        '<rect x="2" y="2" width="20" height="20" fill="#ff000080"/><rect x="8" y="8" width="8" height="8" fill="#0000ff80"/>');
    final p = pixel(image, 24, 24);
    expect(p[3], inInclusiveRange(190, 193));
    expect(p[0], inInclusiveRange(83, 87));
    expect(p[2], inInclusiveRange(169, 172));
  });
  test('open strokes, round caps, square caps and dashes', () {
    final round = render(
        '<path d="M6 12H18" stroke="black" stroke-width="4" stroke-linecap="round" fill="none"/>');
    final butt = render(
        '<path d="M6 12H18" stroke="black" stroke-width="4" fill="none"/>');
    final square = render(
        '<path d="M6 12H18" stroke="black" stroke-width="4" stroke-linecap="square" fill="none"/>');
    expect(pixel(round, 9, 24)[3], 255);
    expect(pixel(butt, 9, 24)[3], 0);
    expect(pixel(square, 8, 20)[3], 255);
    final dash = render(
        '<path d="M2 12H22" stroke="black" stroke-width="2" stroke-dasharray="3 3" fill="none"/>');
    expect(pixel(dash, 6, 24)[3], 255);
    expect(pixel(dash, 14, 24)[3], 0);
  });
  test('negative dash offset equals equivalent positive phase', () {
    String body(int offset) =>
        '<path d="M2 12H22" stroke="black" stroke-width="2" stroke-dasharray="3 3" stroke-dashoffset="$offset" fill="none"/>';
    expect(render(body(-2)).pixels, orderedEquals(render(body(4)).pixels));
  });
  test('curves, relative paths, implicit pairs and compact arc flags', () {
    final image = render('<path d="m4 12 a8 8 0 0116 0 a8 8 0 01-16 0z"/>');
    expect(pixel(image, 24, 24)[3], 255);
    expect(pixel(image, 2, 2)[3], 0);
    final result = build(
        '<path d="M2 12c0-8 6-8 10 0s10 8 10 0L20 20Q12 16 8 20T2 12z"/>');
    expect(TrueTypeIconFont(result.bytes).hasValidChecksums, isTrue);
  });
  test('transform inheritance and stroke scaling', () {
    final a = render(
        '<g transform="translate(4 4) scale(2)"><rect width="8" height="8" fill="#0078D4"/></g>');
    final b =
        render('<rect x="4" y="4" width="16" height="16" fill="#0078D4"/>');
    expect(a.pixels, orderedEquals(b.pixels));
  });
  test('unsupported and malformed SVG fails loudly', () {
    for (final body in [
      '<image href="x"/>',
      '<text>Hello</text>',
      '<path d="M1 1L"/>',
      '<path d="M1 1R2 2"/>',
      '<g opacity=".5"><rect width="10" height="10"/></g>',
      '<path d="M1 1H20V20Z" fill="url(#gradient)"/>',
      '<path d="M1 1A4 4 0 2 1 5 5"/>',
      '<rect width="-1" height="2"/>'
    ]) {
      expect(() => SvgIcon.parse('bad', svg(body)), throwsFormatException,
          reason: body);
    }
    expect(
        () => SvgIcon.parse(
            'bad', '<svg viewBox="0 0 24 24"><path d="M0 0H5V5Z"/>'),
        throwsFormatException);
  });
  test('stable allocations, reserved names and supplementary cmap12', () {
    SvgIcon icon(String name) =>
        SvgIcon.parse(name, svg('<circle cx="12" cy="12" r="5"/>'));
    final result = IconFontBuilder().build([icon('a'), icon('b')],
        codePoints: {'a': 0xf0000, 'retired': 0xe000});
    expect(result.codePoints['a'], 0xf0000);
    expect(result.codePoints['b'], 0xe001);
    final font = TrueTypeIconFont(result.bytes);
    expect(font.glyphIdFor(0xf0000), greaterThan(0));
    expect(
        () => IconFontBuilder()
            .build([icon('a')], codePoints: {'a': 0xe000, 'b': 0xe000}),
        throwsArgumentError);
  });
  test('builds are deterministic and color can be omitted', () {
    const body = '<rect x="3" y="3" width="18" height="18" fill="#0078D4"/>';
    expect(build(body).bytes, orderedEquals(build(body).bytes));
    final mono = build(body, color: false);
    expect(TrueTypeIconFont(mono.bytes).hasColor, isFalse);
  });
  test('TrueType quadratic curves and composite outlines from real Inter font',
      () {
    final font = TrueTypeIconFont(
        File('test/assets/fonts/Inter-Regular.ttf').readAsBytesSync());
    final raster = IconFontRasterizer(font);
    for (final codePoint in ['A', 'O', 'é', 'Å'].map((s) => s.runes.first)) {
      final image = raster.render(codePoint, size: 64);
      expect(
          [for (var i = 3; i < image.pixels.length; i += 4) image.pixels[i]]
              .reduce((a, b) => a + b),
          greaterThan(10000));
    }
  });
  test('truncated/malformed fonts are rejected', () {
    final bytes = build('<rect x="3" y="3" width="18" height="18"/>').bytes;
    for (final length in [0, 4, 12, bytes.length ~/ 2]) {
      expect(() => TrueTypeIconFont(Uint8List.sublistView(bytes, 0, length)),
          throwsFormatException);
    }
  });
  test('PNG CRCs, zlib stream and RGBA pixels round trip with SDK zlib', () {
    final image = IconImage(29, 19, background: 0);
    for (var i = 0; i < image.pixels.length; i++) {
      image.pixels[i] = (i * 37 + (i ~/ 11)) & 255;
    }
    final bytes = image.toPng(), view = ByteData.sublistView(bytes);
    expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    final compressed = <int>[];
    var pos = 8;
    while (pos < bytes.length) {
      final len = view.getUint32(pos),
          type = ascii.decode(bytes.sublist(pos + 4, pos + 8));
      final body = bytes.sublist(pos + 4, pos + 8 + len);
      var crc = 0xffffffff;
      for (final b in body) {
        crc ^= b;
        for (var j = 0; j < 8; j++) {
          crc = (crc >> 1) ^ ((crc & 1) != 0 ? 0xedb88320 : 0);
        }
      }
      expect(view.getUint32(pos + 8 + len), (crc ^ 0xffffffff) & 0xffffffff);
      if (type == 'IDAT')
        compressed.addAll(bytes.sublist(pos + 8, pos + 8 + len));
      pos += 12 + len;
    }
    final raw = zlib.decode(compressed),
        stride = image.width * 4,
        reconstructed = <int>[];
    for (var y = 0; y < image.height; y++) {
      expect(raw[y * (stride + 1)], 1);
      for (var x = 0; x < stride; x++) {
        reconstructed.add((raw[y * (stride + 1) + 1 + x] +
                (x >= 4 ? reconstructed[y * stride + x - 4] : 0)) &
            255);
      }
    }
    expect(reconstructed, orderedEquals(image.pixels));
  });
  test('grid validates input and renders each requested icon', () {
    final result = build('<circle cx="12" cy="12" r="8"/>'),
        font = TrueTypeIconFont(result.bytes);
    final raster = IconFontRasterizer(font), cp = result.codePoints['test']!;
    expect(() => raster.grid([cp], labels: []), throwsArgumentError);
    expect(() => raster.render(cp, size: 0), throwsArgumentError);
    final grid = raster.grid([cp, cp], columns: 2, iconSize: 24);
    expect(grid.width, greaterThan(grid.height));
    expect(grid.toPng().length, greaterThan(100));
  });
  test('standalone monochrome font has independent family and valid tables',
      () {
    final result = build('<circle cx="12" cy="12" r="8" fill="#0078D4"/>');
    final mono = TrueTypeIconFont(result.monochromeBytes);
    expect(mono.hasColor, isFalse);
    expect(mono.hasValidChecksums, isTrue);
    expect(existing.TrueTypeFont.parse(result.monochromeBytes).familyName,
        'Quill Icons Mono');
    expect(result.css(monochrome: true), contains('quill-icons-mono.ttf'));
    expect(result.css(monochrome: true), contains('Quill Icons Mono'));
  });
  test('all delivered icons render with ink and clear outer margins', () {
    final bytes = File('assets/icones2/font/quill-icons.ttf').readAsBytesSync();
    final font = TrueTypeIconFont(bytes);
    final mapping = (jsonDecode(
            File('assets/icones2/font/codepoints.json').readAsStringSync())
        as Map)['codePoints'] as Map;
    final manifest =
        jsonDecode(File('assets/icones2/manifest.json').readAsStringSync())
            as Map;
    final raster = IconFontRasterizer(font);
    expect(font.hasValidChecksums, isTrue);
    expect(mapping.length, (manifest['icons'] as List).length);
    for (final entry in manifest['icons'] as List) {
      final name = entry['id'] as String;
      final cp = mapping[name] as int;
      expect(font.glyphIdFor(cp), greaterThan(0), reason: name);
      for (final color in [true, false]) {
        final image = raster.render(cp, size: 24, color: color);
        var ink = 0;
        for (var y = 0; y < 24; y++) {
          for (var x = 0; x < 24; x++) {
            final alpha = image.pixels[(y * 24 + x) * 4 + 3];
            ink += alpha;
            if (x == 0 || y == 0 || x == 23 || y == 23) {
              expect(alpha, 0, reason: '$name: clipped edge at ($x,$y)');
            }
          }
        }
        expect(ink, greaterThan(255), reason: '$name: empty glyph');
      }
    }
  });
  test('outline fills occlude rear edges without filling object interiors', () {
    const back =
        '<rect x="3.5" y="3.5" width="11" height="11" fill="#E8EDF2" stroke="#3B3B3B" stroke-width="1.35"/>';
    const front =
        '<rect x="9.5" y="9.5" width="11" height="11" fill="#D4E8FA" stroke="#0078D4" stroke-width="1.35"/>';
    final a = render('$back$front', color: false),
        b = render('$front$back', color: false);
    expect(pixel(a, 24, 24)[3], 0, reason: 'front object must be hollow');
    expect(pixel(b, 24, 24)[3], 0, reason: 'back object must be hollow');
    expect(pixel(a, 29, 24)[3], 0,
        reason: 'occluded rear edge must not show through');
    expect(pixel(b, 29, 24)[3], greaterThan(240),
        reason: 'front edge must remain visible');
    expect(a.pixels, isNot(orderedEquals(b.pixels)));
    expect(pixel(render('$back$front'), 24, 24)[3], 255,
        reason: 'color fills must be preserved');
    final solid = IconFontBuilder().build(
        [SvgIcon.parse('test', svg('$back$front'))],
        monochromeStyle: IconMonochromeStyle.silhouette);
    final image = IconFontRasterizer(TrueTypeIconFont(solid.bytes))
        .render(solid.codePoints['test']!, color: false);
    expect(pixel(image, 24, 24)[3], 255,
        reason: 'silhouette is explicit opt-in');
  });
  test(
      'delivered arrange front/back have distinct occlusion and hollow centers',
      () {
    final font = TrueTypeIconFont(
        File('assets/icones2/font/quill-icons-mono.ttf').readAsBytesSync());
    final map = (jsonDecode(
            File('assets/icones2/font/codepoints.json').readAsStringSync())
        as Map)['codePoints'] as Map;
    final light = IconFontRasterizer(font),
        dark = IconFontRasterizer(font, theme: IconTheme.dark);
    for (final size in [16, 20, 24, 32, 48]) {
      final a = light.render(map['arrange-front'] as int, size: size),
          b = light.render(map['arrange-back'] as int, size: size);
      expect(pixel(a, size ~/ 2, size ~/ 2)[3], 0);
      expect(pixel(b, size ~/ 2, size ~/ 2)[3], 0);
      expect(a.pixels, isNot(orderedEquals(b.pixels)), reason: '$size px');
      final d = dark.render(map['arrange-front'] as int, size: size);
      expect(
          [for (var i = 3; i < a.pixels.length; i += 4) a.pixels[i]],
          orderedEquals(
              [for (var i = 3; i < d.pixels.length; i += 4) d.pixels[i]]));
    }
  });
  test('monochrome override changes only base outlines, never color layers',
      () {
    final result = IconFontBuilder().build([
      SvgIcon.parse('test',
          svg('<rect x="3" y="3" width="18" height="18" fill="#0078D4"/>'),
          monochromeSvg: svg(
              '<rect x="3" y="3" width="18" height="18" fill="none" stroke="black" stroke-width="1.35"/>'))
    ]);
    final raster = IconFontRasterizer(TrueTypeIconFont(result.bytes));
    final cp = result.codePoints['test']!;
    expect(pixel(raster.render(cp, color: false), 24, 24)[3], 0);
    expect(pixel(raster.render(cp), 24, 24), [0, 120, 212, 255]);
  });
  test(
      'two CPAL palettes, dark ink, custom overrides and themed grid backgrounds',
      () {
    final result =
        IconFontBuilder(darkPaletteOverrides: {0x0078d4ff: 0x80caffff}).build([
      SvgIcon.parse('test',
          svg('<rect x="3" y="3" width="18" height="18" fill="#0078D4"/>'))
    ]);
    final font = TrueTypeIconFont(result.bytes),
        dark = IconFontRasterizer(TrueTypeIconFont(result.bytes),
            theme: IconTheme.dark),
        cp = result.codePoints['test']!;
    expect(font.paletteCount, 2);
    expect(font.hasValidChecksums, isTrue);
    expect(pixel(dark.render(cp), 24, 24), [128, 202, 255, 255]);
    expect(pixel(dark.render(cp, color: false), 24, 24), [230, 233, 239, 255]);
    expect(pixel(dark.grid([cp], columns: 1), 0, 0), [32, 36, 43, 255]);
    expect(pixel(IconFontRasterizer(font).grid([cp], columns: 1), 0, 0),
        [255, 255, 255, 255]);
    expect(result.css(), contains('base-palette:1'));
    expect(result.css(), contains('data-qi-theme="dark"'));
    expect(result.css(), contains('prefers-color-scheme:dark'));
  });
}
