import 'dart:math' as math;

import 'pdf_writer.dart' show pdfFormatNumber, escapePdfString;

/// Builder de content stream PDF que recebe coordenadas do canvas do editor
/// (px CSS, origem no topo-esquerdo, já multiplicadas pelo zoom) e converte
/// para o espaço PDF (pt, origem embaixo-esquerda) com o fator [k].
///
/// Mantém estado de fonte/cor para evitar operadores redundantes; o texto sai
/// como `Tj` com WinAnsiEncoding — selecionável e pesquisável no viewer.
class PdfContentBuilder {
  PdfContentBuilder({required this.pageHeightPt, required this.k});

  /// Altura da página em pontos (para inverter o eixo Y).
  final double pageHeightPt;

  /// Fator px-do-canvas → pt (tipicamente `0.75 / zoom`).
  final double k;

  final StringBuffer _ops = StringBuffer();

  String? _fillColor;
  String? _strokeColor;
  double? _lineWidth;
  bool _dashed = false;
  double _characterSpacingPt = 0;
  double _wordSpacingPt = 0;

  double _x(double x) => x * k;
  double _y(double y) => pageHeightPt - y * k;
  String _n(double v) => pdfFormatNumber(v);

  void _setFill(String cssColor) {
    final String rgb = _cssColorToPdf(cssColor);
    if (_fillColor != rgb) {
      _fillColor = rgb;
      _ops.writeln('$rgb rg');
    }
  }

  void _setStroke(String cssColor) {
    final String rgb = _cssColorToPdf(cssColor);
    if (_strokeColor != rgb) {
      _strokeColor = rgb;
      _ops.writeln('$rgb RG');
    }
  }

  void _setLineWidth(double widthPx) {
    final double pt = widthPx * k;
    if (_lineWidth != pt) {
      _lineWidth = pt;
      _ops.writeln('${_n(pt)} w');
    }
  }

  void _setDash(List<double>? dashPx) {
    final bool wantDash = dashPx != null && dashPx.isNotEmpty;
    if (wantDash) {
      final String pattern = dashPx.map((double d) => _n(d * k)).join(' ');
      _ops.writeln('[$pattern] 0 d');
      _dashed = true;
    } else if (_dashed) {
      _ops.writeln('[] 0 d');
      _dashed = false;
    }
  }

  void _setTextSpacing(double characterSpacingPx, double wordSpacingPx) {
    final characterSpacingPt = characterSpacingPx * k;
    final wordSpacingPt = wordSpacingPx * k;
    if (_characterSpacingPt != characterSpacingPt) {
      _ops.writeln('${_n(characterSpacingPt)} Tc');
      _characterSpacingPt = characterSpacingPt;
    }
    if (_wordSpacingPt != wordSpacingPt) {
      _ops.writeln('${_n(wordSpacingPt)} Tw');
      _wordSpacingPt = wordSpacingPt;
    }
  }

  /// Paint a local top-left coordinate system through an affine transform.
  /// Conjugating with the PDF Y flip keeps text, images and borders together.
  void transformed({required double a, required double b, required double c,
      required double d, required double e, required double f,
      ({double x, double y, double width, double height})? clip,
      required void Function() paint}) {
    _ops.writeln('q');
    if (clip != null) {
      _ops.writeln('${_n(_x(clip.x))} ${_n(_y(clip.y + clip.height))} '
          '${_n(clip.width * k)} ${_n(clip.height * k)} re W n');
    }
    _ops.writeln('${_n(a)} ${_n(-b)} ${_n(-c)} ${_n(d)} '
        '${_n(c * pageHeightPt + e * k)} '
        '${_n(pageHeightPt * (1 - d) - f * k)} cm');
    try {
      paint();
    } finally {
      _ops.writeln('Q');
      // Q restored the graphics state from before paint, not its cached tail.
      _fillColor = null;
      _strokeColor = null;
      _lineWidth = null;
      _dashed = true;
      _characterSpacingPt = double.nan;
      _wordSpacingPt = double.nan;
    }
  }

