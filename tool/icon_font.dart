/// Build a TrueType icon font or render an existing one; Dart SDK only.
import 'dart:convert';
import 'dart:io';

import '../lib/dart_quill_icon_font.dart';

void main(List<String> args) {
  try {
    if (args.isEmpty || args.contains('--help')) {
      stdout.write(_help);
      return;
    }
    final command = args.first;
    final options = <String, String>{};
    for (var i = 1; i < args.length; i++) {
      if (!args[i].startsWith('--') || i + 1 >= args.length)
        throw ArgumentError('Options require a value: ${args[i]}');
      final key = args[i].substring(2);
      if (options.containsKey(key))
        throw ArgumentError('Repeated option --$key');
      options[key] = args[++i];
    }
    final allowed = command == 'build'
        ? {
            'input',
            'out',
            'family',
            'mapping',
            'samples',
            'size',
            'columns',
            'tolerance',
            'theme',
            'mono-style'
          }
        : {
            'font',
            'out',
            'mapping',
            'samples',
            'size',
            'columns',
            'color',
            'theme'
          };
    for (final key in options.keys) {
      if (!allowed.contains(key)) throw ArgumentError('Unknown option --$key');
    }
    if (command == 'build') {
      _build(options);
    } else if (command == 'render') {
      _render(options);
    } else {
      throw ArgumentError('Unknown command $command');
    }
  } catch (e) {
    stderr.writeln('icon_font: $e');
    exitCode = 1;
  }
}

IconTheme _theme(Map<String, String> o) => switch (o['theme'] ?? 'light') {
      'light' => IconTheme.light,
      'dark' => IconTheme.dark,
      final value =>
        throw ArgumentError('Invalid --theme $value; use light or dark'),
    };

Map<String, int> _readMapping(File file) {
  final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final mapping = (data['codePoints'] ?? data) as Map<String, dynamic>;
  return mapping.map((key, value) => MapEntry(
      key,
      value is int
          ? value
          : int.parse((value as String).replaceFirst('U+', ''), radix: 16)));
}

