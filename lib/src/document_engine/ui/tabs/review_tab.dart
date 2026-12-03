/// Aba Revisão: o grupo Comentários do Word (Novo Comentário, Excluir,
/// Anterior, Próximo e Mostrar Comentários).
library;

import '../../../platform/dom.dart';
import '../comments.dart';
import '../menu.dart';
import '../ribbon.dart';

List<DomElement> buildReviewTab(RibbonContext ctx) {
  final c = ctx.controller;
  final kit = ctx.kit;
  final newComment = kit.button('Novo Comentário',
      'Novo Comentário (Ctrl+Alt+M)', () => officeInsertComment(c),
      icon: 'comment-add',
      extraClass: 'dq-office-btn-labeled dq-office-comment-insert');
  final delete = menuButton(
      c,
      'Excluir',
      'Excluir Comentário',
      'review:delete',
      () => [
            OfficeMenuEntry(
                label: 'Excluir',
                enabled: officeCommentAtSelection(c) != null,
                onSelect: () {
                  final current = officeCommentAtSelection(c);
                  if (current != null) {
                    officeDeleteComment(c, current.commentId);
                  }
                }),
            OfficeMenuEntry(
                label: 'Excluir Todos os Comentários do Documento',
                enabled: officeCommentList(c).isNotEmpty,
                onSelect: () => officeDeleteAllComments(c)),
          ],
      icon: 'comment-delete',
      showLabel: true,
      extraClass: 'dq-office-menuwrap-labeled');
  final previous = kit.button('Anterior', 'Comentário anterior',
      () => officeGoToComment(c, forward: false),
      icon: 'comment-previous',
      extraClass: 'dq-office-btn-labeled dq-office-btn-small');
  final next = kit.button('Próximo', 'Próximo comentário',
      () => officeGoToComment(c),
      icon: 'comment-next',
      extraClass: 'dq-office-btn-labeled dq-office-btn-small');
  final show = kit.button('Mostrar Comentários', 'Mostrar Comentários',
      () => officeCommentsPane(c).toggle(),
      icon: 'comment-show',
      extraClass: 'dq-office-btn-labeled dq-office-comments-toggle');
  ctx.registerRefresh(() {
    final blocked = !c.viewReady ||
        c.headerFooter.isActive ||
        c.textBoxSession.isActive ||
        c.footnoteSession.isActive;
    for (final button in [newComment, previous, next]) {
      if (blocked) {
        button.setAttribute('disabled', 'disabled');
      } else {
        button.removeAttribute('disabled');
      }
    }
    show.setAttribute(
        'aria-pressed', officeCommentsPane(c).isOpen ? 'true' : 'false');
  });
  return [
    kit.group('Comentários', [
      kit.row([
        newComment,
        delete,
        kit.el('div', 'dq-office-btn-col')
          ..append(previous)
          ..append(next),
        show,
      ])
    ]),
  ];
}
