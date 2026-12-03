/// Identidade das notas de rodapé no editor.
///
/// O `noteId` liga a chamada à sua nota no `footnotes.xml` e é a chave da
/// sessão de edição e da área de notas da página. Colar uma nota (ou
/// duplicar um parágrafo com nota) criaria dois átomos com o MESMO id; este
/// plugin dá um id novo à cópia — o original, que já existia antes da
/// transação, conserva o seu.
library;

import '../layout/footnotes.dart';
import '../state/index.dart';
import '../transform/index.dart';

Plugin<void> officeFootnoteIdentityPlugin() => Plugin<void>(PluginSpec<void>(
      appendTransaction: (transactions, oldState, newState) {
        if (!transactions.any((tr) => tr.docChanged)) return null;
        final notes = officeFootnotesIn(newState.doc);
        if (notes.isEmpty) return null;
        final seen = <String>{};
        var conflict = false;
        for (final note in notes) {
          final id = '${note.attrs['noteId'] ?? ''}';
          if (id.isEmpty || id == 'null' || !seen.add(id)) {
            conflict = true;
            break;
          }
        }
        if (!conflict) return null;

        // Quem já existia mantém o id: mapeia as posições antigas.
        final mapping = Mapping();
        for (final tr in transactions) {
          mapping.appendMapping(tr.mapping);
        }
        final preferred = <String, int>{};
        oldState.doc.descendants((node, pos, parent, index) {
          if (node.type.name != officeFootnoteNodeName) return true;
          final id = '${node.attrs['noteId'] ?? ''}';
          final mapped = mapping.mapResult(pos);
          if (!mapped.deleted &&
              '${newState.doc.nodeAt(mapped.pos)?.attrs['noteId']}' == id) {
            preferred[id] = mapped.pos;
          }
          return true;
        });

        final tr = newState.tr;
        var next = int.parse(officeNextFootnoteId(newState.doc));
        var nextEnd =
            int.parse(officeNextFootnoteId(newState.doc, endnote: true).substring(1));
        final used = <String>{};
        newState.doc.descendants((node, pos, parent, index) {
          if (node.type.name != officeFootnoteNodeName) return true;
          final id = '${node.attrs['noteId'] ?? ''}';
          final keeps = id.isNotEmpty &&
              id != 'null' &&
              (!preferred.containsKey(id) || preferred[id] == pos) &&
              used.add(id);
          if (!keeps) {
            final fresh =
                officeIsEndnote(node) ? 'e${nextEnd++}' : '${next++}';
            used.add(fresh);
            tr.setNodeAttribute(pos, 'noteId', fresh);
          }
          return false;
        });
        return tr.docChanged ? tr : null;
      },
    ));
