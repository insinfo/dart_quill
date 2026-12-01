/// Gera o conjunto de ícones coloridos "estilo Word" do OfficeWordEditor.
///
/// Desenho original, inspirado na linguagem visual da ribbon do Word
/// (Fluent): contorno cinza-grafite de 1 px, acentos em azul, laranja,
/// vermelho, verde e amarelo, e preenchimentos claros. Nenhum arquivo da
/// Microsoft é usado — cada ícone é escrito aqui, coordenada a coordenada,
/// numa grade de 20×20 (traços de 1 px em coordenadas x.5, para ficarem
/// nítidos em 20 px). O "Colar" grande usa uma grade própria de 28×28.
///
/// Saídas (em `assets/word_icons/`):
///
///   svg/<nome>.svg     um arquivo por ícone (abre no CorelDRAW/TraceDraw)
///   word_icons.css     substituto direto de `office_word_icons.css`: as
///                      mesmas classes `dq-icon-<nome>`, agora coloridas
///   preview.html       folha de conferência (20 px, 28 px, zoom de pixel)
///   word_icons_sheet.svg  todos numa folha, um grupo por nome (→ .cdr)
///   manifest.json      inventário: nome, tamanho, conjunto (editor/extended)
///
/// Instruções para modelos de linguagem (e pessoas) reconstruírem ou
/// estenderem o conjunto: assets/word_icons/SKILL.md.
///
/// Uso:
///
/// ```
/// dart run tool/build_word_icons.dart
/// ```
library;

import 'dart:io';

// ---------------------------------------------------------------- paleta --

const ink = '#424242'; // contorno principal
const ink2 = '#8A8A8A'; // linhas de "texto" e elementos secundários
const dot = '#A6A6A6'; // linhas pontilhadas (bordas não aplicadas)
const white = '#FFFFFF';
const blue = '#0F6CBD';
const blueMid = '#479EF5';
const blueFill = '#CFE4FA';
const orange = '#E07A00';
const orangeFill = '#FFD898';
const red = '#D13438';
const redFill = '#F7B9BD';
const green = '#107C41';
const yellow = '#FFC83D';
const yellowDark = '#C98F00';
const gray = '#9E9E9E'; // cinza médio (virolas, tampas)
const blueSoft = '#9CC8F0'; // azul esmaecido (marca-d'água)
const greenMid = '#5CB85C'; // verde médio (SmartArt)
const blueGlow = '#B4D6FA'; // brilho azul (efeitos de texto)
const bluePale = '#E5F1FB'; // azul quase branco (imagem atrás do texto)
const shadow = '#C8C8C8'; // sombra
const checker = '#E0E0E0'; // quadriculado de transparência
const yellowPale = '#FFE08A'; // amarelo claro (pasta aberta)
const rulerFill = '#FFF4CE'; // creme da régua
const purple = '#8764B8'; // roxo (roda de cores)

// --------------------------------------------------------------- helpers --

String n(num v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  var s = v.toStringAsFixed(3);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  return s;
}

/// Caminho com contorno (`s`) e/ou preenchimento (`f`).
String p(String d,
    {String? s = ink,
    String? f,
    num w = 1,
    String? dash,
    String extra = ''}) {
  final b = StringBuffer('<path d="$d"');
  b.write(' fill="${f ?? 'none'}"');
  if (s != null) {
    b.write(' stroke="$s"');
    if (w != 1) b.write(' stroke-width="${n(w)}"');
    if (dash != null) b.write(' stroke-dasharray="$dash"');
  }
  b.write('$extra/>');
  return b.toString();
}

/// Só preenchimento.
String fl(String d, String color, {String extra = ''}) =>
    p(d, s: null, f: color, extra: extra);

String rect(num x, num y, num w, num h,
    {String? s = ink, String? f, num rx = 0, num sw = 1, String? dash}) {
  final b = StringBuffer(
      '<rect x="${n(x)}" y="${n(y)}" width="${n(w)}" height="${n(h)}"');
  if (rx != 0) b.write(' rx="${n(rx)}"');
  b.write(' fill="${f ?? 'none'}"');
  if (s != null) {
    b.write(' stroke="$s"');
    if (sw != 1) b.write(' stroke-width="${n(sw)}"');
    if (dash != null) b.write(' stroke-dasharray="$dash"');
  }
  b.write('/>');
  return b.toString();
}

String circle(num cx, num cy, num r, {String? s = ink, String? f, num sw = 1}) {
  final b = StringBuffer('<circle cx="${n(cx)}" cy="${n(cy)}" r="${n(r)}"');
  b.write(' fill="${f ?? 'none'}"');
  if (s != null) {
    b.write(' stroke="$s"');
    if (sw != 1) b.write(' stroke-width="${n(sw)}"');
  }
  b.write('/>');
  return b.toString();
}

/// Linha horizontal de 1 px (y em x.5), pontas retas.
String hl(num y, num x0, num x1, {String c = ink, String? dash}) =>
    p('M${n(x0)} ${n(y)}H${n(x1)}', s: c, dash: dash,
        extra: ' stroke-linecap="butt"');

/// Linha vertical de 1 px (x em x.5), pontas retas.
String vl(num x, num y0, num y1, {String c = ink, String? dash}) =>
    p('M${n(x)} ${n(y0)}V${n(y1)}', s: c, dash: dash,
        extra: ' stroke-linecap="butt"');

String g(String body, String transform) =>
    '<g transform="$transform">$body</g>';

/// Página com canto dobrado.
String page(num x0, num y0, num x1, num y1,
    {num fold = 3, String fill = white, String s = ink}) {
  return p(
          'M${n(x0)} ${n(y0)}H${n(x1 - fold)}L${n(x1)} ${n(y0 + fold)}'
          'V${n(y1)}H${n(x0)}Z',
          s: s,
          f: fill) +
      p('M${n(x1 - fold)} ${n(y0)}V${n(y0 + fold)}H${n(x1)}', s: s);
}

/// Folha sem dobra, cantos levemente arredondados.
String sheet(num x0, num y0, num x1, num y1,
        {String fill = white, String s = ink}) =>
    rect(x0, y0, x1 - x0, y1 - y0, s: s, f: fill, rx: 1);

/// Letra "A" em traço.
String glyphA(num x0, num y0, num x1, num y1,
    {String c = ink, num w = 1.5, double bar = 0.68}) {
  final mx = (x0 + x1) / 2;
  final yc = y0 + (y1 - y0) * bar;
  final f = (y1 - yc) / (y1 - y0);
  final xl = x0 + (mx - x0) * f;
  final xr = x1 - (x1 - mx) * f;
  return p(
      'M${n(x0)} ${n(y1)}L${n(mx)} ${n(y0)}L${n(x1)} ${n(y1)}'
      'M${n(xl)} ${n(yc)}H${n(xr)}',
      s: c,
      w: w);
}

/// Retângulo de imagem com montanha e sol.
String picture(num x0, num y0, num x1, num y1, {bool sun = true}) {
  final w = x1 - x0, h = y1 - y0;
  final base = y1;
  final m = StringBuffer()
    ..write(rect(x0, y0, w, h, s: ink, f: white, rx: 1));
  // montanha (preenchida, recortada pelo próprio desenho)
  final mx = x0 + w * 0.36, my = y0 + h * 0.45;
  final rx = x0 + w * 0.68, ry = y0 + h * 0.62;
  m.write(fl(
      'M${n(x0 + .5)} ${n(base - .5 - h * 0.12)}L${n(mx)} ${n(my)}'
      'L${n(x0 + w * 0.56)} ${n(y0 + h * 0.66)}L${n(rx)} ${n(ry)}'
      'L${n(x1 - .5)} ${n(base - .5 - h * 0.06)}V${n(base - .5)}H${n(x0 + .5)}Z',
      blueMid));
  if (sun) {
    m.write(circle(x0 + w * 0.72, y0 + h * 0.3, h * 0.13, s: null, f: yellow));
  }
  m.write(rect(x0, y0, w, h, s: ink, rx: 1));
  return m.toString();
}

// ------------------------------------------------ fonte de pixel (3×5) --
//
// Letras e números miúdos (ABC, 123, PDF...) desenhados pixel a pixel: em
// 20 px um glifo vetorial de 5 px de altura vira borrão; assim fica nítido.

const Map<String, List<String>> pxFont = {
  'A': ['.1.', '1.1', '111', '1.1', '1.1'],
  'B': ['11.', '1.1', '11.', '1.1', '11.'],
  'C': ['.11', '1..', '1..', '1..', '.11'],
  'D': ['11.', '1.1', '1.1', '1.1', '11.'],
  'F': ['111', '1..', '11.', '1..', '1..'],
  'L': ['1..', '1..', '1..', '1..', '111'],
  'P': ['11.', '1.1', '11.', '1..', '1..'],
  'T': ['111', '.1.', '.1.', '.1.', '.1.'],
  'Z': ['111', '..1', '.1.', '1..', '111'],
  '0': ['111', '1.1', '1.1', '1.1', '111'],
  '1': ['.1.', '11.', '.1.', '.1.', '111'],
  '2': ['11.', '..1', '.1.', '1..', '111'],
  '3': ['11.', '..1', '.1.', '..1', '11.'],
  '%': ['1.1', '..1', '.1.', '1..', '1.1'],
};

/// Desenha um bitmap (linhas de '1'/'.') a partir de (x, y), em pixels
/// inteiros, juntando as sequências de cada linha num só retângulo.
String bitmap(List<String> rows, int x, int y, String color) {
  final b = StringBuffer();
  for (var r = 0; r < rows.length; r++) {
    final row = rows[r];
    var c = 0;
    while (c < row.length) {
      if (row[c] != '1') {
        c++;
        continue;
      }
      final start = c;
      while (c < row.length && row[c] == '1') {
        c++;
      }
      b.write(rect(x + start, y + r, c - start, 1, s: null, f: color));
    }
  }
  return b.toString();
}

/// Texto na fonte de pixel 3×5, com 1 px entre letras.
String px(String text, int x, int y, String color, {int gap = 1}) {
  final b = StringBuffer();
  var cx = x;
  for (final ch in text.split('')) {
    if (ch != ' ') b.write(bitmap(pxFont[ch]!, cx, y, color));
    cx += 3 + gap;
  }
  return b.toString();
}

// -------------------------------------------------- formas reutilizáveis --

/// Selo redondo (verde "+", vermelho "×", verde "✓") no canto do ícone.
String badgePlus(num cx, num cy, {String c = green}) =>
    circle(cx, cy, 3.5, s: null, f: c) +
    p('M${n(cx)} ${n(cy - 2)}v4m-2-2h4', s: white);
String badgeX(num cx, num cy) =>
    circle(cx, cy, 3.5, s: null, f: red) +
    p('M${n(cx - 1.5)} ${n(cy - 1.5)}l3 3m0-3-3 3', s: white);
String badgeCheck(num cx, num cy) =>
    circle(cx, cy, 3.5, s: null, f: green) +
    p('M${n(cx - 1.8)} ${n(cy)}l1.2 1.3 2.4-2.6', s: white);

/// Lápis a 45°, ponta em baixo à esquerda; (dx, dy) desloca o desenho
/// canônico (ponta em 8.5,17.5).
String pencil({num dx = 0, num dy = 0, String body = white}) => g(
    p('M8.5 17.5l.8-2.8 6.6-6.6a1.4 1.4 0 0 1 2 2l-6.6 6.6z', s: ink, f: body) +
        p('M14.5 9.5l2 2') +
        fl('M8.5 17.5l.5-1.6 1.1 1.1z', ink),
    'translate(${n(dx)} ${n(dy)})');

/// Engrenagem centrada em (cx, cy).
String gear(num cx, num cy,
    {num ro = 7, num ri = 5.2, int teeth = 8, num hole = 2.2}) {
  final pts = <String>[];
  final steps = teeth * 4;
  for (var k = 0; k < steps; k++) {
    final a = 2 * 3.141592653589793 * (k - 0.5) / steps;
    final r = (k % 4 == 1 || k % 4 == 2) ? ro : ri;
    final x = cx + r * _cos(a), y = cy + r * _sin(a);
    pts.add('${n(x)} ${n(y)}');
  }
  return p('M${pts.join('L')}Z', s: ink, f: white) +
      circle(cx, cy, hole, s: blue, f: blueFill);
}

/// Estrela de [points] pontas.
String star(num cx, num cy, num ro, num ri,
    {int points = 5, String? s, String f = yellow}) {
  final pts = <String>[];
  for (var k = 0; k < points * 2; k++) {
    final a = -3.141592653589793 / 2 + 3.141592653589793 * k / points;
    final r = k.isEven ? ro : ri;
    pts.add('${n(cx + r * _cos(a))} ${n(cy + r * _sin(a))}');
  }
  return p('M${pts.join('L')}Z', s: s, f: f);
}

