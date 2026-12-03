/// F6 — o MODO cabeçalho/rodapé do Word: duplo clique na região, corpo
/// esmaecido e travado, região da página ativa editável, tracejado + etiqueta
/// no overlay e a aba contextual "Cabeçalho e Rodapé".
///
/// **A regra estrutural desta fase** (§6 do plano): a região NÃO ganha um
/// segundo laço de edição. A mesma [OfficeEditorView] é montada sobre outra
/// RAIZ — outro host, outro `EditorState`, outro [LayoutComposer], outro
/// [PageGraphDomRenderer]. Tudo que a view já resolve (beforeinput cancelado,
/// IME reconciliado, clipboard pelo modelo, undo/redo pelas extensões, mapa
/// de posições) vale de graça na região. Bifurcar a classe significaria
/// corrigir cada bug de edição duas vezes, e a segunda cópia sempre fica para
/// trás.
///
/// Três decisões que valem explicação:
///
/// * **A região vive no OVERLAY, não dentro da página.** Se o host da região
///   fosse filho de `.dq-office-pages`, todo `beforeinput`/`keydown` dela
///   subiria por bubbling até os listeners da view do CORPO, e as duas
///   tratariam o mesmo evento. Na camada de overlay (irmã do canvas) os dois
///   laços ficam realmente isolados; o preço é reposicionar no scroll, que é
///   o que os adornos de objeto e de tabela já fazem.
/// * **O corpo perde o `contenteditable`, não só a opacidade.** Esmaecer é
///   feedback; o que impede a digitação de cair no corpo é o atributo. Ele é
///   escrito pelo renderer, então a troca é uma REPROJEÇÃO, sem recompor.
/// * **O documento da região é gravado a cada tecla, mas a recomposição do
///   corpo acontece ao FECHAR.** Recompor 140 páginas por caractere digitado
///   no cabeçalho travaria a digitação; guardar só no fechamento perderia a
///   edição se a sessão morresse. Guardar sempre e recompor uma vez tem as
///   duas propriedades — o custo é o corpo mostrar o cabeçalho antigo nas
///   outras páginas enquanto o modo está aberto (a página ativa mostra o
///   novo, porque a superfície da região cobre a projeção antiga).
library;

import '../../platform/dom.dart';
import '../layout/dom_renderer.dart';
import '../layout/dom_position_map.dart';
import '../layout/layout_composer.dart';
import '../layout/page_graph.dart';
import '../model/index.dart';
import '../state/index.dart';
import '../history/history.dart' show closeHistory;
import '../office/style_catalog.dart';
import 'ribbon_actions.dart' show retargetCatalogStyles;
import '../view/editor_view.dart';
import '../view/extension.dart';
import 'table_text_style.dart';
import 'controller.dart';

/// Qual região vale para UMA página, e de onde ela veio.
///
/// A variante importa na hora de GRAVAR: uma edição no cabeçalho da primeira
/// página de um documento com `w:titlePg` não pode substituir o cabeçalho
/// padrão de todas as outras. [variant] é a chave em
/// `headerVariants`/`footerVariants`; `null` significa que o compositor caiu
/// no `header`/`footer` simples, e é lá que a edição deve ser gravada.
final class OfficeRegionRef {
  const OfficeRegionRef({
    required this.isHeader,
    required this.variant,
    required this.doc,
    this.section,
  });

  final bool isHeader;
  final String? variant;
  final PMNode? doc;

  /// No modo POR SEÇÃO, a seção que DEFINE esta região (a própria seção da
  /// página ou a anterior de quem ela herda). Editar grava ali — como no
  /// Word, onde mexer num cabeçalho "Igual ao anterior" muda o anterior.
  /// `null` no modelo global.
  final int? section;

  /// Identidade de DESTINO (não de conteúdo): duas refs iguais gravam no
  /// mesmo lugar.
  bool sameTarget(OfficeRegionRef other) =>
      other.isHeader == isHeader &&
      other.variant == variant &&
      other.section == section;
}

