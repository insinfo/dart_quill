/// F9 — edição IN-PLACE de caixa de texto: duplo clique na caixa, o cursor
/// aparece dentro dela, e o que é digitado fica onde está desenhado.
///
/// A estrutura é a mesma do modo cabeçalho/rodapé, e de propósito: outra
/// [OfficeEditorView] sobre outra raiz, montada no OVERLAY. O §6 do plano
/// proíbe um segundo laço de edição, e a razão vale igual aqui — `beforeinput`
/// cancelado, IME reconciliado, clipboard pelo modelo e undo pelas extensões
/// já existem na view; uma segunda implementação ficaria para trás no primeiro
/// bug corrigido só de um lado.
///
/// **Onde esta sessão difere da de cabeçalho, e por quê.** O documento da
/// região vive FORA do documento do corpo (`headerVariants`), então gravar a
/// cada tecla lá custa zero repaginação. O `textBoxDoc` vive DENTRO do corpo,
/// como atributo de um nó: gravá-lo a cada tecla dispararia uma repaginação
/// completa por caractere digitado — inaceitável num DOCX de 140 páginas. Por
/// isso aqui a gravação é UMA transação ao sair, exatamente como o arrasto de
/// redimensionamento faz no `pointerup`.
///
/// O histórico interno é preservado por identidade da caixa e coordenado com
/// corpo e regiões. Gravar a projeção no nó não cria um segundo evento de undo.
library;

import '../../platform/dom.dart';
import '../history/history.dart' show closeHistory;
import '../layout/dom_renderer.dart';
import '../layout/dom_position_map.dart';
import '../layout/layout_composer.dart';
import '../layout/page_graph.dart';
import '../model/index.dart';
import '../office/style_catalog.dart';
import '../office/text_box_identity.dart';
import 'ribbon_actions.dart' show retargetCatalogStyles, stopHighlightPainter, stopFormatPainter;
import '../state/index.dart';
import '../view/editor_view.dart';
import '../view/extension.dart';
import 'table_text_style.dart';
import 'controller.dart';

/// A caixa que está sendo editada: onde ela mora no modelo e o que ela era
/// quando a sessão abriu.
final class OfficeTextBoxRef {
  const OfficeTextBoxRef({
    required this.pos,
    required this.node,
  });

  /// Posição do nó `textBox` no documento do CORPO.
  final int pos;
  final PMNode node;
}

/// A sessão de edição de caixa de texto. Uma por editor; inativa por padrão.
class OfficeTextBoxSession {
  OfficeTextBoxSession(this.controller, {required this.onChanged});

  final OfficeWordController controller;

  /// Chamado quando a sessão entra ou sai — o orquestrador reage acendendo a
  /// ribbon pela seleção de DENTRO da caixa.
  final void Function() onChanged;

  bool _active = false;
  OfficeTextBoxRef? _ref;
  PMNode? _mountedDoc;
  String? _historyRoot;
  final Map<String, EditorState> _states = {};

  OfficeEditorView? _boxView;
  DomElement? _surface;
  DomElement? _frame;

  /// A view DONA da caixa: o corpo, ou a região quando a caixa está dentro de
  /// um cabeçalho/rodapé em edição.
  ///
  /// Sem isto, o quadro "Continuação de Processo" do timbre — que vive no
  /// documento do CABEÇALHO — não podia ser aberto: a sessão procurava o nó
  /// pela posição no documento do corpo, não encontrava `textBox` ali e
  /// desistia em silêncio. É o mesmo motivo pelo qual o commit tem de voltar
  /// para a view certa.
  OfficeEditorView? _ownerView;
  bool _ownerIsBody = false;

  /// O elemento projetado da caixa: é dele que sai a geometria da superfície.
  DomElement? _boxElement;

  bool get isActive => _active;

  /// A view em que a caixa editada vive (o corpo enquanto não há sessão).
  /// O corpo pode ser remontado por zoom, fontes ou estilos durante a edição;
  /// resolver sua view atual evita gravar numa instância já descartada.
  OfficeEditorView get ownerView =>
      _ownerIsBody ? controller.view : (_ownerView ?? controller.view);

  /// A view de dentro da caixa — a MESMA classe do corpo, outra raiz.
  OfficeEditorView? get boxView => _boxView;

  OfficeTextBoxRef? get boxRef => _ref;