void _build(Map<String, String> o) {
  final input = Directory(o['input'] ?? 'assets/icones2'),
      out = Directory(o['out'] ?? 'assets/icones2/font');
  if (!input.existsSync())
    throw ArgumentError('Input directory does not exist');
  final manifest = File('${input.path}/manifest.json');
  final sources = <String, String>{};
  final monoSources = <String, String>{};
  final selectedTheme = _theme(o);
  final monoStyle = switch (o['mono-style'] ?? 'outline') {
    'outline' => IconMonochromeStyle.outline,
    'silhouette' => IconMonochromeStyle.silhouette,
    final value => throw ArgumentError('Invalid --mono-style $value'),
  };
  if (manifest.existsSync()) {
    final data =
        jsonDecode(manifest.readAsStringSync()) as Map<String, dynamic>;
    for (final entry in data['icons'] as List) {
      final name = (entry['id'] ?? entry['name']) as String,
          file = entry['file'] as String;
      if (file.startsWith('/') || file.split(RegExp(r'[/\\]')).contains('..'))
        throw FormatException('Unsafe manifest path $file');
      if (sources.containsKey(name))
        throw FormatException('Duplicate icon $name');
      sources[name] = File('${input.path}/$file').readAsStringSync();
      final monoFile = entry['monochromeFile'] as String?;
      if (monoFile != null) {
        if (monoFile.startsWith('/') ||
            monoFile.split(RegExp(r'[/\\]')).contains('..')) {
          throw FormatException('Unsafe monochrome path $monoFile');
        }
        monoSources[name] = File('${input.path}/$monoFile').readAsStringSync();
      }
    }
  } else {
    for (final file in input
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.svg'))) {
      final name =
          file.uri.pathSegments.last.replaceFirst(RegExp(r'\.svg$'), '');
      sources[name] = file.readAsStringSync();
    }
  }
  final oldMap = File(o['mapping'] ?? '${out.path}/codepoints.json');
  final previous = oldMap.existsSync() ? _readMapping(oldMap) : <String, int>{};
  final watch = Stopwatch()..start();
  final icons = sources.entries
      .map((e) => SvgIcon.parse(e.key, e.value,
          monochromeSvg: monoSources[e.key],
          tolerance: double.parse(o['tolerance'] ?? '.002')))
      .toList();
  stdout.writeln('Parsed ${icons.length} SVGs. Building outlines…');
  final family = o['family'] ?? 'Quill Icons';
  final builder = IconFontBuilder(family: family);
  final result =
      builder.build(icons, codePoints: previous, monochromeStyle: monoStyle);
  final font = TrueTypeIconFont(result.bytes);
  if (!font.hasValidChecksums)
    throw StateError('Generated font checksum mismatch');
  final outputs = <String, List<int>>{
    'quill-icons.ttf': result.bytes,
    'quill-icons-mono.ttf': result.monochromeBytes,
    'quill-icons.css': utf8.encode(result.css()),
    'quill-icons-mono.css': utf8.encode(result.css(monochrome: true)),
    'preview.html': utf8.encode(_preview(result)),
  };
  final entries = result.codePoints.entries.toList();
  final cp = entries.map((e) => e.value).toList(),
      labels = entries.map((e) => e.key).toList();
  final raster = IconFontRasterizer(font,
      samples: int.parse(o['samples'] ?? '16'), theme: selectedTheme);
  final size = int.parse(o['size'] ?? '48'),
      columns = int.parse(o['columns'] ?? '10');
  outputs['grid-color.png'] =
      raster.grid(cp, labels: labels, iconSize: size, columns: columns).toPng();
  outputs['grid-mono.png'] = raster
      .grid(cp, labels: labels, iconSize: size, columns: columns, color: false)
      .toPng();
  for (final theme in IconTheme.values) {
    final themed =
        IconFontRasterizer(font, samples: raster.samples, theme: theme);
    for (final color in [true, false]) {
      final kind = color ? 'color' : 'mono';
      outputs['grid-$kind-${theme.name}.png'] = theme == selectedTheme
          ? outputs['grid-$kind.png']!
          : themed
              .grid(cp,
                  labels: labels,
                  iconSize: size,
                  columns: columns,
                  color: color)
              .toPng();
    }
  }
  // Preserve retired allocations so a later build never silently reuses them.
  final allMappings = <String, int>{...previous, ...result.codePoints};
  outputs['codepoints.json'] = utf8.encode(
      '${const JsonEncoder.withIndent('  ').convert({
        'family': family,
        'codePoints': allMappings,
        'active': labels
      })}\n');
  final report = {
    'icons': icons.length,
    'glyphs': result.glyphCount,
    'bytes': result.bytes.length,
    'unitsPerEm': font.unitsPerEm,
    'svgTolerance': icons.first.tolerance,
    'samples': raster.samples,
    'theme': selectedTheme.name,
    'monochromeStyle': monoStyle.name,
    'monochromeOverrides': monoSources.keys.toList()..sort(),
    'palettes': font.paletteCount,
    'checksums': font.hasValidChecksums,
    'tables': 'TrueType + COLR v0 / CPAL v0',
    'seconds': watch.elapsedMilliseconds / 1000
  };
  outputs['build-report.json'] =
      utf8.encode('${const JsonEncoder.withIndent('  ').convert(report)}\n');
  final licenses = Directory('${input.path}/licencas');
  if (licenses.existsSync()) {
    for (final file
        in licenses.listSync(followLinks: false).whereType<File>()) {
      outputs['licencas/${file.uri.pathSegments.last}'] =
          file.readAsBytesSync();
    }
  }
  // Complete conversion and rasterization before replacing any output.
  // Individual files are replaced via a temporary file on the same volume.
  for (final entry in outputs.entries) {
    final target = File('${out.path}/${entry.key}');
    target.parent.createSync(recursive: true);
    final staging = target.parent.createTempSync('.icon-font-');
    try {
      final temporary = File('${staging.path}/output');
      temporary.writeAsBytesSync(entry.value, flush: true);
      temporary.renameSync(target.path);
    } finally {
      staging.deleteSync(recursive: true);
    }
  }
  stdout.writeln(jsonEncode(report));
}

