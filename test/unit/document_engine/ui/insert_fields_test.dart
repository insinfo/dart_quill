/// Inserir → Texto → "Data e Hora" e "Campo".
///
/// O que estes testes protegem: o formatador `\@` do Word em pt-BR, a
/// diferença entre inserir TEXTO (sem "Atualizar automaticamente") e inserir
/// um CAMPO com resultado em cache, e que o campo criado chega ao DOCX como
/// `w:fldChar`/`w:instrText` que o Word reconhece — e volta igual.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/dialogs/date_time_dialog.dart';
import 'package:dart_quill/src/document_engine/ui/dialogs/field_dialog.dart';
import 'package:dart_quill/src/document_engine/ui/insert_fields.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:dart_quill/src/platform/dom.dart';

import '../../../support/fake_dom.dart';
import '../../../support/test_helpers.dart';

void main() {
  final schema = officeQuillSchema();
  // Quinta-feira, 3 de dezembro de 2026, 14:05:09.
  final moment = DateTime(2026, 12, 3, 14, 5, 9);

  group('officeFormatWordDate (pt-BR)', () {
    test('os formatos da lista do Word', () {
      final expected = {
        'dd/MM/yyyy': '03/12/2026',
        "dddd, d' de 'MMMM' de 'yyyy": 'quinta-feira, 3 de dezembro de 2026',
        "d' de 'MMMM' de 'yyyy": '3 de dezembro de 2026',
        'dd/MM/yy': '03/12/26',
        'yyyy-MM-dd': '2026-12-03',
        'd-MMM-yy': '3-dez-26',
        'dd.MM.yyyy': '03.12.2026',
        'MMM. d, yy': 'dez. 3, 26',
        "d' de 'MMMM' de 'yy": '3 de dezembro de 26',
        "MMMM' de 'yy": 'dezembro de 26',
        'MMM-yy': 'dez-26',
        'dd/MM/yyyy HH:mm': '03/12/2026 14:05',
        'dd/MM/yyyy HH:mm:ss': '03/12/2026 14:05:09',
        'HH:mm': '14:05',
        'HH:mm:ss': '14:05:09',
      };
      expect(officeDateTimeFormats, expected.keys.toList());
      expected.forEach((picture, text) {
        expect(officeFormatWordDate(moment, picture), text, reason: picture);
      });
    });

    test('12 horas, AM/PM, dia da semana abreviado, M vs m e literais', () {
      expect(officeFormatWordDate(moment, 'h:mm AM/PM'), '2:05 PM');
      expect(officeFormatWordDate(moment, 'hh:mm am/pm'), '02:05 pm');
      expect(officeFormatWordDate(DateTime(2026, 1, 4, 0, 7), 'h A/P'), '12 A');
      expect(officeFormatWordDate(moment, 'ddd, d/M'), 'qui, 3/12');
      expect(officeFormatWordDate(moment, 'H:m:s'), '14:5:9');
      expect(officeFormatWordDate(moment, 'M m'), '12 5',
          reason: 'M maiúsculo é mês, m minúsculo é minuto');
      expect(
          officeFormatWordDate(moment, "'dia' d 'd''água'"), 'dia 3 d\'água');
      expect(officeFormatWordDate(DateTime(2026, 3, 1), 'MMMM dddd'),
          'março domingo');
    });

    test('TIME só quando a imagem não tem componente de data', () {
      expect(officeDateTimeInstruction('HH:mm:ss'), r'TIME \@ "HH:mm:ss"');
      expect(officeDateTimeInstruction('dd/MM/yyyy'), r'DATE \@ "dd/MM/yyyy"');
      expect(officeDateTimeInstruction("'Hoje' HH:mm"),
          'TIME \\@ "\'Hoje\' HH:mm"');
      expect(officeDatePictureIsTimeOnly('dd/MM/yyyy HH:mm'), isFalse);
    });
  });

  group('instrução e formatos gerais', () {
    test('decompõe comando, imagem e formatos', () {
      final field =
          officeParseFieldInstruction(r' DATE \@ "dd/MM/yyyy" \* MERGEFORMAT ');
      expect(field.command, 'DATE');
      expect(field.datePicture, 'dd/MM/yyyy');
      expect(field.formats, ['MERGEFORMAT']);
      final title =
          officeParseFieldInstruction(r'title "Novo título" \* Upper');
      expect(title.command, 'TITLE');
      expect(title.arguments, ['Novo título']);
      expect(title.formats, ['Upper']);
    });

    test(r'\* numérico e de caixa', () {
      expect(officeApplyFieldFormats('14', ['ROMAN']), 'XIV');
      expect(officeApplyFieldFormats('14', ['roman']), 'xiv');
      expect(officeApplyFieldFormats('28', ['ALPHABETIC']), 'BB');
      expect(officeApplyFieldFormats('3', ['alphabetic']), 'c');
      expect(officeApplyFieldFormats('maria da silva', ['Upper']),
          'MARIA DA SILVA');
      expect(officeApplyFieldFormats('MARIA', ['Lower']), 'maria');
      expect(officeApplyFieldFormats('maria da silva', ['FirstCap']),
          'Maria da silva');
      expect(officeApplyFieldFormats('maria DA silva', ['Caps']),
          'Maria Da Silva');
      expect(officeApplyFieldFormats('texto', ['MERGEFORMAT']), 'texto');
    });

    test('propriedades do core.xml', () {
      final info = OfficeFieldDocumentInfo.fromCoreXml('''
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/">
  <dc:title>Relatório Anual</dc:title>
  <dc:subject>Finanças</dc:subject>
  <dc:creator>Maria Souza</dc:creator>
  <dcterms:created>2026-01-15T10:20:30Z</dcterms:created>
</cp:coreProperties>''');
      expect(info.title, 'Relatório Anual');
      expect(info.subject, 'Finanças');
      expect(info.author, 'Maria Souza');
      expect(info.created, DateTime.utc(2026, 1, 15, 10, 20, 30).toLocal());
    });
  });

  group('no editor', () {
    late DomAdapter adapter;
    late DomElement host;
    OfficeWordEditor? editor;

    setUpAll(initializeFakeDom);

    setUp(() {
      adapter = testAdapter;
      host = adapter.document.createElement('div');
      adapter.document.body.append(host);
    });

    tearDown(() {
      editor?.dispose();
      editor = null;
      host.remove();
    });

    OfficeWordEditor mount(PMNode paragraph) => editor = OfficeWordEditor.mount(
          host: host,
          adapter: adapter,
          document: schema.node('doc', null, Fragment.from([paragraph])),
          schema: schema,
        );

    PMNode plain(String text) =>
        schema.node('paragraph', null, Fragment.from([schema.text(text)]));

    void caret(OfficeWordEditor e, int pos) => e.view.dispatch(
        e.state.tr..setSelection(TextSelection.create(e.state.doc, pos)));

    /// Cada inline do primeiro parágrafo: o marcador de campo ou o texto.
    List<String> inlineOf(PMNode doc) {
      final out = <String>[];
      doc.child(0).forEach((node, _, __) {
        final insert =
            node.type.name == 'opaqueInline' ? node.attrs['insert'] : null;
        if (insert is Map && insert['fieldMarker'] != null) {
          out.add('<${insert['fieldMarker']}>');
        } else if (node.isText) {
          out.add(node.text!);
        }
      });
      return out;
    }

    Map? markerInsert(PMNode doc, String marker) {
      Map? found;
      doc.descendants((node, pos, parent, index) {
        final insert =
            node.type.name == 'opaqueInline' ? node.attrs['insert'] : null;
        if (found == null && insert is Map && insert['fieldMarker'] == marker) {
          found = insert;
        }
        return true;
      });
      return found;
    }

    test('sem atualizar: texto puro com as marcas do cursor', () {
      final bold = schema.marks['bold']!.create();
      final e = mount(schema.node(
          'paragraph',
          null,
          Fragment.from([
            schema.text('negrito', [bold])
          ])));
      caret(e, 4); // "neg|rito"

      officeInsertDateTime(e, "d' de 'MMMM' de 'yyyy", now: moment);

      expect(e.state.doc.textContent, 'neg3 de dezembro de 2026rito');
      expect(markerInsert(e.state.doc, 'begin'), isNull,
          reason: 'sem a caixa, o Word insere texto, não campo');
      final inserted = e.state.doc.child(0).child(0);
      expect(inserted.marks.map((m) => m.type.name), contains('bold'));
    });

    test('atualizar automaticamente: campo DATE com resultado em cache', () {
      final e = mount(plain('Hoje é '));
      caret(e, 8);

      officeInsertDateTime(e, 'dd/MM/yyyy', update: true, now: moment);

      expect(inlineOf(e.state.doc), [
        'Hoje é ',
        '<begin>',
        '<instruction>',
        '<separate>',
        '03/12/2026',
        '<end>',
      ]);
      expect(markerInsert(e.state.doc, 'instruction')!['officeXml'],
          '<w:instrText xml:space="preserve"> DATE \\@ "dd/MM/yyyy" </w:instrText>');
      expect(markerInsert(e.state.doc, 'separate')!['fieldCommand'], 'DATE');
      expect(markerInsert(e.state.doc, 'begin')!['runContent'], isTrue);

      e.runCommand('undo');
      expect(e.state.doc.textContent, 'Hoje é ',
          reason: 'o campo entra e sai numa transação só');
    });

    test('formato só de hora vira TIME', () {
      final e = mount(plain('x'));
      caret(e, 2);
      officeInsertDateTime(e, 'HH:mm', update: true, now: moment);
      expect(markerInsert(e.state.doc, 'separate')!['fieldCommand'], 'TIME');
      expect(e.state.doc.textContent, 'x14:05');
    });

    test('round-trip DOCX: w:fldChar/w:instrText e o texto do resultado', () {
      final e = mount(plain('Data: '));
      caret(e, 7);
      officeInsertDateTime(e, 'dd/MM/yyyy', update: true, now: moment);

      final bytes = OfficeDocxCodec(schema: schema).exportDocument(e.state.doc);
      final xml =
          ZipArchive.decodeBytes(bytes).readString('word/document.xml')!;
      final begin = xml.indexOf('<w:fldChar w:fldCharType="begin"/>');
      final instruction = xml.indexOf(
          '<w:instrText xml:space="preserve"> DATE \\@ "dd/MM/yyyy" </w:instrText>');
      final separate = xml.indexOf('<w:fldChar w:fldCharType="separate"/>');
      final result = xml.indexOf('03/12/2026');
      final end = xml.indexOf('<w:fldChar w:fldCharType="end"/>');
      expect(begin, greaterThan(0), reason: xml);
      expect(instruction, greaterThan(begin), reason: xml);
      expect(separate, greaterThan(instruction));
      expect(result, greaterThan(separate));
      expect(end, greaterThan(result));

      final reopened = OfficeDocxCodec(schema: schema)
          .import(Uint8List.fromList(bytes), includePackageResources: false);
      final body = PMNode.fromJSON(schema, reopened.snapshot.body);
      expect(body.child(0).textContent, 'Data: 03/12/2026');
      expect(inlineOf(body), [
        'Data: ',
        '<begin>',
        '<instruction>',
        '<separate>',
        '03/12/2026',
        '<end>',
      ]);
      expect(markerInsert(body, 'separate')!['fieldCommand'], 'DATE');
    });

    test('resultados calculados: propriedades, palavras, nome, página', () {
      final e = mount(plain('um dois três quatro'));
      officeSetFieldDocumentInfo(
          e,
          const OfficeFieldDocumentInfo(
              author: 'Maria Souza', title: 'relatório anual'));
      expect(officeFieldResult(e, 'AUTHOR'), 'Maria Souza');
      expect(officeFieldResult(e, r'TITLE \* Caps'), 'Relatório Anual');
      expect(officeFieldResult(e, 'SUBJECT'), '');
      expect(officeFieldResult(e, 'NUMWORDS'), '4');
      expect(officeFieldResult(e, 'NUMCHARS'), '16');
      expect(officeFieldResult(e, 'FILENAME'), endsWith('.docx'));
      expect(officeFieldResult(e, r'PAGE \* ROMAN'), 'I');
      expect(officeFieldResult(e, 'NUMPAGES'), '1');
      expect(officeFieldResult(e, r'DATE \@ "dd/MM/yyyy"', now: moment),
          '03/12/2026');
      expect(officeFieldResult(e, 'TIME', now: moment), '14:05');
      expect(officeFieldResult(e, 'MERGEFIELD Nome'), isNull);

      caret(e, 1);
      expect(officeInsertField(e, r'AUTHOR \* Upper'), isTrue);
      expect(inlineOf(e.state.doc).sublist(0, 5),
          ['<begin>', '<instruction>', '<separate>', 'MARIA SOUZA', '<end>']);
      expect(officeInsertField(e, '   '), isFalse);
    });

    void click(DomElement element) => (element as FakeDomElement).dispatchEvent(
        'click', FakeDomMouseEvent(type: 'click', target: element));
    void change(DomElement element) => (element as FakeDomElement)
        .dispatchEvent('change', FakeDomEvent('change', element));
    DomElement field(String key) =>
        host.querySelector('[data-field="$key"]') ??
        (throw StateError('campo não encontrado: $key'));
    DomElement ok() => host.querySelector('.dq-office-dialog-primary')!;

    test('diálogo Data e Hora: lista com a data atual e campo ao confirmar',
        () {
      final e = mount(plain('a'));
      caret(e, 2);
      openDateTimeDialog(e, clock: () => moment);

      final list = field('format');
      final labels = [
        for (final option in list.querySelectorAll('option')) option.textContent
      ];
      expect(labels, contains('quinta-feira, 3 de dezembro de 2026'));
      expect(labels, contains('dez. 3, 26'));
      expect(labels, hasLength(officeDateTimeFormats.length));
      expect(list.getAttribute('size'), isNotNull,
          reason: 'caixa de listagem, como no Word');
      expect(field('language').value, 'Português (Brasil)');

      list.value = 'yyyy-MM-dd';
      field('update').checked = true;
      click(ok());

      expect(e.state.doc.textContent, 'a2026-12-03');
      expect(markerInsert(e.state.doc, 'instruction')!['officeXml'],
          contains(r' DATE \@ "yyyy-MM-dd" '));
    });

    test('diálogo Data e Hora sem a caixa insere texto', () {
      final e = mount(plain('a'));
      caret(e, 2);
      openDateTimeDialog(e, clock: () => moment);
      field('format').value = 'HH:mm:ss';
      field('update').checked = false;
      click(ok());
      expect(e.state.doc.textContent, 'a14:05:09');
      expect(markerInsert(e.state.doc, 'begin'), isNull);
    });

    test('diálogo Campo: categoria, nome, formato e códigos editáveis', () {
      final e = mount(plain('um dois três'));
      officeSetFieldDocumentInfo(
          e, const OfficeFieldDocumentInfo(author: 'joão'));
      caret(e, 1);
      openFieldDialog(e, clock: () => moment);

      expect(field('code').value, r'DATE \@ "dd/MM/yyyy" \* MERGEFORMAT');

      field('category').value = 'Informações do Documento';
      change(field('category'));
      final names = [
        for (final option in field('name').querySelectorAll('option'))
          option.getAttribute('value')
      ];
      expect(names, containsAll(['AUTHOR', 'TITLE', 'NUMWORDS', 'NUMPAGES']));
      expect(names, isNot(contains('DATE')));

      field('name').value = 'AUTHOR';
      change(field('name'));
      expect(field('code').value, r'AUTHOR \* MERGEFORMAT');
      field('format').value = 'Upper';
      change(field('format'));
      expect(field('code').value, r'AUTHOR \* Upper \* MERGEFORMAT');
      field('preserve').checked = false;
      change(field('preserve'));
      expect(field('code').value, r'AUTHOR \* Upper');

      click(ok());
      expect(inlineOf(e.state.doc).take(5),
          ['<begin>', '<instruction>', '<separate>', 'JOÃO', '<end>']);
    });

    test('diálogo Campo: a instrução digitada é a que vale', () {
      final e = mount(plain('um dois três'));
      caret(e, 13);
      openFieldDialog(e, clock: () => moment);
      field('code').value = r'NUMWORDS \* roman';
      click(ok());
      expect(e.state.doc.textContent, 'um dois trêsiii');
      expect(
          markerInsert(e.state.doc, 'separate')!['fieldCommand'], 'NUMWORDS');
    });
  });
}
