import '../model/index.dart';
import '../state/index.dart';
import '../transform/index.dart';
import 'ids.dart';

/// Identidade de edição; não é posição nem identificador do DrawingML.
const officeTextBoxId = 'textBoxId';
final _next = defaultOfficeIdGenerator(prefix: 'box');

void _assign(Transform tr, {Map<String, int> preferred = const {}}) {
  final seen = <String>{};
  tr.doc.descendants((node, pos, parent, index) {
    if (node.type.name != 'textBox' ||
        !node.type.attrs.containsKey(officeTextBoxId)) return true;
    final id = node.attrs[officeTextBoxId];
    if (id is! String ||
        id.isEmpty ||
        (preferred.containsKey(id) && preferred[id] != pos) ||
        !seen.add(id)) {
      tr.setNodeAttribute(pos, officeTextBoxId, _next());
    }
    return true;
  });
}

/// Executado antes de criar o estado inicial, sem sujar o documento ou undo.
PMNode officeIdentifyTextBoxes(PMNode doc) {
  final tr = Transform(doc);
  _assign(tr);
  return tr.doc;
}

Plugin<void> officeTextBoxIdentityPlugin() => Plugin<void>(PluginSpec<void>(
      appendTransaction: (transactions, oldState, newState) {
        if (!transactions.any((tr) => tr.docChanged)) return null;
        // Colar antes do original não pode transferir seu histórico para a cópia.
        final mapping = Mapping();
        for (final tr in transactions) mapping.appendMapping(tr.mapping);
        final preferred = <String, int>{};
        oldState.doc.descendants((node, pos, parent, index) {
          final id = node.attrs[officeTextBoxId];
          if (node.type.name == 'textBox' && id is String) {
            final mapped = mapping.mapResult(pos);
            if (!mapped.deleted &&
                newState.doc.nodeAt(mapped.pos)?.attrs[officeTextBoxId] == id) {
              preferred[id] = mapped.pos;
            }
          }
          return true;
        });
        final tr = newState.tr;
        _assign(tr, preferred: preferred);
        return tr.docChanged ? tr : null;
      },
    ));