  /// Texto na baseline ([x],[baselineY]) em px do canvas. [fontResource] é o
  /// nome do recurso (`/F1`), [sizePx] o tamanho em px sem zoom já aplicado ao
  /// k... isto é: o tamanho em px do canvas (com zoom), convertido aqui.
  void text({
    required String fontResource,
    required double sizePx,
    required String winAnsiText,
    required double x,
    required double baselineY,
    String color = '#000000',
    double characterSpacingPx = 0,
    double wordSpacingPx = 0,
  }) {
    if (winAnsiText.isEmpty) return;
    _setFill(color);
    _ops.writeln('BT');
    _setTextSpacing(characterSpacingPx, wordSpacingPx);
    _ops
      ..writeln('$fontResource ${_n(sizePx * k)} Tf')
      ..writeln('${_n(_x(x))} ${_n(_y(baselineY))} Td')
      ..writeln('(${escapePdfString(winAnsiText)}) Tj')
      ..writeln('ET');
  }

  /// Texto GIRADO em torno do próprio centro — a marca-d'água diagonal.
  ///
  /// A rotação entra na MATRIZ DE TEXTO (`Tm`), não num `q/cm/Q` em volta do
  /// bloco: o builder trabalha em coordenadas de topo-esquerda e converte y
  /// ao escrever, então girar o sistema de coordenadas inteiro giraria
  /// também essa conversão e o texto sairia da página. Com `Tm`, o resto do
  /// content stream continua no espaço de sempre.
  ///
  /// [centerX]/[baselineY] são o CENTRO horizontal e a baseline desejada;
  /// [textWidth] é a largura que a fonte vai desenhar, usada para recuar meia
  /// largura ao longo do eixo já girado — é isso que centra a marca em vez de
  /// ancorá-la pelo canto.
  void textRotated({
    required String fontResource,
    required double sizePx,
    required String winAnsiText,
    required double centerX,
    required double baselineY,
    required double textWidth,
    required double degrees,
    String color = '#000000',
  }) {
    if (winAnsiText.isEmpty) return;
    _setFill(color);
    final radians = degrees * math.pi / 180;
    final cos = math.cos(radians);
    final sin = math.sin(radians);
    final halfWidthPt = textWidth * k / 2;
    // Origem = centro − meia largura ao longo da direção do texto. No espaço
    // do PDF o eixo y cresce para CIMA, então um ângulo positivo sobe.
    final originX = _x(centerX) - halfWidthPt * cos;
    final originY = _y(baselineY) - halfWidthPt * sin;
    _ops.writeln('BT');
    _setTextSpacing(0, 0);
    _ops
      ..writeln('$fontResource ${_n(sizePx * k)} Tf')
      ..writeln('${_n(cos)} ${_n(sin)} ${_n(-sin)} ${_n(cos)} '
          '${_n(originX)} ${_n(originY)} Tm')
      ..writeln('(${escapePdfString(winAnsiText)}) Tj')
      ..writeln('ET');
  }

  /// Texto codificado como string hexadecimal de CIDs (`Identity-H`), para
  /// fontes embutidas — [hexString] já vem com os delimitadores `<...>` de
  /// `EmbeddedCidFont.encodeText`. O `(...) Tj` de [text] só fala WinAnsi;
  /// sem este operador a fonte CID ficava pronta e inutilizável.
  /// Texto CID com KERNING: array TJ com ajustes em milésimos de em entre
  /// as strings hex (positivo move à esquerda — a convenção do PDF).
  void textCidTJ({
    required String fontResource,
    required double sizePx,
    required List<(String hex, int adjust)> pieces,
    required double x,
    required double baselineY,
    String color = '#000000',
  }) {
    if (pieces.isEmpty) return;
    _setFill(color);
    final resource =
        fontResource.startsWith('/') ? fontResource : '/${'$fontResource'}';
    _ops.writeln('BT');
    // O espaçamento de fontes CID é codificado no próprio array TJ (Tw só
    // reconhece o byte 0x20 em fontes simples). Zera estado que uma fonte
    // WinAnsi anterior possa ter deixado persistente entre objetos BT/ET.
    _setTextSpacing(0, 0);
    _ops
      ..writeln('$resource ${_n(sizePx * k)} Tf')
      ..writeln('${_n(_x(x))} ${_n(_y(baselineY))} Td');
    final array = StringBuffer('[');
    for (final (hex, adjust) in pieces) {
      array.write(hex);
      if (adjust != 0) array.write(' $adjust ');
    }
    array.write('] TJ');
    _ops
      ..writeln(array)
      ..writeln('ET');
  }

