/// PdfRenderer — desenha um [PageGraph] em PDF (Fase 5).
///
/// A regra da arquitetura: o PDF NUNCA sai do DOM. Editor e PDF consomem o
/// MESMO PageGraph — este renderizador não decide layout nenhum, só
/// transcreve páginas, fragments e line boxes já compostos. Reusa o writer
/// PDF existente do pacote (xref, Flate, standard-14/WinAnsi; as fontes
/// embutidas CID entram quando o TextShaper chegar).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../../office/document/fonts/font_registry.dart';
import '../../office/document/pdf/pdf_cid_font.dart';
import '../../office/document/pdf/pdf_content.dart';
import '../../office/document/pdf/pdf_image.dart';
import '../../office/document/pdf/pdf_writer.dart';
import 'fonts.dart';
import 'page_graph.dart';
import 'pdf_standard_widths.dart';
import 'shape_geometry.dart';

double _twipsToPt(int twips) => twips / 20.0;

/// XObjects belong to one [PdfWriter], so the cache deliberately lives for
/// exactly one render. Reusing a renderer for `render` and `renderAsync` must
/// never reuse object ids from the previous PDF.
class _PdfImageRegistry {
  _PdfImageRegistry(this.writer);

  final PdfWriter writer;
  final Map<String, _PdfImageResource?> _byDataUri = {};

  _PdfImageResource? resolve(String dataUri) {
    if (_byDataUri.containsKey(dataUri)) return _byDataUri[dataUri];

    final decoded = decodeDataUrlImage(dataUri);
    if (decoded == null) {
      _byDataUri[dataUri] = null;
      return null;
    }

    final objectId = writer.addImage(decoded);
    final resource = _PdfImageResource('Im$objectId', objectId);
    _byDataUri[dataUri] = resource;
    return resource;
  }
}

class _PdfImageResource {
  const _PdfImageResource(this.name, this.objectId);

  final String name;
  final int objectId;
}

/// A floating text box is a page-level overlay in the DOM (`z-index:1`).
/// Keep its already-resolved anchor geometry while normal content is painted,
/// then draw it in a final pass so an opaque letterhead image cannot erase it.
class _PdfFloatingTextBoxPaint {
  const _PdfFloatingTextBoxPaint({
    required this.segment,
    required this.lineOriginX,
    required this.lineAvailable,
    required this.lineTop,
  });

  final LineSegment segment;
  final double lineOriginX;
  final double lineAvailable;
  final double lineTop;
}

bool _shouldPaintPdfBackground(String? rawColor) {
  if (rawColor == null) return false;
  final color = rawColor.trim().toLowerCase();
  if (color.isEmpty ||
      color == 'auto' ||
      color == '#auto' ||
      color == 'none' ||
      color == 'transparent') {
    return false;
  }

  // CSS accepts alpha-bearing colors while PDF has no implicit alpha in the
  // current content builder. A fully transparent background must remain a
  // no-op, matching the DOM instead of becoming an opaque RGB rectangle.
  if (RegExp(r'^#[0-9a-f]{4}$').hasMatch(color) && color.substring(4) == '0') {
    return false;
  }
  if (RegExp(r'^#[0-9a-f]{8}$').hasMatch(color) && color.endsWith('00')) {
    return false;
  }
  final rgba =
      RegExp(r'^rgba\([^,]+,[^,]+,[^,]+,\s*([0-9.]+)\s*\)$').firstMatch(color);
  if (rgba != null && (double.tryParse(rgba.group(1)!) ?? 1) <= 0) {
    return false;
  }
  return true;
}

class PageGraphPdfRenderer {
  PageGraphPdfRenderer({this.title = 'Documento', LayoutFontSet? fonts})
      : fonts = fonts ?? LayoutFontSet(const []);

  final String title;

  /// As MESMAS faces passadas ao composer: aqui elas são embutidas como
  /// CID/Identity-H com subset das runas que o grafo realmente usa.
  final LayoutFontSet fonts;

  final Map<LayoutFontFace, EmbeddedCidFont> _embedded = {};

  (LayoutFontFace, EmbeddedCidFont)? _faceAndCidFor(ResolvedRunStyle style) {
    final face =
        fonts.faceFor(style.family, bold: style.bold, italic: style.italic);
    if (face == null) return null;
    final embedded = _embedded[face];
    return embedded == null ? null : (face, embedded);
  }

  void _embedFonts(PdfWriter writer, PageGraph graph) {
    _embedded.clear();
    if (fonts.isEmpty) return;
    // Runas usadas POR FACE (o subset é por fonte embutida).
    final runesByFace = <LayoutFontFace, Set<int>>{};
    void collect(BlockFragment fragment) {
      ResolvedRunStyle? inferredMarkerStyle;
      for (final line in fragment.lines) {
        for (final segment in line.segments) {
          final textBox = segment.textBox;
          if (textBox != null && textBox.contentBlocks.isNotEmpty) {
            textBox.contentBlocks.forEach(collect);
            continue;
          }
          if (segment.hardBreak ||
              segment.isTab ||
              segment.isOpaqueInline ||
              segment.imageSrc != null) {
            continue;
          }
          final style = segment.style;
          inferredMarkerStyle ??= style;
          final face = fonts.faceFor(style.family,
              bold: style.bold, italic: style.italic);
          if (face == null) continue;
          runesByFace.putIfAbsent(face, () => <int>{})
            ..addAll(segment.text.runes)
            ..addAll((segment.textBox?.text ?? '').runes);
        }
      }
      final marker = fragment.marker;
      if (marker != null) {
        final style = fragment.markerStyle ??
            inferredMarkerStyle ??
            const ResolvedRunStyle(family: 'Arial', sizePt: 12);
        final face =
            fonts.faceFor(style.family, bold: style.bold, italic: style.italic);
        if (face != null) {
          runesByFace.putIfAbsent(face, () => <int>{})..addAll(marker.runes);
        }
      }
    }

    void collectTable(TableFragment table) {
      for (final row in table.rows) {
        for (final cell in row.cells) {
          if (cell.isMergeContinuation) continue;
          cell.blocks.forEach(collect);
          cell.tables.forEach(collectTable);
        }
      }
    }

    for (final page in graph.pages) {
      // As regiões contam para o subset: uma fonte usada só no timbre
      // precisa estar embutida, senão o cabeçalho sai em branco.
      page.header.forEach(collect);
      page.footer.forEach(collect);
      for (final note in [...page.footnotes, ...page.endnotes]) {
        note.fragments.forEach(collect);
      }
      for (final fragment in page.fragments) {
        switch (fragment) {
          case BlockFragment():
            collect(fragment);
          case TableFragment():
            collectTable(fragment);
        }
      }
    }

    var index = 1;
    runesByFace.forEach((face, runes) {
      final embedded = embedCidFont(
        writer,
        face.bytes,
        usedRunes: runes..addAll(' 0123456789.•'.runes),
        resourceName: 'TT$index',
      );
      writer.registerFontResource(embedded.resourceName, embedded.objectId);
      _embedded[face] = embedded;
      index++;
    });
  }

