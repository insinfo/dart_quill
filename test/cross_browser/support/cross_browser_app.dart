/// Harness cross-browser (Chromium, Firefox, WebKit) do editor Word.
///
/// Diferente de `test/e2e/support/office_e2e_app.dart` (Puppeteer, só
/// Chrome), este harness usa o `package:playwright` — port nativo em Dart do
/// Playwright — e dirige as TRÊS engines com eventos de entrada reais do
/// protocolo de cada uma (CDP no Chromium, Juggler no Firefox, o protocolo
/// do Playwright no WebKit). Nenhum cenário usa `dispatchEvent` sintético
/// para teclado ou mouse; as exceções (clipboard e IME fora do Chromium) são
/// documentadas no ponto em que aparecem e no README.
///
/// Fluxo:
///
/// 1. [CrossBrowserBuild.ensure] compila `example/office_editor/web/main.dart`
///    com `dart compile js` (dart2js) para `build/cross_browser/app/`, junto
///    com o `index.html`, as fontes do exemplo e os assets do pacote. Não usa
///    `build_runner`, para não disputar `.dart_tool/build` com as suítes
///    Puppeteer que rodam no mesmo checkout.
/// 2. [CrossBrowserServer] serve esse diretório com `shelf_static`.
/// 3. [CrossBrowserSession.start] lança a engine pedida via Playwright, abre
///    o exemplo e coleta console/pageerror/HTTP >= 400.
///
/// As engines rodam em SÉRIE: um browser por vez. Três engines em paralelo
/// travam a máquina de desenvolvimento, e o editor é sensível a tempo de
/// quadro (paginação progressiva).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:playwright/playwright.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_static/shelf_static.dart';

/// Engines suportadas, na ordem em que a suíte as executa.
const List<String> crossBrowserAllEngines = ['chromium', 'firefox', 'webkit'];

/// Engines selecionadas por `DQ_BROWSERS` (lista separada por vírgula).
///
/// Sem a variável, roda as três. Nomes aceitos: `chromium` (ou `chrome`),
/// `firefox`, `webkit` (ou `safari`).
List<String> crossBrowserSelectedEngines() {
  final raw = Platform.environment['DQ_BROWSERS']?.trim() ?? '';
  if (raw.isEmpty) return crossBrowserAllEngines;
  final selected = <String>[];
  for (final part in raw.split(',')) {
    final name = switch (part.trim().toLowerCase()) {
      'chrome' || 'chromium' => 'chromium',
      'firefox' || 'ff' => 'firefox',
      'safari' || 'webkit' => 'webkit',
      '' => null,
      final other => throw ArgumentError.value(other, 'DQ_BROWSERS',
          'engine desconhecida (chromium|firefox|webkit)'),
    };
    if (name != null && !selected.contains(name)) selected.add(name);
  }
  return selected;
}

/// `true` quando `DQ_HEADED=1`: abre janelas visíveis (depuração local).
bool get crossBrowserHeaded => Platform.environment['DQ_HEADED'] == '1';

/// Diretório de artefatos (screenshots, downloads, JSON de evidência).
final Directory crossBrowserArtifacts =
    Directory('build/cross_browser/artifacts');

// ---------------------------------------------------------------------------
// Corpus de produção
// ---------------------------------------------------------------------------