/// A sessão de edição de cabeçalho/rodapé. Uma por editor; inativa por
/// padrão e sem custo nenhum enquanto ninguém entra no modo.
class OfficeHeaderFooterSession {
  OfficeHeaderFooterSession(this.controller, {required this.onChanged})
      : _kit = OfficeDomKit(controller.adapter);

  final OfficeWordController controller;

  /// Chamado quando o modo entra, troca de região/página ou sai — o
  /// orquestrador reage atualizando ribbon, réguas e status bar.
  final void Function() onChanged;

  final OfficeDomKit _kit;

  bool _active = false;
  bool _isHeader = true;
  int _pageIndex = 0;
  int? _bodyAnchor;
  PageGraph? _anchorGraph;
  bool _anchorPending = false;
  bool _restoreFocusAfterPagination = false;
  bool _revealAfterPagination = false;
  OfficeRegionRef? _ref;
  PMNode? _mountedDoc;

  /// Há edição gravada no modelo que o CORPO ainda não repaginou. É o que
  /// separa "guardar a cada tecla" de "repaginar uma vez ao fechar": sem esta
  /// marca, o fechamento compararia o documento com ele mesmo (já gravado) e
  /// nunca dispararia a repaginação.
  bool _pendingRecompose = false;

  // Estado de edição (incluindo histórico) pertence à região, não à view
  // descartável. A página não faz parte da chave: páginas que repetem o
  // mesmo cabeçalho compartilham conteúdo e histórico.
  final Map<String, EditorState> _regionStates = {};
  String _stateKey(OfficeRegionRef ref) =>
      '${ref.section == null ? '' : 's${ref.section}:'}'
      '${ref.isHeader ? 'header' : 'footer'}:${ref.variant ?? 'default'}';

  OfficeEditorView? _regionView;
  (int, int, int)? _layoutKey;
  DomElement? _surface;
  DomElement? _frame;
  DomElement? _label;
  DomElement? _coveredRegion;

  bool get isActive => _active;
  bool get isHeader => _isHeader;
  int get pageIndex => _pageIndex;
  int? get bodyAnchor => _active ? _bodyAnchor : null;

  /// A view da região — a MESMA classe do corpo, outra raiz. Null fora do
  /// modo.
  OfficeEditorView? get regionView => _regionView;

  /// A ref cuja edição está em curso (útil para testes e para a aba).
  OfficeRegionRef? get regionRef => _ref;

  /// Rótulo da etiqueta, no vocabulário do Word.
  String get label {
    final base = _isHeader ? 'Cabeçalho' : 'Rodapé';
    final variant = switch (_ref?.variant) {
      'first' => '$base da Primeira Página',
      'even' => '$base de Página Par',
      _ => base,
    };
    // Word: "Cabeçalho -Seção 2-" e "Igual ao anterior" quando herdado.
    final pageSection = controller.sectionIndexOfPage(_pageIndex);
    if (pageSection == null) return variant;
    final linked = _ref?.section != null && _ref!.section != pageSection;
    return '$variant -Seção ${pageSection + 1}-'
        '${linked ? ' (Igual ao Anterior)' : ''}';
  }

  // -- entrada e saída --------------------------------------------------------