  Uint8List render(PageGraph graph) {
    final writer = PdfWriter();
    final images = _PdfImageRegistry(writer);
    _embedFonts(writer, graph);

    for (final page in graph.pages) {
      _addPage(writer, images, page);
    }

    return writer.build(title: title, producer: 'dart_quill office');
  }

  /// Variante cooperativa para a UI do navegador.
  ///
  /// A versão síncrona continua sendo a API de backend e produz os mesmos
  /// bytes. No browser, porém, um DOCX de 140 páginas não pode ocupar o
  /// isolate principal até o último stream ser comprimido. O writer é
  /// incremental, então cedemos a fila de eventos entre pequenos grupos de
  /// páginas sem recompor layout nem alterar o PDF.
  Future<Uint8List> renderAsync(
    PageGraph graph, {
    Map<String, int>? timings,
    Duration workBudget = const Duration(milliseconds: 8),
  }) async {
    final totalWatch = Stopwatch()..start();
    final writer = PdfWriter();
    final images = _PdfImageRegistry(writer);
    final embedWatch = Stopwatch()..start();
    _embedFonts(writer, graph);
    embedWatch.stop();

    final pageWatch = Stopwatch()..start();
    final sliceWatch = Stopwatch()..start();
    var maxPageUs = 0;
    var pageWorkUs = 0;
    var maxWorkSliceUs = 0;
    var cooperativeYields = 0;
    for (var index = 0; index < graph.pages.length; index++) {
      final onePage = Stopwatch()..start();
      _addPage(writer, images, graph.pages[index]);
      onePage.stop();
      pageWorkUs += onePage.elapsedMicroseconds;
      if (onePage.elapsedMicroseconds > maxPageUs) {
        maxPageUs = onePage.elapsedMicroseconds;
      }
      final shouldYield =
          index + 1 < graph.pages.length && sliceWatch.elapsed >= workBudget;
      if (shouldYield) {
        if (sliceWatch.elapsedMicroseconds > maxWorkSliceUs) {
          maxWorkSliceUs = sliceWatch.elapsedMicroseconds;
        }
        cooperativeYields++;
        await Future<void>.delayed(Duration.zero);
        sliceWatch
          ..reset()
          ..start();
      }
    }
    if (sliceWatch.elapsedMicroseconds > maxWorkSliceUs) {
      maxWorkSliceUs = sliceWatch.elapsedMicroseconds;
    }
    pageWatch.stop();

    final buildWatch = Stopwatch()..start();
    final bytes = writer.build(title: title, producer: 'dart_quill office');
    buildWatch.stop();
    totalWatch.stop();
    timings?.addAll({
      'totalUs': totalWatch.elapsedMicroseconds,
      'embedFontsUs': embedWatch.elapsedMicroseconds,
      'pageRenderUs': pageWatch.elapsedMicroseconds,
      'pageWorkUs': pageWorkUs,
      'writerBuildUs': buildWatch.elapsedMicroseconds,
      'cooperativeYields': cooperativeYields,
      'maxPageUs': maxPageUs,
      'maxWorkSliceUs': maxWorkSliceUs,
    });
    return bytes;
  }