/// Localiza um DOCX de `resources/` pelo PREFIXO do nome.
///
/// Como em `office_e2e_app.dart`: o nome tem acento e a normalização
/// Unicode gravada no disco varia entre sistemas, então comparamos pelo
/// prefixo ASCII. Procura em `DQ_RESOURCES` (se definida), em `resources/`
/// do diretório atual e nos diretórios ACIMA dele — um worktree em
/// `.claude/worktrees/<nome>` não tem `resources/` (ignorado pelo git), mas
/// o checkout principal tem.
File crossBrowserCorpus(String prefix) {
  final candidates = <Directory>[
    if ((Platform.environment['DQ_RESOURCES'] ?? '').isNotEmpty)
      Directory(Platform.environment['DQ_RESOURCES']!),
  ];
  var dir = Directory.current.absolute;
  for (var depth = 0; depth < 6; depth++) {
    candidates.add(Directory('${dir.path}/resources'));
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  for (final directory in candidates) {
    if (!directory.existsSync()) continue;
    for (final file in directory.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      // `~$...` é o arquivo de trava do Word aberto — nunca um corpus.
      if (name.startsWith(prefix) && name.toLowerCase().endsWith('.docx')) {
        return file;
      }
    }
  }
  return File('resources/$prefix<ausente>.docx');
}

File crossBrowserEtpCorpus() => crossBrowserCorpus('PGCTIC1_-_ETP_-');
File crossBrowserTrCorpus() => crossBrowserCorpus('PGCTIC1_-_TR_-');

// ---------------------------------------------------------------------------
// Build (dart2js) e servidor estático
// ---------------------------------------------------------------------------

/// Compila o exemplo `example/office_editor` com dart2js, uma vez por
/// processo, e só quando alguma fonte é mais nova que o `main.dart.js`.
abstract final class CrossBrowserBuild {
  static const String outputPath = 'build/cross_browser/app';
  static Future<Directory>? _pending;

  static Future<Directory> ensure() => _pending ??= _build();

  static Future<Directory> _build() async {
    final output = Directory(outputPath)..createSync(recursive: true);
    final lockFile = File('build/cross_browser/.build.lock');
    final lock = lockFile.openSync(mode: FileMode.write);
    lock.lockSync(FileLock.blockingExclusive);
    try {
      final js = File('${output.path}/main.dart.js');
      final force = Platform.environment['DQ_REBUILD'] == '1';
      if (force ||
          !js.existsSync() ||
          _sourcesNewerThan(js.lastModifiedSync())) {
        final optimization =
            Platform.environment['DQ_DART2JS_OPT']?.trim().isNotEmpty == true
                ? Platform.environment['DQ_DART2JS_OPT']!.trim()
                : '-O2';
        final result = await Process.run(Platform.resolvedExecutable, [
          'compile',
          'js',
          optimization,
          // O pacote raiz já resolve `dart_quill` e `web`, as únicas
          // dependências do exemplo: dispensa `pub get` no exemplo.
          '--packages=.dart_tool/package_config.json',
          '-o',
          js.path,
          'example/office_editor/web/main.dart',
        ]);
        if (result.exitCode != 0) {
          throw StateError(
              'dart2js falhou:\n${result.stdout}\n${result.stderr}');
        }
      }
      _copyFile(File('example/office_editor/web/index.html'),
          File('${output.path}/index.html'));
      _copyTree(Directory('example/office_editor/web/fonts'),
          Directory('${output.path}/fonts'));
      _copyTree(Directory('lib/assets'),
          Directory('${output.path}/packages/dart_quill/assets'));
      return output;
    } finally {
      lock.unlockSync();
      lock.closeSync();
    }
  }

  static bool _sourcesNewerThan(DateTime stamp) {
    for (final root in ['lib', 'example/office_editor/web']) {
      final directory = Directory(root);
      if (!directory.existsSync()) continue;
      for (final entity in directory.listSync(recursive: true)) {
        if (entity is File &&
            entity.path.endsWith('.dart') &&
            entity.lastModifiedSync().isAfter(stamp)) {
          return true;
        }
      }
    }
    return false;
  }

  static void _copyFile(File from, File to) {
    to.parent.createSync(recursive: true);
    if (to.existsSync() &&
        to.lengthSync() == from.lengthSync() &&
        !from.lastModifiedSync().isAfter(to.lastModifiedSync())) {
      return;
    }
    from.copySync(to.path);
  }

  static void _copyTree(Directory from, Directory to) {
    if (!from.existsSync()) return;
    for (final entity in from.listSync(recursive: true)) {
      if (entity is! File) continue;
      final relative = entity.path.substring(from.path.length + 1);
      _copyFile(entity, File('${to.path}/$relative'));
    }
  }
}

/// Servidor estático do build, um por processo de teste.
abstract final class CrossBrowserServer {
  static Future<HttpServer>? _server;

  static Future<Uri> ensure() async {
    final server = await (_server ??= () async {
      final root = await CrossBrowserBuild.ensure();
      return shelf_io.serve(
        createStaticHandler(root.absolute.path, defaultDocument: 'index.html'),
        InternetAddress.loopbackIPv4,
        0,
      );
    }());
    return Uri.parse('http://127.0.0.1:${server.port}/');
  }

  static Future<void> close() async {
    final pending = _server;
    _server = null;
    if (pending == null) return;
    await (await pending).close(force: true);
  }
}

// ---------------------------------------------------------------------------
// Trava de sessão: um browser pesado por vez na máquina
// ---------------------------------------------------------------------------

/// A mesma trava (porta TCP local) usada pelas suítes Puppeteer de
/// `test/e2e`: enquanto uma suíte de browser roda, a outra espera. Assim a
/// suíte cross-browser nunca disputa CPU com um Chromium do e2e.
///
/// `DQ_LOCK_PORT=0` desliga a trava (útil quando nada mais roda).
abstract final class CrossBrowserLease {
  static const int _defaultPort = 45873;

  static Future<ServerSocket?> acquire({
    Duration wait = const Duration(minutes: 40),
  }) async {
    final configured = Platform.environment['DQ_LOCK_PORT'] ??
        Platform.environment['DART_QUILL_E2E_LOCK_PORT'];
    final port = configured == null || configured.trim().isEmpty
        ? _defaultPort
        : int.parse(configured.trim());
    if (port == 0) return null;
    final watch = Stopwatch()..start();
    var announced = false;
    while (true) {
      try {
        return await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      } on SocketException catch (error) {
        if (!const {48, 98, 10048}.contains(error.osError?.errorCode)) rethrow;
        if (watch.elapsed > wait) {
          throw TimeoutException(
              'outra suíte de browser segura a trava 127.0.0.1:$port', wait);
        }
        if (!announced) {
          stdout.writeln('[cross_browser] aguardando a trava de sessão '
              '127.0.0.1:$port (outra suíte de browser em execução)…');
          announced = true;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Sessão por engine
// ---------------------------------------------------------------------------

/// Um problema observado na página: console, erro não capturado ou HTTP.
typedef CrossBrowserIssue = ({String kind, String type, String text});

/// Retângulo devolvido por `getBoundingClientRect`.
typedef CrossBrowserRect = ({
  double left,
  double top,
  double width,
  double height,
});

extension CrossBrowserRectCenter on CrossBrowserRect {
  double get centerX => left + width / 2;
  double get centerY => top + height / 2;
  double get right => left + width;
  double get bottom => top + height;
}

/// Uma engine, um contexto, uma página com o exemplo carregado.
final class CrossBrowserSession {
  CrossBrowserSession._(
    this.engine,
    this._playwright,
    this.browser,
    this.context,
    this.page,
    this.baseUri,
  );

  final String engine;
  // Mantido vivo enquanto a sessão existir: é o dono do registry.
  // ignore: unused_field
  final Playwright _playwright;
  final Browser browser;
  final BrowserContext context;
  final Page page;
  final Uri baseUri;
  final List<CrossBrowserIssue> issues = [];
  final List<StreamSubscription<Object?>> _subscriptions = [];

  bool get isChromium => engine == 'chromium';
  bool get isFirefox => engine == 'firefox';
  bool get isWebKit => engine == 'webkit';

  /// Modificador primário da plataforma: `Meta` no macOS, `Control` fora.
  ///
  /// O Playwright aceita `ControlOrMeta` em `press`, e é o que os cenários
  /// usam; este getter serve para `down`/`up` explícitos.
  String get primaryModifier => Platform.isMacOS ? 'Meta' : 'Control';

  static Future<CrossBrowserSession> start(String engine) async {
    final baseUri = await CrossBrowserServer.ensure();
    final playwright = await Playwright.create();
    final type = switch (engine) {
      'chromium' => playwright.chromium,
      'firefox' => playwright.firefox,
      'webkit' => playwright.webkit,
      _ => throw ArgumentError.value(engine, 'engine'),
    };
    final browser = await type.launch(
      headless: !crossBrowserHeaded,
      args: engine == 'chromium'
          ? const [
              '--disable-background-timer-throttling',
              '--disable-backgrounding-occluded-windows',
              '--disable-renderer-backgrounding',
            ]
          : const [],
    );
    try {
      final context = await browser.newContext(
        viewport: (width: 1400, height: 900),
        acceptDownloads: true,
        locale: 'pt-BR',
      );
      final page = await context.newPage();
      final session = CrossBrowserSession._(
          engine, playwright, browser, context, page, baseUri);
      session._listen();
      await session.open();
      return session;
    } catch (_) {
      await browser
          .close()
          .timeout(const Duration(seconds: 20), onTimeout: () {});
      rethrow;
    }
  }

  /// O loader de fontes do exemplo SONDA `fonts/<Família>-<Variante>.ttf|otf`
  /// e trata 404 como "não tenho" (ver `example/office_editor/web/main.dart`).
  /// Esses 404 são o comportamento documentado, não um defeito; qualquer
  /// outro 404 continua contando como erro.
  static bool _isExpectedFontProbe(String url) =>
      Uri.tryParse(url)?.path.startsWith('/fonts/') ?? false;

  void _listen() {
    _subscriptions
      ..add(page.onConsole.listen((message) {
        final type = message.type();
        if (type != 'error' && type != 'warning' && type != 'assert') return;
        final text = message.text();
        // Chromium/WebKit: "Failed to load resource: … 404"; a URL vem na
        // localização da mensagem.
        if (text.startsWith('Failed to load resource') &&
            _isExpectedFontProbe(message.location().url)) {
          return;
        }
        issues.add((kind: 'console', type: type, text: text));
      }))
      ..add(page.onPageError.listen((error) {
        issues.add((
          kind: 'pageerror',
          type: 'error',
          text: '${error.name}: ${error.message}\n${error.stack}',
        ));
      }))
      ..add(page.onResponse.listen((response) {
        if (response.status() >= 400 &&
            !(response.status() == 404 &&
                _isExpectedFontProbe(response.url()))) {
          issues.add((
            kind: 'http',
            type: 'error',
            text: '${response.status()} ${response.url()}',
          ));
        }
      }));
  }

  /// Erros (não avisos) observados desde [since].
  List<CrossBrowserIssue> errorsSince(int since) => issues
      .skip(since)
      .where((issue) => issue.type == 'error' || issue.type == 'assert')
      .toList();

  /// (Re)abre o exemplo do zero: estado limpo para cada cenário.
  Future<void> open({String query = ''}) async {
    await page.goto(baseUri.resolve('index.html$query').toString(),
        timeout: const Duration(minutes: 2));
    await page.waitForSelector('.dq-office-app .dq-office-page',
        timeout: const Duration(minutes: 2));
    // Duas voltas de rAF: a primeira projeção assenta antes do 1º clique.
    await settle();
  }

  Future<void> stop() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    try {
      await context.close().timeout(const Duration(seconds: 20));
    } catch (_) {
      // Fechar o browser abaixo encerra o contexto de qualquer forma.
    }
    await browser
        .close()
        .timeout(const Duration(seconds: 30), onTimeout: () {});
  }

  // -- utilidades de página -------------------------------------------------

  /// Espera dois quadros de animação (projeção + layout assentados).
  Future<void> settle() => page.evaluate('''() => new Promise(resolve =>
        requestAnimationFrame(() => requestAnimationFrame(() => resolve(true))))''');

  /// Avalia [expression] (função JS) e decodifica o resultado.
  Future<T> eval<T>(String expression, {Object? arg}) async =>
      await page.evaluate(expression, arg: arg) as T;

  Future<void> waitFor(String predicate,
      {Duration timeout = const Duration(seconds: 20), Object? arg}) async {
    await page.waitForFunction(predicate, arg: arg, timeout: timeout);
  }

  Future<CrossBrowserRect?> rectOf(String selector, {int index = 0}) async {
    final raw = await page.evaluate('''([selector, index]) => {
      const el = document.querySelectorAll(selector)[index];
      if (!el) return null;
      const r = el.getBoundingClientRect();
      return [r.left, r.top, r.width, r.height];
    }''', arg: [selector, index]);
    if (raw == null) return null;
    final values = (raw as List).map((v) => (v as num).toDouble()).toList();
    return (
      left: values[0],
      top: values[1],
      width: values[2],
      height: values[3],
    );
  }

  /// Clique REAL (mouse do protocolo) no centro do elemento.
  Future<void> clickSelector(String selector,
      {int index = 0, int clickCount = 1}) async {
    await page.waitForSelector(selector, timeout: const Duration(seconds: 20));
    final rect = await rectOf(selector, index: index);
    if (rect == null || rect.width <= 0 || rect.height <= 0) {
      throw StateError('alvo de clique invisível: $selector');
    }
    await page.mouse.click(rect.centerX, rect.centerY, clickCount: clickCount);
  }

  /// Retângulo (em coordenadas da janela) de [text] dentro do corpo.
  ///
  /// [occurrence] escolhe a enésima ocorrência; [charIndex] restringe ao
  /// caractere de índice dado dentro do trecho (útil para clicar no meio de
  /// uma palavra). Rola o canvas até o trecho ficar visível.
  Future<CrossBrowserRect?> textRect(
    String text, {
    int occurrence = 0,
    int? charIndex,
    String scope = '.dq-office-pages',
  }) async {
    final raw =
        await page.evaluate('''([text, occurrence, charIndex, scope]) => {
      const root = document.querySelector(scope);
      if (!root) return null;
      const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
      let seen = 0;
      for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        let start = node.data.indexOf(text);
        while (start >= 0) {
          if (seen++ === occurrence) {
            const range = document.createRange();
            const from = charIndex == null ? start : start + charIndex;
            const to = charIndex == null ? start + text.length : from + 1;
            range.setStart(node, from);
            range.setEnd(node, to);
            const host = node.parentElement;
            const r0 = range.getBoundingClientRect();
            const canvas = document.querySelector('.dq-office-canvas');
            if (canvas) {
              const c = canvas.getBoundingClientRect();
              if (r0.top < c.top + 40 || r0.bottom > c.bottom - 40) {
                canvas.scrollTop += r0.top - (c.top + c.height / 3);
              }
            }
            const r = range.getBoundingClientRect();
            return [r.left, r.top, r.width, r.height];
          }
          start = node.data.indexOf(text, start + 1);
        }
      }
      return null;
    }''', arg: [text, occurrence, charIndex, scope]);
    if (raw == null) return null;
    final values = (raw as List).map((v) => (v as num).toDouble()).toList();
    return (
      left: values[0],
      top: values[1],
      width: values[2],
      height: values[3],
    );
  }

  /// Clica com o mouse real logo DEPOIS do último caractere de [text]: o
  /// caret fica no fim do trecho.
  Future<void> clickAfterText(String text, {int occurrence = 0}) async {
    final rect = await textRect(text,
        occurrence: occurrence, charIndex: text.length - 1);
    if (rect == null) throw StateError('texto não renderizado: $text');
    await settle();
    // Releitura depois da rolagem feita por textRect.
    final settled = await textRect(text,
        occurrence: occurrence, charIndex: text.length - 1);
    final r = settled ?? rect;
    await page.mouse.click(r.right - 0.5, r.centerY);
    await settle();
  }

  /// Texto do bloco (parágrafo projetado) onde está o foco da seleção.
  Future<String?> caretBlockText() => eval<String?>('''() => {
    const sel = getSelection();
    if (!sel || !sel.focusNode) return null;
    const el = sel.focusNode.nodeType === Node.ELEMENT_NODE
        ? sel.focusNode : sel.focusNode.parentElement;
    const block = el?.closest('.dq-office-block');
    return block ? block.textContent : null;
  }''');

  /// Texto do parágrafo INTEIRO do caret, juntando os fragmentos que ele tem
  /// em páginas diferentes (mesmo `data-doc-pos`, `data-continues-*`).
  Future<String?> caretParagraphText() => eval<String?>('''() => {
    const sel = getSelection();
    if (!sel || !sel.focusNode) return null;
    const el = sel.focusNode.nodeType === Node.ELEMENT_NODE
        ? sel.focusNode : sel.focusNode.parentElement;
    const block = el?.closest('.dq-office-block');
    if (!block) return null;
    const pos = block.getAttribute('data-doc-pos');
    return [...document.querySelectorAll('.dq-office-block')]
        .filter(b => b.getAttribute('data-doc-pos') === pos)
        .map(b => b.textContent).join('');
  }''');

  /// Estado da seleção nativa: texto selecionado e se está colapsada.
  Future<({String text, bool collapsed, bool inEditor})>
      nativeSelection() async {
    final raw = await eval<Map<Object?, Object?>>('''() => {
      const sel = getSelection();
      const node = sel?.focusNode;
      const el = node && (node.nodeType === Node.ELEMENT_NODE
          ? node : node.parentElement);
      return {
        text: sel ? sel.toString() : '',
        collapsed: sel ? sel.isCollapsed : true,
        inEditor: !!el?.closest('.dq-office-app'),
      };
    }''');
    return (
      text: raw['text'] as String,
      collapsed: raw['collapsed'] as bool,
      inEditor: raw['inEditor'] as bool,
    );
  }

  /// Texto visível de todas as páginas montadas.
  Future<String> pagesText() => eval<String>(
      "() => document.querySelector('.dq-office-pages')?.textContent || ''");

  /// Existe um `.dq-office-run` cujo texto contém [token]?
  Future<bool> hasRunText(String token) => eval<bool>('''(token) =>
      [...document.querySelectorAll('.dq-office-run')].some(run =>
        (run.textContent || '').includes(token))''', arg: token);

  Future<void> waitForText(String token,
          {bool present = true,
          Duration timeout = const Duration(seconds: 20)}) =>
      waitFor('''([token, present]) => ((document.querySelector(
          '.dq-office-pages')?.textContent || '').includes(token)) === present''',
          arg: [token, present], timeout: timeout);

  /// Estilo computado da run que contém [token].
  Future<Map<String, Object?>?> runStyle(String token) async {
    final raw = await page.evaluate('''(token) => {
      const run = [...document.querySelectorAll('.dq-office-run')]
          .find(r => (r.textContent || '').includes(token));
      if (!run) return null;
      const s = getComputedStyle(run);
      return {
        fontWeight: s.fontWeight,
        fontStyle: s.fontStyle,
        textDecoration: s.textDecorationLine || s.textDecoration,
        text: run.textContent,
      };
    }''', arg: token);
    return raw == null ? null : (raw as Map).cast<String, Object?>();
  }

  /// Texto da status bar ("Página X de Y").
  Future<String> statusPageText() => eval<String>('''() =>
      document.querySelector('.dq-office-status-item')?.textContent || ''
  ''');

  /// Total de páginas que o editor diz ter (status bar), aguardando a
  /// paginação progressiva estabilizar.
  Future<int> settledPageCount(
      {Duration timeout = const Duration(minutes: 2)}) async {
    final deadline = DateTime.now().add(timeout);
    var last = -1;
    var stableSince = DateTime.now();
    while (DateTime.now().isBefore(deadline)) {
      final count = await eval<int>('''() =>
          document.querySelector('.dq-office-pages')?.children.length || 0''');
      if (count != last) {
        last = count;
        stableSince = DateTime.now();
      } else if (DateTime.now().difference(stableSince) >
          const Duration(milliseconds: 1500)) {
        return count;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return last;
  }

  /// Mostra a aba da ribbon de índice [index] (1 = Arquivo, 2 = Página
  /// Inicial, 3 = Inserir…) com um clique real.
  Future<void> showRibbonTab(int index) =>
      clickSelector('.dq-office-ribbon-tab:nth-child($index)');

  /// Abre um DOCX pelo botão Arquivo → Abrir DOCX, entregando o arquivo ao
  /// `<input type=file>` que a aplicação cria (o file chooser do Playwright).
  Future<void> openDocx(File docx,
      {Duration timeout = const Duration(minutes: 3)}) async {
    await showRibbonTab(1);
    final chooser =
        page.waitForFileChooser(timeout: const Duration(seconds: 20));
    await clickSelector('button[title="Abrir arquivo DOCX"]');
    final fileChooser = await chooser;
    await fileChooser.setFiles([docx.absolute.path]);
    await waitFor('''() => {
      const pages = document.querySelector('.dq-office-pages');
      if (!pages) return false;
      const text = pages.textContent || '';
      return !text.includes('Documento de demonstração do editor Word') &&
          pages.children.length > 0 && text.trim().length > 20;
    }''', timeout: timeout);
    await settle();
  }

  /// Dispara a exportação pela ribbon e devolve os bytes do download REAL
  /// (evento `download` do Playwright).
  Future<({List<int> bytes, String filename, String? failure})> exportVia(
    String buttonSelector, {
    Duration timeout = const Duration(minutes: 3),
  }) async {
    await showRibbonTab(1);
    final pending = page.waitForDownload(timeout: timeout);
    await clickSelector(buttonSelector);
    final download = await pending;
    final failure = await download.failure();
    if (failure != null) {
      return (
        bytes: const <int>[],
        filename: download.suggestedFilename(),
        failure: failure
      );
    }
    final target = File('${crossBrowserArtifacts.path}/downloads/$engine-'
        '${DateTime.now().microsecondsSinceEpoch}-${download.suggestedFilename()}');
    await download.saveAs(target.absolute.path);
    return (
      bytes: target.readAsBytesSync(),
      filename: download.suggestedFilename(),
      failure: null,
    );
  }

  Future<String> screenshot(String name) async {
    final file = File('${crossBrowserArtifacts.path}/$engine-$name.png')
      ..parent.createSync(recursive: true);
    file.writeAsBytesSync(await page.screenshot());
    return file.path;
  }

  Future<void> writeJson(String name, Object? value) async {
    final file = File('${crossBrowserArtifacts.path}/$engine-$name.json')
      ..parent.createSync(recursive: true);
    file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(value));
  }
}
