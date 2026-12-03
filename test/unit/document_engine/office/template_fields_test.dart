import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  final bold = schema.marks['bold']!.create();

  PMNode paragraph(List<PMNode> inline) =>
      schema.node('paragraph', null, Fragment.fromArray(inline));
  PMNode doc(List<PMNode> blocks) =>
      schema.node('doc', null, Fragment.fromArray(blocks));
  String textOf(PMNode node) => node.textBetween(0, node.content.size, blockSeparator: '\n', leafText: (n) => n.type.name == 'hardBreak' ? ' ' : '');

  test('encontra marcadores na ordem e com nomes distintos', () {
    final d = doc([
      paragraph([schema.text('Ao {{orgao}}, processo {{ numero_processo }}.')]),
      paragraph([schema.text('Assina: {{orgao}}')]),
    ]);
    final fields = officeFindTemplateFields(d);
    expect(fields.map((f) => f.name),
        ['orgao', 'numero_processo', 'orgao']);
    expect(officeTemplateFieldNames(d), ['orgao', 'numero_processo']);
    expect(d.textBetween(fields[1].from, fields[1].to), '{{ numero_processo }}');
  });

  test('marcador fragmentado em runs com marcas diferentes é um só', () {
    final d = doc([
      paragraph([
        schema.text('Processo ', null),
        schema.text('{{nume', [bold]),
        schema.text('ro}} fim'),
      ]),
    ]);
    final filled = officeFillTemplate(d, {'numero': '12.345/2026'});
    expect(textOf(filled), 'Processo 12.345/2026 fim');
    // O valor herda as marcas do PRIMEIRO caractere do marcador.
    final valueNode = filled.firstChild!.child(1);
    expect(valueNode.text, '12.345/2026');
    expect(valueNode.marks.map((m) => m.type.name), ['bold']);
  });

  test('quebra de linha no valor vira hardBreak', () {
    final d = doc([paragraph([schema.text('{{endereco}}')])]);
    final filled = officeFillTemplate(d, {'endereco': 'Rua A, 1\nCentro'});
    final p = filled.firstChild!;
    expect(p.childCount, 3);
    expect(p.child(1).type.name, 'hardBreak');
  });

  test('lacuna sem valor: keep, remove e error', () {
    final d = doc([paragraph([schema.text('A {{x}} B {{y}}')])]);
    expect(textOf(officeFillTemplate(d, {'x': '1'})), 'A 1 B {{y}}');
    expect(
        textOf(officeFillTemplate(d, {'x': '1'},
            missing: OfficeTemplateMissing.remove)),
        'A 1 B ');
    expect(
        () => officeFillTemplate(d, {'x': '1'},
            missing: OfficeTemplateMissing.error),
        throwsA(isA<OfficeTemplateMissingValues>()
            .having((e) => e.names, 'names', {'y'})));
  });

  test('sintaxe configurável («nome»)', () {
    final d = doc([paragraph([schema.text('Prezado «nome»,')])]);
    expect(
        textOf(officeFillTemplate(d, {'nome': 'Sr. Prefeito'},
            syntax: OfficeTemplateSyntax.guillemets)),
        'Prezado Sr. Prefeito,');
  });

  test('MERGEFIELD do Word: troca o RESULTADO e mantém o campo', () {
    PMNode marker(String kind, {String? command, String? xml}) =>
        schema.node('opaqueInline', {
          'insert': {
            'qname': 'w:fldChar',
            'officeXml': xml ?? '',
            'runContent': true,
            'fieldMarker': kind,
            if (command != null) 'fieldCommand': command,
          }
        });
    final d = doc([
      paragraph([
        schema.text('Órgão: '),
        marker('begin'),
        marker('instruction',
            xml: '<w:r><w:instrText xml:space="preserve"> MERGEFIELD orgao '
                '</w:instrText></w:r>'),
        marker('separate', command: 'MERGEFIELD'),
        schema.text('«orgao»'),
        marker('end'),
      ]),
    ]);
    final fields = officeFindTemplateFields(d);
    expect(fields, hasLength(1), reason: 'o «orgao» é o resultado do campo');
    expect(fields.single.kind, OfficeTemplateFieldKind.wordField);
    expect(fields.single.text, '«orgao»');
    final filled = officeFillTemplate(d, {'orgao': 'SEMAD'});
    expect(textOf(filled).contains('SEMAD'), isTrue);
    final markers = <String>[];
    filled.descendants((node, pos, parent, index) {
      final insert = node.attrs['insert'];
      if (insert is Map && insert['fieldMarker'] != null) {
        markers.add('${insert['fieldMarker']}');
      }
      return true;
    });
    expect(markers, ['begin', 'instruction', 'separate', 'end']);
  });

  test('modelo DOCX → DOCX preenchido no corpo e no cabeçalho', () {
    final codec = OfficeDocxCodec(schema: schema);
    final body = doc([
      paragraph([schema.text('OFÍCIO Nº {{numero}}')]),
      paragraph([schema.text('Ao {{destinatario}}')]),
      paragraph([schema.text('Texto fixo sem lacuna.')]),
    ]);
    final header = doc([paragraph([schema.text('{{orgao}}')])]);
    final template = codec.exportDocument(body, headers: {'default': header});
    final output = officeFillDocxTemplate(template, {
      'numero': '15/2026',
      'destinatario': 'Gabinete do Prefeito',
      'orgao': 'Secretaria de Administração',
    });
    final reopened = OfficeDocxCodec(schema: schema).import(output).snapshot;
    final reopenedBody = PMNode.fromJSON(schema, reopened.body);
    expect(textOf(reopenedBody),
        'OFÍCIO Nº 15/2026\nAo Gabinete do Prefeito\nTexto fixo sem lacuna.');
    final reopenedHeader =
        PMNode.fromJSON(schema, reopened.headers['default']!);
    expect(textOf(reopenedHeader), 'Secretaria de Administração');
    expect(officeTemplateFieldNames(reopenedBody), isEmpty);
  });

  test('lacunas dentro de notas de rodapé', () {
    final note = schema.node('footnote', {
      'noteId': '1',
      'noteDoc': officeNewFootnoteContent(schema, text: 'Processo nº {{processo}}.')
          .toJSON(),
    });
    final body = doc([
      paragraph([schema.text('Prazo {{prazo}}'), note]),
    ]);
    expect(officeTemplateFieldNames(body), ['prazo', 'processo']);
    expect(
        () => officeFillTemplate(body, {'prazo': '30 dias'},
            missing: OfficeTemplateMissing.error),
        throwsA(isA<OfficeTemplateMissingValues>()));
    final filled = officeFillTemplate(
        body, {'prazo': '30 dias', 'processo': '123/2026'});
    final notes = officeFootnotesIn(filled);
    expect(officeFootnoteText(notes.single), 'Processo nº 123/2026.');
    expect(textOf(filled), 'Prazo 30 dias');
    // Exporta com a nota preenchida.
    final codec = OfficeDocxCodec(schema: schema);
    final reopened = codec.import(officeFillDocxTemplate(
        codec.exportDocument(body), {'prazo': '5 dias', 'processo': '9/2026'}));
    expect(
        officeFootnotesIn(PMNode.fromJSON(schema, reopened.snapshot.body))
            .map(officeFootnoteText),
        ['Processo nº 9/2026.']);
  });
}
