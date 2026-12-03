/// Inserir → Letra Capitular.
///
/// O modelo é o do Word, e não um atributo de "primeira letra grande": a
/// capitular é um PARÁGRAFO próprio com `w:framePr w:dropCap="drop|margin"`
/// contendo só a letra, logo antes do parágrafo que ela abre. É isso que o
/// Word grava e lê, e é o que o compositor desenha (`_dropCapOf` em
/// `layout_composer.dart`): o parágrafo da letra flutua sem consumir altura
/// e as N primeiras linhas do seguinte encurtam à direita dela.
library;

import '../model/index.dart';
import '../state/index.dart';
import 'controller.dart';
import 'dialogs/dialog.dart';

/// `drop` (Capitular), `margin` (Na Margem) ou null (Nenhuma).
typedef OfficeDropCapKind = String?;

({int pos, PMNode node})? _paragraphAt(EditorState state, int pos) {
  final resolved = state.doc.resolve(pos);
  for (var depth = resolved.depth; depth > 0; depth--) {
    final node = resolved.node(depth);
    if (node.isTextblock) return (pos: resolved.before(depth), node: node);
  }
  return null;
}

Map<String, Object?>? _frameOf(PMNode paragraph) {
  final word = paragraph.attrs['word'];
  if (word is! Map) return null;
  final frame = word['framePr'];
  if (frame is! Map) return null;
  final kind = frame['dropCap'];
  return kind == 'drop' || kind == 'margin'
      ? Map<String, Object?>.from(frame)
      : null;
}

/// O parágrafo da capitular do parágrafo do cursor (ele mesmo, ou o
/// anterior), com a posição.
({int pos, PMNode node})? officeDropCapAt(OfficeWordController c) {
  final state = c.activeView.state;
  final current = _paragraphAt(state, state.selection.from);
  if (current == null) return null;
  if (_frameOf(current.node) != null) return current;
  if (current.pos <= 0) return null;
  final before = state.doc.resolve(current.pos);
  final previous = before.nodeBefore;
  if (previous != null && _frameOf(previous) != null) {
    return (pos: current.pos - previous.nodeSize, node: previous);
  }
  return null;
}

/// O tipo de capitular do parágrafo do cursor.
OfficeDropCapKind officeDropCapKind(OfficeWordController c) {
  final cap = officeDropCapAt(c);
  return cap == null ? null : _frameOf(cap.node)!['dropCap'] as String?;
}

double _sizeOf(PMNode text, double fallback) {
  for (final mark in text.marks) {
    if (mark.type.name != 'size') continue;
    final match =
        RegExp(r'^([\d.]+)(pt|px)?$').firstMatch('${mark.attrs['value']}');
    final value = double.tryParse(match?.group(1) ?? '');
    if (value != null) return match!.group(2) == 'px' ? value * .75 : value;
  }
  return fallback;
}

/// Aplica (ou remove, com [kind] null) a letra capitular no parágrafo do
/// cursor. [lines] é "Linhas a capitular", [distanceTwips] a "Distância do
/// texto" e [font] a fonte da letra (null mantém a do texto).
void officeSetDropCap(
  OfficeWordController c,
  OfficeDropCapKind kind, {
  int lines = 3,
  int distanceTwips = 0,
  String? font,
}) {
  c.syncSelection();
  final view = c.activeView;
  final state = view.state;
  final schema = state.schema;
  final existing = officeDropCapAt(c);

  if (existing != null) {
    final capPos = existing.pos;
    final cap = existing.node;
    final nextPos = capPos + cap.nodeSize;
    final next = state.doc.nodeAt(nextPos);
    if (kind == null) {
      // Nenhuma: a letra volta ao início do parágrafo, no tamanho dele.
      final tr = state.tr;
      if (next != null && next.isTextblock) {
        final letters = <PMNode>[];
        cap.content.forEach((child, _, __) {
          letters.add(child.isText
              ? schema.text(
                  child.text!,
                  child.marks
                      .where((m) =>
                          m.type.name != 'size' && m.type.name != 'font')
                      .toList())
              : child);
        });
        tr.insert(nextPos + 1, Fragment.fromArray(letters));
      }
      tr.delete(capPos, nextPos);
      view.dispatch(tr);
      return;
    }
    final word = Map<String, Object?>.from(cap.attrs['word'] as Map);
    word['framePr'] = {
      ...?(word['framePr'] as Map?)?.cast<String, Object?>(),
      'dropCap': kind,
      'lines': lines,
      'hSpaceTwips': distanceTwips,
      'xml': null,
    };
    final tr = state.tr
      ..setNodeMarkup(capPos, null, {
        ...cap.attrs,
        'word': word,
        'style': _capStyle(cap.attrs['style'], lines, _bodySize(next)),
      });
    if (font != null && schema.marks['font'] != null) {
      tr.addMark(capPos + 1, capPos + cap.nodeSize - 1,
          schema.marks['font']!.create({'value': font}));
    }
    view.dispatch(tr);
    return;
  }

  if (kind == null) return;
  final target = _paragraphAt(state, state.selection.from);
  if (target == null) return;
  final paragraph = target.node;
  // A primeira LETRA do parágrafo (espaços iniciais ficam no texto).
  PMNode? first;
  var offset = 0;
  var found = -1;
  paragraph.content.forEach((child, childOffset, _) {
    if (found >= 0 || !child.isText) return;
    final text = child.text!;
    final index = text.indexOf(RegExp(r'\S'));
    if (index < 0) return;
    first = child;
    offset = childOffset + index;
    found = index;
  });
  if (first == null) return;
  final letter = String.fromCharCode(first!.text!.runes.elementAt(found));
  final bodySize = _sizeOf(first!, 11);
  final lineHeightPt = bodySize * 1.15;
  final capSize = (lines * lineHeightPt * .92 * 2).round() / 2;
  final marks = [
    ...first!.marks.where((m) => m.type.name != 'size' && m.type.name != 'font'),
    if (schema.marks['size'] != null)
      schema.marks['size']!.create({'value': '${_trim(capSize)}pt'}),
    if (font != null && schema.marks['font'] != null)
      schema.marks['font']!.create({'value': font}),
  ];
  final cap = schema.node(
    paragraph.type.name == 'paragraph' ? 'paragraph' : 'paragraph',
    {
      'word': {
        'framePr': {
          'dropCap': kind,
          'lines': lines,
          'hSpaceTwips': distanceTwips,
        },
        'keepNext': true,
      },
      'style': _capStyle(null, lines, bodySize),
    },
    schema.text(letter, marks),
  );
  final start = target.pos + 1 + offset;
  final tr = state.tr
    ..delete(start, start + letter.length)
    ..insert(target.pos, cap);
  // O cursor continua no texto (agora sem a letra), como no Word.
  final caret = tr.mapping.map(state.selection.from);
  tr.setSelection(TextSelection.create(tr.doc, caret.clamp(0, tr.doc.content.size)));
  view.dispatch(tr);
}