  void textCid({
    required String fontResource,
    required double sizePx,
    required String hexString,
    required double x,
    required double baselineY,
    String color = '#000000',
  }) {
    if (hexString.length <= 2) return;
    _setFill(color);
    _ops.writeln('BT');
    _setTextSpacing(0, 0);
    _ops
      ..writeln('$fontResource ${_n(sizePx * k)} Tf')
      ..writeln('${_n(_x(x))} ${_n(_y(baselineY))} Td')
      ..writeln('$hexString Tj')
      ..writeln('ET');
  }

  /// Retângulo preenchido; coordenadas/tamanho em px do canvas.
  void fillRect(double x, double y, double w, double h, String cssColor) {
    if (w <= 0 || h <= 0) return;
    _setFill(cssColor);
    _ops.writeln(
        '${_n(_x(x))} ${_n(_y(y + h))} ${_n(w * k)} ${_n(h * k)} re f');
  }

  /// Linha entre dois pontos em px do canvas.
  void strokeLine(
    double x1,
    double y1,
    double x2,
    double y2, {
    String color = '#000000',
    double widthPx = 1,
    List<double>? dashPx,
  }) {
    _setStroke(color);
    _setLineWidth(widthPx);
    _setDash(dashPx);
    _ops
      ..writeln('${_n(_x(x1))} ${_n(_y(y1))} m')
      ..writeln('${_n(_x(x2))} ${_n(_y(y2))} l S');
  }

  /// Contorno de retângulo em px do canvas.
  void strokeRect(
    double x,
    double y,
    double w,
    double h, {
    String color = '#000000',
    double widthPx = 1,
    List<double>? dashPx,
  }) {
    _setStroke(color);
    _setLineWidth(widthPx);
    _setDash(dashPx);
    _ops.writeln(
        '${_n(_x(x))} ${_n(_y(y + h))} ${_n(w * k)} ${_n(h * k)} re S');
  }

  /// Posiciona um XObject de imagem ([resourceName], ex.: `Im1`) no retângulo
  /// dado em px do canvas.
  ///
  /// [clipLeft]/[clipRight] (e [clipTop]/[clipBottom]) recortam o desenho
  /// — é assim que um `a:srcRect` mostra só o miolo da imagem.
  void drawImage(String resourceName, double x, double y, double w, double h,
      {double? clipTop,
      double? clipBottom,
      double? clipLeft,
      double? clipRight}) {
    if (w <= 0 || h <= 0) return;
    _ops.writeln('q');
    if ((clipTop != null && clipBottom != null) ||
        clipLeft != null ||
        clipRight != null) {
      final top = clipTop ?? y;
      final bottom = clipBottom ?? y + h;
      final left = clipLeft ?? x;
      final right = clipRight ?? x + w;
      _ops.writeln('${_n(_x(left))} ${_n(_y(bottom))} '
          '${_n((right - left) * k)} ${_n((bottom - top) * k)} re W n');
    }
    _ops
      ..writeln('${_n(w * k)} 0 0 ${_n(h * k)} '
          '${_n(_x(x))} ${_n(_y(y + h))} cm')
      ..writeln('/$resourceName Do')
      ..writeln('Q');
  }

