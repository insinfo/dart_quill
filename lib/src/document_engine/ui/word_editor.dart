/// OfficeWordEditor — o editor Word completo como componente da biblioteca.
///
/// O consumidor faz UMA chamada e recebe a experiência inteira:
///
/// ```dart
/// final editor = OfficeWordEditor.mount(
///   host: adapter.document.querySelector('#editor')!,
///   adapter: adapter,
///   document: doc,
///   options: const OfficeWordEditorOptions(mode: OfficeWordMode.word),
/// );
/// ```
///
/// **CSS e ícones são ASSETS do pacote**, não strings embutidas — a
/// aplicação inclui (e pode substituir por temas/ícones próprios):
///
/// ```html
/// <link rel="stylesheet"
///       href="packages/dart_quill/assets/office_word_editor.css">
/// <link rel="stylesheet"
///       href="packages/dart_quill/assets/office_word_icons.css">
/// ```
///
/// O CSS de ícones carrega a fonte externa `assets/icons/quill/quill-icons.ttf`.
/// Os controles usam classes `dq-icon-*`; nenhum SVG é embutido no chrome.
/// Ao copiar os assets, preserve a pasta `icons/quill/` junto ao CSS.
///
/// **Arquitetura:** este arquivo é só o ORQUESTRADOR. Cada peça do chrome é
/// um componente próprio que fala com o editor pela interface
/// [OfficeWordController]:
///
/// * `ribbon.dart` + `tabs/*.dart` — abas (inclusive a contextual de
///   tabela) e realce de estado;
/// * `rulers.dart` — réguas com marcadores de recuo arrastáveis;
/// * `title_bar.dart`, `status_bar.dart` — chrome auxiliar;
/// * `ribbon_actions.dart`, `table_ops.dart` — as ações como funções
///   puras, testáveis sem chrome.
///
/// Três modos ([OfficeWordMode]): `view` (somente leitura), `flow` (edição
/// contínua sem paginação visível) e `word` (completo). A ribbon usa os
/// MESMOS comandos dos atalhos; a aba Layout repagina de verdade
/// ([setPageSetup]); o zoom muda apenas a escala twips→px da projeção.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../platform/dom.dart';
import '../diagnostics/open_document_timing.dart';
import '../layout/dom_position_map.dart';
import '../layout/dom_renderer.dart';
import '../layout/fonts.dart';
import '../layout/footnotes.dart';
import '../layout/layout_composer.dart';
import '../layout/page_graph.dart';
import '../model/index.dart';
import '../office/docx_codec.dart';
import '../office/font_library.dart';
import '../office/json_document.dart';
import '../office/template_fields.dart';
import '../transform/index.dart' show Transform;
import '../office/style_catalog.dart';
import '../office/pdf_service.dart';
import '../office/snapshot.dart';
import '../state/index.dart';
import '../history/history.dart' show closeHistory;
import '../history/history.dart' as history;
import 'style_history.dart';
import 'table_text_style.dart';
import 'page_settings_history.dart';
import 'document_history.dart';
import '../view/editor_view.dart';
import '../view/extension.dart';
import 'context_menu.dart';
import 'controller.dart';
import 'comments.dart';
import 'footnotes.dart';
import 'dialogs/link_dialog.dart';
import 'dialogs/font_dialog.dart';
import 'find_replace.dart';
import 'formatting_marks.dart';
import 'header_footer.dart';
import 'object_adorner.dart';
import 'overlay.dart';
import 'quickbar.dart';
import 'ribbon.dart';
import 'ribbon_actions.dart' as ribbon_actions;
import 'rulers.dart';
import 'status_bar.dart';
import 'table_adorner.dart';
import 'table_border_pen.dart';
import 'text_box_session.dart';
import '../office/text_box_identity.dart';
import 'title_bar.dart';
import 'word_options.dart';
import 'view_preferences.dart';
import 'table_of_contents.dart';
import 'table_formula.dart';

export 'controller.dart'
    show OfficeWordController, OfficeDomKit, OfficeComboBox;
export 'context_menu.dart' show OfficeContextMenu;
export 'dialogs/link_dialog.dart'
    show
        openLinkDialog,
        officeApplyLink,
        officeRemoveLink,
        officeLinkAt,
        officeNormalizeHref,
        officeHyperlinkColor,
        OfficeLinkRange;
export 'find_replace.dart'
    show
        OfficeFindReplacePanel,
        OfficeSearchMatch,
        OfficeSearchOptions,
        officeFindAll,
        officeFindPanel,
        officeReplaceAll,
        officeSelectMatch;
export 'formatting_marks.dart'
    show
        buildFormattingMarksButton,
        officeFormattingMarksClass,
        officeFormattingMarksVisible,
        officeSetFormattingMarks,
        officeToggleFormattingMarks;
export 'header_footer.dart' show OfficeHeaderFooterSession, OfficeRegionRef;
export 'image_insert.dart'
    show
        insertImage,
        pickAndInsertImage,
        imagePixelSize,
        imageMimeType,
        officeImageNode,
        officeImageAccept,
        officeTwipsPerPixel;
export 'layout_options.dart'
    show
        buildLayoutOptionsEntries,
        layoutOptionsButton,
        officeLayoutOptionsGroup,
        openLayoutOptionsPopover;
export 'menu.dart' show OfficeMenuEntry, buildMenu, openMenu, openMenuAt;
export 'object_adorner.dart' show OfficeObjectAdorner, officeResizableNodeTypes;
export 'overlay.dart'
    show OfficeOverlay, OfficePopupHandle, OfficePopupPlacement;
export 'quickbar.dart' show OfficeSelectionQuickbar;
export 'ribbon.dart' show OfficeRibbon, RibbonContext;
export 'rulers.dart' show OfficeHorizontalRuler, OfficeVerticalRuler;
export 'symbol_picker.dart'
    show
        OfficeSymbol,
        officeSymbols,
        officeInsertSymbol,
        buildSymbolGallery,
        openSymbolGallery;
export 'table_adorner.dart'
    show OfficeTableAdorner, officeColumnResizeTolerancePx;
export 'table_map.dart' show OfficeTableMap, OfficeTableCell;
export 'cover_page.dart'
    show
        OfficeCoverPageLayout,
        officeCoverPageLayouts,
        insertCoverPage,
        officeCoverTitlePlaceholder,
        officeCoverSubtitlePlaceholder,
        officeCoverAuthorPlaceholder;
export 'text_box_insert.dart' show insertTextBox;
export 'text_box_session.dart' show OfficeTextBoxSession, OfficeTextBoxRef;
export 'footnotes.dart';
export 'comments.dart';
export 'word_options.dart';

class OfficeWordEditor implements OfficeWordController {
  OfficeWordEditor._(this.host, this.adapter, this.options, this._schema)
      : _kit = OfficeDomKit(adapter);

  /// Monta o editor completo dentro de [host].
  ///
  /// Sem [schema], vale o schema DO DOCUMENTO. Isso não é um detalhe: cada
  /// chamada de `officeQuillSchema()` constrói uma instância nova, e um
  /// editor com schema diferente do documento rejeita silenciosamente toda
  /// inserção posterior (o content matching compara tipos por identidade).
  /// O sintoma é uma transação que "não faz nada" — caro de diagnosticar.
  static OfficeWordEditor mount({
    required DomElement host,
    required DomAdapter adapter,
    required PMNode document,
    OfficeWordEditorOptions options = const OfficeWordEditorOptions(),
    Schema? schema,
  }) {
    final resolved = schema ?? document.type.schema;
    if (schema != null && !identical(schema, document.type.schema)) {
      throw ArgumentError.value(
        schema,
        'schema',
        'o documento foi construído com OUTRA instância de Schema; '
            'tipos de nó são comparados por identidade e toda edição '
            'posterior seria descartada em silêncio',
      );
    }
    final editor = OfficeWordEditor._(host, adapter, options, resolved);
    editor._build(document);
    return editor;
  }

  final DomElement host;
  @override
  final DomAdapter adapter;
  @override
  final OfficeWordEditorOptions options;
  final Schema _schema;
  final OfficeDomKit _kit;

  late OfficeEditorView _view;
  late PageGraphDomRenderer _renderer;
  late DomElement _pagesHost;
  late DomElement _canvas;

  /// O acervo de faces. Nasce com as que a aplicação já tinha e cresce com o
  /// que o `fontLoader` trouxer para os documentos abertos.
  late final OfficeFontLibrary _fontLibrary = OfficeFontLibrary(
    faces: options.fonts.faces,
    loader: options.fontLoader,
    adapter: adapter,
    onChanged: _handleFontsChanged,
  );

  late final OfficeOverlay _overlay = OfficeOverlay(this);
  late final OfficeObjectAdorner _objectAdorner = OfficeObjectAdorner(this);
  late final OfficeTableAdorner _tableAdorner = OfficeTableAdorner(this);
  late final OfficeHeaderFooterSession _headerFooter =
      OfficeHeaderFooterSession(this, onChanged: _refresh);
  late final OfficeTextBoxSession _textBox =
      OfficeTextBoxSession(this, onChanged: _refresh);
  late final OfficeFootnoteSession _footnote =
      OfficeFootnoteSession(this, onChanged: _refresh);
  OfficeSelectionQuickbar? _quickbar;
  OfficeContextMenu? _contextMenu;
  DomEventListener? _contextMenuListener;
  DomEventListener? _documentPointerUp;
  OfficeRibbon? _ribbon;
  OfficeHorizontalRuler? _hRuler;
  OfficeVerticalRuler? _vRuler;
  OfficeStatusBar? _statusBar;
  final List<void Function()> _resizeDisposers = [];
  DomElement? _hRulerSlot;
  DomElement? _vRulerSlot;

  double _zoom = 1.0;
  int _lastCanvasScrollLeft = 0;
  int _busyDepth = 0;
  DomElement? _busyOverlay;
  DomElement? _busyLabel;
  bool _disposed = false;
  bool _viewReady = false;
  bool _mountingView = false;

  /// Falso enquanto o modo cabeçalho/rodapé está aberto: as páginas do corpo
  /// nascem SEM `contenteditable`.
  bool _bodyEditable = true;
  bool _dirty = false;
  bool _saveInFlight = false;
  bool _pdfExportInFlight = false;
  int _changeRevision = 0;
  PMNode? _observedDoc;
  late final List<OfficeExtension> _extensions;
  final LayoutMeasurementCache _layoutMeasurementCache =
      LayoutMeasurementCache();
  final LayoutTableCache _layoutTableCache = LayoutTableCache();
  final LayoutTableLineCache _layoutTableLineCache = LayoutTableLineCache();
  late final DomEventListener _saveShortcut;
  late final DomEventListener _chromeShortcut;

  late PageSetupTwips _setup = options.setup;
  late String _documentBaseName = _fileStem(options.title);
  List<PageSetupTwips> _sections = const [];
  PMNode? _header;
  PMNode? _footer;
  Map<String, PMNode> _headerVariants = const {};
  Map<String, PMNode> _footerVariants = const {};
  final Set<String> _editedHeaderVariants = {};
  final Set<String> _editedFooterVariants = {};
  bool _headerFooterFlagsDirty = false;
  bool _titlePage = false;
  bool _evenAndOddHeaders = false;

  /// Cabeçalhos/rodapés POR SEÇÃO. Vazio = o modelo global acima, que é o
  /// de documentos de uma seção só.
  List<LayoutSectionRegions> _sectionRegions = const [];

  /// Formato dos números das notas de rodapé (`w:footnotePr` do arquivo).
  OfficeFootnoteNumbering _footnoteNumbering = const OfficeFootnoteNumbering();
  OfficeFootnoteNumbering get footnoteNumbering => _footnoteNumbering;

  /// Formato dos números das notas de FIM (`w:endnotePr` do arquivo).
  OfficeFootnoteNumbering _endnoteNumbering = officeDefaultEndnoteNumbering;
  @override
  OfficeFootnoteNumbering get endnoteNumbering => _endnoteNumbering;

