import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/sort_text.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode p(String text) => schema.node('paragraph', null, Fragment.from([schema.text(text)]));
  List<String> sorted(List<String> input, OfficeSortOptions options) =>
      officeSortedParagraphs(input.map(p).toList(), options).map((n) => n.textContent).toList();

  test('Word numeric order puts non-numbers first and respects Portuguese decimals', () {
    expect(sorted(['10', '2', '1,5', '-4', 'texto'], const OfficeSortOptions(keys: [OfficeSortKey(type: OfficeSortType.number)])),
        ['texto', '-4', '1,5', '2', '10']);
    expect(officeSortNumber('R\$ 1.234,56', 'pt-BR'), 1234.56);
    expect(officeSortNumber('1,234.56', 'en-US'), 1234.56);
  });
  test('Word chronological order validates calendar dates', () {
    expect(sorted(['03/12/2026', '02/01/2027', '10/02/2026'], const OfficeSortOptions(keys: [OfficeSortKey(type: OfficeSortType.date)])),
        ['10/02/2026', '03/12/2026', '02/01/2027']);
    expect(officeSortDate('31/02/2026', 'pt-BR'), isNull);
    expect(officeSortDate('2026-12-03', 'pt-BR'), DateTime.utc(2026, 12, 3));
  });
  test('header and three keys retain stable equal-key ordering and original nodes', () {
    final rows = ['Cabeçalho', 'B\t2\t1', 'A\t1\t2', 'A\t1\t1', 'A\t1\t1'].map(p).toList();
    final result = officeSortedParagraphs(rows, const OfficeSortOptions(header: true, keys: [
      OfficeSortKey(field: 1), OfficeSortKey(field: 2, type: OfficeSortType.number),
      OfficeSortKey(field: 3, type: OfficeSortType.number, descending: true),
    ]));
    expect(result, [rows[0], rows[2], rows[3], rows[4], rows[1]]);
    expect(identical(result[0], rows[0]), isTrue);
  });
  test('selection ending at next paragraph start excludes that paragraph', () {
    final doc = schema.node('doc', null, Fragment.from([p('C'), p('B'), p('A')]));
    final state = EditorState.create(EditorStateConfig(doc: doc, selection: TextSelection.create(doc, 1, 7)));
    final range = officeSortRange(state);
    expect(range.blocks.map((n) => n.textContent), ['C', 'B']);
    expect([range.from, range.to], [0, 6]);
    final caret = EditorState.create(EditorStateConfig(doc: doc, selection: TextSelection.create(doc, 4)));
    expect(officeSortRange(caret).blocks, hasLength(3));
  });
  test('automatic sort type recognizes Portuguese number and date', () {
    expect(officeGuessSortType('1,5', 'pt-BR'), OfficeSortType.number);
    expect(officeGuessSortType('03/12/2026', 'pt-BR'), OfficeSortType.date);
    expect(officeGuessSortType('Capítulo 2', 'pt-BR'), OfficeSortType.text);
  });
}
