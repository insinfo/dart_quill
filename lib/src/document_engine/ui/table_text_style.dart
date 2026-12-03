import '../model/index.dart';
import '../office/docx_codec.dart';
import '../office/table_style.dart';
import '../state/index.dart';
import 'table_map.dart';

Map? _map(Object? value) => value is Map ? value : null;

bool _hasProvenance(PMNode node) => node.marks.any((mark) =>
    mark.type.name == 'opaqueAttrs' &&
    _map(mark.attrs['attrs'])?['tableRunBaseline'] is Map);

/// Reproject only cells whose conditional typography changed. Mark/attribute
/// steps have empty position maps: selection, bookmarks and inline objects keep
/// their positions. The appended changes belong to the initiating undo event.
Plugin<void> officeTableTextStylePlugin() => Plugin<void>(PluginSpec<void>(
      key: PluginKey<void>('officeTableTextStyle'),
      appendTransaction: (transactions, oldState, newState) {
        if (!transactions.any((tr) => tr.docChanged)) return null;
        final unchangedTables = Set<PMNode>.identity();
        oldState.doc.descendants((node, _, __, ___) {
          if (node.type.name == 'table') unchangedTables.add(node);
          return !node.isTextblock;
        });
        final codec = OfficeDocxCodec(schema: newState.schema);
        final fixes = <MapEntry<int, PMNode>>[];
        newState.doc.descendants((table, tablePos, parent, index) {
          if (table.type.name != 'table') return !table.isTextblock;
          if (unchangedTables.contains(table)) return false;
          final word = _map(table.attrs['word']);
          final context = _map(word?['textStyleContext']);
          if (context == null) return true;
          final style = OfficeTableStyle(_map(word?['stylePresentation']) ?? {},
              word?['tableLookXml'] as String?);
          final grid = OfficeTableMap.of(newState.doc, tablePos);
          for (final cell in grid.cells) {
            var rowEnd = cell.rowEnd;
            if (_map(cell.node.attrs['word'])?['vMerge'] == 'restart') {
              while (rowEnd < grid.rows) {
                final next = grid.cellCovering(rowEnd, cell.column);
                if (next == null ||
                    !next.isMergeContinuation ||
                    next.columnSpan != cell.columnSpan) break;
                rowEnd++;
              }
            }
            final region = style.cell(
                row: cell.row,
                rowEnd: rowEnd,
                rows: grid.rows,
                column: cell.column,
                columnEnd: cell.columnEnd,
                columns: grid.columns);
            final textRegion = OfficeDocxCodec.tableTextRegion(region);
            cell.node.content.forEach((paragraph, offset, index) {
              if (!paragraph.isTextblock ||
                  !paragraph.type.attrs.containsKey('word')) return;
              final paragraphWord = _map(paragraph.attrs['word']);
              if (!style.hasTextFormatting &&
                  paragraphWord?['tableParagraphBaseline'] == null) return;
              final styleId = paragraphWord?['styleId'] ??
                  context['defaultParagraphStyleId'];
              var missing = false;
              paragraph.content.forEach((child, _, __) {
                if (child.isText && !_hasProvenance(child)) missing = true;
              });
              if (!missing &&
                  compareDeep(paragraphWord?['tableTextRegion'], textRegion) &&
                  paragraphWord?['tableParagraphStyleId'] == styleId) return;
              final projected =
                  codec.reprojectTableParagraph(paragraph, region, context);
              if (!projected.eq(paragraph)) {
                fixes.add(MapEntry(cell.pos + 1 + offset, projected));
              }
            });
          }
          return true; // Nested tables resolve their own style and grid.
        });
        if (fixes.isEmpty) return null;
        final tr = newState.tr;
        for (final fix in fixes) {
          final paragraph = fix.value;
          tr.setNodeAttribute(fix.key, 'style', paragraph.attrs['style']);
          tr.setNodeAttribute(fix.key, 'word', paragraph.attrs['word']);
          // Preserve atoms and their marks; only text typography is projected.
          paragraph.content.forEach((child, offset, index) {
            if (!child.isText) return;
            final from = fix.key + 1 + offset;
            tr.removeMark(from, from + child.nodeSize);
            for (final mark in child.marks)
              tr.addMark(from, from + child.nodeSize, mark);
          });
        }
        return tr;
      },
    ));