  /// Regiões por seção alteradas na sessão (`seção|h|variante` ou
  /// `seção|f|variante`) e seções cuja "Primeira página diferente" mudou —
  /// só elas são reescritas no DOCX.
  final Set<String> _editedSectionRegions = {};
  final Set<int> _editedSectionTitlePages = {};
  OfficeDocumentSnapshot? _sourceSnapshot;
  Uint8List? _sourceDocxBytes;
  Map<String, dynamic>? _sourceMap;
  OfficeStyleCatalog? _styleCatalog = OfficeStyleCatalog.newDocument();
  OfficeStyleCatalog? _observedStyleHistory;
  OfficePageSettings? _observedPageSettings;
  OfficePageSettings get _pageSettings => OfficePageSettings(
      setup: _setup,
      sections: _sections,
      titlePage: _titlePage,
      evenAndOddHeaders: _evenAndOddHeaders,
      pageSetupDirty: _pageSetupDirty,
      headerFooterFlagsDirty: _headerFooterFlagsDirty);

  /// `lastRenderedPageBreak` é um cache do Word válido apenas para o estado
  /// recém-aberto. A primeira edição ou alteração de papel/margens o invalida
  /// por toda a sessão; salvar e trocar o zoom não o tornam válido novamente.
  bool _renderedPageBreakHintsValid = true;

  /// Um documento novo sempre grava o setup corrente. Num DOCX aberto, o
  /// `sectPr` original fica byte a byte até a aba Layout ser realmente usada.
  bool _pageSetupDirty = true;

  // -- OfficeWordController ---------------------------------------------------

  @override
  Schema get schema => _schema;
  @override
  OfficeOverlay get overlay => _overlay;
  @override
  DomElement get hostElement => host;
  @override
  OfficeEditorView get view => _view;

  /// A edição corrente pode estar na região: comandos, undo e a quickbar
  /// seguem para lá enquanto o modo cabeçalho/rodapé está aberto. Réguas,
  /// status bar e adornos continuam usando [view] — eles falam da PÁGINA.
  @override
  final OfficeDocumentHistory documentHistory = OfficeDocumentHistory();

  @override
  OfficeEditorView get activeView =>
      _textBox.boxView ??
      _footnote.noteView ??
      _headerFooter.regionView ??
      _view;
  @override
  OfficeHeaderFooterSession get headerFooter => _headerFooter;

  /// A sessão de edição de caixa de texto (F9).
  @override
  OfficeTextBoxSession get textBoxSession => _textBox;
  @override
  OfficeFootnoteSession get footnoteSession => _footnote;
  @override
  bool get titlePage {
    if (_sectionRegions.isEmpty) return _titlePage;
    final section = sectionIndexOfPage(
            _headerFooter.isActive ? _headerFooter.pageIndex : 0) ??
        0;
    return _sectionRegions[section].titlePage;
  }

  /// Os cabeçalhos/rodapés por seção em vigor (vazio no modelo global).
  List<LayoutSectionRegions> get sectionRegions => _sectionRegions;
  @override
  bool get evenAndOddHeaders => _evenAndOddHeaders;
  @override
  bool get viewReady => _viewReady;

  /// A geometria da seção onde o cursor está.
  ///
  /// Com `_sections` preenchida o compositor usa `sections[i]` e IGNORA
  /// `_setup` — devolver `_setup` aqui fazia a régua e os dropdowns de
  /// Layout descreverem uma página que não é a que está na tela num
  /// documento com seção paisagem no meio.
  @override
  PageSetupTwips get pageSetup =>
      _sections.isEmpty ? _setup : _sections[_selectionSectionIndex()];

  /// Índice da seção que contém a seleção, contando as quebras anteriores —
  /// a mesma regra do compositor (`_endsSection`).
  int _selectionSectionIndex() {
    if (_sections.length <= 1 || !_viewReady) return 0;
    final doc = _view.state.doc;
    final target = _headerFooter.bodyAnchor ?? _view.state.selection.from;
    var offset = 0;
    var section = 0;
    for (var i = 0; i < doc.childCount; i++) {
      final block = doc.child(i);
      // O bloco que CARREGA a quebra ainda pertence à seção que termina
      // nele — é a mesma regra do compositor ("o `sectPr` descreve a seção
      // que termina NELE"). Por isso a checagem vem antes da contagem.
      if (target < offset + block.nodeSize) return section;
      offset += block.nodeSize;
      final style = block.attrs['style'];
      if (style is Map &&
          style['sectionBreak'] == true &&
          section + 1 < _sections.length) {
        section++;
      }
    }
    return section;
  }

  @override
  double get zoom => _zoom;
  @override
  double get pxPerTwip => 96 / 72 / 20 * _zoom;
  @override
  String get documentBaseName => _documentBaseName;
  @override
  bool get isDirty => _dirty;

  PageGraph get pageGraph => _view.pageGraph;
  EditorState get state => _view.state;

  @override
  void dispatch(Transaction tr) => activeView.dispatch(tr);

  @override
  bool runCommand(String name) => activeView.runCommand(name);

  @override
  void syncSelection() => activeView.syncSelectionFromDom();

  /// Rola o canvas até a seleção, medindo o BLOCO projetado.
  ///
  /// A medida é do elemento porque é o que existe: `getRangeBounds` depende
  /// de uma seleção nativa já escrita, e ela pode estar num `<input>` do
  /// painel que acabou de comandar a navegação. Sem geometria (VM/fake DOM)
  /// os retângulos são todos iguais e a conta simplesmente não rola nada —
  /// nunca rola para o lugar errado.
  @override
  void revealSelection() {
    if (_disposed || !_viewReady) return;
    final position = const OfficeDomPositionMap()
        .domPositionFor(_pagesHost, view.state.selection.from);
    if (position == null) return;
    DomNode? node = position.node;
    while (node != null && node is! DomElement) {
      node = node.parentNode;
    }
    final element = node is DomElement ? node : _pagesHost;
    final bounds = adapter.getElementBounds(element, relativeTo: _canvas);
    if (bounds == null) return;
    final top = _numOf(bounds['top']);
    final height = _numOf(bounds['height']);
    final viewport = _canvas.clientHeight.toDouble();
    if (viewport <= 0) return;
    // Uma folga de meia tela acima deixa a ocorrência no meio do viewport, e
    // não colada na borda de onde ela sairia com o próximo passo.
    const margin = 40.0;
    if (top < margin) {
      _canvas.scrollBy(0, top - margin);
    } else if (top + height > viewport - margin) {
      _canvas.scrollBy(0, top + height - viewport + margin);
    }
  }

  @override
  OfficeFontLibrary get fontLibrary => _fontLibrary;

  /// As faces em vigor AGORA — o que o compositor mede e o que o PDF embute.
  LayoutFontSet get fontSet => _fontLibrary.fontSet;

  /// Pede ao `fontLoader` as faces que o documento aberto usa e recompõe uma
  /// vez, se alguma chegar.
  ///
  /// Público porque a aplicação pode querer AGUARDAR (abrir o documento já
  /// com a tipografia final, sem o pisca de recomposição) em vez de deixar o
  /// editor resolver em segundo plano.
  @override
  Future<int> loadDocumentFonts() {
    if (_disposed || !_viewReady || options.fontLoader == null) {
      return Future.value(0);
    }
    return _fontLibrary.ensureForDocument(
      _view.state.doc,
      extraDocuments: [
        if (_header != null) _header!,
        if (_footer != null) _footer!,
        ..._headerVariants.values,
        ..._footerVariants.values,
        for (final section in _sectionRegions) ...[
          ...section.headers.values,
          ...section.footers.values,
        ],
      ],
    );
  }

  /// Faces novas entraram: a métrica do documento mudou, então ele repagina.
  ///
  /// UMA recomposição por lote de fontes (o `ensureAll` espera todas antes de
  /// avisar), e nunca durante a montagem — remontar a view no meio do
  /// `_build` deixaria o editor sem projeção.
  void _handleFontsChanged() {
    if (_disposed || !_viewReady) return;
    _renderedPageBreakHintsValid = false;
    _layoutMeasurementCache.clear();
    _layoutTableCache.clear();
    _layoutTableLineCache.clear();
    _remountPreservingState();
  }

  @override
  OfficeStyleCatalog? get styleCatalog => _styleCatalog;

  @override
  void styleCatalogChanged({Transaction? transaction}) {
    final current = _styleCatalog;
    final before = officeStyleHistoryKey.getState(_view.state);
    if (current == null || before == null) return;
    final tr = transaction ?? _view.state.tr;
    closeHistory(tr);
    tr.step(OfficeStyleCatalogStep(before, current));
    _view.dispatch(tr);
    // A próxima digitação é outra ação, mesmo sem intervalo entre eventos.
    _view.dispatch(closeHistory(_view.state.tr));
    // Fechar o grupo também projeta a seleção do corpo. Restaure a seleção
    // nativa da raiz editada; foco DOM sozinho não basta para beforeinput.
    if (!identical(activeView, _view)) activeView.focus();
  }

  @override
  Map? currentBlockStyle() {
    final style = activeView.state.selection.fromRes.parent.attrs['style'];
    return style is Map ? style : null;
  }

  @override
  void applyBlockStyle(Map<String, dynamic> patch) {
    final target = activeView;
    final state = target.state;
    final tr = state.tr;
    state.doc.nodesBetween(state.selection.from, state.selection.to,
        (node, pos, parent, index) {
      if (!node.isTextblock) return true;
      final style = node.attrs['style'];
      tr.setNodeMarkup(pos, null, {
        ...node.attrs,
        'style': {if (style is Map) ...style.cast<String, dynamic>(), ...patch},
      });
      return false;
    });
    if (tr.docChanged) target.dispatch(tr);
  }

  /// O PDF da MESMA paginação que está na tela — não há segunda composição.
  @override
  Uint8List exportPdf() {
    _textBox.flush();
    _footnote.flush();
    _headerFooter.flush();
    return OfficePdfService(title: documentBaseName, fonts: fontSet)
        .fromPageGraph(_view.pageGraph)
        .bytes;
  }

  @override
  Future<Uint8List> exportPdfAsync({Map<String, int>? timings}) async {
    _textBox.flush();
    _footnote.flush();
    _headerFooter.flush();
    return (await OfficePdfService(title: documentBaseName, fonts: fontSet)
            .fromPageGraphAsync(
      _view.pageGraph,
      timings: timings,
    ))
        .bytes;
  }

  @override
  Future<void> savePdf() async {
    if (_disposed || _pdfExportInFlight) return;
    _pdfExportInFlight = true;
    await runBusy('Exportando PDF…', () => _savePdfInner());
  }

  Future<void> _savePdfInner() async {
    final filename = '$documentBaseName.pdf';
    final timings = <String, int>{};
    final watch = Stopwatch()..start();
    adapter.document.body.setAttribute(
      'data-dq-office-export-timings',
      '{}',
    );
    try {
      final bytes = await exportPdfAsync(timings: timings);
      // Give the browser one paint opportunity after the cooperative renderer
      // has completed before allocating the native Blob.
      await Future<void>.delayed(Duration.zero);
      final handoffWatch = Stopwatch()..start();
      await adapter.downloadBytesAsync(
        filename,
        'application/pdf',
        bytes,
        timings: timings,
      );
      handoffWatch.stop();
      timings['downloadHandoffUs'] = handoffWatch.elapsedMicroseconds;
      watch.stop();
      adapter.document.body.setAttribute(
        'data-dq-office-export-timings',
        jsonEncode({
          'totalMs': watch.elapsedMicroseconds / 1000,
          for (final entry in timings.entries)
            entry.key:
                entry.key.endsWith('Us') ? entry.value / 1000 : entry.value,
        }),
      );
    } finally {
      _pdfExportInFlight = false;
    }
  }

  List<PageSetupTwips>? get _exportSectionSetups {
    if (_sections.isNotEmpty) return _sections;
    if (!_pageSetupDirty) return null;
    // Uma lista explícita também remove sectPr antigos dos parágrafos
    // importados quando a última fronteira foi apagada durante a edição.
    var count = 1;
    for (var i = 0; i < _view.state.doc.childCount; i++) {
      final style = _view.state.doc.child(i).attrs['style'];
      if (style is Map && style['sectionBreak'] == true) count++;
    }
    return List<PageSetupTwips>.filled(count, _setup);
  }