double _cos(num a) => _round(_c(a.toDouble()));
double _sin(num a) => _round(_c(a.toDouble() - 3.141592653589793 / 2));
double _round(double v) => (v * 10000).roundToDouble() / 10000;
double _c(double a) {
  // cos por série, sem dart:math (para o gerador continuar só com dart:io)
  a = a % (2 * 3.141592653589793);
  var term = 1.0, sum = 1.0;
  for (var i = 1; i < 30; i++) {
    term *= -a * a / ((2 * i - 1) * (2 * i));
    sum += term;
  }
  return sum;
}

/// Janela com barra de título azul.
String window(num x0, num y0, num x1, num y1, {String bar = blue}) =>
    rect(x0, y0, x1 - x0, y1 - y0, s: ink, f: white, rx: 1) +
    rect(x0 + .5, y0 + .5, x1 - x0 - 1, 3, s: null, f: bar);

/// Pessoa (cabeça e ombros).
String person(num cx, num top, {String s = ink, String f = white}) =>
    circle(cx, top + 2.5, 2.5, s: s, f: f) +
    p('M${n(cx - 4.5)} ${n(top + 11.5)}c0-2.8 2-4.5 4.5-4.5s4.5 1.7 4.5 4.5',
        s: s, f: f);

/// Livro aberto (lombada em x = 9.5).
String bookOpen({String f = white}) =>
    p('M9.5 5.5c-1.5-1.3-3.5-2-7-2v11c3.5 0 5.5.7 7 2 1.5-1.3 3.5-2 7-2v-11c-3.5 0-5.5.7-7 2z',
        s: ink, f: f) +
    vl(9.5, 5.5, 16.5);

/// Olho.
String eye(num cy) =>
    p('M2.5 ${n(cy)}s2.8-4.5 7.5-4.5 7.5 4.5 7.5 4.5-2.8 4.5-7.5 4.5-7.5-4.5-7.5-4.5z',
        s: ink, f: white) +
    circle(10, cy, 2.2, s: null, f: blue);

/// Globo.
String globe(num cx, num cy, num r, {String s = blue, String f = white}) =>
    circle(cx, cy, r, s: s, f: f) +
    '<ellipse cx="${n(cx)}" cy="${n(cy)}" rx="${n(r * .45)}" ry="${n(r)}" stroke="$s" fill="none"/>' +
    p('M${n(cx - r)} ${n(cy)}h${n(2 * r)}', s: s);

/// Setas circulares (atualizar).
String refresh({String c = green}) =>
    p('M15.8 8.5A6 6 0 0 0 4.5 7.2', s: c) +
    p('M4.2 11.5A6 6 0 0 0 15.5 12.8', s: c) +
    p('M15.5 3.5v4h-4', s: c) +
    p('M4.5 16.5v-4h4', s: c);

/// Envelope.
String envelope(num x0, num y0, num x1, num y1) =>
    rect(x0, y0, x1 - x0, y1 - y0, s: ink, f: white, rx: 1) +
    p('M${n(x0 + .5)} ${n(y0 + 1)}L${n((x0 + x1) / 2)} ${n(y0 + (y1 - y0) * .55)}'
        'L${n(x1 - .5)} ${n(y0 + 1)}');

/// Pasta amarela.
String folder({bool open = false}) =>
    p('M2.5 5a1.5 1.5 0 0 1 1.5-1.5h3.6l1.6 1.6h6.3a1.5 1.5 0 0 1 1.5 1.5v8.4a1.5 1.5 0 0 1-1.5 1.5H4a1.5 1.5 0 0 1-1.5-1.5z',
        s: yellowDark, f: yellow) +
    (open
        ? p('M4.6 9h13.2l-2 7.5H2.5z', s: yellowDark, f: yellowPale)
        : hl(7.5, 3, 17, c: yellowDark));

/// Tabela 3×3 com uma linha ou coluna nova (azul) — para inserir.
String tableInsert(String where) {
  final b = StringBuffer(rect(2.5, 2.5, 15, 15, s: ink, f: white));
  switch (where) {
    case 'above':
      b.write(rect(3, 3, 14, 4, s: null, f: blueFill));
      break;
    case 'below':
      b.write(rect(3, 13, 14, 4, s: null, f: blueFill));
      break;
    case 'left':
      b.write(rect(3, 3, 4, 14, s: null, f: blueFill));
      break;
    case 'right':
      b.write(rect(13, 3, 4, 14, s: null, f: blueFill));
      break;
  }
  b
    ..write(hl(7.5, 3, 17))
    ..write(hl(12.5, 3, 17))
    ..write(vl(7.5, 3, 17))
    ..write(vl(12.5, 3, 17))
    ..write(rect(2.5, 2.5, 15, 15, s: ink));
  return b.toString();
}

/// Tabela 3×3 com uma linha/coluna marcada em vermelho — para excluir.
String tableDelete(String what) {
  final b = StringBuffer(rect(2.5, 2.5, 11, 11, s: ink, f: white));
  if (what == 'row') b.write(rect(3, 6, 10, 3, s: null, f: redFill));
  if (what == 'col') b.write(rect(6, 3, 3, 10, s: null, f: redFill));
  if (what == 'table') b.write(rect(3, 3, 10, 10, s: null, f: redFill));
  b
    ..write(hl(5.5, 3, 13))
    ..write(hl(9.5, 3, 13))
    ..write(vl(5.5, 3, 13))
    ..write(vl(9.5, 3, 13))
    ..write(rect(2.5, 2.5, 11, 11, s: ink))
    ..write(badgeX(14.5, 14.5));
  return b.toString();
}

// -------------------------------------------- bordas (grade 3.5 .. 17.5) --

const _b0 = 3.5, _bm = 10.5, _b1 = 17.5;

String _borderGrid(Set<String> solid) {
  final b = StringBuffer();
  // pontilhado de tudo; os traços sólidos vêm por cima
  for (final y in [_b0, _bm, _b1]) {
    b.write(hl(y, 3, 18, c: dot, dash: '1 1'));
  }
  for (final x in [_b0, _bm, _b1]) {
    b.write(vl(x, 3, 18, c: dot, dash: '1 1'));
  }
  if (solid.contains('top')) b.write(hl(_b0, 3, 18));
  if (solid.contains('bottom')) b.write(hl(_b1, 3, 18));
  if (solid.contains('left')) b.write(vl(_b0, 3, 18));
  if (solid.contains('right')) b.write(vl(_b1, 3, 18));
  if (solid.contains('h')) b.write(hl(_bm, 3, 18));
  if (solid.contains('v')) b.write(vl(_bm, 3, 18));
  return b.toString();
}

// --------------------------------------------- disposição do texto (wrap) --

String _wrapImage({bool opaque = true}) =>
    rect(7.5, 5.5, 6, 8, s: blue, f: opaque ? blueFill : bluePale) +
    fl('M8 13V11.2L9.8 9.4 11.2 10.8 11.9 10.1 13 11.2V13Z', blueMid);

String _rows(List<List<num>> segs) {
  // cada item: [y, x0, x1]
  return segs.map((s) => hl(s[0], s[1], s[2], c: ink2)).join();
}

// --------------------------------------------------------------- ícones --

typedef Icon = ({int size, String body});

Icon i20(String body) => (size: 20, body: body);

