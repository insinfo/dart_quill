import 'dart:io';
import '../../lib/dart_quill_icon_font.dart';

/// Run with: dart example/icon_font/main.dart [output-directory]
void main(List<String> args) {
  final output = args.isEmpty
      ? Directory.systemTemp.createTempSync('dart-icon-font-')
      : Directory(args.first)
    ..createSync(recursive: true);
  final icons = [
    SvgIcon.parse('check',
        '<svg viewBox="0 0 24 24"><path d="M4 12L10 18L20 5" fill="none" stroke="#107C41" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>'),
    SvgIcon.parse('ring',
        '<svg viewBox="0 0 24 24"><path fill="#0078D4" fill-rule="evenodd" d="M12 2A10 10 0 1 1 12 22A10 10 0 1 1 12 2Z M12 6A6 6 0 1 1 12 18A6 6 0 1 1 12 6Z"/></svg>'),
  ];
  final result = IconFontBuilder(family: 'Dart Example Icons').build(icons);
  File('${output.path}/icons.ttf').writeAsBytesSync(result.bytes);
  File('${output.path}/icons-mono.ttf')
      .writeAsBytesSync(result.monochromeBytes);
  final raster =
      IconFontRasterizer(TrueTypeIconFont(result.bytes), samples: 32);
  final image = raster.grid(result.codePoints.values.toList(),
      labels: result.codePoints.keys.toList(), columns: 2, iconSize: 96);
  File('${output.path}/grid.png').writeAsBytesSync(image.toPng());
  stdout.writeln('TrueType + PNG: ${output.path}');
}
