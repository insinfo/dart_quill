/// Hifenização automática — algoritmo de Liang (TeX) com padrões por idioma.
///
/// O DOCX não grava os hífens automáticos: com `w:autoHyphenation` ligado o
/// Word os recalcula a partir do dicionário do idioma. Para a tela e o PDF
/// quebrarem a linha onde o Word quebra, o compositor precisa de pontos de
/// divisão LINGUISTICAMENTE corretos — "in-te-gra-do", "ad-mi-nis-tra-ção",
/// "trans-pa-rên-cia" — e não de uma heurística vogal/consoante.
///
/// O português vem embutido ([OfficeLiangHyphenator.portuguese], padrões
/// BSD-3 do projeto hyph-utf8, ~2 KB). Outros idiomas entram pela mesma
/// classe com os padrões que a aplicação fornecer, ou por qualquer
/// implementação de [OfficeHyphenator] (um dicionário de exceções do órgão,
/// por exemplo), passada ao `LayoutComposer`/`OfficeWordEditorOptions`.
library;

import 'hyphenation_pt.dart';

/// Quem decide onde uma palavra pode ser dividida.
abstract interface class OfficeHyphenator {
  /// Índices (em unidades UTF-16 de [word]) ANTES dos quais um hífen pode ser
  /// inserido, em ordem crescente. Vazio = não dividir.
  ///
  /// [word] é uma palavra só de letras; o compositor já separou pontuação e
  /// hífens explícitos.
  List<int> hyphenationPoints(String word);
}

/// Implementação de Liang: padrões com dígitos de prioridade + exceções.
final class OfficeLiangHyphenator implements OfficeHyphenator {
  /// [patterns] e [exceptions] no formato do hyph-utf8 (separados por
  /// espaço/linha; exceções com `-` nos pontos de divisão).
  OfficeLiangHyphenator(
    String patterns, {
    String exceptions = '',
    this.leftMin = 2,
    this.rightMin = 2,
  }) {
    for (final pattern in patterns.split(RegExp(r'\s+'))) {
      if (pattern.isEmpty) continue;
      final letters = StringBuffer();
      final values = <int>[0];
      for (final rune in pattern.runes) {
        final char = String.fromCharCode(rune);
        final digit = int.tryParse(char);
        if (digit != null) {
          values[values.length - 1] = digit;
        } else {
          letters.write(char);
          values.add(0);
        }
      }
      final key = letters.toString();
      _patterns[key] = values;
      if (key.length > _maxPatternLength) _maxPatternLength = key.length;
    }
    for (final exception in exceptions.split(RegExp(r'\s+'))) {
      if (exception.isEmpty) continue;
      final points = <int>[];
      var length = 0;
      for (final part in exception.split('-')) {
        if (length > 0) points.add(length);
        length += part.length;
      }
      _exceptions[exception.replaceAll('-', '').toLowerCase()] = points;
    }
  }

  /// Português (Brasil e Portugal), padrões hyph-utf8 1.4.
  ///
  /// Mínimos 2/2: a norma do português permite "ca-sa"; o Word também não
  /// deixa uma letra isolada em nenhuma das pontas.
  factory OfficeLiangHyphenator.portuguese({int leftMin = 2, int rightMin = 2}) =>
      OfficeLiangHyphenator(
        hyphenationPatternsPt,
        exceptions: hyphenationExceptionsPt,
        leftMin: leftMin,
        rightMin: rightMin,
      );

  /// Instância compartilhada do português — os padrões são imutáveis e
  /// montar a tabela a cada composição seria desperdício.
  static final OfficeLiangHyphenator defaultPortuguese =
      OfficeLiangHyphenator.portuguese();

  /// Letras mínimas antes do primeiro e depois do último hífen.
  final int leftMin;
  final int rightMin;

  final Map<String, List<int>> _patterns = {};
  final Map<String, List<int>> _exceptions = {};
  int _maxPatternLength = 0;
  final Map<String, List<int>> _cache = {};

  @override
  List<int> hyphenationPoints(String word) {
    if (word.length < leftMin + rightMin) return const [];
    final cached = _cache[word];
    if (cached != null) return cached;
    final result = _compute(word);
    if (_cache.length > 8192) _cache.clear();
    _cache[word] = result;
    return result;
  }

  List<int> _compute(String word) {
    final lower = word.toLowerCase();
    // Uma letra que muda de comprimento ao virar minúscula (raro) quebraria
    // o mapeamento de índices: não arriscar.
    if (lower.length != word.length) return const [];
    final exception = _exceptions[lower];
    if (exception != null) {
      return [
        for (final point in exception)
          if (point >= leftMin && word.length - point >= rightMin) point
      ];
    }
    final dotted = '.$lower.';
    final values = List<int>.filled(dotted.length + 1, 0);
    for (var start = 0; start < dotted.length; start++) {
      final maxEnd = (start + _maxPatternLength).clamp(0, dotted.length);
      for (var end = start + 1; end <= maxEnd; end++) {
        final pattern = _patterns[dotted.substring(start, end)];
        if (pattern == null) continue;
        for (var i = 0; i < pattern.length; i++) {
          if (pattern[i] > values[start + i]) values[start + i] = pattern[i];
        }
      }
    }
    // values[k] é a prioridade ENTRE dotted[k-1] e dotted[k]; o ponto antes
    // de word[i] corresponde a dotted[i+1] → values[i+1].
    final points = <int>[];
    for (var i = leftMin; i <= word.length - rightMin; i++) {
      if (values[i + 1].isOdd) points.add(i);
    }
    return points;
  }
}

/// Pontos de hifenização de um TOKEN do compositor ("integrado,",
/// "on-premise", "(administração)"): a pontuação das pontas é ignorada e um
/// hífen explícito separa palavras independentes. Devolve índices no token.
///
/// Palavras com dígitos ou símbolos não são divididas. [skipCapitalized]
/// implementa `w:doNotHyphenateCaps` (palavras inteiramente em maiúsculas).
List<int> officeTokenHyphenationPoints(
  String token,
  OfficeHyphenator hyphenator, {
  bool skipAllCaps = false,
}) {
  var start = 0;
  var end = token.length;
  while (start < end && !_isLetter(token.codeUnitAt(start))) {
    start++;
  }
  while (end > start && !_isLetter(token.codeUnitAt(end - 1))) {
    end--;
  }
  if (end - start < 4) return const [];
  final points = <int>[];
  var segmentStart = start;
  for (var i = start; i <= end; i++) {
    final atEnd = i == end;
    final unit = atEnd ? 0 : token.codeUnitAt(i);
    if (atEnd || unit == 0x2d /* - */ || unit == 0x2010 || unit == 0x2011) {
      final segment = token.substring(segmentStart, i);
      if (segment.isNotEmpty &&
          !(skipAllCaps && segment.toUpperCase() == segment)) {
        for (final point in hyphenator.hyphenationPoints(segment)) {
          points.add(segmentStart + point);
        }
      }
      segmentStart = i + 1;
      continue;
    }
    if (!_isLetter(unit)) return const [];
  }
  return points;
}

bool _isLetter(int unit) =>
    (unit >= 0x41 && unit <= 0x5a) ||
    (unit >= 0x61 && unit <= 0x7a) ||
    (unit >= 0xc0 && unit <= 0xd6) ||
    (unit >= 0xd8 && unit <= 0xf6) ||
    (unit >= 0xf8 && unit <= 0x24f);