/// Ícones que o editor já usa (mesmos nomes de office_word_icons.css).
final Map<String, Icon> icons = {
  // ---------------------------------------------------- Página Inicial --
  'undo': i20(p('M5.5 8.5h7a3.5 3.5 0 0 1 0 7H9') +
      p('M8.5 5.5 5.5 8.5 8.5 11.5')),
  'redo': i20(g(
      p('M5.5 8.5h7a3.5 3.5 0 0 1 0 7H9') + p('M8.5 5.5 5.5 8.5 8.5 11.5'),
      'matrix(-1 0 0 1 20 0)')),
  'cut': i20(p('M7.5 12.5 13.5 3') +
      p('M12.5 12.5 6.5 3') +
      circle(6, 14.5, 2.5, s: blue, sw: 1.25) +
      circle(14, 14.5, 2.5, s: blue, sw: 1.25)),
  'copy': i20(p('M4.5 14.5V3.5a1 1 0 0 1 1-1h6') +
      page(7.5, 5.5, 15.5, 17.5, fold: 3)),
  'paste': (
    size: 28,
    body: rect(5.5, 5.5, 15, 19, s: orange, f: orangeFill, rx: 1.5) +
        rect(9.5, 3.5, 7, 4, s: ink, f: white, rx: 1) +
        page(13.5, 11.5, 23.5, 25.5, fold: 4),
  ),
  'copystyle': i20(g(
      rect(8.5, 1.5, 3, 7, s: ink, f: white, rx: 1.5) +
          rect(6.5, 8.5, 7, 3, s: ink, f: gray) +
          p('M6.5 11.5h7v2.5c0 2-1.5 4-3.5 4.5-2-.5-3.5-2.5-3.5-4.5z',
              s: orange, f: orangeFill),
      'rotate(40 10 10)')),
  'bold': i20(fl('M5 16V4h2.6L12.5 12V4H15v12h-2.6L7.5 8v8z', ink)),
  'italic': i20(fl(
      'M8.6 4h6v1.5h-2.2L9.9 14.5h2.1V16H5.9v-1.5h2.2l2.5-9H8.6z', ink)),
  'underline': i20(p(
          'M13.6 5.6C13 4.3 11.7 3.6 10 3.6 7.9 3.6 6.5 4.7 6.5 6.3c0 3.8 7.2 2.1 7.2 5.7 0 1.6-1.6 2.6-3.7 2.6-1.9 0-3.3-.8-3.9-2.2',
          w: 1.6) +
      rect(5, 16, 10, 1, s: null, f: ink)),
  'strikeout': i20(bitmap([
        '.111.',
        '....1',
        '.1111',
        '1...1',
        '1...1',
        '1..11',
        '.11.1',
      ], 3, 7, ink) +
      bitmap([
        '1....',
        '1....',
        '1....',
        '1.11.',
        '11..1',
        '1...1',
        '1...1',
        '1...1',
        '11..1',
        '1.11.',
      ], 11, 4, ink) +
      rect(2, 10, 16, 1, s: null, f: ink)),
  'superscript': i20(p('M3.5 7.5l7 9m0-9-7 9', w: 1.5) +
      p('M12.5 4.5c0-1.1.9-2 2-2s2 .9 2 2c0 1.8-4 2.6-4 4h4', s: blue, w: 1.2)),
  'subscript': i20(p('M3.5 3.5l7 9m0-9-7 9', w: 1.5) +
      p('M12.5 13.5c0-1.1.9-2 2-2s2 .9 2 2c0 1.8-4 2.6-4 4h4', s: blue, w: 1.2)),
  'align-left': i20(hl(4.5, 3, 17) + hl(8.5, 3, 12) + hl(12.5, 3, 17) +
      hl(16.5, 3, 12)),
  'align-center': i20(hl(4.5, 3, 17) + hl(8.5, 5.5, 14.5) +
      hl(12.5, 3, 17) + hl(16.5, 5.5, 14.5)),
  'align-right': i20(hl(4.5, 3, 17) + hl(8.5, 8, 17) + hl(12.5, 3, 17) +
      hl(16.5, 8, 17)),
  'align-just': i20(hl(4.5, 3, 17) + hl(8.5, 3, 17) + hl(12.5, 3, 17) +
      hl(16.5, 3, 17)),
  'incfont': i20(glyphA(2.5, 4, 12.5, 16) + p('M13.5 7.5l2-2.5 2 2.5')),
  'decfont': i20(glyphA(2.5, 4, 12.5, 16) + p('M13.5 5l2 2.5 2-2.5')),
  'change-case': i20(glyphA(2, 4, 10.5, 16) +
      p('M12.6 9.7c.4-.7 1.1-1.2 2-1.2 1.3 0 2 .8 2 2V16', w: 1.3) +
      '<ellipse cx="14.4" cy="13.7" rx="2.2" ry="2" stroke="$ink" fill="none" stroke-width="1.3"/>'),
  'clearstyle': i20(glyphA(2.5, 3, 11.5, 14.5) +
      p('M10.5 15.5 14.5 11.5 18 15 14 19H12z', s: red, f: white) +
      p('M10.5 15.5 12.5 13.5 16 17 14 19H12z', s: red, f: redFill)),
  'fontcolor': i20(glyphA(4.5, 2.5, 15.5, 13) + rect(3, 15, 14, 3, s: null, f: red)),
  'highlight': i20(p('M6.5 11.5 13 5 16 8 9.5 14.5z', s: ink, f: white) +
      p('M13 5l1.5-1.5 3 3L16 8', s: ink, f: gray) +
      p('M6.5 11.5 9.5 14.5 7.5 14.5 6.5 13.5z', s: yellowDark, f: yellow) +
      rect(3, 16, 14, 3, s: null, f: yellow)),
  'linespace': i20(hl(4.5, 9, 17.5) + hl(8.5, 9, 17.5) + hl(12.5, 9, 17.5) +
      hl(16.5, 9, 17.5) +
      p('M4.5 3.5v13M2.5 5.5l2-2 2 2M2.5 14.5l2 2 2-2', s: blue)),
  'paracolor': i20(
      p('M3.5 8.5 9 3l5.5 5.5L9 14z', s: ink, f: white) +
          fl('M4.2 8.5h9.6L9 13.3z', blueFill) +
          p('M3.5 8.5 9 3l5.5 5.5L9 14z', s: ink) +
          p('M16.5 9.5s-1.5 1.9-1.5 2.9a1.5 1.5 0 0 0 3 0c0-1-1.5-2.9-1.5-2.9z',
              s: null, f: blue) +
          rect(3, 16, 14, 3, s: null, f: yellow)),
  'setmarkers': i20(circle(4.5, 5.5, 1.5, s: null, f: blue) +
      circle(4.5, 10.5, 1.5, s: null, f: blue) +
      circle(4.5, 15.5, 1.5, s: null, f: blue) +
      hl(5.5, 8, 17.5) + hl(10.5, 8, 17.5) + hl(15.5, 8, 17.5)),
  'numbering': i20(px('1', 2, 3, blue) + px('2', 2, 8, blue) +
      px('3', 2, 13, blue) +
      hl(5.5, 7.5, 17.5) + hl(10.5, 7.5, 17.5) + hl(15.5, 7.5, 17.5)),
  'multilevels': i20(px('1', 2, 3, blue) +
      hl(5.5, 7, 17.5) +
      circle(7, 10.5, 1.5, s: null, f: blue) +
      hl(10.5, 10, 17.5) +
      rect(9, 14, 3, 3, s: null, f: blue) +
      hl(15.5, 13.5, 17.5)),
  'decoffset': i20(hl(4.5, 3, 17) + hl(8.5, 9.5, 17) + hl(12.5, 9.5, 17) +
      hl(16.5, 3, 17) +
      p('M7.5 10.5h-4.5m2-2-2 2 2 2', s: blue)),
  'incoffset': i20(hl(4.5, 3, 17) + hl(8.5, 9.5, 17) + hl(12.5, 9.5, 17) +
      hl(16.5, 3, 17) +
      p('M3 10.5h4.5m-2-2 2 2-2 2', s: blue)),

  // ------------------------------------------------------------ Inserir --
  'inserttable': i20(_table()),
  'menu-table': i20(_table()),
  'insertimage': i20(picture(2.5, 3.5, 17.5, 16.5)),
  'insertshape': i20(circle(12.5, 7.5, 5, s: blue, f: blueFill) +
      rect(3.5, 8.5, 8, 8, s: ink, f: white, rx: .5)),
  'text': i20(rect(2.5, 3.5, 15, 13, s: ink, f: white, rx: 1) +
      glyphA(4.5, 6, 10.5, 14, c: blue, w: 1.3) +
      hl(7.5, 12, 15.5, c: ink2) +
      hl(10.5, 12, 15.5, c: ink2) +
      hl(13.5, 12, 15.5, c: ink2)),
  'pagebreak': i20(p('M4.5 2.5v5h11v-5', s: ink, f: white) +
      p('M4.5 17.5v-6h11v6', s: ink, f: white) +
      hl(9.5, 2, 18, c: blue, dash: '2 1')),
  'menu-header': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      rect(6, 4, 8, 3, s: null, f: blue) +
      hl(9.5, 6.5, 13.5, c: ink2) +
      hl(11.5, 6.5, 13.5, c: ink2) +
      hl(13.5, 6.5, 11.5, c: ink2)),
  'editheader': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      rect(6, 4, 8, 3, s: null, f: blue) +
      hl(9.5, 6.5, 13.5, c: ink2) +
      hl(11.5, 6.5, 13.5, c: ink2) +
      rect(6, 13, 8, 3, s: null, f: blueMid)),
  'pagenum': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      p('M8.5 7.5l-1 6m4-6-1 6M6.8 9.5h5.4M6.4 11.5h5.4', s: blue)),
  'pagenum-top-center': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      rect(8, 4, 4, 2, s: null, f: blue) +
      hl(8.5, 6.5, 13.5, c: ink2) +
      hl(10.5, 6.5, 13.5, c: ink2) +
      hl(12.5, 6.5, 13.5, c: ink2) +
      hl(14.5, 6.5, 11.5, c: ink2)),
  'pagenum-bottom-center': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      hl(5.5, 6.5, 13.5, c: ink2) +
      hl(7.5, 6.5, 13.5, c: ink2) +
      hl(9.5, 6.5, 13.5, c: ink2) +
      hl(11.5, 6.5, 11.5, c: ink2) +
      rect(8, 14, 4, 2, s: null, f: blue)),
  'pagenum-bottom-right': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      hl(5.5, 6.5, 13.5, c: ink2) +
      hl(7.5, 6.5, 13.5, c: ink2) +
      hl(9.5, 6.5, 13.5, c: ink2) +
      hl(11.5, 6.5, 11.5, c: ink2) +
      rect(11, 14, 3, 2, s: null, f: blue)),
  'hyperlink': i20(p('M8.5 6.5h-2a4 4 0 0 0 0 8h2') +
      p('M11.5 6.5h2a4 4 0 0 1 0 8h-2') +
      hl(10.5, 6.5, 13.5, c: blue)),
  'symbol': i20(p(
      'M3.5 16.5h4v-1.6C5.6 13.9 4.5 12 4.5 9.8a5.5 5.5 0 0 1 11 0c0 2.2-1.1 4.1-3 5.1v1.6h4',
      w: 1.3)),
  'equation': i20(p('M3.5 6.5c.6-1 1.4-1.5 2.5-1.5h10.5', w: 1.5) +
      p('M8 5v5.5c0 3-1 5-2.5 6', w: 1.5) +
      p('M13 5v9.5c0 1.3.6 2 1.7 2 .7 0 1.3-.3 1.8-.9', w: 1.5)),
  'comment': i20(p(
          'M2.5 4.5a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1H9l-4 3.5v-3.5H3.5a1 1 0 0 1-1-1z',
          s: ink,
          f: white) +
      p('M9.5 5.5v6M6.5 8.5h6', s: blue)),
  'blankpage': i20(page(4.5, 2.5, 15.5, 17.5, fold: 4)),
  'bookmark': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      fl('M10 2v7l1.75-1.75L13.5 9V2z', blue) +
      hl(11.5, 6.5, 13.5, c: ink2) +
      hl(14.5, 6.5, 11.5, c: ink2)),
  'cross-reference': i20(page(3.5, 2.5, 12.5, 17.5) +
      hl(8.5, 5.5, 10.5, c: ink2) +
      hl(11.5, 5.5, 10.5, c: ink2) +
      hl(14.5, 5.5, 8.5, c: ink2) +
      p('M16.5 17.5v-8a2 2 0 0 0-2-2H12.5', s: blue) +
      p('M14.5 5.5l-2 2 2 2', s: blue)),
  'caption': i20(picture(3.5, 2.5, 16.5, 11.5) +
      hl(14.5, 3, 17, c: blue) +
      hl(16.5, 3, 12, c: ink2)),
  'contents': i20(hl(4.5, 3, 12) +
      rect(14, 4, 3, 1, s: null, f: blue) +
      hl(8.5, 5, 12) +
      rect(14, 8, 3, 1, s: null, f: blue) +
      hl(12.5, 5, 12) +
      rect(14, 12, 3, 1, s: null, f: blue) +
      hl(16.5, 3, 12) +
      rect(14, 16, 3, 1, s: null, f: blue)),
  'textart': i20(p(
      'M8.6 3h2.8l5.1 14h-2.9l-1.2-3.5H7.6L6.4 17H3.5zM8.4 11h3.2L10 6.4z',
      s: blue,
      f: blueFill,
      extra: ' fill-rule="evenodd"')),
  'dropcap': i20(fl(
          'M5.4 3.5h1.7l3.3 9H8.8L8.1 10.4H4.4L3.7 12.5H2.1zM4.9 9h2.7L6.25 5.1z',
          blue,
          extra: ' fill-rule="evenodd"') +
      hl(4.5, 12, 17.5) +
      hl(8.5, 12, 17.5) +
      hl(12.5, 12, 17.5) +
      hl(16.5, 2.5, 17.5)),
  'field': i20(p('M7.5 3.5h-1A1.5 1.5 0 0 0 5 5v3.5L3.5 10 5 11.5V15a1.5 1.5 0 0 0 1.5 1.5h1') +
      p('M12.5 3.5h1A1.5 1.5 0 0 1 15 5v3.5l1.5 1.5-1.5 1.5V15a1.5 1.5 0 0 1-1.5 1.5h-1') +
      rect(8, 9, 4, 2, s: null, f: blue)),
  'insertchart': i20(rect(3, 10, 3, 7, s: null, f: blueMid) +
      rect(8, 4, 3, 13, s: null, f: blue) +
      rect(13, 7, 3, 10, s: null, f: blueFill) +
      p('M13.5 7.5h2v9.5h-2z', s: blueMid) +
      hl(17.5, 2, 18)),

  // ---------------------------------------------------------- Layout --
  'pageorient': i20(page(3.5, 2.5, 11.5, 15.5, fold: 3) +
      sheet(7.5, 10.5, 17.5, 17.5, fill: blueFill, s: blue) +
      p('M14.5 8.5v-3a2 2 0 0 0-2-2h-.5m3.5 3-1.5 1.5-1.5-1.5', s: blue)),
  'pagemargins': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      vl(7.5, 3, 17, c: blue, dash: '1 1') +
      vl(12.5, 3, 17, c: blue, dash: '1 1') +
      hl(5.5, 5, 15, c: blue, dash: '1 1') +
      hl(14.5, 5, 15, c: blue, dash: '1 1')),
  'pagesize': i20(page(6.5, 5.5, 16.5, 17.5) +
      p('M3.5 5.5v12M2 7l1.5-1.5L5 7M2 16l1.5 1.5L5 16', s: blue) +
      p('M6.5 2.5h10M8 1l-1.5 1.5L8 4M15 1l1.5 1.5L15 4', s: blue)),
  'columns': i20(sheet(2.5, 2.5, 17.5, 17.5) +
      hl(5.5, 4.5, 9) + hl(8.5, 4.5, 9) + hl(11.5, 4.5, 9) + hl(14.5, 4.5, 7.5) +
      hl(5.5, 11, 15.5) + hl(8.5, 11, 15.5) + hl(11.5, 11, 15.5) +
      hl(14.5, 11, 14)),
  'columns-one': i20(_cols([
    [3, 17]
  ])),
  'columns-two': i20(_cols([
    [3, 9],
    [11, 17]
  ])),
  'columns-three': i20(_cols([
    [2, 6],
    [8, 12],
    [14, 18]
  ])),
  'columns-left': i20(_cols([
    [2, 6],
    [8, 18]
  ])),
  'columns-right': i20(_cols([
    [2, 12],
    [14, 18]
  ])),
  'hyphenation': i20(hl(4.5, 3, 17) +
      hl(8.5, 3, 13) +
      rect(14, 8, 3, 1, s: null, f: blue) +
      hl(12.5, 3, 17) +
      hl(16.5, 3, 11)),
  'line-numbering': i20(px('1', 2, 3, blue) + px('2', 2, 8, blue) +
      px('3', 2, 13, blue) +
      vl(6.5, 2, 18, c: dot) +
      hl(5.5, 8.5, 17.5) + hl(10.5, 8.5, 17.5) + hl(15.5, 8.5, 14.5)),

  // ------------------------------------------------------------ Design --
  'watermark': i20(page(4.5, 2.5, 15.5, 17.5) +
      g(glyphA(6.5, 6, 13.5, 15, c: blueSoft, w: 1.6), 'rotate(-20 10 10.5)')),
  'page-color': i20(page(4.5, 2.5, 15.5, 17.5, fill: blueFill)),
  'colorschemas': i20(rect(3, 3, 6, 6, s: null, f: blue, rx: 1) +
      rect(11, 3, 6, 6, s: null, f: red, rx: 1) +
      rect(3, 11, 6, 6, s: null, f: green, rx: 1) +
      rect(11, 11, 6, 6, s: null, f: yellow, rx: 1)),

  // ---------------------------------------------------------- Tabelas --
  'addcell': i20(_smallGrid() +
      circle(14.5, 14.5, 3.5, s: null, f: green) +
      p('M14.5 12.5v4m-2-2h4', s: white)),
  'delcell': i20(_smallGrid() +
      circle(14.5, 14.5, 3.5, s: null, f: red) +
      p('M13 13l3 3m0-3-3 3', s: white)),
  'merge-cells': i20(rect(2.5, 4.5, 14, 12, s: ink, f: white, rx: 1) +
      vl(9.5, 5, 16, c: dot, dash: '1 1') +
      p('M4.5 10.5h3.5m-1.5-1.5 1.5 1.5-1.5 1.5', s: blue) +
      p('M14.5 10.5H11m1.5-1.5-1.5 1.5 1.5 1.5', s: blue)),
  'rows-and-columns': i20(rect(2.5, 2.5, 15, 15, s: ink, f: white, rx: 1) +
      rect(3, 8, 14, 4, s: null, f: blueFill) +
      hl(7.5, 3, 17) + hl(12.5, 3, 17) + vl(7.5, 3, 17) + vl(12.5, 3, 17) +
      rect(2.5, 2.5, 15, 15, s: ink, rx: 1)),
  'distribute-rows': i20(rect(2.5, 2.5, 10, 15, s: ink, f: white, rx: 1) +
      hl(7.5, 3, 12) + hl(12.5, 3, 12) +
      p('M15.5 3v14M14 4.5 15.5 3 17 4.5M14 15.5 15.5 17 17 15.5', s: blue)),
  'distribute-columns': i20(rect(2.5, 2.5, 15, 10, s: ink, f: white, rx: 1) +
      vl(7.5, 3, 12) + vl(12.5, 3, 12) +
      p('M3 15.5h14M4.5 14 3 15.5 4.5 17M15.5 14 17 15.5 15.5 17', s: blue)),
  'table-to-text': i20(rect(2.5, 2.5, 8, 8, s: ink, f: white) +
      hl(6.5, 3, 10) + vl(6.5, 3, 10) +
      p('M14.5 3.5v6m-2-2 2 2 2-2', s: blue) +
      hl(13.5, 2.5, 17.5) + hl(16.5, 2.5, 12)),
  'table-align-left': i20(_tableAlign(2.5)),
  'table-align-center': i20(_tableAlign(6.5)),
  'table-align-right': i20(_tableAlign(9.5)),
  'align-top': i20(_cellAlign(4.5)),
  'align-middle': i20(_cellAlign(8.5)),
  'align-bottom': i20(_cellAlign(12.5)),

  // ---------------------------------------------------------- Bordas --
  'border-all': i20(_borderGrid({'top', 'bottom', 'left', 'right', 'h', 'v'})),
  'border-no': i20(_borderGrid({})),
  'border-out': i20(_borderGrid({'top', 'bottom', 'left', 'right'})),
  'border-inside': i20(_borderGrid({'h', 'v'})),
  'border-top': i20(_borderGrid({'top'})),
  'border-bottom': i20(_borderGrid({'bottom'})),
  'border-left': i20(_borderGrid({'left'})),
  'border-right': i20(_borderGrid({'right'})),
  'border-insidehor': i20(_borderGrid({'h'})),
  'border-insidevert': i20(_borderGrid({'v'})),
  'border-style': i20(hl(4.5, 3, 17) +
      rect(3, 8, 14, 2, s: null, f: ink) +
      hl(13.5, 3, 17, dash: '2 1') +
      hl(16.5, 3, 17, c: blue, dash: '1 1')),

  // ---------------------------------------------- Disposição do texto --
  'wrap-inline': i20(hl(3.5, 2, 18, c: ink2) +
      _wrapImage() +
      hl(13.5, 2, 6, c: ink2) +
      hl(13.5, 15, 18, c: ink2) +
      hl(16.5, 2, 18, c: ink2)),
  'wrap-square': i20(_wrapSquare()),
  'img-wrap': i20(_wrapSquare()),
  'wrap-tight': i20(circle(10.5, 9.5, 3.5, s: blue, f: blueFill) +
      _rows([
        [3.5, 2, 18],
        [6.5, 2, 8],
        [6.5, 13, 18],
        [9.5, 2, 5.5],
        [9.5, 15.5, 18],
        [12.5, 2, 8],
        [12.5, 13, 18],
        [15.5, 2, 18],
      ])),
  'wrap-through': i20(p('M10.5 5.5l4.5 8h-9z', s: blue, f: blueFill) +
      _rows([
        [3.5, 2, 18],
        [6.5, 2, 8.5],
        [6.5, 12.5, 18],
        [9.5, 2, 7],
        [9.5, 14, 18],
        [12.5, 2, 5],
        [12.5, 16, 18],
        [15.5, 2, 18],
      ])),
  'wrap-topbottom': i20(hl(3.5, 2, 18, c: ink2) +
      _wrapImage() +
      hl(16.5, 2, 18, c: ink2)),
  'wrap-behind': i20(_wrapImage(opaque: false) +
      _rows([
        [3.5, 2, 18],
        [6.5, 2, 18],
        [9.5, 2, 18],
        [12.5, 2, 18],
        [15.5, 2, 18],
      ])),
  'wrap-infront': i20(_rows([
        [3.5, 2, 18],
        [6.5, 2, 18],
        [9.5, 2, 18],
        [12.5, 2, 18],
        [15.5, 2, 18],
      ]) +
      _wrapImage()),

  // -------------------------------------------------------- Organizar --
  'arrange-front': i20(rect(2.5, 2.5, 7, 7, s: ink, f: white) +
      rect(10.5, 10.5, 7, 7, s: ink, f: white) +
      rect(6.5, 6.5, 7, 7, s: blue, f: blueFill)),
  'arrange-back': i20(rect(6.5, 6.5, 7, 7, s: blue, f: blueFill) +
      rect(2.5, 2.5, 7, 7, s: ink, f: white) +
      rect(10.5, 10.5, 7, 7, s: ink, f: white)),
  'arrange-forward': i20(rect(2.5, 2.5, 9, 9, s: ink, f: white) +
      rect(8.5, 8.5, 9, 9, s: blue, f: blueFill)),
  'arrange-backward': i20(rect(8.5, 8.5, 9, 9, s: blue, f: blueFill) +
      rect(2.5, 2.5, 9, 9, s: ink, f: white)),
  'flip-hor': i20(_flip()),
  'flip-vert': i20(g(_flip(), 'rotate(90 10.5 10.5)')),
  'advanced-ratio': i20(p('M7.5 9.5V7a2.5 2.5 0 0 1 5 0v2.5') +
      rect(4.5, 9.5, 11, 7, s: ink, f: white, rx: 1) +
      rect(9, 12, 2, 3, s: null, f: blue)),

  // ---------------------------------------------- Arquivo e navegação --
  'save': i20(p(
          'M3.5 4.5a1 1 0 0 1 1-1h9.6l2.4 2.4v9.6a1 1 0 0 1-1 1h-11a1 1 0 0 1-1-1z',
          s: ink,
          f: white) +
      p('M6.5 3.5v3a1 1 0 0 0 1 1h4a1 1 0 0 0 1-1v-3') +
      p('M5.5 16.5v-4a1 1 0 0 1 1-1h7a1 1 0 0 1 1 1v4', s: blue, f: blueFill)),
  'print': i20(rect(6.5, 2.5, 7, 5, s: ink, f: white) +
      rect(2.5, 7.5, 15, 7, s: ink, f: white, rx: 1) +
      rect(6.5, 11.5, 7, 6, s: ink, f: white) +
      hl(13.5, 8, 12, c: ink2) + hl(15.5, 8, 11, c: ink2) +
      rect(14, 9, 2, 1, s: null, f: green)),
  'download': i20(p('M9.5 3v9.5M6 9l3.5 3.5L13 9', s: blue) +
      p('M3.5 13.5v2a1 1 0 0 0 1 1h10a1 1 0 0 0 1-1v-2')),
  'print-preview': i20(page(3.5, 2.5, 13.5, 16.5) +
      hl(7.5, 5.5, 11.5, c: ink2) + hl(9.5, 5.5, 9.5, c: ink2) +
      circle(12.5, 12.5, 3, s: blue, f: white) +
      p('M14.7 14.7 17.5 17.5', w: 1.5)),
  'search': i20(circle(8.5, 8.5, 5) + p('M12.2 12.2 17 17', w: 1.5)),
  'replace': i20(px('AB', 2, 2, ink) +
      p('M10.5 4.5h3a2 2 0 0 1 2 2v3.5', s: blue) +
      p('M13.5 8l2 2 2-2', s: blue) +
      px('AC', 11, 13, ink) +
      p('M9.5 15.5h-3a2 2 0 0 1-2-2V10', s: blue) +
      p('M2.5 12l2-2 2 2', s: blue)),
  'word-count': i20(px('ABC', 4, 4, ink) + px('123', 4, 11, blue)),
  'paragraph-marks': i20(fl('M9.5 3.5H8a3.5 3.5 0 0 0 0 7h1.5z', ink) +
      p('M9.5 3.5v13M12.5 3.5v13M9.5 3.5h5', extra: ' stroke-linecap="butt"')),
  'select-tool': i20(p('M5.5 2.5v13l3.3-3.2 2.4 5.2 2-.9-2.4-5.1h4.7z',
      s: ink, f: white)),
  'hand-tool': i20(p(
      'M6.5 10.5V5a1 1 0 0 1 2 0v4.5-6a1 1 0 0 1 2 0v6-5a1 1 0 0 1 2 0v5.5-3.5a1 1 0 0 1 2 0v6c0 3-2 5-5 5h-.5c-1.6 0-2.6-.6-3.5-1.8L3.4 12a1 1 0 0 1 1.6-1.2l1.5 1.7z',
      s: ink,
      f: white)),
  'close': i20(p('M5.5 5.5l9 9m0-9-9 9')),
  'select-all': i20(rect(2.5, 3.5, 15, 13, s: blue, dash: '2 1') +
      hl(7.5, 5, 15) + hl(10.5, 5, 15) + hl(13.5, 5, 11)),
};