  /// Salvar/exportar inclui o texto em edição sem fechar a caixa.
  void flush({bool focus = true}) {
    if (!_active) return;
    _commit();
    _mountedDoc = _boxView?.state.doc;
    if (focus) _boxView?.focus();
  }

  /// Atualiza a projeção em edição sem fechar a caixa ou perder texto ainda
  /// não gravado. A referência de comparação acompanha a mesma cascata para
  /// que sair depois não crie uma edição fictícia nem descarte texto novo.
  void retargetStyles(OfficeStyleCatalog before, OfficeStyleCatalog after) {
    for (final root in _states.keys.toList()) {
      if (_active && root == _historyRoot) continue;
      final state = _states[root]!;
      final tr = state.tr;
      retargetCatalogStyles(controller, tr, before, after);
      if (tr.docChanged)
        _states[root] = state.apply(tr..setMeta('addToHistory', false));
    }
    final view = _boxView;
    if (!_active || view == null) return;
    final mounted = _mountedDoc;
    if (mounted != null) {
      final baseline = EditorState.create(EditorStateConfig(doc: mounted)).tr;
      retargetCatalogStyles(controller, baseline, before, after);
      _mountedDoc = baseline.doc;
    }
    final tr = view.state.tr;
    retargetCatalogStyles(controller, tr, before, after);
    if (tr.docChanged) view.dispatch(tr..setMeta('addToHistory', false));
  }

  // -- entrada e saída --------------------------------------------------------

  /// Um clique em outra parte do documento termina a edição interna.
  /// Controles da ribbon, réguas e diálogos continuam agindo sobre a caixa.
  void handlePointerDown(DomEvent event) {
    if (!_active || event is! DomMouseEvent) return;
    final target = event.target;
    if (target == null || !_insideEditableProjection(target)) return;
    final region = controller.headerFooter.regionView;
    final destination = region != null && _isInside(target, region.host)
        ? region
        : controller.view;
    const positions = OfficeDomPositionMap();
    DomElement? object;
    for (DomNode? current = target;
        current != null && current != destination.host;
        current = current.parentNode) {
      if (current is DomElement &&
          (current.classes.contains('$officeCssPrefix-image') ||
              current.classes.contains('$officeCssPrefix-text-box'))) {
        object = current;
        break;
      }
    }
    final range =
        controller.adapter.caretRangeFromPoint(event.clientX, event.clientY);
    final position = object != null
        ? int.tryParse(object.getAttribute('data-doc-pos') ?? '') ??
            positions.modelPositionAt(object, 0)
        : range != null && _isInside(range.startContainer, destination.host)
            ? positions.modelPositionAt(range.startContainer, range.startOffset)
            : positions.modelPositionAt(target, 0);
    exit();
    // Um clique simples no corpo não fecha o modo cabeçalho. O duplo
    // clique seguinte é tratado pela sessão da região.
    if (controller.headerFooter.isActive && destination == controller.view) {
      controller.headerFooter.regionView?.focus();
      return;
    }
    if (position != null &&
        position >= 0 &&
        position <= destination.state.doc.content.size) {
      final doc = destination.state.doc;
      final node = doc.nodeAt(position);
      final selection =
          object != null && node != null && NodeSelection.isSelectable(node)
              ? NodeSelection.create(doc, position)
              : Selection.near(doc.resolve(position));
      destination.dispatch(destination.state.tr..setSelection(selection));
    }
    destination.focus();
  }

  /// Roteia o duplo clique do canvas. Devolve true quando a sessão mudou.
  ///
  /// Duplo clique NUMA caixa entra (ou troca de caixa); duplo clique fora,
  /// com a sessão aberta, sai. É o gesto do Word e o simétrico dele.
  bool handleDoubleClick(DomEvent event) {
    final target = event.target;
    final box = target == null ? null : _boxElementAt(target);
    if (box != null) {
      final pos = int.tryParse(box.getAttribute('data-doc-pos') ?? '');
      if (pos == null) return false;
      return enter(pos, element: box, view: _viewOwning(box));
    }
    if (!_active) return false;
    // Só um duplo clique numa PROJEÇÃO de documento fecha a sessão. Este
    // handler mora no host (é o que faz o gesto chegar às caixas de dentro do
    // cabeçalho, que são desenhadas no overlay), e sem esta guarda um duplo
    // clique na ribbon ou numa régua encerraria a edição.
    if (target == null || !_insideEditableProjection(target)) return false;
    exit();
    return true;
  }

