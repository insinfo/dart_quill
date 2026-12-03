/// Comentários no editor — API, comandos da aba Revisão e o painel
/// "Comentários".
///
/// **Modelo.** O trecho comentado fica entre os marcadores
/// `w:commentRangeStart`/`w:commentRangeEnd` (átomos `opaqueInline`) e o
/// comentário é o átomo `comment` logo depois do fim do trecho, com o texto
/// dentro (ver `layout/comments.dart`). Inserir, apagar e desfazer são
/// transações comuns do documento.
///
/// **Painel.** Como o painel de comentários do Word 365: uma coluna à
/// direita das páginas com um cartão por comentário (autor, data, texto
/// editável). Clicar no cartão seleciona o trecho; o cartão do comentário
/// em que o cursor está fica destacado.
library;

import '../../platform/dom.dart';
import '../layout/comments.dart';
import '../model/index.dart';
import '../state/index.dart';
import 'controller.dart';
import 'view_preferences.dart';

/// Um comentário do documento, como a API o expõe.
final class OfficeCommentInfo {
  const OfficeCommentInfo({
    required this.commentId,
    required this.author,
    required this.initials,
    required this.date,
    required this.text,
    required this.pos,
    required this.from,
    required this.to,
  });

  final String commentId;
  final String author;
  final String initials;

  /// `w:date` (ISO-8601), quando houver.
  final DateTime? date;

  /// Texto plano do comentário.
  final String text;

  /// Posição do átomo `comment`.
  final int pos;

  /// O trecho comentado (posições do corpo); `from == to` quando o
  /// comentário não tem intervalo (só a marca).
  final int from;
  final int to;
}

/// Os comentários do corpo, em ordem de documento.
List<OfficeCommentInfo> officeCommentList(OfficeWordController c) {
  final doc = c.view.state.doc;
  final starts = <String, int>{};
  final ends = <String, int>{};
  final atoms = <(PMNode, int)>[];
  doc.descendants((node, pos, parent, index) {
    if (node.type.name == officeCommentNodeName) {
      atoms.add((node, pos));
      return false;
    }
    final marker = officeCommentMarkerOf(node);
    if (marker != null) {
      // O trecho começa DEPOIS do marcador de início e termina ANTES do de
      // fim.
      if (marker.start) {
        starts.putIfAbsent(marker.id, () => pos + 1);
      } else {
        ends[marker.id] = pos;
      }
      return false;
    }
    return node.type.name != 'textBox' && node.type.name != 'footnote';
  });
  return [
    for (final (node, pos) in atoms)
      () {
        final id = '${node.attrs['commentId'] ?? ''}';
        final author = '${node.attrs['author'] ?? ''}';
        final from = starts[id] ?? pos;
        final to = ends[id] ?? pos;
        return OfficeCommentInfo(
          commentId: id,
          author: author,
          initials: '${node.attrs['initials'] ?? officeInitialsOf(author)}',
          date: DateTime.tryParse('${node.attrs['date'] ?? ''}'),
          text: officeCommentText(node),
          pos: pos,
          from: from <= to ? from : to,
          to: from <= to ? to : from,
        );
      }(),
  ];
}

/// Iniciais de um nome ("Maria da Silva" → "MS").
String officeInitialsOf(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty && p[0].toUpperCase() != p[0].toLowerCase())
      .where((p) => !const {'da', 'de', 'do', 'das', 'dos', 'e'}.contains(p))
      .toList();
  if (parts.isEmpty) return '';
  final first = parts.first[0];
  final last = parts.length > 1 ? parts.last[0] : '';
  return '$first$last'.toUpperCase();
}

String _isoNow() {
  final now = DateTime.now().toUtc();
  final iso = now.toIso8601String();
  // O Word grava sem frações de segundo: 2026-12-03T10:15:00Z.
  return '${iso.substring(0, 19)}Z';
}