  /// Roteia o duplo clique do canvas. Devolve true quando o modo mudou.
  ///
  /// Duplo clique NA região entra (ou troca de página/região); duplo clique
  /// em qualquer outro lugar do canvas, com o modo aberto, sai — é o gesto do
  /// Word, e o simétrico dele.
  bool handleDoubleClick(DomEvent event) {
    final target = event.target;
    var region = target == null ? null : _regionElementAt(target);
    // O content box do CORPO cobre a faixa do rodapé (e do cabeçalho) sempre
    // que a região é mais alta que a margem — ele vem depois na ordem de
    // pintura, e é ele que o browser entrega como alvo. Num timbre com três
    // logotipos no rodapé, o duplo clique "no rodapé" chegava aqui com o
    // corpo como alvo e não abria nada. Por isso a geometria decide: se o
    // ponto do clique está dentro da caixa de uma região da página, é ela.
    if (region == null && event is DomMouseEvent && target != null) {
      region = _regionAtPoint(target, event.clientX, event.clientY);
    }
    if (region != null) {
      final header = region.classes.contains('$officeCssPrefix-header');
      enter(header: header, pageIndex: _pageIndexOfElement(region) ?? 0);
      return true;
    }
    if (!_active) return false;
    // Sair é o gesto do Word para um duplo clique NO CORPO — e só nele. Este
    // handler vive no host (é o que faz o duplo clique dentro da região, que
    // é desenhada no overlay, chegar às caixas de texto de lá), então sem
    // esta guarda um duplo clique dentro do próprio cabeçalho, na ribbon ou
    // numa régua fecharia a sessão que o usuário acabou de abrir.
    if (target == null || !_isInside(target, controller.view.host)) {
      return false;
    }
    const positions = OfficeDomPositionMap();
    final range = event is DomMouseEvent
        ? controller.adapter.caretRangeFromPoint(event.clientX, event.clientY)
        : null;
    final pos =
        range != null && _isInside(range.startContainer, controller.view.host)
            ? positions.modelPositionAt(range.startContainer, range.startOffset)
            : positions.modelPositionAt(target, 0);
    exit();
    final view = controller.view;
    if (pos != null && pos >= 0 && pos <= view.state.doc.content.size) {
      view.dispatch(view.state.tr
        ..setSelection(Selection.near(view.state.doc.resolve(pos))));
    }
    view.focus();
    return true;
  }

  /// A região da PÁGINA clicada cuja caixa contém o ponto ([x], [y] em
  /// coordenadas de tela), ou null. Só olha a página que contém [target]:
  /// o rodapé de uma página e o cabeçalho da seguinte são vizinhos na tela.
  DomElement? _regionAtPoint(DomNode target, num x, num y) {
    if (!_isInside(target, controller.view.host)) return null;
    DomNode? current = target;
    DomElement? page;
    while (current != null) {
      if (current is DomElement &&
          current.classes.contains('$officeCssPrefix-page')) {
        page = current;
        break;
      }
      current = current.parentNode;
    }
    if (page == null) return null;
    final pageBounds = controller.adapter.getElementBounds(page);
    for (final className in const [
      '$officeCssPrefix-header',
      '$officeCssPrefix-footer',
    ]) {
      for (final region in page.querySelectorAll('.$className')) {
        final bounds = controller.adapter.getElementBounds(region);
        if (bounds == null) continue;
        final left = _numOf(bounds['left']);
        final top = _numOf(bounds['top']);
        final width = _numOf(bounds['width']);
        final height = _numOf(bounds['height']);
        // Sem geometria real (fake DOM: toda caixa é igual à da página) o
        // ponto não distingue nada, e o alvo do evento continua mandando.
        if (width <= 0 || height <= 0) continue;
        if (pageBounds != null &&
            _numOf(pageBounds['top']) == top &&
            _numOf(pageBounds['height']) == height) {
          continue;
        }
        if (x >= left && x <= left + width && y >= top && y <= top + height) {
          return region;
        }
      }
    }
    return null;
  }

  static bool _isInside(DomNode node, DomElement ancestor) {
    DomNode? current = node;
    while (current != null) {
      if (current == ancestor) return true;
      current = current.parentNode;
    }
    return false;
  }