  /// A view cuja projeção contém [element] — a região, se a sessão de
  /// cabeçalho/rodapé estiver aberta e o elemento estiver dentro dela.
  OfficeEditorView _viewOwning(DomElement element) {
    final region = controller.headerFooter.regionView;
    if (region != null && _isInside(element, region.host)) return region;
    return controller.view;
  }

  bool _insideEditableProjection(DomNode node) {
    final region = controller.headerFooter.regionView;
    if (region != null && _isInside(node, region.host)) return true;
    return _isInside(node, controller.view.host);
  }

  static bool _isInside(DomNode node, DomElement ancestor) {
    DomNode? current = node;
    while (current != null) {
      if (current == ancestor) return true;
      current = current.parentNode;
    }
    return false;
  }

  /// Entra na caixa em [pos]. Devolve false quando ali não há uma caixa.
  bool enter(int pos, {DomElement? element, OfficeEditorView? view}) {
    if (!controller.viewReady) return false;
    final owner = view ?? controller.activeView;
    final node = owner.state.doc.nodeAt(pos);
    if (node == null || node.type.name != 'textBox') return false;
    if (_active && _ref?.pos == pos && identical(ownerView, owner)) return true;

    // Trocar de caixa GRAVA a anterior: perder o que foi digitado por ter
    // clicado na caixa vizinha seria indefensável.
    if (_active) exit();

    _ownerView = owner;
    _ownerIsBody = identical(owner, controller.view);
    if (!_ownerIsBody) owner.nativeSelectionEnabled = false;
    _ref = OfficeTextBoxRef(pos: pos, node: node);
    _boxElement = element ?? _boxElementForPos(pos);
    _active = true;
    // Travar o corpo impede a digitação de cair fora da caixa. O corpo só
    // fica esmaecido quando a caixa pertence ao cabeçalho/rodapé ativo.
    controller.setBodyEditingSuspended(true);
    _mountBox(node);
    reposition();
    onChanged();
    return true;
  }

  /// Sai da sessão gravando o que foi digitado (uma transação).
  void exit() {
    if (!_active) return;
    _boxElement?.classes.remove('dq-office-tb-editing');
    _active = false;
    if (!_ownerIsBody) ownerView.nativeSelectionEnabled = true;
    // Devolver a edição ao corpo só faz sentido se o cabeçalho não estiver
    // aberto: sair de uma caixa DO cabeçalho não pode destravar o corpo, que
    // continua suspenso pela sessão da região.
    controller.setBodyEditingSuspended(controller.headerFooter.isActive);
    _commit();
    _disposeBoxView();
    _ref = null;
    _historyRoot = null;
    _ownerView = null;
    _mountedDoc = null;
    _boxElement = null;
    onChanged();
  }

  /// Encerra SEM gravar — o caminho de `openDocument`/`dispose`, onde a caixa
  /// que estava sendo editada deixou de existir.
  void dispose() {
    _boxElement?.classes.remove('dq-office-tb-editing');
    _active = false;
    _ref = null;
    _ownerView = null;
    _mountedDoc = null;
    _boxElement = null;
    _historyRoot = null;
    _disposeBoxView();
    _states.clear();
  }

  // -- geometria --------------------------------------------------------------