  /// O DOCX do documento atual. Documentos importados são gravados sobre o
  /// snapshot de origem, preservando partes e blocos que o editor não
  /// representa; documentos novos partem de um pacote mínimo.
  @override
  Uint8List exportDocx() {
    _textBox.flush();
    _footnote.flush();
    final codec = OfficeDocxCodec(schema: _schema);
    final pageSetupOverride = _pageSetupDirty ? _setup : null;
    final sourceBytes = _sourceDocxBytes;
    final sourceMap = _sourceMap;
    if (sourceBytes != null && sourceMap != null) {
      return codec.exportEditedFromDocx(
        sourceBytes,
        sourceMap,
        _view.state.doc,
        pageSetup: pageSetupOverride,
        sectionSetups: _exportSectionSetups,
        headers:
            _editedRegions(_header, _headerVariants, _editedHeaderVariants),
        footers:
            _editedRegions(_footer, _footerVariants, _editedFooterVariants),
        titlePage: _exportTitlePage,
        evenAndOddHeaders: _headerFooterFlagsDirty ? _evenAndOddHeaders : null,
        styleCatalog: _styleCatalog,
        sectionRegions: _sectionRegionEdits(),
      );
    }
    final source = _sourceSnapshot;
    return source == null
        ? codec.exportDocument(_view.state.doc,
            pageSetup: _setup,
            sectionSetups: _exportSectionSetups,
            headers: _allRegions(
                _header ?? _regionOf(options.headerText), _headerVariants),
            footers: _allRegions(
                _footer ?? _regionOf(options.footerText), _footerVariants),
            titlePage: _titlePage,
            evenAndOddHeaders: _evenAndOddHeaders,
            styleCatalog: _styleCatalog,
            sectionRegions: _sectionRegionEdits())
        : codec.exportEdited(
            source,
            _view.state.doc,
            pageSetup: pageSetupOverride,
            sectionSetups: _exportSectionSetups,
            headers:
                _editedRegions(_header, _headerVariants, _editedHeaderVariants),
            footers:
                _editedRegions(_footer, _footerVariants, _editedFooterVariants),
            titlePage: _exportTitlePage,
            evenAndOddHeaders:
                _headerFooterFlagsDirty ? _evenAndOddHeaders : null,
            styleCatalog: _styleCatalog,
            sectionRegions: _sectionRegionEdits(),
          );
  }

  /// `w:titlePg` global só vale no modelo global; por seção, cada seção
  /// grava o seu em [_sectionRegionEdits].
  bool? get _exportTitlePage => _sectionRegions.isNotEmpty
      ? null
      : (_headerFooterFlagsDirty ? _titlePage : null);

  /// As edições por seção desta sessão, no formato do exportador.
  Map<int, OfficeSectionRegionEdits> _sectionRegionEdits() {
    if (_sectionRegions.isEmpty) return const {};
    final headers = <int, Map<String, PMNode?>>{};
    final footers = <int, Map<String, PMNode?>>{};
    for (final key in _editedSectionRegions) {
      final parts = key.split('|');
      final section = int.parse(parts[0]);
      if (section >= _sectionRegions.length) continue;
      final isHeader = parts[1] == 'h';
      final variant = parts[2];
      final own = isHeader
          ? _sectionRegions[section].headers
          : _sectionRegions[section].footers;
      (isHeader ? headers : footers).putIfAbsent(section, () => {})[variant] =
          own[variant];
    }
    return {
      for (final section in {
        ...headers.keys,
        ...footers.keys,
        ..._editedSectionTitlePages
      })
        if (section < _sectionRegions.length)
          section: OfficeSectionRegionEdits(
            headers: headers[section] ?? const {},
            footers: footers[section] ?? const {},
            titlePage: _editedSectionTitlePages.contains(section)
                ? _sectionRegions[section].titlePage
                : null,
          ),
    };
  }

  @override
  Future<Uint8List> exportDocxAsync({Map<String, int>? timings}) async {
    _textBox.flush();
    _footnote.flush();
    final sourceBytes = _sourceDocxBytes;
    final sourceMap = _sourceMap;
    if (sourceBytes != null && sourceMap != null) {
      return OfficeDocxCodec(schema: _schema).exportEditedFromDocxAsync(
        sourceBytes,
        sourceMap,
        _view.state.doc,
        pageSetup: _pageSetupDirty ? _setup : null,
        sectionSetups: _exportSectionSetups,
        headers:
            _editedRegions(_header, _headerVariants, _editedHeaderVariants),
        footers:
            _editedRegions(_footer, _footerVariants, _editedFooterVariants),
        titlePage: _exportTitlePage,
        evenAndOddHeaders: _headerFooterFlagsDirty ? _evenAndOddHeaders : null,
        styleCatalog: _styleCatalog,
        timings: timings,
        sectionRegions: _sectionRegionEdits(),
      );
    }
    return exportDocx();
  }

  /// O documento atual como snapshot persistível — autocontido, com todas as
  /// partes do pacote, pronto para [officeSnapshotToJson].
  ///
  /// Passa pelo MESMO caminho do Save DOCX (o writer preservador), e por
  /// isso o JSON nunca diverge do arquivo que o usuário baixaria: cabeçalhos,
  /// seções, estilos e partes não modeladas entram exatamente como no
  /// `.docx`.
  Future<OfficeDocumentSnapshot> exportSnapshot() async {
    final bytes = await exportDocxAsync();
    final imported = await OfficeDocxCodec(schema: _schema).importAsync(
      bytes,
      documentId: _documentBaseName,
    );
    return imported.snapshot;
  }

  /// O documento atual em JSON, com binários embutidos (base64) ou
  /// separados (referências + [OfficeJsonDocument.assets]).
  Future<OfficeJsonDocument> exportJson({
    OfficeJsonAssetMode mode = OfficeJsonAssetMode.embedded,
  }) async =>
      officeSnapshotToJson(await exportSnapshot(), mode: mode);

  /// Abre um snapshot persistido (de [exportSnapshot] ou do importador DOCX)
  /// como documento novo, com seções, regiões e estilos.
  void openSnapshot(OfficeDocumentSnapshot snapshot, {String? fileName}) {
    final document = PMNode.fromJSON(_schema, snapshot.body);
    final headerVariants =
        OfficeDocxCodec.finalSectionRegionVariantsOf(snapshot.headers, _schema);
    final footerVariants =
        OfficeDocxCodec.finalSectionRegionVariantsOf(snapshot.footers, _schema);
    final emptyRegion = _schema.node('doc', null,
        Fragment.from([_schema.node('paragraph', null, Fragment.empty)]));
    openDocument(
      document,
      setup: OfficeDocxCodec.pageSetupOf(snapshot),
      sections: OfficeDocxCodec.pageSetupsOf(snapshot),
      header: headerVariants['default'] ?? emptyRegion,
      footer: footerVariants['default'] ?? emptyRegion,
      headerVariants: headerVariants,
      footerVariants: footerVariants,
      titlePage: OfficeDocxCodec.titlePageOf(snapshot),
      evenAndOddHeaders: OfficeDocxCodec.evenAndOddHeadersOf(snapshot),
      sourceSnapshot: snapshot,
      sourceFileName: fileName ?? '${snapshot.documentId}.docx',
      sectionRegions: OfficeDocxCodec.sectionRegionsOf(snapshot, _schema),
    );
  }

  /// Abre um JSON salvo por [exportJson]. No modo separado, [loadAsset]
  /// busca cada binário referenciado (uma vez por id).
  Future<void> openJson(
    Object json, {
    OfficeJsonAssetLoader? loadAsset,
    Map<String, Uint8List> assets = const {},
    String? fileName,
  }) async {
    final snapshot = loadAsset == null
        ? officeSnapshotFromJson(json, assets: assets)
        : await officeSnapshotFromJsonAsync(json, loadAsset: loadAsset);
    openSnapshot(snapshot, fileName: fileName);
  }

  /// Os nomes das lacunas de modelo (`{{orgao}}`, `MERGEFIELD`) no corpo e
  /// em todos os cabeçalhos/rodapés, na ordem do documento.
  List<String> templateFieldNames({
    OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  }) =>
      officeTemplateFieldNames(
        _view.state.doc,
        extra: [
          ..._allRegions(_header, _headerVariants).values,
          ..._allRegions(_footer, _footerVariants).values,
          for (final section in _sectionRegions) ...[
            ...section.headers.values,
            ...section.footers.values,
          ],
        ],
        syntax: syntax,
      );

  /// Preenche as lacunas do corpo (UMA transação — um Ctrl+Z desfaz tudo) e
  /// das regiões. Devolve quantas lacunas foram preenchidas.
  int fillTemplateFields(
    Map<String, String> values, {
    OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
    OfficeTemplateMissing missing = OfficeTemplateMissing.keep,
  }) {
    if (_disposed) return 0;
    _textBox.flush();
    _footnote.flush();
    if (missing == OfficeTemplateMissing.error) {
      // Valida TUDO antes de tocar em qualquer raiz: um erro no rodapé não
      // pode deixar o corpo preenchido pela metade.
      final names = templateFieldNames(syntax: syntax).toSet();
      final absent = names.difference(values.keys.toSet());
      if (absent.isNotEmpty) throw OfficeTemplateMissingValues(absent);
    }
    final tr = _view.state.tr;
    var filled =
        officeFillTemplateInto(tr, values, syntax: syntax, missing: missing);
    if (tr.docChanged) _view.dispatch(tr);
    var regionsChanged = false;
    for (var section = 0; section < _sectionRegions.length; section++) {
      for (final isHeader in const [true, false]) {
        final own = isHeader
            ? _sectionRegions[section].headers
            : _sectionRegions[section].footers;
        for (final entry in own.entries) {
          final regionTr = Transform(entry.value);
          final count = officeFillTemplateInto(regionTr, values,
              syntax: syntax, missing: missing);
          if (count == 0) continue;
          filled += count;
          regionsChanged = true;
          setRegionDocument(
            OfficeRegionRef(
              isHeader: isHeader,
              variant: entry.key,
              doc: entry.value,
              section: section,
            ),
            regionTr.doc,
          );
        }
      }
    }
    for (final isHeader in _sectionRegions.isEmpty
        ? const [true, false]
        : const <bool>[]) {
      final regions = isHeader
          ? _allRegions(_header, _headerVariants)
          : _allRegions(_footer, _footerVariants);
      final hasVariants =
          (isHeader ? _headerVariants : _footerVariants).isNotEmpty;
      for (final entry in regions.entries) {
        final regionTr = Transform(entry.value);
        final count = officeFillTemplateInto(regionTr, values,
            syntax: syntax, missing: missing);
        if (count == 0) continue;
        filled += count;
        regionsChanged = true;
        setRegionDocument(
          OfficeRegionRef(
            isHeader: isHeader,
            variant: hasVariants ? entry.key : null,
            doc: entry.value,
          ),
          regionTr.doc,
        );
      }
    }
    if (regionsChanged) _remountPreservingState();
    return filled;
  }

  /// Insere o marcador de uma lacuna (`{{nome}}`) na seleção atual.
  void insertTemplateField(
    String name, {
    OfficeTemplateSyntax syntax = OfficeTemplateSyntax.braces,
  }) {
    if (_disposed) return;
    final view = activeView;
    final state = view.state;
    view.dispatch(state.tr.insertText(
        syntax.marker(name), state.selection.from, state.selection.to));
  }

  /// As regiões editadas na sessão, por chave de variante, para a
  /// exportação reserializar a PARTE correspondente.
  ///
  /// Um documento sem variantes ainda tem a região `default` (o `_header`
  /// simples): mandá-la sob essa chave é o que faz a edição de um cabeçalho
  /// comum chegar ao arquivo. As variantes, quando existem, mandam sozinhas
  /// — `_header` nesse caso é apenas um apelido da `default`.
  Map<String, PMNode> _editedRegions(
      PMNode? single, Map<String, PMNode> variants, Set<String> edited) {
    final regions = _allRegions(single, variants);
    return {
      for (final entry in regions.entries)
        if (edited.contains(entry.key)) entry.key: entry.value
    };
  }

