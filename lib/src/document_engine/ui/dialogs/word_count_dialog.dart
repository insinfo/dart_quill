/// Estatísticas do documento ou da seleção, sem alterar o conteúdo.
library;

import '../../layout/page_graph.dart';
import '../../model/index.dart';
import '../../state/index.dart';
import '../controller.dart';
import 'dialog.dart';

class OfficeWordStatistics {
  const OfficeWordStatistics(
      {required this.words,
      required this.characters,
      required this.charactersWithSpaces,
      required this.paragraphs,
      required this.lines,
      required this.pages});
  final int words, characters, charactersWithSpaces, paragraphs, lines, pages;
  Map<String, int> get values => {
        'pages': pages,
        'words': words,
        'characters': characters,
        'charactersWithSpaces': charactersWithSpaces,
        'paragraphs': paragraphs,
        'lines': lines,
      };
}

OfficeWordStatistics officeWordStatistics(OfficeWordController controller,
    {bool includeTextBoxes = true}) {
  final active = controller.activeView;
  final selection = active.state.selection;
  final selected = !selection.empty &&
      !(selection is NodeSelection && selection.node.type.name == 'image');
  final view = selected ? active : controller.view;
  final selectedBox =
      selection is NodeSelection && selection.node.type.name == 'textBox'
          ? selection.node
          : null;
  final doc = selectedBox != null
      ? (includeTextBoxes
          ? _boxDocument(controller, selectedBox)
          : view.state.doc.type.create())
      : selected
          ? view.state.doc.type.create(null, selection is CellSelection
              ? Fragment.from([
                  for (final range in selection.ranges)
                    ...view.state.doc.slice(range.fromRes.pos, range.toRes.pos, true)
                        .content.content,
                ])
              : selection.content().content)
          : view.state.doc;
  final text = StringBuffer();
  var paragraphs = 0;
  void collect(PMNode current) {
    text.writeln(current.textBetween(0, current.content.size,
        blockSeparator: '\n',
        leafText: (node) => switch (node.type.name) {
              'hardBreak' => '\n',
              'tab' => '\t',
              _ => '\n',
            }));
    current.descendants((node, pos, parent, index) {
      if (node.isTextblock) paragraphs++;
      if (includeTextBoxes && node.type.name == 'textBox') {
        collect(_boxDocument(controller, node));
      }
      return true;
    });
  }

  collect(doc);
  final source = text.toString();
  final charactersWithSpaces =
      source.replaceAll(RegExp(r'[\r\n]'), '').runes.length;
  final characters = source.replaceAll(RegExp(r'\s'), '').runes.length;
  bool overlapsSelection(int start, int end) => !selected ||
      selection.ranges.any((range) => start < range.toRes.pos &&
          (end > range.fromRes.pos ||
              (start == end && start >= range.fromRes.pos)));
  bool selectedPosition(int position) => !selected ||
      selection.ranges.any((range) => position >= range.fromRes.pos &&
          position < range.toRes.pos);
  var lines = 0;
  final pages = <int>{};
  void countBlock(BlockFragment block, int pageIndex) {
    for (final line in block.lines) {
      final start = block.docPos + line.charStart;
      final end = block.docPos + line.charEnd;
      if (!overlapsSelection(start, end)) {
        continue;
      }
      if (selectedBox == null) lines++;
      pages.add(pageIndex);
      if (includeTextBoxes) {
        for (final segment in line.segments) {
          final box = segment.textBox;
          // Imagem ancorada não tem linhas de texto.
          if (box == null || box.isImage) continue;
          final position = block.docPos + box.charStartInBlock;
          if (!selectedPosition(position)) continue;
          lines += box.contentBlocks.isEmpty
              ? box.text.split('\n').length
              : box.contentBlocks
                  .fold<int>(0, (sum, b) => sum + b.lines.length);
        }
      }
    }
  }

  void countTable(TableFragment table, int pageIndex) {
    for (final row in table.rows.where((row) => !row.isRepeatedHeader)) {
      for (final cell in row.cells) {
        if (cell.isMergeContinuation) continue;
        for (final block in cell.blocks) {
          countBlock(block, pageIndex);
        }
        for (final nested in cell.tables) {
          countTable(nested, pageIndex);
        }
      }
    }
  }

  for (final page in view.pageGraph.pages) {
    for (final fragment in page.fragments) {
      if (fragment is BlockFragment) countBlock(fragment, page.index);
      if (fragment is TableFragment) countTable(fragment, page.index);
    }
  }
  return OfficeWordStatistics(
      words: RegExp(r'\S+').allMatches(source).length,
      characters: characters,
      charactersWithSpaces: charactersWithSpaces,
      paragraphs: paragraphs,
      lines: lines,
      pages: selected ? pages.length : view.pageGraph.pages.length);
}

PMNode _boxDocument(OfficeWordController controller, PMNode node) {
  final raw = node.attrs['textBoxDoc'];
  if (raw is Map) {
    try {
      return PMNode.fromJSON(controller.schema, raw);
    } catch (_) {}
  }
  final lines = '${node.attrs['text'] ?? ''}'.split('\n');
  return controller.schema.node(
      'doc',
      null,
      Fragment.from([
        for (final line in lines)
          controller.schema.node(
              'paragraph',
              null,
              line.isEmpty
                  ? Fragment.empty
                  : Fragment.from([controller.schema.text(line)])),
      ]));
}

void openWordCountDialog(OfficeWordController controller) {
  const labels = {
    'pages': 'Páginas',
    'words': 'Palavras',
    'characters': 'Caracteres (sem espaços)',
    'charactersWithSpaces': 'Caracteres (com espaços)',
    'paragraphs': 'Parágrafos',
    'lines': 'Linhas',
  };
  var includeBoxes = true;
  final statistics = officeWordStatistics(controller);
  late OfficeDialog dialog;
  dialog = OfficeDialog(
      controller: controller,
      title: 'Contar Palavras',
      closeOnly: true,
      fields: [
        for (final entry in statistics.values.entries)
          OfficeDialogField(
              key: entry.key,
              label: labels[entry.key]!,
              kind: 'statistic',
              value: '${entry.value}'),
        const OfficeDialogField(
            key: 'includeBoxes',
            label: 'Incluir caixas de texto',
            kind: 'check',
            value: 'true'),
      ],
      onApply: (_) {},
      onFieldChanged: (key) {
        if (key != 'includeBoxes') return;
        includeBoxes = !includeBoxes;
        final updated =
            officeWordStatistics(controller, includeTextBoxes: includeBoxes);
        for (final entry in updated.values.entries) {
          dialog.setFieldValue(entry.key, '${entry.value}');
        }
      });
  dialog.open();
}
