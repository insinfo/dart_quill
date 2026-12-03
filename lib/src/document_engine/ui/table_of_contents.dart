library;

import '../../office/ce_xml.dart';
import '../history/history.dart' show closeHistory;
import '../model/index.dart';
import '../office/style_catalog.dart';
import '../state/index.dart';
import 'controller.dart';
import 'dialogs/dialog.dart';

final _rangesByDocument = Expando<List<OfficeTocRange>>();

class OfficeTocOptions {
  const OfficeTocOptions(
      {this.levels = 3,
      this.pageNumbers = true,
      this.rightAligned = true,
      this.leader = 'dot',
      this.tabPositionTwips});
  final int levels;
  final bool pageNumbers, rightAligned;
  final String leader;
  final int? tabPositionTwips;
}

class OfficeTocRange {
  const OfficeTocRange(this.from, this.to, this.options,
      {this.titleFrom, this.id});
  final int from, to;
  final int? titleFrom;
  final String? id;
  final OfficeTocOptions options;
}

XmlElement? _xml(PMNode node) {
  final insert = node.attrs['insert'];
  if (node.type.name != 'opaqueInline' ||
      insert is! Map ||
      insert['officeXml'] is! String) return null;
  try {
    return XmlDocument.parse(insert['officeXml'] as String).rootElement;
  } catch (_) {
    return null;
  }
}

String? _marker(PMNode node) {
  final insert = node.attrs['insert'];
  return insert is Map ? insert['fieldMarker'] as String? : null;
}

String _instruction(PMNode node) => _xml(node)?.text ?? '';

Map? _tocControl(PMNode node) {
  final word = node.attrs['word'];
  return word is Map && word['tocControl'] is Map
      ? word['tocControl'] as Map
      : null;
}

/// Campos TOC reais, inclusive campos que atravessam vários parágrafos.
/// O conteúdo em cache continua editável e preservado no DOCX.
List<OfficeTocRange> officeTableOfContents(PMNode doc) {
  return _rangesByDocument[doc] ??= _scanTocRanges(doc);
}

List<OfficeTocRange> _scanTocRanges(PMNode doc) {
  final result = <OfficeTocRange>[];
  final stack = <({int from, StringBuffer instruction})>[];
  var pos = 0;
  for (var i = 0; i < doc.childCount; i++) {
    final block = doc.child(i);
    if (block.isTextblock) {
      for (var j = 0; j < block.childCount; j++) {
        final node = block.child(j);
        switch (_marker(node)) {
          case 'begin':
            stack.add((from: pos, instruction: StringBuffer()));
          case 'instruction':
            if (stack.isNotEmpty)
              stack.last.instruction.write(_instruction(node));
          case 'end':
            if (stack.isEmpty) continue;
            final field = stack.removeLast();
            final code = field.instruction.toString();
            if (!RegExp(r'^\s*TOC\b', caseSensitive: false).hasMatch(code))
              continue;
            final levels = RegExp(r'\\o\s+"1-(\d+)"').firstMatch(code);
            final first = doc.nodeAt(field.from)!;
            final style = first.attrs['style'];
            final tabs = style is Map ? style['tabs'] : null;
            final tab = tabs is List && tabs.isNotEmpty && tabs.first is Map
                ? tabs.first as Map
                : const {};
            final previous = doc.resolve(field.from).nodeBefore;
            String? titleId;
            if (previous != null) {
              for (var n = 0; n < previous.childCount; n++) {
                final name = _xml(previous.child(n))?.getAttribute('w:name');
                if (name != null && name.startsWith('_DqTocTitle'))
                  titleId = name;
              }
            }
            final control = _tocControl(first);
            int? titleFrom =
                titleId == null ? null : field.from - previous!.nodeSize;
            if (control != null) {
              var start = field.from;
              while (start > 0) {
                final before = doc.resolve(start).nodeBefore;
                if (before == null ||
                    _tocControl(before)?['key'] != control['key']) break;
                start -= before.nodeSize;
              }
              if (start < field.from) titleFrom = start;
            }
            result.add(OfficeTocRange(
                field.from,
                pos + block.nodeSize,
                OfficeTocOptions(
                    levels: int.tryParse(levels?.group(1) ?? '') ?? 3,
                    pageNumbers: !RegExp(r'\\n\b').hasMatch(code),
                    rightAligned: tab['val'] == 'right',
                    leader: '${tab['leader'] ?? 'none'}',
                    tabPositionTwips: (tab['posTwips'] as num?)?.toInt()),
                titleFrom: titleFrom,
                id: titleId));
        }
      }
    }
    pos += block.nodeSize;
  }
  return result;
}