  /// Entra no modo (ou troca a região/página editada).
  void enter({required bool header, required int pageIndex}) {
    if (!controller.viewReady) return;
    final pages = controller.view.pageGraph.pages;
    if (pages.isEmpty) return;
    final page = pageIndex.clamp(0, pages.length - 1);
    if (_active && _isHeader == header && _pageIndex == page) return;

    controller.textBoxSession.exit();
    _commit(recompose: false);
    _disposeRegionView();
    _isHeader = header;
    _pageIndex = page;
    final graph = controller.view.pageGraph;
    _bodyAnchor = pages[page].signature.firstBlockOffset + 1;
    for (final entry in graph.positionMap.entries) {
      if (entry.pageIndex == page) {
        _bodyAnchor = entry.docPosStart;
        break;
      }
    }
    _anchorGraph = graph;
    _anchorPending = false;
    _restoreFocusAfterPagination = false;
    _revealAfterPagination = false;
    // Suspender o corpo ANTES de montar a região: a reprojeção do corpo
    // reescreve a seleção nativa nele, e fazê-la depois roubaria o foco que
    // acabamos de dar à região.
    if (!_active) {
      _active = true;
      controller.setBodyEditingSuspended(true);
    }
    controller.view.pinDocumentPosition(_bodyAnchor);
    _mountRegion();
    reposition();
    onChanged();
  }

  /// Botão "Ir para Cabeçalho"/"Ir para Rodapé" da aba contextual.
  void goTo({required bool header}) {
    if (!_active) return;
    enter(header: header, pageIndex: _pageIndex);
  }

  /// Sai do modo: grava a edição, recompõe o corpo uma vez e devolve o
  /// `contenteditable` às páginas.
  void exit() {
    if (!_active) return;
    controller.textBoxSession.exit();
    _active = false;
    // Devolver o `contenteditable` primeiro custa UMA reprojeção barata; na
    // ordem inversa, a repaginação do commit produziria páginas ainda
    // travadas e obrigaria a uma segunda projeção logo depois.
    controller.setBodyEditingSuspended(false);
    controller.view.pinDocumentPosition(null);
    _commit(recompose: true);
    _disposeRegionView();
    _ref = null;
    _mountedDoc = null;
    onChanged();
  }

  /// Atualiza o grafo usado pelo PDF sem encerrar a edição da região.
  void flush() => _commit(recompose: true);

  /// Encerra a sessão SEM gravar — é o caminho de `openDocument`/`dispose`,
  /// onde a região que estava sendo editada deixou de existir.
  void dispose() {
    _active = false;
    _pendingRecompose = false;
    _ref = null;
    _mountedDoc = null;
    _disposeRegionView();
    _regionStates.clear();
  }

  /// Estilos globais também atualizam os estados de regiões fechadas.
  /// Sem isso, reabrir depois descartaria seu histórico por divergência de doc.
  void retargetStoredStyles(
      OfficeStyleCatalog before, OfficeStyleCatalog after) {
    final currentKey = _ref == null ? null : _stateKey(_ref!);
    for (final key in _regionStates.keys.toList()) {
      if (_active && key == currentKey) continue;
      final state = _regionStates[key]!;
      final tr = state.tr;
      retargetCatalogStyles(controller, tr, before, after);
      if (tr.docChanged) {
        _regionStates[key] = state.apply(tr..setMeta('addToHistory', false));
      }
    }
  }

  // -- geometria --------------------------------------------------------------

