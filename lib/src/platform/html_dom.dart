import 'dart:async';
import 'dart:collection';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'dom.dart';

// ---------------------------------------------------------------------------
// HTML sanitisation
//
// dart:html sanitised markup assigned through `setInnerHtml` using a
// NodeValidator. package:web has no equivalent, so we replicate the
// security-relevant parts of the previous policy: strip script-capable
// elements, inline event handlers and URIs with disallowed schemes.
// ---------------------------------------------------------------------------

const Set<String> _allowedUriSchemes = {
  'about',
  'data',
  'http',
  'https',
  'mailto',
  'tel',
};

const Set<String> _forbiddenTags = {
  'SCRIPT',
  'STYLE',
  'LINK',
  'META',
  'BASE',
  'TITLE',
  'HEAD',
  'OBJECT',
  'EMBED',
  'APPLET',
  'NOSCRIPT',
};

const Set<String> _uriAttributes = {
  'href',
  'src',
  'xlink:href',
  'action',
  'formaction',
  'poster',
  'background',
  'cite',
  'data',
};

bool _allowsUri(String uri) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) {
    return false;
  }
  if (!parsed.hasScheme) {
    return true;
  }
  return _allowedUriSchemes.contains(parsed.scheme.toLowerCase());
}

void _sanitizeElementAttributes(web.Element element) {
  final names = element.getAttributeNames().toDart;
  for (final jsName in names) {
    final name = jsName.toDart;
    final lower = name.toLowerCase();
    if (lower.startsWith('on')) {
      element.removeAttribute(name);
      continue;
    }
    if (_uriAttributes.contains(lower)) {
      final value = element.getAttribute(name);
      if (value == null || !_allowsUri(value.trim())) {
        element.removeAttribute(name);
      }
    }
  }
}

void _sanitizeTree(web.Node root) {
  var child = root.firstChild;
  while (child != null) {
    final next = child.nextSibling;
    if (child.isA<web.Element>()) {
      final element = child as web.Element;
      if (_forbiddenTags.contains(element.tagName.toUpperCase())) {
        root.removeChild(child);
      } else {
        _sanitizeElementAttributes(element);
        _sanitizeTree(element);
      }
    }
    child = next;
  }
}

/// Creates the platform-specific DOM adapter
/// On web platforms, returns HtmlDomAdapter
DomAdapter createPlatformAdapter() => HtmlDomAdapter();

// Generic wrapper for any native DOM node.
// We can't have a common base class for HtmlDomElement and HtmlDomText
// since they wrap different interop types from package:web.
// This class provides the common functionality from DomNode interface.
DomNode _wrapNode(web.Node node) {
  if (node.isA<web.Element>()) {
    return HtmlDomElement(node as web.Element);
  }
  if (node.isA<web.Text>()) {
    return HtmlDomText(node as web.Text);
  }
  return _HtmlDomNode(node);
}

class _HtmlDomNode implements DomNode {
  _HtmlDomNode(this.node);

  final web.Node node;

  @override
  Object get identityKey => node;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is _HtmlDomNode && other.node == node;
  }

  @override
  int get hashCode => node.hashCode;

  @override
  String get nodeName => node.nodeName;

  @override
  int get nodeType => node.nodeType;

  @override
  String? get textContent => node.textContent;

  @override
  void append(DomNode node) {
    this.node.appendChild((node as _HtmlDomNode).node);
  }

  @override
  void insertBefore(DomNode node, DomNode? ref) {
    this.node.insertBefore(
          (node as _HtmlDomNode).node,
          ref == null ? null : (ref as _HtmlDomNode).node,
        );
  }

  @override
  void remove() {
    final parent = node.parentNode;
    if (parent != null) {
      parent.removeChild(node);
    }
  }

  @override
  List<DomNode> get childNodes {
    final children = node.childNodes;
    return [
      for (var i = 0; i < children.length; i++) _wrapNode(children.item(i)!)
    ];
  }

  @override
  DomNode? get firstChild =>
      node.firstChild == null ? null : _wrapNode(node.firstChild!);

  @override
  DomNode? get lastChild =>
      node.lastChild == null ? null : _wrapNode(node.lastChild!);

  @override
  DomNode? get nextSibling =>
      node.nextSibling == null ? null : _wrapNode(node.nextSibling!);

  @override
  DomNode? get parentNode =>
      node.parentNode == null ? null : _wrapNode(node.parentNode!);

  @override
  DomNode? get previousSibling =>
      node.previousSibling == null ? null : _wrapNode(node.previousSibling!);
}

// ---------------------------------------------------------------------------
// Raw event proxies
//
// Several call sites access `event.rawEvent` dynamically, e.g.
// `(event.rawEvent as dynamic).key`. With dart:html the raw event was a Dart
// object, so dynamic dispatch worked. package:web events are JS interop
// extension types (plain JSObject at runtime) where dynamic member access
// fails. These proxies restore the dynamic surface those call sites rely on.
// ---------------------------------------------------------------------------

class HtmlRawEventProxy {
  HtmlRawEventProxy(this.nativeEvent);

  final web.Event nativeEvent;

  bool get defaultPrevented => nativeEvent.defaultPrevented;

  void preventDefault() => nativeEvent.preventDefault();

  void stopPropagation() => nativeEvent.stopPropagation();

  String get type => nativeEvent.type;

  bool get isComposing {
    if (nativeEvent.isA<web.KeyboardEvent>()) {
      return (nativeEvent as web.KeyboardEvent).isComposing;
    }
    if (nativeEvent.isA<web.InputEvent>()) {
      return (nativeEvent as web.InputEvent).isComposing;
    }
    return false;
  }

  String? get key => nativeEvent.isA<web.KeyboardEvent>()
      ? (nativeEvent as web.KeyboardEvent).key
      : null;

  int? get keyCode => nativeEvent.isA<web.KeyboardEvent>()
      ? (nativeEvent as web.KeyboardEvent).keyCode
      : null;

  bool get altKey =>
      nativeEvent.isA<web.KeyboardEvent>() &&
      (nativeEvent as web.KeyboardEvent).altKey;

  bool get ctrlKey =>
      nativeEvent.isA<web.KeyboardEvent>() &&
      (nativeEvent as web.KeyboardEvent).ctrlKey;

  bool get metaKey =>
      nativeEvent.isA<web.KeyboardEvent>() &&
      (nativeEvent as web.KeyboardEvent).metaKey;

  bool get shiftKey =>
      nativeEvent.isA<web.KeyboardEvent>() &&
      (nativeEvent as web.KeyboardEvent).shiftKey;

  double get clientX => nativeEvent.isA<web.MouseEvent>()
      ? (nativeEvent as web.MouseEvent).clientX.toDouble()
      : 0;

  double get clientY => nativeEvent.isA<web.MouseEvent>()
      ? (nativeEvent as web.MouseEvent).clientY.toDouble()
      : 0;

  String? get inputType => nativeEvent.isA<web.InputEvent>()
      ? (nativeEvent as web.InputEvent).inputType
      : null;

  String? get data => nativeEvent.isA<web.InputEvent>()
      ? (nativeEvent as web.InputEvent).data
      : null;

