part of 'icon_font.dart';

/// Palettes in generated fonts: 0 = light, 1 = dark. The monochrome geometry
/// is shared; theme changes its ink/background, never its holes or contours.
enum IconTheme {
  light,
  dark;

  int get foreground => this == light ? 0x3b3b3bff : 0xe6e9efff;
  int get background => this == light ? 0xffffffff : 0x20242bff;
  int get muted => this == light ? 0x7b8590ff : 0xaab4c3ff;
}

// Derive a separate dark palette, retaining hue and alpha. Neutral ink becomes
// light ink, paper becomes the dark surface, pale fills become subdued colors.
// This is a palette preparation policy, not a bitmap invert operation.
int _darkColor(int rgba) {
  final r = ((rgba >> 24) & 255) / 255;
  final g = ((rgba >> 16) & 255) / 255;
  final b = ((rgba >> 8) & 255) / 255;
  final max = math.max(r, math.max(g, b));
  final min = math.min(r, math.min(g, b));
  final delta = max - min, lightness = (max + min) / 2;
  final alpha = rgba & 255;
  if (delta < .12) {
    final color = lightness < .45
        ? IconTheme.dark.foreground
        : lightness < .78
            ? IconTheme.dark.muted
            : IconTheme.dark.background;
    return (color & 0xffffff00) | alpha;
  }
  var hue = max == r
      ? ((g - b) / delta) % 6
      : max == g
          ? (b - r) / delta + 2
          : (r - g) / delta + 4;
  hue = ((hue / 6) + 1) % 1;
  final saturation = delta / (1 - (2 * lightness - 1).abs());
  final pale = lightness > .72;
  final l = pale ? .26 : math.max(.68, lightness);
  final s = pale ? math.min(saturation, .55) : saturation;
  final c = (1 - (2 * l - 1).abs()) * s;
  final x = c * (1 - ((hue * 6) % 2 - 1).abs()), m = l - c / 2;
  final (rr, gg, bb) = switch ((hue * 6).floor()) {
    0 => (c, x, 0.0),
    1 => (x, c, 0.0),
    2 => (0.0, c, x),
    3 => (0.0, x, c),
    4 => (x, 0.0, c),
    _ => (c, 0.0, x),
  };
  return (((rr + m) * 255).round() << 24) |
      (((gg + m) * 255).round() << 16) |
      (((bb + m) * 255).round() << 8) |
      alpha;
}