  Map<String, PMNode> _allRegions(
          PMNode? single, Map<String, PMNode> variants) =>
      {
        if (single != null) 'default': single,
        ...variants,
      };

  /// Caminho único de Save usado pelo botão DOCX e por Ctrl/Cmd+S.
  @override
  Future<void> saveDocx() async {
    if (_disposed || _saveInFlight) return;
    _saveInFlight = true;
    await runBusy('Salvando DOCX…', () => _saveDocxInner());
  }

  Future<void> _saveDocxInner() async {
    final saveRevision = _changeRevision;
    final filename = '$documentBaseName.docx';
    final timings = <String, int>{};
    final watch = Stopwatch()..start();
    adapter.document.body.setAttribute(
      'data-dq-office-export-timings',
      '{}',
    );
    try {
      final bytes = await exportDocxAsync(timings: timings);
      // The DOCX reader/signature context becomes collectible when export
      // returns. A few separate tasks give V8 incremental-cleanup windows
      // before Blob allocation without adding a fixed wall-clock delay.
      for (var turn = 0; turn < 4; turn++) {
        await Future<void>.delayed(Duration.zero);
      }
      final handoffWatch = Stopwatch()..start();
      await adapter.downloadBytesAsync(
        filename,
        'application/vnd.openxmlformats-officedocument'
        '.wordprocessingml.document',
        bytes,
        timings: timings,
      );
      handoffWatch.stop();
      timings['downloadHandoffUs'] = handoffWatch.elapsedMicroseconds;
      watch.stop();
      adapter.document.body.setAttribute(
        'data-dq-office-export-timings',
        jsonEncode({
          'totalMs': watch.elapsedMicroseconds / 1000,
          for (final entry in timings.entries)
            entry.key:
                entry.key.endsWith('Us') ? entry.value / 1000 : entry.value,
        }),
      );
      // Uma edição/abertura ocorrida enquanto a serialização aguardava não
      // pode ser marcada como salva por um download do estado anterior.
      if (_changeRevision == saveRevision) _setDirty(false);
    } finally {
      _saveInFlight = false;
    }
  }

  /// Overlay de ocupado com spinner. Aparece na PRIMEIRA entrada e some na
  /// última saída (contador), então abrir + prewarm + compose exibem UM
  /// spinner contínuo. O trabalho pesado do editor é cooperativo (cede o
  /// event loop), então a animação CSS continua rodando.
  @override
  Future<T> runBusy<T>(String label, Future<T> Function() action) async {
    if (_disposed) return action();
    _busyDepth++;
    _showBusy(label);
    // Um frame para o browser PINTAR o overlay antes do primeiro slice de
    // trabalho síncrono.
    await Future<void>.delayed(Duration.zero);
    try {
      return await action();
    } finally {
      _busyDepth--;
      if (_busyDepth <= 0) {
        _busyDepth = 0;
        _hideBusy();
      }
    }
  }

  void _showBusy(String label) {
    var overlay = _busyOverlay;
    if (overlay == null) {
      overlay = _kit.el('div', 'dq-office-busy');
      final box = _kit.el('div', 'dq-office-busy-box');
      box.append(_kit.el('div', 'dq-office-busy-spinner'));
      _busyLabel = _kit.el('span', 'dq-office-busy-label');
      box.append(_busyLabel!);
      overlay.append(box);
      _busyOverlay = overlay;
    }
    if (_busyLabel != null) _kit.setText(_busyLabel!, label);
    if (overlay.parentNode == null) host.append(overlay);
    host.setAttribute('data-dq-office-busy', 'true');
  }

  void _hideBusy() {
    _busyOverlay?.remove();
    host.setAttribute('data-dq-office-busy', 'false');
  }

  /// Troca a escala da projeção. Só a borda twips→px muda: grafo, mapa de
  /// posições e PDF ficam idênticos — e o histórico de undo sobrevive,
  /// porque o `EditorState` é reaproveitado.
  @override
  void setZoom(double zoom) {
    if (_disposed || !zoom.isFinite || zoom <= 0) return;
    _zoom = zoom.clamp(0.1, 5.0);
    _rebuildRulers();
    _view.setProjectionScale(96 / 72 * _zoom);
    _headerFooter.regionView?.setProjectionScale(96 / 72 * _zoom);
    _textBox.boxView?.setProjectionScale(96 / 72 * _zoom);
    _footnote.noteView?.setProjectionScale(96 / 72 * _zoom);
    _refresh();
  }

  /// Troca a geometria da página (aba Layout). Diferente do zoom, o
  /// documento repagina e a mudança entra no histórico, preservando o texto.
  @override
  void setPageSetup(PageSetupTwips setup) {
    if (_disposed) return;
    final before = _pageSettings;
    if (_sections.length <= 1) {
      if (before.sameAs(before.copyWith(setup: setup))) return;
      _recordPageSettings(before.copyWith(
          setup: setup, sections: const [], pageSetupDirty: true));
      return;
    }
    final index = _selectionSectionIndex();
    final pageColorChanged = setup.pageColor != _sections[index].pageColor;
    final updated = List<PageSetupTwips>.of(_sections);
    updated[index] = setup;
    if (pageColorChanged) {
      for (var i = 0; i < updated.length; i++) {
        updated[i] = updated[i].copyWith(
            pageColor: setup.pageColor,
            clearPageColor: setup.pageColor == null);
      }
    }
    final changesFinal = index == updated.length - 1 || pageColorChanged;
    final next = before.copyWith(
        sections: updated, setup: changesFinal ? updated.last : null);
    if (before.sameAs(next)) return;
    _recordPageSettings(
        next.copyWith(pageSetupDirty: changesFinal ? true : null));
  }

  @override
  void insertSectionAfterSelection({Transaction? transaction}) {
    if (_disposed) return;
    final base = pageSetup;
    final index = _sections.isEmpty ? 0 : _selectionSectionIndex();
    final updated = _sections.isEmpty
        ? <PageSetupTwips>[base, base]
        : (List<PageSetupTwips>.of(_sections)..insert(index + 1, base));
    _recordPageSettings(_pageSettings.copyWith(sections: updated),
        transaction: transaction);
  }

  void _recordPageSettings(OfficePageSettings next,
      {Transaction? transaction}) {
    // Sincronize texto antes de obter a transação do corpo: flush pode mudá-lo.
    if (transaction == null) _textBox.flush(focus: false);
    final before = officePageSettingsKey.getState(_view.state)!;
    if (before.sameAs(next) && transaction == null) return;
    final tr = closeHistory(transaction ?? _view.state.tr);
    tr.step(OfficePageSettingsStep(before, next));
    _view.dispatch(tr);
    _view.dispatch(closeHistory(_view.state.tr));
    activeView.focus();
  }

  void _applyPageSettings(OfficePageSettings value) {
    final flagsChanged = _titlePage != value.titlePage ||
        _evenAndOddHeaders != value.evenAndOddHeaders;
    _setup = value.setup;
    _sections = value.sections;
    _titlePage = value.titlePage;
    _evenAndOddHeaders = value.evenAndOddHeaders;
    _pageSetupDirty = value.pageSetupDirty;
    _headerFooterFlagsDirty = value.headerFooterFlagsDirty;
    if (flagsChanged) _ensureHeaderFooterVariants();
    _renderedPageBreakHintsValid = false;
    _markDirty();
    _remountPreservingState();
    _ribbon?.rebuildActiveTab();
  }

  // -- cabeçalho/rodapé (F6) --------------------------------------------------

  @override
  OfficeRegionRef regionForPage(int pageIndex, {required bool isHeader}) {
    if (_sectionRegions.isNotEmpty) {
      return _sectionRegionRefForPage(pageIndex, isHeader: isHeader);
    }
    final variants = isHeader ? _headerVariants : _footerVariants;
    // A ordem tem de ser a MESMA de `LayoutComposer._regionForPage`: se a UI
    // resolvesse a variante por outra regra, o usuário editaria um cabeçalho
    // que não é o que está desenhado naquela página.
    if (variants.isNotEmpty) {
      for (final key in [
        if (_titlePage && pageIndex == 0) 'first',
        if (_evenAndOddHeaders && (pageIndex + 1).isEven) 'even',
        'default',
      ]) {
        final doc = variants[key];
        if (doc != null) {
          return OfficeRegionRef(isHeader: isHeader, variant: key, doc: doc);
        }
      }
    }
    return OfficeRegionRef(
      isHeader: isHeader,
      variant: null,
      doc: isHeader
          ? (_header ?? _regionOf(options.headerText))
          : (_footer ?? _regionOf(options.footerText)),
    );
  }

  /// A variante que a página mostra no modo por seção — a MESMA regra de
  /// `LayoutComposer._sectionRegionForPage`.
  String _sectionVariantForPage(int pageIndex, int section) {
    final pages = _view.pageGraph.pages;
    var firstOfSection = pageIndex;
    for (final page in pages) {
      if (page.sectionIndex == section) {
        firstOfSection = page.index;
        break;
      }
    }
    if (_sectionRegions[section].titlePage && pageIndex == firstOfSection) {
      return 'first';
    }
    if (_evenAndOddHeaders && (pageIndex + 1).isEven) return 'even';
    return 'default';
  }

  OfficeRegionRef _sectionRegionRefForPage(int pageIndex,
      {required bool isHeader}) {
    final section = sectionIndexOfPage(pageIndex) ?? 0;
    final variant = _sectionVariantForPage(pageIndex, section);
    final owner = officeSectionRegionOwner(_sectionRegions, section, variant,
        isHeader: isHeader);
    if (owner == null) {
      // Ninguém define a variante: a edição cria a região NA seção da
      // página (no Word, digitar num cabeçalho vazio da seção 3 não muda as
      // seções 1 e 2).
      return OfficeRegionRef(
        isHeader: isHeader,
        variant: variant,
        doc: _schema.node(
            'doc', null, Fragment.from([_schema.node('paragraph', null)])),
        section: section,
      );
    }
    final own = isHeader
        ? _sectionRegions[owner].headers
        : _sectionRegions[owner].footers;
    return OfficeRegionRef(
      isHeader: isHeader,
      variant: variant,
      doc: own[variant],
      section: owner,
    );
  }

  @override
  int? sectionIndexOfPage(int pageIndex) {
    if (_sectionRegions.isEmpty || !_viewReady) return null;
    final pages = _view.pageGraph.pages;
    if (pages.isEmpty) return 0;
    final page = pages[pageIndex.clamp(0, pages.length - 1)];
    return page.sectionIndex.clamp(0, _sectionRegions.length - 1);
  }

  @override
  bool isRegionLinkedToPrevious(int pageIndex, {required bool isHeader}) {
    final section = sectionIndexOfPage(pageIndex);
    if (section == null || section == 0) return false;
    final variant = _sectionVariantForPage(pageIndex, section);
    final own = isHeader
        ? _sectionRegions[section].headers
        : _sectionRegions[section].footers;
    return !own.containsKey(variant);
  }

  @override
  void setRegionLinkedToPrevious(int pageIndex,
      {required bool isHeader, required bool linked}) {
    if (_disposed) return;
    final section = sectionIndexOfPage(pageIndex);
    if (section == null || section == 0) return;
    if (isRegionLinkedToPrevious(pageIndex, isHeader: isHeader) == linked) {
      return;
    }
    final variant = _sectionVariantForPage(pageIndex, section);
    final wasActive = _headerFooter.isActive;
    final wasHeader = _headerFooter.isHeader;
    _textBox.flush();
    _footnote.flush();
    if (wasActive) _headerFooter.exit();
    final current = _sectionRegions[section];
    final own = Map<String, PMNode>.of(
        isHeader ? current.headers : current.footers);
    if (linked) {
      own.remove(variant);
    } else {
      // Desvincular COPIA o que a seção herdava: o usuário parte do mesmo
      // cabeçalho e só então o altera — exatamente o que o Word faz.
      final inherited = officeResolveSectionRegion(
          _sectionRegions, section - 1, variant,
          isHeader: isHeader);
      own[variant] = inherited ??
          _schema.node(
              'doc', null, Fragment.from([_schema.node('paragraph', null)]));
    }
    _replaceSectionRegions(
        section,
        isHeader
            ? current.copyWith(headers: Map.unmodifiable(own))
            : current.copyWith(footers: Map.unmodifiable(own)));
    _editedSectionRegions.add('$section|${isHeader ? 'h' : 'f'}|$variant');
    _renderedPageBreakHintsValid = false;
    _markDirty();
    _remountPreservingState();
    if (wasActive) _headerFooter.enter(header: wasHeader, pageIndex: pageIndex);
  }