  HtmlRawEventTargetProxy? get target {
    final t = nativeEvent.target;
    return t == null ? null : HtmlRawEventTargetProxy(t);
  }
}

class HtmlRawEventTargetProxy {
  HtmlRawEventTargetProxy(this.nativeTarget);

  final web.EventTarget nativeTarget;

  /// Files selected on an `<input type="file">`, wrapped as [HtmlDomFile]
  /// so downstream dynamic accesses (`file.type`) keep working.
  List<HtmlDomFile>? get files {
    if (!nativeTarget.isA<web.HTMLInputElement>()) {
      return null;
    }
    final fileList = (nativeTarget as web.HTMLInputElement).files;
    if (fileList == null) {
      return null;
    }
    return [
      for (var i = 0; i < fileList.length; i++) HtmlDomFile(fileList.item(i)!)
    ];
  }

  String? get value {
    if (nativeTarget.isA<web.HTMLInputElement>()) {
      return (nativeTarget as web.HTMLInputElement).value;
    }
    if (nativeTarget.isA<web.HTMLTextAreaElement>()) {
      return (nativeTarget as web.HTMLTextAreaElement).value;
    }
    if (nativeTarget.isA<web.HTMLSelectElement>()) {
      return (nativeTarget as web.HTMLSelectElement).value;
    }
    return null;
  }

  set value(String? val) {
    if (nativeTarget.isA<web.HTMLInputElement>()) {
      (nativeTarget as web.HTMLInputElement).value = val ?? '';
    } else if (nativeTarget.isA<web.HTMLTextAreaElement>()) {
      (nativeTarget as web.HTMLTextAreaElement).value = val ?? '';
    } else if (nativeTarget.isA<web.HTMLSelectElement>()) {
      (nativeTarget as web.HTMLSelectElement).value = val ?? '';
    }
  }
}

class HtmlDomEvent implements DomEvent {
  final web.Event nativeEvent;

  HtmlDomEvent(this.nativeEvent);

  @override
  dynamic get rawEvent => HtmlRawEventProxy(nativeEvent);

  @override
  bool get defaultPrevented => nativeEvent.defaultPrevented;

  @override
  void preventDefault() {
    nativeEvent.preventDefault();
  }

  @override
  void stopPropagation() {
    nativeEvent.stopPropagation();
  }

  @override
  DomNode? get target {
    final t = nativeEvent.target;
    if (t == null) return null;
    // EventTarget is the base, Node is more specific - need to check
    if (t.isA<web.Node>()) {
      return _wrapNode(t as web.Node);
    }
    return null;
  }
}

class HtmlDomInputEvent extends HtmlDomEvent implements DomInputEvent {
  HtmlDomInputEvent(super.nativeEvent);

  @override
  bool get isComposing =>
      nativeEvent.isA<web.InputEvent>() &&
      (nativeEvent as web.InputEvent).isComposing;

  @override
  String? get inputType {
    if (!nativeEvent.isA<web.InputEvent>()) {
      return null;
    }
    return (nativeEvent as web.InputEvent).inputType;
  }

  @override
  String? get data {
    if (!nativeEvent.isA<web.InputEvent>()) {
      return null;
    }
    return (nativeEvent as web.InputEvent).data;
  }

  @override
  DomDataTransfer? get dataTransfer {
    if (!nativeEvent.isA<web.InputEvent>()) {
      return null;
    }
    final transfer = (nativeEvent as web.InputEvent).dataTransfer;
    return transfer == null ? null : HtmlDomDataTransfer(transfer);
  }

  @override
  List<DomNativeRange> getTargetRanges() {
    if (!nativeEvent.isA<web.InputEvent>()) {
      return const [];
    }
    final inputEvent = nativeEvent as web.InputEvent;
    if (!(inputEvent as JSObject).hasProperty('getTargetRanges'.toJS).toDart) {
      return const [];
    }
    final ranges = inputEvent.getTargetRanges().toDart;
    return [
      for (final range in ranges)
        DomNativeRange(
          startContainer: _wrapNode(range.startContainer),
          startOffset: range.startOffset,
          endContainer: _wrapNode(range.endContainer),
          endOffset: range.endOffset,
        ),
    ];
  }
}

class HtmlDomMutationObserver implements DomMutationObserver {
  HtmlDomMutationObserver(this._native);

  final web.MutationObserver _native;

  @override
  void observe(
    DomNode target, {
    bool? subtree,
    bool? childList,
    bool? characterData,
    bool? attributes,
    bool? characterDataOldValue,
  }) {
    final options = web.MutationObserverInit();
    if (subtree != null) {
      options.subtree = subtree;
    }
    if (childList != null) {
      options.childList = childList;
    }
    if (characterData != null) {
      options.characterData = characterData;
    }
    if (attributes != null) {
      options.attributes = attributes;
    }
    if (characterDataOldValue != null) {
      options.characterDataOldValue = characterDataOldValue;
    }
    _native.observe((target as _HtmlDomNode).node, options);
  }

  @override
  void disconnect() => _native.disconnect();

  @override
  List<DomMutationRecord> takeRecords() {
    return [
      for (final record in _native.takeRecords().toDart)
        HtmlDomMutationRecord(record)
    ];
  }
}

class HtmlDomMutationRecord implements DomMutationRecord {
  HtmlDomMutationRecord(this._native);

  final web.MutationRecord _native;

  // Nodes are wrapped with their PROPER wrapper types (element/text): the
  // reconciliation layer runs `is DomText` checks and `as DomText` casts on
  // record targets, and a bare _HtmlDomNode wrapper made every one of them
  // fail in the real browser (the fake DOM hands back the original objects,
  // which is why the VM suite never saw it).
  @override
  DomNode get target => _wrapNode(_native.target);

  @override
  String get type => _native.type;

  @override
  List<DomNode> get addedNodes {
    final nodes = _native.addedNodes;
    return [for (var i = 0; i < nodes.length; i++) _wrapNode(nodes.item(i)!)];
  }

  @override
  List<DomNode> get removedNodes {
    final nodes = _native.removedNodes;
    return [for (var i = 0; i < nodes.length; i++) _wrapNode(nodes.item(i)!)];
  }

  @override
  DomNode? get previousSibling => _native.previousSibling == null
      ? null
      : _wrapNode(_native.previousSibling!);

  @override
  DomNode? get nextSibling =>
      _native.nextSibling == null ? null : _wrapNode(_native.nextSibling!);
}

class HtmlDomClipboardEvent extends HtmlDomEvent implements DomClipboardEvent {
  HtmlDomClipboardEvent(super.nativeEvent);

  @override
  DomDataTransfer? get clipboardData {
    if (!nativeEvent.isA<web.ClipboardEvent>()) {
      return null;
    }
    final data = (nativeEvent as web.ClipboardEvent).clipboardData;
    return data == null ? null : HtmlDomDataTransfer(data);
  }
}

class HtmlDomMouseEvent extends HtmlDomEvent implements DomMouseEvent {
  HtmlDomMouseEvent(super.nativeEvent);

  @override
  int get button => _mouseEvent.button;

