import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();

  PMNode region(String text) => schema.node('doc', null,
      Fragment.from(schema.node('paragraph', null, Fragment.from(schema.text(text)))));

  String textOf(Object? node) {
    if (node == null) return '';
    final doc = node is PMNode ? node : PMNode.fromJSON(schema, node as Map<String, dynamic>);
    return doc.textBetween(0, doc.content.size, blockSeparator: '\n');
  }

  /// Três seções, cada uma com UMA página (quebra de seção força página).
  PMNode body() => schema.node('doc', null, Fragment.fromArray([
        schema.node('paragraph', {
          'style': {'sectionBreak': true}
        }, Fragment.from(schema.text('Corpo da seção 1'))),
        schema.node('paragraph', {
          'style': {'sectionBreak': true}
        }, Fragment.from(schema.text('Corpo da seção 2'))),
        schema.node(
            'paragraph', null, Fragment.from(schema.text('Corpo da seção 3'))),
      ]));

  const setups = [PageSetupTwips(), PageSetupTwips(), PageSetupTwips()];

  Uint8List threeSectionDocx() => OfficeDocxCodec(schema: schema).exportDocument(
        body(),
        sectionSetups: setups,
        sectionRegions: {
          0: OfficeSectionRegionEdits(headers: {'default': region('Cabeçalho A')}),
          // Seção 1 não define nada: "Igual ao anterior".
          2: OfficeSectionRegionEdits(
            headers: {
              'default': region('Cabeçalho C'),
              'first': region('Capa da seção 3'),
            },
            footers: {'default': region('Rodapé C')},
            titlePage: true,
          ),
        },
      );

  List<String> headersPerPage(OfficeDocumentSnapshot snapshot) {
    final graph = LayoutComposer(
      sections: OfficeDocxCodec.pageSetupsOf(snapshot),
      sectionRegions: OfficeDocxCodec.sectionRegionsOf(snapshot, schema),
    ).compose(PMNode.fromJSON(schema, snapshot.body));
    return [
      for (final page in graph.pages)
        page.header
            .expand((fragment) => fragment.lines)
            .expand((line) => line.segments)
            .map((segment) => segment.text)
            .join()
    ];
  }

  test('importa referências próprias por seção e a herança', () {
    final snapshot =
        OfficeDocxCodec(schema: schema).import(threeSectionDocx()).snapshot;
    final sections = snapshot.resources.sections;
    expect(sections, hasLength(3));
    expect(sections[0]['headerTypes'], ['default']);
    expect(sections[1]['headerTypes'], isEmpty, reason: 'vinculada à anterior');
    expect((sections[2]['headerTypes'] as List).toSet(), {'default', 'first'});
    expect(sections[2]['titlePage'], isTrue);
    expect(textOf(snapshot.headers['s0:default']), 'Cabeçalho A');
    expect(textOf(snapshot.headers['default']), 'Cabeçalho C');
    expect(textOf(snapshot.headers['first']), 'Capa da seção 3');

    final regions = OfficeDocxCodec.sectionRegionsOf(snapshot, schema);
    expect(regions, hasLength(3));
    expect(regions[1].headers, isEmpty);
    expect(regions[2].titlePage, isTrue);
  });

  test('cada página mostra o cabeçalho da SUA seção', () {
    final snapshot =
        OfficeDocxCodec(schema: schema).import(threeSectionDocx()).snapshot;
    expect(headersPerPage(snapshot),
        ['Cabeçalho A', 'Cabeçalho A', 'Capa da seção 3']);
  });

  test('desvincular a seção 2 e depois revincular a seção 3', () {
    final codec = OfficeDocxCodec(schema: schema);
    final snapshot = codec.import(threeSectionDocx()).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);

    final unlinked = codec.import(codec.exportEdited(snapshot, doc,
        sectionRegions: {
          1: OfficeSectionRegionEdits(headers: {'default': region('Cabeçalho B')}),
        })).snapshot;
    expect(unlinked.resources.sections[1]['headerTypes'], ['default']);
    expect(textOf(unlinked.headers['s1:default']), 'Cabeçalho B');
    expect(textOf(unlinked.headers['s0:default']), 'Cabeçalho A',
        reason: 'a seção anterior não pode mudar');
    expect(headersPerPage(unlinked),
        ['Cabeçalho A', 'Cabeçalho B', 'Capa da seção 3']);

    final relinked = codec.import(codec.exportEdited(
        unlinked, PMNode.fromJSON(schema, unlinked.body),
        sectionRegions: {
          2: const OfficeSectionRegionEdits(
              headers: {'first': null}, titlePage: false),
        })).snapshot;
    expect(relinked.resources.sections[2]['headerTypes'], ['default']);
    expect(relinked.resources.sections[2]['titlePage'], isFalse);
    expect(headersPerPage(relinked),
        ['Cabeçalho A', 'Cabeçalho B', 'Cabeçalho C']);
  });

  test('parte compartilhada entre seções nunca é reescrita no lugar', () {
    final codec = OfficeDocxCodec(schema: schema);
    // Seções 0 e 2 com a MESMA parte: copiar a referência da seção 2 para a
    // seção 0 no XML simula um pacote gerado por outro editor.
    var snapshot = codec.import(threeSectionDocx()).snapshot;
    final parts = snapshot.resources.opaqueParts;
    final document = parts.firstWhere((p) => p['uri'] == 'word/document.xml');
    final xml = document['data'] as String;
    final finalRef = RegExp(r'<w:headerReference w:type="default" r:id="(rId\d+)"')
        .allMatches(xml)
        .last
        .group(1)!;
    final shared = xml.replaceFirstMapped(
        RegExp(r'<w:headerReference w:type="default" r:id="(rId\d+)"'),
        (m) => '<w:headerReference w:type="default" r:id="$finalRef"');
    final patched = OfficeDocumentSnapshot.fromJson({
      ...snapshot.toJson(),
      'resources': {
        ...snapshot.resources.toJson(),
        'opaqueParts': [
          for (final part in parts)
            part['uri'] == 'word/document.xml' ? {...part, 'data': shared} : part
        ],
      },
    });
    snapshot = codec.import(codec.export(patched)).snapshot;
    expect(headersPerPage(snapshot).first, 'Cabeçalho C');

    final edited = codec.import(codec.exportEdited(
        snapshot, PMNode.fromJSON(schema, snapshot.body),
        sectionRegions: {
          0: OfficeSectionRegionEdits(headers: {'default': region('Só a seção 1')}),
        })).snapshot;
    expect(headersPerPage(edited),
        ['Só a seção 1', 'Só a seção 1', 'Capa da seção 3']);
    expect(textOf(edited.headers['default']), 'Cabeçalho C',
        reason: 'a parte da seção final não pode ter mudado');
  });

  test('PDF do backend usa os cabeçalhos por seção', () {
    final snapshot =
        OfficeDocxCodec(schema: schema).import(threeSectionDocx()).snapshot;
    final pdf = OfficePdfService().fromSnapshot(snapshot);
    expect(pdf.pageCount, 3);
  });
}