  void _addPage(PdfWriter writer, _PdfImageRegistry images, PageLayout page) {
    final setup = page.setup;
    final pageHeightPt = _twipsToPt(setup.heightTwips);
    // Três camadas, na ordem de pintura do Word: a FOLHA (cor e
    // marca-d'água), os objetos "atrás do texto" (o brasão de fundo do
    // timbre) e, por cima, o conteúdo. Os objetos de trás só são conhecidos
    // depois de compor as linhas que os ancoram, então vão para um fluxo
    // próprio que é emitido antes do conteúdo.
    final chrome = PdfContentBuilder(pageHeightPt: pageHeightPt, k: 1);
    final behind = PdfContentBuilder(pageHeightPt: pageHeightPt, k: 1);
    final builder = PdfContentBuilder(pageHeightPt: pageHeightPt, k: 1);
    final xObjects = <String, int>{};
    final floatingTextBoxes = <_PdfFloatingTextBoxPaint>[];
    final contentX = _twipsToPt(setup.marginLeftTwips);
    final contentTop = _twipsToPt(setup.marginTopTwips);
    final contentWidth = _twipsToPt(setup.contentWidthTwips);

    // O chrome da FOLHA, na mesma ordem de pintura do DOM: cor do papel e
    // marca-d'água ANTES de tudo (ficam atrás do texto) e a borda de página
    // depois do conteúdo. Sem isso, um documento com marca-d'água apareceria
    // marcado na tela e limpo no PDF assinado — a divergência mais cara que
    // este projeto pode ter.
    if (_shouldPaintPdfBackground(setup.pageColor)) {
      chrome.fillRect(0, 0, _twipsToPt(setup.widthTwips), pageHeightPt,
          setup.pageColor!);
    }
    _renderWatermark(writer, chrome, setup, pageHeightPt);

    // Cabeçalho e rodapé são medidos a partir da BORDA da página, como no
    // Word — não a partir da margem do corpo. Eles entram primeiro no
    // content stream: uma imagem opaca que invade a margem não apaga texto
    // do corpo, que é pintado em seguida.
    final regionHeight =
        page.footer.fold<int>(0, (sum, fragment) => sum + fragment.heightTwips);
    for (final (fragments, top) in [
      (page.header, _twipsToPt(setup.headerDistanceTwips)),
      (
        page.footer,
        _twipsToPt(setup.heightTwips - setup.footerDistanceTwips - regionHeight)
      ),
    ]) {
      for (final fragment in fragments) {
        _renderBlock(
          writer,
          builder,
          fragment,
          x: contentX + _twipsToPt(fragment.indentTwips),
          top: top + _twipsToPt(fragment.yTwips),
          available: contentWidth - _twipsToPt(fragment.indentTwips),
          withMarker: false,
          images: images,
          xObjects: xObjects,
          floatingTextBoxes: floatingTextBoxes,
        );
      }
    }

    // Notas de rodapé: o separador (traço de 2" do Word) e as notas, no pé
    // do corpo — as mesmas coordenadas que o DOM usa.
    for (final (separatorY, notes) in [
      (page.footnoteSeparatorYTwips, page.footnotes),
      (page.endnoteSeparatorYTwips, page.endnotes),
    ]) {
      if (separatorY != null && notes.isNotEmpty) {
        final lineY = contentTop +
            _twipsToPt(separatorY + (notes.first.yTwips - separatorY) ~/ 2);
        final width =
            setup.columnWidthTwips < 2880 ? setup.columnWidthTwips : 2880;
        builder.strokeLine(contentX, lineY, contentX + _twipsToPt(width), lineY,
            widthPx: .5);
      }
    }
    for (final note in [...page.footnotes, ...page.endnotes]) {
      for (final fragment in note.fragments) {
        _renderBlock(
          writer,
          builder,
          fragment,
          x: contentX + _twipsToPt(fragment.indentTwips),
          top: contentTop + _twipsToPt(note.yTwips + fragment.yTwips),
          available: _twipsToPt(setup.columnWidthTwips - fragment.indentTwips),
          withMarker: true,
          images: images,
          xObjects: xObjects,
          floatingTextBoxes: floatingTextBoxes,
        );
      }
    }

    for (final fragment in page.fragments) {
      // Mesma resolução de coluna do DOM, pela mesma geometria da seção — é
      // o que garante que a exportação em PDF saia igual à tela num
      // documento de duas colunas.
      final columnX =
          _twipsToPt(page.setup.columnLeftTwips(fragment.columnIndex));
      final columnWidth = _twipsToPt(page.setup.columnWidthTwips);
      switch (fragment) {
        case BlockFragment():
          _renderBlock(
            writer,
            builder,
            fragment,
            x: contentX + columnX + _twipsToPt(fragment.indentTwips),
            top: contentTop + _twipsToPt(fragment.yTwips),
            available: columnWidth - _twipsToPt(fragment.indentTwips),
            withMarker: true,
            images: images,
            xObjects: xObjects,
            floatingTextBoxes: floatingTextBoxes,
          );
        case TableFragment():
          _renderTable(
              writer, images, xObjects, floatingTextBoxes, builder, fragment,
              contentX: contentX + columnX,
              top: contentTop + _twipsToPt(fragment.yTwips));
      }
    }

    // Match the DOM's positioned `z-index:1`: text boxes are overlays, not
    // ordinary inline paint. This is intentionally after header/footer,
    // images, tables and body text for the whole page.
    for (final paint in floatingTextBoxes) {
      _renderTextBox(
        writer,
        paint.segment.textBox!.behindText ? behind : builder,
        paint.segment,
        setup: setup,
        lineOriginX: paint.lineOriginX,
        lineAvailable: paint.lineAvailable,
        lineTop: paint.lineTop,
        images: images,
        xObjects: xObjects,
      );
    }

    _renderPageBorders(builder, setup, pageHeightPt);

    writer.addPage(
      widthPt: _twipsToPt(setup.widthTwips),
      heightPt: pageHeightPt,
      content: [...chrome.build(), ...behind.build(), ...builder.build()],
      xObjects: xObjects,
    );
  }

  /// A marca-d'água de texto, centrada na folha.
  ///
  /// A rotação é feita pela MATRIZ DE TEXTO (`Tm`), não por um `q/cm/Q` em
  /// volta: o builder trabalha em coordenadas de topo-esquerda e converte
  /// para o espaço do PDF ao escrever, então girar o sistema inteiro
  /// inverteria também a conversão de y e a marca sairia fora da página.
  void _renderWatermark(
    PdfWriter writer,
    PdfContentBuilder builder,
    PageSetupTwips setup,
    double pageHeightPt,
  ) {
    final watermark = setup.watermark;
    if (watermark == null || watermark.isEmpty) return;
    final style = ResolvedRunStyle(
      family: watermark.fontFamily,
      sizePt: watermark.sizePt,
      color: watermark.color,
    );
    final font = standardFontFor(family: watermark.fontFamily);
    final width = officeStandard14NaturalWidthPt(
      text: watermark.text,
      pdfFont: font,
      sizePt: watermark.sizePt,
    );
    final pageWidth = _twipsToPt(setup.widthTwips);
    // Centro da folha; a base do texto fica meia altura de maiúscula abaixo
    // do centro, que é o que faz a marca parecer centrada e não pendurada.
    final centerX = pageWidth / 2;
    final centerY = pageHeightPt / 2 + watermark.sizePt * 0.35;
    builder.textRotated(
      fontResource: writer.fontResourceName(font),
      sizePx: watermark.sizePt,
      winAnsiText: encodeWinAnsi(watermark.text),
      centerX: centerX,
      baselineY: centerY,
      textWidth: width,
      degrees: watermark.diagonal ? 45 : 0,
      color: style.color,
    );
  }

  /// A moldura de página (`w:pgBorders`), recuada da borda do papel.
  void _renderPageBorders(
    PdfContentBuilder builder,
    PageSetupTwips setup,
    double pageHeightPt,
  ) {
    final borders = setup.pageBorders;
    if (borders == null || !borders.hasVisibleSide) return;
    final inset = setup.pageBorderSpacePt.toDouble();
    final left = inset;
    final top = inset;
    final right = _twipsToPt(setup.widthTwips) - inset;
    final bottom = pageHeightPt - inset;
    if (right <= left || bottom <= top) return;
    _strokeBorder(builder, borders.top, left, top, right, top);
    _strokeBorder(builder, borders.bottom, left, bottom, right, bottom);
    _strokeBorder(builder, borders.left, left, top, left, bottom);
    _strokeBorder(builder, borders.right, right, top, right, bottom);
  }