double _bodySize(PMNode? paragraph) {
  var size = 11.0;
  var done = false;
  paragraph?.descendants((child, _, __, ___) {
    if (done) return false;
    if (child.isText) {
      size = _sizeOf(child, 11);
      done = true;
    }
    return !done;
  });
  return size;
}

/// Entrelinha EXATA de N linhas do corpo, sem espaço antes/depois: é o que
/// faz a letra ocupar a mesma faixa vertical das linhas que ela abre.
Map<String, Object?> _capStyle(Object? current, int lines, double bodySize) => {
      ...?(current as Map?)?.cast<String, Object?>(),
      'spaceBeforeTwips': 0,
      'spaceAfterTwips': 0,
      'lineTwips': (lines * bodySize * 1.15 * 20).round(),
      'lineRule': 'exact',
    };

String _trim(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

/// O diálogo "Letra Capitular" do Word: Posição, Fonte, Linhas a capitular e
/// Distância do texto (cm).
void openDropCapDialog(OfficeWordController c) {
  final cap = officeDropCapAt(c);
  final frame = cap == null ? null : _frameOf(cap.node);
  final dialog = OfficeDialog(
    controller: c,
    title: 'Letra Capitular',
    initialField: 'position',
    fields: [
      OfficeDialogField(
        key: 'position',
        label: 'Posição',
        kind: 'select',
        value: switch (frame?['dropCap']) {
          'margin' => 'Na margem',
          _ => 'Capitular',
        },
        options: const ['Nenhuma', 'Capitular', 'Na margem'],
      ),
      OfficeDialogField(
        key: 'font',
        label: 'Fonte',
        kind: 'text',
        value: '',
      ),
      OfficeDialogField(
        key: 'lines',
        label: 'Linhas a capitular',
        kind: 'number',
        value: '${frame?['lines'] ?? 3}',
        min: '1',
        max: '10',
        step: '1',
      ),
      OfficeDialogField(
        key: 'distance',
        label: 'Distância do texto (cm)',
        kind: 'number',
        value: ((frame?['hSpaceTwips'] as num? ?? 0) / 567).toStringAsFixed(1),
        min: '0',
        max: '5',
        step: '0.1',
      ),
    ],
    validate: (values) {
      final lines = int.tryParse(values['lines'] ?? '');
      if (lines == null || lines < 1 || lines > 10) {
        return 'Linhas a capitular: informe um número entre 1 e 10.';
      }
      final distance =
          double.tryParse((values['distance'] ?? '').replaceAll(',', '.'));
      if (distance == null || distance < 0) {
        return 'Distância do texto: informe um valor em centímetros.';
      }
      return null;
    },
    onApply: (values) {
      final position = switch (values['position']) {
        'Nenhuma' => 'none',
        'Na margem' => 'margin',
        _ => 'drop',
      };
      final font = (values['font'] ?? '').trim();
      officeSetDropCap(
        c,
        position == 'none' ? null : position,
        lines: int.parse(values['lines']!),
        distanceTwips: (double.parse(values['distance']!.replaceAll(',', '.')) *
                567)
            .round(),
        font: font.isEmpty ? null : font,
      );
    },
  );
  dialog.open();
}