/// Família estendida: recursos do Word que o editor avançado ainda não tem,
/// desenhados desde já no mesmo estilo para quando chegarem.
final Map<String, Icon> extended = {
  // ----------------------------------------------------------- Arquivo --
  'new': i20(page(4.5, 2.5, 15.5, 17.5, fold: 4) + badgePlus(14.5, 14.5)),
  'open': i20(folder(open: true)),
  'save-as': i20(p(
          'M3.5 4.5a1 1 0 0 1 1-1h9.6l2.4 2.4v3.6',
          s: ink) +
      p('M3.5 4.5v11a1 1 0 0 0 1 1h3.5', s: ink) +
      p('M6.5 3.5v3a1 1 0 0 0 1 1h4a1 1 0 0 0 1-1v-3') +
      p('M5.5 16.5v-4a1 1 0 0 1 1-1h3', s: blue) +
      pencil(dx: 0, dy: 0)),
  'share': i20(person(7.5, 4) + p('M13.5 9.5h4m-1.5-1.5 1.5 1.5-1.5 1.5', s: blue)),
  'export-pdf': i20(page(4.5, 2.5, 15.5, 17.5) +
      rect(2, 10, 13, 7, s: null, f: red, rx: 1) +
      px('PDF', 3, 11, white)),
  'options': i20(gear(10, 10)),
  'info': i20(circle(10, 10, 7, s: blue, f: white) +
      rect(9, 9, 2, 5, s: null, f: blue) +
      rect(9, 6, 2, 2, s: null, f: blue)),
  'version-history': i20(circle(10.5, 10.5, 6.5, s: ink, f: white) +
      p('M10.5 6.5v4h3', s: blue) +
      p('M2.5 5.5l1.6 2.6 2.6-1.6', s: ink)),
  'close-doc': i20(page(3.5, 2.5, 14.5, 17.5) + badgeX(14.5, 14.5)),
  'help': i20(circle(10, 10, 7, s: blue, f: white) +
      p('M7.8 8a2.3 2.3 0 0 1 4.5.6c0 1.6-2.3 1.9-2.3 3.4', s: blue, w: 1.5) +
      rect(9, 13, 2, 2, s: null, f: blue)),
  'account': i20(circle(10, 10, 7.5, s: ink, f: white) +
      circle(10, 8, 2.5, s: blue, f: blueFill) +
      p('M5.2 15.3c1-1.8 2.7-2.8 4.8-2.8s3.8 1 4.8 2.8', s: blue)),

  // ------------------------------------------------- Início (complementos) --
  'sort': i20(px('A', 3, 3, ink) + px('Z', 3, 12, ink) +
      p('M13.5 3v14m-3-3 3 3 3-3', s: blue)),
  'styles': i20(rect(2.5, 3.5, 15, 13, s: ink, f: white, rx: 1) +
      glyphA(4.5, 6, 10.5, 14, c: ink, w: 1.3) +
      fl('M14.5 6.5h-1.2a1.8 1.8 0 0 0 0 3.6h1.2z', blue) +
      p('M14.5 6.5v7M16 6.5v7M13 6.5h3.5', s: blue, extra: ' stroke-linecap="butt"')),
  'text-effects': i20(glyphA(3.5, 3, 16.5, 17, c: blueGlow, w: 4) +
      glyphA(3.5, 3, 16.5, 17, c: blue, w: 1.6)),
  'font': i20(glyphA(2.5, 4, 12.5, 16) +
      hl(5.5, 14, 17.5, c: blue) + hl(8.5, 14, 17.5, c: blue) +
      hl(11.5, 14, 17.5, c: blue) + hl(14.5, 14, 17.5, c: blue)),
  'dictate': i20(rect(7, 2, 5, 10, s: null, f: blue, rx: 2.5) +
      p('M5 9.5a4.5 4.5 0 0 0 9 0') +
      vl(9.5, 14, 17.5) +
      hl(17.5, 6.5, 12.5)),
  'editor': i20(pencil(dx: -2, dy: -4) +
      p('M2.5 17.5l1.5-1.5 1.5 1.5 1.5-1.5 1.5 1.5 1.5-1.5 1.5 1.5 1.5-1.5 1.5 1.5 1.5-1.5', s: red)),
  'select': i20(rect(2.5, 2.5, 10, 10, s: blue, dash: '2 1') +
      p('M9.5 8.5v9l2.3-2.2 1.7 3.6 1.4-.7-1.7-3.5h3.3z', s: ink, f: white)),
  'find-next': i20(circle(8, 8, 4.5) + p('M11.3 11.3 14 14', w: 1.5) +
      p('M13 17.5h4.5m-1.5-1.5 1.5 1.5-1.5 1.5', s: blue)),
  'go-to': i20(page(3.5, 2.5, 12.5, 17.5) +
      p('M8.5 10.5h9m-3-3 3 3-3 3', s: blue)),
  'ltr': i20(_pilcrow() + p('M3 15.5h13m-2-2 2 2-2 2', s: blue)),
  'rtl': i20(_pilcrow() + p('M17 15.5H4m2-2-2 2 2 2', s: blue)),
  'shading': i20(rect(2.5, 2.5, 15, 15, s: ink, f: blueFill) +
      hl(6.5, 5, 15) + hl(9.5, 5, 15) + hl(12.5, 5, 11)),
  'subscript-ab': i20(px('AB', 3, 6, ink) + px('2', 12, 11, blue)),

  // ---------------------------------------------- Inserir (complementos) --
  'cover-page': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      rect(5, 3, 10, 7, s: null, f: blue) +
      hl(6.5, 6.5, 13.5, c: white) +
      hl(12.5, 6.5, 13.5, c: ink2) +
      hl(14.5, 6.5, 11.5, c: ink2)),
  'online-video': i20(rect(2.5, 4.5, 15, 11, s: ink, f: white, rx: 1.5) +
      p('M8.5 7.5v5l4.5-2.5z', s: null, f: blue)),
  'insert-icons': i20(star(7, 7.5, 5, 2.2) + p(
      'M13.5 17.5s-4-2.5-4-5.2a2 2 0 0 1 4-.8 2 2 0 0 1 4 .8c0 2.7-4 5.2-4 5.2z',
      s: null,
      f: red)),
  'smartart': i20(rect(7, 2, 6, 4, s: null, f: green) +
      rect(2, 13, 6, 4, s: null, f: greenMid) +
      rect(12, 13, 6, 4, s: null, f: greenMid) +
      p('M10 6v3.5M5 13V9.5h10V13', s: ink2)),
  'screenshot': i20(rect(2.5, 4.5, 15, 11, s: blue, dash: '2 1') +
      p('M6.5 12.5l2.5-3 2 2 1.5-1.5 2 2.5', s: ink) +
      circle(13.5, 7.5, 1, s: null, f: yellow)),
  '3d-models': i20(fl('M10 2.5l6.5 3.75L10 10 3.5 6.25z', blueFill) +
      fl('M3.5 6.25 10 10v7.5l-6.5-3.75z', blueMid) +
      fl('M16.5 6.25 10 10v7.5l6.5-3.75z', blue) +
      p('M10 2.5l6.5 3.75v7.5L10 17.5l-6.5-3.75v-7.5zM3.5 6.25 10 10l6.5-3.75M10 10v7.5',
          s: ink)),
  'online-pictures': i20(picture(2.5, 2.5, 14.5, 12.5) + globe(14, 14, 3.5)),
  'header': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      rect(6, 4, 8, 3, s: null, f: blue) +
      hl(9.5, 6.5, 13.5, c: ink2) +
      hl(11.5, 6.5, 13.5, c: ink2) +
      hl(13.5, 6.5, 11.5, c: ink2)),
  'footer': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      hl(5.5, 6.5, 13.5, c: ink2) +
      hl(7.5, 6.5, 13.5, c: ink2) +
      hl(9.5, 6.5, 11.5, c: ink2) +
      rect(6, 13, 8, 3, s: null, f: blue)),
  'signature-line': i20(p('M3.5 10.5l2 2m0-2-2 2', s: ink) +
      p('M7 12.5c1-3 2-5.5 3-5.5s0 5.5 1 5.5 1.3-3 2.3-3 .5 3 1.5 3 1-1 2-1',
          s: blue) +
      hl(15.5, 2.5, 17.5)),
  'date-time': i20(rect(2.5, 3.5, 15, 13, s: ink, f: white, rx: 1) +
      rect(3, 4, 14, 3, s: null, f: blue) +
      p('M6.5 2v3M13.5 2v3') +
      rect(5, 9, 2, 2, s: null, f: ink2) +
      rect(9, 9, 2, 2, s: null, f: ink2) +
      rect(13, 9, 2, 2, s: null, f: ink2) +
      rect(5, 13, 2, 2, s: null, f: ink2) +
      rect(9, 13, 2, 2, s: null, f: red)),
  'object': i20(sheet(3.5, 2.5, 16.5, 17.5) +
      rect(5.5, 5.5, 9, 6, s: blue, f: blueFill) +
      hl(14.5, 5.5, 14.5, c: ink2)),
  'quick-parts': i20(page(4.5, 2.5, 15.5, 17.5) +
      rect(6.5, 7.5, 7, 3, s: blue, f: blueFill) +
      rect(6.5, 12.5, 4, 3, s: orange, f: orangeFill)),
  'emoji': i20(circle(10, 10, 7, s: yellowDark, f: yellow) +
      rect(7, 7, 2, 2, s: null, f: ink) +
      rect(11, 7, 2, 2, s: null, f: ink) +
      p('M6.8 11.5c.7 1.5 1.8 2.3 3.2 2.3s2.5-.8 3.2-2.3', s: ink)),
  'chart-pie': i20(circle(10, 10, 7, s: null, f: blueFill) +
      p('M10 10V3a7 7 0 0 1 6.65 9.2z', s: null, f: blue) +
      p('M10 10l6.65 2.2A7 7 0 0 1 10 17z', s: null, f: orange)),
  'chart-line': i20(p('M2.5 2.5v15h15') +
      p('M5 13.5l3.5-4 3 2.5 5-6', s: blue, w: 1.5)),
  'wordart': i20(p(
      'M8.6 3h2.8l5.1 14h-2.9l-1.2-3.5H7.6L6.4 17H3.5zM8.4 11h3.2L10 6.4z',
      s: blue,
      f: blueFill,
      extra: ' fill-rule="evenodd"')),
  'link-remove': i20(p('M8.5 6.5h-2a4 4 0 0 0 0 8h2') +
      p('M11.5 6.5h2a4 4 0 0 1 2.3 7.3') +
      p('M3 3l14 14', s: red)),

  // ----------------------------------------------------------- Desenhar --
  'pen-draw': i20(pencil(dx: -4, dy: -4, body: blueFill) +
      p('M3 17.5c2-1.5 4-1.5 6 0s4 1.5 6 0', s: blue)),
  'eraser': i20(p('M2.5 12.5 10 5l6 6-6.5 6.5H7.5z', s: ink, f: white) +
      p('M2.5 12.5 6 9l6 6-2.5 2.5H7.5z', s: red, f: redFill) +
      hl(17.5, 10, 17.5)),
  'lasso': i20(p('M10 3c4.4 0 7.5 1.8 7.5 4.5S14.4 12 10 12 2.5 10.2 2.5 7.5 5.6 3 10 3z',
          s: blue, dash: '2 1') +
      p('M6 11.5c-1 1.5-1 3 .5 3.5s2.5 1 1.5 3', s: ink)),
  'ink-to-shape': i20(p('M3 14c1-6 4-9 7-9s5 3 5.5 6', s: blue) +
      rect(10.5, 10.5, 7, 7, s: ink, f: white)),

  // ------------------------------------------------ Layout (complementos) --
  'breaks': i20(hl(3.5, 3, 17) + hl(6.5, 3, 12) +
      p('M16.5 5.5v4h-8m2-2-2 2 2 2', s: blue) +
      hl(12.5, 3, 17) + hl(15.5, 3, 13)),
  'spacing-before': i20(hl(2.5, 2, 18, c: blue) +
      p('M9.5 4v4.5M7.5 6.5l2 2 2-2', s: blue) +
      hl(10.5, 3, 17) + hl(13.5, 3, 17) + hl(16.5, 3, 13)),
  'spacing-after': i20(hl(3.5, 3, 17) + hl(6.5, 3, 17) + hl(9.5, 3, 13) +
      p('M9.5 16v-4.5M7.5 13.5l2-2 2 2', s: blue) +
      hl(17.5, 2, 18, c: blue)),
  'indent-left': i20(p('M2.5 2.5v15', s: dot) +
      p('M4.5 10.5h4m-2-2 2 2-2 2', s: blue) +
      hl(4.5, 10, 17) + hl(8.5, 10, 17) + hl(12.5, 10, 17) + hl(16.5, 10, 15)),
  'indent-right': i20(p('M17.5 2.5v15', s: dot) +
      p('M15.5 10.5h-4m2-2-2 2 2 2', s: blue) +
      hl(4.5, 3, 10) + hl(8.5, 3, 10) + hl(12.5, 3, 10) + hl(16.5, 3, 8)),
  'position': i20(sheet(2.5, 2.5, 17.5, 17.5) +
      rect(7.5, 7.5, 5, 5, s: blue, f: blueFill) +
      hl(5.5, 4.5, 15.5, c: ink2) + hl(14.5, 4.5, 15.5, c: ink2) +
      hl(8.5, 4.5, 6, c: ink2) + hl(8.5, 14, 15.5, c: ink2) +
      hl(11.5, 4.5, 6, c: ink2) + hl(11.5, 14, 15.5, c: ink2)),
  'align-objects': i20(vl(3.5, 2, 18) +
      rect(5, 4, 9, 3, s: null, f: blue) +
      rect(5, 9, 12, 3, s: null, f: blueMid) +
      rect(5, 13, 6, 3, s: null, f: blueFill)),
  'group': i20(rect(2.5, 2.5, 15, 15, s: blue, dash: '2 1') +
      rect(4.5, 4.5, 6, 6, s: ink, f: white) +
      circle(12.5, 12.5, 3, s: ink, f: blueFill)),
  'ungroup': i20(rect(2.5, 2.5, 7, 7, s: blue, dash: '2 1') +
      rect(10.5, 10.5, 7, 7, s: blue, dash: '2 1') +
      rect(4.5, 4.5, 3, 3, s: ink, f: white) +
      circle(14, 14, 1.8, s: ink, f: blueFill)),
  'rotate': i20(p('M9 9.5l-5 7h10z', s: ink, f: blueFill) +
      p('M8.5 4.5a6 6 0 0 1 8.2 5', s: blue) +
      p('M14.5 8.5l2.2 1.3 1.3-2.2', s: blue)),
  'rotate-left': i20(rect(6.5, 8.5, 9, 9, s: ink, f: white) +
      p('M11.5 4.5H7a3 3 0 0 0-3 3v2', s: blue) +
      p('M2 7.5l2 2 2-2', s: blue)),
  'rotate-right': i20(rect(4.5, 8.5, 9, 9, s: ink, f: white) +
      p('M8.5 4.5H13a3 3 0 0 1 3 3v2', s: blue) +
      p('M14 7.5l2 2 2-2', s: blue)),
  'selection-pane': i20(rect(2.5, 2.5, 15, 15, s: ink, f: white, rx: 1) +
      vl(10.5, 3, 17) +
      rect(4, 6, 5, 5, s: null, f: blueFill) +
      hl(5.5, 12, 16) + hl(8.5, 12, 16) + hl(11.5, 12, 16) +
      rect(11, 13, 6, 3, s: null, f: blueFill)),
  'text-direction': i20(vl(5.5, 3, 17) + vl(8.5, 3, 17) + vl(11.5, 3, 13) +
      p('M15.5 3v14m-2-2 2 2 2-2', s: blue)),
  'watermark-text': i20(page(4.5, 2.5, 15.5, 17.5) +
      p('M6.5 14.5l7-8', s: blueSoft, w: 2)),

  // -------------------------------------------------------- Referências --
  'footnote': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      hl(5.5, 6.5, 11, c: ink2) +
      px('1', 11, 4, blue) +
      hl(8.5, 6.5, 13.5, c: ink2) +
      hl(12.5, 6.5, 10, c: ink) +
      px('1', 6, 13, blue) +
      hl(15.5, 10, 13.5, c: ink2)),
  'endnote': i20(page(3.5, 2.5, 11.5, 13.5) +
      sheet(8.5, 7.5, 16.5, 17.5) +
      hl(12.5, 10, 13, c: ink) +
      px('1', 10, 13, blue)),
  'next-footnote': i20(px('AB', 3, 6, ink) + px('1', 11, 3, blue) +
      p('M14.5 9.5v7m-2-2 2 2 2-2', s: blue)),
  'citation': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      fl('M6 6h3v3c0 2-1 3.3-3 3.7v-1.4c1-.4 1.4-1.1 1.5-2.3H6z', blue) +
      fl('M10.5 6h3v3c0 2-1 3.3-3 3.7v-1.4c1-.4 1.4-1.1 1.5-2.3h-1.5z', blue) +
      hl(15.5, 6.5, 13.5, c: ink2)),
  'bibliography': i20(rect(2.5, 3.5, 3, 14, s: ink, f: blue) +
      rect(6.5, 2.5, 3, 15, s: ink, f: orange) +
      p('M11.2 4.3l2.9-.8 3.4 13.3-2.9.8z', s: ink, f: green) +
      hl(17.5, 1.5, 18.5)),
  'manage-sources': i20(rect(2.5, 3.5, 3, 14, s: ink, f: blue) +
      rect(6.5, 2.5, 3, 15, s: ink, f: orange) +
      gear(14.5, 13.5, ro: 4, ri: 3, teeth: 6, hole: 1.2)),
  'insert-index': i20(px('A', 3, 3, blue) + hl(5.5, 8, 17) +
      hl(9.5, 5, 13) + rect(15, 9, 2, 1, s: null, f: blue) +
      px('B', 3, 12, blue) + hl(14.5, 8, 17)),
  'mark-entry': i20(page(3.5, 2.5, 13.5, 17.5) +
      hl(7.5, 5.5, 11.5, c: ink2) + hl(10.5, 5.5, 11.5, c: ink2) +
      p('M12.5 9.5h5v6l-2.5-2-2.5 2z', s: null, f: blue)),
  'table-of-figures': i20(picture(2.5, 2.5, 9.5, 8.5, sun: false) +
      hl(5.5, 11, 17) +
      hl(12.5, 3, 13, dash: '1 1') + rect(15, 12, 2, 1, s: null, f: blue) +
      hl(16.5, 3, 13, dash: '1 1') + rect(15, 16, 2, 1, s: null, f: blue)),
  'update-table': i20(refresh()),
  'add-text': i20(hl(4.5, 3, 17) + hl(8.5, 3, 12) + hl(12.5, 3, 9) +
      badgePlus(14.5, 14.5, c: blue)),
  'researcher': i20(bookOpen() + circle(13, 12.5, 3, s: blue, f: white) +
      p('M15.2 14.7 17.5 17', s: blue, w: 1.5)),

  // --------------------------------------------------- Correspondências --
  'envelopes': i20(envelope(2.5, 4.5, 17.5, 15.5) +
      rect(13, 6, 3, 3, s: null, f: blue)),
  'labels': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      rect(6, 5, 3, 2, s: null, f: blueFill) +
      rect(11, 5, 3, 2, s: null, f: blueFill) +
      rect(6, 9, 3, 2, s: null, f: blueFill) +
      rect(11, 9, 3, 2, s: null, f: blueFill) +
      rect(6, 13, 3, 2, s: null, f: blueFill) +
      rect(11, 13, 3, 2, s: null, f: blue)),
  'mail-merge': i20(page(2.5, 2.5, 11.5, 14.5) +
      hl(6.5, 4.5, 9.5, c: ink2) + hl(9.5, 4.5, 9.5, c: ink2) +
      envelope(7.5, 10.5, 17.5, 17.5)),
  'recipients': i20(person(13, 3, s: ink2) + person(8, 5, f: blueFill, s: blue)),
  'merge-field': i20(sheet(2.5, 4.5, 17.5, 15.5) +
      p('M8 7.5 6 10l2 2.5M11 7.5 9 10l2 2.5', s: blue) +
      hl(10.5, 11.5, 14.5)),
  'preview-results': i20(eye(10)),
  'finish-merge': i20(page(3.5, 2.5, 13.5, 16.5) +
      hl(7.5, 5.5, 11.5, c: ink2) + hl(10.5, 5.5, 9.5, c: ink2) +
      badgeCheck(14.5, 14.5)),
  'address-block': i20(envelope(2.5, 4.5, 17.5, 15.5) +
      hl(10.5, 8, 14, c: blue) + hl(12.5, 8, 12, c: blue)),
  'greeting-line': i20(sheet(2.5, 4.5, 17.5, 15.5) +
      p('M5 11c1-3 2-4 3-4s1 4 2 4 1.5-2 2.5-2 1 1.5 2.5 1.5', s: blue)),
  'rules': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      px('1', 7, 6, blue) + hl(8.5, 11, 13.5, c: ink2) +
      px('2', 7, 11, blue) + hl(13.5, 11, 13.5, c: ink2)),

  // ------------------------------------------------------------ Revisão --
  'spelling': i20(px('ABC', 4, 3, ink) +
      p('M5 13.5l3 3 7-7', s: green, w: 1.6)),
  'thesaurus': i20(p(
          'M4.5 15.5v-12a1 1 0 0 1 1-1h10v12h-9.5a1.5 1.5 0 0 0 0 3h9.5',
          s: ink,
          f: blue) +
      p('M4.5 15.5a1.5 1.5 0 0 1 1.5-1.5h9.5v3.5H6a1.5 1.5 0 0 1-1.5-1.5z',
          s: ink, f: white) +
      hl(6.5, 7, 13, c: white) + hl(9.5, 7, 11, c: white)),
  'translate': i20(rect(2, 2, 10, 10, s: null, f: blue, rx: 1) +
      glyphA(4, 4, 10, 10, c: white, w: 1.2) +
      rect(9.5, 9.5, 8, 8, s: ink, f: white, rx: 1) +
      p('M11.5 11.5h4M13.5 10.5v1M12 12.5c.8 2 1.8 3.2 3.5 3.8M15 12.5c-.8 2-1.8 3.2-3.5 3.8',
          s: ink)),
  'read-aloud': i20(p('M2.5 7.5h3l4-3.5v12l-4-3.5h-3z', s: ink, f: white) +
      p('M12.5 7.5a3.5 3.5 0 0 1 0 5M14.5 5a7 7 0 0 1 0 10', s: blue)),
  'track-changes': i20(sheet(3.5, 2.5, 13.5, 17.5) +
      hl(5.5, 5.5, 11.5, c: ink2) +
      hl(8.5, 5.5, 11.5, c: red) +
      hl(11.5, 5.5, 9, c: ink2) +
      vl(3.5, 7, 10, c: red) +
      pencil(dx: 0, dy: 0)),
  'accept': i20(page(3.5, 2.5, 13.5, 16.5) +
      hl(7.5, 5.5, 11.5, c: ink2) + hl(10.5, 5.5, 9.5, c: ink2) +
      badgeCheck(14.5, 14.5)),
  'reject': i20(page(3.5, 2.5, 13.5, 16.5) +
      hl(7.5, 5.5, 11.5, c: ink2) + hl(10.5, 5.5, 9.5, c: ink2) +
      badgeX(14.5, 14.5)),
  'previous': i20(p(
          'M2.5 4.5a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1H9l-4 3.5v-3.5H3.5a1 1 0 0 1-1-1z',
          s: ink,
          f: white) +
      p('M11.5 6l-2.5 2.5 2.5 2.5', s: blue, w: 1.5)),
  'next': i20(p(
          'M2.5 4.5a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1H9l-4 3.5v-3.5H3.5a1 1 0 0 1-1-1z',
          s: ink,
          f: white) +
      p('M8 6l2.5 2.5L8 11', s: blue, w: 1.5)),
  'compare': i20(sheet(2.5, 3.5, 8.5, 16.5) + sheet(11.5, 3.5, 17.5, 16.5) +
      hl(6.5, 4, 7, c: ink2) + hl(9.5, 4, 7, c: red) +
      hl(6.5, 13, 16, c: ink2) + hl(9.5, 13, 16, c: blue) +
      hl(12.5, 4, 7, c: ink2) + hl(12.5, 13, 16, c: ink2)),
  'protect': i20(p('M10 2.5l6 2.5v4.5c0 3.8-2.6 6.8-6 8-3.4-1.2-6-4.2-6-8V5z',
          s: blue, f: blueFill) +
      p('M7.2 10l2 2 3.8-4', s: blue, w: 1.4)),
  'restrict-editing': i20(page(3.5, 2.5, 13.5, 17.5) +
      hl(6.5, 5.5, 11.5, c: ink2) + hl(9.5, 5.5, 9, c: ink2) +
      p('M12 11V9.5a2 2 0 0 1 4 0V11', s: ink) +
      rect(10, 11, 8, 6, s: null, f: blue, rx: 1)),
  'delete-comment': i20(p(
          'M2.5 4.5a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v6.5M8.5 13.5H9l-4 3.5v-3.5H3.5a1 1 0 0 1-1-1v-8',
          s: ink,
          f: white) +
      badgeX(14.5, 14.5)),
  'show-comments': i20(p(
          'M6.5 2.5h10a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-1v2.5l-3-2.5',
          s: ink2,
          f: white) +
      p('M2.5 7.5a1 1 0 0 1 1-1h9a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-5l-3 3v-3h-1a1 1 0 0 1-1-1z',
          s: ink,
          f: white) +
      hl(9.5, 5, 11, c: blue) + hl(11.5, 5, 9, c: blue)),
  'reviewing-pane': i20(rect(2.5, 2.5, 15, 15, s: ink, f: white, rx: 1) +
      rect(3, 3, 5, 14, s: null, f: blueFill) +
      vl(8.5, 3, 17) +
      hl(5.5, 4, 7, c: blue) + hl(8.5, 4, 7, c: blue) + hl(11.5, 4, 6, c: blue) +
      hl(5.5, 10.5, 15.5, c: ink2) + hl(8.5, 10.5, 15.5, c: ink2) +
      hl(11.5, 10.5, 13.5, c: ink2)),
  'language': i20(globe(8.5, 8.5, 6) + rect(10, 11, 8, 7, s: null, f: blue, rx: 1) +
      px('A', 13, 12, white)),
  'accessibility': i20(circle(10, 10, 7.5, s: blue, f: white) +
      circle(10, 6, 1.5, s: null, f: blue) +
      p('M5.5 8.5h9M10 8.5v3.5l-2 3.5M10 12l2 3.5', s: blue)),
  'block-authors': i20(person(8, 3) + rect(11, 11, 7, 6, s: null, f: blue, rx: 1) +
      p('M12.5 11v-1a2 2 0 0 1 4 0v1', s: blue)),

  // ------------------------------------------------------------- Exibir --
  'read-mode': i20(bookOpen(f: blueFill)),
  'print-layout': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      hl(5.5, 6.5, 13.5, c: ink2) + hl(8.5, 6.5, 13.5, c: ink2) +
      hl(11.5, 6.5, 13.5, c: ink2) + hl(14.5, 6.5, 10.5, c: ink2)),
  'web-layout': i20(window(2.5, 3.5, 17.5, 16.5) +
      globe(10, 11, 3.5)),
  'outline': i20(rect(2, 4, 3, 3, s: null, f: blue) + hl(5.5, 7, 17) +
      rect(6, 9, 3, 3, s: null, f: blueMid) + hl(10.5, 11, 17) +
      rect(6, 14, 3, 3, s: null, f: blueMid) + hl(15.5, 11, 15)),
  'draft': i20(hl(4.5, 3, 17) + hl(7.5, 3, 17) + hl(10.5, 3, 14) +
      hl(13.5, 2, 18, c: dot, dash: '1 1') + hl(16.5, 3, 12)),
  'ruler': i20(rect(1.5, 6.5, 17, 7, s: ink, f: rulerFill) +
      vl(4.5, 7, 10) + vl(7.5, 7, 9) + vl(10.5, 7, 11) + vl(13.5, 7, 9) +
      vl(16.5, 7, 10)),
  'gridlines': i20(_gridlines()),
  'navigation-pane': i20(rect(2.5, 2.5, 15, 15, s: ink, f: white, rx: 1) +
      vl(8.5, 3, 17) +
      hl(5.5, 4, 7, c: blue) + hl(8.5, 5, 7, c: blue) + hl(11.5, 5, 7, c: blue) +
      hl(14.5, 4, 7, c: blue) +
      hl(5.5, 10.5, 15.5, c: ink2) + hl(8.5, 10.5, 15.5, c: ink2)),
  'zoom': i20(circle(8.5, 8.5, 5.5, s: ink, f: white) +
      p('M12.4 12.4 17 17', w: 1.5) +
      p('M8.5 6v5M6 8.5h5', s: blue)),
  'zoom-out': i20(circle(8.5, 8.5, 5.5, s: ink, f: white) +
      p('M12.4 12.4 17 17', w: 1.5) +
      p('M6 8.5h5', s: blue)),
  'zoom-100': i20(rect(2.5, 4.5, 15, 11, s: ink, f: white, rx: 1) +
      px('100', 4, 8, blue)),
  'one-page': i20(sheet(5.5, 2.5, 14.5, 17.5) +
      hl(5.5, 7.5, 12.5, c: ink2) + hl(8.5, 7.5, 12.5, c: ink2) +
      hl(11.5, 7.5, 10.5, c: ink2)),
  'multiple-pages': i20(sheet(1.5, 3.5, 9.5, 16.5) + sheet(10.5, 3.5, 18.5, 16.5) +
      hl(6.5, 3.5, 7.5, c: ink2) + hl(9.5, 3.5, 7.5, c: ink2) +
      hl(6.5, 12.5, 16.5, c: ink2) + hl(9.5, 12.5, 16.5, c: ink2)),
  'page-width': i20(sheet(4.5, 2.5, 15.5, 17.5) +
      p('M2 10.5h16M4 8.5l-2 2 2 2M16 8.5l2 2-2 2', s: blue)),
  'new-window': i20(window(2.5, 3.5, 14.5, 13.5) + badgePlus(14.5, 14.5)),
  'arrange-all': i20(window(2.5, 2.5, 17.5, 9.5) + window(2.5, 10.5, 17.5, 17.5)),
  'split': i20(rect(2.5, 2.5, 15, 15, s: ink, f: white, rx: 1) +
      hl(5.5, 5, 15, c: ink2) + hl(7.5, 5, 13, c: ink2) +
      hl(10.5, 2, 18, c: blue) +
      hl(13.5, 5, 15, c: ink2) + hl(15.5, 5, 12, c: ink2)),
  'side-by-side': i20(window(1.5, 3.5, 9.5, 16.5) + window(10.5, 3.5, 18.5, 16.5)),
  'switch-windows': i20(window(5.5, 2.5, 17.5, 11.5, bar: blueMid) +
      window(2.5, 7.5, 14.5, 17.5)),
  'macros': i20(rect(2.5, 3.5, 15, 13, s: ink, f: white, rx: 1) +
      hl(6.5, 5, 10, c: ink2) + hl(9.5, 5, 9, c: ink2) + hl(12.5, 5, 10, c: ink2) +
      p('M12 7.5v5l4-2.5z', s: null, f: green)),
  'immersive-reader': i20(bookOpen() +
      p('M5 8.5h2.5M5 11h2.5M11.5 8.5H14M11.5 11H14', s: blue)),
  'focus': i20(p('M2.5 6.5v-3a1 1 0 0 1 1-1h3M13.5 2.5h3a1 1 0 0 1 1 1v3M17.5 13.5v3a1 1 0 0 1-1 1h-3M6.5 17.5h-3a1 1 0 0 1-1-1v-3') +
      circle(10, 10, 2.5, s: null, f: blue)),
  'dark-mode': i20(p('M15.5 12.5A6.5 6.5 0 0 1 7.5 4.5a6.5 6.5 0 1 0 8 8z', s: ink, f: white)),
  'fullscreen': i20(p('M2.5 7.5v-5h5M12.5 2.5h5v5M17.5 12.5v5h-5M7.5 17.5h-5v-5', s: ink) +
      rect(6.5, 6.5, 7, 7, s: blue, f: blueFill)),

  // --------------------------------------------- Tabela (complementos) --
  'insert-row-above': i20(tableInsert('above')),
  'insert-row-below': i20(tableInsert('below')),
  'insert-col-left': i20(tableInsert('left')),
  'insert-col-right': i20(tableInsert('right')),
  'delete-row': i20(tableDelete('row')),
  'delete-col': i20(tableDelete('col')),
  'delete-table': i20(tableDelete('table')),
  'split-cells': i20(rect(2.5, 4.5, 14, 12, s: ink, f: white, rx: 1) +
      vl(9.5, 5, 16, c: blue, dash: '1 1') +
      p('M8 10.5H4.5M6 9l-1.5 1.5L6 12M11 10.5h3.5M13 9l1.5 1.5L13 12', s: blue)),
  'split-table': i20(rect(2.5, 2.5, 15, 6, s: ink, f: white) +
      vl(7.5, 3, 8) + vl(12.5, 3, 8) +
      rect(2.5, 11.5, 15, 6, s: ink, f: white) +
      vl(7.5, 12, 17) + vl(12.5, 12, 17) +
      hl(9.5, 1, 19, c: blue, dash: '2 1')),
  'autofit': i20(rect(4.5, 4.5, 11, 11, s: ink, f: white) +
      vl(9.5, 5, 15) + hl(9.5, 5, 15) +
      p('M2 2l3 3M2 2v2.5M2 2h2.5M18 18l-3-3M18 18v-2.5M18 18h-2.5', s: blue)),
  'cell-margins': i20(rect(2.5, 2.5, 15, 15, s: ink, f: white) +
      rect(5.5, 5.5, 9, 9, s: blue, dash: '1 1') +
      hl(8.5, 7, 13, c: ink2) + hl(11.5, 7, 11, c: ink2)),
  'repeat-header': i20(rect(2.5, 2.5, 11, 13, s: ink, f: white) +
      rect(3, 3, 10, 3, s: null, f: blue) +
      hl(9.5, 3, 13) + vl(7.5, 6, 15) +
      p('M16.5 9.5v4a2 2 0 0 1-2 2H13', s: blue) +
      p('M14.5 11.5l2-2 2 2', s: blue)),
  'formula': i20(p('M10 4.5c-.4-1.4-2.5-1.7-3.2-.2L4.7 15.3c-.4 1.4-2 1.7-2.7.8', s: ink, w: 1.4) +
      p('M4.5 8.5h5', s: ink, w: 1.4) +
      p('M11 9.5l5.5 6.5m0-6.5L11 16', s: blue, w: 1.4)),
  'table-properties': i20(rect(2.5, 2.5, 11, 11, s: ink, f: white) +
      rect(3, 3, 10, 3, s: null, f: blueFill) +
      hl(6.5, 3, 13) + hl(9.5, 3, 13) + vl(7.5, 3, 13) +
      gear(14, 14, ro: 4.2, ri: 3.1, teeth: 6, hole: 1.2)),
  'draw-table': i20(rect(2.5, 2.5, 13, 13, s: ink, f: white) +
      hl(8.5, 3, 15) + vl(8.5, 3, 15) +
      pencil(dx: 0, dy: 0, body: blueFill)),
  'table-styles': i20(rect(2.5, 3.5, 15, 13, s: ink, f: white, rx: 1) +
      rect(3, 4, 14, 3, s: null, f: blue) +
      rect(3, 10, 14, 3, s: null, f: blueFill) +
      vl(7.5, 7, 16) + vl(12.5, 7, 16) +
      rect(2.5, 3.5, 15, 13, s: ink, rx: 1)),
  'select-table': i20(rect(2.5, 2.5, 15, 15, s: blue, f: blueFill) +
      hl(7.5, 3, 17, c: blue) + hl(12.5, 3, 17, c: blue) +
      vl(7.5, 3, 17, c: blue) + vl(12.5, 3, 17, c: blue)),
  'sort-table': i20(rect(2.5, 2.5, 9, 15, s: ink, f: white) +
      hl(7.5, 3, 11) + hl(12.5, 3, 11) +
      p('M14.5 3v14m-2-2 2 2 2-2', s: blue)),
  'convert-to-table': i20(hl(3.5, 2.5, 10) + hl(6.5, 2.5, 10) +
      p('M14.5 3v5.5m-2-2 2 2 2-2', s: blue) +
      rect(2.5, 10.5, 15, 7, s: ink, f: white) +
      vl(7.5, 11, 17) + vl(12.5, 11, 17) + hl(13.5, 3, 17)),

  // ------------------------------------------------------------- Imagem --
  'crop': i20(p('M5.5 2v11.5a1 1 0 0 0 1 1H18M2 5.5h11.5a1 1 0 0 1 1 1V18') +
      rect(6, 6, 8, 8, s: null, f: blueFill)),
  'remove-background': i20(_checker() +
      circle(10, 8.5, 3, s: blue, f: blueMid) +
      p('M4.5 17.5c.6-3 2.8-4.8 5.5-4.8s4.9 1.8 5.5 4.8', s: blue, f: blueMid)),
  'corrections': i20(circle(10, 10, 4, s: ink, f: white) +
      p('M10 6a4 4 0 0 1 0 8z', s: null, f: yellow) +
      p('M10 1.5v2M10 16.5v2M1.5 10h2M16.5 10h2M4 4l1.4 1.4M14.6 14.6 16 16M4 16l1.4-1.4M14.6 5.4 16 4',
          s: yellowDark)),
  'color-image': i20(circle(10, 10, 7.5, s: ink, f: white) +
      p('M10 10V2.5a7.5 7.5 0 0 1 6.5 3.75z', s: null, f: red) +
      p('M10 10l6.5-3.75a7.5 7.5 0 0 1 0 7.5z', s: null, f: yellow) +
      p('M10 10l6.5 3.75A7.5 7.5 0 0 1 10 17.5z', s: null, f: green) +
      p('M10 10v7.5a7.5 7.5 0 0 1-6.5-3.75z', s: null, f: blueMid) +
      p('M10 10 3.5 13.75a7.5 7.5 0 0 1 0-7.5z', s: null, f: blue) +
      p('M10 10 3.5 6.25A7.5 7.5 0 0 1 10 2.5z', s: null, f: purple) +
      circle(10, 10, 7.5, s: ink)),
  'artistic-effects': i20(picture(2.5, 3.5, 13.5, 13.5) +
      g(p('M8.5 17.5l.8-2.8 6.6-6.6a1.4 1.4 0 0 1 2 2l-6.6 6.6z', s: ink, f: orangeFill),
          'translate(0 0)')),
  'compress': i20(picture(5.5, 5.5, 14.5, 14.5, sun: false) +
      p('M2 2l3 3M5 2.5V5H2.5M18 18l-3-3M15 17.5V15h2.5', s: blue)),
  'change-picture': i20(picture(2.5, 2.5, 13.5, 12.5) + g(refresh(c: blue), 'translate(6 6) scale(.6)')),
  'reset-picture': i20(picture(2.5, 2.5, 13.5, 12.5) +
      p('M11.5 13.5h4a2 2 0 0 1 0 4h-2', s: blue) +
      p('M13 12l-1.5 1.5L13 15', s: blue)),
  'alt-text': i20(rect(2.5, 4.5, 15, 11, s: ink, f: white, rx: 1) +
      px('ALT', 4, 8, blue)),
  'picture-border': i20(rect(3, 3, 14, 14, s: blue, sw: 2) + picture(5.5, 5.5, 14.5, 14.5)),
  'picture-effects': i20(rect(5, 5, 13, 12, s: null, f: shadow, rx: 1) +
      picture(2.5, 2.5, 15.5, 14.5)),
  'transparency': i20(_checker() +
      rect(6, 6, 8, 8, s: null, f: blue) +
      rect(6, 6, 8, 8, s: null, f: white) .replaceFirst('/>', ' opacity=".35"/>')),
  'size-position': i20(rect(5.5, 5.5, 9, 9, s: ink, f: blueFill) +
      p('M5.5 2.5h9M5.5 1v3M14.5 1v3M2.5 5.5v9M1 5.5h3M1 14.5h3', s: blue)),

  // ------------------------------------------------- Controles comuns --
  'chevron-down': i20(p('M6 8l4 4 4-4')),
  'chevron-up': i20(p('M6 12l4-4 4 4')),
  'chevron-left': i20(p('M12 6l-4 4 4 4')),
  'chevron-right': i20(p('M8 6l4 4-4 4')),
  'more': i20(rect(4, 9, 2, 2, s: null, f: ink) +
      rect(9, 9, 2, 2, s: null, f: ink) +
      rect(14, 9, 2, 2, s: null, f: ink)),
  'dialog-launcher': i20(p('M4.5 11.5v-7h7') +
      p('M8.5 8.5l7 7m0-4.5v4.5H11')),
  'plus': i20(p('M9.5 3.5v12M3.5 9.5h12')),
  'minus': i20(p('M3.5 9.5h12')),
  'check': i20(p('M4 10.5l4 4 8-8.5', s: green, w: 1.5)),
  'pin': i20(p('M7.5 2.5h5l-1 4.5 3 3v1.5h-9V10l3-3z', s: ink, f: white) +
      p('M10 11.5v6', s: blue)),
  'refresh': i20(refresh(c: blue)),
  'filter': i20(p('M2.5 3.5h15l-6 7v6l-3-1.5v-4.5z', s: ink, f: blueFill)),
  'star': i20(star(10, 10.5, 7.5, 3.2, s: yellowDark)),
  'flag': i20(vl(4.5, 2, 18) + p('M5 3.5h11l-2.5 3.5 2.5 3.5H5z', s: null, f: red)),
  'lock': i20(p('M7.5 9.5V7a2.5 2.5 0 0 1 5 0v2.5') +
      rect(4.5, 9.5, 11, 8, s: ink, f: blueFill, rx: 1)),
  'unlock': i20(p('M7.5 9.5V7a2.5 2.5 0 0 1 5 0') +
      rect(4.5, 9.5, 11, 8, s: ink, f: white, rx: 1)),
  'warning': i20(p('M10 2.5l8 14.5H2z', s: yellowDark, f: yellow) +
      rect(9, 7, 2, 5, s: null, f: ink) + rect(9, 13, 2, 2, s: null, f: ink)),
  'error': i20(circle(10, 10, 7.5, s: null, f: red) +
      p('M7 7l6 6m0-6-6 6', s: white, w: 1.5)),
  'success': i20(circle(10, 10, 7.5, s: null, f: green) +
      p('M6.5 10.2l2.5 2.6 4.6-5', s: white, w: 1.5)),
  'mail': i20(envelope(2.5, 4.5, 17.5, 15.5)),
  'calendar': i20(rect(2.5, 3.5, 15, 13, s: ink, f: white, rx: 1) +
      rect(3, 4, 14, 3, s: null, f: blue) + p('M6.5 2v3M13.5 2v3') +
      px('1', 7, 9, ink) + px('2', 11, 9, ink)),
  'cloud': i20(p('M5.5 15.5a3.5 3.5 0 0 1-.4-7 5 5 0 0 1 9.6-.8 3.9 3.9 0 0 1 .3 7.8z',
      s: blue, f: blueFill)),
  'cloud-upload': i20(p('M5.5 14.5a3.5 3.5 0 0 1-.4-7 5 5 0 0 1 9.6-.8 3.9 3.9 0 0 1 .3 7.8',
          s: blue, f: blueFill) +
      p('M9.5 17.5v-7m-2.5 2.5 2.5-2.5 2.5 2.5', s: ink)),
  'upload': i20(p('M9.5 13V3.5M6 7l3.5-3.5L13 7', s: blue) +
      p('M3.5 13.5v2a1 1 0 0 0 1 1h10a1 1 0 0 0 1-1v-2')),
  'attach': i20(p('M14.5 9.5l-5.3 5.3a3 3 0 0 1-4.2-4.2l6.4-6.4a2 2 0 0 1 2.8 2.8l-6.4 6.4a1 1 0 0 1-1.4-1.4l5.3-5.3',
      s: ink)),
};

