/// `.doc` reais de produção (ETP e TR) gravados pelo próprio Microsoft Word
/// a partir dos DOCX originais (`Salvar como` → Documento do Word 97–2004).
///
/// Os arquivos ficam em `resources/` (fora do git): `resources/doc/*.doc`
/// e o DOCX de origem com o mesmo nome em `resources/`. Sem eles os testes
/// são pulados. Com eles, o contrato é forte: o DOCX gerado a partir do
/// `.doc` tem de reproduzir o original parágrafo a parágrafo — mesmo texto,
/// mesmos blocos (título, item de lista com o mesmo marcador, tabela), mesma
/// geometria de página, mesmos cabeçalhos/rodapés e as mesmas imagens.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:dart_quill/dart_quill_doc.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';

import 'doc_test_support.dart';

void main() {
  final schema = officeQuillSchema();
  final resources = findResourcesDirectory();
  final docDir = resources == null ? null : Directory('${resources.path}/doc');
  final pairs = <(File doc, File docx)>[
    if (docDir != null && docDir.existsSync())
      for (final doc in docDir.listSync().whereType<File>())
        if (doc.path.toLowerCase().endsWith('.doc'))
          (
            doc,
            File('${resources!.path}/'
                '${doc.path.split('/').last.replaceFirst(RegExp(r'\.doc$', caseSensitive: false), '.docx')}'),
          ),
  ]..sort((a, b) => a.$1.path.compareTo(b.$1.path));

  if (pairs.isEmpty) {
    test('documentos de produção (.doc)', () {},
        skip: 'resources/doc/*.doc ausente neste checkout');
    return;
  }

  /// Blocos do snapshot importado, achatados: tipo, nível/marcador e texto.
  /// `opaque` (bookmarks soltos entre blocos) não é conteúdo visível.
  List<String> blocksOf(OfficeDocumentSnapshot snapshot) {
    final out = <String>[];
    void walk(PMNode node, int depth) {
      if (node.isTextblock) {
        final style = node.attrs['style'];
        final marker = style is Map ? style['marker'] : null;
        out.add('${'  ' * depth}${node.type.name}'
            '${node.attrs['level'] != null ? ' L${node.attrs['level']}' : ''}'
            '${marker != null ? ' [$marker]' : ''} ${node.textContent}');
        return;
      }
      if (node.type.name == 'opaque') return;
      out.add('${'  ' * depth}${node.type.name}');
      node.forEach((child, _, __) => walk(child, depth + 1));
    }

    PMNode.fromJSON(schema, snapshot.body).forEach((child, _, __) => walk(child, 0));
    return out;
  }

  for (final (docFile, docxFile) in pairs) {
    final name = docFile.path.split('/').last;
    group(name, () {
      late Uint8List original;
      late DocToDocxResult result;
      late OfficeDocumentSnapshot converted;
      late OfficeDocumentSnapshot reference;

      setUpAll(() {
        final bytes = docFile.readAsBytesSync();
        expect(isLegacyWordDocument(bytes), isTrue);
        result = convertDocToDocx(bytes);
        converted = OfficeDocxCodec(schema: schema).import(result.docx).snapshot;
        original = docxFile.readAsBytesSync();
        reference = OfficeDocxCodec(schema: schema).import(original).snapshot;
      });

      test('DOCX gerado é válido e não traz avisos inesperados', () {
        expect(DocxValidator.validate(result.docx), isEmpty);
        // Recursos que estes documentos não usam não podem aparecer como
        // perdidos: um aviso aqui é regressão de conversão.
        for (final warning in result.warnings) {
          expect(warning, contains('quebra'), reason: 'aviso inesperado: $warning');
        }
      });

      test('mesmo texto, parágrafo a parágrafo', () {
        List<String> texts(Uint8List docx) => [
              for (final p in paragraphsOf(docxRoot(docx, 'word/document.xml')))
                paragraphText(p).trim(),
            ];
        final expected = texts(original);
        final actual = texts(result.docx);
        expect(actual.length, expected.length);
        expect(actual, expected);
      });

      test('mesmos blocos: títulos, itens de lista com marcador e tabelas', () {
        final expected = blocksOf(reference);
        final actual = blocksOf(converted);
        expect(actual.length, expected.length);
        for (var i = 0; i < expected.length; i++) {
          expect(actual[i], expected[i], reason: 'bloco $i');
        }
      });

      test('negrito e fonte dos runs', () {
        // Pares (texto, negrito, fonte) dos runs de texto, na ordem.
        List<(String, bool, String?)> runs(OfficeDocumentSnapshot s) {
          final out = <(String, bool, String?)>[];
          PMNode.fromJSON(schema, s.body).descendants((node, _, __, ___) {
            if (!node.isText || node.text!.trim().isEmpty) return true;
            String? font;
            var bold = false;
            for (final mark in node.marks) {
              if (mark.type.name == 'bold') bold = true;
              if (mark.type.name == 'font') font = mark.attrs['value'] as String?;
            }
            out.add((node.text!, bold, font));
            return true;
          });
          return out;
        }

        String flatten(List<(String, bool, String?)> runs, bool Function((String, bool, String?)) pick) =>
            [for (final r in runs) if (pick(r)) r.$1].join();
        final expected = runs(reference);
        final actual = runs(converted);
        // A fronteira dos runs pode mudar (o Word funde runs ao gravar o
        // .doc); o texto em negrito e o texto por fonte não.
        expect(flatten(actual, (r) => r.$2), flatten(expected, (r) => r.$2));
        for (final font in {for (final r in expected) r.$3}) {
          expect(flatten(actual, (r) => r.$3 == font), flatten(expected, (r) => r.$3 == font),
              reason: 'fonte $font');
        }
      });

      test('mesma geometria de página em todas as seções', () {
        final expected = OfficeDocxCodec.pageSetupsOf(reference);
        final actual = OfficeDocxCodec.pageSetupsOf(converted);
        expect(actual.length, expected.length);
        for (var i = 0; i < expected.length; i++) {
          expect(actual[i].widthTwips, expected[i].widthTwips);
          expect(actual[i].heightTwips, expected[i].heightTwips);
          expect(actual[i].marginTopTwips, expected[i].marginTopTwips);
          expect(actual[i].marginRightTwips, expected[i].marginRightTwips);
          expect(actual[i].marginBottomTwips, expected[i].marginBottomTwips);
          expect(actual[i].marginLeftTwips, expected[i].marginLeftTwips);
          expect(actual[i].headerDistanceTwips, expected[i].headerDistanceTwips);
          expect(actual[i].footerDistanceTwips, expected[i].footerDistanceTwips);
        }
        expect(OfficeDocxCodec.titlePageOf(converted), OfficeDocxCodec.titlePageOf(reference));
      });

      test('cabeçalhos e rodapés com o mesmo texto (caixas de texto incluídas)', () {
        for (final (regions, expectedRegions) in [
          (converted.headers, reference.headers),
          (converted.footers, reference.footers),
        ]) {
          final actual = OfficeDocxCodec.regionVariantsOf(regions, schema);
          final expected = OfficeDocxCodec.regionVariantsOf(expectedRegions, schema);
          expect(actual.keys.toSet(), expected.keys.toSet());
          for (final key in expected.keys) {
            expect(actual[key]!.textContent, expected[key]!.textContent, reason: key);
          }
        }

        // O texto das caixas de texto (o carimbo "Continuação de Processo" do
        // cabeçalho) não entra em textContent: compara-se o XML. O original
        // traz cada caixa duas vezes (mc:Choice + VML do mc:Fallback).
        Set<String> textBoxes(Uint8List docx) => {
              for (final part in docxPartNames(docx))
                if (RegExp(r'^word/(header|footer)\d+\.xml$').hasMatch(part))
                  for (final box in docxRoot(docx, part).descendantsNamed('w:txbxContent'))
                    [for (final p in box.childrenNamed('w:p')) paragraphText(p)].join('\n'),
            };
        expect(textBoxes(result.docx), textBoxes(original));
      });

      test('mesmas imagens, byte a byte', () {
        List<Uint8List> media(Uint8List docx) => [
              for (final n in docxPartNames(docx)..sort())
                if (n.startsWith('word/media/')) docxBytes(docx, n)!,
            ];
        final expected = media(original)..sort((a, b) => a.length.compareTo(b.length));
        final actual = media(result.docx)..sort((a, b) => a.length.compareTo(b.length));
        expect(actual.length, expected.length);
        for (var i = 0; i < expected.length; i++) {
          expect(actual[i], expected[i]);
        }
      });
    });
  }
}
