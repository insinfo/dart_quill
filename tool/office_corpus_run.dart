/// Roda `office_corpus_check.dart` sobre uma pasta de documentos e resume.
///
/// ```sh
/// dart run tool/office_corpus_run.dart resources/modelos_licitacao \
///     [--out relatorio.jsonl] [--jobs 6]
/// ```
///
/// Compila o verificador uma vez (`dart compile exe`) e processa cada
/// arquivo num processo próprio, com tempo-limite: um documento que trave
/// ou derrube o processo aparece no relatório em vez de parar o lote.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('uso: office_corpus_run.dart <pasta> [--out f.jsonl] [--jobs N]');
    exitCode = 64;
    return;
  }
  final root = Directory(args.first);
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final out = File(option('--out') ?? 'office_corpus_report.jsonl');
  final jobs = int.tryParse(option('--jobs') ?? '') ?? Platform.numberOfProcessors;
  final files = root
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => RegExp(r'\.(docx|doc|dotx)$', caseSensitive: false)
          .hasMatch(f.path))
      .map((f) => f.path)
      .toList()
    ..sort();

  final exe = '${Directory.systemTemp.createTempSync('dq_corpus').path}/check';
  final compile = await Process.run(Platform.resolvedExecutable,
      ['compile', 'exe', 'tool/office_corpus_check.dart', '-o', exe]);
  if (compile.exitCode != 0) {
    stderr.write(compile.stderr);
    exitCode = 1;
    return;
  }

  final results = <Map<String, dynamic>>[];
  var next = 0;
  Future<void> worker() async {
    while (next < files.length) {
      final file = files[next++];
      Map<String, dynamic> result;
      try {
        final process = await Process.run(exe, [file])
            .timeout(const Duration(minutes: 5));
        final line = const LineSplitter()
            .convert('${process.stdout}')
            .lastWhere((l) => l.startsWith('{'), orElse: () => '');
        result = line.isEmpty
            ? {
                'file': file,
                'errors': ['falha: saída ${process.exitCode} ${process.stderr}'],
              }
            : jsonDecode(line) as Map<String, dynamic>;
      } on TimeoutException {
        result = {
          'file': file,
          'errors': ['tempo-limite de 5 min'],
        };
      }
      results.add(result);
    }
  }

  await Future.wait([for (var i = 0; i < jobs; i++) worker()]);
  results.sort((a, b) => '${a['file']}'.compareTo('${b['file']}'));
  out.writeAsStringSync(results.map(jsonEncode).join('\n'));

  final failed = results.where((r) => (r['errors'] as List).isNotEmpty);
  final textDiff = results.where((r) => r['textMatch'] == false);
  // `Pages` do app.xml só serve de referência quando é plausível: 1 costuma
  // ser valor nunca atualizado, e > 5000 caracteres/página é cache velho.
  final comparable = results.where((r) {
    final pages = r['wordPages'];
    return pages is int &&
        pages >= 2 &&
        r['pages'] is int &&
        (r['textChars'] as int) / pages < 5000;
  }).toList();
  final exact = comparable.where((r) => r['pages'] == r['wordPages']).length;
  final near = comparable
      .where((r) => ((r['pages'] as int) - (r['wordPages'] as int)).abs() <= 1)
      .length;
  stdout
    ..writeln('documentos: ${results.length}')
    ..writeln('com erro: ${failed.length}')
    ..writeln('texto diferente do document.xml: ${textDiff.length}')
    ..writeln('páginas iguais às do Word: $exact de ${comparable.length} '
        '(±1 página: $near)')
    ..writeln('relatório: ${out.path}');
  for (final r in failed) {
    stdout.writeln('  ${r['file']}: ${(r['errors'] as List).join(' | ')}');
  }
}
