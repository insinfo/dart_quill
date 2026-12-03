/// Notas de rodapé no editor — comandos, API e a edição in-place da nota.
///
/// **Modelo.** A chamada é um átomo `footnote` no corpo e o TEXTO da nota
/// viaja dentro dele (`attrs.noteDoc`). O número é a ordem da chamada no
/// documento — inserir, apagar ou mover uma nota renumera as demais sozinho,
/// e desfazer a inserção leva a nota junto.
///
/// **Edição.** Igual à caixa de texto (F9): duplo clique na nota (ou na
/// chamada) monta outra [OfficeEditorView] sobre o `noteDoc`, posicionada
/// em cima da nota projetada no pé da página. O que é digitado fica onde
/// está desenhado; ao sair, o conteúdo volta ao átomo numa transação só.
library;

import '../../platform/dom.dart';
import '../history/history.dart' show closeHistory;
import '../layout/dom_renderer.dart';
import '../layout/footnotes.dart';
import '../layout/layout_composer.dart';
import '../layout/page_graph.dart';
import '../model/index.dart';
import '../state/index.dart';
import '../view/editor_view.dart';
import '../view/extension.dart';
import 'controller.dart';

/// Uma nota do documento, como a API a expõe.
final class OfficeFootnoteInfo {
  const OfficeFootnoteInfo({
    required this.noteId,
    required this.label,
    required this.text,
    required this.pos,
    this.endnote = false,
  });

  final String noteId;

  /// Nota de FIM (texto no fim do documento, numeração própria)?
  final bool endnote;

  /// O número exibido ("3", "iv", "*"...). Vazio para marca personalizada.
  final String label;

  /// Texto plano da nota.
  final String text;

  /// Posição do átomo no documento do corpo.
  final int pos;
}

/// As notas do corpo, em ordem de documento. Por padrão só as notas de
/// RODAPÉ; com [endnotes] só as de fim; com [all] as duas.
List<OfficeFootnoteInfo> officeFootnoteList(
  OfficeWordController c, {
  bool endnotes = false,
  bool all = false,
}) {
  final doc = c.view.state.doc;
  final labels = officeFootnoteLabels(doc,
      numbering: c.footnoteNumbering, endnoteNumbering: c.endnoteNumbering);
  final result = <OfficeFootnoteInfo>[];
  doc.descendants((node, pos, parent, index) {
    if (node.type.name != officeFootnoteNodeName) return true;
    final endnote = officeIsEndnote(node);
    if (!all && endnote != endnotes) return false;
    result.add(OfficeFootnoteInfo(
      noteId: '${node.attrs['noteId']}',
      label: labels[node] ?? '',
      text: officeFootnoteText(node),
      pos: pos,
      endnote: endnote,
    ));
    return false;
  });
  return result;
}

/// As notas de FIM do corpo, em ordem de documento.
List<OfficeFootnoteInfo> officeEndnoteList(OfficeWordController c) =>
    officeFootnoteList(c, endnotes: true);

int? _footnotePos(PMNode doc, String noteId) {
  int? found;
  doc.descendants((node, pos, parent, index) {
    if (found != null) return false;
    if (node.type.name == officeFootnoteNodeName &&
        '${node.attrs['noteId']}' == noteId) {
      found = pos;
    }
    return found == null;
  });
  return found;
}

/// Insere uma nota de rodapé no cursor (Referências → Inserir Nota de
/// Rodapé, Ctrl+Alt+F). Devolve o `noteId`, ou null fora do corpo (o Word
/// também não aceita nota em cabeçalho, rodapé ou caixa de texto).
///
/// Com [enterEditing] o cursor vai para dentro da nota, como no Word.
String? officeInsertFootnote(
  OfficeWordController c, {
  String text = '',
  bool enterEditing = true,
  bool endnote = false,
}) {
  if (!c.viewReady ||
      c.headerFooter.isActive ||
      c.textBoxSession.isActive ||
      c.footnoteSession.isActive) {
    return null;
  }
  final type = c.schema.nodes[officeFootnoteNodeName];
  if (type == null) return null;
  c.syncSelection();
  final state = c.view.state;
  final noteId = officeNextFootnoteId(state.doc, endnote: endnote);
  // A chamada fica DEPOIS da seleção (o Word não substitui o texto
  // selecionado por uma nota).
  final at = state.selection.to;
  final tr = state.tr
    ..insert(
      at,
      type.create({
        'noteId': noteId,
        'kind': endnote ? officeEndnoteKind : null,
        'noteDoc':
            officeNewFootnoteContent(c.schema, text: text, endnote: endnote)
                .toJSON(),
      }, null, state.doc.resolve(at).marks()),
    );
  tr.setSelection(Selection.near(tr.doc.resolve(at + 1)));
  c.view.dispatch(tr);
  if (enterEditing) c.footnoteSession.enter(noteId);
  return noteId;
}

