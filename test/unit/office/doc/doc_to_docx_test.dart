/// `.doc` (Word 97–2003) → DOCX com as amostras do Apache POI.
///
/// Cada fixture isola um recurso do formato binário; as asserções olham o
/// WordprocessingML gerado (o contrato do conversor) e, no fim, o próprio
/// importador DOCX do editor (o contrato com o resto do pacote).
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:dart_quill/dart_quill_doc.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';

import 'doc_test_support.dart';

void main() {
  final schema = officeQuillSchema();

  DocToDocxResult convert(String name) => convertDocToDocx(docFixture(name));

  List<String> bodyTexts(Uint8List docx) => [
        for (final p in paragraphsOf(docxRoot(docx, 'word/document.xml')))
          paragraphText(p),
      ];

  String importedText(Uint8List docx) {
    final snapshot = OfficeDocxCodec(schema: schema).import(docx).snapshot;
    return PMNode.fromJSON(schema, snapshot.body).textContent;
  }

  group('detecção', () {
    test('isLegacyWordDocument reconhece OLE2 com WordDocument', () {
      expect(isLegacyWordDocument(docFixture('simple.doc')), isTrue);
      // Word 6 também é OLE2 com WordDocument; a recusa é na conversão.
      expect(isLegacyWordDocument(docFixture('Word6.doc')), isTrue);
    });

    test('isLegacyWordDocument recusa XLS, DOCX, vazio e lixo', () {
      expect(isLegacyWordDocument(docFixture('noHeaderFooter47244.xls')), isFalse);
      final docx = convert('simple.doc').docx;
      expect(isLegacyWordDocument(docx), isFalse);
      expect(isLegacyWordDocument(Uint8List(0)), isFalse);
      expect(isLegacyWordDocument(Uint8List.fromList(List.filled(600, 7))), isFalse);
      // Assinatura OLE2 válida e o resto truncado: não lança.
      final truncated = Uint8List.sublistView(docFixture('simple.doc'), 0, 700);
      expect(isLegacyWordDocument(truncated), isFalse);
    });
  });

  group('erros claros', () {
    Matcher failsWith(DocErrorKind kind) => throwsA(
        isA<DocConversionException>().having((e) => e.kind, 'kind', kind));

    test('Word 6/95 (nFib < 106)', () {
      expect(() => convert('Word6.doc'), failsWith(DocErrorKind.legacyWordVersion));
    });

    test('criptografado (CryptoAPI)', () {
      expect(() => convert('password_password_cryptoapi.doc'),
          failsWith(DocErrorKind.encrypted));
    });

    test('planilha XLS não é documento do Word', () {
      expect(() => convert('noHeaderFooter47244.xls'),
          failsWith(DocErrorKind.notWordDocument));
    });

    test('DOCX e bytes arbitrários não são .doc', () {
      final docx = convert('simple.doc').docx;
      expect(() => convertDocToDocx(docx), failsWith(DocErrorKind.notWordDocument));
      expect(() => convertDocToDocx(Uint8List.fromList('{\\rtf1}'.codeUnits)),
          failsWith(DocErrorKind.notWordDocument));
    });

    test('OLE2 truncado vira erro de arquivo corrompido', () {
      final truncated = Uint8List.sublistView(docFixture('simple.doc'), 0, 2048);
      expect(() => convertDocToDocx(truncated), failsWith(DocErrorKind.corrupt));
    });
  });

  group('pacote', () {
    test('partes obrigatórias, tipos de conteúdo e validação estrutural', () {
      final docx = convert('simple.doc').docx;
      final names = docxPartNames(docx);
      expect(
          names,
          containsAll([
            '[Content_Types].xml',
            '_rels/.rels',
            'word/document.xml',
            'word/_rels/document.xml.rels',
            'word/styles.xml',
            'word/settings.xml',
            'word/fontTable.xml',
          ]));
      expect(DocxValidator.validate(docx), isEmpty);
      final settings = docxPart(docx, 'word/settings.xml')!;
      // Documento do formato binário: modo de compatibilidade do Word 2003.
      expect(settings, contains('w:name="compatibilityMode"'));
      expect(settings, contains('w:val="11"'));
    });

    test('todas as fixtures passam no validador e no importador', () {
      for (final name in [
        'simple.doc',
        'simple-table.doc',
        'table-merges.doc',
        'innertable.doc',
        'simple-list.doc',
        'footnote.doc',
        'endingnote.doc',
        'hyperlink.doc',
        'page-break.doc',
        'PngPicture.doc',
        'ThreeColHeadFoot.doc',
        'DiffFirstPageHeadFoot.doc',
        'Bug53453Section.doc',
      ]) {
        final docx = convert(name).docx;
        expect(DocxValidator.validate(docx), isEmpty, reason: name);
        expect(() => OfficeDocxCodec(schema: schema).import(docx),
            returnsNormally, reason: name);
      }
    });
  });

  group('texto e seções', () {
    test('simple.doc: texto, página Carta e margens padrão do Word 97', () {
      final result = convert('simple.doc');
      expect(result.warnings, isEmpty);
      expect(bodyTexts(result.docx), ['This is a simple file created with Word 97-SR2.']);
      final sectPr = docxRoot(result.docx, 'word/document.xml')
          .descendantsNamed('w:sectPr')
          .single;
      final pgSz = sectPr.firstChild('w:pgSz')!;
      expect(pgSz.getAttribute('w:w'), '12240');
      expect(pgSz.getAttribute('w:h'), '15840');
      final pgMar = sectPr.firstChild('w:pgMar')!;
      expect(pgMar.getAttribute('w:top'), '1440');
      expect(pgMar.getAttribute('w:left'), '1800');

      final snapshot = OfficeDocxCodec(schema: schema).import(result.docx).snapshot;
      final setup = OfficeDocxCodec.pageSetupOf(snapshot);
      expect(setup.widthTwips, 12240);
      expect(setup.marginLeftTwips, 1800);
      expect(importedText(result.docx), contains('created with Word 97-SR2'));
    });

    test('Bug53453Section.doc: duas seções, a segunda contínua em 3 colunas', () {
      final docx = convert('Bug53453Section.doc').docx;
      final root = docxRoot(docx, 'word/document.xml');
      final sections = root.descendantsNamed('w:sectPr').toList();
      expect(sections, hasLength(2));
      // A primeira fecha no pPr do último parágrafo da seção.
      expect(sections.first.parent!.qname, 'w:pPr');
      expect(sections.last.firstChild('w:type')!.getAttribute('w:val'), 'continuous');
      expect(sections.last.firstChild('w:cols')!.getAttribute('w:num'), '3');
      expect(bodyTexts(docx).where((t) => t.isNotEmpty), ['Section1', 'Section2']);

      final snapshot = OfficeDocxCodec(schema: schema).import(docx).snapshot;
      expect(OfficeDocxCodec.pageSetupsOf(snapshot), hasLength(2));
    });

    test('textutil: um PAPX cobrindo vários parágrafos não os funde', () {
      // Gerado neste repositório com `textutil -convert doc` (macOS) a
      // partir de HTML: o gravador do Cocoa põe parágrafos iguais sob UMA
      // entrada do FKP. Texto não-ASCII cobre a tabela CP1252/UTF-16.
      final docx = convert('textutil-paragraphs.doc').docx;
      final root = docxRoot(docx, 'word/document.xml');
      expect(bodyTexts(docx), [
        'Primeiro parágrafo.',
        'Segundo parágrafo com negrito.',
        'Terceiro parágrafo — ação.',
        'A1',
        'B1',
        'A2',
        'B2',
        'Fim.',
      ]);
      expect(root.descendantsNamed('w:br'), isEmpty);
      final bold = [
        for (final r in root.descendantsNamed('w:r'))
          if (r.firstChild('w:rPr')?.firstChild('w:b') != null) paragraphText(r),
      ];
      expect(bold, ['negrito']);
      final fonts = {
        for (final f in root.descendantsNamed('w:rFonts')) f.getAttribute('w:ascii'),
      };
      expect(fonts, contains('Arial'));
      expect(root.descendantsNamed('w:tr'), hasLength(2));
    });

    test('page-break.doc: quebra de página vira pageBreakBefore', () {
      final docx = convert('page-break.doc').docx;
      final paragraphs = paragraphsOf(docxRoot(docx, 'word/document.xml'));
      expect(paragraphs.map(paragraphText), ['Line 1', 'Line 2']);
      expect(paragraphs.last.firstChild('w:pPr')!.firstChild('w:pageBreakBefore'),
          isNotNull);
    });

    test('ThreeColHeadFoot.doc: caractere 0x0C vira w:br de página', () {
      final xml = docxPart(convert('ThreeColHeadFoot.doc').docx, 'word/document.xml')!;
      expect('w:type="page"'.allMatches(xml), hasLength(1));
    });
  });

  group('formatação', () {
    test('table-merges.doc: negrito direto nos runs', () {
      final root = docxRoot(convert('table-merges.doc').docx, 'word/document.xml');
      final boldRuns = [
        for (final r in root.descendantsNamed('w:r'))
          if (r.firstChild('w:rPr')?.firstChild('w:b') != null) paragraphText(r),
      ];
      expect(boldRuns, ['A', 'B']);
    });

    test('estilos: Normal padrão, títulos com nome canônico e fontes', () {
      final docx = convert('ThreeColHeadFoot.doc').docx;
      final styles = docxPart(docx, 'word/styles.xml')!;
      expect(styles, contains('w:styleId="Normal"'));
      expect(styles, contains('<w:name w:val="heading 1"/>'));
      final heading = paragraphsOf(docxRoot(docx, 'word/document.xml'))
          .firstWhere((p) => paragraphText(p) == 'HEADING TEXT');
      expect(heading.firstChild('w:pPr')!.firstChild('w:pStyle')!.getAttribute('w:val'),
          'Heading1');
      final fonts = docxPart(docx, 'word/fontTable.xml')!;
      expect(fonts, contains('w:name="Times New Roman"'));
    });
  });

  group('listas', () {
    test('simple-list.doc: três itens numerados com numbering.xml', () {
      final docx = convert('simple-list.doc').docx;
      final root = docxRoot(docx, 'word/document.xml');
      final listed = [
        for (final p in paragraphsOf(root))
          if (p.firstChild('w:pPr')?.firstChild('w:numPr') != null) paragraphText(p),
      ];
      expect(listed, ['First item in list', 'Second item in list', 'Third item in list']);
      final numbering = docxRoot(docx, 'word/numbering.xml');
      expect(numbering.descendantsNamed('w:abstractNum'), isNotEmpty);
      final numIds = {
        for (final n in root.descendantsNamed('w:numId')) n.getAttribute('w:val'),
      };
      final declared = {
        for (final n in numbering.childrenNamed('w:num')) n.getAttribute('w:numId'),
      };
      expect(declared, containsAll(numIds));
      final rels = docxPart(docx, 'word/_rels/document.xml.rels')!;
      expect(rels, contains('Target="numbering.xml"'));
    });
  });

  group('tabelas', () {
    test('simple-table.doc: 2 linhas × 3 células e texto em volta', () {
      final docx = convert('simple-table.doc').docx;
      final root = docxRoot(docx, 'word/document.xml');
      final table = root.descendantsNamed('w:tbl').single;
      final rows = table.childrenNamed('w:tr').toList();
      expect(rows, hasLength(2));
      expect([
        for (final row in rows)
          [for (final tc in row.childrenNamed('w:tc')) paragraphText(tc.firstChild('w:p')!)],
      ], [
        ['Cell 1,1', 'Cell 1,2', 'Cell 1,3'],
        ['Cell 2,1', 'Cell 2,2', 'Cell 2,3'],
      ]);
      expect(bodyTexts(docx).last, 'This text is below the table.');
      expect(importedText(docx), contains('Cell 2,3'));
    });

    test('table-merges.doc: grade pela união das bordas e mesclas horizontais', () {
      final docx = convert('table-merges.doc').docx;
      final table = docxRoot(docx, 'word/document.xml').descendantsNamed('w:tbl').single;
      // Mesmas bordas que o AbstractWordUtils.buildTableCellEdgesArray do POI
      // devolve: 0, 1062, 5738, 6872, 8148, 9302.
      expect([
        for (final col in table.firstChild('w:tblGrid')!.childrenNamed('w:gridCol'))
          col.getAttribute('w:w'),
      ], ['1062', '4676', '1134', '1276', '1154']);
      List<String?> spans(int row) => [
            for (final tc in table.childrenNamed('w:tr').elementAt(row).childrenNamed('w:tc'))
              tc.firstChild('w:tcPr')!.firstChild('w:gridSpan')?.getAttribute('w:val'),
          ];
      expect(spans(0), ['3', '2']);
      expect(spans(1), [null, null, '2', null]);
      expect(spans(3), ['5']);
      // Vertical: o TC80 marca fVertMerge na primeira coluna.
      expect(table.descendantsNamed('w:vMerge'), isNotEmpty);
    });

    test('innertable.doc: tabela aninhada dentro de uma célula', () {
      final docx = convert('innertable.doc').docx;
      final outer = docxRoot(docx, 'word/document.xml').childElements.first
          .childrenNamed('w:tbl')
          .single;
      final nested = outer.descendantsNamed('w:tbl').single;
      expect([for (final tc in nested.descendantsNamed('w:tc')) paragraphText(tc)],
          ['1', '2', '3', '4']);
      // A célula que contém a tabela aninhada termina em parágrafo.
      final host = nested.parent!;
      expect(host.qname, 'w:tc');
      expect(host.childElements.last.qname, 'w:p');
    });
  });

  group('cabeçalhos e rodapés', () {
    test('ThreeColHeadFoot.doc: um cabeçalho e um rodapé padrão', () {
      final docx = convert('ThreeColHeadFoot.doc').docx;
      final header = paragraphsOf(docxRoot(docx, 'word/header1.xml')).map(paragraphText);
      final footer = paragraphsOf(docxRoot(docx, 'word/footer1.xml')).map(paragraphText);
      // A marca de parágrafo-guarda do fim da história não vira parágrafo.
      expect(header, ['\tFirst header column!\tMid header Right header!']);
      expect(footer, ['\tFooter Left\tFooter Middle Footer Right']);
      final sectPr = docxPart(docx, 'word/document.xml')!;
      expect(sectPr, contains('<w:headerReference w:type="default"'));
      expect(sectPr, contains('<w:footerReference w:type="default"'));

      final snapshot = OfficeDocxCodec(schema: schema).import(docx).snapshot;
      final headers = OfficeDocxCodec.regionVariantsOf(snapshot.headers, schema);
      expect(headers['default']!.textContent, contains('First header column!'));
    });

    test('DiffFirstPageHeadFoot.doc: titlePg e variantes de primeira página', () {
      final docx = convert('DiffFirstPageHeadFoot.doc').docx;
      final xml = docxPart(docx, 'word/document.xml')!;
      expect(xml, contains('<w:titlePg/>'));
      expect(xml, contains('<w:headerReference w:type="first"'));
      expect(xml, contains('<w:footerReference w:type="first"'));
      final snapshot = OfficeDocxCodec(schema: schema).import(docx).snapshot;
      expect(OfficeDocxCodec.titlePageOf(snapshot), isTrue);
      final headers = OfficeDocxCodec.regionVariantsOf(snapshot.headers, schema);
      expect(headers['first']!.textContent,
          'I am the header on the first page, and I’m nice and simple');
      final footers = OfficeDocxCodec.regionVariantsOf(snapshot.footers, schema);
      expect(footers['first']!.textContent, 'The footer of the first page');
    });
  });

  group('notas, campos e hiperlinks', () {
    test('footnote.doc: nota de rodapé, nota de fim e comentário', () {
      final result = convert('footnote.doc');
      final document = docxPart(result.docx, 'word/document.xml')!;
      expect(document, contains('<w:footnoteReference w:id="1"/>'));
      expect(document, contains('<w:endnoteReference w:id="1"/>'));
      final footnotes = docxRoot(result.docx, 'word/footnotes.xml');
      final note = footnotes
          .childrenNamed('w:footnote')
          .firstWhere((n) => n.getAttribute('w:id') == '1');
      expect(paragraphText(note.firstChild('w:p')!), '\tTestFootnote');
      expect(note.descendantsNamed('w:footnoteRef'), hasLength(1));
      // Separadores obrigatórios (-1 e 0) declarados em settings.
      expect(docxPart(result.docx, 'word/settings.xml'),
          contains('<w:footnotePr><w:footnote w:id="-1"/><w:footnote w:id="0"/>'));
      // O comentário vira word/comments.xml (detalhes em
      // doc_comments_shapes_test.dart) — sem aviso de perda.
      expect(document, contains('<w:commentReference w:id="0"/>'));
      expect(docxPart(result.docx, 'word/comments.xml'), contains('TestComment'));
      expect(result.warnings, isNot(contains(contains('omentário'))));
    });

    test('endingnote.doc: texto da nota de fim', () {
      final docx = convert('endingnote.doc').docx;
      expect(bodyTexts(docx), ['Text, text, text.']);
      final endnotes = docxRoot(docx, 'word/endnotes.xml');
      final note = endnotes
          .childrenNamed('w:endnote')
          .firstWhere((n) => n.getAttribute('w:id') == '1');
      expect(paragraphText(note.firstChild('w:p')!), '\tEnding note text');
    });

    test('hyperlink.doc: campo HYPERLINK vira w:hyperlink externo', () {
      final docx = convert('hyperlink.doc').docx;
      final root = docxRoot(docx, 'word/document.xml');
      final link = root.descendantsNamed('w:hyperlink').single;
      expect(paragraphText(link), 'Hyperlink text');
      expect(bodyTexts(docx), ['Before text; Hyperlink text; after text']);
      final relId = link.getAttribute('r:id')!;
      final rels = docxPart(docx, 'word/_rels/document.xml.rels')!;
      expect(rels, contains('Id="$relId"'));
      expect(rels, contains('Target="http://testuri.org/" TargetMode="External"'));
      // O código do campo não vaza para o texto.
      expect(root.descendantsNamed('w:instrText'), isEmpty);
    });
  });

  group('imagens', () {
    test('PngPicture.doc: PNG do BStore extraído byte a byte', () {
      final docx = convert('PngPicture.doc').docx;
      final media = docxPartNames(docx).where((n) => n.startsWith('word/media/')).toList();
      expect(media, ['word/media/image1.png']);
      final png = docxBytes(docx, media.single)!;
      expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      expect(docxPart(docx, '[Content_Types].xml'),
          contains('<Default Extension="png" ContentType="image/png"/>'));
      final drawing = docxRoot(docx, 'word/document.xml').descendantsNamed('w:drawing').single;
      final extent = drawing.descendantsNamed('wp:extent').single;
      expect(int.parse(extent.getAttribute('cx')!), greaterThan(0));
      expect(int.parse(extent.getAttribute('cy')!), greaterThan(0));
      final blip = drawing.descendantsNamed('a:blip').single;
      expect(docxPart(docx, 'word/_rels/document.xml.rels'),
          contains('Id="${blip.getAttribute('r:embed')}"'));
    });
  });
}