  void _renderTable(
    PdfWriter writer,
    _PdfImageRegistry images,
    Map<String, int> xObjects,
    List<_PdfFloatingTextBoxPaint> floatingTextBoxes,
    PdfContentBuilder builder,
    TableFragment fragment, {
    required double contentX,
    required double top,
  }) {
    var y = top;
    for (final row in fragment.rows) {
      final rowHeight = _twipsToPt(row.heightTwips);
      for (final cell in row.cells) {
        if (cell.isMergeContinuation) continue;
        final x = contentX + _twipsToPt(cell.xTwips);
        final width = _twipsToPt(cell.widthTwips);
        final height = _twipsToPt(cell.heightTwips);
        if (_shouldPaintPdfBackground(cell.backgroundColor)) {
          builder.fillRect(x, y, width, height, cell.backgroundColor!);
        }
        _renderCellBorders(builder, cell.borders, x, y, width, height);
        void paintContent(double textX, double textY) {
        for (final nested in cell.tables) {
          _renderTable(
              writer, images, xObjects, floatingTextBoxes, builder, nested,
              contentX: textX + _twipsToPt(cell.textMarginLeftTwips),
              top: textY + _twipsToPt(nested.yTwips + cell.contentOffsetTwips));
        }
        for (final block in cell.blocks) {
          _renderBlock(
            writer,
            builder,
            block,
            x: textX + _twipsToPt(block.indentTwips),
            top: textY + _twipsToPt(block.yTwips + cell.contentOffsetTwips),
            available: _twipsToPt(cell.textLayoutWidthTwips) - _twipsToPt(block.indentTwips),
            withMarker: true,
            images: images,
            xObjects: xObjects,
            floatingTextBoxes: floatingTextBoxes,
          );
        }
        }
        if (cell.textDirection == TableCellTextDirection.horizontal) {
          paintContent(x, y);
        } else {
          final clockwise = cell.textDirection == TableCellTextDirection.clockwise;
          builder.transformed(a: 0, b: clockwise ? 1 : -1,
              c: clockwise ? -1 : 1, d: 0,
              e: x + (clockwise ? width : 0),
              f: y + (clockwise ? 0 : height),
              clip: (x: x, y: y, width: width, height: height),
              paint: () => paintContent(0, 0));
        }
      }
      y += rowHeight;
    }
  }

  /// Sombreamento e bordas do PARÁGRAFO, na mesma geometria do DOM.
  ///
  /// A caixa cobre só as LINHAS ([top] já vem depois do `spaceBefore`), e as
  /// arestas horizontais somem nas fatias interiores de um parágrafo partido
  /// entre páginas — é a mesma regra do `_blockDecoration` do renderer DOM,
  /// porque o PDF é projeção do MESMO grafo, não uma segunda composição.
  void _renderBlockDecoration(
    PdfContentBuilder builder,
    BlockFragment fragment, {
    required double x,
    required double top,
    required double available,
  }) {
    final borders = fragment.borders;
    final background = fragment.backgroundColor;
    if (background == null && borders == null) return;
    final heightTwips = fragment.heightTwips -
        fragment.spaceBeforeTwips -
        fragment.spaceAfterTwips;
    if (heightTwips <= 0) return;
    final height = _twipsToPt(heightTwips);
    final width = available - _twipsToPt(fragment.rightIndentTwips);
    if (width <= 0) return;

    if (_shouldPaintPdfBackground(background)) {
      builder.fillRect(x, top, width, height, background!);
    }
    if (borders == null) return;
    if (!fragment.continuesFromPreviousPage) {
      _strokeBorder(builder, borders.top, x, top, x + width, top);
    }
    if (!fragment.continuesOnNextPage) {
      _strokeBorder(
          builder, borders.bottom, x, top + height, x + width, top + height);
    }
    _strokeBorder(builder, borders.left, x, top, x, top + height);
    _strokeBorder(
        builder, borders.right, x + width, top, x + width, top + height);
  }

  void _renderCellBorders(PdfContentBuilder builder, TableCellBorders borders,
      double x, double y, double width, double height) {
    final sides = [borders.top, borders.right, borders.bottom, borders.left];
    final first = sides.first;
    if (first != null && sides.every((border) => _sameBorder(border, first))) {
      if (first.isVisible && first.style == 'double') {
        final stroke = _twipsToPt(first.widthTwips) / 3;
        // Closed paths join all four corners, unlike independent strokes
        // which left a gap where the outer lines should meet.
        for (final sign in [-1, 1]) {
          final inset = stroke * sign;
          builder.strokeRect(x + inset, y + inset,
              width - inset * 2, height - inset * 2,
              color: first.color, widthPx: stroke);
        }
      } else if (first.isVisible) {
        builder.strokeRect(x, y, width, height,
            color: first.color,
            widthPx: _twipsToPt(first.widthTwips),
            dashPx: _borderDash(first));
      }
      return;
    }
    _strokeBorder(builder, borders.top, x, y, x + width, y);
    _strokeBorder(builder, borders.right, x + width, y, x + width, y + height);
    _strokeBorder(
        builder, borders.bottom, x, y + height, x + width, y + height);
    _strokeBorder(builder, borders.left, x, y, x, y + height);
  }

  void _strokeBorder(PdfContentBuilder builder, TableBorder? border, double x1,
      double y1, double x2, double y2) {
    if (border == null || !border.isVisible) return;
    final width = _twipsToPt(border.widthTwips);

    // `double` é DUAS linhas, não uma grossa — é o que o Word desenha e o
    // que o CSS `border-style:double` já dava no DOM. Enquanto o PDF traçava
    // uma linha só, a mesma moldura saía diferente nas duas saídas, e a
    // comparação com o gabarito do Word (harness `tool/word_reference`)
    // mostrou isso na primeira fixture.
    //
    // A repartição segue a regra do CSS: três faixas iguais (linha, vão,
    // linha), então cada traço fica com um terço da espessura declarada.
    if (border.style == 'double') {
      final stroke = width / 3;
      final offset = width / 3;
      // A perpendicular: numa aresta horizontal desloca em y, numa vertical
      // em x. Comparar as coordenadas é mais simples (e mais robusto para
      // uma aresta de comprimento zero) que calcular o vetor normal.
      final horizontal = (y1 - y2).abs() <= (x1 - x2).abs();
      for (final sign in const [-1.0, 1.0]) {
        final dx = horizontal ? 0.0 : sign * offset;
        final dy = horizontal ? sign * offset : 0.0;
        builder.strokeLine(x1 + dx, y1 + dy, x2 + dx, y2 + dy,
            color: border.color, widthPx: stroke);
      }
      return;
    }

    builder.strokeLine(x1, y1, x2, y2,
        color: border.color,
        widthPx: width,
        dashPx: _borderDash(border));
  }