  void _replaceSectionRegions(int section, LayoutSectionRegions value) {
    _sectionRegions = List.unmodifiable([
      for (var i = 0; i < _sectionRegions.length; i++)
        i == section ? value : _sectionRegions[i],
    ]);
  }

  @override
  void setRegionDocument(OfficeRegionRef ref, PMNode doc,
      {bool recompose = false}) {
    if (_disposed) return;
    final targetSection = ref.section;
    if (targetSection != null &&
        targetSection < _sectionRegions.length &&
        ref.variant != null) {
      final current = _sectionRegions[targetSection];
      final own = Map<String, PMNode>.of(
          ref.isHeader ? current.headers : current.footers);
      own[ref.variant!] = doc;
      _replaceSectionRegions(
          targetSection,
          ref.isHeader
              ? current.copyWith(headers: Map.unmodifiable(own))
              : current.copyWith(footers: Map.unmodifiable(own)));
      _editedSectionRegions
          .add('$targetSection|${ref.isHeader ? 'h' : 'f'}|${ref.variant}');
      _renderedPageBreakHintsValid = false;
      _markDirty();
      if (recompose) _remountPreservingState();
      return;
    }
    final variant = ref.variant;
    (ref.isHeader ? _editedHeaderVariants : _editedFooterVariants)
        .add(variant ?? 'default');
    if (variant == null) {
      if (ref.isHeader) {
        _header = doc;
      } else {
        _footer = doc;
      }
    } else {
      final variants = ref.isHeader ? _headerVariants : _footerVariants;
      final previous = variants[variant];
      final updated =
          Map<String, PMNode>.unmodifiable({...variants, variant: doc});
      if (ref.isHeader) {
        _headerVariants = updated;
        // O importador aponta `header`/`footer` para a variante `default`;
        // deixar o campo simples preso ao nó ANTIGO faria o prewarm e o
        // fallback medirem um cabeçalho que ninguém mais projeta.
        if (identical(_header, previous)) _header = doc;
      } else {
        _footerVariants = updated;
        if (identical(_footer, previous)) _footer = doc;
      }
    }
    // A região muda a altura do inset do corpo: os hints de quebra do Word
    // deixam de descrever este documento.
    _renderedPageBreakHintsValid = false;
    _markDirty();
    if (recompose) _remountPreservingState();
  }

  @override
  void setHeaderFooterFlags({bool? titlePage, bool? evenAndOddHeaders}) {
    if (_disposed) return;
    if (_sectionRegions.isNotEmpty && titlePage != null) {
      // "Primeira Página Diferente" é da SEÇÃO da página em edição.
      final section = sectionIndexOfPage(
              _headerFooter.isActive ? _headerFooter.pageIndex : 0) ??
          0;
      if (_sectionRegions[section].titlePage != titlePage) {
        final wasActive = _headerFooter.isActive;
        final wasHeader = _headerFooter.isHeader;
        final pageIndex = _headerFooter.pageIndex;
        _textBox.flush();
        _footnote.flush();
        if (wasActive) _headerFooter.exit();
        _replaceSectionRegions(section,
            _sectionRegions[section].copyWith(titlePage: titlePage));
        _editedSectionTitlePages.add(section);
        _renderedPageBreakHintsValid = false;
        _markDirty();
        _remountPreservingState();
        if (wasActive) {
          _headerFooter.enter(header: wasHeader, pageIndex: pageIndex);
        }
      }
      if (evenAndOddHeaders == null) return;
      titlePage = null;
    }
    if ((titlePage == null || titlePage == _titlePage) &&
        (evenAndOddHeaders == null || evenAndOddHeaders == _evenAndOddHeaders))
      return;
    final wasActive = _headerFooter.isActive;
    final wasHeader = _headerFooter.isHeader;
    final pageIndex = _headerFooter.pageIndex;
    _textBox.flush();
    _footnote.flush();
    if (wasActive) _headerFooter.exit();
    _recordPageSettings(_pageSettings.copyWith(
        titlePage: titlePage,
        evenAndOddHeaders: evenAndOddHeaders,
        headerFooterFlagsDirty: true));
    if (wasActive) _headerFooter.enter(header: wasHeader, pageIndex: pageIndex);
  }

  void _ensureHeaderFooterVariants() {
    // A new first/even region starts blank; it must not edit the default
    // region by fallback, nor erase an existing variant when toggled again.
    Map<String, PMNode> ensureVariants(
        PMNode? single, Map<String, PMNode> variants, Set<String> edited) {
      final result = _allRegions(single, variants);
      for (final key in [
        if (_titlePage) 'first',
        if (_evenAndOddHeaders) 'even'
      ]) {
        if (!result.containsKey(key)) {
          result[key] = _schema.node(
              'doc', null, Fragment.from([_schema.node('paragraph')]));
          edited.add(key);
        }
      }
      return Map.unmodifiable(result);
    }

    _headerVariants = ensureVariants(_header ?? _regionOf(options.headerText),
        _headerVariants, _editedHeaderVariants);
    _footerVariants = ensureVariants(_footer ?? _regionOf(options.footerText),
        _footerVariants, _editedFooterVariants);
  }

  @override
  void setBodyEditingSuspended(bool suspended) {
    if (_disposed) return;
    final changed = _bodyEditable == suspended;
    _bodyEditable = !suspended;
    if (suspended && _headerFooter.isActive) {
      host.classes.add('dq-office-app-hf');
    } else {
      host.classes.remove('dq-office-app-hf');
    }
    if (!_viewReady || !changed) return;
    _renderer.editable = _rendererEditable;
    _view.nativeSelectionEnabled = _bodyEditable;
    // Só a projeção muda; o grafo é o mesmo, então nada é recomposto.
    _view.reproject();
  }

  bool get _rendererEditable =>
      options.mode != OfficeWordMode.view && _bodyEditable;

  /// Abre um documento NOVO (aba Arquivo): estado e histórico recomeçam.
  @override
  void openDocument(
    PMNode doc, {
    PageSetupTwips? setup,
    List<PageSetupTwips>? sections,
    PMNode? header,
    PMNode? footer,
    Map<String, PMNode>? headerVariants,
    Map<String, PMNode>? footerVariants,
    bool titlePage = false,
    bool evenAndOddHeaders = false,
    OfficeDocumentSnapshot? sourceSnapshot,
    Uint8List? sourceDocxBytes,
    Map<String, dynamic>? sourceMap,
    String? sourceFileName,
    OfficeStyleCatalog? styleCatalog,
    List<LayoutSectionRegions>? sectionRegions,
    OfficeFootnoteNumbering? footnoteNumbering,
  }) {
    if (_disposed) return;
    ribbon_actions.stopHighlightPainter(this);
    ribbon_actions.stopFormatPainter(this, clear: true);
    _changeRevision++;
    documentHistory.clear();
    // O modo cabeçalho/rodapé descreve o documento que está saindo: manter a
    // sessão viva editaria uma região que não existe mais.
    _headerFooter.dispose();
    _textBox.dispose();
    _footnote.dispose();
    _bodyEditable = true;
    host.classes.remove('dq-office-app-hf');
    // Só um novo DOCX inicia outro ciclo de validade. Abrir Delta ou outro
    // documento sem pacote de origem não pode ressuscitar hints herdados da
    // sessão anterior.
    _renderedPageBreakHintsValid =
        sourceDocxBytes != null || sourceSnapshot != null;
    if (sourceFileName != null) {
      _documentBaseName = _fileStem(
        sourceFileName,
        fallback: _fileStem(options.title),
      );
    }
    if (setup != null) _setup = setup;
    _sections = sections == null
        ? const []
        : List<PageSetupTwips>.unmodifiable(sections);
    _header = header == null ? null : officeIdentifyTextBoxes(header);
    _footer = footer == null ? null : officeIdentifyTextBoxes(footer);
    _headerFooterFlagsDirty = false;
    _editedHeaderVariants.clear();
    _editedFooterVariants.clear();
    _headerVariants = headerVariants == null
        ? const {}
        : Map<String, PMNode>.unmodifiable(headerVariants.map(
            (key, value) => MapEntry(key, officeIdentifyTextBoxes(value))));
    _footerVariants = footerVariants == null
        ? const {}
        : Map<String, PMNode>.unmodifiable(footerVariants.map(
            (key, value) => MapEntry(key, officeIdentifyTextBoxes(value))));
    _titlePage = titlePage;
    _evenAndOddHeaders = evenAndOddHeaders;
    Map<String, PMNode> identified(Map<String, PMNode> regions) =>
        Map<String, PMNode>.unmodifiable(regions.map(
            (key, value) => MapEntry(key, officeIdentifyTextBoxes(value))));
    _sectionRegions = sectionRegions == null || sectionRegions.length < 2
        ? const []
        : List<LayoutSectionRegions>.unmodifiable([
            for (final section in sectionRegions)
              section.copyWith(
                headers: identified(section.headers),
                footers: identified(section.footers),
              ),
          ]);
    _editedSectionRegions.clear();
    _editedSectionTitlePages.clear();
    _footnoteNumbering = footnoteNumbering ??
        (sourceSnapshot == null
            ? const OfficeFootnoteNumbering()
            : OfficeDocxCodec.footnoteNumberingOf(sourceSnapshot));
    _endnoteNumbering = sourceSnapshot == null
        ? officeDefaultEndnoteNumbering
        : OfficeDocxCodec.endnoteNumberingOf(sourceSnapshot);
    _sourceSnapshot = sourceSnapshot;
    _sourceDocxBytes =
        sourceDocxBytes == null ? null : Uint8List.fromList(sourceDocxBytes);
    _sourceMap =
        sourceMap == null ? null : Map<String, dynamic>.unmodifiable(sourceMap);
    // Sem catálogo explícito, tenta o snapshot: um envelope persistido com
    // as partes opacas ainda carrega o `styles.xml`. O caminho rápido da UI
    // (que importa sem as partes) passa o catálogo por parâmetro.
    _styleCatalog = styleCatalog ??
        (sourceSnapshot == null
            ? OfficeStyleCatalog.newDocument()
            : OfficeStyleCatalog.fromSnapshot(sourceSnapshot));
    _pageSetupDirty = sourceSnapshot == null && sourceDocxBytes == null;
    _setDirty(false);
    _updateTitleBar();
    _view.dispose();
    _canvas.scrollTop = 0;
    _canvas.scrollLeft = 0;
    _lastCanvasScrollLeft = 0;
    _rebuildRulers();
    _mountView(EditorState.create(EditorStateConfig(
      doc: officeIdentifyTextBoxes(doc),
      plugins: [
        ...OfficeExtensionSet(_extensions).plugins,
        officePageSettingsPlugin(_pageSettings),
        officeTableTextStylePlugin(),
        if (_styleCatalog != null) officeStyleHistoryPlugin(_styleCatalog!),
      ],
    )));
    // A galeria de estilos é construída a partir do CATÁLOGO, e o catálogo
    // acabou de ser trocado: sem refazer a aba, abrir um DOCX deixaria na
    // tela os cartões do documento anterior. `refreshState` não bastaria —
    // ele reflete a seleção nos controles que já existem, não a fonte de
    // dados deles.
    _ribbon?.rebuildActiveTab();
    // As fontes do documento NOVO. Em segundo plano de propósito: o
    // documento aparece imediatamente com a métrica compatível e repagina
    // uma vez quando as faces chegam — esperar a rede antes de mostrar a
    // primeira página é o oposto do que o usuário quer. Quem preferir o
    // contrário chama `loadDocumentFonts()` e aguarda antes de abrir.
    if (options.fontLoader != null) unawaited(loadDocumentFonts());
  }