/// Insere uma nota de FIM no cursor (Referências → Inserir Nota de Fim,
/// Ctrl+Alt+D). O texto vai para o fim do documento, numerado à parte
/// (i, ii, iii... por padrão).
String? officeInsertEndnote(
  OfficeWordController c, {
  String text = '',
  bool enterEditing = true,
}) =>
    officeInsertFootnote(c,
        text: text, enterEditing: enterEditing, endnote: true);

/// Substitui o conteúdo da nota [noteId] (API para modelos/integração).
bool officeSetFootnoteContent(
    OfficeWordController c, String noteId, PMNode content) {
  if (content.type.name != 'doc') {
    throw ArgumentError.value(content, 'content', 'esperado um nó doc');
  }
  c.footnoteSession.flush(focus: false);
  final pos = _footnotePos(c.view.state.doc, noteId);
  if (pos == null) return false;
  c.view.dispatch(
      c.view.state.tr..setNodeAttribute(pos, 'noteDoc', content.toJSON()));
  return true;
}

/// Atalho de [officeSetFootnoteContent] para texto plano (o número da nota
/// é mantido no início).
bool officeSetFootnoteText(OfficeWordController c, String noteId, String text) =>
    officeSetFootnoteContent(
        c,
        noteId,
        officeNewFootnoteContent(c.schema,
            text: text, endnote: noteId.startsWith('e')));

/// Apaga a chamada (e com ela a nota).
bool officeDeleteFootnote(OfficeWordController c, String noteId) {
  if (c.footnoteSession.noteId == noteId) c.footnoteSession.dispose();
  final pos = _footnotePos(c.view.state.doc, noteId);
  if (pos == null) return false;
  c.view.dispatch(c.view.state.tr..delete(pos, pos + 1));
  return true;
}

/// Leva o cursor para a próxima (ou anterior) chamada de nota (de rodapé;
/// com [endnote], de fim).
bool officeGoToFootnote(OfficeWordController c,
    {bool forward = true, bool endnote = false}) {
  if (!c.viewReady) return false;
  final state = c.view.state;
  final from = state.selection.from;
  int? target;
  state.doc.descendants((node, pos, parent, index) {
    if (node.type.name != officeFootnoteNodeName) return true;
    if (officeIsEndnote(node) != endnote) return false;
    if (forward) {
      if (pos >= from && target == null) target = pos;
    } else if (pos < from - 1) {
      target = pos;
    }
    return false;
  });
  if (target == null) return false;
  c.view.dispatch(state.tr
    ..setSelection(Selection.near(state.doc.resolve(target! + 1)))
    ..scrollIntoView());
  c.view.focus();
  return true;
}

/// A sessão de edição de uma nota. Uma por editor; inativa por padrão.
class OfficeFootnoteSession {
  OfficeFootnoteSession(this.controller, {required this.onChanged});

  final OfficeWordController controller;
  final void Function() onChanged;

  bool _active = false;
  String? _noteId;
  String _label = '';
  PMNode? _mountedDoc;
  OfficeEditorView? _noteView;
  DomElement? _surface;
  DomElement? _noteElement;

  bool get isActive => _active;

  /// A nota em edição.
  String? get noteId => _noteId;

  /// A view de dentro da nota.
  OfficeEditorView? get noteView => _noteView;