/// Insere um comentário no trecho selecionado (Revisão → Novo Comentário,
/// Ctrl+Alt+M). Sem seleção, comenta a palavra do cursor, como o Word.
/// Devolve o `commentId`, ou null fora do corpo.
String? officeInsertComment(
  OfficeWordController c, {
  String text = '',
  String? author,
  String? initials,
  DateTime? date,
  bool openPane = true,
}) {
  if (!c.viewReady ||
      c.headerFooter.isActive ||
      c.textBoxSession.isActive ||
      c.footnoteSession.isActive) {
    return null;
  }
  final type = c.schema.nodes[officeCommentNodeName];
  if (type == null) return null;
  c.syncSelection();
  final state = c.view.state;
  var from = state.selection.from;
  var to = state.selection.to;
  if (from == to) {
    final word = _wordAround(state.doc, from);
    if (word != null) (from, to) = word;
  }
  final $from = state.doc.resolve(from);
  final $to = state.doc.resolve(to);
  if (!$from.parent.inlineContent || !$to.parent.inlineContent) return null;
  final id = officeNextCommentId(state.doc);
  final name = author ?? c.options.userName;
  final tr = state.tr;
  // Fim primeiro: inserir no início deslocaria a posição do fim.
  tr.insert(to, Fragment.fromArray([
    officeCommentRangeMarker(c.schema, id, start: false),
    type.create({
      'commentId': id,
      'author': name,
      'initials': initials ?? c.options.userInitials ?? officeInitialsOf(name),
      'date': date == null
          ? _isoNow()
          : '${date.toUtc().toIso8601String().substring(0, 19)}Z',
      'noteDoc': officeNewCommentContent(c.schema, text: text).toJSON(),
    }, null, $to.marks()),
  ]));
  tr.insert(from, officeCommentRangeMarker(c.schema, id, start: true));
  tr.setSelection(TextSelection.create(tr.doc, from + 1, to + 1));
  c.view.dispatch(tr);
  if (openPane) {
    final pane = officeCommentsPane(c);
    pane.open();
    pane.focusComment(id);
  }
  return id;
}

(int, int)? _wordAround(PMNode doc, int pos) {
  final $pos = doc.resolve(pos);
  final parent = $pos.parent;
  if (!parent.inlineContent) return null;
  final start = $pos.start();
  final text = parent.textBetween(0, parent.content.size,
      leafText: (_) => '\uFFFC');
  final offset = pos - start;
  bool isWord(int i) =>
      i >= 0 && i < text.length && RegExp(r'[\p{L}\p{N}_]', unicode: true)
          .hasMatch(text[i]);
  var a = offset, b = offset;
  while (isWord(a - 1)) {
    a--;
  }
  while (isWord(b)) {
    b++;
  }
  if (a == b) return null;
  return (start + a, start + b);
}

/// Troca o texto do comentário [commentId].
bool officeSetCommentText(OfficeWordController c, String commentId, String text) {
  final pos = _commentPos(c.view.state.doc, commentId);
  if (pos == null) return false;
  final node = c.view.state.doc.nodeAt(pos)!;
  if (officeCommentText(node) == text.trim()) return true;
  c.view.dispatch(c.view.state.tr
    ..setNodeAttribute(
        pos, 'noteDoc', officeNewCommentContent(c.schema, text: text).toJSON()));
  return true;
}

/// Apaga o comentário [commentId] (o átomo e os marcadores do trecho; o
/// texto comentado fica).
bool officeDeleteComment(OfficeWordController c, String commentId) {
  final doc = c.view.state.doc;
  final targets = <(int, int)>[];
  doc.descendants((node, pos, parent, index) {
    if (node.type.name == officeCommentNodeName &&
        '${node.attrs['commentId']}' == commentId) {
      targets.add((pos, pos + node.nodeSize));
      return false;
    }
    final marker = officeCommentMarkerOf(node);
    if (marker != null && marker.id == commentId) {
      targets.add((pos, pos + node.nodeSize));
      return false;
    }
    return true;
  });
  if (targets.isEmpty) return false;
  final tr = c.view.state.tr;
  for (final (from, to) in targets.reversed) {
    tr.delete(from, to);
  }
  c.view.dispatch(tr);
  return true;
}

/// Revisão → Excluir → Excluir Todos os Comentários do Documento.
int officeDeleteAllComments(OfficeWordController c) {
  final ids = officeCommentList(c).map((e) => e.commentId).toSet();
  final doc = c.view.state.doc;
  final targets = <(int, int)>[];
  doc.descendants((node, pos, parent, index) {
    if (node.type.name == officeCommentNodeName ||
        officeCommentMarkerOf(node) != null) {
      targets.add((pos, pos + node.nodeSize));
      return false;
    }
    return true;
  });
  if (targets.isEmpty) return 0;
  final tr = c.view.state.tr;
  for (final (from, to) in targets.reversed) {
    tr.delete(from, to);
  }
  c.view.dispatch(tr);
  return ids.length;
}