  @override
  Future<int> prewarmLayout(
    PMNode document, {
    required PageSetupTwips setup,
    List<PageSetupTwips> sections = const [],
    PMNode? header,
    PMNode? footer,
    Map<String, PMNode> headerVariants = const {},
    Map<String, PMNode> footerVariants = const {},
    bool titlePage = false,
    bool evenAndOddHeaders = false,
    bool honorRenderedPageBreaks = true,
    Map<String, int>? timings,
    List<LayoutSectionRegions> sectionRegions = const [],
    OfficeFootnoteNumbering footnoteNumbering = const OfficeFootnoteNumbering(),
  }) async {
    if (_disposed) return 0;
    // A new import replaces the prior table working set. Measurements remain
    // useful across documents and are independently bounded by authority.
    _layoutTableCache.clear();
    _layoutTableLineCache.clear();
    final composer = LayoutComposer(
      setup: setup,
      sections: sections,
      header: header,
      footer: footer,
      headerVariants: headerVariants,
      footerVariants: footerVariants,
      titlePage: titlePage,
      evenAndOddHeaders: evenAndOddHeaders,
      sectionRegions: sectionRegions,
      footnoteNumbering: footnoteNumbering,
      fonts: fontSet,
      measurementCache: _layoutMeasurementCache,
      tableCache: _layoutTableCache,
      tableLineCache: _layoutTableLineCache,
    );
    final measurementYields = await composer.prewarmMeasurementsAsync([
      document,
      if (header != null) header,
      if (footer != null) footer,
      ...headerVariants.values,
      ...footerVariants.values,
      for (final section in sectionRegions) ...[
        ...section.headers.values,
        ...section.footers.values,
      ],
    ]);
    final tableTimings = <String, int>{};
    final tableYields = await composer.prewarmTableLayoutsAsync(
      document,
      honorRenderedPageBreaks: honorRenderedPageBreaks,
      timings: tableTimings,
    );
    timings?['measurementCooperativeYields'] = measurementYields;
    if (timings != null) timings.addAll(tableTimings);
    return measurementYields + tableYields;
  }

  // -- montagem ---------------------------------------------------------------

  void _build(PMNode document) {
    _zoom = options.zoom;
    _extensions = officeDefaultExtensions(_schema);
    host.classes.add('dq-office-app');
    _setDirty(false);
    _saveShortcut = _handleSaveShortcut;
    host.addEventListener('keydown', _saveShortcut);
    _chromeShortcut = _handleChromeShortcut;
    host.addEventListener('keydown', _chromeShortcut);
    if (options.mode == OfficeWordMode.flow) {
      host.classes.add('dq-office-app-flow');
    }

    if (options.mode == OfficeWordMode.word) {
      if (options.showTitleBar) {
        host.append(OfficeTitleBar(this).build());
      }
      _ribbon = OfficeRibbon(this);
      host.append(_ribbon!.build());
    } else if (options.mode == OfficeWordMode.flow) {
      _ribbon = OfficeRibbon(this);
      host.append(_ribbon!.buildCompact());
    }

    _canvas = _kit.el('div', 'dq-office-canvas');
    if (options.mode == OfficeWordMode.word) {
      // A régua horizontal é uma faixa do chrome: fica imediatamente abaixo
      // da ribbon e NÃO passeia junto das páginas.
      _hRuler = OfficeHorizontalRuler(this);
      _hRulerSlot = _kit.el('div', 'dq-office-ruler-wrap');
      _hRulerSlot!.append(_hRuler!.build());
      host.append(_hRulerSlot!);

      // A vertical continua no canvas porque acompanha a página da seleção,
      // mas é ancorada no lado esquerdo do VIEWPORT, não ao lado da folha.
      _vRuler = OfficeVerticalRuler(this);
      _vRulerSlot = _kit.el('div', 'dq-office-vruler-slot');
      _vRulerSlot!.append(_vRuler!.build());
      _canvas.append(_vRulerSlot!);
      // A régua, o canvas e o overlay são irmãos: o host acompanha o gesto
      // também quando o ponteiro cruza essas superfícies. O pointerup fica
      // no documento para encerrar o arrasto mesmo fora do editor.
      host.addEventListener(
          'pointermove', (event) => _hRuler?.handlePointerMove(event));
      _canvas.addEventListener('scroll', (_) {
        _lastCanvasScrollLeft = _canvas.scrollLeft;
      });
    }
    _pagesHost = _kit.el('div', 'dq-office-pages');
    _canvas.append(_pagesHost);
    host.append(_canvas);

    _statusBar = OfficeStatusBar(this);
    host.append(_statusBar!.build());

    // A camada de popups/adornos cobre o editor inteiro e vem por último:
    // dropdowns, comboboxes, quickbars e menus ficam acima de tudo sem
    // depender de z-index espalhado por componente.
    host.append(_overlay.build());
    // Rolar o documento tira o popup do lugar a que ele se ancorou; o Word
    // fecha em vez de deixar um menu órfão flutuando. A moldura do objeto
    // NÃO é popup: ela pertence ao objeto e apenas reacompanha a geometria.
    _canvas.addEventListener('scroll', (_) {
      // `closeTransient` e não `closeAll`: quem rolou o documento pode ter
      // sido o próprio painel Localizar, indo até a ocorrência seguinte.
      _overlay.closeTransient();
      // A régua e as alças leem a geometria das superfícies. Atualizá-las
      // antes da região fazia o deslocamento da rolagem entrar duas vezes.
      _headerFooter.reposition();
      _textBox.reposition();
      _footnote.reposition();
      _restoreRegionAfterPagination();
      _objectAdorner.refresh();
      _tableAdorner.refresh();
      officeTableBorderPen(this).refresh();
      _hRuler?.positionMarkers();
      _positionVerticalRuler();
    });

    if (options.mode != OfficeWordMode.view) {
      // Duplo clique é o gesto do Word para entrar e sair do cabeçalho: na
      // região entra (ou troca de página/região), no corpo sai.
      //
      // O listener é do HOST, não do canvas: a superfície da região e a da
      // caixa de texto vivem no OVERLAY, que é irmão do canvas — um duplo
      // clique numa caixa desenhada dentro do cabeçalho nunca chegaria aqui.
      // As duas sessões filtram o alvo (só uma projeção de documento entra ou
      // sai), então o gesto continua não valendo para ribbon e réguas.
      host.addEventListener('dblclick', _handleDoubleClick);
      host.addEventListener('pointerdown', _textBox.handlePointerDown);
      host.addEventListener('pointerdown', _footnote.handlePointerDown);
    }

    if (options.mode != OfficeWordMode.view) {
      // A divisa de coluna tem prioridade sobre a seleção de texto: o
      // ponteiro sobre a borda inicia o redimensionamento, como no Word.
      // Isso é do canvas — tabela só existe no corpo.
      // No HOST, e não no canvas: uma tabela dentro do cabeçalho/rodapé em
      // edição é projetada na superfície da região, que vive no overlay —
      // irmão do canvas. Sem isto, redimensionar coluna e seleção retangular
      // simplesmente não existiam ali.
      host.addEventListener(
          'pointerdown', (event) => _tableAdorner.handlePointerDown(event));
      host.addEventListener('pointermove', _tableAdorner.handlePointerMove);
      // O arrasto de ALÇA, por sua vez, pertence ao editor inteiro: as alças
      // moram no overlay (que não borbulha para o canvas) e soltar o ponteiro
      // fora do objeto ainda tem de aplicar o redimensionamento.
      host.addEventListener('pointermove', _objectAdorner.handlePointerMove);
      host.addEventListener(
          'pointermove', (event) => _vRuler?.handlePointerMove(event));
      // O `pointerup` é do DOCUMENTO, não do host: soltar o botão fora do
      // editor (ou fora da janela, com o ponteiro voltando depois) nunca
      // chegava ao host, e a guia tracejada da coluna — ou a moldura do
      // objeto em arrasto — ficava presa na tela até o próximo gesto.
      _documentPointerUp = (event) {
        _tableAdorner.handlePointerUp(event);
        _objectAdorner.handlePointerUp(event);
        _hRuler?.handlePointerUp(event);
        _vRuler?.handlePointerUp(event);
      };
      // No host E no documento: o browser entrega o evento aos dois (o
      // segundo é no-op, cada handler zera o arrasto antes de agir), e um
      // adaptador sem bubbling até o documento ainda encerra o gesto.
      host.addEventListener('pointerup', _documentPointerUp!);
      adapter.document.addEventListener('pointerup', _documentPointerUp!);
      adapter.document.addEventListener('pointercancel', _documentPointerUp!);
      // A âncora ⊞ seleciona a tabela E abre a mini-barra dela, como no Word.
      _tableAdorner.onWholeTableSelected = (anchor) {
        final bounds = adapter.getElementBounds(anchor);
        _quickbar?.showForTable(
          x: _numOf(bounds?['left']) + _numOf(bounds?['width']) + 6,
          y: _numOf(bounds?['top']),
        );
      };
    }

    if (options.mode != OfficeWordMode.view) {
      _quickbar = OfficeSelectionQuickbar(this);
      _contextMenu = OfficeContextMenu(this);
      _contextMenuListener = installContextMenu(this, _canvas, _contextMenu!,
          accepts: _insideProjection);
      _overlay.layer.addEventListener('contextmenu', _contextMenuListener!);
      // A quickbar nasce quando o usuário TERMINA de selecionar — durante o
      // arrasto ela cobriria justamente o texto que ele está mirando.
      //
      // No HOST, com filtro de alvo: a seleção também termina dentro da
      // região de cabeçalho e da caixa de texto, que são projetadas no
      // overlay. Sem o filtro, um clique na ribbon reabriria a barra.
      host.addEventListener('mouseup', _handleSelectionFinished);
      host.addEventListener('keyup', _handleSelectionFinishedByKeyboard);
      // Digitar/apagar dispensa a barra: a formatação é sobre uma seleção,
      // e ela deixou de existir no momento em que a tecla substituiu o
      // texto.
      host.addEventListener('keydown', (_) => _quickbar?.hide());
    }

    _mountView(EditorState.create(EditorStateConfig(
      doc: officeIdentifyTextBoxes(document),
      plugins: [
        ...OfficeExtensionSet(_extensions).plugins,
        officePageSettingsPlugin(_pageSettings),
        officeTableTextStylePlugin(),
        if (_styleCatalog != null) officeStyleHistoryPlugin(_styleCatalog!),
      ],
    )));

    // A página corrente muda com clique e navegação, não só com transação.
    _canvas.addEventListener('click', (_) => _refresh());
    _canvas.addEventListener('click', (event) {
      if (event is! DomMouseEvent || (!event.ctrlKey && !event.metaKey)) return;
      DomNode? node = event.target;
      while (node != null && node != _canvas) {
        if (node is DomElement) {
          final href = node.getAttribute('data-link');
          if (href != null && followOfficeBookmark(this, href)) {
            event.preventDefault();
            return;
          }
        }
        node = node.parentNode;
      }
    });
    _canvas.addEventListener('keyup', (_) => _refresh());
    final resize = adapter;
    if (resize is DomResizeObserverAdapter) {
      for (final element in [_canvas, _pagesHost]) {
        _resizeDisposers.add((resize as DomResizeObserverAdapter)
            .observeElementResize(element, () {
          if (_disposed || !_viewReady) return;
          officeViewPreferences(this).refreshLayout();
          _ribbon?.refreshLayout();
          _headerFooter.reposition();
          _textBox.reposition();
          _footnote.reposition();
          _restoreRegionAfterPagination();
          _objectAdorner.refresh();
          _tableAdorner.refresh();
          officeTableBorderPen(this).refresh();
          _hRuler?.positionMarkers();
          _positionVerticalRuler();
          officeFindPanel(this).refreshLayout();
        }));
      }
    }
  }