  /// Reacompanha a página: chamado a cada refresh e no scroll do canvas.
  ///
  /// Também detecta que a região VÁLIDA para a página mudou — é o que
  /// acontece quando "Primeira Página Diferente" ou "Pares/Ímpares" são
  /// ligados com o modo aberto: a página passa a projetar outra variante, e a
  /// superfície tem de passar a editar essa.
  void reposition() {
    if (!_active) return;
    final graph = controller.view.pageGraph;
    if (!identical(graph, _anchorGraph) && _bodyAnchor != null) {
      _anchorGraph = graph;
      _revealAfterPagination = true;
      final entries = graph.positionMap.entries;
      final ready = !graph.isPartial ||
          (entries.isNotEmpty && entries.last.docPosEnd >= _bodyAnchor!);
      if (!ready) {
        if (!_anchorPending) {
          _restoreFocusAfterPagination =
              controller.adapter.hasFocus(controller.activeView.host);
        }
        _anchorPending = true;
      } else {
        _pageIndex = graph.positionMap.pageOf(_bodyAnchor!);
        _anchorPending = false;
        _surface?.setAttribute('data-dq-office-region-page', '$_pageIndex');
      }
    }
    final current = controller.regionForPage(_pageIndex, isHeader: _isHeader);
    final previous = _ref;
    if (!_anchorPending && previous != null && !current.sameTarget(previous)) {
      controller.textBoxSession.exit();
      _commit(recompose: false);
      _disposeRegionView();
      _mountRegion();
    }
    final regionSetup = _regionSetup();
    final layoutKey = (
      regionSetup.widthTwips,
      regionSetup.marginLeftTwips,
      regionSetup.marginRightTwips
    );
    if (_regionView != null && _layoutKey != layoutKey) {
      final oldKey = _layoutKey;
      _layoutKey = layoutKey;
      if (!_regionView!.reconfigureLayout(LayoutComposer(
          setup: regionSetup, fonts: controller.fontLibrary.fontSet))) {
        _layoutKey = oldKey;
      }
    }
    final surface = _surface;
    final frame = _frame;
    if (surface == null || frame == null) return;

    final setup = _setupOfPage();
    final px = controller.pxPerTwip;
    final band = _bandTwips(setup);
    final pageElement = _anchorPending ? null : _pageElementFor(_pageIndex);
    final projected = pageElement
        ?.querySelector('.$officeCssPrefix-${_isHeader ? 'header' : 'footer'}');
    if (projected != _coveredRegion) {
      _coveredRegion?.classes.remove('dq-office-region-covered');
      _coveredRegion = projected;
      projected?.classes.add('dq-office-region-covered');
    }
    // Com virtualização, rolar para longe troca a página editada por um
    // placeholder: sem elemento não há geometria, e posicionar em (0,0) jogaria
    // a superfície para o canto do editor. Some até a página voltar.
    final offscreen = pageElement == null;
    for (final element in [surface, frame]) {
      if (offscreen) {
        element.classes.add('dq-office-hf-offscreen');
      } else {
        element.classes.remove('dq-office-hf-offscreen');
      }
    }
    final bounds = pageElement == null
        ? null
        : controller.adapter.getElementBounds(
            pageElement,
            relativeTo: controller.overlay.layer,
          );
    final left = _numOf(bounds?['left']);
    final top = _numOf(bounds?['top']);
    final bandTop = _isHeader
        ? setup.headerDistanceTwips * px
        : (setup.heightTwips - setup.footerDistanceTwips - band) * px;
    final pageWidth = setup.widthTwips * px;
    final pageHeight = setup.heightTwips * px;
    // Caixas flutuantes podem começar ACIMA do parágrafo âncora. A faixa
    // editável do cabeçalho começa na borda da folha, não na primeira linha;
    // caso contrário mover a caixa para cima recorta seu texto silenciosamente.
    final surfaceTop = _isHeader ? 0.0 : bandTop;
    final surfaceInset = _isHeader ? bandTop : 0.0;
    // A SUPERFÍCIE editável é a faixa em que a região é composta: ela começa
    // exatamente onde o primeiro parágrafo do cabeçalho é desenhado.
    surface.setAttribute(
        'style',
        'left:${left.toStringAsFixed(1)}px;'
            'top:${(top + surfaceTop).toStringAsFixed(1)}px;'
            'width:${pageWidth.toStringAsFixed(1)}px;'
            'height:${(band * px + surfaceInset).toStringAsFixed(1)}px;'
            'box-sizing:border-box;padding-top:${surfaceInset.toStringAsFixed(1)}px;');

    // A MOLDURA é outra coisa, e era aqui que a tela divergia do Word: a área
    // do cabeçalho vai da BORDA DA FOLHA até a linha divisória — a distância
    // até o topo faz parte dela. Desenhando o tracejado só sobre a faixa
    // composta, a tira entre o topo do papel e o conteúdo ficava de fora,
    // como se não pertencesse ao cabeçalho. O rodapé é o simétrico: da linha
    // divisória até a borda de baixo.
    final frameTop = _isHeader ? top : top + bandTop;
    final frameHeight = _isHeader ? bandTop + band * px : pageHeight - bandTop;
    frame.setAttribute(
        'style',
        'left:${left.toStringAsFixed(1)}px;'
            'top:${frameTop.toStringAsFixed(1)}px;'
            'width:${pageWidth.toStringAsFixed(1)}px;'
            'height:${(frameHeight > 1 ? frameHeight : 1).toStringAsFixed(1)}px;');
    if (_label != null) _kit.setText(_label!, label);
  }