/// O comentário do cursor (o cursor dentro do trecho, ou logo antes da
/// marca).
OfficeCommentInfo? officeCommentAtSelection(OfficeWordController c) {
  if (!c.viewReady) return null;
  final selection = c.view.state.selection;
  OfficeCommentInfo? best;
  for (final comment in officeCommentList(c)) {
    final inside = selection.from >= comment.from &&
            selection.to <= comment.to + 1 ||
        selection.from == comment.pos;
    if (!inside) continue;
    // O MENOR trecho vence (comentários aninhados).
    if (best == null || comment.to - comment.from < best.to - best.from) {
      best = comment;
    }
  }
  return best;
}

/// Seleciona o trecho do comentário [commentId].
bool officeSelectComment(OfficeWordController c, String commentId) {
  final comment = officeCommentList(c)
      .where((e) => e.commentId == commentId)
      .firstOrNull;
  if (comment == null) return false;
  final doc = c.view.state.doc;
  c.view.dispatch(c.view.state.tr
    ..setSelection(comment.from < comment.to
        ? TextSelection.create(doc, comment.from, comment.to)
        : Selection.near(doc.resolve(comment.pos)))
    ..scrollIntoView());
  return true;
}

/// Revisão → Anterior/Próximo.
bool officeGoToComment(OfficeWordController c, {bool forward = true}) {
  if (!c.viewReady) return false;
  final from = c.view.state.selection.from;
  final comments = officeCommentList(c);
  final target = forward
      ? comments.where((e) => e.from > from).firstOrNull
      : comments.where((e) => e.from < from).lastOrNull;
  if (target == null) return false;
  officeSelectComment(c, target.commentId);
  final pane = officeCommentsPane(c);
  if (pane.isOpen) pane.refresh();
  c.view.focus();
  return true;
}

int? _commentPos(PMNode doc, String commentId) {
  int? found;
  doc.descendants((node, pos, parent, index) {
    if (found != null) return false;
    if (node.type.name == officeCommentNodeName &&
        '${node.attrs['commentId']}' == commentId) {
      found = pos;
    }
    return found == null;
  });
  return found;
}

final Expando<OfficeCommentsPane> _panes = Expando('officeCommentsPane');

/// O painel de comentários do editor (um por controller).
OfficeCommentsPane officeCommentsPane(OfficeWordController c) =>
    _panes[c] ??= OfficeCommentsPane(c);

/// Reacompanha o painel depois de uma mudança de estado (chamado pelo
/// refresh do editor).
void officeCommentsPaneRefresh(OfficeWordController c) {
  final pane = _panes[c];
  if (pane != null && pane.isOpen) pane.refresh();
}

/// O painel "Comentários" (à direita das páginas).
class OfficeCommentsPane {
  OfficeCommentsPane(this.controller) : _kit = OfficeDomKit(controller.adapter);

  final OfficeWordController controller;
  final OfficeDomKit _kit;
  DomElement? _root;
  DomElement? _list;
  bool isOpen = false;
  PMNode? _renderedDoc;
  String? _activeId;
  final Map<String, DomElement> _cards = {};

  void open() {
    if (isOpen) return;
    _root ??= _build();
    controller.hostElement.append(_root!);
    controller.hostElement.classes.add('dq-office-app-comments');
    isOpen = true;
    _renderedDoc = null;
    officeViewPreferences(controller).refreshLayout();
    refresh();
  }

  void close() {
    if (!isOpen) return;
    isOpen = false;
    _root?.remove();
    controller.hostElement.classes.remove('dq-office-app-comments');
    officeViewPreferences(controller).refreshLayout();
  }

  void toggle() => isOpen ? close() : open();

  DomElement _build() {
    final root = _kit.el('aside', 'dq-office-comments');
    root.setAttribute('aria-label', 'Comentários');
    final heading = _kit.el('div', 'dq-office-comments-heading');
    heading.append(_kit.el('span', 'dq-office-comments-title')
      ..appendText('Comentários'));
    heading.append(_kit.button('Novo', 'Novo Comentário (Ctrl+Alt+M)',
        () => officeInsertComment(controller),
        icon: 'comment-add', extraClass: 'dq-office-comments-new'));
    heading.append(_kit.button('×', 'Fechar Comentários', close,
        extraClass: 'dq-office-comments-close'));
    root.append(heading);
    _list = _kit.el('div', 'dq-office-comments-list');
    root.append(_list!);
    root.addEventListener('keydown', (event) {
      if (event is DomKeyboardEvent && event.key == 'Escape') {
        event.preventDefault();
        event.stopPropagation();
        controller.view.focus();
      }
    });
    return root;
  }

  /// Leva o foco ao texto do comentário [commentId] (comentário novo).
  void focusComment(String commentId) {
    refresh();
    final card = _cards[commentId];
    final input = card?.querySelector('textarea');
    if (input != null) controller.adapter.focus(input);
  }