  List<double>? _borderDash(TableBorder border) => switch (border.style) {
        'dotted' => [1, 2],
        'dashed' => [4, 2],
        _ => null,
      };

  bool _sameBorder(TableBorder? a, TableBorder b) =>
      a != null &&
      a.style == b.style &&
      a.widthTwips == b.widthTwips &&
      a.color == b.color;

  void _renderBlock(
    PdfWriter writer,
    PdfContentBuilder builder,
    BlockFragment fragment, {
    required double x,
    required double top,
    required double available,
    required bool withMarker,
    required _PdfImageRegistry images,
    required Map<String, int> xObjects,
    required List<_PdfFloatingTextBoxPaint> floatingTextBoxes,
  }) {
    var y = top + _twipsToPt(fragment.spaceBeforeTwips);
    _renderBlockDecoration(builder, fragment,
        x: x, top: y, available: available);
    if (withMarker && fragment.marker != null && fragment.lines.isEmpty) {
      final style = _markerStyle(fragment, null);
      final lineHeightTwips = fragment.heightTwips -
          fragment.spaceBeforeTwips -
          fragment.spaceAfterTwips;
      _renderMarker(
        writer,
        builder,
        fragment,
        style,
        x: x,
        baseline: y + _emptyMarkerBaselineOffset(style, lineHeightTwips),
      );
    }
    var firstLine = true;
    for (final line in fragment.lines) {
      final baseline = y + _twipsToPt(line.ascentTwips);
      // O recuo de primeira linha desloca o X; o recuo direito encolhe a
      // caixa em que center/right se apoiam — igual ao DOM.
      var cursorX = x + _twipsToPt(line.indentTwips);
      final lineOriginX = cursorX;
      final blockAvailable = available -
          _twipsToPt(line.indentTwips) -
          _twipsToPt(fragment.rightIndentTwips);
      // A exclusão do objeto flutuante encolhe a caixa em que o TEXTO se
      // apoia, mas não a do próprio objeto — senão a caixa se afastaria de
      // si mesma a cada recomposição.
      cursorX += _twipsToPt(line.wrapLeftInsetTwips);
      final lineAvailable = blockAvailable -
          _twipsToPt(line.wrapLeftInsetTwips) -
          _twipsToPt(line.wrapRightInsetTwips);
      final lineWidth = _twipsToPt(line.widthTwips);
      if (fragment.align == LayoutAlign.center) {
        cursorX += (lineAvailable - lineWidth) / 2;
      } else if (fragment.align == LayoutAlign.right) {
        cursorX += lineAvailable - lineWidth;
      }

      if (withMarker && firstLine && fragment.marker != null) {
        _renderMarker(
          writer,
          builder,
          fragment,
          _markerStyle(fragment, line),
          x: x,
          baseline: baseline,
        );
      }

      for (final segment in line.segments) {
        if (segment.hardBreak || segment.isOpaqueInline) continue;
        final style = segment.style;
        if (segment.textBox != null) {
          floatingTextBoxes.add(_PdfFloatingTextBoxPaint(
            segment: segment,
            lineOriginX: lineOriginX,
            lineAvailable: blockAvailable,
            lineTop: y,
          ));
          continue;
        }
        if (segment.isTab) {
          _paintRunBackground(builder, style, cursorX,
              baseline - style.baselineShiftPt, _twipsToPt(segment.widthTwips));
          _renderTabLeader(builder, segment, cursorX, baseline);
          cursorX += _twipsToPt(segment.widthTwips);
          continue;
        }
        final imageSrc = segment.imageSrc;
        if (imageSrc != null) {
          final width = _twipsToPt(segment.widthTwips);
          final height =
              _twipsToPt(segment.imageHeightTwips ?? segment.widthTwips);
          final image = images.resolve(imageSrc);
          if (image != null && width > 0 && height > 0) {
            xObjects[image.name] = image.objectId;
            final imageTop = baseline - height;
            final crop = segment.imageCrop;
            if (crop != null) {
              _drawCroppedImage(
                  builder, image.name, cursorX, imageTop, width, height, crop);
            } else {
              builder.drawImage(
                image.name,
                cursorX,
                imageTop,
                width,
                height,
                clipTop: y,
                clipBottom: y + _twipsToPt(line.heightTwips),
              );
            }
          }
          // O U+FFFC em `text` existe apenas para offsets estáveis no modelo.
          // A caixa continua avançando mesmo se a data URI for inválida, mas
          // o caractere substituto jamais é enviado à fonte/PDF.
          cursorX += width;
          continue;
        }
        if (segment.text.isNotEmpty) {
          final runBaseline = baseline - style.baselineShiftPt;
          final adjustedWidth = _twipsToPt(segment.widthTwips) +
              _ordinarySpaceCount(segment.text) * line.wordSpacingTwips / 20.0;
          _paintRunBackground(builder, style, cursorX, runBaseline, adjustedWidth);
          _drawRunText(writer, builder, segment.text, style,
              x: cursorX,
              baseline: runBaseline,
              wordSpacingTwips: line.wordSpacingTwips,
              // A caixa que o COMPOSITOR reservou para este run. Sem ela o
              // desenho com a standard-14 pode ser mais largo que a caixa e
              // invadir o run seguinte — ver `_drawRunText`.
              targetWidthPt: adjustedWidth);
          if (style.underline) {
            builder.strokeLine(
              cursorX,
              runBaseline + style.sizePt * 0.11,
              cursorX + adjustedWidth,
              runBaseline + style.sizePt * 0.11,
              color: style.color,
              widthPx: style.sizePt * 0.055,
            );
          }
          if (style.strike) {
            builder.strokeLine(
              cursorX,
              runBaseline - style.sizePt * 0.27,
              cursorX + adjustedWidth,
              runBaseline - style.sizePt * 0.27,
              color: style.color,
              widthPx: style.sizePt * 0.055,
            );
          }
          cursorX += adjustedWidth;
          continue;
        }
        cursorX += _twipsToPt(segment.widthTwips);
      }
      y += _twipsToPt(line.heightTwips);
      firstLine = false;
    }
  }

