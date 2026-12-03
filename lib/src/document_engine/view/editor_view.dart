/// OfficeEditorView — o laço de edição do modo avançado (Fase 2).
///
/// Fecha o ciclo que as peças anteriores prepararam:
///
/// ```text
/// beforeinput → posição (PositionMap) → OfficeTransaction → novo estado
///             → PageGraph recomposto → projeção DOM → seleção restaurada
/// ```
///
/// A decisão estrutural: **o browser nunca muta a projeção**. Todo
/// `beforeinput` é cancelado e a mudança entra pelo modelo, que reprojeta.
/// Isso vale inclusive para os `inputType` que ainda não sabemos tratar —
/// deixar o browser editar sozinho um DOM cuja verdade mora em outro lugar
/// corrompe o mapeamento em silêncio, e o bug aparece três interações
/// depois. Cancelar e não fazer nada é uma perda visível; não cancelar é
/// uma corrupção invisível.
///
/// A composição IME é a exceção conhecida: `beforeinput` durante composição
/// não é cancelável de forma confiável em todos os browsers, então ela é
/// deixada passar e tratada pelo caminho de reconciliação — que ainda não
/// existe. Enquanto não existir, a view IGNORA a composição em vez de
/// fingir suporte (o gate de IME é explícito no plano).
library;

import 'dart:async' show unawaited;

import 'package:characters/characters.dart';

import '../../platform/dom.dart';
import '../diagnostics/open_document_timing.dart';
import '../history/history.dart' show closeHistory;
import '../layout/dom_position_map.dart';
import '../layout/dom_renderer.dart';
import '../layout/layout_composer.dart';
import '../layout/page_graph.dart';
import '../model/index.dart';
import '../state/index.dart';
import '../ui/table_map.dart';
import '../ui/table_ops.dart' show tableAppendRow, selectedCellsSlice, cutSelectionTransaction, pasteSelectedTableCells, selectCellRange;
import 'clipboard.dart';
import 'extension.dart';
import 'reconciler.dart';

/// Política de virtualização: quantas páginas montar em volta da visível.
///
/// A ordem do §7.9 é deliberada — posição modelo↔DOM, índice de página e
/// placeholders exatos vêm ANTES da janela. Virtualizar sem eles produz
/// bugs de caret difíceis de reproduzir, porque a página onde o cursor
/// está pode simplesmente não existir no DOM.
class OfficeVirtualization {
  const OfficeVirtualization({this.radius = 3});

  /// Páginas montadas para cada lado da visível. O padrão ±3 é o do plano.
  final int radius;
}

/// Paginação progressiva estilo Word: a abertura compõe só as primeiras
/// páginas ([initialPages]), projeta imediatamente e continua paginando em
/// fatias de [pagesPerSlice] no event loop — a contagem de páginas e a
/// barra de rolagem crescem como no Word. As fatias param em fronteiras
/// LIMPAS de bloco, então um bloco que atravessa páginas (uma tabela longa)
/// alonga a fatia em vez de corrompê-la.
class OfficeProgressivePagination {
  const OfficeProgressivePagination({
    this.initialPages = 12,
    this.pagesPerSlice = 24,
  });

  final int initialPages;
  final int pagesPerSlice;
}

/// Um `inputType` que a view reconhece e roteia pelo modelo.
enum OfficeInputAction {
  insertText,
  insertParagraph,
  insertLineBreak,
  deleteBackward,
  deleteWordBackward,
  deleteSoftLineBackward,
  deleteForward,
}

/// O laço de edição sobre uma projeção paginada.
class OfficeEditorView {
  OfficeEditorView({
    required this.host,
    required EditorState state,
    required DomAdapter adapter,
    LayoutComposer? composer,
    PageGraphDomRenderer? renderer,
    List<OfficeExtension> extensions = const [],
    this.virtualization,
    this.progressive,
    DomElement? scrollContainer,
    bool honorRenderedPageBreaks = true,
    this.onStateChange,
    this.onVisiblePageChange,
    this.onPaginationProgress,
  })  : _state = state,
        _scrollContainer = scrollContainer,
        _adapter = adapter,
        _renderedPageBreakHintsValid = honorRenderedPageBreaks,
        _composer = composer ?? LayoutComposer(),
        _extensions = OfficeExtensionSet(extensions),
        _renderer = renderer ??
            PageGraphDomRenderer(document: adapter.document, editable: true) {
    _beforeInput = _handleBeforeInput;
    _keyDown = _handleKeyDown;
    _pointerDown = _handlePointerDown;
    _copy = _handleCopy;
    _cut = _handleCut;
    _paste = _handlePaste;
    _compositionStart = _handleCompositionStart;
    _compositionEnd = _handleCompositionEnd;
    _doubleClick = _handleDoubleClick;
    _mouseUp = _handleMouseUp;
    host.addEventListener('beforeinput', _beforeInput);
    host.addEventListener('keydown', _keyDown);
    host.addEventListener('pointerdown', _pointerDown);
    host.addEventListener('copy', _copy);
    host.addEventListener('cut', _cut);
    host.addEventListener('paste', _paste);
    host.addEventListener('compositionstart', _compositionStart);
    host.addEventListener('compositionend', _compositionEnd);
    host.addEventListener('dblclick', _doubleClick);
    host.addEventListener('mouseup', _mouseUp);
    if (virtualization != null || onVisiblePageChange != null) {
      _scroll = _handleScroll;
      (_scrollContainer ?? host).addEventListener('scroll', _scroll!);
    }
    // Mover o caret não gera transação — é o selectionchange do DOCUMENTO
    // que mantém o modelo (e a UI contextual: realce da ribbon, marcadores
    // da régua) em dia com onde o usuário está. O guard de host em
    // readNativeSelection ignora seleções fora deste editor.
    _selectionChange = (_) {
      if (_disposed || _composing) return;
      if (syncSelectionFromDom()) onStateChange?.call(_state);
    };
    _adapter.document.addEventListener('selectionchange', _selectionChange!);
    measureOpenDocumentPhase<void>('compose', _compose);
    // Resolve the current page against the existing projection before
    // replacing it. Reading geometry immediately after render forces a full
    // browser layout; the scroll handler keeps this cached value current.
    _visiblePage = measureOpenDocumentPhase<int>('geometry', _visiblePageIndex);
    measureOpenDocumentPhase<void>('project', () => _project(_visiblePage));
  }

  /// Monta um editor a partir do DOCUMENTO, instalando os plugins que as
  /// extensões pedem.
  ///
  /// É a forma correta quando há extensões: um plugin (o histórico, por
  /// exemplo) precisa existir no `EditorState` desde a criação — instalar
  /// depois deixaria o undo sem as transações já aplicadas.
  factory OfficeEditorView.withExtensions({
    required DomElement host,
    required PMNode doc,
    required DomAdapter adapter,
    required List<OfficeExtension> extensions,
    LayoutComposer? composer,
    PageGraphDomRenderer? renderer,
    OfficeVirtualization? virtualization,
    OfficeProgressivePagination? progressive,
    DomElement? scrollContainer,
    bool honorRenderedPageBreaks = true,
    void Function(EditorState state)? onStateChange,
    void Function(int pageIndex)? onVisiblePageChange,
    void Function(int pages, bool complete)? onPaginationProgress,
  }) {
    final set = OfficeExtensionSet(extensions);
    return OfficeEditorView(
      host: host,
      state:
          EditorState.create(EditorStateConfig(doc: doc, plugins: set.plugins)),
      adapter: adapter,
      composer: composer,
      renderer: renderer,
      extensions: extensions,
      virtualization: virtualization,
      progressive: progressive,
      scrollContainer: scrollContainer,
      honorRenderedPageBreaks: honorRenderedPageBreaks,
      onStateChange: onStateChange,
      onVisiblePageChange: onVisiblePageChange,
      onPaginationProgress: onPaginationProgress,
    );
  }

  final DomElement host;
  final DomAdapter _adapter;
  LayoutComposer _composer;
  final PageGraphDomRenderer _renderer;
  final OfficeExtensionSet _extensions;

  /// Null monta o documento inteiro (o padrão, e o certo para documentos
  /// pequenos: virtualizar tem custo próprio).
  final OfficeVirtualization? virtualization;

  /// Paginação progressiva na abertura. Null compõe tudo antes de projetar.
  final OfficeProgressivePagination? progressive;

  /// Progresso da paginação progressiva: contagem corrente de páginas e se
  /// o documento terminou de paginar. A barra de status vive disto.
  final void Function(int pages, bool complete)? onPaginationProgress;

  final DomElement? _scrollContainer;
  final OfficeDomPositionMap _positions = const OfficeDomPositionMap();

  /// Notificação de mudança de estado (a aplicação persiste a partir daqui).
  final void Function(EditorState state)? onStateChange;

  /// Notifica somente quando o topo do viewport cruza uma página. Isso
  /// alimenta a barra de status sem atualizá-la a cada pixel de scroll.
  final void Function(int pageIndex)? onVisiblePageChange;
  void Function()? onProjection;

  /// Integração opcional com um histórico de documento que ordena várias
  /// raízes. Views independentes continuam usando seu histórico local.
  void Function(Transaction transaction)? prepareTransaction;
  void Function(Transaction transaction, EditorState before, EditorState after)?
      onTransaction;
  bool Function(bool redo)? onHistoryCommand;

  /// Transient tools may consume keys before document selection/navigation.
  /// Return true only for a handled key; IME composition bypasses this hook.
  bool Function(DomKeyboardEvent)? onToolKeyDown;

  Slice Function(Slice slice)? transformCopiedSlice;

  /// Recorte do modelo com metadados documentais opcionais para a colagem.
  Slice copiedSelection() {
    final slice = selectedCellsSlice(_state) ?? _state.selection.content();
    return transformCopiedSlice?.call(slice) ?? slice;
  }

  EditorState _state;
  late PageGraph _pageGraph;
  bool _renderedPageBreakHintsValid;
  late DomEventListener _beforeInput;
  late DomEventListener _keyDown;
  late DomEventListener _pointerDown;
  late DomEventListener _copy;
  late DomEventListener _cut;
  late DomEventListener _paste;
  late DomEventListener _compositionStart;
  late DomEventListener _compositionEnd;
  late DomEventListener _doubleClick;
  late DomEventListener _mouseUp;

  /// Âncora do modelo no `pointerdown` de um Shift+clique; ver
  /// [_handleMouseUp].
  int? _shiftClickAnchor;
  final OfficeClipboard _clipboard = const OfficeClipboard();
  final OfficeDomReconciler _reconciler = const OfficeDomReconciler();
  DomEventListener? _scroll;
  DomEventListener? _selectionChange;
  bool _disposed = false;
  bool _composing = false;
  int _visiblePage = 0;
  PageWindow? _window;

  /// Geração das fatias de paginação em curso: qualquer troca de grafo fora
  /// do laço progressivo (edição, dispose) o cancela incrementando isto.
  int _paginationGeneration = 0;
  int? _pinnedDocumentPosition;
  ({int position, int page, int? lineStart})? _caretPageAffinity;

  /// Coluna (x de tela) da última seta vertical resolvida pela view, válida
  /// enquanto o caret continuar em [position] e no mesmo x de tela
  /// ([caretX]) — zoom ou relayout invalidam a coordenada. Ver
  /// [_handlePageArrow].
  ({int position, double x, double caretX})? _verticalGoal;

  /// A view roda no Gecko (Firefox)? Dois comportamentos nativos dele não
  /// servem à projeção paginada e são resolvidos pela própria view:
  ///
  /// * **setas verticais**: cada `.dq-office-line` é `position:absolute`, e
  ///   a busca de linha do Gecko (`nsFrameSelection`/`PeekOffset`) não
  ///   atravessa caixas posicionadas — ArrowUp/ArrowDown deixam o caret no
  ///   CONTÊINER da página (offset entre blocos), saltam para um parágrafo
  ///   distante ou não o movem ([_handlePageArrow]);
  /// * **edição sobre seleção entre páginas**: sem `beforeinput` quando a
  ///   seleção atravessa superfícies editáveis
  ///   ([_handleGeckoCrossSurfaceEdit]).
  ///
  /// Chromium e WebKit resolvem os dois casos nativamente, e lá a view não
  /// interfere (preserva a coluna-alvo e a afinidade de linha do próprio
  /// browser). Reproduzido em `test/cross_browser/`.
  late final bool _gecko = () {
    final userAgent = _adapter.userAgent ?? '';
    return userAgent.contains('Gecko/') && userAgent.contains('Firefox/');
  }();

  /// Uma região externa (cabeçalho/rodapé) também precisa manter sua página
  /// montada, sem deslocar a seleção estacionada do corpo.
  void pinDocumentPosition(int? position) {
    if (_disposed || position == _pinnedDocumentPosition) return;
    _pinnedDocumentPosition = position;
    reproject();
  }

  EditorState get state => _state;
  PageGraph get pageGraph => _pageGraph;

  /// Calcula uma alteração ainda não despachada com o MESMO compositor.
  /// Usado por campos que dependem das páginas que eles próprios deslocam.
  PageGraph previewDocument(PMNode document) =>
      _composer.compose(document, honorRenderedPageBreaks: false);
  bool get renderedPageBreakHintsValid => _renderedPageBreakHintsValid;
  int get visiblePageIndex {
    if (_pageColumns > 1) {
      final selected = _pageGraph.positionMap.pageOf(_state.selection.from);
      if (selected ~/ _pageColumns == _visiblePage ~/ _pageColumns) {
        return selected;
      }
    }
    return _visiblePage;
  }
  OfficeExtensionSet get extensions => _extensions;

