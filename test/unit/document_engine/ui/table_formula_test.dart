import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/table_formula.dart';
import 'package:test/test.dart';

void main() {
  final schema = officeQuillSchema();
  PMNode document(List<List<String>> rows) => schema.node(
      'doc',
      null,
      Fragment.from(schema.node(
          'table',
          null,
          Fragment.from([
            for (final row in rows)
              schema.node(
                  'tableRow',
                  null,
                  Fragment.from([
                    for (final text in row)
                      schema.node(
                          'tableCell',
                          null,
                          Fragment.from(schema.node(
                              'paragraph',
                              null,
                              text.isEmpty
                                  ? null
                                  : Fragment.from(schema.text(text)))))
                  ]))
          ]))));
  final doc = document([
    ['Valor', 'Total'],
    ['10', '2'],
    ['20', '3'],
    ['', '']
  ]);
  final position = OfficeTableMap.of(doc, 0).cellCovering(3, 0)!.pos + 2;
  num eval(String expression) =>
      officeEvaluateFormula(doc, position, expression);
  test('Word verified SUM ABOVE and A1 arithmetic produce 30 and 36', () {
    expect(eval('=SUM(ABOVE)'), 30);
    expect(eval('=SUM(A2:A3)+B2*B3'), 36);
    expect(eval('=SUM(R2C1:R3C1)+R2C2*R3C2'), 36);
    expect(eval('=SUM(A1:B4)'), 35); // Excludes the formula cell itself.
    expect(
        officeSuggestedFormula(EditorState.create(EditorStateConfig(
            doc: doc, selection: TextSelection.create(doc, position)))),
        '=SUM(ABOVE)');
  });
  test('function set evaluates ranges, lazy conditions and localized decimals',
      () {
    final cases = <String, num>{
      '=ABS(-3)': 3,
      '=AND(1;2)': 1,
      '=AVERAGE(A2:A3)': 15,
      '=COUNT(A1:A3)': 2,
      '=DEFINED(Z99)': 0,
      '=FALSE()': 0,
      '=IF(1;7;1/0)': 7,
      '=INT(-2,3)': -3,
      '=MAX(A2:A3)': 20,
      '=MIN(A2:A3)': 10,
      '=MOD(11;3)': 2,
      '=NOT(0)': 1,
      '=OR(0;2)': 1,
      '=PRODUCT(A2:A3)': 200,
      '=ROUND(2,345;2)': 2.35,
      '=SIGN(-8)': -1,
      '=SUM(A2;A3;1,5)': 31.5,
      '=TRUE()': 1,
      '=2+3*4^2': 50,
      '=IF(A2< A3;50%;0)': 0.5,
    };
    for (final entry in cases.entries)
      expect(eval(entry.key), entry.value, reason: entry.key);
  });
  test(
      'rejects invalid expressions, references, division and nonfinite results',
      () {
    for (final expression in [
      'SUM(A2)',
      '=SUM(',
      '=A2/0',
      '=Z90',
      '=BOGUS(2)',
      '=IF(1;2)',
      '=2^10000',
      '=ROUND(2^10000;2)',
      '=A2:A3',
      '=1<script>'
    ]) {
      expect(() => eval(expression), throwsFormatException, reason: expression);
    }
  });
  test(
      'number pictures use Word Portuguese decimal, grouping, percentage and currency',
      () {
    expect(officeFormatFormula(30, '0,00'), '30,00');
    expect(officeFormatFormula(1234.5, '#.##0,00'), '1.234,50');
    expect(officeFormatFormula(0.125, '0,00%'), '12,50%');
    expect(officeFormatFormula(-1234.5, r'R$ #.##0,00;(R$ #.##0,00)'),
        r'(R$ 1.234,50)');
    expect(() => officeFormatFormula(2, 'unsupported'), throwsFormatException);
  });
  test(
      'OOXML field fragments retain expression and format and evaluate dependent fields',
      () {
    final original = EditorState.create(EditorStateConfig(doc: doc));
    final fragment =
        officeFormulaFragment(schema, '=SUM(ABOVE)', '0,00', '30,00', []);
    final withField =
        (original.tr..replaceWith(position, position, fragment)).doc;
    final field = officeFormulaFields(withField).single;
    expect(field.expression, '=SUM(ABOVE)');
    expect(field.numberFormat, '0,00');
    expect(withField.textBetween(field.resultFrom, field.resultTo), '30,00');
    final b4 = OfficeTableMap.of(withField, 0).cellCovering(3, 1)!.pos + 2;
    expect(officeEvaluateFormula(withField, b4, '=A4*2'), 60);
    final cyclic = (EditorState.create(EditorStateConfig(doc: withField)).tr
          ..replaceWith(
              b4, b4, officeFormulaFragment(schema, '=A4', '', '0', []))
          ..replaceWith(field.from, field.to,
              officeFormulaFragment(schema, '=B4', '', '0', [])))
        .doc;
    expect(() => officeEvaluateFormula(cyclic, position, '=B4'),
        throwsFormatException);
  });
}