void decorateOfficeToc(OfficeWordController c) {
  final ranges = officeTableOfContents(c.view.state.doc);
  for (final block in c.view.host.querySelectorAll('.dq-office-block')) {
    final pos = int.tryParse(block.getAttribute('data-doc-pos') ?? '');
    if (pos != null && ranges.any((r) => pos >= r.from && pos < r.to)) {
      block.classes.add('dq-office-toc-result');
    } else {
      block.classes.remove('dq-office-toc-result');
    }
  }
}

OfficeTocRange? officeCurrentToc(OfficeWordController c,
    {bool atSelectionOnly = false}) {
  if (c.headerFooter.isActive || c.textBoxSession.isActive) return null;
  final ranges = officeTableOfContents(c.view.state.doc);
  final pos = c.view.state.selection.from;
  return ranges.where((r) => pos >= r.from && pos < r.to).firstOrNull ??
      (!atSelectionOnly && ranges.length == 1 ? ranges.first : null);
}

PMNode _opaque(Schema schema, String qname, String xml,
        {String? marker, String? command}) =>
    schema.node('opaqueInline', {
      'insert': {
        'qname': qname,
        'officeXml': xml,
        if (marker != null) 'runContent': true,
        if (marker != null) 'fieldMarker': marker,
        if (command != null) 'fieldCommand': command
      }
    });

List<PMNode> _begin(Schema schema, String code) => [
      _opaque(schema, 'w:fldChar', '<w:fldChar w:fldCharType="begin"/>',
          marker: 'begin'),
      _opaque(schema, 'w:instrText',
          '<w:instrText xml:space="preserve"> ${XmlEscape.text(code)} </w:instrText>',
          marker: 'instruction'),
      _opaque(schema, 'w:fldChar', '<w:fldChar w:fldCharType="separate"/>',
          marker: 'separate', command: code.trim().split(' ').first),
    ];
PMNode _end(Schema schema) =>
    _opaque(schema, 'w:fldChar', '<w:fldChar w:fldCharType="end"/>',
        marker: 'end');

/// Direct paragraph outline levels override the structural heading type.
/// OOXML level 9 means body text, even for a style derived from a heading.
int officeOutlineLevelOf(PMNode node) {
  final word = node.attrs['word'];
  final outline = word is Map ? word['outlineLvl'] : null;
  if (outline is num) {
    final value = outline.toInt();
    return value >= 0 && value < 9 ? value + 1 : 0;
  }
  return node.type.name == 'heading'
      ? (node.attrs['level'] as num? ?? 1).toInt() : 0;
}

typedef _Heading = ({PMNode node, int pos, int level, String? bookmark});
List<_Heading> _headings(PMNode doc, int levels) {
  final ranges = officeTableOfContents(doc);
  final result = <_Heading>[];
  doc.descendants((node, pos, parent, index) {
    if (node.type.name == 'table' || node.type.name == 'textBox') return false;
    if (ranges.any((r) => pos >= r.from && pos < r.to)) return false;
    if (!node.isTextblock) return true;
    final level = officeOutlineLevelOf(node);
    if (level == 0) return false;
    if (node.textContent.trim().isEmpty) return false;
    if (level > levels) return false;
    String? bookmark;
    for (var i = 0; i < node.childCount; i++) {
      final xml = _xml(node.child(i));
      final name = xml?.getAttribute('w:name');
      if (name != null && name.startsWith('_TocDq')) bookmark = name;
    }
    result.add((node: node, pos: pos, level: level, bookmark: bookmark));
    return false;
  });
  return result;
}

int _nextBookmarkId(PMNode doc) {
  var next = 1;
  doc.descendants((node, pos, parent, index) {
    final id = int.tryParse(_xml(node)?.getAttribute('w:id') ?? '');
    if (id != null && id >= next) next = id + 1;
    return true;
  });
  return next;
}