  /// Roda um comando nomeado de extensão (o caminho da UI: botão de negrito,
  /// item de menu, barra de ferramentas).
  ///
  /// Devolve false quando o comando não existe OU não se aplica ao estado
  /// atual — a UI usa isso para desabilitar o botão em vez de fingir que a
  /// ação funcionou.
  bool runCommand(String name) {
    if (_disposed) return false;
    if (onHistoryCommand != null && (name == 'undo' || name == 'redo')) {
      return onHistoryCommand!(name == 'redo');
    }
    final command = _extensions.command(name);
    if (command == null) return false;
    syncSelectionFromDom();
    return command(_state, dispatch);
  }

  /// Puxa a seleção NATIVA para o modelo.
  ///
  /// Sem isto um comando agiria na seleção que o modelo guardou da última
  /// transação, não em onde o usuário está agora: o caminho do
  /// `beforeinput` lê a seleção nativa explicitamente, mas um comando
  /// (negrito, atalho, botão da barra) usa `state.selection`. Mover o
  /// cursor não gera transação — então, sem esta sincronização, o negrito
  /// cairia na posição errada em silêncio.
  ///
  /// Só a SELEÇÃO muda, nunca o documento; por isso não reprojeta.
  bool syncSelectionFromDom() {
    if (_disposed) return false;
    final native = _adapter.getNativeSelectionRange();
    final range = readNativeSelection(nativeRange: native);
    if (range == null) return false;
    final current = _state.selection;
    final backward = native?.isBackward;
    final anchor = backward == true ? range.to : range.from;
    final head = backward == true ? range.from : range.to;
    if (current.from == range.from && current.to == range.to &&
        (backward == null || current is! TextSelection || current.anchor == anchor)) return false;
    // Uma seleção RETANGULAR de células sobrevive à seleção nativa que o
    // browser continua esticando durante o arrasto: enquanto os dois
    // extremos do intervalo nativo estiverem dentro do retângulo, o modelo
    // continua sendo o de células. Sem esta guarda, o `selectionchange`
    // seguinte ao `pointermove` trocava a CellSelection por uma seleção de
    // texto atravessando células — e com ela sumiam o realce, a quickbar de
    // tabela e mesclar/dividir, que só existem sobre células.
    if (current is CellSelection &&
        _withinCellSelection(current, range.from) &&
        _withinCellSelection(current, range.to)) {
      return false;
    }
    _state = _state.apply(_state.tr
      ..setSelection(TextSelection.create(_state.doc, anchor, head)));
    host.classes.remove('$officeCssPrefix-node-selection');
    return true;
  }

  bool _withinCellSelection(CellSelection selection, int position) {
    for (final cellPos in selection.cellPositions) {
      final cell = _state.doc.nodeAt(cellPos);
      if (cell == null) continue;
      if (position >= cellPos && position <= cellPos + cell.nodeSize) {
        return true;
      }
    }
    return false;
  }

  /// Dá o foco à superfície editável e reescreve a seleção do MODELO nela.
  ///
  /// `focus()` nativo num `contenteditable` põe o caret no início do
  /// ELEMENTO (offset 0 do content box), e um caret em offset de elemento é
  /// desenhado com a altura do elemento inteiro — era o "cursor gigante"
  /// que aparecia ao entrar no rodapé. Reescrever a seleção logo em seguida
  /// devolve o caret à linha do modelo, com a altura da linha.
  /// Uma raiz coberta por uma sessão de cabeçalho/caixa continua paginando,
  /// mas não pode escrever a seleção nativa que pertence à sessão ativa.
  bool nativeSelectionEnabled = true;

  void focus() {
    if (_disposed || !nativeSelectionEnabled) return;
    // A primeira folha montada pode estar várias linhas acima da seleção.
    // Focá-la faz o navegador rolar antes de restaurarmos o Range correto.
    final position = _selectionDomPosition(_state.selection.head);
    DomNode? node = position?.node;
    DomElement? content;
    while (node != null && node != host) {
      if (node is DomElement &&
          node.classes.contains('$officeCssPrefix-page-content')) {
        content = node;
        break;
      }
      node = node.parentNode;
    }
    content ??= host.querySelector('.$officeCssPrefix-page-content');
    if (content != null) _adapter.focus(content);
    _writeSelection();
  }

  /// Aplica uma transação: novo estado → recompõe → reprojeta → restaura a
  /// seleção. É o ÚNICO caminho de mudança; a UI, os comandos e a entrada
  /// do teclado passam todos por aqui.
  void dispatch(Transaction transaction) {
    if (_disposed) return;
    final replacingAll =
        _state.selection is AllSelection && transaction.docChanged;
    prepareTransaction?.call(transaction);
    final focusedPage = _focusedPageIndex();
    final before = _state;
    _state = _state.apply(transaction);
    onTransaction?.call(transaction, before, _state);
    if (transaction.docChanged) {
      _caretPageAffinity = null;
      _verticalGoal = null;
      // `lastRenderedPageBreak` descreve o layout da última gravação feita
      // pelo Word. Qualquer mutação do documento torna o conjunto inteiro
      // obsoleto, inclusive mudanças de marca que não produzem StepMap.
      _renderedPageBreakHintsValid = false;
      // Recomposição INCREMENTAL: as páginas antes da menor posição tocada
      // pela transação são reusadas. Digitar na página 180 de 200 custa as
      // páginas 180+, não as 200.
      _composeAfter(transaction);
    }
    // Durante a composição a projeção pertence ao BROWSER: reconstruí-la
    // aqui destruiria os nós que o IME está usando para desenhar o
    // candidato, e a composição morreria no meio da palavra.
    if (!_composing) {
      // Selecionar um objeto não muda seu desenho. Recriar o DOM no
      // pointerdown interrompe click/dblclick e impede editar caixas.
      // Só remonte se o documento ou a janela de páginas tiver mudado.
      if (transaction.docChanged || _computeWindow() != _window) _project();
      _writeSelection();
      if (focusedPage != null) _restoreLostFocus(focusedPage);
    }
    if (replacingAll && _state.selection.empty) {
      (_scrollContainer ?? host).scrollTop = 0;
    }
    onStateChange?.call(_state);
  }

  /// A página (`data-page`) da superfície deste editor que detém o foco; ''
  /// quando o foco está no host fora de uma página; null sem foco aqui.
  String? _focusedPageIndex() {
    if (!nativeSelectionEnabled) return null;
    final focused = _adapter.document.querySelector(':focus');
    if (focused == null || !_containsNode(host, focused)) return null;
    return _ancestorWithClass(focused, '$officeCssPrefix-page')
            ?.getAttribute('data-page') ??
        '';
  }

  /// Devolve o foco perdido numa reprojeção.
  ///
  /// Reprojetar pode SUBSTITUIR a superfície que tinha o foco — Ctrl+A muda
  /// a janela de páginas e remonta todas. Chromium e WebKit devolvem o foco
  /// ao editing host quando a seleção é escrita nele; o Gecko não: o foco
  /// cai no `<body>` e a tecla seguinte (digitar sobre a seleção total) não
  /// chega ao editor. Só age quando o foco não foi para lugar nenhum — um
  /// campo da UI que o tomou de propósito fica com ele —, e prefere a MESMA
  /// página de antes, que continua na tela, para não rolar o documento.
  void _restoreLostFocus(String page) {
    if (_disposed || _adapter.hasFocus(host)) return;
    if (_adapter.document.querySelector(':focus') != null) return;
    DomElement? content = page.isEmpty
        ? null
        : host.querySelector('.$officeCssPrefix-page[data-page="$page"] '
            '.$officeCssPrefix-page-content');
    if (content == null) {
      DomNode? node = _selectionDomPosition(_state.selection.head)?.node;
      content = node == null
          ? null
          : _ancestorWithClass(node, '$officeCssPrefix-page-content');
    }
    content ??= host.querySelector('.$officeCssPrefix-page-content');
    if (content == null) return;
    _adapter.focus(content);
    _writeSelection();
  }

  /// Lê a seleção NATIVA e devolve o range no espaço do modelo, ou null
  /// quando o caret não está dentro da projeção (chrome da página,
  /// placeholder de uma página desmontada, fora do host).
  ({int from, int to})? readNativeSelection({DomNativeRange? nativeRange}) {
    final native = nativeRange ?? _adapter.getNativeSelectionRange();
    if (native == null) return null;
    // A seleção nativa é GLOBAL: pode pertencer a outro editor na página ou
    // apontar para uma projeção já substituída. Fora do host, ela não diz
    // nada sobre ESTE documento — mesma guarda do reconciliador.
    if (!_containsNode(host, native.startContainer)) return null;
    // A seleção total inclui as fronteiras do documento no modelo. No DOM
    // ela termina no texto, para não selecionar o espaço vazio da página.
    if (_state.selection is AllSelection) {
      final all = _allSelectionDomRange();
      if (all != null &&
          native.startContainer == all.from.node &&
          native.startOffset == all.from.offset &&
          native.endContainer == all.to.node &&
          native.endOffset == all.to.offset) {
        return (from: 0, to: _state.doc.content.size);
      }
    }
    final anchor =
        _positions.modelPositionAt(native.startContainer, native.startOffset);
    final head =
        _positions.modelPositionAt(native.endContainer, native.endOffset);
    if (anchor == null || head == null) return null;
    return (
      from: anchor < head ? anchor : head,
      to: anchor < head ? head : anchor
    );
  }

  /// [ancestor] contém [node]? Igualdade de nó, nunca identidade — o
  /// adaptador web cunha wrapper novo a cada acesso.
  static bool _containsNode(DomNode ancestor, DomNode node) {
    DomNode? current = node;
    while (current != null) {
      if (current == ancestor) return true;
      current = current.parentNode;
    }
    return false;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _paginationGeneration++;
    host.removeEventListener('beforeinput', _beforeInput);
    host.removeEventListener('keydown', _keyDown);
    host.removeEventListener('pointerdown', _pointerDown);
    host.removeEventListener('copy', _copy);
    host.removeEventListener('cut', _cut);
    host.removeEventListener('paste', _paste);
    host.removeEventListener('compositionstart', _compositionStart);
    host.removeEventListener('compositionend', _compositionEnd);
    host.removeEventListener('dblclick', _doubleClick);
    host.removeEventListener('mouseup', _mouseUp);
    if (_scroll != null) {
      (_scrollContainer ?? host).removeEventListener('scroll', _scroll!);
    }
    if (_selectionChange != null) {
      _adapter.document
          .removeEventListener('selectionchange', _selectionChange!);
    }
  }

  /// A janela de páginas montada agora. Null quando tudo está montado.
  PageWindow? get mountedWindow => _window;

  int _pageColumns = 1;
  int get pageColumns => _pageColumns;

  /// Disposição visual das folhas; não altera a paginação do documento.
  void setPageColumns(int columns) {
    if (_disposed || _composing) return;
    final nextColumns = columns < 1 ? 1 : columns;
    final previousPage = visiblePageIndex;
    final changed = nextColumns != _pageColumns;
    _pageColumns = nextColumns;
    if (changed && (_scrollContainer ?? host).scrollTop > 0) {
      (_scrollContainer ?? host).scrollTop = projectedPageTop(previousPage).round();
    }
    _visiblePage = _visiblePageIndex();
    final next = _computeWindow(_visiblePage);
    if (next != _window) {
      final container = _scrollContainer ?? host;
      final top = container.scrollTop;
      final left = container.scrollLeft;
      _project(_visiblePage);
      _writeSelection();
      container.scrollTop = top;
      container.scrollLeft = left;
    }
  }

  /// Topo da linha visual da página, incluindo o recuo do canvas. As
  /// folhas de tamanhos distintos compartilham a altura da maior da linha.
  double projectedPageTop(int pageIndex) {
    var top = _renderer.scrollTopInsetPx;
    final stop = (pageIndex ~/ _pageColumns) * _pageColumns;
    for (var first = 0; first < stop; first += _pageColumns) {
      top += _projectedRowHeight(first) + _renderer.pageGapPx;
    }
    return top;
  }

  double _projectedRowHeight(int first) {
    var height = 0.0;
    for (var i = first;
        i < first + _pageColumns && i < _pageGraph.pages.length;
        i++) {
      final value = (_pageGraph.pages[i].setup.heightTwips /
              20.0 * _renderer.pxPerPt * 100).round() / 100.0;
      if (value > height) height = value;
    }
    return height;
  }

  /// Reprojeta o grafo CORRENTE sem recompor.
  ///
  /// Existe para uma mudança que é só de PROJEÇÃO: entrar no modo
  /// cabeçalho/rodapé desliga o `contenteditable` do corpo, e isso é um
  /// atributo escrito pelo renderer, não uma mudança de documento. Recompor
  /// para trocar um atributo custaria a paginação inteira (centenas de ms num
  /// DOCX longo) sem produzir um grafo diferente. Durante composição IME a
  /// projeção pertence ao browser e a chamada é ignorada — a mesma regra do
  /// `dispatch`.
  void reproject() {
    if (_disposed || _composing) return;
    _project();
    _writeSelection();
  }

  /// Zoom altera apenas twips → pixels; conserva documento e histórico.
  void setProjectionScale(double pxPerPt) {
    if (_disposed || !pxPerPt.isFinite || pxPerPt <= 0) return;
    _renderer.pxPerPt = pxPerPt;
    reproject();
  }