  ResolvedRunStyle _markerStyle(BlockFragment fragment, LineBox? line) =>
      fragment.markerStyle ??
      (line != null && line.segments.isNotEmpty
          ? line.segments.first.style
          : const ResolvedRunStyle(family: 'Arial', sizePt: 12));

  void _renderMarker(
    PdfWriter writer,
    PdfContentBuilder builder,
    BlockFragment fragment,
    ResolvedRunStyle style, {
    required double x,
    required double baseline,
  }) {
    final marker = fragment.marker;
    if (marker == null || marker.isEmpty) return;
    // [x] already includes indentTwips. markerPositionTwips, however, is
    // relative to the available box (the page body or the table cell), so
    // remove the text indent before applying the marker position.
    final markerX =
        x + _twipsToPt(fragment.markerPositionTwips - fragment.indentTwips);
    _drawRunText(
      writer,
      builder,
      marker,
      style,
      x: markerX,
      baseline: baseline,
    );
  }

  void _paintRunBackground(PdfContentBuilder builder, ResolvedRunStyle style,
      double x, double baseline, double width) {
    final color = style.backgroundColor;
    if (!_shouldPaintPdfBackground(color) || width <= 0) return;
    final face = fonts.faceFor(style.family, bold: style.bold, italic: style.italic);
    final metrics = FontRegistry.instance.lookup(style.family,
        bold: style.bold, italic: style.italic);
    final ascent = face?.ascentPt(style.sizePt) ??
        metrics?.ascentPx(style.sizePt) ?? style.sizePt * .8;
    final descent = face?.descentPt(style.sizePt) ??
        metrics?.descentPx(style.sizePt) ?? style.sizePt * .2;
    builder.fillRect(x, baseline - ascent, width, ascent + descent, color!);
  }

  double _emptyMarkerBaselineOffset(
      ResolvedRunStyle style, int lineHeightTwips) {
    var lineHeight = _twipsToPt(lineHeightTwips);
    if (lineHeight <= 0) lineHeight = style.sizePt;
    final face =
        fonts.faceFor(style.family, bold: style.bold, italic: style.italic);
    final ascent = face?.ascentPt(style.sizePt) ?? style.sizePt * 0.8;
    final descent = face?.descentPt(style.sizePt) ?? style.sizePt * 0.2;
    final lineGap = face?.lineGapPt(style.sizePt) ?? 0;
    final naturalHeight = ascent + descent + lineGap;
    final centered = ascent + lineGap / 2 + (lineHeight - naturalHeight) / 2;
    return centered.clamp(0, lineHeight).toDouble();
  }

  /// Desenha um run na posição que o grafo decidiu.
  ///
  /// [targetWidthPt] é a largura que o COMPOSITOR reservou para o run. Ela
  /// importa porque as duas pontas podem usar fontes diferentes: o compositor
  /// mede com a face resolvida pelo `FontRegistry` (a Ecofont dos dois
  /// corpora PGCTIC resolve para Calibri/Carlito), enquanto o PDF sem faces
  /// embutidas desenha com a standard-14 (Helvetica), que é ~7% mais larga.
  /// Cada run era então desenhado mais largo que a caixa reservada e invadia
  /// o seguinte: no ETP o cabeçalho saía "Processo nº44505/2025" (sem o
  /// espaço) e o rodapé "P á g i n a2 | 19", porque o espaço final de um run
  /// era engolido pelo run seguinte. A diferença é absorvida no espaçamento
  /// entre caracteres (`Tc`), que é onde ela desaparece visualmente — as
  /// quebras de linha continuam sendo as que o compositor decidiu, e o texto
  /// passa a terminar exatamente na margem.
  ///
  /// Com face EMBUTIDA (CID) não há correção nenhuma a fazer: quem desenha é
  /// a mesma face que mediu.
  void _drawRunText(
    PdfWriter writer,
    PdfContentBuilder builder,
    String text,
    ResolvedRunStyle style, {
    required double x,
    required double baseline,
    double wordSpacingTwips = 0,
    double? targetWidthPt,
    String? colorOverride,
    bool plain = false,
  }) {
    if (text.isEmpty) return;
    final effect = plain ? null : style.effect;
    if (effect != null) {
      void again({double dx = 0, double dy = 0, String? color}) =>
          _drawRunText(writer, builder, text, style,
              x: x + dx,
              baseline: baseline + dy,
              wordSpacingTwips: wordSpacingTwips,
              targetWidthPt: targetWidthPt,
              colorOverride: color,
              plain: true);
      final shadow = effect['shadow'];
      if (shadow is String) {
        // Sem ExtGState de transparência, a sombra é a cor já misturada ao
        // papel — o mesmo tom que o Word mostra sobre fundo branco.
        final alpha = (effect['shadowAlpha'] as num?)?.toDouble() ?? .6;
        again(
          dx: (effect['shadowDxPt'] as num?)?.toDouble() ?? 1,
          dy: (effect['shadowDyPt'] as num?)?.toDouble() ?? 1,
          color: officeShadeColor(shadow, 1 + (1 - alpha)),
        );
      }
      final glow = effect['glow'];
      if (glow is String) {
        final r = (effect['glowRadiusPt'] as num?)?.toDouble() ?? 3;
        final alpha = (effect['glowAlpha'] as num?)?.toDouble() ?? .4;
        builder.textEffect(
          strokeColor: officeShadeColor(glow, 1 + (1 - alpha)),
          strokeWidthPx: r * 2,
          paint: () => again(
              color: officeShadeColor(glow, 1 + (1 - alpha))),
        );
      }
      final outline = effect['outline'];
      final hollow = effect['fill'] == 'none';
      if (outline is String || hollow) {
        builder.textEffect(
          strokeColor: outline is String ? outline : style.color,
          strokeWidthPx:
              (effect['outlineWidthPt'] as num?)?.toDouble() ?? .75,
          fill: !hollow,
          paint: () => again(color: colorOverride),
        );
        return;
      }
      if (shadow is String || glow is String) {
        again(color: colorOverride);
        return;
      }
    }
    final pair = _faceAndCidFor(style);
    if (pair != null) {
      final (face, cid) = pair;
      builder.textCidTJ(
        fontResource: cid.resourceName,
        sizePx: style.sizePt,
        pieces: style.letterSpacingTwips == 0 && wordSpacingTwips == 0
            ? [
                for (final piece in face.shapeForTJ(text, cid.encodeText))
                  (piece.hex, piece.adjustThousandths)
              ]
            : _shapeCidWithSpacing(
                face,
                cid,
                text,
                style,
                wordSpacingTwips,
              ),
        x: x,
        baselineY: baseline,
        color: colorOverride ?? style.color,
      );
    } else {
      final font = standardFontFor(
          family: style.family, bold: style.bold, italic: style.italic);
      builder.text(
        fontResource: writer.fontResourceName(font),
        sizePx: style.sizePt,
        winAnsiText: encodeWinAnsi(text),
        x: x,
        baselineY: baseline,
        color: colorOverride ?? style.color,
        characterSpacingPx: _twipsToPt(style.letterSpacingTwips) +
            _standardFontFitPt(
                text, style, font, wordSpacingTwips, targetWidthPt),
        wordSpacingPx: wordSpacingTwips / 20.0,
      );
    }
  }