  /// Caminho vetorial (autoformas): [commands] em px do canvas, cada um
  /// `('m', [x, y])`, `('l', [x, y])`, `('c', [x1, y1, x2, y2, x, y])` ou
  /// `('h', [])`. Preenche com [fill] (regra par-ímpar, que é como o
  /// DrawingML recorta o furo da rosca e da moldura) e/ou contorna com
  /// [stroke].
  void path(
    List<(String, List<double>)> commands, {
    String? fill,
    String? stroke,
    double widthPx = 1,
    List<double>? dashPx,
  }) {
    if (commands.isEmpty || (fill == null && stroke == null)) return;
    if (fill != null) _setFill(fill);
    if (stroke != null) {
      _setStroke(stroke);
      _setLineWidth(widthPx);
      _setDash(dashPx);
    }
    for (final (op, v) in commands) {
      switch (op) {
        case 'm':
          _ops.writeln('${_n(_x(v[0]))} ${_n(_y(v[1]))} m');
        case 'l':
          _ops.writeln('${_n(_x(v[0]))} ${_n(_y(v[1]))} l');
        case 'c':
          _ops.writeln('${_n(_x(v[0]))} ${_n(_y(v[1]))} '
              '${_n(_x(v[2]))} ${_n(_y(v[3]))} '
              '${_n(_x(v[4]))} ${_n(_y(v[5]))} c');
        case 'h':
          _ops.writeln('h');
      }
    }
    _ops.writeln(fill != null && stroke != null
        ? 'B*'
        : fill != null
            ? 'f*'
            : 'S');
  }

  /// Texto com CONTORNO (WordArt): o que [paint] desenhar sai com o modo de
  /// renderização `Tr` 2 (preenche e contorna) ou 1 (só contorno, letra
  /// vazada). O estado fica isolado em `q`/`Q`.
  void textEffect({
    required String strokeColor,
    required double strokeWidthPx,
    bool fill = true,
    required void Function() paint,
  }) {
    _ops.writeln('q');
    _setStroke(strokeColor);
    _setLineWidth(strokeWidthPx);
    _setDash(null);
    _ops.writeln('1 j ${fill ? 2 : 1} Tr');
    try {
      paint();
    } finally {
      _ops.writeln('Q');
      _fillColor = null;
      _strokeColor = null;
      _lineWidth = null;
      _dashed = true;
      _characterSpacingPt = double.nan;
      _wordSpacingPt = double.nan;
    }
  }

  /// Estado gráfico manual (para rotação de marca d'água etc.).
  void rawOp(String op) => _ops.writeln(op);

  /// Define cor de preenchimento para operadores emitidos via [rawOp].
  void setFillColor(String cssColor) => _setFill(cssColor);

  /// Define cor e espessura de traço para operadores emitidos via [rawOp].
  void setStrokeStyle(String cssColor, double widthPx) {
    _setStroke(cssColor);
    _setLineWidth(widthPx);
    _setDash(null);
  }

  /// Invalida o cache de estado (após `Q` restaurar o estado gráfico).
  void invalidateGraphicsState() {
    _fillColor = null;
    _strokeColor = null;
    _lineWidth = null;
    _dashed = false;
  }

  bool get isEmpty => _ops.isEmpty;

  List<int> build() => _ops.toString().codeUnits;
}

/// Converte cor CSS (`#rgb`, `#rrggbb`, `rgb()/rgba()`, nomes comuns) para o
/// triplo `r g b` PDF em 0..1.
String _cssColorToPdf(String css) {
  final String value = css.trim().toLowerCase();
  int r = 0, g = 0, b = 0;
  if (value.startsWith('#')) {
    final String hex = value.substring(1);
    if (hex.length == 3) {
      r = int.parse(hex[0] * 2, radix: 16);
      g = int.parse(hex[1] * 2, radix: 16);
      b = int.parse(hex[2] * 2, radix: 16);
    } else if (hex.length >= 6) {
      r = int.parse(hex.substring(0, 2), radix: 16);
      g = int.parse(hex.substring(2, 4), radix: 16);
      b = int.parse(hex.substring(4, 6), radix: 16);
    }
  } else if (value.startsWith('rgb')) {
    final List<String> parts = value
        .substring(value.indexOf('(') + 1,
            value.contains(')') ? value.indexOf(')') : value.length)
        .split(',');
    if (parts.length >= 3) {
      r = double.tryParse(parts[0].trim())?.round() ?? 0;
      g = double.tryParse(parts[1].trim())?.round() ?? 0;
      b = double.tryParse(parts[2].trim())?.round() ?? 0;
    }
  } else {
    const Map<String, List<int>> named = <String, List<int>>{
      'black': <int>[0, 0, 0],
      'white': <int>[255, 255, 255],
      'red': <int>[255, 0, 0],
      'green': <int>[0, 128, 0],
      'blue': <int>[0, 0, 255],
      'yellow': <int>[255, 255, 0],
      'gray': <int>[128, 128, 128],
      'grey': <int>[128, 128, 128],
    };
    final List<int>? rgb = named[value];
    if (rgb != null) {
      r = rgb[0];
      g = rgb[1];
      b = rgb[2];
    }
  }
  String c(int v) => pdfFormatNumber(v / 255);
  return '${c(r)} ${c(g)} ${c(b)}';
}