  /// Entra na nota [noteId]. Devolve false quando ela não está na tela.
  bool enter(String noteId) {
    if (!controller.viewReady) return false;
    if (_active && _noteId == noteId) return true;
    final pos = _footnotePos(controller.view.state.doc, noteId);
    if (pos == null) return false;
    final element = _noteElementFor(noteId);
    if (element == null) return false;
    if (_active) exit();
    final node = controller.view.state.doc.nodeAt(pos)!;
    _noteId = noteId;
    _label = element.getAttribute('data-footnote-label') ?? '';
    _noteElement = element;
    _active = true;
    controller.setBodyEditingSuspended(true);
    _mount(officeFootnoteContent(node), element);
    reposition();
    onChanged();
    return true;
  }

  /// Sai gravando o que foi digitado (uma transação).
  void exit() {
    if (!_active) return;
    _noteElement?.classes.remove('dq-office-fn-editing');
    _active = false;
    controller.setBodyEditingSuspended(controller.headerFooter.isActive);
    _commit();
    _disposeView();
    _noteId = null;
    _mountedDoc = null;
    _noteElement = null;
    onChanged();
  }

  /// Salvar/exportar inclui o texto em edição sem fechar a nota.
  void flush({bool focus = true}) {
    if (!_active) return;
    _commit();
    _mountedDoc = _noteView?.state.doc;
    if (focus) _noteView?.focus();
  }

  /// Encerra SEM gravar (documento trocado/descartado).
  void dispose() {
    _noteElement?.classes.remove('dq-office-fn-editing');
    _active = false;
    _noteId = null;
    _mountedDoc = null;
    _noteElement = null;
    _disposeView();
  }

  /// Duplo clique numa nota do pé da página ou numa chamada no texto.
  bool handleDoubleClick(DomEvent event) {
    final target = event.target;
    if (target == null || _insideSurface(target)) return false;
    final hit = _footnoteElementAt(target);
    if (hit != null) {
      final id = hit.getAttribute('data-footnote-id');
      if (id == null) return false;
      return enter(id);
    }
    if (!_active) return false;
    if (!_isInside(target, controller.view.host)) return false;
    exit();
    return true;
  }

  /// Clique fora da nota em edição devolve o cursor ao corpo.
  void handlePointerDown(DomEvent event) {
    if (!_active || event is! DomMouseEvent) return;
    final target = event.target;
    if (target == null || _insideSurface(target)) return;
    if (!_isInside(target, controller.view.host)) return;
    // Clicar em OUTRA nota troca de nota no duplo clique; o clique simples
    // só fecha a atual.
    exit();
  }

  /// Reacompanha a nota projetada (refresh, scroll, zoom).
  void reposition() {
    if (!_active) return;
    final surface = _surface;
    final id = _noteId;
    if (surface == null || id == null) return;
    final element = _noteElement = _noteElementFor(id) ?? _noteElement;
    element?.classes.add('dq-office-fn-editing');
    final bounds = element == null
        ? null
        : controller.adapter.getElementBounds(
            element,
            relativeTo: controller.overlay.layer,
          );
    if (bounds == null) {
      surface.classes.add('dq-office-fn-offscreen');
      return;
    }
    surface.classes.remove('dq-office-fn-offscreen');
    double number(Object? value) => value is num ? value.toDouble() : 0.0;
    final height = number(bounds['height']);
    final contentHeight = _contentHeightPx();
    surface.setAttribute(
        'style',
        'left:${number(bounds['left']).toStringAsFixed(1)}px;'
            'top:${number(bounds['top']).toStringAsFixed(1)}px;'
            'width:${number(bounds['width']).toStringAsFixed(1)}px;'
            'height:${(contentHeight > height ? contentHeight : height).toStringAsFixed(1)}px;');
  }

  double _contentHeightPx() {
    final view = _noteView;
    if (view == null) return 0;
    final pages = view.pageGraph.pages;
    if (pages.isEmpty) return 0;
    var bottom = 0;
    for (final fragment in pages.first.fragments) {
      final end = fragment.yTwips + fragment.heightTwips;
      if (end > bottom) bottom = end;
    }
    return bottom * controller.pxPerTwip;
  }

  // -- montagem ---------------------------------------------------------------

