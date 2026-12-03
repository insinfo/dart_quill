/// Fase 5 — LayoutComposer + PageGraph + PdfRenderer.
///
/// O invariante central da arquitetura: o editor e o PDF consomem o MESMO
/// PageGraph — o teste de paridade confere que o texto da página N do grafo
/// é exatamente o texto da página N do PDF. E a fragmentação por LINHA:
/// um parágrafo que não cabe atravessa páginas sem virar dois nós.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/fonts/font_registry.dart';

import '../../../support/pdf_reader.dart';

void main() {
  final schema = officeQuillSchema();

  PMNode docOf(List<PMNode> blocks) =>
      schema.node('doc', null, Fragment.from(blocks));

  PMNode paragraph(String text) =>
      schema.node('paragraph', null, Fragment.from([schema.text(text)]));

  group('LayoutComposer', () {
    test('documento curto cabe numa página', () {
      final graph = LayoutComposer()
          .compose(docOf([paragraph('linha um'), paragraph('linha dois')]));
      expect(graph.pages, hasLength(1));
      expect(graph.pages.first.fragments, hasLength(2));
      final first = graph.pages.first.fragments[0];
      final second = graph.pages.first.fragments[1];
      expect(second.yTwips, first.yTwips + first.heightTwips,
          reason: 'fragments empilham sem sobreposição');
    });

    test('aliases tipográficos usam a mesma métrica da saída correspondente',
        () {
      const sample = 'iiii WWWW 0123456789';
      ({int width, int height, int ascent}) metricsOf(String family) {
        final marked = schema.text(sample, [
          schema.marks['font']!.create({'value': family}),
        ]);
        final graph = LayoutComposer().compose(docOf([
          schema.node('paragraph', null, Fragment.from([marked])),
        ]));
        final line =
            (graph.pages.single.fragments.single as BlockFragment).lines.single;
        return (
          width: line.widthTwips,
          height: line.heightTwips,
          ascent: line.ascentTwips,
        );
      }

      final arial = metricsOf('Arial');
      final calibri = metricsOf('Calibri');
      final times = metricsOf('Times New Roman');
      final courier = metricsOf('Courier New');
      expect(metricsOf('Ecofont_Spranq_eco_Sans'), calibri);
      expect(metricsOf('__DQ_MISSING_OFFICE_FONT_9F2C__'), arial);
      expect(metricsOf('serif'), times);
      expect(metricsOf('Cambria'), times);
      expect(metricsOf('monospace'), courier);
      expect(metricsOf('Consolas'), courier);
      expect(times.width, isNot(arial.width));
      expect(courier.width, isNot(arial.width));
      expect(calibri.width, isNot(arial.width));
    });

    test('cache e tabulações respeitam métricas de negrito e itálico', () {
      final cache = LayoutMeasurementCache();
      final registry = FontRegistry.instance;
      const label = 'MMMMiiii';
      for (final variant in [(false, false), (true, false), (false, true), (true, true)]) {
        final marks = [
          if (variant.$1) schema.marks['bold']!.create(),
          if (variant.$2) schema.marks['italic']!.create(),
        ];
        final doc = docOf([schema.node('paragraph', {'style': {
          'family': 'Times New Roman', 'sizePt': 14,
          'tabs': [{'posTwips': 9000, 'val': 'right'}],
        }}, Fragment.from([schema.text('$label\t23', marks)]))]);
        final graph = LayoutComposer(measurementCache: cache).compose(doc);
        final line = (graph.pages.single.fragments.single as BlockFragment).lines.single;
        final metrics = registry.lookup('Times New Roman', bold: variant.$1, italic: variant.$2)!;
        expect(line.segments.first.widthTwips, (metrics.measureWidth(label, 14) * 20).round());
        expect(line.widthTwips, 9000);
      }
      expect(cache.length, 8, reason: 'duas palavras para cada uma das quatro faces');
    });

    test('espaçamento múltiplo não multiplica a altura da imagem inline', () {
      final image = schema.node('image', {
        'src': 'data:image/png;base64,AA==',
        'width': 1200,
        'height': 2700,
      });
      BlockFragment composeImage(int line, String rule) {
        final document = docOf([
          schema.node('paragraph', {
            'style': {'family': 'Arial', 'sizePt': 10,
              'lineTwips': line, 'lineRule': rule},
          }, Fragment.from([image])),
        ]);
        return LayoutComposer().compose(document).pages.single.fragments.single
            as BlockFragment;
      }
      for (final spacing in [240, 276, 360, 480]) {
        final line = composeImage(spacing, 'auto').lines.single;
        expect(line.heightTwips, 2700,
            reason: 'a imagem reserva sua altura física; o múltiplo regula o texto');
        expect(line.segments.single.imageHeightTwips, 2700);
      }
      expect(composeImage(3000, 'atLeast').lines.single.heightTwips, 3000);
      expect(composeImage(2000, 'atLeast').lines.single.heightTwips, 2700);
      expect(composeImage(240, 'exact').lines.single.heightTwips, 240,
          reason: 'a altura exata continua explícita mesmo com objeto maior');
    });

    test('imagem com texto usa baseline e reserva descendentes como no Word', () {
      for (final spacing in [240, 276, 480]) {
        final paragraph = schema.node('paragraph', {'style': {
          'family': 'Arial', 'sizePt': 10, 'lineTwips': spacing, 'lineRule': 'auto',
        }}, Fragment.from([
          schema.text('Aa '),
          schema.node('image', {'src': 'data:image/png;base64,AA==',
            'width': 600, 'height': 900}),
          schema.text(' gyp'),
        ]));
        final line = (LayoutComposer().compose(docOf([paragraph])).pages.single
            .fragments.single as BlockFragment).lines.single;
        expect(line.ascentTwips, 900, reason: 'a base da imagem é a baseline');
        expect(line.heightTwips, {240: 946, 276: 981, 480: 1176}[spacing],
            reason: 'descendentes e entrelinha ficam abaixo da imagem');
      }
    });

    test('sobrescrito e subscrito reduzem glifos sem alterar o tamanho fonte do modelo', () {
      final size = schema.marks['size']!.create({'value': '20pt'});
      final normal = schema.text('2', [size]);
      final superText = schema.text('2', [size, schema.marks['script']!.create({'value': 'super'})]);
      final subText = schema.text('2', [size, schema.marks['script']!.create({'value': 'sub'})]);
      final paragraph = schema.node('paragraph', {'style': {
        'family': 'Arial', 'sizePt': 20,
      }}, Fragment.from([normal, superText, subText]));
      final doc = docOf([paragraph]);
      final before = doc.toJSON();
      final line = (LayoutComposer().compose(doc).pages.single.fragments.single
          as BlockFragment).lines.single;
      expect(line.segments[1].widthTwips, lessThan(line.segments[0].widthTwips));
      expect(line.segments[2].widthTwips, line.segments[1].widthTwips);
      expect(line.segments[1].style.baselineShiftPt, greaterThan(0));
      expect(line.segments[2].style.baselineShiftPt, lessThan(0));
      expect(line.segments[1].style.sizePt, closeTo(12.96, .1),
          reason: 'referência Arial 20 pt exportada pelo Word');
      expect(doc.toJSON(), before);
      final codec = OfficeDocxCodec(schema: schema);
      final snapshot = codec.import(codec.exportDocument(doc)).snapshot;
      final restored = PMNode.fromJSON(schema, snapshot.body);
      final restoredLine = (LayoutComposer().compose(restored).pages.single
          .fragments.single as BlockFragment).lines.single;
      expect(restoredLine.segments.map((s) => s.style.baselineShiftPt), [0, 7, -2]);
    });

    test('muitos parágrafos fragmentam em várias páginas', () {
      final blocks = [
        for (var i = 0; i < 200; i++)
          paragraph('Parágrafo $i com texto suficiente para uma linha real.')
      ];
      final graph = LayoutComposer().compose(docOf(blocks));
      expect(graph.pages.length, greaterThan(1));
      final capacity = graph.pages.first.setup.contentHeightTwips;
      for (final page in graph.pages) {
        for (final fragment in page.fragments) {
          expect(fragment.yTwips + fragment.heightTwips,
              lessThanOrEqualTo(capacity),
              reason: 'página ${page.index}: fragment dentro da área útil');
        }
      }
    });

    test('parágrafo maior que a página atravessa em granularidade de LINHA',
        () {
      final long = paragraph(List.generate(2000, (i) => 'palavra$i').join(' '));
      final graph = LayoutComposer().compose(docOf([long]));
      expect(graph.pages.length, greaterThan(1));
      final first = graph.pages.first.fragments.single as BlockFragment;
      final second = graph.pages[1].fragments.first as BlockFragment;
      expect(first.continuesOnNextPage, isTrue);
      expect(second.continuesFromPreviousPage, isTrue);
      expect(first.docPos, second.docPos,
          reason: 'o MESMO nó produz os dois fragments');
      expect(second.marker, isNull);
    });

    test('determinístico: duas composições dão o mesmo grafo', () {
      final doc = docOf([
        for (var i = 0; i < 50; i++) paragraph('linha $i de conteúdo estável')
      ]);
      String signature(PageGraph g) => jsonEncode([
            for (final page in g.pages)
              [
                for (final f in page.fragments)
                  [
                    f.docPos,
                    f.yTwips,
                    f.heightTwips,
                    if (f is BlockFragment)
                      for (final l in f.lines) [l.charStart, l.charEnd]
                  ]
              ]
          ]);
      expect(signature(LayoutComposer().compose(doc)),
          signature(LayoutComposer().compose(doc)));
    });

    test('PositionMap responde a página de uma posição', () {
      final blocks = [
        for (var i = 0; i < 200; i++)
          paragraph('Parágrafo $i para o mapa de posições ficar denso.')
      ];
      final graph = LayoutComposer().compose(docOf(blocks));
      expect(graph.pages.length, greaterThan(1));
      // a primeira posição está na página 0; a última, na última página.
      expect(graph.positionMap.pageOf(1), 0);
      final lastEntry = graph.positionMap.entries.last;
      expect(graph.positionMap.pageOf(lastEntry.docPosStart),
          graph.pages.length - 1);
    });

    test('heading sai maior e listItem sai com marcador e recuo', () {
      final doc = docOf([
        schema.node(
            'heading', {'level': 1}, Fragment.from([schema.text('Título')])),
        schema.node('listItem', {'kind': 'ordered'},
            Fragment.from([schema.text('item')])),
      ]);
      final graph = LayoutComposer().compose(doc);
      final fragments = graph.pages.first.fragments.cast<BlockFragment>();
      expect(fragments[0].lines.first.heightTwips,
          greaterThan(fragments[1].lines.first.heightTwips),
          reason: 'H1 é maior que texto de lista');
      expect(fragments[1].marker, '1. ');
      expect(fragments[1].indentTwips, greaterThan(0));
    });
  });

  group('PdfRenderer — o MESMO PageGraph', () {
    test('o PDF tem o mesmo número de páginas do grafo', () {
      final blocks = [
        for (var i = 0; i < 200; i++)
          paragraph('Parágrafo $i indo para o PDF pelo grafo.')
      ];
      final graph = LayoutComposer().compose(docOf(blocks));
      final pdf = PdfReader(PageGraphPdfRenderer().render(graph));
      expect(pdf.pageCount, graph.pages.length);
    });

    test('paridade por página: o texto da página N do grafo está na página N',
        () {
      final blocks = [
        for (var i = 0; i < 120; i++)
          paragraph('Sentença número $i com conteúdo distinto.')
      ];
      final graph = LayoutComposer().compose(docOf(blocks));
      expect(graph.pages.length, greaterThan(1));
      final streams = PdfReader(PageGraphPdfRenderer().render(graph))
          .decodedStreams
          .where((s) => s.contains('Tj'))
          .toList();
      expect(streams.length, graph.pages.length);
      for (var p = 0; p < graph.pages.length; p++) {
        for (final fragment
            in graph.pages[p].fragments.whereType<BlockFragment>()) {
          for (final line in fragment.lines) {
            for (final segment in line.segments) {
              // WinAnsi escapa acentos como octal no stream: amostra ASCII.
              final word = segment.text.split(' ').firstWhere(
                  (w) => RegExp(r'^[A-Za-z0-9]{4,}$').hasMatch(w),
                  orElse: () => '');
              if (word.isEmpty) continue;
              expect(streams[p], contains(word),
                  reason: '"$word" do grafo pág. $p tem de estar no PDF '
                      'pág. $p');
              break; // uma amostra por linha basta
            }
          }
        }
      }
    });

    test('tabela compõe TableFragment e fragmenta por linha de tabela', () {
      // 60 linhas de tabela não cabem numa página: o MESMO nó produz
      // fragments em páginas consecutivas.
      final rows = <PMNode>[];
      for (var r = 0; r < 60; r++) {
        rows.add(schema.node(
            'tableRow',
            {'rowId': 'r$r'},
            Fragment.from([
              schema.node(
                  'tableCell',
                  {'cellId': 'a$r'},
                  Fragment.from([
                    paragraph('célula A da linha $r'),
                  ])),
              schema.node(
                  'tableCell',
                  {'cellId': 'b$r'},
                  Fragment.from([
                    paragraph('célula B $r'),
                  ])),
            ])));
      }
      final table = schema.node(
          'table',
          {
            'colWidths': [
              {'width': '300'},
              {'width': '300'},
            ],
          },
          Fragment.from(rows));
      final graph = LayoutComposer().compose(docOf([table]));
      expect(graph.pages.length, greaterThan(1));
      final first = graph.pages.first.fragments.single as TableFragment;
      final second = graph.pages[1].fragments.first as TableFragment;
      expect(first.continuesOnNextPage, isTrue);
      expect(second.continuesFromPreviousPage, isTrue);
      expect(first.docPos, second.docPos,
          reason: 'a MESMA tabela produz os fragments');
      final totalRows = graph.pages
          .expand((p) => p.fragments)
          .whereType<TableFragment>()
          .expand((f) => f.rows)
          .length;
      expect(totalRows, 60, reason: 'nenhuma linha se perde na fragmentação');

      // E o PDF desenha as grades: um retângulo por célula.
      final streams = PdfReader(PageGraphPdfRenderer().render(graph))
          .decodedStreams
          .join('\n');
      final rects = RegExp(r'(?:[-\d.]+ ){4}re S').allMatches(streams).length;
      expect(rects, 120, reason: '60 linhas × 2 células');
    });

    test('face embutida: CID no PDF e medição pela hmtx real', () {
      final bytes =
          File('test/assets/fonts/Inter-Regular.ttf').readAsBytesSync();
      final fonts = LayoutFontSet([LayoutFontFace('Inter', bytes)]);
      final doc = docOf([
        schema.node(
            'paragraph',
            null,
            Fragment.from([
              schema.text('Acentuação perfeita — “aspas” e travessão', [
                schema.marks['font']!.create({'value': 'Inter'})
              ]),
            ])),
      ]);
      // O MESMO conjunto de faces nas duas pontas.
      final graph = LayoutComposer(fonts: fonts).compose(doc);
      final pdf = PageGraphPdfRenderer(fonts: fonts).render(graph);
      final raw = String.fromCharCodes(pdf);
      expect(raw, contains('/Identity-H'),
          reason: 'a face tem de entrar como CID');
      expect(raw, contains('/FontFile2'),
          reason: 'o programa da fonte (subset) tem de estar embutido');
      final streams = PdfReader(pdf).decodedStreams.join('\n');
      expect(
          RegExp(r'<[0-9a-f]+> Tj').hasMatch(streams) ||
              RegExp(r'\[<[0-9a-f]+>').hasMatch(streams),
          isTrue,
          reason: 'o texto sai como string hex CID (Tj ou TJ): $streams');

      // Sem a face, a medição muda: a largura da linha difere entre os
      // dois grafos — prova de que a hmtx REAL foi usada na medição.
      final without = LayoutComposer().compose(doc);
      final lineWith = (graph.pages.first.fragments.first as BlockFragment)
          .lines
          .first
          .widthTwips;
      final lineWithout = (without.pages.first.fragments.first as BlockFragment)
          .lines
          .first
          .widthTwips;
      expect(lineWith, isNot(lineWithout),
          reason: 'métrica da Inter difere da Arial embarcada');
    });

    test('alias OOXML usa a face Calibri fornecida no composer e no PDF', () {
      final bytes =
          File('test/assets/fonts/Inter-Regular.ttf').readAsBytesSync();
      // O programa de teste é Inter, mas a família exposta é Calibri: isso
      // permite provar a resolução Ecofont -> Calibri sem distribuir Calibri.
      final fonts = LayoutFontSet([LayoutFontFace('Calibri', bytes)]);
      final doc = docOf([
        schema.node(
          'paragraph',
          null,
          Fragment.from([
            schema.text('Ecofont com face compatível — ação', [
              schema.marks['font']!
                  .create({'value': 'Ecofont_Spranq_eco_Sans'}),
            ]),
          ]),
        ),
      ]);

      final withFace = LayoutComposer(fonts: fonts).compose(doc);
      final fallback = LayoutComposer().compose(doc);
      final withWidth = (withFace.pages.first.fragments.first as BlockFragment)
          .lines
          .first
          .widthTwips;
      final fallbackWidth =
          (fallback.pages.first.fragments.first as BlockFragment)
              .lines
              .first
              .widthTwips;
      expect(withWidth, isNot(fallbackWidth));

      final pdf = PageGraphPdfRenderer(fonts: fonts).render(withFace);
      expect(String.fromCharCodes(pdf), contains('/Identity-H'));
      expect(
        PdfReader(pdf).decodedStreams.join('\n'),
        matches(RegExp(r'(?:<[0-9a-f]+> Tj|\[<[0-9a-f]+>)')),
      );
    });

    test('cache compartilhado distingue fallback de face fornecida', () {
      final bytes =
          File('test/assets/fonts/Inter-Regular.ttf').readAsBytesSync();
      final fonts = LayoutFontSet([LayoutFontFace('Inter', bytes)]);
      final measurements = LayoutMeasurementCache();
      final doc = docOf([
        schema.node(
          'paragraph',
          null,
          Fragment.from([
            schema.text('AVALIAÇÃO tipográfica', [
              schema.marks['font']!.create({'value': 'Inter'}),
            ]),
          ]),
        ),
      ]);

      int lineWidth(PageGraph graph) =>
          (graph.pages.first.fragments.first as BlockFragment)
              .lines
              .first
              .widthTwips;

      final fallbackWidth = lineWidth(
        LayoutComposer(measurementCache: measurements).compose(doc),
      );
      final sharedFaceWidth = lineWidth(
        LayoutComposer(fonts: fonts, measurementCache: measurements)
            .compose(doc),
      );
      final freshFaceWidth =
          lineWidth(LayoutComposer(fonts: fonts).compose(doc));

      expect(sharedFaceWidth, freshFaceWidth);
      expect(sharedFaceWidth, isNot(fallbackWidth));
    });

    test('kerning GPOS: medição ajustada e array TJ no PDF', () {
      final bytes =
          File('test/assets/fonts/Inter-Regular.ttf').readAsBytesSync();
      final face = LayoutFontFace('Inter', bytes);
      // Um par sabidamente kernado em latino: a soma dos avanços difere da
      // medição com kerning aplicado.
      const sample = 'AVALIAÇÃO To Ta AV';
      var sumOfAdvances = 0.0;
      for (final rune in sample.runes) {
        sumOfAdvances += face.font.advanceWidthOfChar(rune);
      }
      final measured = face.measureWidthPt(sample, 1000);
      expect(measured, isNot(closeTo(sumOfAdvances, 0.5)),
          reason: 'o kerning GPOS tem de ajustar a medição '
              '(soma=$sumOfAdvances medido=$measured)');
      expect(measured, lessThan(sumOfAdvances),
          reason: 'pares AV/To apertam, não alargam');

      // E o PDF desenha com o array TJ carregando os ajustes.
      final fonts = LayoutFontSet([face]);
      final doc = docOf([
        schema.node(
            'paragraph',
            null,
            Fragment.from([
              schema.text(sample, [
                schema.marks['font']!.create({'value': 'Inter'})
              ]),
            ])),
      ]);
      final graph = LayoutComposer(fonts: fonts).compose(doc);
      final pdf = PageGraphPdfRenderer(fonts: fonts).render(graph);
      final streams = PdfReader(pdf).decodedStreams.join('\n');
      expect(RegExp(r'\[<[0-9a-f]+> -?\d+ <').hasMatch(streams), isTrue,
          reason: 'o TJ tem de carregar ajustes de kerning: $streams');
    });

    test('Delta real do SALI passa pelo grafo até o PDF', () {
      final raw = jsonDecode(
          File('test/assets/delta/documento.delta.json').readAsStringSync());
      final ops = (raw as Map)['ops'] as List;
      final imported = importQuillDelta(ops, schema);
      final graph = LayoutComposer().compose(imported.doc);
      expect(graph.pages, isNotEmpty);
      final pdf = PdfReader(PageGraphPdfRenderer().render(graph));
      expect(pdf.pageCount, graph.pages.length);
      final text = pdf.decodedStreams.join(' ');
      expect(text, contains('Servidores'),
          reason: 'o conteúdo real chega ao PDF via PageGraph');
    });
  });
}