// ── Fontes standard-14 e WinAnsi ────────────────────────────────────────

/// Resolve a família CSS usada pelo editor para uma fonte standard-14
/// metricamente próxima (Arial→Helvetica, Times New Roman→Times etc.).
String standardFontFor(
    {String? family, bool bold = false, bool italic = false}) {
  final String f = (family ?? '').toLowerCase();
  final bool isMono =
      f.contains('courier') || f.contains('mono') || f.contains('consolas');
  final bool isSerif = !isMono &&
      (f.contains('times') ||
          f.contains('georgia') ||
          f.contains('garamond') ||
          f.contains('cambria') ||
          f.contains('book') ||
          (f.contains('serif') && !f.contains('sans')));
  if (isMono) {
    if (bold && italic) return 'Courier-BoldOblique';
    if (bold) return 'Courier-Bold';
    if (italic) return 'Courier-Oblique';
    return 'Courier';
  }
  if (isSerif) {
    if (bold && italic) return 'Times-BoldItalic';
    if (bold) return 'Times-Bold';
    if (italic) return 'Times-Italic';
    return 'Times-Roman';
  }
  if (bold && italic) return 'Helvetica-BoldOblique';
  if (bold) return 'Helvetica-Bold';
  if (italic) return 'Helvetica-Oblique';
  return 'Helvetica';
}

const Map<int, int> _winAnsiSpecials = <int, int>{
  0x20ac: 0x80,
  0x201a: 0x82,
  0x0192: 0x83,
  0x201e: 0x84,
  0x2026: 0x85,
  0x2020: 0x86,
  0x2021: 0x87,
  0x02c6: 0x88,
  0x2030: 0x89,
  0x0160: 0x8a,
  0x2039: 0x8b,
  0x0152: 0x8c,
  0x017d: 0x8e,
  0x2018: 0x91,
  0x2019: 0x92,
  0x201c: 0x93,
  0x201d: 0x94,
  0x2022: 0x95,
  0x2013: 0x96,
  0x2014: 0x97,
  0x02dc: 0x98,
  0x2122: 0x99,
  0x0161: 0x9a,
  0x203a: 0x9b,
  0x0153: 0x9c,
  0x017e: 0x9e,
  0x0178: 0x9f,
};

/// Codifica [text] em WinAnsi (cp1252). Codepoints sem mapeamento viram
/// aproximações ASCII ou são omitidos (nunca lançam).
String encodeWinAnsi(String text) {
  final StringBuffer out = StringBuffer();
  for (final int cp in text.runes) {
    if (cp == 0x200b || cp == 0xfeff || cp == 0x0) continue; // zero-width
    if (cp >= 0x20 && cp <= 0x7e) {
      out.writeCharCode(cp);
    } else if (cp >= 0xa0 && cp <= 0xff) {
      out.writeCharCode(cp);
    } else if (_winAnsiSpecials.containsKey(cp)) {
      out.writeCharCode(_winAnsiSpecials[cp]!);
    } else if (cp == 0x2028 || cp == 0x2029 || cp == 0x0a || cp == 0x0d) {
      // quebras não têm glifo
    } else if (cp == 0x00a0 || cp == 0x2007 || cp == 0x202f) {
      out.writeCharCode(0x20);
    } else if (cp == 0x2212) {
      out.writeCharCode(0x2d); // sinal de menos
    } else if (cp == 0x2713 || cp == 0x2714) {
      out.writeCharCode(0x76); // ✓ → v (aproximação)
    } else {
      out.writeCharCode(0x3f); // '?'
    }
  }
  return out.toString();
}
