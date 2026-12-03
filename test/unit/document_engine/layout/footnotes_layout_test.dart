import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();

  PMNode footnote(String id, String text) => schema.node('footnote', {
        'noteId': id,
        'noteDoc': officeNewFootnoteContent(schema, text: text).toJSON(),
      });

  PMNode paragraph(List<PMNode> inline) =>
      schema.node('paragraph', null, Fragment.fromArray(inline));

  String textOf(BlockFragment fragment) => fragment.lines
      .expand((line) => line.segments)
      .map((segment) => segment.text)
      .join();

  test('numeração posicional e formatos', () {
    const decimal = OfficeFootnoteNumbering();
    expect([for (var i = 0; i < 3; i++) decimal.label(i)], ['1', '2', '3']);
    expect(const OfficeFootnoteNumbering(format: 'lowerRoman').label(3), 'iv');
    expect(const OfficeFootnoteNumbering(format: 'upperLetter').label(27), 'BB');
    expect(const OfficeFootnoteNumbering(format: 'chicago').label(4), '**');
    expect(const OfficeFootnoteNumbering(start: 5).label(0), '5');
  });

  test('a chamada vira sobrescrito numerado e a nota vai ao pé da página', () {
    final doc = schema.node('doc', null, Fragment.fromArray([
      paragraph([schema.text('Prazo'), footnote('7', 'Lei 14.133/2021.')]),
      paragraph([
        schema.text('Valor'),
        footnote('3', 'Estimado.'),
        schema.text(' e outro'),
      ]),
    ]));
    final graph = LayoutComposer().compose(doc);
    final page = graph.pages.single;
    final body = page.fragments.whereType<BlockFragment>().toList();
    expect(textOf(body[0]), 'Prazo1');
    expect(textOf(body[1]), 'Valor2 e outro');
    final reference = body[0].lines.first.segments.last;
    expect(reference.footnote?.noteId, '7');
    expect(reference.style.baselineShiftPt, greaterThan(0));

    expect(page.footnotes.map((note) => note.noteId), ['7', '3']);
    expect(page.footnotes.map((note) => note.label), ['1', '2']);
    expect(textOf(page.footnotes[0].fragments.first), '1 Lei 14.133/2021.');
    expect(page.footnoteSeparatorYTwips, isNotNull);
    // As notas terminam no pé da área de corpo.
    final last = page.footnotes.last;
    expect(last.yTwips + last.heightTwips, page.setup.contentHeightTwips);
    expect(page.footnoteSeparatorYTwips!, lessThan(page.footnotes.first.yTwips));
    // O corpo não invade a área das notas.
    final bodyBottom = body.last.yTwips + body.last.heightTwips;
    expect(bodyBottom, lessThanOrEqualTo(page.footnoteSeparatorYTwips!));
  });

  test('a linha da chamada muda de página quando a nota não cabe', () {
    PMNode docWith(int fillers, PMNode? note) =>
        schema.node('doc', null, Fragment.fromArray([
          for (var i = 0; i < fillers; i++) paragraph([schema.text('Linha $i')]),
          paragraph([schema.text('Chamada'), if (note != null) note]),
        ]));
    int pageOfCall(PageGraph graph) => graph.pages.indexWhere((page) => page
        .fragments
        .whereType<BlockFragment>()
        .any((fragment) => textOf(fragment).startsWith('Chamada')));

    // O maior número de linhas que ainda deixa a chamada na página 1.
    var fillers = 1;
    while (pageOfCall(LayoutComposer().compose(docWith(fillers + 1, null))) == 0) {
      fillers++;
    }
    final longNote = List.filled(12, 'Texto longo da nota de rodapé.').join(' ');
    final graph = LayoutComposer().compose(docWith(fillers, footnote('1', longNote)));
    expect(pageOfCall(graph), 1, reason: 'a nota não cabe no pé da página 1');
    expect(graph.pages[0].footnotes, isEmpty);
    expect(graph.pages[1].footnotes.single.noteId, '1');
    for (final page in graph.pages) {
      if (page.footnotes.isEmpty) continue;
      final body = page.fragments.whereType<BlockFragment>();
      final bottom = body
          .map((fragment) => fragment.yTwips + fragment.heightTwips)
          .fold<int>(0, (a, b) => a > b ? a : b);
      expect(bottom, lessThanOrEqualTo(page.footnoteSeparatorYTwips!));
    }
  });

  test('marca personalizada não consome número', () {
    final custom = schema.node('footnote', {
      'noteId': '1',
      'customMark': true,
      'noteDoc': officeNewFootnoteContent(schema, text: 'asterisco').toJSON(),
    });
    final doc = schema.node('doc', null, Fragment.fromArray([
      paragraph([schema.text('A'), custom, schema.text('*')]),
      paragraph([schema.text('B'), footnote('2', 'numerada')]),
    ]));
    final page = LayoutComposer().compose(doc).pages.single;
    expect(page.footnotes.map((note) => note.label), ['', '1']);
  });

  test('inserir nota acima renumera a página reaproveitada', () {
    final paragraphs = [
      for (var i = 0; i < 160; i++)
        paragraph([
          schema.text('Parágrafo $i'),
          if (i == 150) footnote('9', 'nota final'),
        ])
    ];
    final composer = LayoutComposer();
    final before =
        composer.compose(schema.node('doc', null, Fragment.fromArray(paragraphs)));
    final edited = [...paragraphs];
    edited[0] = paragraph([schema.text('Parágrafo 0'), footnote('10', 'nova')]);
    final doc = schema.node('doc', null, Fragment.fromArray(edited));
    final after = composer.composeIncremental(
      doc,
      previous: before,
      changedFromDocPos: 1,
    );
    final labels = [
      for (final page in after.pages)
        for (final note in page.footnotes) note.label
    ];
    expect(labels, ['1', '2']);
    expect(after.pages.length, LayoutComposer().compose(doc).pages.length);
  });

  test('PDF desenha as notas', () {
    final doc = schema.node('doc', null, Fragment.fromArray([
      paragraph([schema.text('Prazo'), footnote('1', 'Nota no PDF.')]),
    ]));
    final graph = LayoutComposer().compose(doc);
    final bytes = PageGraphPdfRenderer().render(graph);
    expect(bytes.length, greaterThan(500));
  });
}