  web.MouseEvent get _mouseEvent => nativeEvent as web.MouseEvent;

  /// Coordenadas do ponteiro como NÚMERO, não como `int`.
  ///
  /// `package:web` declara `MouseEvent.clientX/Y` como `int`, mas o browser
  /// devolve fracionário em três situações comuns: `PointerEvent` (que é o
  /// que um monitor de toque/caneta produz), zoom do browser diferente de
  /// 100% e telas com device pixel ratio fracionário. Ler esse valor pelo
  /// getter tipado explode com TypeError no dart2js e derruba o handler
  /// inteiro — o sintoma é "arrastar não faz nada" só em algumas máquinas.
  /// Lemos a propriedade crua e convertemos para double.
  num _coordinate(String property) {
    final value = (nativeEvent as JSObject).getProperty<JSAny?>(property.toJS);
    if (value.isA<JSNumber>()) return (value as JSNumber).toDartDouble;
    return 0;
  }

  @override
  num get clientX => _coordinate('clientX');

  @override
  num get clientY => _coordinate('clientY');

  @override
  DomDataTransfer? get dataTransfer {
    // A drop is a DragEvent, which extends MouseEvent; anything else has no
    // payload.
    final event = nativeEvent;
    if (!event.isA<web.DragEvent>()) return null;
    final transfer = (event as web.DragEvent).dataTransfer;
    return transfer == null ? null : HtmlDomDataTransfer(transfer);
  }

  @override
  int get detail => _mouseEvent.detail;

  @override
  bool get altKey => _mouseEvent.altKey;

  @override
  bool get ctrlKey => _mouseEvent.ctrlKey;

  @override
  bool get metaKey => _mouseEvent.metaKey;

  @override
  bool get shiftKey => _mouseEvent.shiftKey;
}

class HtmlDomKeyboardEvent extends HtmlDomEvent implements DomKeyboardEvent {
  @override
  bool get isComposing =>
      nativeEvent.isA<web.KeyboardEvent>() &&
      (nativeEvent as web.KeyboardEvent).isComposing;

  HtmlDomKeyboardEvent(super.nativeEvent);

  web.KeyboardEvent get _keyboardEvent => nativeEvent as web.KeyboardEvent;

  @override
  String get key => _keyboardEvent.key;

  @override
  int? get keyCode => _keyboardEvent.keyCode;

  @override
  bool get altKey => _keyboardEvent.altKey;

  @override
  bool get ctrlKey => _keyboardEvent.ctrlKey;

  @override
  bool get metaKey => _keyboardEvent.metaKey;

  @override
  bool get shiftKey => _keyboardEvent.shiftKey;
}

class HtmlDomDataTransfer implements DomDataTransfer {
  final web.DataTransfer _native;

  HtmlDomDataTransfer(this._native);

  @override
  List<DomFile> get files {
    final fileList = _native.files;
    return [
      for (var i = 0; i < fileList.length; i++) HtmlDomFile(fileList.item(i)!)
    ];
  }

  @override
  List<String> get types =>
      [for (final type in _native.types.toDart) type.toDart];

  @override
  String? getData(String format) {
    return _native.getData(format);
  }

  @override
  void setData(String format, String data) {
    _native.setData(format, data);
  }
}

class HtmlDomFile implements DomFile {
  final web.File _native;

  HtmlDomFile(this._native);

  @override
  String get name => _native.name;

  @override
  int get size => _native.size;

  @override
  String get type => _native.type;
}