Map<String, Icon> get allIcons => {...icons, ...extended};

String _pilcrow() =>
    fl('M10.5 3H9a2.75 2.75 0 0 0 0 5.5h1.5z', ink) +
    p('M10.5 3v9.5M13.5 3v9.5M10.5 3h4.5', extra: ' stroke-linecap="butt"');

String _gridlines() {
  final b = StringBuffer();
  for (final v in [2.5, 6.5, 10.5, 14.5, 17.5]) {
    b.write(hl(v, 2, 18, c: blueMid));
    b.write(vl(v, 2, 18, c: blueMid));
  }
  return b.toString();
}

String _checker() {
  final b = StringBuffer(rect(2.5, 2.5, 15, 15, s: ink, f: white));
  for (var y = 3; y < 17; y += 2) {
    final off = ((y - 3) ~/ 2).isOdd ? 2 : 0;
    for (var x = 3 + off; x < 17; x += 4) {
      b.write(rect(x, y, 2, 2, s: null, f: checker));
    }
  }
  return b.toString();
}

String _table() =>
    rect(2.5, 4.5, 15, 12, s: ink, f: white, rx: 1) +
    p('M2.5 8.5v-3a1 1 0 0 1 1-1h13a1 1 0 0 1 1 1v3z', s: null, f: blue) +
    hl(12.5, 3, 17) +
    vl(7.5, 8, 16) +
    vl(12.5, 8, 16) +
    rect(2.5, 4.5, 15, 12, s: ink, rx: 1) +
    hl(8.5, 2.5, 17.5);