void _bookmarkHeadings(Transaction tr, Schema schema, int levels) {
  var next = _nextBookmarkId(tr.doc);
  for (final h in _headings(tr.doc, levels).reversed) {
    if (h.bookmark != null) continue;
    final id = next++;
    tr.insert(h.pos + 1 + h.node.content.size,
        _opaque(schema, 'w:bookmarkEnd', '<w:bookmarkEnd w:id="$id"/>'));
    tr.insert(
        h.pos + 1,
        _opaque(schema, 'w:bookmarkStart',
            '<w:bookmarkStart w:id="$id" w:name="_TocDq$id"/>'));
  }
}

List<PMNode> _entries(
    OfficeWordController c, PMNode doc, OfficeTocOptions options,
    {Map? control}) {
  final schema = c.schema;
  final headings = _headings(doc, options.levels);
  final levelStyles = <int, OfficeStyleDefinition>{};
  for (final definition
      in c.styleCatalog?.paragraphStyles ?? const <OfficeStyleDefinition>[]) {
    for (final label in [definition.id, definition.name]) {
      final match =
          RegExp(r'^(?:toc|sum[aá]rio)\s*([1-9])$', caseSensitive: false)
              .firstMatch(label.trim());
      if (match != null) {
        levelStyles.putIfAbsent(int.parse(match.group(1)!), () => definition);
        break;
      }
    }
  }
  final code =
      'TOC \\o "1-${options.levels}" \\h \\z \\u${options.pageNumbers ? '' : ' \\n'}';
  final width = c.pageSetup.widthTwips -
      c.pageSetup.marginLeftTwips -
      c.pageSetup.marginRightTwips;
  Map<String, Object?> paragraphStyle(int level) => {
        'indentTwips': (level - 1) * 220,
        'spaceAfterTwips': 0,
        'tabs': [
          {
            'posTwips': options.tabPositionTwips ?? width,
            'val': options.rightAligned ? 'right' : 'left',
            'leader': options.leader
          }
        ],
      };
  Map<String, Object?> paragraphAttrs(int level) {
    final definition = levelStyles[level];
    return {
      'style': {
        ...paragraphStyle(level),
        ...?definition?.formatting.toBlockStyle(),
        if (definition != null) 'wordStyleId': definition.id,
      },
      if (definition != null || control != null)
        'word': {
          if (definition != null) 'styleId': definition.id,
          if (control != null) 'tocControl': control,
        },
    };
  }

  List<Mark> entryMarks(int level, Mark link) {
    final preview = levelStyles[level]?.preview;
    return [
      if (preview?.italic == true) schema.marks['italic']!.create(),
      if (preview?.underline == true) schema.marks['underline']!.create(),
      if (preview?.color != null)
        schema.marks['color']!.create({'value': preview!.color}),
      link,
    ];
  }

  final result = <PMNode>[];
  for (var i = 0; i < headings.length; i++) {
    final h = headings[i];
    final name = h.bookmark!;
    final link = schema.marks['link']!.create({'href': '#$name'});
    final marks = entryMarks(h.level, link);
    final style = h.node.attrs['style'];
    final marker = style is Map ? style['marker'] : null;
    final label =
        '${marker == null ? '' : '$marker '}${h.node.textContent.trim()}';
    result.add(schema.node(
        'paragraph',
        paragraphAttrs(h.level),
        Fragment.from([
          if (i == 0) ..._begin(schema, code),
          schema.text(label.isEmpty ? '(Sem título)' : label, marks),
          if (options.pageNumbers) ...[
            schema.text(options.rightAligned ? '\t' : ' '),
            ..._begin(schema, 'PAGEREF $name \\h'),
            schema.text('1', marks),
            _end(schema),
          ],
          if (i == headings.length - 1) _end(schema),
        ])));
  }
  if (result.isEmpty) {
    result.add(schema.node(
        'paragraph',
        paragraphAttrs(1),
        Fragment.from([
          ..._begin(schema, code),
          schema.text('Nenhuma entrada de sumário foi encontrada.'),
          _end(schema),
        ])));
  }
  return result;
}