  /// O painel ocupa a faixa entre a régua (ou o topo das páginas) e a barra
  /// de status, como o painel de navegação.
  void refreshLayout() {
    if (!isOpen) return;
    final host = controller.hostElement;
    final canvas = host.querySelector('.dq-office-canvas');
    final ruler = host.querySelector('.dq-office-ruler-wrap');
    final target =
        ruler != null && !host.classes.contains('dq-office-hide-rulers')
            ? ruler
            : canvas;
    final bounds = target == null
        ? null
        : controller.adapter.getElementBounds(target, relativeTo: host);
    final status = host.querySelector('.dq-office-statusbar');
    final statusBounds = status == null
        ? null
        : controller.adapter.getElementBounds(status, relativeTo: host);
    _root?.setAttribute(
        'style',
        'top:${bounds?['top'] ?? 134}px;'
            'bottom:${statusBounds?['height'] ?? 24}px;');
  }

  void refresh() {
    if (!isOpen || !controller.viewReady) return;
    refreshLayout();
    final doc = controller.view.state.doc;
    if (!identical(doc, _renderedDoc)) {
      _renderedDoc = doc;
      _render();
    }
    final active = officeCommentAtSelection(controller)?.commentId;
    if (active != _activeId) {
      _activeId = active;
      for (final entry in _cards.entries) {
        entry.value.setAttribute(
            'aria-current', entry.key == active ? 'true' : 'false');
      }
    }
  }

  void _render() {
    final list = _list!;
    // O cartão em edição não é recriado: recriar tiraria o foco no meio da
    // digitação.
    final focused = list.querySelector('textarea[data-editing="true"]');
    final focusedId = focused?.getAttribute('data-comment-id');
    _cards.removeWhere((id, card) => id != focusedId);
    _kit.clear(list);
    final comments = officeCommentList(controller);
    if (comments.isEmpty) {
      list.append(_kit.el('p', 'dq-office-comments-empty')
        ..appendText('Não há comentários neste documento.'));
      return;
    }
    for (final comment in comments) {
      final existing = _cards[comment.commentId];
      final card = existing ?? _card(comment);
      _cards[comment.commentId] = card;
      list.append(card);
    }
    _activeId = null;
  }

  DomElement _card(OfficeCommentInfo comment) {
    final card = _kit.el('div', 'dq-office-comment-card');
    card.setAttribute('data-comment-id', comment.commentId);
    final header = _kit.el('div', 'dq-office-comment-header');
    header.append(_kit.el('span', 'dq-office-comment-avatar')
      ..appendText(comment.initials.isEmpty ? '?' : comment.initials));
    final meta = _kit.el('div', 'dq-office-comment-meta');
    meta.append(_kit.el('span', 'dq-office-comment-author')
      ..appendText(comment.author.isEmpty ? 'Autor' : comment.author));
    if (comment.date != null) {
      meta.append(_kit.el('span', 'dq-office-comment-date')
        ..appendText(_formatDate(comment.date!)));
    }
    header.append(meta);
    header.append(_kit.button('Excluir', 'Excluir comentário',
        () => officeDeleteComment(controller, comment.commentId),
        icon: 'comment-delete', extraClass: 'dq-office-comment-delete'));
    card.append(header);

    final input = _kit.el('textarea', 'dq-office-comment-text');
    input.setAttribute('data-comment-id', comment.commentId);
    input.setAttribute('rows', '2');
    input.setAttribute('placeholder', 'Escreva um comentário');
    input.setAttribute('aria-label', 'Texto do comentário');
    input.value = comment.text;
    void commit() {
      officeSetCommentText(controller, comment.commentId, input.value);
    }

    input.addEventListener('focus', (_) {
      input.setAttribute('data-editing', 'true');
    });
    input.addEventListener('blur', (_) {
      input.removeAttribute('data-editing');
      commit();
    });
    input.addEventListener('keydown', (event) {
      if (event is! DomKeyboardEvent) return;
      // Ctrl+Enter publica, como o "Postar" do Word.
      if (event.key == 'Enter' && (event.ctrlKey || event.metaKey)) {
        event.preventDefault();
        commit();
        controller.view.focus();
      }
      event.stopPropagation();
    });
    card.append(input);
    card.addEventListener('click', (event) {
      final target = event.target;
      if (target is DomElement &&
          (target.tagName.toLowerCase() == 'textarea' ||
              target.tagName.toLowerCase() == 'button')) {
        return;
      }
      officeSelectComment(controller, comment.commentId);
    });
    return card;
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}