String _smallGrid() =>
    rect(2.5, 2.5, 11, 11, s: ink, f: white) +
    rect(3, 3, 10, 3, s: null, f: blueFill) +
    hl(6.5, 3, 13) +
    hl(9.5, 3, 13) +
    vl(7.5, 3, 13);

String _cols(List<List<num>> cols) {
  final b = StringBuffer();
  for (final c in cols) {
    for (final y in [3.5, 6.5, 9.5, 12.5]) {
      b.write(hl(y, c[0], c[1]));
    }
    b.write(hl(15.5, c[0], c[0] + (c[1] - c[0]) * .6));
  }
  return b.toString();
}

String _tableAlign(num x) =>
    hl(3.5, 2, 18, c: ink2) +
    rect(x, 6.5, 8, 6, s: ink, f: white) +
    rect(x + .5, 7, 7, 2, s: null, f: blueFill) +
    hl(9.5, x, x + 8) +
    vl(x + 4, 7, 12) +
    hl(15.5, 2, 18, c: ink2);

String _cellAlign(num y) =>
    rect(2.5, 2.5, 15, 15, s: dot, f: white, rx: 1) +
    hl(y, 5, 15) +
    hl(y + 3, 5, 15);

String _wrapSquare() =>
    _wrapImage() +
    _rows([
      [3.5, 2, 18],
      [6.5, 2, 5.5],
      [6.5, 15.5, 18],
      [9.5, 2, 5.5],
      [9.5, 15.5, 18],
      [12.5, 2, 5.5],
      [12.5, 15.5, 18],
      [16.5, 2, 18],
    ]);