  void _mountView(EditorState state) {
    _mountingView = true;
    _observedDoc = state.doc;
    _observedStyleHistory = officeStyleHistoryKey.getState(state);
    _observedPageSettings = officePageSettingsKey.getState(state);
    _renderer = PageGraphDomRenderer(
      document: adapter.document,
      editable: _rendererEditable,
      spellcheck: options.spellcheck,
      pxPerPt: 96 / 72 * _zoom,
      pageGapPx: options.mode == OfficeWordMode.flow ? 0 : 26,
      scrollTopInsetPx: 26,
    );
    _view = OfficeEditorView(
      host: _pagesHost,
      state: state,
      adapter: adapter,
      extensions: _extensions,
      composer: LayoutComposer(
        setup: _setup,
        sections: _sections,
        header: _header ?? _regionOf(options.headerText),
        footer: _footer ?? _regionOf(options.footerText),
        headerVariants: _headerVariants,
        footerVariants: _footerVariants,
        titlePage: _titlePage,
        evenAndOddHeaders: _evenAndOddHeaders,
        sectionRegions: _sectionRegions,
        footnoteNumbering: _footnoteNumbering,
        endnoteNumbering: _endnoteNumbering,
        showComments: true,
        fonts: fontSet,
        measurementCache: _layoutMeasurementCache,
        tableCache: _layoutTableCache,
        tableLineCache: _layoutTableLineCache,
      ),
      renderer: _renderer,
      virtualization: options.virtualization,
      progressive: options.progressivePagination,
      scrollContainer: _canvas,
      honorRenderedPageBreaks: _renderedPageBreakHintsValid,
      onStateChange: _handleStateChange,
      onVisiblePageChange: (_) {
        _statusBar?.update();
        officeFindPanel(this).refresh();
      },
      onPaginationProgress: _handlePaginationProgress,
    );
    _mountingView = false;
    _view.transformCopiedSlice =
        (slice) => officeCopySectionGeometry(_view.state, slice);
    _view.onProjection = () => decorateOfficeToc(this);
    decorateOfficeToc(this);
    _view.nativeSelectionEnabled = _bodyEditable;
    if (_headerFooter.isActive) {
      _view.pinDocumentPosition(_headerFooter.bodyAnchor);
    }
    documentHistory.resolveWithoutActivation = (root, redo) {
      if (root != 'body' ||
          (!_headerFooter.isActive &&
              !_textBox.isActive &&
              !_footnote.isActive)) {
        return null;
      }
      // Ler a transação inversa não a aplica. Eventos mistos (por exemplo,
      // quebra de seção + configuração) continuam ativando o corpo.
      var settingsOnly = false;
      final command = redo ? history.redoNoScroll : history.undoNoScroll;
      command(_view.state, (tr) {
        settingsOnly = tr.steps.isNotEmpty &&
            tr.steps.every((step) => step is OfficePageSettingsStep);
      });
      return settingsOnly ? _view : null;
    };
    documentHistory.afterRun = () {
      _textBox.flush(focus: false);
      _footnote.flush(focus: false);
      activeView.focus();
      _revealHistorySelection();
    };
    documentHistory.attach(_view, 'body', activate: () {
      _textBox.exit();
      _footnote.exit();
      _headerFooter.exit();
      return _view;
    });
    _viewReady = true;
    if (options.progressivePagination != null) {
      host.setAttribute(
        'data-dq-office-pagination',
        _view.pageGraph.isPartial ? 'partial' : 'complete',
      );
    }
    measureOpenDocumentPhase<void>('refresh', _refresh);
  }

  /// A cada fatia da paginação progressiva: contagem na status bar e o
  /// atributo que integrações/e2e usam para saber quando o total é final.
  void _handlePaginationProgress(int pages, bool complete) {
    if (_disposed) return;
    host.setAttribute(
      'data-dq-office-pagination',
      complete ? 'complete' : 'partial',
    );
    if (_viewReady && !_mountingView) {
      officeViewPreferences(this).refreshLayout();
    }
    _statusBar?.update();
    if (_viewReady && !_mountingView && _headerFooter.isActive) {
      _headerFooter.reposition();
      _textBox.reposition();
      _footnote.reposition();
      _restoreRegionAfterPagination();
      officeTableBorderPen(this).refresh();
      _hRuler?.positionMarkers();
      _positionVerticalRuler();
    }
  }

  void _handleStateChange(EditorState state) {
    final settings = officePageSettingsKey.getState(state);
    if (settings != null && !identical(settings, _observedPageSettings)) {
      _observedPageSettings = settings;
      _applyPageSettings(settings);
    }
    final styles = officeStyleHistoryKey.getState(state);
    if (styles != null && !identical(styles, _observedStyleHistory)) {
      final previous = _observedStyleHistory;
      _observedStyleHistory = styles;
      _styleCatalog = styles.copy();
      if (previous != null) {
        _textBox.retargetStyles(previous, styles);
        _retargetRegionStyles(previous, styles);
        if (_textBox.isActive) _textBox.boxView?.focus();
      }
      _markDirty();
      _ribbon?.rebuildActiveTab();
    }
    if (!identical(_observedDoc, state.doc)) {
      _observedDoc = state.doc;
      _renderedPageBreakHintsValid = false;
      _markDirty();
    }
    _refresh();
  }

  /// Regiões não pertencem ao doc do corpo. Re-resolver o conteúdo ATUAL
  /// (também no undo) preserva edições feitas nelas depois da mudança de estilo.
  void _retargetRegionStyles(
      OfficeStyleCatalog before, OfficeStyleCatalog after) {
    var changed = false;
    _headerFooter.retargetStoredStyles(before, after);
    final active = _headerFooter.regionView;
    if (active != null) {
      final tr = active.state.tr;
      ribbon_actions.retargetCatalogStyles(this, tr, before, after);
      if (tr.docChanged) {
        // A ação global já tem um evento no histórico do catálogo. Não
        // acrescente um segundo undo local só para a projeção da cascata.
        active.dispatch(tr..setMeta('addToHistory', false));
        changed = true;
      }
    }
    final resolved = Map<PMNode, PMNode>.identity();
    PMNode? resolve(PMNode? doc, bool header, String? variant) {
      if (doc == null) return null;
      final cached = resolved[doc];
      final tr = cached == null
          ? EditorState.create(EditorStateConfig(doc: doc)).tr
          : null;
      if (tr != null) {
        ribbon_actions.retargetCatalogStyles(this, tr, before, after);
      }
      final next = cached ?? tr!.doc;
      resolved[doc] = next;
      if (!identical(next, doc)) {
        (header ? _editedHeaderVariants : _editedFooterVariants)
            .add(variant ?? 'default');
        changed = true;
      }
      return next;
    }

    _header = resolve(_header ?? _regionOf(options.headerText), true, null);
    _footer = resolve(_footer ?? _regionOf(options.footerText), false, null);
    _headerVariants = Map.unmodifiable({
      for (final entry in _headerVariants.entries)
        entry.key: resolve(entry.value, true, entry.key)!,
    });
    _footerVariants = Map.unmodifiable({
      for (final entry in _footerVariants.entries)
        entry.key: resolve(entry.value, false, entry.key)!,
    });
    if (changed) {
      _renderedPageBreakHintsValid = false;
      _remountPreservingState();
    }
  }

  void _restoreRegionAfterPagination() {
    _headerFooter.restoreFocusAfterPagination();
    if (_headerFooter.takePaginationReveal()) _revealHistorySelection();
  }

  /// Focar um overlay não rola o canvas irmão até ele. Depois de undo/redo,
  /// mantenha a linha restaurada dentro da área visível do documento.
  void _revealHistorySelection() {
    final target = activeView;
    final position = const OfficeDomPositionMap()
        .domPositionFor(target.host, target.state.selection.from);
    DomNode? node = position?.node;
    while (node != null && node is! DomElement) {
      node = node.parentNode;
    }
    if (node is! DomElement) return;
    final bounds = adapter.getElementBounds(node, relativeTo: _canvas);
    final viewport = adapter.getElementBounds(_canvas);
    if (bounds == null || viewport == null) return;
    final top = (bounds['top'] as num?)?.toDouble() ?? 0;
    final bottom = (bounds['bottom'] as num?)?.toDouble() ?? top;
    final height = (viewport['height'] as num?)?.toDouble() ?? 0;
    if (height <= 32) return;
    final delta = top < 16
        ? top - 16
        : bottom > height - 16
            ? bottom - height + 16
            : 0.0;
    if (delta == 0) return;
    _canvas.scrollTop = (_canvas.scrollTop + delta).round().clamp(0, 1 << 30);
    _headerFooter.reposition();
    _textBox.reposition();
    _footnote.reposition();
    _restoreRegionAfterPagination();
  }

  void _handleSaveShortcut(DomEvent event) {
    if (_disposed || event is! DomKeyboardEvent || event.isComposing) return;
    if (event.key.toLowerCase() != 's' ||
        (!event.ctrlKey && !event.metaKey) ||
        event.altKey ||
        event.shiftKey) {
      return;
    }
    event.preventDefault();
    event.stopPropagation();
    unawaited(saveDocx());
  }