  /// Recompõe outra geometria/fonte sem recriar estado, plugins ou histórico.
  /// IME conserva sua projeção até o fim da composição; o chamador pode
  /// tentar novamente no próximo refresh.
  bool reconfigureLayout(LayoutComposer composer) {
    if (_disposed || _composing) return false;
    final restoreFocus = nativeSelectionEnabled && _adapter.hasFocus(host);
    _paginationGeneration++;
    _composer = composer;
    _renderedPageBreakHintsValid = false;
    _compose();
    reproject();
    if (restoreFocus) focus();
    return true;
  }

  /// True enquanto uma composição IME está em curso. Enquanto for true, a
  /// projeção NÃO é reconstruída.
  bool get isComposing => _composing;

  // -- laço -----------------------------------------------------------------

  void _compose() {
    final policy = progressive;
    if (policy == null) {
      _pageGraph = _composer.compose(
        _state.doc,
        honorRenderedPageBreaks: _renderedPageBreakHintsValid,
      );
      return;
    }
    // Progressivo: compõe só as primeiras páginas, projeta, e o laço de
    // fatias completa o resto no event loop — a contagem cresce como no
    // Word.
    _pageGraph = _composer.compose(
      _state.doc,
      honorRenderedPageBreaks: _renderedPageBreakHintsValid,
      maxPages: policy.initialPages,
    );
    if (_pageGraph.isPartial) {
      _schedulePaginationSlices(policy);
    } else {
      onPaginationProgress?.call(_pageGraph.pages.length, true);
    }
  }

  void _schedulePaginationSlices(OfficeProgressivePagination policy) {
    final generation = ++_paginationGeneration;
    onPaginationProgress?.call(_pageGraph.pages.length, false);
    Future<void> run() async {
      while (!_disposed &&
          generation == _paginationGeneration &&
          _pageGraph.isPartial) {
        await Future<void>.delayed(Duration.zero);
        if (_disposed ||
            generation != _paginationGeneration ||
            !_pageGraph.isPartial) {
          return;
        }
        // Durante composição IME a projeção pertence ao browser; a fatia
        // espera a próxima volta do event loop.
        if (_composing) continue;
        _pageGraph = _composer.composeContinue(
          _state.doc,
          _pageGraph,
          maxPages: _pageGraph.pages.length + policy.pagesPerSlice,
        );
        _project();
        _writeSelection();
        onPaginationProgress?.call(
            _pageGraph.pages.length, !_pageGraph.isPartial);
      }
    }

    unawaited(run());
  }

  /// Recompõe a partir da menor posição que a transação tocou.
  void _composeAfter(Transaction transaction) {
    if (_pageGraph.isPartial) {
      // Uma edição no meio da paginação progressiva: o reuso incremental
      // convergiria contra um grafo SEM cauda e declararia o documento
      // completo faltando páginas. Cancela as fatias e recompõe inteiro —
      // a edição já invalidou os hints, então é a composição natural.
      _paginationGeneration++;
      _pageGraph = _composer.compose(
        _state.doc,
        honorRenderedPageBreaks: false,
      );
      onPaginationProgress?.call(_pageGraph.pages.length, true);
      return;
    }
    final changed = _changedRange(transaction);
    if (changed == null) {
      // Marcas/atributos não descrevem a extensão afetada no StepMap.
      // Reutilizar o sufixo nesse caso pode conservar páginas já obsoletas.
      _pageGraph =
          _composer.compose(_state.doc, honorRenderedPageBreaks: false);
      return;
    }
    _pageGraph = _composer.composeIncremental(
      _state.doc,
      previous: _pageGraph,
      changedFromDocPos: changed.$1,
      changedToDocPos: changed.$2,
    );
  }

  /// Limites das alterações nas coordenadas FINAIS da transação, incluindo
  /// mudanças distantes. Um mapa vazio exige recomposição conservadora.
  static (int, int)? _changedRange(Transaction transaction) {
    int? smallest;
    int? largest;
    final maps = transaction.mapping.maps;
    for (var i = 0; i < maps.length; i++) {
      var hasRange = false;
      final remaining = transaction.mapping.slice(i + 1);
      maps[i].forEach((oldStart, oldEnd, newStart, newEnd) {
        hasRange = true;
        final start = remaining.map(newStart, -1);
        final end = remaining.map(newEnd, 1);
        if (smallest == null || start < smallest!) smallest = start;
        if (largest == null || end > largest!) largest = end;
      });
      if (!hasRange) return null;
    }
    return smallest == null ? null : (smallest!, largest!);
  }

  void _project([int? visiblePage]) {
    _window = _computeWindow(visiblePage ?? _visiblePage);
    _renderer.render(_pageGraph, host, window: _window);
    onProjection?.call();
  }

  /// A janela em volta da página visível, mais as páginas FIXADAS.
  ///
  /// Nunca desmontar a página da seleção é o que impede o caret de sumir: o
  /// mapa de posições devolve null em página desmontada, e o contrato é que
  /// o chamador monte — aqui o chamador somos nós. Mas a seleção FIXA a
  /// página, não estica a faixa: um caret na página 0 com o viewport na 150
  /// manteria 151 páginas montadas, e a virtualização não serviria para
  /// nada.
  PageWindow? _computeWindow([int? visiblePage]) {
    final policy = virtualization;
    if (policy == null) return null;
    final total = _pageGraph.pages.length;
    if (total == 0) return null;

    final visible = visiblePage ?? _visiblePageIndex();
    final rowStart = (visible ~/ _pageColumns) * _pageColumns;
    var first = rowStart - policy.radius * _pageColumns;
    var last = rowStart + (policy.radius + 1) * _pageColumns - 1;
    final container = _scrollContainer ?? host;
    final bottom = container.scrollTop + container.clientHeight;
    var rowTop = projectedPageTop(rowStart);
    for (var row = rowStart; row < total && rowTop < bottom;
        row += _pageColumns) {
      last = row + (policy.radius + 1) * _pageColumns - 1;
      rowTop += _projectedRowHeight(row) + _renderer.pageGapPx;
    }
    if (first < 0) first = 0;
    if (last > total - 1) last = total - 1;

    final pinned = <int>{};
    for (final position in [
      _state.selection.from,
      _state.selection.to,
      if (_pinnedDocumentPosition != null) _pinnedDocumentPosition!
    ]) {
      final page = _pageGraph.positionMap.pageOf(position);
      if (page < first || page > last) pinned.add(page);
    }
    return PageWindow(firstPage: first, lastPage: last, pinned: pinned);
  }

  /// Qual página está no topo do viewport.
  ///
  /// A geometria do DOM é autoritativa. Um DOCX pode trocar o tamanho da
  /// folha entre seções; dividir o scroll pela altura da primeira página
  /// acumula erro e passa a anunciar a página anterior em documentos longos.
  /// A busca binária mede no máximo O(log n) folhas/placeholders e funciona
  /// igualmente com a janela virtualizada, pois os placeholders preservam a
  /// geometria real de cada página.
  int _visiblePageIndex() {
    if (_pageGraph.pages.isEmpty) return 0;
    final container = _scrollContainer ?? host;
    final scrollTop = container.scrollTop;
    if (scrollTop <= _renderer.scrollTopInsetPx) return 0;
    final measured = _visiblePageIndexFromDom(container);
    if (measured != null) return measured;

    // Adaptadores sem layout (VM/fakes) não oferecem retângulos DOM. O
    // fallback reproduz a projeção página a página, inclusive seções com
    // alturas distintas, usando a mesma precisão serializada pelo renderer.
    final relativeScroll =
        scrollTop - _renderer.scrollTopInsetPx + _pageCrossingTolerancePx;
    var nextPageTop = 0.0;
    for (var index = _pageColumns;
        index < _pageGraph.pages.length; index += _pageColumns) {
      nextPageTop += _projectedRowHeight(index - _pageColumns) +
          _renderer.pageGapPx;
      if (relativeScroll < nextPageTop) {
        return relativeScroll >= nextPageTop - _renderer.pageGapPx
            ? index : index - _pageColumns;
      }
    }
    return ((_pageGraph.pages.length - 1) ~/ _pageColumns) * _pageColumns;
  }

  static const double _pageCrossingTolerancePx = 1.0;