String _flip() =>
    p('M8.5 4.5v11h-5z', s: ink, f: white) +
    p('M12.5 4.5v11h5z', s: blue, f: blueFill) +
    vl(10.5, 2, 19, c: ink2, dash: '1.5 1.5');

// ----------------------------------------------------------------- saída --

String svgOf(Icon icon) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="${icon.size}" '
    'height="${icon.size}" viewBox="0 0 ${icon.size} ${icon.size}" '
    'fill="none" stroke-linecap="round" stroke-linejoin="round">'
    '${icon.body}</svg>';

String dataUri(String svg) => 'data:image/svg+xml,${svg.replaceAll('"', "'")
    .replaceAll('%', '%25').replaceAll('#', '%23').replaceAll('<', '%3C')
    .replaceAll('>', '%3E')}';

const cssHeader = '''
/*
 * dart_quill — icones coloridos "estilo Word" da ribbon do OfficeWordEditor.
 * GERADO por tool/build_word_icons.dart — nao edite a mao.
 *
 * Substituto direto de lib/assets/office_word_icons.css: define as mesmas
 * classes `dq-icon-*`, agora como imagem colorida (background-image) em vez
 * de mascara monocromatica. Desenho original do dart_quill, inspirado na
 * linguagem visual da ribbon do Word; nenhum arquivo da Microsoft e usado.
 */

.dq-icon {
  display: inline-block;
  width: 20px;
  height: 20px;
  flex: 0 0 auto;
  vertical-align: middle;
  background-position: center;
  background-repeat: no-repeat;
  background-size: contain;
  background-image: var(--dq-icon);
}

/* Com a folha carregada, o texto-fallback dos botoes some — exceto nos
   botoes ROTULADOS (grandes ou icone+rotulo, como no Word). */
.dq-office-btn:not(.dq-office-btn-labeled):has(.dq-icon) .dq-office-btn-text { display: none; }
''';