  double _standardFontFitPt(
    String text,
    ResolvedRunStyle style,
    String pdfFont,
    double wordSpacingTwips,
    double? targetWidthPt,
  ) =>
      officeStandard14FitPerCharPt(
        text: text,
        pdfFont: pdfFont,
        sizePt: style.sizePt,
        letterSpacingPt: _twipsToPt(style.letterSpacingTwips),
        wordSpacingPt: wordSpacingTwips / 20.0,
        targetWidthPt: targetWidthPt,
      );

  List<(String hex, int adjust)> _shapeCidWithSpacing(
    LayoutFontFace face,
    EmbeddedCidFont cid,
    String text,
    ResolvedRunStyle style,
    double wordSpacingTwips,
  ) {
    final pieces = <(String hex, int adjust)>[];
    final runes = text.runes.toList(growable: false);
    final buffer = StringBuffer();
    for (var i = 0; i < runes.length; i++) {
      final rune = runes[i];
      buffer.writeCharCode(rune);
      final next = i + 1 < runes.length ? runes[i + 1] : null;
      final kerning =
          next == null ? 0 : face.font.kerningBetweenChars(rune, next);
      final spacingTwips =
          style.letterSpacingTwips + (rune == 0x20 ? wordSpacingTwips : 0);
      final spacingThousandths = style.sizePt == 0
          ? 0
          : (spacingTwips / 20 / style.sizePt * 1000).round();
      // TJ positivo move o próximo glifo para a esquerda; portanto tanto o
      // kerning da face quanto espaçamento positivo entram com sinal oposto.
      final adjust = -kerning - spacingThousandths;
      if (adjust != 0) {
        pieces.add((cid.encodeText(buffer.toString()), adjust));
        buffer.clear();
      }
    }
    if (buffer.isNotEmpty) {
      pieces.add((cid.encodeText(buffer.toString()), 0));
    }
    return pieces;
  }

  int _ordinarySpaceCount(String text) {
    var count = 0;
    for (final rune in text.runes) {
      if (rune == 0x20) count++;
    }
    return count;
  }

  void _renderTabLeader(PdfContentBuilder builder, LineSegment segment,
      double x, double baseline) {
    final leader = segment.tabLeader?.toLowerCase();
    if (leader == null || leader == 'none') return;
    final width = _twipsToPt(segment.widthTwips);
    if (width <= 0) return;
    final dash = switch (leader) {
      'dot' || 'middledot' => <double>[1, 2],
      'hyphen' => <double>[4, 2],
      _ => null,
    };
    builder.strokeLine(
      x,
      baseline + 1.5,
      x + width,
      baseline + 1.5,
      color: segment.style.color,
      widthPx: 0.6,
      dashPx: dash,
    );
  }

  /// Desenha a imagem inteira AMPLIADA de modo que só a parte visível do
  /// `a:srcRect` caia na caixa, e recorta a caixa.
  void _drawCroppedImage(PdfContentBuilder builder, String name, double left,
      double top, double width, double height, ImageCrop? crop) {
    if (crop == null) {
      builder.drawImage(name, left, top, width, height);
      return;
    }
    final fullWidth = width / crop.visibleWidth;
    final fullHeight = height / crop.visibleHeight;
    builder.drawImage(name, left - crop.left * fullWidth,
        top - crop.top * fullHeight, fullWidth, fullHeight,
        clipLeft: left,
        clipRight: left + width,
        clipTop: top,
        clipBottom: top + height);
  }

  void _renderTextBox(
    PdfWriter writer,
    PdfContentBuilder builder,
    LineSegment segment, {
    required double lineOriginX,
    required double lineAvailable,
    required double lineTop,
    required _PdfImageRegistry images,
    required Map<String, int> xObjects,
    PageSetupTwips? setup,
  }) {
    final box = segment.textBox!;
    if (box.isImage) {
      // Imagem ancorada: mesma geometria do DOM (`_renderFloatingImage`).
      final width = _twipsToPt(box.widthTwips > 0 ? box.widthTwips : 1);
      final height = _twipsToPt(box.heightTwips > 0 ? box.heightTwips : 1);
      var left = switch (box.positionHAlign?.toLowerCase()) {
        'center' => lineOriginX + (lineAvailable - width) / 2 +
            _twipsToPt(box.offsetXTwips),
        'right' => lineOriginX + lineAvailable - width +
            _twipsToPt(box.offsetXTwips),
        _ => lineOriginX + _twipsToPt(box.offsetXTwips),
      };
      var top = lineTop + _twipsToPt(box.offsetYTwips);
      if (setup != null) {
        final onPage = floatingPagePosition(box, setup);
        if (onPage.left != null) left = _twipsToPt(onPage.left!);
        if (onPage.top != null) top = _twipsToPt(onPage.top!);
      }
      final image = images.resolve(box.imageSrc!);
      if (image != null) {
        xObjects[image.name] = image.objectId;
        _drawCroppedImage(builder, image.name, left, top, width, height,
            box.imageCrop);
      }
      return;
    }
    final width =
        _twipsToPt(box.widthTwips > 0 ? box.widthTwips : (box.isShape ? 0 : 1));
    final height = _twipsToPt(
        box.heightTwips > 0 ? box.heightTwips : (box.isShape ? 0 : 1));
    final offsetX = _twipsToPt(box.offsetXTwips);
    var left = switch (box.positionHAlign?.toLowerCase()) {
      'center' => lineOriginX + (lineAvailable - width) / 2 + offsetX,
      'right' => lineOriginX + lineAvailable - width + offsetX,
      _ => lineOriginX + offsetX,
    };
    var top = lineTop + _twipsToPt(box.offsetYTwips);
    if (setup != null) {
      // Âncora relativa à página/margem: o MESMO cálculo do DOM.
      final onPage = floatingPagePosition(box, setup);
      if (onPage.left != null) left = _twipsToPt(onPage.left!);
      if (onPage.top != null) top = _twipsToPt(onPage.top!);
    }

    void paint() {
      if (box.isShape) {
        _paintShape(builder, box, left, top, width, height);
      } else {
        if (_shouldPaintPdfBackground(box.backgroundColor)) {
          builder.fillRect(left, top, width, height, box.backgroundColor!);
        }
        if (box.borderWidthTwips > 0) {
          builder.strokeRect(left, top, width, height,
              color: box.borderColor,
              widthPx: _twipsToPt(box.borderWidthTwips));
        }
      }
      _paintTextBoxContent(writer, builder, segment, box,
          left: left,
          top: top,
          height: height,
          images: images,
          xObjects: xObjects);
    }

    if (box.rotationDeg == 0) {
      paint();
      return;
    }
    // Rotação em torno do CENTRO da forma, com o texto junto — como no Word.
    final radians = box.rotationDeg * math.pi / 180;
    final cos = math.cos(radians), sin = math.sin(radians);
    final cx = left + width / 2, cy = top + height / 2;
    builder.transformed(
      a: cos,
      b: sin,
      c: -sin,
      d: cos,
      e: cx - cos * cx + sin * cy,
      f: cy - sin * cx - cos * cy,
      paint: paint,
    );
  }

