import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';

// Nenhuma fonte é versionada no repositório: o teste de PDF usa a Arial do
// sistema quando existe (macOS) e é pulado caso contrário.
const _systemArial = '/System/Library/Fonts/Supplemental/Arial.ttf';
const _systemArialBold = '/System/Library/Fonts/Supplemental/Arial Bold.ttf';

void main() {
  group('OfficeFontPolicy', () {
    const policy = OfficeFontPolicy(
      allowedFamilies: {'Arial', 'Calibri', 'Inter'},
      aliases: {'arimo': 'Arial', 'helvetica': 'Arial', 'calibri light': 'Calibri'},
    );

    test('normaliza nomes CSS e aplica apelidos', () {
      expect(policy.resolve('"Arial", sans-serif'), 'Arial');
      expect(policy.resolve('Arimo'), 'Arial');
      expect(policy.resolve('Calibri Light'), 'Calibri');
      expect(policy.resolve('inter'), 'inter');
    });

    test('família fora da política sem fallback devolve null', () {
      expect(policy.resolve('Comic Sans MS'), isNull);
      expect(policy.resolve(''), isNull);
    });

    test('com fallback, família proibida vira a substituta', () {
      const withFallback = OfficeFontPolicy(
          allowedFamilies: {'Arial'}, fallbackFamily: 'Arial');
      expect(withFallback.resolve('Comic Sans MS'), 'Arial');
    });
  });

  group('officeFontLoaderFromSources', () {
    final regular = Uint8List.fromList([1]);
    final bold = Uint8List.fromList([2]);
    final carlito = Uint8List.fromList([3]);
    late List<String> fetched;
    late OfficeFontLoader loader;

    setUp(() {
      fetched = [];
      loader = officeFontLoaderFromSources(
        {
          'Arial': const OfficeFontSources(
              regular: 'arial.ttf', bold: 'arial-bold.ttf'),
          'Carlito': const OfficeFontSources(regular: 'carlito.ttf'),
        },
        fetch: (source) {
          fetched.add(source);
          return switch (source) {
            'arial.ttf' => regular,
            'arial-bold.ttf' => bold,
            'carlito.ttf' => carlito,
            _ => null,
          };
        },
        policy: const OfficeFontPolicy(aliases: {'helvetica': 'Arial'}),
      );
    });

    test('escolhe o arquivo da variante e busca cada arquivo uma vez',
        () async {
      expect(
          await loader(const OfficeFontRequest(
              family: 'Arial', bold: true, italic: false)),
          bold);
      expect(
          await loader(const OfficeFontRequest(
              family: 'Helvetica', bold: true, italic: false)),
          bold);
      // Itálico ausente no catálogo cai no regular.
      expect(
          await loader(const OfficeFontRequest(
              family: 'Arial', bold: false, italic: true)),
          regular);
      expect(fetched, ['arial-bold.ttf', 'arial.ttf']);
    });

    test('usa o apelido metricamente compatível do pedido', () async {
      final bytes = await loader(const OfficeFontRequest(
          family: 'Calibri',
          bold: false,
          italic: false,
          aliases: ['calibri', 'carlito']));
      expect(bytes, carlito);
    });

    test('família desconhecida sem fallback devolve null', () async {
      expect(
          await loader(const OfficeFontRequest(
              family: 'Wingdings', bold: false, italic: false)),
          isNull);
    });
  });

  test('cadeia de loaders tolera elo que lança', () async {
    final chain = officeFontLoaderChain([
      (_) async => throw StateError('rede fora'),
      (_) async => null,
      (_) async => Uint8List.fromList([9]),
    ]);
    expect(
        await chain(const OfficeFontRequest(
            family: 'X', bold: false, italic: false)),
        [9]);
  });

  test('snapshot → PDF embute SÓ as faces usadas pelo documento', () async {
    final schema = officeQuillSchema();
    final arial = schema.marks['font']!.create({'value': 'Arial'});
    final boldMark = schema.marks['bold']!.create();
    final doc = schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.fromArray([
        schema.text('Ofício — “aspas” e travessão ', [arial]),
        schema.text('negrito', [arial, boldMark]),
      ])),
    ]));
    final snapshot = OfficeDocumentSnapshot.fromDocument(doc, documentId: 'x');
    final requests = <String>[];
    final loader = officeFontLoaderFromSources(
      {
        'Arial': const OfficeFontSources(
            regular: _systemArial, bold: _systemArialBold),
      },
      fetch: (path) {
        requests.add(path);
        return File(path).readAsBytesSync();
      },
    );
    final pdf = await officeSnapshotToPdf(snapshot, fontLoader: loader);
    final text = latin1.decode(pdf.bytes, allowInvalid: true);
    expect(pdf.pageCount, 1);
    expect(text, contains('/FontFile2'), reason: 'face TrueType embutida');
    expect(text, contains('Arial'));
    expect(requests.toSet(), {_systemArial, _systemArialBold});
  },
      skip: File(_systemArial).existsSync() && File(_systemArialBold).existsSync()
          ? false
          : 'Arial do sistema ausente');
}