void main() {
  final out = Directory('assets/word_icons/svg')..createSync(recursive: true);
  for (final f in out.listSync().whereType<File>()) {
    if (f.path.endsWith('.svg')) f.deleteSync();
  }

  // Todos os nomes da folha atual precisam existir aqui.
  final current = File('lib/assets/office_word_icons.css').readAsStringSync();
  final wanted = RegExp(r'^\.dq-icon-([a-z0-9-]+)', multiLine: true)
      .allMatches(current)
      .map((m) => m.group(1)!)
      .toSet();
  final missing = wanted.difference(icons.keys.toSet());
  if (missing.isNotEmpty) {
    stderr.writeln('Faltam ícones: ${missing.toList()..sort()}');
    exitCode = 1;
  }

  final dup = icons.keys.toSet().intersection(extended.keys.toSet());
  if (dup.isNotEmpty) throw StateError('Nomes repetidos: $dup');
  final names = allIcons.keys.toList()..sort();
  final css = StringBuffer(cssHeader);
  for (final name in names) {
    final svg = svgOf(allIcons[name]!);
    File('${out.path}/$name.svg').writeAsStringSync('$svg\n');
    css.writeln('.dq-icon-$name { --dq-icon: url("${dataUri(svg)}"); }');
  }
  File('assets/word_icons/word_icons.css').writeAsStringSync(css.toString());
  File('assets/word_icons/preview.html').writeAsStringSync(_preview());
  File('assets/word_icons/word_icons_sheet.svg').writeAsStringSync(_sheet(names));
  File('assets/word_icons/manifest.json').writeAsStringSync('{\n'
      '  "generator": "tool/build_word_icons.dart",\n'
      '  "count": ${names.length},\n'
      '  "icons": [\n${names.map((n) => '    {"name": "$n", '
          '"size": ${allIcons[n]!.size}, '
          '"set": "${icons.containsKey(n) ? 'editor' : 'extended'}", '
          '"file": "svg/$n.svg"}').join(',\n')}\n  ]\n}\n');
  stdout.writeln('${names.length} ícones em ${out.path}');
}

/// Folha única com todos os ícones, cada um num grupo com o próprio nome —
/// para abrir/editar num editor vetorial (e converter para .cdr).
String _sheet(List<String> names) {
  const cols = 16, cell = 40;
  final rows = (names.length + cols - 1) ~/ cols;
  final b = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" width="${cols * cell}" '
      'height="${rows * cell}" viewBox="0 0 ${cols * cell} ${rows * cell}" '
      'fill="none" stroke-linecap="round" stroke-linejoin="round">\n');
  for (var i = 0; i < names.length; i++) {
    final icon = allIcons[names[i]]!;
    final x = (i % cols) * cell + (cell - icon.size) ~/ 2;
    final y = (i ~/ cols) * cell + (cell - icon.size) ~/ 2;
    b.writeln('<g id="${names[i]}" transform="translate($x $y)">'
        '${icon.body}</g>');
  }
  b.write('</svg>\n');
  return b.toString();
}

String _figure(String n) =>
    '<figure><img src="svg/$n.svg" width="${allIcons[n]!.size}" alt="">'
    '<canvas></canvas><figcaption>$n</figcaption></figure>';

String _ribbon(List<String> names) =>
    '<div class="ribbon">${names.map((n) => '<img src="svg/$n.svg" '
        'width="${allIcons[n]!.size}" title="$n" alt="$n">').join()}</div>';

String _preview() {
  final used = icons.keys.toList()..sort();
  final ext = extended.keys.toList()..sort();
  return """<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8">
<title>dart_quill — ícones estilo Word</title>
<style>
  body { font: 12px "Segoe UI", system-ui, sans-serif; margin: 24px; background: #fff; color: #242424; }
  h1 { font-size: 18px; font-weight: 600; margin: 0 0 4px; }
  h2 { font-size: 14px; font-weight: 600; margin: 28px 0 8px; }
  p { color: #616161; margin: 0 0 12px; }
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(104px, 1fr)); gap: 6px; }
  figure { margin: 0; padding: 8px 4px 6px; background: #F5F5F5; border-radius: 6px; display: flex; flex-direction: column; align-items: center; gap: 5px; }
  canvas { image-rendering: pixelated; width: 60px; height: 60px; background: #fff; border: 1px solid #e0e0e0; }
  figcaption { color: #616161; font-size: 10.5px; text-align: center; word-break: break-all; }
  .ribbon { display: flex; gap: 2px; flex-wrap: wrap; background: #F3F3F3; padding: 10px; border-radius: 6px; }
  .ribbon img { padding: 4px; border-radius: 4px; }
  .ribbon img:hover { background: #E0E0E0; }
</style></head><body>
<h1>dart_quill — ícones estilo Word</h1>
<p>${allIcons.length} ícones SVG. Faixa: tamanho real (20 px). Cartões: zoom de pixel do render em 1x.</p>
<h2>Em uso no editor (${used.length})</h2>
${_ribbon(used)}
<div class="grid" style="margin-top:10px">${used.map(_figure).join('\n')}</div>
<h2>Família estendida — recursos ainda por vir (${ext.length})</h2>
${_ribbon(ext)}
<div class="grid" style="margin-top:10px">${ext.map(_figure).join('\n')}</div>
<script>
  for (const img of document.querySelectorAll('figure img')) {
    const draw = () => {
      const c = img.nextElementSibling, s = img.width;
      c.width = s; c.height = s;
      c.getContext('2d').drawImage(img, 0, 0, s, s);
    };
    img.complete ? draw() : img.addEventListener('load', draw);
  }
</script>
</body></html>
""";
}