/// Recalcula apenas caches PAGEREF dentro do TOC, sem mudar seus títulos.
/// A composição é repetida porque o próprio sumário desloca os títulos.
void _resolvePageNumbers(OfficeWordController c, Transaction tr, int tocFrom) {
  for (var pass = 0; pass < 10; pass++) {
    final graph = c.view.previewDocument(tr.doc);
    final pages = <String, int>{};
    tr.doc.descendants((node, pos, parent, index) {
      final name = _xml(node)?.getAttribute('w:name');
      if (name != null) pages[name] = graph.positionMap.pageOf(pos) + 1;
      return true;
    });
    final replacements =
        <({int from, int to, String text, List<Mark> marks})>[];
    final ranges =
        officeTableOfContents(tr.doc).where((r) => r.from == tocFrom);
    tr.doc.descendants((node, pos, parent, index) {
      if (!node.isTextblock || !ranges.any((r) => pos >= r.from && pos < r.to))
        return true;
      final fields = <({StringBuffer code, int? from})>[];
      var offset = pos + 1;
      for (var i = 0; i < node.childCount; i++) {
        final child = node.child(i);
        switch (_marker(child)) {
          case 'begin':
            fields.add((code: StringBuffer(), from: null));
          case 'instruction':
            if (fields.isNotEmpty) fields.last.code.write(_instruction(child));
          case 'separate':
            if (fields.isNotEmpty)
              fields[fields.length - 1] =
                  (code: fields.last.code, from: offset + 1);
          case 'end':
            if (fields.isNotEmpty) {
              final field = fields.removeLast();
              final match = RegExp(r'^\s*PAGEREF\s+(\S+)', caseSensitive: false)
                  .firstMatch(field.code.toString());
              if (match != null && field.from != null) {
                final name = match.group(1)!.replaceAll('"', '');
                final value =
                    pages[name]?.toString() ?? 'Erro! Indicador não definido.';
                final from = field.from!;
                if (tr.doc.textBetween(from, offset) != value) {
                  final marks =
                      tr.doc.resolve(from).nodeAfter?.marks ?? const <Mark>[];
                  replacements
                      .add((from: from, to: offset, text: value, marks: marks));
                }
              }
            }
        }
        offset += child.nodeSize;
      }
      return false;
    });
    if (replacements.isEmpty) return;
    for (final r in replacements.reversed) {
      tr.replaceWith(r.from, r.to, c.schema.text(r.text, r.marks));
    }
  }
}

bool insertOfficeToc(OfficeWordController c,
    {OfficeTocOptions options = const OfficeTocOptions()}) {
  if (c.headerFooter.isActive || c.textBoxSession.isActive) return false;
  c.syncSelection();
  final tr = closeHistory(c.view.state.tr);
  final existing = officeCurrentToc(c, atSelectionOnly: true);
  final control =
      existing == null ? null : _tocControl(tr.doc.nodeAt(existing.from)!);
  if (existing != null) {
    tr.setSelection(TextSelection.create(tr.doc,
        existing.titleFrom ?? existing.from, _controlEnd(tr.doc, existing)));
  }
  final id = _nextBookmarkId(tr.doc);
  final titleId = '_DqTocTitle$id';
  final title = c.schema.node(
      'paragraph',
      control == null
          ? null
          : {
              'word': {'tocControl': control}
            },
      Fragment.from([
        _opaque(c.schema, 'w:bookmarkStart',
            '<w:bookmarkStart w:id="$id" w:name="$titleId"/>'),
        c.schema.text('Sumário', [
          c.schema.marks['bold']!.create(),
          c.schema.marks['size']!.create({'value': '16pt'})
        ]),
        _opaque(c.schema, 'w:bookmarkEnd', '<w:bookmarkEnd w:id="$id"/>'),
      ]));
  final empty =
      c.schema.node('doc', null, Fragment.from([c.schema.node('paragraph')]));
  tr.replaceSelection(Slice(
      Fragment.from([title, ..._entries(c, empty, options, control: control)]),
      0,
      0));
  _bookmarkHeadings(tr, c.schema, options.levels.clamp(1, 9));
  final range =
      officeTableOfContents(tr.doc).firstWhere((r) => r.id == titleId);
  tr.replaceWith(range.from, range.to,
      Fragment.from(_entries(c, tr.doc, options, control: control)));
  _resolvePageNumbers(c, tr, range.from);
  c.view.dispatch(tr);
  c.view.focus();
  c.revealSelection();
  return true;
}