class HtmlDomAdapter
    implements
        DomAdapter,
        DomCooperativeDownloadAdapter,
        DomDirectionalSelectionAdapter,
        DomFontFaceAdapter,
        DomResizeObserverAdapter,
        DomPreferenceStoreAdapter {
  @override
  String? readPreference(String key) => web.window.localStorage.getItem(key);

  @override
  void writePreference(String key, String value) =>
      web.window.localStorage.setItem(key, value);

  @override
  void Function() observeElementResize(
      DomElement element, void Function() callback) {
    if (element is! HtmlDomElement) return () {};
    final observer = web.ResizeObserver(
        ((JSArray<web.ResizeObserverEntry> entries,
            web.ResizeObserver observer) {
      callback();
    }).toJS);
    observer.observe(element._element);
    return () => observer.disconnect();
  }

  @override
  late final DomDocument document;

  HtmlDomAdapter() {
    document = HtmlDomDocument();
  }

  /// Faces já entregues ao browser, para não registrar a mesma duas vezes
  /// (cada registro copia os bytes para o heap do JS).
  final Set<String> _registeredFonts = <String>{};

  /// Registra a face pela CSS Font Loading API.
  ///
  /// É o passo que faz a PROJEÇÃO desenhar com a mesma fonte que o
  /// compositor mediu e que o PDF embute. Sem ele, fornecer uma face
  /// pioraria a tela: a medida passaria a ser da fonte nova e o desenho
  /// continuaria na antiga.
  ///
  /// Os bytes vão como `ArrayBuffer` (não como `data:` URL): o browser não
  /// precisa decodificar base64, e a fonte fica disponível sem uma
  /// requisição extra. `document.fonts.add` antes do `load()` é o que torna
  /// a face visível para o CSS enquanto ela termina de carregar.
  @override
  Future<bool> registerFontFace(
    String family,
    Uint8List bytes, {
    bool bold = false,
    bool italic = false,
  }) async {
    final key = '${family.toLowerCase()}|$bold|$italic';
    if (!_registeredFonts.add(key)) return true;
    try {
      final buffer = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      final face = web.FontFace(
        family,
        buffer.toJS,
        web.FontFaceDescriptors(
          weight: bold ? '700' : '400',
          style: italic ? 'italic' : 'normal',
          display: 'swap',
        ),
      );
      web.document.fonts.add(face);
      await face.load().toDart;
      return true;
    } catch (_) {
      // Fonte inválida ou API indisponível: a projeção segue com a fonte do
      // sistema. A medição e o PDF não dependem disto.
      _registeredFonts.remove(key);
      return false;
    }
  }

  @override
  DomMutationObserver createMutationObserver(
      void Function(
              List<DomMutationRecord> mutations, DomMutationObserver observer)
          callback) {
    late HtmlDomMutationObserver observer;
    final nativeObserver = web.MutationObserver(
      (JSArray<web.MutationRecord> mutations, web.MutationObserver _) {
        callback(
          [for (final m in mutations.toDart) HtmlDomMutationRecord(m)],
          observer,
        );
      }.toJS,
    );
    observer = HtmlDomMutationObserver(nativeObserver);
    return observer;
  }

  @override
  String? get userAgent => web.window.navigator.userAgent;

  @override
  String? get platform => web.window.navigator.platform;

  @override
  void focus(DomElement element) {
    final native = (element as _HtmlDomNode).node;
    if (native.isA<web.HTMLElement>()) {
      (native as web.HTMLElement).focus();
    } else if (native.isA<web.Element>()) {
      (native as JSObject).callMethod('focus'.toJS);
    }
  }

  @override
  void blur(DomElement element) {
    final native = (element as _HtmlDomNode).node;
    if (!identical(web.document.activeElement, native)) return;
    if (native.isA<web.HTMLElement>()) {
      (native as web.HTMLElement).blur();
    }
  }

  @override
  bool get supportsNativeSelection => true;

  @override
  bool hasFocus(DomElement root) {
    final rootNode = (root as _HtmlDomNode).node;
    final active = web.document.activeElement;
    if (active == null || !rootNode.isA<web.Node>()) return false;
    return identical(active, rootNode) || rootNode.contains(active);
  }

  @override
  void clearNativeSelection() {
    web.window.getSelection()?.removeAllRanges();
  }

  @override
  DomSelectionRange? getSelectionRange(DomElement root) {
    final rootNode = (root as _HtmlDomNode).node;
    if (!rootNode.isA<web.Element>()) {
      return null;
    }
    final selection = web.window.getSelection();
    final rangeCount = selection?.rangeCount ?? 0;
    if (rangeCount <= 0) {
      return null;
    }
    final range = selection!.getRangeAt(0);
    final startContainer = range.startContainer;
    final endContainer = range.endContainer;
    if (!_containsOrIs(rootNode, startContainer) ||
        !_containsOrIs(rootNode, endContainer)) {
      return null;
    }

    final start = _textOffset(rootNode, startContainer, range.startOffset);
    final end = range.collapsed
        ? start
        : _textOffset(rootNode, endContainer, range.endOffset);
    final normalizedStart = start < end ? start : end;
    final normalizedEnd = start < end ? end : start;
    return DomSelectionRange(normalizedStart, normalizedEnd - normalizedStart);
  }

  @override
  DomNativeRange? getNativeSelectionRange() {
    final selection = web.window.getSelection();
    if (selection == null || selection.rangeCount <= 0) {
      return null;
    }
    final range = selection.getRangeAt(0);
    return DomNativeRange(
      startContainer: _wrapNode(range.startContainer),
      startOffset: range.startOffset,
      endContainer: _wrapNode(range.endContainer),
      endOffset: range.endOffset,
      isBackward: !range.collapsed &&
          selection.anchorNode == range.endContainer &&
          selection.anchorOffset == range.endOffset,
    );
  }

  @override
  void downloadBytes(String filename, String mimeType, List<int> bytes) {
    // PDF/DOCX exporters already return a Uint8List. Re-copying a large
    // document here doubles the peak hand-off allocation and can trigger a
    // major browser GC immediately before the download starts.
    final typedBytes = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final blob =
        web.Blob([typedBytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
    _downloadBlob(filename, blob);
  }

  @override
  Future<void> downloadBytesCooperatively(
      String filename, String mimeType, List<int> bytes,
      {Map<String, int>? timings}) async {
    final typedBytes = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    const chunkBytes = 16 * 1024;
    final options = web.BlobPropertyBag(type: mimeType);
    web.Blob? blob;
    var chunks = 0;
    var maxChunkUs = 0;
    var maxChunkIndex = 0;
    if (typedBytes.isEmpty) {
      final chunkWatch = Stopwatch()..start();
      blob = web.Blob([typedBytes.toJS].toJS, options);
      chunkWatch.stop();
      maxChunkUs = chunkWatch.elapsedMicroseconds;
      chunks = 1;
    } else {
      for (var offset = 0; offset < typedBytes.length; offset += chunkBytes) {
        final end = (offset + chunkBytes).clamp(0, typedBytes.length);
        final view = Uint8List.sublistView(typedBytes, offset, end);
        final previous = blob;
        final chunkWatch = Stopwatch()..start();
        blob = previous == null
            ? web.Blob([view.toJS].toJS, options)
            : web.Blob(<web.BlobPart>[previous, view.toJS].toJS, options);
        chunkWatch.stop();
        chunks++;
        if (chunkWatch.elapsedMicroseconds > maxChunkUs) {
          maxChunkUs = chunkWatch.elapsedMicroseconds;
          maxChunkIndex = chunks - 1;
        }
        if (end < typedBytes.length) {
          // Each turn adds only the next chunk. A Blob used as a BlobPart is
          // concatenated by immutable backing-store reference, so earlier
          // bytes are not recopied at every step.
          await Future<void>.delayed(Duration.zero);
        }
      }
    }
    timings?['downloadChunks'] = chunks;
    timings?['downloadChunkMaxUs'] = maxChunkUs;
    timings?['downloadChunkMaxIndex'] = maxChunkIndex;
    // Keep the final chunk and URL/anchor creation in distinct tasks.
    await Future<void>.delayed(Duration.zero);
    final linkWatch = Stopwatch()..start();
    _downloadBlob(filename, blob!);
    linkWatch.stop();
    timings?['downloadLinkUs'] = linkWatch.elapsedMicroseconds;
  }

  void _downloadBlob(String filename, web.Blob blob) {
    final url = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = url
      ..download = filename;
    anchor.click();
    // Revoking synchronously can both race the browser's download consumer
    // and charge native Blob cleanup to the user's click task. Keep the URL
    // alive through the hand-off turn, then release it promptly.
    Timer.run(() => web.URL.revokeObjectURL(url));
  }

  @override
  void pickFile(
      String accept, void Function(String name, Uint8List bytes) onFile) {
    final input = web.document.createElement('input') as web.HTMLInputElement
      ..type = 'file'
      ..accept = accept
      ..setAttribute('hidden', '');
    // Mantenha o controle no documento até o seletor responder. Um input
    // desconectado perde sua identidade em integrações nativas de arquivo.
    web.document.body!.append(input);
    input.addEventListener('cancel', ((web.Event _) => input.remove()).toJS);
    input.addEventListener(
        'change',
        ((web.Event _) {
          final file = input.files?.item(0);
          input.remove();
          if (file == null) return;
          file.arrayBuffer().toDart.then((buffer) {
            onFile(file.name, buffer.toDart.asUint8List());
          });
        }).toJS);
    input.click();
  }

  @override
  DomNativeRange? caretRangeFromPoint(num x, num y) {
    // Parity uploader.ts:20-29 — `caretRangeFromPoint` where it exists
    // (Chromium/WebKit), `caretPositionFromPoint` otherwise (Firefox).
    final document = web.document as JSObject;
    if (document.has('caretRangeFromPoint')) {
      final range = document.callMethod<web.Range?>(
          'caretRangeFromPoint'.toJS, x.toJS, y.toJS);
      if (range == null) return null;
      return DomNativeRange(
        startContainer: _wrapNode(range.startContainer),
        startOffset: range.startOffset,
        endContainer: _wrapNode(range.endContainer),
        endOffset: range.endOffset,
      );
    }
    if (document.has('caretPositionFromPoint')) {
      final position = document.callMethod<JSObject?>(
          'caretPositionFromPoint'.toJS, x.toJS, y.toJS);
      if (position == null) return null;
      final offsetNode = position.getProperty<web.Node?>('offsetNode'.toJS);
      final offset = position.getProperty<JSNumber?>('offset'.toJS);
      if (offsetNode == null || offset == null) return null;
      final node = _wrapNode(offsetNode);
      return DomNativeRange(
        startContainer: node,
        startOffset: offset.toDartInt,
        endContainer: node,
        endOffset: offset.toDartInt,
      );
    }
    return null;
  }

  @override
  void setSelectionRange(DomElement root, int index, int length) {
    final rootNode = (root as _HtmlDomNode).node;
    if (!rootNode.isA<web.Element>()) {
      return;
    }
    final selection = web.window.getSelection();
    if (selection == null) {
      return;
    }

    final start = _findTextPosition(rootNode, index);
    final end = _findTextPosition(rootNode, index + length);
    final nativeRange = web.document.createRange();
    nativeRange.setStart(start.node, start.offset);
    nativeRange.setEnd(end.node, end.offset);
    selection
      ..removeAllRanges()
      ..addRange(nativeRange);
  }

  @override
  void setDirectionalSelection(DomNode anchorNode, int anchorOffset,
      DomNode focusNode, int focusOffset) {
    web.window.getSelection()?.setBaseAndExtent(
        (anchorNode as _HtmlDomNode).node,
        anchorOffset,
        (focusNode as _HtmlDomNode).node,
        focusOffset);
  }

  @override
  void setSelectionByNodes(
      DomNode startNode, int startOffset, DomNode endNode, int endOffset) {
    final selection = web.window.getSelection();
    if (selection == null) {
      return;
    }
    final nativeStart = (startNode as _HtmlDomNode).node;
    final nativeEnd = (endNode as _HtmlDomNode).node;
    final nativeRange = web.document.createRange();
    nativeRange.setStart(nativeStart, startOffset);
    nativeRange.setEnd(nativeEnd, endOffset);
    selection
      ..removeAllRanges()
      ..addRange(nativeRange);
  }

  @override
  Map<String, dynamic>? getBounds(DomElement root, int index, int length) {
    final rootNode = (root as _HtmlDomNode).node;
    if (!rootNode.isA<web.Element>()) {
      return null;
    }

    final start = _findTextPosition(rootNode, index);
    final end = _findTextPosition(rootNode, index + length);
    final nativeRange = web.document.createRange();
    nativeRange.setStart(start.node, start.offset);
    nativeRange.setEnd(end.node, end.offset);

    web.DOMRect? rect;
    if (length > 0) {
      rect = nativeRange.getBoundingClientRect();
    } else {
      final clientRects = nativeRange.getClientRects();
      if (clientRects.length > 0) {
        rect = clientRects.item(0);
      }
      rect ??= nativeRange.getBoundingClientRect();
    }

    if (rect.width == 0 && rect.height == 0) {
      return null;
    }

    return {
      'left': rect.left,
      'right': rect.right,
      'top': rect.top,
      'bottom': rect.bottom,
      'width': rect.width,
      'height': rect.height,
    };
  }

  @override
  Map<String, dynamic>? getRangeBounds(
    DomNode startNode,
    int startOffset,
    DomNode endNode,
    int endOffset,
  ) {
    final nativeStart = (startNode as _HtmlDomNode).node;
    final nativeEnd = (endNode as _HtmlDomNode).node;
    final range = web.document.createRange();
    final collapsed = nativeStart == nativeEnd && startOffset == endOffset;

    if (!collapsed) {
      range.setStart(nativeStart, startOffset);
      range.setEnd(nativeEnd, endOffset);
      final rect = range.getBoundingClientRect();
      return {
        'left': rect.left,
        'right': rect.right,
        'top': rect.top,
        'bottom': rect.bottom,
        'width': rect.width,
        'height': rect.height,
      };
    }

    // A quarter-turn transform makes the caret horizontal. Deriving it
    // from a glyph's left/right edge would invent a vertical caret and move
    // the end-of-run position to another visual column.
    range.setStart(nativeStart, startOffset);
    range.setEnd(nativeEnd, endOffset);
    final caret = range.getBoundingClientRect();
    if (caret.width > 1 && caret.height <= 1) {
      return {
        'left': caret.left,
        'right': caret.right,
        'top': caret.top,
        'bottom': caret.bottom,
        'width': caret.width,
        'height': caret.height,
      };
    }

    var side = 'left';
    web.DOMRect rect;
    if (nativeStart.isA<web.Text>()) {
      final text = nativeStart as web.Text;
      if (text.data.isEmpty) return null;
      if (startOffset < text.data.length) {
        range.setStart(text, startOffset);
        range.setEnd(text, startOffset + 1);
      } else {
        range.setStart(text, startOffset - 1);
        range.setEnd(text, startOffset);
        side = 'right';
      }
      rect = range.getBoundingClientRect();
    } else if (nativeStart.isA<web.Element>()) {
      rect = (nativeStart as web.Element).getBoundingClientRect();
      if (startOffset > 0) side = 'right';
    } else {
      return null;
    }
    final x = side == 'right' ? rect.right : rect.left;
    return {
      'left': x,
      'right': x,
      'top': rect.top,
      'bottom': rect.bottom,
      'width': 0.0,
      'height': rect.height,
    };
  }

  @override
  Map<String, dynamic>? getElementBounds(DomElement element,
      {DomElement? relativeTo}) {
    if (element is! _HtmlDomNode) return null;
    final elementNode = (element as _HtmlDomNode).node;
    if (!elementNode.isA<web.Element>()) return null;
    final rect = (elementNode as web.Element).getBoundingClientRect();
    web.DOMRect? relativeRect;
    if (relativeTo is _HtmlDomNode) {
      final relativeNode = (relativeTo as _HtmlDomNode).node;
      if (relativeNode.isA<web.Element>()) {
        relativeRect = (relativeNode as web.Element).getBoundingClientRect();
      }
    }
    final left = rect.left - (relativeRect?.left ?? 0);
    final top = rect.top - (relativeRect?.top ?? 0);
    return {
      'left': left,
      'right': left + rect.width,
      'top': top,
      'bottom': top + rect.height,
      'width': rect.width,
      'height': rect.height,
    };
  }

  @override
  DomElement? getParentElement(DomElement element) {
    final native = (element as _HtmlDomNode).node;
    final parent = native.parentElement;
    if (parent != null) return HtmlDomElement(parent);
    final root = native.getRootNode();
    if (root.isA<web.ShadowRoot>()) {
      return HtmlDomElement((root as web.ShadowRoot).host);
    }
    return null;
  }

  @override
  Map<String, double> getViewportBounds(DomDocument document) {
    final viewport = web.window.visualViewport;
    return {
      'width': viewport?.width ??
          web.document.documentElement!.clientWidth.toDouble(),
      'height': viewport?.height ??
          web.document.documentElement!.clientHeight.toDouble(),
    };
  }

  @override
  String getComputedStyleProperty(DomElement element, String property) {
    final native = (element as _HtmlDomNode).node;
    if (!native.isA<web.Element>()) return '';
    return web.window
        .getComputedStyle(native as web.Element)
        .getPropertyValue(property);
  }

  @override
  Future<String?> readFileAsDataUrl(dynamic file) {
    web.File? nativeFile;
    if (file is HtmlDomFile) {
      nativeFile = file._native;
    } else if (file is JSObject && file.isA<web.File>()) {
      nativeFile = file as web.File;
    }
    if (nativeFile == null) {
      return Future.value(null);
    }

    final completer = Completer<String?>();
    final reader = web.FileReader();
    reader.onload = (web.Event _) {
      if (!completer.isCompleted) {
        final result = reader.result;
        completer.complete(result?.dartify()?.toString());
      }
    }.toJS;
    reader.onerror = (web.Event _) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    }.toJS;
    reader.readAsDataURL(nativeFile);
    return completer.future;
  }
}

bool _containsOrIs(web.Node root, web.Node node) {
  if (root == node) {
    return true;
  }
  if (root.isA<web.Element>()) {
    return root.contains(node);
  }
  return false;
}

int _textOffset(web.Node root, web.Node target, int targetOffset) {
  var offset = 0;
  var found = false;

  void visit(web.Node node) {
    if (found) {
      return;
    }
    if (node == target) {
      if (node.isA<web.Text>()) {
        offset += targetOffset.clamp(0, (node as web.Text).data.length);
      } else {
        final children = node.childNodes;
        final limit = targetOffset.clamp(0, children.length);
        for (var i = 0; i < limit; i++) {
          offset += _quillNodeLength(children.item(i)!);
        }
      }
      found = true;
      return;
    }
    if (node.isA<web.Text>()) {
      offset += (node as web.Text).data.length;
      return;
    }
    final children = node.childNodes;
    for (var i = 0; i < children.length; i++) {
      final child = children.item(i)!;
      visit(child);
      if (found) {
        return;
      }
      if (_isQuillLine(child)) {
        offset += 1;
      }
    }
  }

  visit(root);
  return offset;
}

bool _isQuillLine(web.Node node) {
  if (!node.isA<web.Element>()) {
    return false;
  }
  final element = node as web.Element;
  final tag = element.tagName.toUpperCase();
  return tag == 'P' ||
      tag == 'LI' ||
      tag == 'BLOCKQUOTE' ||
      tag == 'PRE' ||
      RegExp(r'^H[1-6]$').hasMatch(tag) ||
      element.classList.contains('ql-code-block');
}

int _quillNodeLength(web.Node node) {
  if (node.isA<web.Text>()) {
    return (node as web.Text).data.length;
  }

  var length = 0;
  final children = node.childNodes;
  for (var i = 0; i < children.length; i++) {
    length += _quillNodeLength(children.item(i)!);
  }
  return length + (_isQuillLine(node) ? 1 : 0);
}

({web.Node node, int offset}) _findTextPosition(web.Node root, int index) {
  final target = index < 0 ? 0 : index;
  var remaining = target;
  web.Text? lastText;

  ({web.Node node, int offset})? visit(web.Node node) {
    if (node.isA<web.Text>()) {
      final textNode = node as web.Text;
      lastText = textNode;
      final length = textNode.data.length;
      if (remaining <= length) {
        return (node: node, offset: remaining);
      }
      remaining -= length;
      return null;
    }
    final children = node.childNodes;
    for (var i = 0; i < children.length; i++) {
      final found = visit(children.item(i)!);
      if (found != null) {
        return found;
      }
    }
    return null;
  }

  final found = visit(root);
  if (found != null) {
    return found;
  }
  final text = lastText;
  if (text != null) {
    return (node: text, offset: text.data.length);
  }
  return (node: root, offset: root.childNodes.length);
}

class HtmlDomDocument implements DomDocument {
  /// Registrations keyed by `(type, listener)` and **shared across wrapper
  /// instances**.
  ///
  /// `element.ownerDocument` mints a NEW wrapper on every call, so an
  /// instance-level map made `removeEventListener` a silent no-op: the
  /// caller that added the listener and the caller that removed it held
  /// different wrappers. Document-level listeners therefore accumulated
  /// forever — the table resize armed a fresh `mousemove`/`mouseup` pair on
  /// every drag and never released them, so any later click replayed every
  /// past drag (the "table resizes forever" bug).
  static final Map<(String, DomEventListener), JSFunction> _documentListeners =
      {};

  /// The native document these listeners attach to.
  web.Document get nativeDocument => web.document;

  @override
  Object get identityKey => nativeDocument;

  @override
  void addEventListener(String type, DomEventListener listener) {
    final key = (type, listener);
    // DOM semantics: re-adding the same listener for the same type is a
    // no-op. Without this guard a second add would orphan the first native
    // registration (it could no longer be removed).
    if (_documentListeners.containsKey(key)) return;
    // O mesmo mapeamento por TIPO usado nos elementos. Sem ele, um listener
    // de `keydown` no documento recebia um `DomEvent` genérico e todo código
    // que testa `event is DomKeyboardEvent` (atalhos globais, Esc que fecha
    // popups) desistia em silêncio — funcionava nos testes de VM, onde o
    // fake DOM entrega o evento tipado, e não funcionava no browser.
    final wrapped = (web.Event event) {
      if (const ['keydown', 'keyup', 'keypress'].contains(type)) {
        listener(HtmlDomKeyboardEvent(event));
      } else if (type == 'beforeinput') {
        listener(HtmlDomInputEvent(event));
      } else if (const ['copy', 'cut', 'paste'].contains(type)) {
        listener(HtmlDomClipboardEvent(event));
      } else if (event.isA<web.MouseEvent>()) {
        listener(HtmlDomMouseEvent(event));
      } else {
        listener(HtmlDomEvent(event));
      }
    }.toJS;
    _documentListeners[key] = wrapped;
    nativeDocument.addEventListener(type, wrapped);
  }

  @override
  void removeEventListener(String type, DomEventListener listener) {
    final wrapped = _documentListeners.remove((type, listener));
    if (wrapped != null) {
      nativeDocument.removeEventListener(type, wrapped);
    }
  }

  @override
  DomElement createElement(String tag) {
    return HtmlDomElement(web.document.createElement(tag));
  }

  @override
  DomText createTextNode(String value) => HtmlDomText(web.Text(value));

  @override
  List<DomElement> querySelectorAll(String selectors) {
    final nodes = web.document.querySelectorAll(selectors);
    return [
      for (var i = 0; i < nodes.length; i++)
        HtmlDomElement(nodes.item(i)! as web.Element)
    ];
  }

  @override
  DomElement? querySelector(String selectors) {
    final element = web.document.querySelector(selectors);
    return element == null ? null : HtmlDomElement(element);
  }

  @override
  DomElement get body => HtmlDomElement(web.document.body!);

  @override
  DomElement get documentElement =>
      HtmlDomElement(web.document.documentElement!);

  @override
  DomParser get parser => HtmlDomParser();
}

class HtmlDomParser implements DomParser {
  final web.DOMParser _native = web.DOMParser();

  @override
  DomDocument parseFromString(String string, String type) {
    final doc = _native.parseFromString(string.toJS, type);
    // We need a way to represent a document without wrapping the global one.
    // For now, let's create a new HtmlDomDocument that can wrap this specific doc.
    // This part of the abstraction might need refinement.
    return _HtmlDomDocumentWrapper(doc);
  }
}

// A wrapper for a parsed document, to distinguish from the main `web.document`.
class _HtmlDomDocumentWrapper extends HtmlDomDocument {
  final web.Document _doc;

  _HtmlDomDocumentWrapper(this._doc);

  /// Listeners belong to THIS document, not the global one (a parsed
  /// clipboard document must not receive the editor's handlers).
  @override
  web.Document get nativeDocument => _doc;

  /// Wrappers are minted per `ownerDocument` call; equality by native
  /// document keeps `==` meaningful for callers that compare documents.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _HtmlDomDocumentWrapper && other._doc == _doc);

  @override
  int get hashCode => _doc.hashCode;

  @override
  DomElement createElement(String tag) {
    return HtmlDomElement(_doc.createElement(tag));
  }

  @override
  DomElement? querySelector(String selectors) {
    final element = _doc.querySelector(selectors);
    return element == null ? null : HtmlDomElement(element);
  }

  @override
  List<DomElement> querySelectorAll(String selectors) {
    final nodes = _doc.querySelectorAll(selectors);
    return [
      for (var i = 0; i < nodes.length; i++)
        HtmlDomElement(nodes.item(i)! as web.Element)
    ];
  }

  @override
  DomElement get body {
    // For HTML documents we have body, otherwise use documentElement.
    final body = _doc.body;
    if (body != null) {
      return HtmlDomElement(body);
    }
    return HtmlDomElement(_doc.documentElement!);
  }

  @override
  DomElement get documentElement => HtmlDomElement(_doc.documentElement!);
}

class HtmlDomElement extends _HtmlDomNode implements DomElement {
  @override
  bool get checked =>
      _element.isA<web.HTMLInputElement>() &&
      (_element as web.HTMLInputElement).checked;

  @override
  set checked(bool value) {
    if (_element.isA<web.HTMLInputElement>()) {
      (_element as web.HTMLInputElement).checked = value;
    }
  }

  HtmlDomElement(web.Element element) : super(element);

  web.Element get _element => node as web.Element;

  final Map<DomEventListener, JSFunction> _listeners = {};

  @override
  String? get id => _element.id;

  @override
  String? get className => _element.className;

  @override
  dynamic get style {
    if (_element.isA<web.HTMLElement>()) {
      return HtmlDomCssStyle((_element as web.HTMLElement).style);
    }
    if (_element.isA<web.SVGElement>()) {
      return HtmlDomCssStyle((_element as web.SVGElement).style);
    }
    return null;
  }

  @override
  String get tagName => _element.tagName;

  @override
  String? get text => _element.textContent;

  @override
  set text(String? value) {
    _element.textContent = value;
  }

  @override
  DomDocument get ownerDocument =>
      _HtmlDomDocumentWrapper(_element.ownerDocument!);

  @override
  DomClassList get classes => _HtmlDomClassList(_element.classList);

  @override
  Map<String, String> get dataset => _HtmlDomDatasetMap(_element);

  @override
  void setAttribute(String name, String value) {
    _element.setAttribute(name, value);
  }

  @override
  String? getAttribute(String name) {
    return _element.getAttribute(name);
  }

  @override
  bool hasAttribute(String name) {
    return _element.hasAttribute(name);
  }

  @override
  void removeAttribute(String name) {
    _element.removeAttribute(name);
  }

  @override
  List<String> get attributeNames =>
      [for (final name in _element.getAttributeNames().toDart) name.toDart];

  @override
  void addEventListener(String type, DomEventListener listener) {
    final l = (web.Event event) {
      if (type == 'beforeinput') {
        listener(HtmlDomInputEvent(event));
      } else if (['copy', 'cut', 'paste'].contains(type)) {
        listener(HtmlDomClipboardEvent(event));
      } else if (['keydown', 'keyup', 'keypress'].contains(type)) {
        listener(HtmlDomKeyboardEvent(event));
      } else if (event.isA<web.MouseEvent>()) {
        listener(HtmlDomMouseEvent(event));
      } else {
        listener(HtmlDomEvent(event));
      }
    }.toJS;
    _listeners[listener] = l;
    _element.addEventListener(type, l);
  }

  @override
  void removeEventListener(String type, DomEventListener listener) {
    final l = _listeners.remove(listener);
    if (l != null) {
      _element.removeEventListener(type, l);
    }
  }

  @override
  DomElement cloneNode({bool deep = false}) {
    return HtmlDomElement(_element.cloneNode(deep) as web.Element);
  }

  @override
  void replaceWith(DomElement node) {
    _element.replaceWith((node as HtmlDomElement)._element);
  }

  @override
  void appendText(String value) {
    _element.appendChild(web.Text(value));
  }

  @override
  List<DomElement> querySelectorAll(String selectors) {
    final nodes = _element.querySelectorAll(selectors);
    return [
      for (var i = 0; i < nodes.length; i++)
        HtmlDomElement(nodes.item(i)! as web.Element)
    ];
  }

  @override
  bool contains(DomNode? node) {
    if (node == null) return false;
    final nativeNode = (node as _HtmlDomNode).node;
    return _element.contains(nativeNode);
  }

  @override
  DomElement? querySelector(String selector) {
    final element = _element.querySelector(selector);
    return element == null ? null : HtmlDomElement(element);
  }

  @override
  void select() {
    if (_element.isA<web.HTMLInputElement>()) {
      (_element as web.HTMLInputElement).select();
    } else if (_element.isA<web.HTMLTextAreaElement>()) {
      (_element as web.HTMLTextAreaElement).select();
    }
  }

  @override
  void click() {
    if (_element.isA<web.HTMLElement>()) {
      (_element as web.HTMLElement).click();
    } else {
      (_element as JSObject).callMethod('click'.toJS);
    }
  }

  @override
  int get scrollTop => _element.scrollTop.round();

  @override
  set scrollTop(int value) {
    _element.scrollTop = value;
  }

  @override
  int get scrollLeft => _element.scrollLeft.round();

  @override
  set scrollLeft(int value) {
    _element.scrollLeft = value;
  }

  @override
  int get offsetWidth => _element.isA<web.HTMLElement>()
      ? (_element as web.HTMLElement).offsetWidth
      : 0;

  @override
  int get offsetHeight => _element.isA<web.HTMLElement>()
      ? (_element as web.HTMLElement).offsetHeight
      : 0;

  @override
  int get clientWidth => _element.clientWidth;

  @override
  int get clientHeight => _element.clientHeight;

  @override
  void scrollBy(double left, double top, {bool smooth = false}) {
    final options = web.ScrollToOptions(
      left: left,
      top: top,
      behavior: smooth ? 'smooth' : 'instant',
    );
    if (_element == web.document.body) {
      web.window.scrollBy(options);
    } else {
      _element.scrollBy(options);
    }
  }

  @override
  String? get innerHTML {
    final value = _element.innerHTML;
    return value.dartify()?.toString();
  }

  @override
  String get outerHTML => _element.outerHTML.dartify()?.toString() ?? '';

  @override
  set innerHTML(String? value) {
    final markup = value ?? '';
    final doc = web.DOMParser().parseFromString(markup.toJS, 'text/html');
    final source = doc.body ?? doc.documentElement;
    if (source != null) {
      _sanitizeTree(source);
    }
    _element.textContent = '';
    if (source != null) {
      var child = source.firstChild;
      while (child != null) {
        _element.appendChild(child);
        child = source.firstChild;
      }
    }
  }

  @override
  String get value {
    if (_element.isA<web.HTMLInputElement>()) {
      return (_element as web.HTMLInputElement).value;
    }
    if (_element.isA<web.HTMLTextAreaElement>()) {
      return (_element as web.HTMLTextAreaElement).value;
    }
    if (_element.isA<web.HTMLSelectElement>()) {
      return (_element as web.HTMLSelectElement).value;
    }
    return '';
  }

  @override
  set value(String? val) {
    if (_element.isA<web.HTMLInputElement>()) {
      (_element as web.HTMLInputElement).value = val ?? '';
    } else if (_element.isA<web.HTMLTextAreaElement>()) {
      (_element as web.HTMLTextAreaElement).value = val ?? '';
    } else if (_element.isA<web.HTMLSelectElement>()) {
      (_element as web.HTMLSelectElement).value = val ?? '';
    }
  }
}

class HtmlDomText extends _HtmlDomNode implements DomText {
  HtmlDomText(web.Text text) : super(text);

  web.Text get _text => node as web.Text;

  @override
  String get data => _text.data;

  @override
  set data(String value) {
    _text.data = value;
  }
}

class _HtmlDomClassList implements DomClassList {
  _HtmlDomClassList(this._native);

  final web.DOMTokenList _native;

  @override
  Iterable<String> get values =>
      [for (var i = 0; i < _native.length; i++) _native.item(i)!];

  @override
  bool contains(String token) => _native.contains(token);

  @override
  void add(String token) => _native.add(token);

  @override
  void remove(String token) => _native.remove(token);

  @override
  void toggle(String token, [bool? force]) {
    if (force == null) {
      _native.toggle(token);
    } else {
      _native.toggle(token, force);
    }
  }
}

/// Live, writable view over an element's `data-*` attributes, mirroring the
/// semantics of dart:html's `Element.dataset`.
class _HtmlDomDatasetMap extends MapBase<String, String> {
  _HtmlDomDatasetMap(this._element);

  final web.Element _element;

  static String _toAttributeName(String key) {
    final buffer = StringBuffer('data-');
    for (final unit in key.codeUnits) {
      // Uppercase ASCII letter -> '-' + lowercase.
      if (unit >= 0x41 && unit <= 0x5A) {
        buffer
          ..writeCharCode(0x2D)
          ..writeCharCode(unit + 0x20);
      } else {
        buffer.writeCharCode(unit);
      }
    }
    return buffer.toString();
  }

  static String _toKey(String attributeName) {
    final raw = attributeName.substring('data-'.length);
    final buffer = StringBuffer();
    var upperNext = false;
    for (final unit in raw.codeUnits) {
      if (unit == 0x2D) {
        upperNext = true;
      } else if (upperNext) {
        upperNext = false;
        if (unit >= 0x61 && unit <= 0x7A) {
          buffer.writeCharCode(unit - 0x20);
        } else {
          buffer.writeCharCode(unit);
        }
      } else {
        buffer.writeCharCode(unit);
      }
    }
    return buffer.toString();
  }

  @override
  String? operator [](Object? key) =>
      key is String ? _element.getAttribute(_toAttributeName(key)) : null;

  @override
  void operator []=(String key, String value) {
    _element.setAttribute(_toAttributeName(key), value);
  }

  @override
  String? remove(Object? key) {
    if (key is! String) {
      return null;
    }
    final attribute = _toAttributeName(key);
    final previous = _element.getAttribute(attribute);
    _element.removeAttribute(attribute);
    return previous;
  }

  @override
  void clear() {
    for (final key in keys.toList()) {
      remove(key);
    }
  }

  @override
  Iterable<String> get keys => [
        for (final name in _element.getAttributeNames().toDart)
          if (name.toDart.startsWith('data-')) _toKey(name.toDart)
      ];
}

/// Wrapper around [web.CSSStyleDeclaration] that supports the dynamic
/// property style access used across the codebase
/// (e.g. `style.marginTop = '4px'`), which used to work with dart:html but
/// fails on package:web interop extension types.
class HtmlDomCssStyle {
  HtmlDomCssStyle(this._style);

  final web.CSSStyleDeclaration _style;

  String get cssText => _style.cssText;
  set cssText(String? value) {
    _style.cssText = value ?? '';
  }

  String getPropertyValue(String property) => _style.getPropertyValue(property);

  void setProperty(String property, String? value, [String? priority]) {
    _style.setProperty(property, value ?? '', priority ?? '');
  }

  String removeProperty(String property) => _style.removeProperty(property);

  String _get(String property) => _style.getPropertyValue(property);

  void _set(String property, String? value) {
    _style.setProperty(property, value ?? '');
  }

  // Explicit members for the CSS properties accessed dynamically in the
  // codebase. Real members keep dynamic dispatch working even in optimised
  // dart2js builds (unlike a pure noSuchMethod forwarder).
  String get display => _get('display');
  set display(String? v) => _set('display', v);

  String get left => _get('left');
  set left(String? v) => _set('left', v);

  String get top => _get('top');
  set top(String? v) => _set('top', v);

  String get right => _get('right');
  set right(String? v) => _set('right', v);

  String get bottom => _get('bottom');
  set bottom(String? v) => _set('bottom', v);

  String get width => _get('width');
  set width(String? v) => _set('width', v);

  String get height => _get('height');
  set height(String? v) => _set('height', v);

  String get marginTop => _get('margin-top');
  set marginTop(String? v) => _set('margin-top', v);

  String get marginLeft => _get('margin-left');
  set marginLeft(String? v) => _set('margin-left', v);

  String get backgroundColor => _get('background-color');
  set backgroundColor(String? v) => _set('background-color', v);

  String get borderBottom => _get('border-bottom');
  set borderBottom(String? v) => _set('border-bottom', v);

  String get stroke => _get('stroke');
  set stroke(String? v) => _set('stroke', v);

  String get fill => _get('fill');
  set fill(String? v) => _set('fill', v);

  static final RegExp _symbolName = RegExp(r'Symbol\("([^"]*)"\)');

  static String _camelToKebab(String name) {
    final buffer = StringBuffer();
    for (final unit in name.codeUnits) {
      if (unit >= 0x41 && unit <= 0x5A) {
        buffer
          ..writeCharCode(0x2D)
          ..writeCharCode(unit + 0x20);
      } else {
        buffer.writeCharCode(unit);
      }
    }
    return buffer.toString();
  }

  /// Fallback for any other CSS property accessed dynamically.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final match = _symbolName.firstMatch(invocation.memberName.toString());
    final rawName = match?.group(1);
    if (rawName != null && rawName.isNotEmpty) {
      if (invocation.isSetter) {
        final property =
            _camelToKebab(rawName.substring(0, rawName.length - 1));
        final value = invocation.positionalArguments.isNotEmpty
            ? invocation.positionalArguments.first
            : null;
        _set(property, value?.toString());
        return null;
      }
      if (invocation.isGetter) {
        return _get(_camelToKebab(rawName));
      }
    }
    return super.noSuchMethod(invocation);
  }
}