  /// Consome uma única solicitação quando a página ancorada já existe.
  /// A rolagem precisa esperar também o reposicionamento da caixa ativa.
  bool takePaginationReveal() {
    if (!_active ||
        _anchorPending ||
        (_surface?.classes.contains('dq-office-hf-offscreen') ?? true)) {
      return false;
    }
    final reveal = _revealAfterPagination;
    _revealAfterPagination = false;
    return reveal;
  }

  /// Chamado depois de reposicionar também a caixa que pode estar aberta.
  void restoreFocusAfterPagination() {
    if (!_active ||
        _anchorPending ||
        (_surface?.classes.contains('dq-office-hf-offscreen') ?? true)) return;
    if (_restoreFocusAfterPagination) {
      _restoreFocusAfterPagination = false;
      // Uma ação posterior em controles/diálogos tem prioridade sobre
      // devolver o caret que a paginação suspendeu.
      final controlFocused = controller.hostElement
          .querySelectorAll('input, select, textarea, button, [role="dialog"]')
          .any(controller.adapter.hasFocus);
      if (!controlFocused) controller.activeView.focus();
    }
  }

  /// A altura da FAIXA da região.
  ///
  /// No Word a área do cabeçalho vai da distância até a borda até a margem
  /// superior, mas cresce quando o conteúdo é mais alto — o cabeçalho empurra
  /// o corpo, e é isso que o compositor já faz com `_headerBodyInsetTwips`. O
  /// piso da faixa é a área natural para que um cabeçalho VAZIO ainda tenha
  /// onde ser clicado.
  int _bandTwips(PageSetupTwips setup) {
    final natural = _isHeader
        ? setup.marginTopTwips - setup.headerDistanceTwips
        : setup.marginBottomTwips - setup.footerDistanceTwips;
    final content = _regionContentHeightTwips();
    final floor = natural > _minimumBandTwips ? natural : _minimumBandTwips;
    return content > floor ? content : floor;
  }

  /// Piso absoluto da faixa (≈0,7 cm): uma seção com margem menor que a
  /// distância do cabeçalho produziria faixa negativa e nada clicável.
  static const int _minimumBandTwips = 400;

  /// Altura do conteúdo COMPOSTO da região, lida do grafo da própria view —
  /// nunca de um cálculo paralelo em twips, que divergiria do desenho.
  int _regionContentHeightTwips() {
    final graph = _regionView?.pageGraph;
    if (graph == null || graph.pages.isEmpty) return 0;
    var bottom = 0;
    for (final fragment in graph.pages.first.fragments) {
      final end = fragment.yTwips + fragment.heightTwips;
      if (end > bottom) bottom = end;
      if (fragment is BlockFragment) {
        var y = fragment.yTwips + fragment.spaceBeforeTwips;
        for (final line in fragment.lines) {
          for (final segment in line.segments) {
            final box = segment.textBox;
            // Imagem atrás/na frente do texto (o brasão de fundo do timbre)
            // não aumenta a região editável: ela pode cobrir a folha toda.
            if (box == null ||
                (box.isImage &&
                    (box.behindText ||
                        box.wrapMode == TextWrapMode.inFrontOfText))) {
              continue;
            }
            final boxEnd = y + box.offsetYTwips + box.heightTwips;
            if (boxEnd > bottom) bottom = boxEnd;
          }
          y += line.heightTwips;
        }
      }
    }
    return bottom;
  }

  PageSetupTwips _setupOfPage() {
    // A seção da âncora é conhecida mesmo antes de a página estar composta.
    return controller.pageSetup;
  }

  // -- montagem da região -----------------------------------------------------