  /// Reacompanha a caixa projetada: chamado a cada refresh e no scroll.
  ///
  /// A superfície não recalcula a posição da caixa em twips; ela LÊ o
  /// retângulo do elemento desenhado. Um cálculo paralelo divergiria do
  /// desenho no primeiro caso de alinhamento ou offset que eu esquecesse.
  void reposition() {
    if (!_active) return;
    final surface = _surface;
    final frame = _frame;
    if (surface == null || frame == null) return;

    // Reprojetar troca o elemento: reencontrá-lo pela posição do modelo é o
    // que mantém a superfície colada na caixa depois de um scroll.
    final element = _boxElement = _boxElementForPos(_ref?.pos) ?? _boxElement;
    element?.classes.add('dq-office-tb-editing');
    // Com virtualização, rolar para longe substitui a página por um
    // placeholder. Sem elemento não há geometria: some até a página voltar,
    // em vez de encalhar a superfície no canto do editor.
    final bounds = element == null ||
            ownerView.host.classes.contains('dq-office-hf-offscreen')
        ? null
        : controller.adapter.getElementBounds(
            element,
            relativeTo: controller.overlay.layer,
          );
    final offscreen = bounds == null;
    for (final target in [surface, frame]) {
      if (offscreen) {
        target.classes.add('dq-office-tb-offscreen');
      } else {
        target.classes.remove('dq-office-tb-offscreen');
      }
    }
    if (bounds == null) return;

    final px = controller.pxPerTwip;
    final node = _ref?.node;
    final insetLeft = _twipsAttr(node, 'insetLeft') * px;
    final insetTop = _twipsAttr(node, 'insetTop') * px;
    final insetRight = _twipsAttr(node, 'insetRight') * px;
    final insetBottom = _twipsAttr(node, 'insetBottom') * px;
    final left = _numOf(bounds['left']);
    final top = _numOf(bounds['top']);
    final width = _numOf(bounds['width']);
    final height = _numOf(bounds['height']);

    // A MOLDURA marca a caixa inteira; a SUPERFÍCIE editável ocupa só a área
    // interna, que é onde o texto da caixa realmente cabe.
    frame.setAttribute(
        'style',
        'left:${left.toStringAsFixed(1)}px;'
            'top:${top.toStringAsFixed(1)}px;'
            'width:${width.toStringAsFixed(1)}px;'
            'height:${height.toStringAsFixed(1)}px;');
    final innerWidth = width - insetLeft - insetRight;
    final innerHeight = height - insetTop - insetBottom;
    surface.setAttribute(
        'style',
        'left:${(left + insetLeft).toStringAsFixed(1)}px;'
            'top:${(top + insetTop).toStringAsFixed(1)}px;'
            'width:${(innerWidth > 1 ? innerWidth : 1).toStringAsFixed(1)}px;'
            'height:${(innerHeight > 1 ? innerHeight : 1).toStringAsFixed(1)}px;');
  }

  // -- montagem ---------------------------------------------------------------

  void _mountBox(PMNode node) {
    final doc = _documentOf(node);
    _mountedDoc = doc;
    final parentRoot = controller.documentHistory.rootOf(ownerView);
    final id = node.attrs[officeTextBoxId];
    final root =
        parentRoot != null && id is String ? 'box:$parentRoot:$id' : null;
    _historyRoot = root;
    final previous = _states[root];
    final cached = previous == null ? null : _restoreProjection(previous, doc);
    if (previous != null && cached == null && root != null) {
      controller.documentHistory.forget(root);
    }

    final surface = controller.adapter.document.createElement('div');
    surface.classes.add('dq-office-tb-surface');
    surface.setAttribute('data-dq-office-text-box', '${_ref?.pos}');
    controller.overlay.layer.append(surface);
    _surface = surface;
    surface.addEventListener('keydown', (event) {
      if (event is! DomKeyboardEvent ||
          event.isComposing ||
          event.key != 'Escape') return;
      event.preventDefault();
      event.stopPropagation();
      if (stopHighlightPainter(controller) | stopFormatPainter(controller)) return;
      final owner = ownerView;
      final pos = _ref!.pos;
      exit();
      owner.dispatch(owner.state.tr
        ..setSelection(NodeSelection.create(owner.state.doc, pos)));
      owner.focus();
    });

    final frame = controller.adapter.document.createElement('div');
    frame.classes.add('dq-office-tb-frame');
    controller.overlay.layer.append(frame);
    _frame = frame;

    final extensions = officeDefaultExtensions(controller.schema);
    _boxView = OfficeEditorView(
      host: surface,
      state: cached != null && cached.doc.eq(doc)
          ? cached
          : EditorState.create(EditorStateConfig(
              doc: doc,
              plugins: [...OfficeExtensionSet(extensions).plugins, officeTableTextStylePlugin()],
            )),
      adapter: controller.adapter,
      extensions: extensions,
      composer: LayoutComposer(
        setup: _boxSetup(node),
        // As mesmas faces do corpo, inclusive as carregadas pelo
        // `fontLoader` — senão o texto da caixa em edição quebra em lugar
        // diferente do texto da caixa projetada.
        fonts: controller.fontLibrary.fontSet,
      ),
      renderer: PageGraphDomRenderer(
        document: controller.adapter.document,
        editable: true,
        // A mesma opção do corpo: o corretor não pode valer no texto da
        // página e não valer dentro da caixa.
        spellcheck: controller.options.spellcheck,
        pxPerPt: 96 / 72 * controller.zoom,
      ),
      // Os hints `lastRenderedPageBreak` descrevem o CORPO gravado pelo Word;
      // não existem para o conteúdo de uma caixa.
      honorRenderedPageBreaks: false,
      onStateChange: (_) => onChanged(),
    );

    if (root != null) {
      controller.documentHistory.attach(_boxView!, root, activate: () {
        if (_active && _historyRoot == root) return _boxView;
        final owner = controller.documentHistory.activate(parentRoot!);
        if (owner == null) return null;
        int? position;
        owner.state.doc.descendants((candidate, pos, parent, index) {
          if (candidate.type.name == 'textBox' &&
              candidate.attrs[officeTextBoxId] == id) position = pos;
          return true;
        });
        if (position == null || !enter(position!, view: owner)) return null;
        return _boxView;
      });
    }

    // Foco + seleção do modelo: o `focus()` cru deixa o caret no offset 0 do
    // content box, desenhado com a altura da superfície inteira.
    _boxView!.focus();
  }