  /// Ctrl+F, Ctrl+H, Ctrl+K e Ctrl+D (Fonte).
  ///
  /// Estes três NÃO passam pelo keymap das extensões: lá vivem comandos que
  /// agem sobre o `EditorState` (`view/extension.dart`), e abrir um painel ou
  /// um diálogo é chrome, não transação. Ficam ao lado do Ctrl+S pelo mesmo
  /// motivo dele — e com o mesmo `preventDefault`, sem o qual o Ctrl+F do
  /// browser abriria a busca da PÁGINA por cima do documento.
  void _handleChromeShortcut(DomEvent event) {
    if (_disposed || event is! DomKeyboardEvent || event.isComposing) return;
    if (event.key == 'Escape' &&
        (ribbon_actions.stopHighlightPainter(this) | ribbon_actions.stopFormatPainter(this))) {
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    if (event.key == 'F3' && event.shiftKey && !event.ctrlKey &&
        !event.metaKey && !event.altKey && _insideProjection(event) &&
        options.mode != OfficeWordMode.view) {
      event.preventDefault();
      event.stopPropagation();
      ribbon_actions.cycleCase(this);
      return;
    }
    // Ctrl+Alt+F: Inserir Nota de Rodapé (o atalho do Word). No macOS o
    // Option transforma a tecla em "ƒ"; o keyCode continua sendo o do F.
    if ((event.ctrlKey || event.metaKey) && event.altKey && !event.shiftKey &&
        (event.key.toLowerCase() == 'f' || event.key == 'ƒ' ||
            event.keyCode == 70) &&
        _insideProjection(event) &&
        options.mode != OfficeWordMode.view) {
      if (officeInsertFootnote(this) != null) {
        event.preventDefault();
        event.stopPropagation();
        return;
      }
    }
    // Ctrl+Alt+M: Novo Comentário. No macOS o Option produz "µ".
    if ((event.ctrlKey || event.metaKey) && event.altKey && !event.shiftKey &&
        (event.key.toLowerCase() == 'm' || event.key == 'µ' ||
            event.keyCode == 77) &&
        _insideProjection(event) &&
        options.mode != OfficeWordMode.view) {
      if (officeInsertComment(this) != null) {
        event.preventDefault();
        event.stopPropagation();
        return;
      }
    }
    // Ctrl+Alt+D: Inserir Nota de Fim. No macOS o Option produz "∂".
    if ((event.ctrlKey || event.metaKey) && event.altKey && !event.shiftKey &&
        (event.key.toLowerCase() == 'd' || event.key == '∂' ||
            event.keyCode == 68) &&
        _insideProjection(event) &&
        options.mode != OfficeWordMode.view) {
      if (officeInsertEndnote(this) != null) {
        event.preventDefault();
        event.stopPropagation();
        return;
      }
    }
    if (event.key == 'F9' && !event.ctrlKey && !event.metaKey && !event.altKey &&
        !event.shiftKey && _insideProjection(event) &&
        options.mode != OfficeWordMode.view && updateOfficeFormulas(this)) {
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    if (event.key == 'F9' && !event.ctrlKey && !event.metaKey && !event.altKey &&
        !event.shiftKey && _insideProjection(event) &&
        !_headerFooter.isActive && !_textBox.isActive &&
        officeCurrentToc(this, atSelectionOnly: true) != null) {
      event.preventDefault();
      event.stopPropagation();
      openUpdateTocDialog(this);
      return;
    }
    if (event.key == 'Escape' &&
        ((_hRuler?.cancelDrag() ?? false) | (_vRuler?.cancelDrag() ?? false))) {
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    if ((event.ctrlKey || event.metaKey) && event.altKey && !event.shiftKey &&
        _insideProjection(event) && options.mode != OfficeWordMode.view) {
      final code = event.key.toLowerCase();
      if (code == 'c' || event.keyCode == 67 || code == 'v' || event.keyCode == 86) {
        event.preventDefault();
        event.stopPropagation();
        if (code == 'c' || event.keyCode == 67) {
          ribbon_actions.copyFormatting(this);
        } else {
          ribbon_actions.pasteFormatting(this);
        }
        return;
      }
    }
    if ((!event.ctrlKey && !event.metaKey) || event.altKey) return;
    final key = event.key.toLowerCase();
    if (key != 'f' && key != 'h' && key != 'k' && key != 'd') return;
    if (event.shiftKey) return;
    event.preventDefault();
    event.stopPropagation();
    if (key == 'd') {
      syncSelection();
      openFontDialog(this);
      return;
    }
    if (key == 'k') {
      openLinkDialog(this);
      return;
    }
    officeFindPanel(this).open(withReplace: key == 'h');
  }

  void _handleDoubleClick(DomEvent event) {
    if (_disposed) return;
    // A CAIXA vem antes: uma caixa desenhada sobre a faixa do cabeçalho é
    // clicada por cima dele, e é nela que o duplo clique cai no Word.
    if (_textBox.handleDoubleClick(event)) {
      event.preventDefault();
      return;
    }
    if (_footnote.handleDoubleClick(event)) {
      event.preventDefault();
      return;
    }
    if (_headerFooter.handleDoubleClick(event)) event.preventDefault();
  }

  /// `mouseup` no documento: se sobrou seleção, a quickbar aparece sobre
  /// ela; senão, some. É também onde o pincel de formatação é aplicado, e a
  /// ordem importa — o pincel age primeiro para a barra já refletir o
  /// resultado.
  void _handleSelectionFinished(DomEvent event) {
    if (_disposed) return;
    if (!_insideProjection(event)) return;
    // A view ATIVA: com o cabeçalho ou uma caixa de texto abertos, a seleção
    // que acabou de terminar é a DELES, e é sobre ela que a barra age.
    final target = activeView;
    target.syncSelectionFromDom();
    if (event is DomMouseEvent && event.button != 0) return;
    if (ribbon_actions.maybeApplyFormatPainter(this) || ribbon_actions.applyHighlightPainter(this)) {
      _quickbar?.hide();
      return;
    }
    if (target.state.selection.empty) {
      _quickbar?.hide();
      return;
    }
    // Com um OBJETO selecionado quem aparece é o adorno (moldura + alças)
    // mais a barra DO OBJETO — não a de formatação de TEXTO, que não teria
    // em que agir.
    if (target.state.selection is NodeSelection) {
      _showObjectQuickbar();
      return;
    }
    // Seleção retangular de CÉLULAS: a barra é a de tabela.
    if (target.state.selection is CellSelection) {
      final pointer = event is DomMouseEvent ? event : null;
      _quickbar?.showForTable(
        x: pointer?.clientX ?? 0,
        y: (pointer?.clientY ?? 0) + 12,
      );
      return;
    }
    final pointer = event is DomMouseEvent ? event : null;
    _quickbar?.showForSelection(
      anchorX: pointer?.clientX,
      anchorY: pointer?.clientY,
    );
  }

  /// Seleção pelo teclado (Shift+setas, Ctrl+A): só as teclas que de fato
  /// terminam uma seleção abrem a barra.
  void _handleSelectionFinishedByKeyboard(DomEvent event) {
    if (_disposed || event is! DomKeyboardEvent) return;
    if (!_insideProjection(event)) return;
    final selecting = (event.shiftKey &&
            const {
              'ArrowLeft',
              'ArrowRight',
              'ArrowUp',
              'ArrowDown',
              'Home',
              'End',
              'PageUp',
              'PageDown',
            }.contains(event.key)) ||
        ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() == 'a');
    if (!selecting) return;
    final target = activeView;
    target.syncSelectionFromDom();
    if (target.state.selection.empty ||
        target.state.selection is NodeSelection ||
        target.state.selection is CellSelection) {
      // Structural keyboard selection keeps the contextual ribbon; the
      // text mini toolbar would obscure the selected cells.
      _quickbar?.hide();
      return;
    }
    _quickbar?.showForSelection();
  }

  /// O evento nasceu na área de EDIÇÃO (o canvas das páginas, a superfície da
  /// região de cabeçalho ou a da caixa de texto)?
  ///
  /// É o filtro que permite escutar no host — necessário porque região e
  /// caixa são desenhadas no overlay, fora do canvas — sem que um clique na
  /// ribbon seja confundido com o fim de uma seleção de texto.
  bool _insideProjection(DomEvent event) {
    final target = event.target;
    if (target == null) return false;
    for (final root in [
      _canvas,
      _headerFooter.regionView?.host,
      _textBox.boxView?.host,
      _footnote.noteView?.host,
    ]) {
      if (root == null) continue;
      DomNode? current = target;
      while (current != null) {
        if (current == root) return true;
        current = current.parentNode;
      }
    }
    return false;
  }

  /// A barra do objeto nasce no canto superior direito dele, onde o Word põe
  /// o botão de Opções de Layout. Sem geometria (VM/fake DOM) ela ainda
  /// abre, no canto da camada.
  void _showObjectQuickbar() {
    final quickbar = _quickbar;
    if (quickbar == null) return;
    final target = _objectAdorner.selectedObject();
    if (target == null) {
      quickbar.hide();
      return;
    }
    final element = _objectAdorner.elementFor(target.pos);
    final bounds = element == null
        ? null
        : adapter.getElementBounds(element, relativeTo: _overlay.layer);
    final layerBounds = adapter.getElementBounds(_overlay.layer);
    // `open` trabalha em coordenadas de tela para `atPoint`; devolvemos a
    // origem da camada ao valor medido em relação a ela.
    final layerLeft = _numOf(layerBounds?['left']);
    final layerTop = _numOf(layerBounds?['top']);
    quickbar.showForObject(
      x: layerLeft + _numOf(bounds?['left']) + _numOf(bounds?['width']) + 6,
      y: layerTop + _numOf(bounds?['top']),
    );
  }

  static double _numOf(Object? value) => value is num ? value.toDouble() : 0.0;

  void _markDirty() {
    _changeRevision++;
    _setDirty(true);
  }

  void _setDirty(bool value) {
    _dirty = value;
    host.setAttribute('data-dq-office-dirty', value ? 'true' : 'false');
  }

  void _updateTitleBar() {
    final title = host.querySelector('.dq-office-doc-title');
    if (title != null) _kit.setText(title, documentBaseName);
  }

  static String _fileStem(String raw, {String fallback = 'Documento'}) {
    var name = raw.trim().replaceAll('\\', '/').split('/').last.trim();
    name = name.replaceFirst(
      RegExp(r'\.(?:docx|pdf|json)$', caseSensitive: false),
      '',
    );
    name = name.trim();
    return name.isEmpty ? fallback : name;
  }

  PMNode? _regionOf(String? text) {
    if (text == null || text.isEmpty) return null;
    return _schema.node(
        'doc',
        null,
        Fragment.from([
          _schema.node('paragraph', {'align': 'center'},
              Fragment.from([_schema.text(text)]))
        ]));
  }

  void _remountPreservingState() {
    final state = _view.state;
    final restoreFocus = adapter.hasFocus(_view.host);
    _view.dispose();
    _rebuildRulers();
    _mountView(state);
    // A superfície focada foi removida. Sem restaurar o foco, Ctrl+Z
    // funciona uma vez e o Ctrl+Y seguinte fica fora do editor.
    if (restoreFocus && _bodyEditable) _view.focus();
  }

  /// Réguas refletem geometria E zoom: mudou um dos dois, são reconstruídas
  /// nos slots.
  void _rebuildRulers() {
    final hSlot = _hRulerSlot;
    if (hSlot != null && _hRuler != null) {
      _kit.clear(hSlot);
      hSlot.append(_hRuler!.build());
    }
    final vSlot = _vRulerSlot;
    if (vSlot != null && _vRuler != null) {
      _kit.clear(vSlot);
      vSlot.append(_vRuler!.build());
    }
  }

  /// Um refresh por mudança de estado: status, realce da ribbon, aba
  /// contextual e marcadores da régua.
  void _refresh() {
    if (_disposed || !_viewReady) return;
    officeViewPreferences(this).refreshLayout();
    _statusBar?.update();
    _ribbon?.refreshState();
    _ribbon?.refreshContextual();
    _ribbon?.refreshLayout();
    _quickbar?.refreshState();
    _objectAdorner.refresh();
    _tableAdorner.refresh();
    // A superfície da região vive no overlay, que não rola com as páginas —
    // ela reacompanha a página exatamente como os adornos.
    _headerFooter.reposition();
    _textBox.reposition();
    _footnote.reposition();
    officeCommentsPaneRefresh(this);
    _restoreRegionAfterPagination();
    officeTableBorderPen(this).refresh();
    _hRuler?.positionMarkers();
    _positionVerticalRuler();
    officeFindPanel(this).refresh();
  }

  /// Coloca a única régua vertical na página que contém o cursor/seleção.
  /// `left = scrollLeft` mantém a régua no canto esquerdo visível mesmo ao
  /// rolar horizontalmente. O topo é calculado no mesmo fluxo flex das
  /// páginas (padding do canvas + alturas + gaps).
  void _positionVerticalRuler() {
    final slot = _vRulerSlot;
    if (slot == null || !_viewReady || _view.pageGraph.pages.isEmpty) return;
    final pages = _view.pageGraph.pages;
    var pageIndex = _headerFooter.isActive
        ? _headerFooter.pageIndex
        : _view.pageGraph.positionMap.pageOf(_view.state.selection.from);
    pageIndex = pageIndex.clamp(0, pages.length - 1);
    final top = _view.projectedPageTop(pageIndex);
    slot.setAttribute(
      'style',
      'top:${top.toStringAsFixed(2)}px;left:${_lastCanvasScrollLeft}px;',
    );
    slot.setAttribute('data-page', '$pageIndex');
    _vRuler?.update(pageIndex);
  }

  void dispose() {
    if (_disposed) return;
    ribbon_actions.stopHighlightPainter(this);
    ribbon_actions.stopFormatPainter(this, clear: true);
    officeTableBorderPen(this).dispose();
    _disposed = true;
    for (final cancel in _resizeDisposers) {
      cancel();
    }
    _resizeDisposers.clear();
    host.removeEventListener('keydown', _saveShortcut);
    host.removeEventListener('keydown', _chromeShortcut);
    final contextMenu = _contextMenuListener;
    if (contextMenu != null) {
      _canvas.removeEventListener('contextmenu', contextMenu);
      _overlay.layer.removeEventListener('contextmenu', contextMenu);
    }
    final pointerUp = _documentPointerUp;
    if (pointerUp != null) {
      adapter.document.removeEventListener('pointerup', pointerUp);
      adapter.document.removeEventListener('pointercancel', pointerUp);
    }
    host.classes.remove(officeColumnResizeHoverClass);
    _objectAdorner.clear();
    _tableAdorner.clear();
    _headerFooter.dispose();
    _textBox.dispose();
    _footnote.dispose();
    _ribbon?.dispose();
    _overlay.dispose();
    _view.dispose();
    _kit.clear(host);
    host.classes.remove('dq-office-app');
    host.classes.remove('dq-office-app-flow');
    host.classes.remove('dq-office-app-nav');
    host.classes.remove(officeFormattingMarksClass);
  }
}