bool updateOfficeToc(OfficeWordController c, {bool pageNumbersOnly = false}) {
  c.syncSelection();
  final range = officeCurrentToc(c);
  if (range == null) return false;
  final tr = closeHistory(c.view.state.tr);
  final control = _tocControl(tr.doc.nodeAt(range.from)!);
  var from = range.from;
  if (!pageNumbersOnly) {
    _bookmarkHeadings(tr, c.schema, range.options.levels);
    from = tr.mapping.map(range.from);
    final to = tr.mapping.map(range.to);
    tr.replaceWith(from, to,
        Fragment.from(_entries(c, tr.doc, range.options, control: control)));
  }
  _resolvePageNumbers(c, tr, from);
  c.view.dispatch(tr);
  return true;
}

bool removeOfficeToc(OfficeWordController c) {
  c.syncSelection();
  final range = officeCurrentToc(c);
  if (range == null) return false;
  c.view.dispatch(closeHistory(c.view.state.tr)
    ..deleteRange(
        range.titleFrom ?? range.from, _controlEnd(c.view.state.doc, range)));
  return true;
}

int _controlEnd(PMNode doc, OfficeTocRange range) {
  final control = _tocControl(doc.nodeAt(range.from)!);
  var end = range.to;
  if (control != null) {
    while (end < doc.content.size) {
      final after = doc.nodeAt(end);
      if (after == null || _tocControl(after)?['key'] != control['key']) break;
      end += after.nodeSize;
    }
  }
  return end;
}

void openUpdateTocDialog(OfficeWordController c) {
  if (officeCurrentToc(c) == null) return;
  OfficeDialog(
      controller: c,
      title: 'Atualizar Sumário',
      initialField: 'pagesOnly',
      fields: const [
        OfficeDialogField(
            key: 'pagesOnly',
            label: 'Atualizar apenas os números de página',
            kind: 'radio',
            radioGroup: 'toc-update',
            value: 'true'),
        OfficeDialogField(
            key: 'entire',
            label: 'Atualizar o sumário inteiro',
            kind: 'radio',
            radioGroup: 'toc-update'),
      ],
      onApply: (values) => updateOfficeToc(c,
          pageNumbersOnly: values['pagesOnly'] == 'true')).open();
}

void openCustomTocDialog(OfficeWordController c) {
  OfficeDialog(
      controller: c,
      title: 'Sumário',
      initialField: 'levels',
      fields: const [
        OfficeDialogField(
            key: 'pages',
            label: 'Mostrar números de página',
            kind: 'check',
            value: 'true'),
        OfficeDialogField(
            key: 'right',
            label: 'Alinhar números de página à direita',
            kind: 'check',
            value: 'true'),
        OfficeDialogField(
            key: 'leader',
            label: 'Preenchimento:',
            kind: 'select',
            value: 'Pontos',
            options: ['Nenhum', 'Pontos', 'Traços']),
        OfficeDialogField(
            key: 'levels',
            label: 'Mostrar níveis:',
            kind: 'number',
            value: '3',
            min: '1',
            max: '9',
            step: '1'),
      ],
      onApply: (values) => insertOfficeToc(c,
          options: OfficeTocOptions(
            levels: (int.tryParse(values['levels'] ?? '') ?? 3).clamp(1, 9),
            pageNumbers: values['pages'] == 'true',
            rightAligned: values['right'] == 'true',
            leader: switch (values['leader']) {
              'Pontos' => 'dot',
              'Traços' => 'hyphen',
              _ => 'none'
            },
          ))).open();
}

bool followOfficeBookmark(OfficeWordController c, String href) {
  if (!href.startsWith('#')) return false;
  int? target;
  c.view.state.doc.descendants((node, pos, parent, index) {
    if (_xml(node)?.getAttribute('w:name') == href.substring(1))
      target = pos + 1;
    return true;
  });
  if (target == null) return false;
  c.textBoxSession.exit();
  c.headerFooter.exit();
  c.view.dispatch(c.view.state.tr
    ..setSelection(Selection.near(c.view.state.doc.resolve(target!))));
  c.view.focus();
  c.revealSelection();
  return true;
}