  void _mountRegion() {
    final ref = controller.regionForPage(_pageIndex, isHeader: _isHeader);
    _ref = ref;
    final doc = ref.doc ?? _emptyRegionDoc();
    _mountedDoc = doc;

    final surface = _kit.el('div', 'dq-office-hf-surface');
    surface.setAttribute(
        'data-dq-office-region', _isHeader ? 'header' : 'footer');
    surface.setAttribute('data-dq-office-region-page', '$_pageIndex');
    if (ref.variant != null) {
      surface.setAttribute('data-dq-office-region-variant', ref.variant!);
    }
    controller.overlay.layer.append(surface);
    _surface = surface;

    final frame = _kit.el('div',
        'dq-office-hf-frame dq-office-hf-frame-${_isHeader ? 'header' : 'footer'}');
    final labelElement = _kit.el('span', 'dq-office-hf-label');
    labelElement.appendText(label);
    frame.append(labelElement);
    controller.overlay.layer.append(frame);
    _frame = frame;
    _label = labelElement;

    final extensions = officeDefaultExtensions(controller.schema);
    final cached = _regionStates[_stateKey(ref)];
    if (cached != null && !cached.doc.eq(doc)) {
      controller.documentHistory.forget(_stateKey(ref));
    }
    final state = cached != null && cached.doc.eq(doc)
        ? cached
        : EditorState.create(EditorStateConfig(
            doc: doc,
            plugins: [...OfficeExtensionSet(extensions).plugins, officeTableTextStylePlugin()],
          ));
    _mountedDoc = state.doc;
    final regionSetup = _regionSetup();
    _layoutKey = (
      regionSetup.widthTwips,
      regionSetup.marginLeftTwips,
      regionSetup.marginRightTwips
    );
    _regionView = OfficeEditorView(
      host: surface,
      state: state,
      adapter: controller.adapter,
      extensions: extensions,
      composer: LayoutComposer(
        setup: regionSetup,
        // As MESMAS faces do corpo (as que o `fontLoader` trouxe incluídas):
        // com `options.fonts` a região era medida pela métrica compatível
        // enquanto o corpo já usava a face real, e o cabeçalho em edição
        // quebrava linha em lugar diferente do cabeçalho projetado.
        fonts: controller.fontLibrary.fontSet,
      ),
      renderer: PageGraphDomRenderer(
        document: controller.adapter.document,
        editable: true,
        // A mesma opção do corpo: o corretor não pode ligar num pedaço da
        // superfície e desligar em outro, senão o usuário conclui que ele
        // está quebrado.
        spellcheck: controller.options.spellcheck,
        pxPerPt: 96 / 72 * controller.zoom,
      ),
      // Os hints `lastRenderedPageBreak` descrevem o CORPO gravado pelo Word;
      // não existem para uma região e honrá-los aqui não faria sentido.
      honorRenderedPageBreaks: false,
      onStateChange: _handleRegionChange,
    );

    final historyPage = _pageIndex;
    final historyAnchor = _bodyAnchor;
    controller.documentHistory.attach(_regionView!, _stateKey(ref),
        activate: () {
      controller.textBoxSession.exit();
      // A região já aberta pode ter mudado de página após repaginar.
      // Reativar pelo índice capturado desmontava a seleção correta.
      if (_active && _ref?.sameTarget(ref) == true) return _regionView;
      final page = historyAnchor == null
          ? historyPage
          : controller.view.pageGraph.positionMap.pageOf(historyAnchor);
      enter(header: ref.isHeader, pageIndex: page);
      return _ref != null && _stateKey(_ref!) == _stateKey(ref)
          ? _regionView
          : null;
    });

    // Foco + seleção do modelo, e não só o foco: o `focus()` cru deixava o
    // caret no offset 0 do content box, desenhado com a altura da faixa
    // inteira do rodapé.
    _regionView!.focus();
  }