  /// A geometria da autoforma (preenchimento, contorno, pontas de seta).
  void _paintShape(PdfContentBuilder builder, FloatingTextBoxLayout box,
      double left, double top, double width, double height) {
    final paths = officeShapePaths(
      preset: box.shape,
      customJson: box.shapePath,
      w: width,
      h: height,
      flipH: box.flipH,
      flipV: box.flipV,
    );
    final strokeWidth = _twipsToPt(box.borderWidthTwips);
    final stroke = box.borderWidthTwips > 0 ? box.borderColor : null;
    var fill = _shouldPaintPdfBackground(box.backgroundColor)
        ? box.backgroundColor
        : null;
    final alpha = box.backgroundAlpha;
    if (fill != null && alpha != null && alpha < 1) {
      fill = officeShadeColor(fill, 1 + (1 - alpha));
    }
    final dash = officeDashPattern(box.lineDash)
        ?.map((d) => d * strokeWidth)
        .toList();
    List<(String, List<double>)> ops(ShapePath path) => [
          for (final c in path.commands)
            switch (c) {
              ShapeMoveTo(:final x, :final y) => ('m', [left + x, top + y]),
              ShapeLineTo(:final x, :final y) => ('l', [left + x, top + y]),
              ShapeCubicTo(:final x1, :final y1, :final x2, :final y2,
                      :final x, :final y) =>
                ('c', [
                  left + x1, top + y1, left + x2, top + y2, left + x,
                  top + y,
                ]),
              ShapeClose() => ('h', <double>[]),
            }
        ];
    for (final path in paths) {
      builder.path(
        ops(path),
        fill: path.fill && fill != null
            ? officeShadeColor(fill, path.shade)
            : null,
        stroke: path.stroke ? stroke : null,
        widthPx: strokeWidth,
        dashPx: dash,
      );
    }
    if (stroke == null) return;
    for (final end in officeLineEnds(paths,
        headEnd: box.headEnd,
        tailEnd: box.tailEnd,
        lineWidth: strokeWidth,
        minSize: 4.5)) {
      builder.path(
        ops(end),
        fill: end.fill ? stroke : null,
        stroke: end.fill ? null : stroke,
        widthPx: strokeWidth,
      );
    }
  }

  /// O texto de dentro da caixa/forma, já com o alinhamento vertical.
  void _paintTextBoxContent(
    PdfWriter writer,
    PdfContentBuilder builder,
    LineSegment segment,
    FloatingTextBoxLayout box, {
    required double left,
    required double top,
    required double height,
    required _PdfImageRegistry images,
    required Map<String, int> xObjects,
  }) {
    if (box.contentBlocks.isNotEmpty) {
      final innerWidthTwips =
          box.widthTwips - box.insetLeftTwips - box.insetRightTwips;
      final innerHeightTwips =
          box.heightTwips - box.insetTopTwips - box.insetBottomTwips;
      if (innerWidthTwips <= 0 || innerHeightTwips <= 0) return;

      final innerLeft = left + _twipsToPt(box.insetLeftTwips);
      final shift = officeTextBoxAnchorShiftTwips(box);
      final innerTop = top + _twipsToPt(box.insetTopTwips + shift);
      final nestedTextBoxes = <_PdfFloatingTextBoxPaint>[];
      for (final block in box.contentBlocks) {
        // The DOM clips the projected subtree to the DrawingML body box.
        // Whole blocks starting outside that box must likewise stay hidden.
        if (block.yTwips + shift >= innerHeightTwips) break;
        final availableTwips = innerWidthTwips - block.indentTwips;
        if (availableTwips <= 0) continue;
        _renderBlock(
          writer,
          builder,
          block,
          x: innerLeft + _twipsToPt(block.indentTwips),
          top: innerTop + _twipsToPt(block.yTwips),
          available: _twipsToPt(availableTwips),
          withMarker: true,
          images: images,
          xObjects: xObjects,
          floatingTextBoxes: nestedTextBoxes,
        );
      }
      for (final paint in nestedTextBoxes) {
        _renderTextBox(
          writer,
          builder,
          paint.segment,
          lineOriginX: paint.lineOriginX,
          lineAvailable: paint.lineAvailable,
          lineTop: paint.lineTop,
          images: images,
          xObjects: xObjects,
        );
      }
      return;
    }
    // Compatibilidade com PageGraphs/snapshots anteriores à projeção rica.
    var baseline = top + segment.style.sizePt + 2;
    for (final line in box.text.split('\n')) {
      if (baseline > top + height) break;
      _drawRunText(writer, builder, line, segment.style,
          x: left + 2, baseline: baseline);
      baseline += segment.style.sizePt * 1.15;
    }
  }
}