  /// Undo de um estilo no dono pode restaurar atributos implícitos (null),
  /// enquanto a cascata interna materializou o mesmo estilo. Reconciliar
  /// atributos/marcas sem substituir texto mantém os steps internos válidos.
  EditorState? _restoreProjection(EditorState state, PMNode doc) {
    if (state.doc.eq(doc)) return state;
    bool sameContent(PMNode a, PMNode b) {
      if (a.type != b.type ||
          a.text != b.text ||
          a.childCount != b.childCount) {
        return false;
      }
      for (var i = 0; i < a.childCount; i++) {
        if (!sameContent(a.child(i), b.child(i))) return false;
      }
      return true;
    }

    if (!sameContent(state.doc, doc)) return null;
    final tr = state.tr..setMeta('addToHistory', false);
    doc.descendants((node, pos, parent, index) {
      final current = tr.doc.nodeAt(pos)!;
      if (!node.sameMarkup(current)) {
        if (node.isText) {
          tr.removeMark(pos, pos + node.nodeSize);
          for (final mark in node.marks)
            tr.addMark(pos, pos + node.nodeSize, mark);
        } else {
          for (final entry in node.attrs.entries) {
            tr.setNodeAttribute(pos, entry.key, entry.value);
          }
        }
      }
      return true;
    });
    return state.apply(tr);
  }

  /// A geometria em que o conteúdo da caixa é composto.
  ///
  /// Largura é a área INTERNA da caixa — é o que faz o texto quebrar onde ele
  /// quebra na projeção. A altura é deliberadamente generosa e as margens são
  /// zero: paginar o conteúdo de uma caixa não significaria nada, e o recorte
  /// visível é feito pelo `overflow:hidden` da superfície.
  PageSetupTwips _boxSetup(PMNode node) {
    final width = _twipsAttr(node, 'width', fallback: 2880) -
        _twipsAttr(node, 'insetLeft') -
        _twipsAttr(node, 'insetRight');
    return PageSetupTwips(
      widthTwips: width > 1 ? width : 1,
      heightTwips: _canvasHeightTwips,
      marginTopTwips: 0,
      marginRightTwips: 0,
      marginBottomTwips: 0,
      marginLeftTwips: 0,
    );
  }

  /// 22 polegadas: alto o bastante para que nenhuma caixa real pagine.
  static const int _canvasHeightTwips = 31680;

