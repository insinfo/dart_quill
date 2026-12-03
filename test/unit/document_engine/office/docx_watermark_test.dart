@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/docx/reader.dart';
import 'package:dart_quill/src/office/document/docx/validator.dart';
import 'package:dart_quill/src/office/ce_xml.dart';

void main() {
  final schema = officeQuillSchema();
  final codec = OfficeDocxCodec(schema: schema);
  PMNode doc(String text) => schema.node(
      'doc',
      null,
      Fragment.from([
        schema.node('paragraph', null, Fragment.from([schema.text(text)])),
      ]));
  Map<String, String> headers(Uint8List bytes) {
    expect(DocxValidator.validate(bytes), isEmpty);
    final file = DocxReader.read(bytes);
    for (final part in file.headersByType.values) {
      final root = XmlDocument.parse(file.package.partString(part.partName)!)
          .rootElement;
      for (final element in [root, ...root.descendants]) {
        for (final name in [
          element.qname,
          ...element.attributes.map((a) => a.qname)
        ]) {
          if (!name.contains(':')) continue;
          final prefix = name.split(':').first;
          if (prefix == 'xmlns' || prefix == 'xml') continue;
          var declared = false;
          for (XmlElement? parent = element;
              parent != null;
              parent = parent.parent) {
            if (parent.getAttribute('xmlns:$prefix') != null) declared = true;
          }
          expect(declared, isTrue,
              reason: '$name sem namespace em ${part.partName}');
        }
      }
    }
    return {
      for (final entry in file.headersByType.entries)
        entry.key: file.package.partString(entry.value.partName)!
    };
  }

  test('marca do Word é importada como decoração e preservada sem edição',
      () async {
    final bytes =
        File('test/assets/docx/word_watermark.docx').readAsBytesSync();
    final imported = codec.import(bytes).snapshot;
    const expected = OfficePageWatermark(text: 'MINUTA', color: '#C0C0C0');
    expect(OfficeDocxCodec.pageSetupOf(imported).watermark, expected);
    expect(
        OfficeDocxCodec.pageSetupOf((await codec.importAsync(bytes)).snapshot)
            .watermark,
        expected);
    expect(imported.headers['default'], isNull,
        reason: 'a marca não vira objeto opaco ou parágrafo editável');
    final body = PMNode.fromJSON(schema, imported.body);
    final saved = codec.exportEditedFromDocx(bytes, imported.sourceMap, body,
        pageSetup: OfficeDocxCodec.pageSetupOf(imported));
    expect(headers(saved), headers(bytes));
  });

  test('cria, altera e remove marca nas três variantes sem perder cabeçalhos',
      () async {
    const mark = OfficePageWatermark(text: 'MINUTA & <REVISÃO> "1"');
    const setup = PageSetupTwips(watermark: mark, pageColor: '#EAF3FB');
    final original = codec.exportDocument(doc('Texto do corpo'),
        pageSetup: setup,
        titlePage: true,
        evenAndOddHeaders: true,
        headers: {
          for (final variant in ['default', 'first', 'even'])
            variant: doc('Cabeçalho $variant')
        });
    var imported = codec.import(original).snapshot;
    expect(OfficeDocxCodec.pageSetupOf(imported).watermark, mark);
    expect(OfficeDocxCodec.titlePageOf(imported), isTrue);
    expect(OfficeDocxCodec.evenAndOddHeadersOf(imported), isTrue);
    for (final entry in headers(original).entries) {
      final root = XmlDocument.parse(entry.value).rootElement;
      expect(root.descendantsNamed('v:shape').length, 1);
      expect(
          root.descendantsNamed('w:t').single.text, 'Cabeçalho ${entry.key}');
      expect(root.descendantsNamed('v:textpath').last.getAttribute('string'),
          mark.text);
      expect(root.descendantsNamed('v:shape').single.getAttribute('style'),
          contains('z-index:-'));
    }
    final variants = OfficeDocxCodec.regionVariantsOf(imported.headers, schema);
    expect(variants['default']!.childCount, 1);
    expect(variants['default']!.textContent, 'Cabeçalho default');
    final changedMark = mark.copyWith(
        text: 'APROVADO',
        diagonal: false,
        color: '#123456',
        fontFamily: 'Arial',
        sizePt: 48);
    final changed = codec.exportEdited(imported, doc('Corpo editado'),
        pageSetup: setup.copyWith(watermark: changedMark),
        headers: {'default': doc('Cabeçalho editado')});
    imported = codec.import(changed).snapshot;
    expect(OfficeDocxCodec.pageSetupOf(imported).watermark, changedMark);
    expect(
        OfficeDocxCodec.regionVariantsOf(imported.headers, schema)['default']!
            .textContent,
        'Cabeçalho editado');
    for (final xml in headers(changed).values) {
      final root = XmlDocument.parse(xml).rootElement;
      expect(root.descendantsNamed('v:shape').length, 1);
      final ids = root.descendants
          .map((e) => e.getAttribute('id'))
          .whereType<String>()
          .toList();
      expect(ids.toSet().length, ids.length,
          reason: 'IDs de forma/tipo únicos');
    }
    final headerEdited = codec.exportEdited(
        imported, PMNode.fromJSON(schema, imported.body),
        headers: {'default': doc('Novo timbre')});
    expect(
        headers(headerEdited)['default'], contains('PowerPlusWaterMarkObject'));
    final removed = await codec.exportEditedFromDocxAsync(
        changed, imported.sourceMap, PMNode.fromJSON(schema, imported.body),
        pageSetup: setup.copyWith(clearWatermark: true));
    imported = codec.import(removed).snapshot;
    expect(OfficeDocxCodec.pageSetupOf(imported).watermark, isNull);
    expect(OfficeDocxCodec.pageSetupOf(imported).pageColor, '#EAF3FB');
    expect(PMNode.fromJSON(schema, imported.body).textContent, 'Corpo editado');
    for (final xml in headers(removed).values) {
      expect(xml, isNot(contains('PowerPlusWaterMarkObject')));
      expect(
          XmlDocument.parse(xml).rootElement.descendantsNamed('w:t').length, 1);
    }
  });

  test('cria partes relacionadas quando o documento não tinha cabeçalho', () {
    final bytes = codec.exportDocument(doc('Corpo'),
        pageSetup: const PageSetupTwips(
            watermark: OfficePageWatermark(text: 'CÓPIA')));
    expect(headers(bytes).keys, containsAll(['default', 'first', 'even']));
    final snapshot = codec.import(bytes).snapshot;
    expect(snapshot.headers, isEmpty);
    expect(OfficeDocxCodec.pageSetupOf(snapshot).watermark?.text, 'CÓPIA');
    final removed = codec.exportEdited(
        snapshot, PMNode.fromJSON(schema, snapshot.body),
        pageSetup: OfficeDocxCodec.pageSetupOf(snapshot)
            .copyWith(clearWatermark: true));
    for (final xml in headers(removed).values) {
      expect(xml, isNot(contains('PowerPlusWaterMarkObject')));
    }
  });

  test('adicionar e remover mantém imagem, link e relações do cabeçalho', () {
    const src = 'data:image/png;base64,'
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6N6sAAAAASUVORK5CYII=';
    final region = schema.node(
        'doc',
        null,
        Fragment.from([
          schema.node(
              'paragraph',
              null,
              Fragment.from([
                schema.text('Timbre', [
                  schema.marks['link']!.create({'href': 'https://example.com/'})
                ]),
                schema.node('image',
                    {'src': src, 'widthTwips': 300, 'heightTwips': 300}),
              ]))
        ]));
    final original =
        codec.exportDocument(doc('Corpo'), headers: {'default': region});
    final originalFile = DocxReader.read(original);
    final originalHeader = headers(original)['default']!;
    final imported = codec.import(original).snapshot;
    final setup = OfficeDocxCodec.pageSetupOf(imported);
    final marked = codec.exportEdited(
        imported, PMNode.fromJSON(schema, imported.body),
        pageSetup: setup.copyWith(
            watermark: const OfficePageWatermark(text: 'MINUTA')));
    final markedSnapshot = codec.import(marked).snapshot;
    final removed = codec.exportEditedFromDocx(marked, markedSnapshot.sourceMap,
        PMNode.fromJSON(schema, markedSnapshot.body),
        pageSetup: setup);
    for (final bytes in [marked, removed]) {
      final xml = XmlDocument.parse(headers(bytes)['default']!).rootElement;
      final before = XmlDocument.parse(originalHeader).rootElement;
      for (final tag in ['w:drawing', 'w:hyperlink']) {
        expect(xml.descendantsNamed(tag).map((e) => e.toXmlString()).toList(),
            before.descendantsNamed(tag).map((e) => e.toXmlString()).toList());
      }
      final file = DocxReader.read(bytes);
      for (final part in originalFile.package.partNames
          .where((n) => n.contains('/media/') || n.contains('/_rels/header'))) {
        expect(
            file.package.partBytes(part), originalFile.package.partBytes(part));
      }
    }
  });

  test('editar cabeçalho mantém a marca sem override de página', () {
    final bytes =
        File('test/assets/docx/word_watermark.docx').readAsBytesSync();
    final imported = codec.import(bytes).snapshot;
    final saved = codec.exportEditedFromDocx(
        bytes, imported.sourceMap, PMNode.fromJSON(schema, imported.body),
        headers: {'default': doc('Timbre novo')});
    final result = codec.import(saved).snapshot;
    expect(OfficeDocxCodec.pageSetupOf(result).watermark?.text, 'MINUTA');
    expect(
        OfficeDocxCodec.regionVariantsOf(result.headers, schema)['default']!
            .textContent,
        'Timbre novo');
    final root = XmlDocument.parse(headers(saved)['default']!).rootElement;
    expect(root.descendantsNamed('v:shape').length, 1);
    expect(root.childrenNamed('w:p').length, 1,
        reason: 'preservar a marca não acrescenta uma linha ao cabeçalho');
  });
}