void _render(Map<String, String> o) {
  final path = o['font'];
  if (path == null) throw ArgumentError('render requires --font');
  final font = TrueTypeIconFont(File(path).readAsBytesSync());
  final mappingPath = o['mapping'];
  final mapping =
      mappingPath == null ? <String, int>{} : _readMapping(File(mappingPath));
  final active =
      mapping.entries.where((e) => font.glyphIdFor(e.value) != 0).toList();
  final cp = active.isEmpty
      ? font.codePoints.where((c) => c != 32).toList()
      : active.map((e) => e.value).toList();
  final image = IconFontRasterizer(font,
          samples: int.parse(o['samples'] ?? '16'), theme: _theme(o))
      .grid(cp,
          labels: active.isEmpty ? null : active.map((e) => e.key).toList(),
          iconSize: int.parse(o['size'] ?? '48'),
          columns: int.parse(o['columns'] ?? '10'),
          color: o['color'] != 'false');
  final target = File(o['out'] ?? 'icon-grid.png');
  target.parent.createSync(recursive: true);
  target.writeAsBytesSync(image.toPng());
  stdout.writeln(
      '${cp.length} glyphs → ${target.path} (${image.width} × ${image.height})');
}

const _help = '''Dart SVG → TrueType / TrueType → PNG (no package dependencies)

  dart run tool/icon_font.dart build [--input assets/icones2] [--out assets/icones2/font]
      [--family "Quill Icons"] [--mapping codepoints.json] [--tolerance .002]
      [--size 48] [--columns 10] [--samples 16] [--theme light|dark] [--mono-style outline|silhouette]
  dart run tool/icon_font.dart render --font font.ttf --out grid.png
      [--mapping codepoints.json] [--size 48] [--columns 10] [--samples 16] [--color false] [--theme light|dark]

A manifest.json selects the individual SVGs (catalog sheets are excluded).
Existing codepoints.json allocations are preserved automatically.
''';

String _preview(IconFontBuild result) {
  const escape = HtmlEscape();
  final cards = result.codePoints.entries
      .map((e) =>
          '<article data-name="${escape.convert(e.key)}"><span class="qim qim-${e.key}" aria-hidden="true"></span><b>${escape.convert(e.key)}</b><small>U+${e.value.toRadixString(16).toUpperCase()}</small></article>')
      .join();
  return '''<!doctype html><html lang="pt-BR" data-qi-theme="light"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Ícones Quill</title><style>
${result.css(classPrefix: 'qic')}
${result.css(monochrome: true, classPrefix: 'qim')}
:root{--page:#fff;--ink:#3b3b3b;--line:#d6dce4;--size:32px;color-scheme:light}
:root[data-qi-theme=dark]{--page:#20242b;--ink:#e6e9ef;--line:#46505e;color-scheme:dark}
@media(prefers-color-scheme:dark){:root[data-qi-theme=auto]{--page:#20242b;--ink:#e6e9ef;--line:#46505e;color-scheme:dark}}
body{margin:24px;background:var(--page);color:var(--ink);font:14px system-ui}header{position:sticky;top:0;background:var(--page);padding:12px 0;border-bottom:1px solid var(--line)}h1{font-size:24px;margin:0 0 16px}.controls{display:flex;gap:18px;flex-wrap:wrap}select,input{font:inherit;padding:7px}label{display:flex;align-items:center;gap:6px}.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(160px,1fr));gap:12px;padding-top:20px}article{display:flex;align-items:center;flex-direction:column;gap:12px;padding:20px 6px;border:1px solid var(--line);border-radius:7px}article span{font-size:var(--size);min-height:48px;display:flex;align-items:center}b{font-size:12px;font-weight:500}small{opacity:.7}[hidden]{display:none}
</style><header><h1>Ícones Quill · ${result.codePoints.length}</h1><div class="controls">
<label>Tema <select id="theme"><option value="light">Claro</option><option value="dark">Escuro</option><option value="auto">Sistema</option></select></label>
<label>Estilo <select id="variant"><option value="qim">Monocromático · contorno</option><option value="qic">Colorido</option></select></label>
<label>Tamanho <select id="size"><option>16</option><option>20</option><option>24</option><option selected>32</option><option>48</option></select> px</label>
<label>Buscar <input id="search" type="search" placeholder="Nome do ícone"></label>
</div></header><main class="grid">$cards</main><script>
document.querySelector('#theme').onchange=e=>document.documentElement.dataset.qiTheme=e.target.value;
document.querySelector('#size').onchange=e=>document.documentElement.style.setProperty('--size',e.target.value+'px');
document.querySelector('#variant').onchange=e=>document.querySelectorAll('article').forEach(a=>a.querySelector('span').className=e.target.value+' '+e.target.value+'-'+a.dataset.name);
document.querySelector('#search').oninput=e=>document.querySelectorAll('article').forEach(a=>a.hidden=!a.dataset.name.includes(e.target.value.toLowerCase()));
</script></html>''';
}