  /// A geometria em que a região é composta.
  ///
  /// Largura e margens laterais são as da PÁGINA — é o que faz o texto do
  /// cabeçalho quebrar exatamente onde quebra na projeção do corpo. A altura
  /// é deliberadamente generosa e as margens verticais são zero: a região é
  /// uma faixa empilhada a partir do topo do próprio box, e paginar um
  /// cabeçalho não significaria nada. A faixa VISÍVEL é recortada pela
  /// superfície (`overflow:hidden`), não pela composição.
  PageSetupTwips _regionSetup() {
    final setup = _setupOfPage();
    return PageSetupTwips(
      widthTwips: setup.widthTwips,
      heightTwips: _regionCanvasHeightTwips,
      marginTopTwips: 0,
      marginRightTwips: setup.marginRightTwips,
      marginBottomTwips: 0,
      marginLeftTwips: setup.marginLeftTwips,
    );
  }

  /// 22 polegadas: alto o bastante para que nenhuma região real pagine.
  static const int _regionCanvasHeightTwips = 31680;

  PMNode _emptyRegionDoc() => controller.schema.node(
        'doc',
        null,
        Fragment.from([
          controller.schema.node('paragraph', null, Fragment.empty),
        ]),
      );

  /// Cada transação da região grava o documento no orquestrador (sem
  /// recompor) e reajusta a faixa, que pode ter mudado de altura. O
  /// [onChanged] mantém a ribbon acesa pela seleção DA REGIÃO.
  void _handleRegionChange(EditorState state) {
    _commit(recompose: false);
    onChanged();
  }

  /// Grava o documento da região no orquestrador quando ele MUDOU.
  ///
  /// A comparação é por identidade contra o nó montado: entrar no modo, olhar
  /// e sair não pode marcar o documento como sujo nem criar um cabeçalho
  /// vazio onde não havia nenhum.
  void _commit({required bool recompose}) {
    final ref = _ref;
    final view = _regionView;
    if (ref == null || view == null) return;
    final doc = view.state.doc;
    if (!identical(doc, _mountedDoc)) {
      _mountedDoc = doc;
      _pendingRecompose = true;
    }
    if (!_pendingRecompose) return;
    if (!recompose) {
      // O modelo é gravado JÁ: a edição não pode depender de a sessão ser
      // fechada corretamente para sobreviver.
      controller.setRegionDocument(ref, doc);
      return;
    }
    _pendingRecompose = false;
    controller.setRegionDocument(ref, doc, recompose: true);
  }

  void _disposeRegionView() {
    final ref = _ref;
    final view = _regionView;
    if (ref != null && view != null) {
      _regionStates[_stateKey(ref)] =
          view.state.apply(closeHistory(view.state.tr));
    }
    _coveredRegion?.classes.remove('dq-office-region-covered');
    _coveredRegion = null;
    _regionView?.dispose();
    _regionView = null;
    _layoutKey = null;
    _surface?.remove();
    _surface = null;
    _frame?.remove();
    _frame = null;
    _label = null;
  }

  // -- hit-testing ------------------------------------------------------------

  /// A região projetada que contém [node], ou null.
  DomElement? _regionElementAt(DomNode node) {
    final host = controller.view.host;
    DomNode? current = node;
    while (current != null) {
      if (current is DomElement &&
          (current.classes.contains('$officeCssPrefix-header') ||
              current.classes.contains('$officeCssPrefix-footer'))) {
        return current;
      }
      if (current == host) break;
      current = current.parentNode;
    }
    return null;
  }

  int? _pageIndexOfElement(DomElement element) {
    DomNode? current = element;
    while (current != null) {
      if (current is DomElement) {
        final page = current.getAttribute('data-page');
        if (page != null) return int.tryParse(page);
      }
      current = current.parentNode;
    }
    return null;
  }

  /// O elemento da página [index]. O fake DOM só entende seletores simples,
  /// então a filtragem por `data-page` é feita aqui, e não no seletor.
  DomElement? _pageElementFor(int index) {
    for (final element
        in controller.view.host.querySelectorAll('.$officeCssPrefix-page')) {
      if (element.getAttribute('data-page') == '$index') return element;
    }
    return null;
  }

  static double _numOf(Object? value) => value is num ? value.toDouble() : 0.0;
}
