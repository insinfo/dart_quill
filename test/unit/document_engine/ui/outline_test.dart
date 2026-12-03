import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/document_engine/ui/navigation_pane.dart';
import 'package:test/test.dart';

void main() {
  test('navigation uses direct outline levels and respects exclusion', () {
    final schema = officeQuillSchema();
    final doc = schema.node('doc', null, Fragment.from([
      schema.node('paragraph', {'word': {'styleId': 'Custom', 'outlineLvl': 1}},
          Fragment.from([schema.text('Personalizado')])),
      schema.node('heading', {'level': 1, 'word': {'outlineLvl': 9}},
          Fragment.from([schema.text('Excluído')])),
      schema.node('heading', {'level': 3},
          Fragment.from([schema.text('Título padrão')])),
    ]));
    final headings = officeNavigationHeadings(doc);
    expect(headings.map((h) => h.text), ['Personalizado', 'Título padrão']);
    expect(headings.map((h) => h.level), [2, 3]);
    expect(headings.first.position, 1);
  });
}