  /// O documento de dentro da caixa.
  ///
  /// `textBoxDoc` é a projeção rica de `w:txbxContent`. Quando ela falta
  /// (snapshot legado, caixa criada por outro produtor), o texto plano vira um
  /// parágrafo — editar uma caixa que só tinha `text` é melhor que não poder
  /// abri-la.
  PMNode _documentOf(PMNode node) {
    final raw = node.attrs['textBoxDoc'];
    if (raw is Map) {
      try {
        final doc = PMNode.fromJSON(controller.schema, raw);
        if (doc.type.name == 'doc' && doc.childCount > 0) return doc;
      } catch (_) {
        // Cai no fallback abaixo: um `textBoxDoc` corrompido não pode
        // impedir a edição da caixa.
      }
    }
    final text = '${node.attrs['text'] ?? ''}';
    final lines = text.isEmpty ? const [''] : text.split('\n');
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
                : Fragment.from([controller.schema.text(line)]),
          ),
      ]),
    );
  }

  /// Grava o conteúdo editado no nó, em UMA transação.
  ///
  /// Compara o conteúdo com o documento montado: entrar e sair, ou digitar
  /// e desfazer tudo, não pode marcar o documento como alterado.
  ///
  /// `text` é reescrito junto porque ele é o fallback visual de renderers
  /// antigos e o que a busca de texto enxerga; deixá-lo velho faria a caixa
  /// mostrar uma coisa e ser encontrada por outra.
  void _commit() {
    var ref = _ref;
    final view = _boxView;
    if (ref == null || view == null) return;
    final doc = view.state.doc;
    if (_mountedDoc != null && doc.eq(_mountedDoc!)) return;

    final owner = ownerView;
    final state = owner.state;
    final id = ref.node.attrs[officeTextBoxId];
    if (id is String &&
        state.doc.nodeAt(ref.pos)?.attrs[officeTextBoxId] != id) {
      OfficeTextBoxRef? relocated;
      state.doc.descendants((node, pos, parent, index) {
        if (node.type.name == 'textBox' && node.attrs[officeTextBoxId] == id) {
          relocated = OfficeTextBoxRef(pos: pos, node: node);
        }
        return true;
      });
      if (relocated == null) return;
      ref = _ref = relocated;
    }
    final current = state.doc.nodeAt(ref!.pos);
    // A caixa pode ter saído do documento durante a sessão (undo, colagem):
    // gravar por posição nesse caso escreveria em cima de outro nó.
    if (current == null || current.type.name != 'textBox') return;

    // AttrStep não substitui o átomo: o mapeamento preserva os eventos de
    // inserção/exclusão do objeto no histórico do documento dono.
    final tr = (_historyRoot == null ? closeHistory(state.tr) : state.tr)
      ..setMeta('addToHistory', _historyRoot == null);
    tr.setNodeAttribute(ref.pos, 'textBoxDoc', doc.toJSON());
    tr.setNodeAttribute(
        ref.pos,
        'text',
        [
          for (var i = 0; i < doc.childCount; i++) doc.child(i).textContent,
        ].join('\n'));
    // Direto na view DONA, não por `controller.dispatch`: a view da caixa
    // ainda existe neste ponto, então `activeView` ainda aponta para ela — e
    // a transação é do documento que contém a caixa. Aplicá-la na caixa é
    // exatamente o "Applying a mismatched transaction" que o estado recusa.
    owner.dispatch(tr);
    // Também separe a próxima digitação no parágrafo adjacente. A transação
    // sem steps fecha o grupo sem acrescentar um evento de desfazer.
    owner.dispatch(closeHistory(owner.state.tr));
  }

  void _disposeBoxView() {
    final view = _boxView;
    final root = _historyRoot;
    if (view != null && root != null) {
      _states[root] = view.state.apply(closeHistory(view.state.tr));
    }
    _boxView?.dispose();
    _boxView = null;
    _surface?.remove();
    _surface = null;
    _frame?.remove();
    _frame = null;
  }

  // -- hit-testing ------------------------------------------------------------

  /// A caixa projetada que contém [node], ou null.
  ///
  /// Só caixas do CORPO respondem: a projeção dentro da superfície da própria
  /// sessão também tem a classe, e reentrar nela a cada duplo clique
  /// remontaria a view por baixo do cursor.
  DomElement? _boxElementAt(DomNode node) {
    DomNode? current = node;
    var insideSurface = false;
    DomElement? box;
    while (current != null) {
      if (current is DomElement) {
        if (current.classes.contains('dq-office-tb-surface')) {
          insideSurface = true;
        }
        if (box == null &&
            current.classes.contains('$officeCssPrefix-text-box')) {
          box = current;
        }
      }
      current = current.parentNode;
    }
    return insideSurface ? null : box;
  }

  /// O elemento projetado da caixa em [pos] — reencontrado a cada reprojeção.
  DomElement? _boxElementForPos(int? pos) {
    if (pos == null) return null;
    final root = ownerView.host;
    for (final element in root.querySelectorAll('.$officeCssPrefix-text-box')) {
      if (element.getAttribute('data-doc-pos') == '$pos') return element;
    }
    return null;
  }

  static int _twipsAttr(PMNode? node, String key, {int fallback = 0}) {
    final raw = node?.attrs[key];
    if (raw is num) return raw.toInt();
    return int.tryParse('$raw') ?? fallback;
  }

  static double _numOf(Object? value) => value is num ? value.toDouble() : 0.0;
}
