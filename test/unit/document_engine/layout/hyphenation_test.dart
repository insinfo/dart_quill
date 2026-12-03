import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';

String _hyphenate(OfficeHyphenator h, String word) {
  final out = StringBuffer();
  var last = 0;
  for (final point in h.hyphenationPoints(word)) {
    out
      ..write(word.substring(last, point))
      ..write('-');
    last = point;
  }
  return (out..write(word.substring(last))).toString();
}

void main() {
  final pt = OfficeLiangHyphenator.defaultPortuguese;

  test('divisão silábica do português em vocabulário administrativo', () {
    const expected = {
      'administração': 'ad-mi-nis-tra-ção',
      'licitação': 'li-ci-ta-ção',
      'transparência': 'trans-pa-rên-cia',
      'disponibilização': 'dis-po-ni-bi-li-za-ção',
      'município': 'mu-ni-cí-pio',
      'pública': 'pú-bli-ca',
      'necessidades': 'ne-ces-si-da-des',
      'guerra': 'guer-ra',
      'pássaro': 'pás-sa-ro',
      'qualidade': 'qua-li-da-de',
      'psicologia': 'psi-co-lo-gia',
      'integrado': 'in-te-gra-do',
      'infraestrutura': 'in-fra-es-tru-tu-ra',
    };
    expected.forEach((word, hyphenated) {
      expect(_hyphenate(pt, word), hyphenated, reason: word);
    });
  });

  test('não isola uma letra na ponta (leftMin/rightMin 2)', () {
    expect(_hyphenate(pt, 'eficiência'), 'efi-ci-ên-cia');
    expect(_hyphenate(pt, 'ato'), 'ato');
  });

  test('maiúsculas usam os mesmos pontos', () {
    expect(_hyphenate(pt, 'ADMINISTRAÇÃO'), 'AD-MI-NIS-TRA-ÇÃO');
  });

  test('exceções explícitas vencem os padrões', () {
    expect(_hyphenate(pt, 'software'), 'soft-ware');
  });

  test('token com pontuação e hífen explícito', () {
    // "on-premise," → pontos só dentro de "premise", com o índice do token.
    expect(officeTokenHyphenationPoints('on-premise,', pt), [6, 8]);
    expect(officeTokenHyphenationPoints('(contratação)', pt), [4, 7, 9]);
    expect(officeTokenHyphenationPoints('art.75', pt), isEmpty,
        reason: 'dígitos não se dividem');
  });

  test('hifenizador customizado entra no compositor', () {
    final schema = officeQuillSchema();
    final word = 'abcdefghijklmnopqrstuvwxyz' * 3;
    final doc = schema.node('doc', null, Fragment.from(
      schema.node(
        'paragraph',
        {
          'style': {'autoHyphenation': true, 'hyphenationZoneTwips': 0}
        },
        Fragment.from(schema.text('Texto $word')),
      ),
    ));
    final calls = <String>[];
    final graph = LayoutComposer(
      hyphenator: _Recording(calls),
    ).compose(doc);
    expect(graph.pages, isNotEmpty);
    expect(calls, contains(word));
  });
}

final class _Recording implements OfficeHyphenator {
  _Recording(this.calls);
  final List<String> calls;

  @override
  List<int> hyphenationPoints(String word) {
    calls.add(word);
    return const [];
  }
}