  void _mount(PMNode doc, DomElement element) {
    _mountedDoc = doc;
    final surface = controller.adapter.document.createElement('div');
    surface.classes.add('dq-office-fn-surface');
    surface.setAttribute('data-dq-office-footnote', _noteId ?? '');
    controller.overlay.layer.append(surface);
    _surface = surface;
    surface.addEventListener('keydown', (event) {
      if (event is! DomKeyboardEvent ||
          event.isComposing ||
          event.key != 'Escape') return;
      event.preventDefault();
      event.stopPropagation();
      final id = _noteId;
      exit();
      // Esc volta para logo depois da chamada, como no Word.
      final pos = id == null ? null : _footnotePos(controller.view.state.doc, id);
      if (pos != null) {
        final state = controller.view.state;
        controller.view.dispatch(state.tr
          ..setSelection(Selection.near(state.doc.resolve(pos + 1))));
      }
      controller.view.focus();
    });

    final bounds = controller.adapter
        .getElementBounds(element, relativeTo: controller.overlay.layer);
    final widthPx = bounds == null ? 0.0 : (bounds['width'] as num).toDouble();
    final widthTwips = controller.pxPerTwip <= 0
        ? 9000
        : (widthPx / controller.pxPerTwip).round();
    final extensions = officeDefaultExtensions(controller.schema);
    _noteView = OfficeEditorView(
      host: surface,
      state: EditorState.create(EditorStateConfig(
        doc: doc,
        plugins: OfficeExtensionSet(extensions).plugins,
      )),
      adapter: controller.adapter,
      extensions: extensions,
      composer: LayoutComposer(
        setup: PageSetupTwips(
          widthTwips: widthTwips > 1 ? widthTwips : 1,
          heightTwips: _canvasHeightTwips,
          marginTopTwips: 0,
          marginRightTwips: 0,
          marginBottomTwips: 0,
          marginLeftTwips: 0,
        ),
        fonts: controller.fontLibrary.fontSet,
        footnoteNumbering: controller.footnoteNumbering,
        footnoteMarkLabel: _label,
      ),
      renderer: PageGraphDomRenderer(
        document: controller.adapter.document,
        editable: true,
        spellcheck: controller.options.spellcheck,
        pxPerPt: 96 / 72 * controller.zoom,
      ),
      honorRenderedPageBreaks: false,
      onStateChange: (_) {
        reposition();
        onChanged();
      },
    );
    _noteView!.focus();
    // O cursor começa no FIM da nota (depois do número), como no Word.
    final state = _noteView!.state;
    _noteView!.dispatch(state.tr
      ..setSelection(Selection.atEnd(state.doc))
      ..setMeta('addToHistory', false));
  }

  /// 22 polegadas: nenhuma nota real pagina dentro da sessão.
  static const int _canvasHeightTwips = 31680;

  void _commit() {
    final view = _noteView;
    final id = _noteId;
    if (view == null || id == null) return;
    final doc = view.state.doc;
    if (_mountedDoc != null && doc.eq(_mountedDoc!)) return;
    final body = controller.view;
    final pos = _footnotePos(body.state.doc, id);
    // A chamada pode ter saído do documento durante a sessão (undo).
    if (pos == null) return;
    final tr = closeHistory(body.state.tr)
      ..setNodeAttribute(pos, 'noteDoc', doc.toJSON());
    body.dispatch(tr);
    body.dispatch(closeHistory(body.state.tr));
  }

  void _disposeView() {
    _noteView?.dispose();
    _noteView = null;
    _surface?.remove();
    _surface = null;
  }

  // -- hit-testing ------------------------------------------------------------

  DomElement? _noteElementFor(String noteId) {
    for (final element
        in controller.view.host.querySelectorAll('.dq-office-footnote')) {
      if (element.getAttribute('data-footnote-id') == noteId) return element;
    }
    return null;
  }

  /// A nota do pé da página, ou a chamada no texto, que contém [node].
  DomElement? _footnoteElementAt(DomNode node) {
    DomNode? current = node;
    while (current != null) {
      if (current is DomElement &&
          (current.classes.contains('dq-office-footnote') ||
              current.classes.contains('dq-office-footnote-ref'))) {
        return current;
      }
      current = current.parentNode;
    }
    return null;
  }

  bool _insideSurface(DomNode node) {
    final surface = _surface;
    return surface != null && _isInside(node, surface);
  }

  static bool _isInside(DomNode node, DomElement ancestor) {
    DomNode? current = node;
    while (current != null) {
      if (current == ancestor) return true;
      current = current.parentNode;
    }
    return false;
  }
}