  int? _visiblePageIndexFromDom(DomElement container) {
    final pages = <DomElement>[];
    for (final node in host.childNodes) {
      if (node is DomElement && node.getAttribute('data-page') != null) {
        pages.add(node);
      }
    }
    if (pages.isEmpty) return null;

    int pageNumberAt(int index) =>
        int.tryParse(pages[index].getAttribute('data-page') ?? '') ?? index;
    double? topAt(int index) {
      final bounds =
          _adapter.getElementBounds(pages[index], relativeTo: container);
      final top = bounds?['top'];
      return top is num ? top.toDouble() : null;
    }

    if (pages.length == 1) return pageNumberAt(0);
    final firstTop = topAt(0);
    final lastTop = topAt(pages.length - 1);
    // O fake DOM devolve o mesmo retângulo para todos os elementos. Isso não
    // é geometria utilizável e deve seguir para o fallback determinístico.
    if (firstTop == null || lastTop == null || lastTop <= firstTop) return null;

    var low = 0;
    var high = pages.length - 1;
    var visible = 0;
    while (low <= high) {
      final middle = low + ((high - low) >> 1);
      final top = topAt(middle);
      if (top == null) return null;
      if (top <= _pageCrossingTolerancePx) {
        visible = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    // Se o viewport começa no intervalo entre linhas, a linha anterior já
    // saiu inteira da tela. Anunciar essa linha dá a impressão de que a
    // navegação/zoom voltou uma ou várias páginas.
    final row = (visible ~/ _pageColumns) * _pageColumns;
    if (row + _pageColumns < pages.length) {
      var bottom = double.negativeInfinity;
      for (var i = row; i < row + _pageColumns; i++) {
        final bounds = _adapter.getElementBounds(pages[i], relativeTo: container);
        final top = bounds?['top'];
        final height = bounds?['height'];
        if (top is! num || height is! num) { bottom = double.infinity; break; }
        if (top + height > bottom) bottom = (top + height).toDouble();
      }
      if (bottom <= _pageCrossingTolerancePx) visible = row + _pageColumns;
    }
    return ((pageNumberAt(visible) ~/ _pageColumns) * _pageColumns)
        .clamp(0, _pageGraph.pages.length - 1);
  }

  void _handleScroll(DomEvent event) {
    if (_disposed || _composing) return;
    final visible = _visiblePageIndex();
    if (visible != _visiblePage) {
      _visiblePage = visible;
      onVisiblePageChange?.call(visible);
    }
    final next = _computeWindow(visible);
    if (next == null || next == _window) return;
    final container = _scrollContainer ?? host;
    final scrollTop = container.scrollTop;
    final scrollLeft = container.scrollLeft;
    _renderer.render(_pageGraph, host, window: next);
    _window = next;
    onProjection?.call();
    _writeSelection();
    container.scrollTop = scrollTop;
    container.scrollLeft = scrollLeft;
  }

  /// Escreve a seleção do MODELO na seleção nativa. Uma posição em página
  /// não montada simplesmente não é escrita — a virtualização monta a
  /// janela e a próxima projeção resolve.
  void _writeSelection() {
    final selection = _state.selection;
    // A seleção de objeto usa as alças, nunca um caret. O Range de uma
    // âncora flutuante pode colapsar ao lado de uma imagem alta; mantenha
    // o foco para Delete/setas/copiar, mas não pinte esse cursor nativo.
    if (selection is NodeSelection) {
      host.classes.add('$officeCssPrefix-node-selection');
    } else {
      host.classes.remove('$officeCssPrefix-node-selection');
    }
    if (!nativeSelectionEnabled) return;
    final all = selection is AllSelection ? _allSelectionDomRange() : null;
    // Cell ranges include block boundaries with no DOM text position. Use
    // the first cell's actual text endpoints for native focus; the overlay
    // continues to represent the full rectangular selection.
    var nativeFrom = selection.from, nativeTo = selection.to;
    if (selection is CellSelection) {
      final start = Selection.findFrom(_state.doc.resolve(nativeFrom), 1, true);
      final end = Selection.findFrom(_state.doc.resolve(nativeTo), -1, true);
      if (start != null && end != null && start.from <= end.to &&
          start.from >= selection.from && end.to <= selection.to) {
        nativeFrom = start.from;
        nativeTo = end.to;
      }
    }
    final from = all?.from ?? _selectionDomPosition(nativeFrom);
    final to = all?.to ??
        (nativeFrom == nativeTo ? from : _selectionDomPosition(nativeTo));
    if (from == null || to == null) return;
    // A seleção nativa no contenteditable pode tomar o foco de um campo
    // da UI (Localizar/Substituir, por exemplo). Isto também acontece nas
    // projeções assíncronas de rolagem e paginação, fora do evento input.
    // Preserve o campo e seu caret; `focus()` explícito do editor continua
    // funcionando porque já focou a página antes de chegar aqui.
    final focused = _adapter.document.querySelector(':focus');
    final preserveFocus = focused != null &&
        const ['INPUT', 'TEXTAREA', 'SELECT']
            .contains(focused.tagName.toUpperCase()) &&
        !_containsNode(host, focused);
    final directional = _adapter;
    if (directional is DomDirectionalSelectionAdapter && selection is TextSelection) {
      final backward = selection.anchor > selection.head;
      final anchor = backward ? to : from;
      final head = backward ? from : to;
      (directional as DomDirectionalSelectionAdapter).setDirectionalSelection(
          anchor.node, anchor.offset, head.node, head.offset);
    } else {
      _adapter.setSelectionByNodes(from.node, from.offset, to.node, to.offset);
    }
    if (preserveFocus) _adapter.focus(focused);
  }

  ({DomTextPosition from, DomTextPosition to})? _allSelectionDomRange() {
    final surfaces = host.querySelectorAll('.$officeCssPrefix-page-content');
    if (surfaces.isEmpty) return null;
    final from =
        _positions.domPositionFor(host, Selection.atStart(_state.doc).from);
    final to = _positions.domPositionFor(host, Selection.atEnd(_state.doc).to);
    return (
      from: from ?? DomTextPosition(surfaces.first, 0),
      to: to ?? DomTextPosition(surfaces.last, surfaces.last.childNodes.length),
    );
  }

  // -- entrada --------------------------------------------------------------

  /// Clicar num OBJETO (imagem, caixa de texto) seleciona o NÓ, como no
  /// Word — não um ponto de texto ao lado dele.
  ///
  /// Sem isto, clicar numa imagem colocava o caret num dos lados e todo o
  /// vocabulário de objeto (moldura, alças, Delete que apaga a figura)
  /// ficava inacessível. Os objetos são `contenteditable=false`, então o
  /// browser sozinho não produz nenhuma seleção útil sobre eles.
  void _handlePointerDown(DomEvent event) {
    if (_disposed || _composing) return;
    _shiftClickAnchor = event is DomMouseEvent &&
            event.shiftKey &&
            event.button == 0 &&
            _state.selection is TextSelection
        ? _state.selection.anchor
        : null;
    final target = event.target;
    if (target == null) return;
    if (_state.selection is CellSelection) {
      // A real click starts a new caret/drag. Selectionchange alone (including
      // a collapsed DOM range for an empty cell) must keep the cell selection.
      dispatch(_state.tr..setSelection(TextSelection.create(
          _state.doc, _state.selection.from)));
    }
    final element = _objectElementAt(target);
    if (element == null) return;
    final pos = _objectModelPosition(element);
    if (pos == null) return;
    final resolved = _state.doc.resolve(_clamp(pos, _state.doc));
    final node = resolved.nodeAfter;
    if (node == null || !NodeSelection.isSelectable(node)) return;
    // O browser não deve iniciar uma seleção de texto por cima do objeto: o
    // arrasto a partir daqui pertence ao redimensionamento/reposicionamento.
    event.preventDefault();
    dispatch(_state.tr..setSelection(NodeSelection.create(_state.doc, pos)));
  }

  /// Shift+clique em OUTRA página estende a seleção até o ponto clicado.
  ///
  /// Cada página é um `contenteditable` próprio, e a extensão nativa não sai
  /// do editing host da âncora: o Chromium e o WebKit param o foco no fim da
  /// página da âncora, o Firefox recomeça a seleção na página clicada. A
  /// âncora guardada no `pointerdown` e o ponto do clique dão a seleção que
  /// o usuário pediu; o modelo a aplica (e a escreve no DOM, onde o Chromium
  /// e o Firefox a aceitam por script — o WebKit não, achado W2).
  void _handleMouseUp(DomEvent event) {
    final anchor = _shiftClickAnchor;
    _shiftClickAnchor = null;
    if (_disposed || _composing || anchor == null) return;
    if (event is! DomMouseEvent || !event.shiftKey || event.button != 0) return;
    final hit = _adapter.caretRangeFromPoint(event.clientX, event.clientY);
    if (hit == null || !_containsNode(host, hit.startContainer)) return;
    final page = _positions.pageIndexOf(hit.startContainer);
    final head =
        _positions.modelPositionAt(hit.startContainer, hit.startOffset);
    if (page == null || head == null || head == anchor) return;
    final clamped = _clamp(anchor, _state.doc);
    if (_pageGraph.positionMap.pageOf(clamped) == page) return;
    if (!_isSafeCellRange(clamped < head ? clamped : head,
        clamped < head ? head : clamped)) {
      return;
    }
    _caretPageAffinity = (position: head, page: page, lineStart: null);
    dispatch(_state.tr
      ..setSelection(TextSelection.create(_state.doc, clamped, head)));
    focus();
  }

  /// Duplo clique: a palavra nunca atravessa o parágrafo (nem uma quebra
  /// manual de linha).
  ///
  /// Cada bloco e cada linha da projeção são `position:absolute`. O WebKit
  /// não enxerga fronteira de parágrafo entre caixas posicionadas na busca
  /// de palavra: com "…a tela mostra." seguido do parágrafo "alfa beta", o
  /// duplo clique em "alfa" selecionava "mostra.alfa" (UAX #29 junta letras
  /// em volta do ponto), e em "gama" antes de "delta" selecionava
  /// "gamadelta". O browser continua escolhendo a palavra; aqui só recortamos
  /// o resultado ao textblock do ponto clicado e às `hardBreak` em volta
  /// dele. Em Chromium/Firefox a seleção nativa já está dentro do bloco e
  /// nada muda.
  void _handleDoubleClick(DomEvent event) {
    if (_disposed || _composing || event is! DomMouseEvent) return;
    if (_state.selection is CellSelection) return;
    final range = readNativeSelection();
    if (range == null || range.from == range.to) return;
    final hit = _adapter.caretRangeFromPoint(event.clientX, event.clientY);
    if (hit == null || !_containsNode(host, hit.startContainer)) return;
    final clicked =
        _positions.modelPositionAt(hit.startContainer, hit.startOffset);
    if (clicked == null) return;
    final resolved = _state.doc.resolve(_clamp(clicked, _state.doc));
    final block = resolved.parent;
    if (!block.inlineContent) return;
    var from = range.from < resolved.start() ? resolved.start() : range.from;
    var to = range.to > resolved.end() ? resolved.end() : range.to;
    var offset = resolved.start();
    for (final child in block.children) {
      if (child.type.name == 'hardBreak') {
        if (offset < clicked && offset + child.nodeSize > from) {
          from = offset + child.nodeSize;
        } else if (offset >= clicked && offset < to) {
          to = offset;
        }
      }
      offset += child.nodeSize;
    }
    if (from >= to || (from == range.from && to == range.to)) return;
    final backward = _adapter.getNativeSelectionRange()?.isBackward == true;
    dispatch(_state.tr
      ..setSelection(TextSelection.create(
          _state.doc, backward ? to : from, backward ? from : to)));
  }

  /// A posição do NÓ de um objeto projetado.
  ///
  /// A caixa de texto flutuante é filha do FRAGMENTO, não da linha: o mapa de
  /// posições sobe até `.dq-office-line` e devolve null para ela. Era por isso
  /// que clicar numa caixa não a selecionava — e sem [NodeSelection] não há
  /// moldura, alça, ícone de layout nem arrasto. O renderer carimba
  /// `data-doc-pos` justamente nesses visuais; ler a âncora é o caminho
  /// direto, e o mapa continua respondendo pelos objetos que vivem na linha
  /// (a imagem inline).
  int? _objectModelPosition(DomElement element) {
    final declared = int.tryParse(element.getAttribute('data-doc-pos') ?? '');
    if (declared != null && declared >= 0) return declared;
    return _positions.modelPositionAt(element, 0);
  }

  /// O elemento de objeto que contém [node], ou null.
  DomElement? _objectElementAt(DomNode node) {
    DomNode? current = node;
    while (current != null) {
      if (current is DomElement &&
          (current.classes.contains('$officeCssPrefix-image') ||
              current.classes.contains('$officeCssPrefix-text-box'))) {
        return current;
      }
      if (current == host) break;
      current = current.parentNode;
    }
    return null;
  }

  /// Atalhos das extensões. Só cancela o evento quando um comando REALMENTE
  /// tratou a tecla — cancelar o que não se tratou quebraria navegação,
  /// atalhos do browser e acessibilidade.
  void _handleKeyDown(DomEvent event) {
    if (_disposed || event is! DomKeyboardEvent) return;
    if (!event.isComposing && (onToolKeyDown?.call(event) ?? false)) {
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    // Com um OBJETO selecionado o teclado age sobre o nó, não sobre texto:
    // Delete/Backspace apagam a figura e as setas saem dela para o texto
    // vizinho. O `beforeinput` não cobre isso de forma confiável porque o
    // objeto é `contenteditable=false`.
    if (!event.isComposing && _handleObjectKey(event)) {
      event.preventDefault();
      return;
    }
    // Durante composição IME o keydown carrega a tecla física (keyCode 229
    // em vários browsers): disparar atalho aqui agiria no meio de uma
    // palavra sendo composta.
    if (event.isComposing) return;
    final key = event.key.toLowerCase();
    if (onHistoryCommand != null &&
        (event.ctrlKey || event.metaKey) &&
        !event.altKey &&
        (key == 'z' || (key == 'y' && !event.shiftKey))) {
      event.preventDefault();
      onHistoryCommand!(key == 'y' || event.shiftKey);
      return;
    }
    syncSelectionFromDom();
    if (_state.selection is CellSelection &&
        !event.ctrlKey && !event.metaKey && !event.altKey &&
        (event.key == 'Backspace' || event.key == 'Delete')) {
      event.preventDefault();
      _deleteSelectedCells(backward: event.key == 'Backspace');
      return;
    }
    if (_gecko && _handleGeckoCrossSurfaceEdit(event)) {
      event.preventDefault();
      return;
    }
    if (_extendForwardCellSelection(event) || _handleRotatedCellArrow(event) ||
        _handleDocumentBoundaryKey(event) || _handleParagraphKey(event) ||
        _handlePageArrow(event) || _handlePageKey(event) ||
        _handleWordArrow(event)) {
      event.preventDefault();
      return;
    }
    // Cada página é um contenteditable separado. Nas bordas desses
    // elementos o browser pode não emitir beforeinput para Backspace/Delete.
    // A junção pertence ao modelo, inclusive entre páginas diferentes.
    if (!event.ctrlKey &&
        !event.metaKey &&
        !event.altKey &&
        !event.isComposing &&
        _state.selection.empty &&
        (event.key == 'Backspace' || event.key == 'Delete')) {
      final cursor = _state.selection.fromRes;
      final backward = event.key == 'Backspace';
      if (cursor.depth == 1 &&
          cursor.parent.isTextblock &&
          (backward
              ? cursor.parentOffset == 0
              : cursor.parentOffset == cursor.parent.content.size)) {
        final neighbor =
            _state.doc.resolve(backward ? cursor.before() : cursor.after());
        if ((backward ? neighbor.nodeBefore : neighbor.nodeAfter)
                ?.isTextblock ==
            true) {
          final tr = _transactionFor(
              backward
                  ? OfficeInputAction.deleteBackward
                  : OfficeInputAction.deleteForward,
              (from: cursor.pos, to: cursor.pos),
              null);
          if (tr != null && tr.docChanged) {
            event.preventDefault();
            dispatch(tr);
            return;
          }
        }
      }
    }
    // Como no Word: Tab percorre células e acrescenta uma linha no fim;
    // Shift+Tab navega para trás sem sair do documento.
    if (event.key == 'Tab' &&
        !event.ctrlKey &&
        !event.metaKey &&
        !event.altKey &&
        _moveAcrossTableCell(backward: event.shiftKey)) {
      event.preventDefault();
      return;
    }
    final handled = _extensions.handleKey(
      key: event.key,
      ctrl: event.ctrlKey,
      meta: event.metaKey,
      shift: event.shiftKey,
      alt: event.altKey,
      state: _state,
      dispatch: dispatch,
    );
    if (handled) event.preventDefault();
  }

  /// Gecko: uma seleção que atravessa superfícies editáveis (páginas) não é
  /// editável pelo browser.
  ///
  /// Cada página é um `contenteditable` próprio. Com a seleção indo de uma
  /// página a outra — Ctrl+A, Shift+clique ou Shift+seta através da quebra
  /// de página —, o Firefox não dispara `beforeinput` para a tecla
  /// digitada, Backspace, Delete ou Enter: a tecla some (e o foco cai no
  /// `<body>`). Chromium e WebKit disparam o `beforeinput` normalmente. Aqui
  /// a tecla vira a MESMA transação que o `beforeinput` produziria.
  bool _handleGeckoCrossSurfaceEdit(DomKeyboardEvent event) {
    if (event.ctrlKey || event.metaKey) return false;
    final selection = _state.selection;
    if (selection.empty || selection is CellSelection ||
        selection is NodeSelection) {
      return false;
    }
    final key = event.key;
    final printable = key.characters.length == 1;
    final action = printable
        ? OfficeInputAction.insertText
        : switch (key) {
            'Backspace' => OfficeInputAction.deleteBackward,
            'Delete' => OfficeInputAction.deleteForward,
            'Enter' => event.shiftKey
                ? OfficeInputAction.insertLineBreak
                : OfficeInputAction.insertParagraph,
            _ => null,
          };
    if (action == null) return false;
    if (selection is! AllSelection) {
      final native = _adapter.getNativeSelectionRange();
      if (native == null) return false;
      final start = _ancestorWithClass(
          native.startContainer, '$officeCssPrefix-page-content');
      final end = _ancestorWithClass(
          native.endContainer, '$officeCssPrefix-page-content');
      if (start == null || end == null || start == end) return false;
    }
    final transaction = _transactionFor(
        action, (from: selection.from, to: selection.to), printable ? key : null);
    if (transaction == null) return false;
    dispatch(transaction);
    focus();
    _revealSelectionHead();
    return true;
  }

  /// Each page is a separate editable surface; native Home/End cannot
  /// navigate the document as a whole. The active view also scopes this to
  /// the header/footer or text box currently being edited.
  bool _handleDocumentBoundaryKey(DomKeyboardEvent event) {
    if ((!event.ctrlKey && !event.metaKey) ||
        event.altKey ||
        (event.key != 'Home' && event.key != 'End')) return false;
    final end = event.key == 'End';
    final boundary =
        end ? Selection.atEnd(_state.doc) : Selection.atStart(_state.doc);
    final next = event.shiftKey
        ? TextSelection.between(_state.doc.resolve(_state.selection.anchor),
            _state.doc.resolve(boundary.head))
        : boundary;
    // An explicit jump to the end needs the still uncomposed tail, rather
    // than treating the last page of the initial pagination slice as EOF.
    if (end && _pageGraph.isPartial) {
      _paginationGeneration++;
      _pageGraph = _composer.composeContinue(_state.doc, _pageGraph);
      _project();
      onPaginationProgress?.call(
          _pageGraph.pages.length, !_pageGraph.isPartial);
    }
    dispatch(_state.tr..setSelection(next));
    focus();
    _revealSelectionHead();
    return true;
  }

  /// Word uses Ctrl+Up/Down (Cmd on macOS) for paragraph navigation,
  /// including across visual line/page breaks and between table cells.
  bool _handleParagraphKey(DomKeyboardEvent event) {
    if ((!event.ctrlKey && !event.metaKey) ||
        event.altKey ||
        (event.key != 'ArrowUp' && event.key != 'ArrowDown')) return false;
    final backward = event.key == 'ArrowUp';
    final selection = _state.selection;
    var head = !event.shiftKey && !selection.empty
        ? (backward ? selection.fromRes : selection.toRes)
        : selection.headRes;
    int destination;
    if (head.parent.isTextblock) {
      if (backward && head.parentOffset > 0) {
        destination = head.start();
      } else {
        final edge = backward ? head.before() : head.after();
        final neighbor = Selection.findFrom(
            _state.doc.resolve(edge), backward ? -1 : 1, true);
        if (neighbor != null) {
          head = neighbor.headRes;
          destination = head.parent.isTextblock ? head.start() : head.pos;
        } else {
          destination = backward ? head.start() : head.end();
        }
      }
    } else {
      final neighbor = Selection.findFrom(head, backward ? -1 : 1, true);
      if (neighbor == null) {
        head = (backward
                ? Selection.atStart(_state.doc)
                : Selection.atEnd(_state.doc))
            .headRes;
        if (!head.parent.isTextblock) return true;
        destination = head.pos;
      } else {
        head = neighbor.headRes;
        destination = head.parent.isTextblock ? head.start() : head.pos;
      }
    }
    final next = event.shiftKey
        ? TextSelection.between(_state.doc.resolve(selection.anchor),
            _state.doc.resolve(destination))
        : TextSelection.create(_state.doc, destination);
    _composeThroughPosition(destination);
    dispatch(_state.tr..setSelection(next));
    focus();
    _revealSelectionHead();
    return true;
  }

  /// A forward cell rectangle follows the origin cell's text axes, even
  /// when its moving end enters a cell with a different text direction.
  /// Backward selections can return to the original partial text range in
  /// Word; that transition needs a text anchor rather than a grid-only move.
  bool _extendForwardCellSelection(DomKeyboardEvent event) {
    final selection = _state.selection;
    if (!event.shiftKey || event.ctrlKey || event.metaKey || event.altKey ||
        selection is! CellSelection ||
        selection.anchorCellPos > selection.headCellPos) return false;
    final (dx, dy) = switch (event.key) {
      'ArrowLeft' => (-1, 0),
      'ArrowRight' => (1, 0),
      'ArrowUp' => (0, -1),
      'ArrowDown' => (0, 1),
      _ => (0, 0),
    };
    if (dx == 0 && dy == 0) return false;
    final map = OfficeTableMap.at(_state.doc, selection.anchorCellPos + 1);
    final anchor = map?.cellAt(selection.anchorCellPos + 1);
    final head = map?.cellAt(selection.headCellPos + 1);
    if (map == null || anchor == null || head == null) return false;
    final word = anchor.node.attrs['word'];
    final direction = word is Map ? word['textDirection'] : null;
    final (columnStep, rowStep) = switch (direction) {
      'tbRl' => (dy, -dx),
      'btLr' => (-dy, dx),
      _ => (dx, dy),
    };
    final row = rowStep > 0 ? head.rowEnd :
        rowStep < 0 ? head.row - 1 : head.row;
    final column = columnStep > 0 ? head.columnEnd :
        columnStep < 0 ? head.column - 1 : head.column;
    OfficeTableCell? target;
    for (final cell in map.cells) {
      if (!cell.isMergeContinuation && cell.covers(row, column)) {
        target = cell;
        break;
      }
    }
    // Crossing outside the table or back through the text origin is not
    // a rectangular cell-selection operation.
    if (target == null || target.pos < selection.anchorCellPos) return false;
    if (!selectCellRange(_state, dispatch,
        selection.anchorCellPos + 1, target.pos + 1)) return false;
    focus();
    _revealSelectionHead();
    return true;
  }

  /// CSS transforms do not rotate the browser's keyboard navigation axes.
  /// Along the rotated inline axis, move by graphemes in model order. Across
  /// it, choose a caret on the nearest visual column at the same screen Y.
  bool _handleRotatedCellArrow(DomKeyboardEvent event) {
    if (event.ctrlKey || event.metaKey || event.altKey ||
        !const {'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'}.contains(event.key)) return false;
    final selection = _state.selection;
    if (selection is! TextSelection) return false;
    final head = selection.headRes;
    var depth = head.depth;
    while (depth > 0 && head.node(depth).type.name != 'tableCell') depth--;
    if (depth == 0) return false;
    final cell = head.node(depth);
    final word = cell.attrs['word'];
    final direction = word is Map ? word['textDirection'] : null;
    if (direction != 'tbRl' && direction != 'btLr') return false;
    final positions = _cellCaretPositions(cell, head.start(depth));
    int? destination;
    if (event.key == 'ArrowUp' || event.key == 'ArrowDown') {
      final forward = (event.key == 'ArrowDown') == (direction == 'tbRl');
      if (!selection.empty && !event.shiftKey) {
        destination = forward ? selection.to : selection.from;
      } else {
        for (final pos in forward ? positions : positions.reversed) {
          if (forward ? pos > selection.head : pos < selection.head) {
            destination = pos;
            break;
          }
        }
      }
    } else {
      Map<String, dynamic>? bounds(int pos) {
        final location = _selectionDomPosition(pos);
        return location == null ? null : _adapter.getRangeBounds(
            location.node, location.offset, location.node, location.offset);
      }
      final origin = bounds(selection.head);
      if (origin != null) {
        double center(Map<String, dynamic> rect, String start, String size) =>
            (rect[start] as num).toDouble() + (rect[size] as num).toDouble() / 2;
        final x = center(origin, 'left', 'width');
        final y = center(origin, 'top', 'height');
        var best = double.infinity;
        for (final pos in positions) {
          final rect = bounds(pos);
          if (rect == null) continue;
          final delta = (center(rect, 'left', 'width') - x) *
              (event.key == 'ArrowRight' ? 1 : -1);
          if (delta < 2) continue;
          final score = delta * 10000 + (center(rect, 'top', 'height') - y).abs();
          if (score < best) { best = score; destination = pos; }
        }
      }
    }
    if (destination == null) {
      return event.key == 'ArrowUp' || event.key == 'ArrowDown'
          ? _leaveRotatedCellVertically(selection, event)
          : _leaveRotatedCellHorizontally(selection, event);
    }
    dispatch(_state.tr..setSelection(TextSelection.create(_state.doc,
        event.shiftKey ? selection.anchor : destination, destination)));
    focus();
    _revealSelectionHead();
    return true;
  }

  List<int> _cellCaretPositions(PMNode cell, int contentStart) {
    final positions = <int>[];
    cell.descendants((node, offset, parent, index) {
      if (!node.isTextblock) return true;
      final start = contentStart + offset + 1;
      positions.add(start);
      var consumed = 0;
      for (final character in node.textBetween(0, node.content.size,
          leafText: (_) => '\uFFFC').characters) {
        consumed += character.length;
        positions.add(start + consumed);
      }
      return false;
    });
    return positions;
  }

  /// Word enters the next cell at its beginning on Right. On Left it enters
  /// the closest visual text column in the previous cell at the caret's Y.
  bool _leaveRotatedCellHorizontally(
      TextSelection selection, DomKeyboardEvent event) {
    final map = OfficeTableMap.at(_state.doc, selection.head);
    final current = map?.cellAt(selection.head);
    if (map == null || current == null) return false;
    final right = event.key == 'ArrowRight';
    final column = right ? current.columnEnd : current.column - 1;
    OfficeTableCell? target;
    for (final cell in map.cells) {
      if (!cell.isMergeContinuation && cell.covers(current.row, column)) {
        target = cell;
        break;
      }
    }
    if (target == null) return true;
    if (event.shiftKey && selectCellRange(_state, dispatch,
        selection.anchor, target.pos + 1)) {
      focus();
      _revealSelectionHead();
      return true;
    }
    final positions = _cellCaretPositions(target.node, target.pos + 1);
    if (positions.isEmpty) return true;
    var destination = right ? positions.first : positions.last;
    _composeThroughPosition(destination);
    if (!right) {
      Map<String, dynamic>? bounds(int pos) {
        final location = _selectionDomPosition(pos);
        return location == null ? null : _adapter.getRangeBounds(
            location.node, location.offset, location.node, location.offset);
      }
      double center(Map<String, dynamic> rect, String start, String size) =>
          (rect[start] as num).toDouble() + (rect[size] as num).toDouble() / 2;
      final origin = bounds(selection.head);
      if (origin != null) {
        final y = center(origin, 'top', 'height');
        double? rightmost;
        var distance = double.infinity;
        for (final pos in positions) {
          final rect = bounds(pos);
          if (rect == null) continue;
          final x = center(rect, 'left', 'width');
          final dy = (center(rect, 'top', 'height') - y).abs();
          if (rightmost == null || x > rightmost + 2) {
            rightmost = x;
            distance = dy;
            destination = pos;
          } else if ((x - rightmost).abs() <= 2 && dy < distance) {
            distance = dy;
            destination = pos;
          }
        }
      }
    }
    dispatch(_state.tr..setSelection(TextSelection.create(_state.doc,
        event.shiftKey ? selection.anchor : destination, destination)));
    focus();
    _revealSelectionHead();
    return true;
  }

  /// At the physical top/bottom, leave the row instead of trapping the
  /// caret or allowing the browser to jump to a cell in the same row.
  bool _leaveRotatedCellVertically(
      TextSelection selection, DomKeyboardEvent event) {
    final map = OfficeTableMap.at(_state.doc, selection.head);
    final current = map?.cellAt(selection.head);
    if (map == null || current == null) return false;
    final down = event.key == 'ArrowDown';
    final row = down ? current.rowEnd : current.row - 1;
    OfficeTableCell? target;
    for (final cell in map.cells) {
      if (!cell.isMergeContinuation && cell.covers(row, current.column)) {
        target = cell;
        break;
      }
    }
    int? destination;
    if (target != null) {
      final word = target.node.attrs['word'];
      final direction = word is Map ? word['textDirection'] : null;
      // Enter the physical edge nearest the source row. Counterclockwise
      // text starts at the bottom, so its logical direction is reversed.
      final forward = direction == 'btLr' ? !down : down;
      destination = Selection.findFrom(_state.doc.resolve(forward
          ? target.pos + 1 : target.pos + target.node.nodeSize - 1),
          forward ? 1 : -1, true)?.head;
    } else {
      final edge = down ? map.tablePos + map.table.nodeSize : map.tablePos;
      destination = Selection.findFrom(_state.doc.resolve(edge), down ? 1 : -1, true)?.head;
      if (destination == null && down && edge == _state.doc.content.size) {
        // Word exposes a body paragraph after a terminal table. Some imported
        // snapshots omit it; create it only when the user navigates there.
        final paragraph = _state.schema.nodes['paragraph']?.createAndFill();
        if (paragraph == null) return true;
        final tr = _state.tr..insert(edge, paragraph);
        tr.setSelection(TextSelection.create(tr.doc,
            event.shiftKey ? selection.anchor : edge + 1, edge + 1));
        dispatch(closeHistory(tr));
        focus();
        _revealSelectionHead();
        return true;
      }
    }
    if (destination != null) {
      _composeThroughPosition(destination);
      dispatch(_state.tr..setSelection(TextSelection.create(_state.doc,
          event.shiftKey ? selection.anchor : destination, destination)));
      focus();
      _revealSelectionHead();
    }
    return true;
  }

  DomTextPosition? _selectionDomPosition(int position) {
    final affinity = _caretPageAffinity;
    if (affinity != null && affinity.position == position) {
      final page = host.querySelector(
          '.$officeCssPrefix-page[data-page="${affinity.page}"] .$officeCssPrefix-page-content');
      if (page != null) {
        if (affinity.lineStart != null) {
          for (final line in page.querySelectorAll('.$officeCssPrefix-line')) {
            if (_positions.modelPositionAt(line, 0) != affinity.lineStart)
              continue;
            final found = _positions.domPositionFor(line, position);
            if (found != null) return found;
          }
        }
        final found = _positions.domPositionFor(page, position);
        if (found != null) return found;
      }
    }
    return _positions.domPositionFor(host, position);
  }

  /// Native arrows stop at the edge of each page's contenteditable. Only
  /// bridge that boundary; movement inside a page remains browser-native.
  bool _handlePageArrow(DomKeyboardEvent event) {
    if (event.ctrlKey ||
        event.metaKey ||
        event.altKey ||
        !const {'ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'}
            .contains(event.key)) return false;
    final selection = _state.selection;
    final vertical = event.key == 'ArrowUp' || event.key == 'ArrowDown';
    // Com texto selecionado e sem Shift a seta é nativa (colapsa e move) —
    // no Gecko, também essa linha precisa ser resolvida aqui.
    if (selection is! TextSelection ||
        (!selection.empty &&
            !event.shiftKey &&
            !(vertical && _gecko))) return false;
    final native = _adapter.getNativeSelectionRange();
    final endpoint = native == null
        ? null
        : selection.head == selection.from
            ? native.startContainer
            : native.endContainer;
    final currentPage =
        endpoint == null ? null : _positions.pageIndexOf(endpoint);
    if (currentPage == null) return false;
    final backward = event.key == 'ArrowLeft' || event.key == 'ArrowUp';
    // Shift+seta com a âncora em OUTRA página: o Chromium e o WebKit limitam
    // a extensão nativa ao editing host da âncora — o foco volta para a
    // página dela e a seleção encolhe (a 2ª Shift+↓ depois da quebra de
    // página devolvia o caret ao fim da página anterior). Como em
    // [_handleWordArrow], o movimento é resolvido aqui.
    final spansPages = event.shiftKey &&
        !selection.empty &&
        _pageGraph.positionMap.pageOf(selection.anchor) != currentPage;
    int? destination;
    int? targetLineStart;
    double? verticalGoalX;
    double? destinationX;
    int targetPage;
    if (!vertical) {
      final head = selection.headRes;
      if (!head.parent.isTextblock) return false;
      // Native visual left/right ordering is retained for RTL paragraphs.
      if (head.parent.attrs['direction'] == 'rtl') return false;
      final text = head.parent
          .textBetween(0, head.parent.content.size, leafText: (_) => '\uFFFC');
      var offset = 0;
      for (final character in text.characters) {
        final next = offset + character.length;
        if ((backward && next >= head.parentOffset) ||
            (!backward && next > head.parentOffset)) {
          destination = head.start() + (backward ? offset : next);
          break;
        }
        offset = next;
      }
      if (backward && head.parentOffset == 0 ||
          !backward && destination == null) {
        destination = Selection.findFrom(
                _state.doc.resolve(backward ? head.before() : head.after()),
                backward ? -1 : 1,
                true)
            ?.head;
      }
      if (destination == null || destination == selection.head) return false;
      _composeThroughPosition(destination);
      targetPage = _pageGraph.positionMap.pageOf(destination);
      if (targetPage == currentPage && !spansPages) return false;
    } else {
      // At a soft wrap one model position belongs to two visual lines.
      // The native endpoint tells us which line the user actually occupies.
      final offset = selection.head == selection.from
          ? native!.startOffset
          : native!.endOffset;
      final caret =
          _adapter.getRangeBounds(endpoint!, offset, endpoint, offset);
      final page = host.querySelector(
          '.$officeCssPrefix-page[data-page="$currentPage"] .$officeCssPrefix-page-content');
      if (caret == null || page == null) return false;
      final y = (caret['top'] as num).toDouble();
      // Coluna-alvo: numa sequência de setas verticais feitas aqui, a coluna
      // é a da PRIMEIRA linha, não a do fim de uma linha curta no caminho —
      // o mesmo "goal x" que a navegação nativa mantém.
      final goal = _verticalGoal;
      final caretX = (caret['left'] as num).toDouble();
      final x = goal != null &&
              goal.position == selection.head &&
              (goal.caretX - caretX).abs() < 1
          ? goal.x
          : caretX;
      verticalGoalX = x;
      // Another visual row in this editable still belongs to native arrows —
      // except in Gecko, see [_gecko].
      double? pageEdge;
      for (final line in page.querySelectorAll('.$officeCssPrefix-line')) {
        final bounds = _adapter.getElementBounds(line);
        if (bounds == null) continue;
        final top = (bounds['top'] as num).toDouble();
        if (!(backward
            ? top < y - 2
            : top > y + (caret['height'] as num).toDouble() - 2)) continue;
        if (!_gecko && !spansPages) return false;
        if (pageEdge == null || (backward ? top > pageEdge : top < pageEdge)) {
          pageEdge = top;
        }
      }
      final DomElement target;
      if (pageEdge != null) {
        targetPage = currentPage;
        target = page;
      } else {
        targetPage = currentPage + (backward ? -1 : 1);
        if (targetPage < 0) return false;
        while (_pageGraph.isPartial && targetPage >= _pageGraph.pages.length) {
          _pageGraph = _composer.composeContinue(_state.doc, _pageGraph,
              maxPages: _pageGraph.pages.length + 1);
          onPaginationProgress?.call(
              _pageGraph.pages.length, !_pageGraph.isPartial);
        }
        if (targetPage >= _pageGraph.pages.length) return false;
        _project(targetPage);
        final adjacent = host.querySelector(
            '.$officeCssPrefix-page[data-page="$targetPage"] .$officeCssPrefix-page-content');
        if (adjacent == null) return false;
        target = adjacent;
      }
      final lines = target.querySelectorAll('.$officeCssPrefix-line');
      double? edge = pageEdge;
      final rows = <({DomElement line, double top})>[];
      for (final line in lines) {
        final bounds = _adapter.getElementBounds(line);
        if (bounds == null) continue;
        final top = (bounds['top'] as num).toDouble();
        rows.add((line: line, top: top));
        if (pageEdge != null) continue;
        if (edge == null || (backward ? top > edge : top < edge)) edge = top;
      }
      var distance = double.infinity;
      for (final row in rows) {
        if ((row.top - edge!).abs() > 2) continue;
        final start = _positions.modelPositionAt(row.line, 0);
        final end =
            _positions.modelPositionAt(row.line, row.line.childNodes.length);
        if (start == null || end == null) continue;
        final resolved = _state.doc.resolve(start);
        final text = resolved.parent.textBetween(
            0, resolved.parent.content.size,
            leafText: (_) => '\uFFFC');
        var offset = 0;
        final positions = <int>[resolved.start()];
        for (final character in text.characters) {
          offset += character.length;
          positions.add(resolved.start() + offset);
        }
        for (final pos in positions) {
          if (pos < start || pos > end) continue;
          final location = _positions.domPositionFor(row.line, pos);
          if (location == null) continue;
          final bounds = _adapter.getRangeBounds(
              location.node, location.offset, location.node, location.offset);
          if (bounds == null) continue;
          final delta = ((bounds['left'] as num).toDouble() - x).abs();
          if (delta < distance) {
            distance = delta;
            destination = pos;
            destinationX = (bounds['left'] as num).toDouble();
            targetLineStart = start;
          }
        }
      }
      if (destination == null) return false;
    }
    _caretPageAffinity =
        (position: destination, page: targetPage, lineStart: targetLineStart);
    final next = TextSelection.create(_state.doc,
        event.shiftKey ? selection.anchor : destination, destination);
    dispatch(_state.tr..setSelection(next));
    if (verticalGoalX != null && destinationX != null) {
      _verticalGoal =
          (position: destination, x: verticalGoalX, caretX: destinationX);
    }
    focus();
    _revealSelectionHead();
    return true;
  }

  /// Option+Left/Right on macOS lands at word ends/starts; Ctrl+Right
  /// uses the next word start on Windows. Bridge editable page boundaries
  /// only, retaining the browser's native movement inside each page.
  bool _handleWordArrow(DomKeyboardEvent event) {
    if (event.metaKey ||
        event.ctrlKey == event.altKey ||
        (event.key != 'ArrowLeft' && event.key != 'ArrowRight')) return false;
    if (event.altKey &&
        !(_adapter.platform ?? '').toLowerCase().contains('mac')) return false;
    final selection = _state.selection;
    if (selection is! TextSelection || (!selection.empty && !event.shiftKey))
      return false;
    final native = _adapter.getNativeSelectionRange();
    if (native == null) return false;
    final currentPage = _positions.pageIndexOf(selection.head == selection.from
        ? native.startContainer
        : native.endContainer);
    if (currentPage == null || !selection.headRes.parent.isTextblock)
      return false;
    final backward = event.key == 'ArrowLeft';
    var head = selection.headRes;
    int? destination;
    while (true) {
      final words = _navigationWords(head.parent.textBetween(
          0, head.parent.content.size,
          leafText: _logicalLeafText));
      if (backward) {
        for (final word in words.reversed) {
          if (word.start < head.parentOffset) {
            destination = head.start() + word.start;
            break;
          }
        }
      } else {
        for (final word in words) {
          final boundary = event.altKey ? word.end : word.start;
          if (boundary > head.parentOffset) {
            destination = head.start() + boundary;
            break;
          }
        }
      }
      if (destination != null) break;
      final neighbor = Selection.findFrom(
          _state.doc.resolve(backward ? head.before() : head.after()),
          backward ? -1 : 1,
          true);
      if (neighbor == null || !neighbor.headRes.parent.isTextblock) {
        destination = backward ? head.start() : head.end();
        break;
      }
      head = neighbor.headRes;
      // Ctrl+Right first reaches the next paragraph/cell's beginning.
      // Empty paragraphs are caret stops rather than discarded separators.
      if ((!backward && event.ctrlKey) || head.parent.content.size == 0) {
        destination = head.pos;
        break;
      }
    }
    if (destination == selection.head) return event.shiftKey && !selection.empty;
    _composeThroughPosition(destination);
    final targetPage = _pageGraph.positionMap.pageOf(destination);
    final spansPages = event.shiftKey && !selection.empty &&
        _pageGraph.positionMap.pageOf(selection.anchor) != currentPage;
    if (targetPage == currentPage && !spansPages) return false;
    _caretPageAffinity =
        (position: destination, page: targetPage, lineStart: null);
    dispatch(_state.tr
      ..setSelection(TextSelection.create(_state.doc,
          event.shiftKey ? selection.anchor : destination, destination)));
    focus();
    _revealSelectionHead();
    return true;
  }

  /// UTF-16 model offsets over complete graphemes. Internal apostrophes
  /// belong to a word; punctuation separates words and symbols/emoji stay
  /// indivisible. This fallback is used only across editable page edges.
  static List<({int start, int end})> _navigationWords(String text) {
    final clusters = text.characters.toList();
    final result = <({int start, int end})>[];
    var offset = 0;
    int? start;
    for (var i = 0; i < clusters.length; i++) {
      final cluster = clusters[i];
      final word = _navigationWordCharacter.hasMatch(cluster) ||
          ((cluster == "'" || cluster == '’') &&
              start != null &&
              i + 1 < clusters.length &&
              _navigationWordCharacter.hasMatch(clusters[i + 1]));
      if (word) {
        start ??= offset;
      } else {
        if (start != null) {
          result.add((start: start, end: offset));
          start = null;
        }
        if (_navigationSymbol.hasMatch(cluster) || cluster == '\uFFFC') {
          result.add((start: offset, end: offset + cluster.length));
        }
      }
      offset += cluster.length;
    }
    if (start != null) result.add((start: start, end: offset));
    return result;
  }

  static final _navigationWordCharacter =
      RegExp(r'[\p{L}\p{M}\p{N}_]', unicode: true);
  static final _navigationSymbol = RegExp(r'\p{S}', unicode: true);

  /// Page keys belong to the whole active document, not one editable page.
  /// Ctrl/Cmd jumps to a page start; plain PageUp/Down travels one viewport.
  bool _handlePageKey(DomKeyboardEvent event) {
    if (event.altKey ||
        (event.key != 'PageUp' && event.key != 'PageDown') ||
        _state.selection is! TextSelection) return false;
    final selection = _state.selection;
    final backward = event.key == 'PageUp';
    final step = backward ? -1 : 1;
    final jump = event.ctrlKey || event.metaKey;
    final native = _adapter.getNativeSelectionRange();
    if (native == null) return false;
    final atStart = selection.head == selection.from;
    final node = atStart ? native.startContainer : native.endContainer;
    final offset = atStart ? native.startOffset : native.endOffset;
    final current = _positions.pageIndexOf(node);
    final caret = _adapter.getRangeBounds(node, offset, node, offset);
    final container = _scrollContainer ?? host;
    final viewport = _adapter.getElementBounds(container);
    if (current == null ||
        caret == null ||
        viewport == null ||
        container.clientHeight <= 0) return false;
    final oldScroll = container.scrollTop;
    final distance =
        (container.clientHeight - 48).clamp(1, container.clientHeight);
    final x = (caret['left'] as num).toDouble();
    final y = (caret['top'] as num).toDouble();
    final viewportTop = (viewport['top'] as num).toDouble();
    final targetY = y - viewportTop + oldScroll + step * distance;
    var target = jump ? current + step : current;
    var composed = false;
    // Compose only as far as the requested page/screen, retaining lazy
    // pagination for the rest of a large document.
    while (_pageGraph.isPartial &&
        (jump
            ? target >= _pageGraph.pages.length
            : targetY >=
                projectedPageTop(_pageGraph.pages.length - 1) +
                    _projectedRowHeight(
                        ((_pageGraph.pages.length - 1) ~/ _pageColumns) *
                            _pageColumns))) {
      _pageGraph = _composer.composeContinue(_state.doc, _pageGraph,
          maxPages: _pageGraph.pages.length + 1);
      composed = true;
    }
    if (composed)
      onPaginationProgress?.call(
          _pageGraph.pages.length, !_pageGraph.isPartial);
    if (!jump) {
      target = current % _pageColumns;
      for (var first = 0;
          first < _pageGraph.pages.length;
          first += _pageColumns) {
        if (projectedPageTop(first) > targetY) break;
        target = (first + current % _pageColumns)
            .clamp(0, _pageGraph.pages.length - 1);
      }
    }
    target = target.clamp(0, _pageGraph.pages.length - 1);
    ({int position, int lineStart})? hit;
    // Blank parity pages have no caret: continue to an editable page.
    while (target >= 0 && target < _pageGraph.pages.length) {
      _project(target);
      hit = _caretOnPage(target, x,
          jump ? double.negativeInfinity : targetY - oldScroll + viewportTop,
          first: jump);
      if (hit != null) break;
      target += step;
    }
    if (hit == null) return true;
    _caretPageAffinity =
        (position: hit.position, page: target, lineStart: hit.lineStart);
    dispatch(_state.tr
      ..setSelection(TextSelection.create(_state.doc,
          event.shiftKey ? selection.anchor : hit.position, hit.position)));
    focus();
    container.scrollTop = jump
        ? projectedPageTop(target).round()
        : (oldScroll + step * distance).clamp(0, 0x7fffffff);
    _revealSelectionHead();
    return true;
  }

  /// Prefer the closest visual row, then a whole grapheme nearest the x
  /// coordinate. Mapping within the row preserves soft-wrap affinity.
  ({int position, int lineStart})? _caretOnPage(
      int pageIndex, double x, double y,
      {bool first = false}) {
    final page = host.querySelector(
        '.$officeCssPrefix-page[data-page="$pageIndex"] .$officeCssPrefix-page-content');
    if (page == null) return null;
    var bestY = double.infinity;
    var bestX = double.infinity;
    ({int position, int lineStart})? result;
    for (final line in page.querySelectorAll('.$officeCssPrefix-line')) {
      final start = _positions.modelPositionAt(line, 0);
      final end = _positions.modelPositionAt(line, line.childNodes.length);
      final rect = _adapter.getElementBounds(line);
      if (start == null || end == null || rect == null) continue;
      final resolved = _state.doc.resolve(start);
      if (!resolved.parent.isTextblock) continue;
      if (first) return (position: start, lineStart: start);
      final deltaY = ((rect['top'] as num).toDouble() - y).abs();
      if (deltaY > bestY + 2) continue;
      if (deltaY < bestY - 2) {
        bestY = deltaY;
        bestX = double.infinity;
      }
      final text = resolved.parent.textBetween(0, resolved.parent.content.size,
          leafText: (_) => '\uFFFC');
      var offset = resolved.start();
      final positions = <int>[offset];
      for (final cluster in text.characters) {
        offset += cluster.length;
        positions.add(offset);
      }
      for (final position in positions) {
        if (position < start || position > end) continue;
        final point = _positions.domPositionFor(line, position);
        if (point == null) continue;
        final bounds = _adapter.getRangeBounds(
            point.node, point.offset, point.node, point.offset);
        if (bounds == null) continue;
        final deltaX = ((bounds['left'] as num).toDouble() - x).abs();
        if (deltaX < bestX) {
          bestX = deltaX;
          result = (position: position, lineStart: start);
        }
      }
    }
    return result;
  }

  void _composeThroughPosition(int position) {
    var composed = false;
    while (_pageGraph.isPartial && position >= _pageGraph.resume!.offset) {
      _pageGraph = _composer.composeContinue(_state.doc, _pageGraph,
          maxPages: _pageGraph.pages.length + 1);
      composed = true;
    }
    if (composed) {
      _project();
      onPaginationProgress?.call(
          _pageGraph.pages.length, !_pageGraph.isPartial);
    }
  }

  void _revealSelectionHead() {
    final position = _selectionDomPosition(_state.selection.head);
    if (position == null) return;
    final container = _scrollContainer ?? host;
    if (container.clientHeight <= 0) return;
    final bounds = _adapter.getRangeBounds(
        position.node, position.offset, position.node, position.offset);
    final viewport = _adapter.getElementBounds(container);
    if (bounds == null || viewport == null) return;
    double number(Map<String, dynamic> rect, String key) =>
        (rect[key] as num?)?.toDouble() ?? 0;
    final top = number(bounds, 'top') - number(viewport, 'top');
    final bottom = top + number(bounds, 'height');
    const margin = 24.0;
    if (top < margin) {
      container.scrollBy(0, top - margin);
    } else if (bottom > container.clientHeight - margin) {
      container.scrollBy(0, bottom - container.clientHeight + margin);
    }
  }

  /// Teclas que agem sobre o OBJETO selecionado. Devolve true quando tratou.
  bool _handleObjectKey(DomKeyboardEvent event) {
    final selection = _state.selection;
    if (selection is! NodeSelection) return false;
    if (event.ctrlKey || event.metaKey || event.altKey) return false;
    switch (event.key) {
      case 'Delete':
      case 'Backspace':
        final tr = _state.tr..delete(selection.from, selection.to);
        tr.setSelection(
            Selection.near(tr.doc.resolve(_clamp(selection.from, tr.doc))));
        dispatch(tr);
        return true;
      case 'ArrowLeft':
      case 'ArrowUp':
        _escapeObject(backward: true);
        return true;
      case 'ArrowRight':
      case 'ArrowDown':
        _escapeObject(backward: false);
        return true;
      case 'Escape':
        _escapeObject(backward: false);
        return true;
      default:
        return false;
    }
  }

  /// Sai do objeto para o texto vizinho, com o caret do lado pedido.
  void _escapeObject({required bool backward}) {
    final selection = _state.selection;
    final anchor = backward ? selection.from : selection.to;
    final found = Selection.findFrom(
      _state.doc.resolve(_clamp(anchor, _state.doc)),
      backward ? -1 : 1,
      true,
    );
    if (found == null) return;
    dispatch(_state.tr..setSelection(found));
  }

  // -- composição IME --------------------------------------------------------

  void _handleCompositionStart(DomEvent event) {
    if (_disposed) return;
    _composing = true;
  }

  /// Fim da composição: o browser JÁ escreveu na projeção. Lemos o bloco
  /// afetado e reconstruímos a diferença como transação normal — o modelo
  /// volta a ser a fonte de verdade e o histórico vê UMA edição.
  void _handleCompositionEnd(DomEvent event) {
    if (_disposed) return;
    _composing = false;
    final native = _adapter.getNativeSelectionRange();
    if (native == null) {
      _project();
      return;
    }
    final transaction = _reconciler.reconcile(
      host: host,
      node: native.startContainer,
      state: _state,
    );
    if (transaction == null) {
      // Nada mudou no modelo, mas o DOM pode ter ficado com nós próprios do
      // IME: reprojetar devolve a projeção canônica.
      _project();
      _writeSelection();
      return;
    }
    dispatch(transaction);
  }

  /// Preserva o recorte original para plugins documentais: o ajuste da
  /// colagem pode mesclar seu primeiro bloco com o parágrafo de destino.
  void pasteSlice(Slice slice) {
    final transaction = pasteSelectedTableCells(_state, slice) ??
        (closeHistory(_state.tr)..replaceSelection(slice));
    dispatch(transaction
      ..setMeta('officePasteSlice', slice)
      ..setMeta('officePasteFrom', _state.selection.from));
    // A clipboard action is one undo step even when typing immediately
    // before or after it. Close after document plugins finish their work.
    dispatch(closeHistory(_state.tr));
  }

  // -- clipboard -------------------------------------------------------------

  /// Escreve o recorte na área de transferência. Devolve false quando não há
  /// nada selecionado — aí o evento segue seu curso normal.
  bool _writeClipboard(DomClipboardEvent event) {
    syncSelectionFromDom();
    final selection = _state.selection;
    if (selection.empty) return false;
    final data = event.clipboardData;
    if (data == null) return false;
    final payload = _clipboard.serialize(copiedSelection(),
        defaultFontFamily: _composer.baseFontFamily,
        defaultFontSizePt: _composer.baseFontSizePt);
    data.setData('text/plain', payload.text);
    data.setData('text/html', payload.html);
    return true;
  }

  void _handleCopy(DomEvent event) {
    if (_disposed || event is! DomClipboardEvent) return;
    // Copiar é do MODELO, não do DOM: a projeção tem marcadores de lista e
    // quebras de página que não são texto do documento, e o serializador
    // nativo os arrastaria junto.
    if (_writeClipboard(event)) event.preventDefault();
  }

  void _handleCut(DomEvent event) {
    if (_disposed || event is! DomClipboardEvent) return;
    syncSelectionFromDom();
    final selection = _state.selection;
    if (!selection.empty && !_isSafeCellRange(selection.from, selection.to)) {
      // Nunca deixe o fallback nativo cortar o DOM projetado: uma seleção
      // entre células destruiria wrappers de tabela sem transação válida.
      event.preventDefault();
      return;
    }
    if (!_writeClipboard(event)) return;
    event.preventDefault();
    dispatch(cutSelectionTransaction(_state));
    dispatch(closeHistory(_state.tr));
  }

  void _handlePaste(DomEvent event) {
    if (_disposed || event is! DomClipboardEvent) return;
    // SEMPRE cancela: deixar o browser colar HTML arbitrário na projeção
    // escreveria no DOM um conteúdo que o modelo não conhece.
    event.preventDefault();
    syncSelectionFromDom();
    final selection = _state.selection;
    if (!_isSafeCellRange(selection.from, selection.to)) return;
    final data = event.clipboardData;
    if (data == null) return;
    final slice = _clipboard.parse(
      html: data.getData('text/html'),
      text: data.getData('text/plain'),
      schema: _state.schema,
    );
    if (slice == null) return;
    pasteSlice(slice);
  }

  void _deleteSelectedCells({required bool backward}) {
    // Word distinguishes structural Backspace (whole rows/columns) from
    // forward Delete, which clears contents while retaining the grid.
    dispatch(backward
        ? cutSelectionTransaction(_state)
        : closeHistory(_state.tr..deleteSelection()));
    focus();
    _revealSelectionHead();
  }

  void _handleBeforeInput(DomEvent event) {
    if (_disposed || event is! DomInputEvent) return;

    // Composição IME: NÃO cancelar. O browser precisa dos próprios nós para
    // desenhar o candidato, e cancelar aqui quebraria CJK, acentos mortos e
    // a autocorreção do mobile. O que ele escrever é reconciliado no
    // `compositionend`.
    if (event.isComposing || _composing) return;

    // Tudo que chega aqui é cancelado: o browser não escreve na projeção.
    event.preventDefault();

    final action = _actionFor(event.inputType);
    if (action == null) return;
    // Input-only deletion (accessibility or a browser editing command) must
    // use all selected cells too, not the first cell's native focus range.
    if (_state.selection is CellSelection && _isDeleteAction(action)) {
      _deleteSelectedCells(backward: action != OfficeInputAction.deleteForward);
      return;
    }

    var range = readNativeSelection();
    if (range == null) return;

    // Correção do corretor ortográfico NATIVO (`spellcheck=true`): o alvo é a
    // palavra errada, que o browser aponta em `getTargetRanges` — a seleção
    // nativa continua colapsada dentro dela. Usar a seleção aqui inseriria a
    // sugestão NO MEIO da palavra em vez de substituí-la; sem o intervalo,
    // aceitar uma sugestão não faria nada, que é a versão silenciosa do
    // mesmo bug.
    if (event.inputType == 'insertReplacementText') {
      ({int from, int to})? targetRange;
      for (final target in event.getTargetRanges()) {
        if (target.collapsed) continue;
        targetRange = _modelRangeFor(target);
        break;
      }
      if (targetRange == null) return;
      range = targetRange;
    }

    // Para apagamentos colapsados, getTargetRanges e a fonte mais fiel: o
    // browser ja calculou o grafema, a palavra ou a linha visual atingida.
    // Eventos sinteticos e alguns browsers nao o fornecem; nesses casos os
    // fallbacks abaixo trabalham somente no textblock atual.
    if (range.from == range.to && _isDeleteAction(action)) {
      var targetWasProvided = false;
      ({int from, int to})? targetRange;
      for (final target in event.getTargetRanges()) {
        if (target.collapsed) continue;
        targetWasProvided = true;
        targetRange = _modelRangeFor(target);
        break;
      }
      if (targetWasProvided) {
        // Um target range fora da projecao ou entre celulas e rejeitado; nao
        // adivinhamos outro intervalo e arriscamos apagar estrutura.
        if (targetRange == null) return;
        range = targetRange;
      } else if (action == OfficeInputAction.deleteWordBackward) {
        final fallback = _wordBackwardRange(range.from);
        if (fallback == null) return;
        range = fallback;
      } else if (action == OfficeInputAction.deleteSoftLineBackward) {
        final fallback = _softLineBackwardRange(range.from);
        if (fallback == null) return;
        range = fallback;
      }
    }

    final transaction = _transactionFor(action, range, event.data);
    if (transaction != null) dispatch(transaction);
  }

  static OfficeInputAction? _actionFor(String? inputType) =>
      switch (inputType) {
        // `insertReplacementText` é a sugestão aceita no menu do corretor do
        // browser. Ela é uma inserção comum — o que muda é o INTERVALO, que
        // vem de `getTargetRanges` em `_handleBeforeInput`.
        'insertText' || 'insertReplacementText' => OfficeInputAction.insertText,
        'insertParagraph' => OfficeInputAction.insertParagraph,
        'insertLineBreak' => OfficeInputAction.insertLineBreak,
        'deleteContentBackward' => OfficeInputAction.deleteBackward,
        'deleteWordBackward' => OfficeInputAction.deleteWordBackward,
        'deleteSoftLineBackward' => OfficeInputAction.deleteSoftLineBackward,
        'deleteContentForward' ||
        'deleteWordForward' ||
        'deleteContent' =>
          OfficeInputAction.deleteForward,
        _ => null,
      };

  Transaction? _transactionFor(
    OfficeInputAction action,
    ({int from, int to}) range,
    String? data,
  ) {
    final transaction = _state.tr;
    final docSize = _state.doc.content.size;
    switch (action) {
      case OfficeInputAction.insertText:
        if (!_isSafeCellRange(range.from, range.to)) return null;
        final text = data;
        if (text == null || text.isEmpty) return null;
        transaction.insertText(text, range.from, range.to);
      case OfficeInputAction.insertParagraph:
        if (!_isSafeCellRange(range.from, range.to)) return null;
        if (range.from != range.to) transaction.delete(range.from, range.to);
        // A remoção da seleção total cria um parágrafo obrigatório. A
        // posição 0 antiga fica fora dele e não pode ser dividida.
        final insertion = Selection.near(transaction.doc.resolve(
            _clamp(transaction.mapping.map(range.from), transaction.doc)));
        transaction.split(insertion.from);
        selectionToInsertionEnd(transaction, transaction.steps.length - 1, -1);
        return transaction;
      case OfficeInputAction.insertLineBreak:
        if (!_isSafeCellRange(range.from, range.to)) return null;
        final type = _state.schema.nodes['hardBreak'];
        if (type == null) return null;
        final marks = _state.doc.resolve(range.from).marks();
        transaction.replaceRangeWith(
            range.from, range.to, type.create(null, null, marks));
      case OfficeInputAction.deleteBackward ||
            OfficeInputAction.deleteWordBackward ||
            OfficeInputAction.deleteSoftLineBackward:
        if (range.from != range.to) {
          if (!_isSafeCellRange(range.from, range.to)) return null;
          transaction.delete(range.from, range.to);
        } else {
          if (range.from <= 1) return null;
          if (_atProtectedCellBoundary(range.from, backward: true)) {
            return null;
          }
          final deletion = _backwardVisibleUnitRange(range.from);
          if (deletion == null ||
              !_isSafeCellRange(deletion.from, deletion.to)) {
            return null;
          }
          transaction.delete(deletion.from, deletion.to);
        }
      case OfficeInputAction.deleteForward:
        if (range.from != range.to) {
          if (!_isSafeCellRange(range.from, range.to)) return null;
          transaction.delete(range.from, range.to);
        } else {
          if (range.to >= docSize) return null;
          if (_atProtectedCellBoundary(range.to, backward: false)) {
            return null;
          }
          final deletion = _forwardVisibleUnitRange(range.to);
          if (deletion == null ||
              !_isSafeCellRange(deletion.from, deletion.to)) {
            return null;
          }
          transaction.delete(deletion.from, deletion.to);
        }
    }
    // A inserção pode criar wrappers (por exemplo, um parágrafo ao
    // substituir AllSelection). Mapear o início antigo nesse caso aponta
    // para ANTES do texto novo. Use o fim efetivo da substituição, como
    // Selection.replaceWith, para a próxima tecla continuar após o texto.
    if (action == OfficeInputAction.insertText ||
        action == OfficeInputAction.insertLineBreak) {
      selectionToInsertionEnd(transaction, 0, -1);
      return transaction;
    }
    // Apagamentos seguem a posição original mapeada.
    final mapped = transaction.mapping.map(range.from);
    transaction.setSelection(Selection.near(
        transaction.doc.resolve(_clamp(mapped, transaction.doc))));
    return transaction;
  }

  static bool _isDeleteAction(OfficeInputAction action) =>
      action == OfficeInputAction.deleteBackward ||
      action == OfficeInputAction.deleteWordBackward ||
      action == OfficeInputAction.deleteSoftLineBackward ||
      action == OfficeInputAction.deleteForward;

  ({int from, int to})? _modelRangeFor(DomNativeRange native) {
    if (!_containsNode(host, native.startContainer) ||
        !_containsNode(host, native.endContainer)) {
      return null;
    }
    // Ctrl+A usa os limites dos content boxes, inclusive quando o meio do
    // documento está virtualizado. Não converta isso numa seleção parcial.
    if (_state.selection is AllSelection) {
      final surfaces = host.querySelectorAll('.$officeCssPrefix-page-content');
      if (surfaces.isNotEmpty &&
          native.startContainer == surfaces.first &&
          native.startOffset == 0 &&
          native.endContainer == surfaces.last &&
          native.endOffset == surfaces.last.childNodes.length) {
        return (from: 0, to: _state.doc.content.size);
      }
    }
    final anchor =
        _positions.modelPositionAt(native.startContainer, native.startOffset);
    final head =
        _positions.modelPositionAt(native.endContainer, native.endOffset);
    if (anchor == null || head == null || anchor == head) return null;
    final range = (
      from: anchor < head ? anchor : head,
      to: anchor < head ? head : anchor,
    );
    return _isSafeCellRange(range.from, range.to) ? range : null;
  }

  /// Fallback de Ctrl+Backspace/Option+Backspace. Usa offsets UTF-16, como
  /// as posicoes do modelo, e considera letras acentuadas/combining marks
  /// parte da palavra (somente espaco e pontuacao separam palavras).
  ({int from, int to})? _wordBackwardRange(int caret) {
    final resolved = _state.doc.resolve(_clamp(caret, _state.doc));
    if (!resolved.parent.inlineContent || resolved.parentOffset <= 0) {
      return null;
    }
    final prefix = resolved.parent.textBetween(
      0,
      resolved.parentOffset,
      leafText: _logicalLeafText,
    );
    var start = prefix.length;
    while (start > 0 && _isSpace(prefix.substring(start - 1, start))) {
      start--;
    }
    if (start > 0) {
      final removeWord = !_isPunctuation(prefix.substring(start - 1, start));
      while (start > 0) {
        final character = prefix.substring(start - 1, start);
        if (_isSpace(character) || (_isPunctuation(character) == removeWord)) {
          break;
        }
        start--;
      }
      if (!removeWord) {
        while (
            start > 0 && _isPunctuation(prefix.substring(start - 1, start))) {
          start--;
        }
      }
    }
    final from = resolved.start() + start;
    if (from >= caret || !_isSafeCellRange(from, caret)) return null;
    return (from: from, to: caret);
  }

  /// Fallback de deleteSoftLineBackward. Primeiro usa a linha visual
  /// projetada (inclusive em wrap); sem uma ancora DOM valida, recua ate a
  /// ultima quebra manual ou ao inicio do textblock.
  ({int from, int to})? _softLineBackwardRange(int caret) {
    var from = _visualLineStart(caret);
    final resolved = _state.doc.resolve(_clamp(caret, _state.doc));
    if (from == null || from < resolved.start() || from > caret) {
      if (!resolved.parent.inlineContent) return null;
      final prefix = resolved.parent.textBetween(
        0,
        resolved.parentOffset,
        leafText: _logicalLeafText,
      );
      final breakAt = prefix.lastIndexOf('\n');
      from = resolved.start() + (breakAt < 0 ? 0 : breakAt + 1);
    }
    if (from >= caret || !_isSafeCellRange(from, caret)) return null;
    return (from: from, to: caret);
  }

  int? _visualLineStart(int caret) {
    final native = _adapter.getNativeSelectionRange();
    if (native == null) return null;
    final line =
        _ancestorWithClass(native.startContainer, '$officeCssPrefix-line');
    final block = line == null
        ? null
        : _ancestorWithClass(line, '$officeCssPrefix-block');
    if (line == null || block == null) return null;
    final docPos = int.tryParse(block.getAttribute('data-doc-pos') ?? '');
    final charStart = int.tryParse(line.getAttribute('data-char-start') ?? '');
    if (docPos == null || charStart == null) return null;
    final result = docPos + charStart;
    return result <= caret ? result : null;
  }

  DomElement? _ancestorWithClass(DomNode node, String className) {
    DomNode? current = node;
    while (current != null) {
      if (current is DomElement && current.classes.contains(className)) {
        return current;
      }
      if (current == host) break;
      current = current.parentNode;
    }
    return null;
  }

  static String? _logicalLeafText(PMNode node) =>
      node.type.name == 'hardBreak' ? '\n' : '\u{fffc}';

  static bool _isSpace(String character) =>
      character.trim().isEmpty || character == '\u00a0';

  static final RegExp _punctuation =
      RegExp(r'''[.,;:!?…“”"'‘’()\[\]{}<>/\\|@#$%^&*+=~`—–-]''');

  static bool _isPunctuation(String character) =>
      _punctuation.hasMatch(character);

  /// Localiza a tabela/celula MAIS interna que contem [position].
  ({int tableStart, int cellStart, PMNode table, PMNode cell})? _tableContextAt(
      int position) {
    final resolved = _state.doc.resolve(_clamp(position, _state.doc));
    int? cellDepth;
    for (var depth = resolved.depth; depth > 0; depth--) {
      final node = resolved.node(depth);
      if (cellDepth == null && node.type.name == 'tableCell') {
        cellDepth = depth;
      } else if (cellDepth != null && node.type.name == 'table') {
        return (
          tableStart: resolved.before(depth),
          cellStart: resolved.before(cellDepth),
          table: node,
          cell: resolved.node(cellDepth),
        );
      }
    }
    return null;
  }

  bool _isSafeCellRange(int from, int to) {
    final left = _tableContextAt(from);
    final right = _tableContextAt(to);
    if (left == null && right == null) return true;
    return left != null &&
        right != null &&
        left.tableStart == right.tableStart &&
        left.cellStart == right.cellStart;
  }

  /// Backspace/Delete operam sobre a unidade VISÍVEL adjacente. Metadados
  /// OOXML (`bookmark*`, proof/range markers) são atoms `opaqueInline`
  /// escondidos e não podem desaparecer só porque o caret encostou neles.
  ({int from, int to})? _backwardVisibleUnitRange(int caret) {
    var end = _clamp(caret, _state.doc);
    while (end > 1) {
      final before = _state.doc.resolve(end).nodeBefore;
      if (before?.type.name != 'opaqueInline') break;
      end -= before!.nodeSize;
    }
    if (end <= 1) return null;
    final resolved = _state.doc.resolve(end);
    if (resolved.depth == 1 &&
        resolved.parentOffset == 0 &&
        _state.doc.resolve(resolved.before()).nodeBefore?.isTextblock == true) {
      return (from: end - 2, to: end);
    }
    return (from: end - 1, to: end);
  }

  ({int from, int to})? _forwardVisibleUnitRange(int caret) {
    final docSize = _state.doc.content.size;
    var start = _clamp(caret, _state.doc);
    while (start < docSize) {
      final after = _state.doc.resolve(start).nodeAfter;
      if (after?.type.name != 'opaqueInline') break;
      start += after!.nodeSize;
    }
    if (start >= docSize) return null;
    final resolved = _state.doc.resolve(start);
    if (resolved.depth == 1 &&
        resolved.parentOffset == resolved.parent.content.size &&
        _state.doc.resolve(resolved.after()).nodeAfter?.isTextblock == true) {
      return (from: start, to: start + 2);
    }
    return (from: start, to: start + 1);
  }

  bool _atProtectedCellBoundary(int position, {required bool backward}) {
    if (_tableContextAt(position) == null) return false;
    final resolved = _state.doc.resolve(_clamp(position, _state.doc));
    if (!resolved.parent.inlineContent) return true;
    return backward
        ? resolved.parentOffset == 0
        : resolved.parentOffset == resolved.parent.content.size;
  }

  /// Move Tab/Shift+Tab entre células; Tab no fim cria a próxima linha.
  bool _moveAcrossTableCell({required bool backward}) {
    final context = _tableContextAt(_state.selection.head);
    if (context == null) return false;
    final cells = <({int position, PMNode node})>[];
    var rowOffset = 0;
    for (final row in context.table.children) {
      if (row.type.name != 'tableRow') {
        rowOffset += row.nodeSize;
        continue;
      }
      var cellOffset = 0;
      for (final cell in row.children) {
        final position = context.tableStart + 1 + rowOffset + 1 + cellOffset;
        if (cell.type.name == 'tableCell' && !_isMergeContinuation(cell)) {
          cells.add((position: position, node: cell));
        }
        cellOffset += cell.nodeSize;
      }
      rowOffset += row.nodeSize;
    }
    final current = cells
        .indexWhere((candidate) => candidate.position == context.cellStart);
    if (current < 0) return true;
    final next = current + (backward ? -1 : 1);
    if (next < 0) return true;
    if (next >= cells.length) {
      tableAppendRow(_state, dispatch, tablePos: context.tableStart);
      return true;
    }
    final target = cells[next];
    final found =
        Selection.findFrom(_state.doc.resolve(target.position + 1), 1, true);
    if (found == null) return true;
    final targetContext = _tableContextAt(found.from);
    if (targetContext == null || targetContext.cellStart != target.position) {
      return true;
    }
    dispatch(_state.tr..setSelection(found));
    return true;
  }

  static bool _isMergeContinuation(PMNode cell) {
    for (final key in const ['word', 'cell']) {
      final attrs = cell.attrs[key];
      if (attrs is! Map) continue;
      final value = attrs['vMerge'];
      if (value is String && value.toLowerCase() == 'continue') return true;
      if (value is Map &&
          '${value['value'] ?? value['val'] ?? ''}'.toLowerCase() ==
              'continue') {
        return true;
      }
    }
    return false;
  }

  static int _clamp(int position, PMNode doc) {
    if (position < 0) return 0;
    final max = doc.content.size;
    return position > max ? max : position;
  }
}
