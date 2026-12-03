/// Suíte cross-browser do editor Word (Chromium, Firefox e WebKit).
///
/// Cada cenário roda nas engines de `DQ_BROWSERS` (padrão: as três), uma
/// engine por vez, com eventos REAIS de teclado e mouse do Playwright. Ver
/// `test/cross_browser/README.md` para instalação, execução e a matriz de
/// resultados.
///
/// ```bash
/// DQ_BROWSERS=chromium,firefox,webkit dart test test/cross_browser -j 1
/// ```
@TestOn('vm')
@Tags(['cross-browser'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';

import '../support/pdf_reader.dart';
import 'support/cross_browser_app.dart';

/// No macOS, Home/End NÃO movem o caret por convenção da plataforma
/// (Cocoa: `scrollToBeginningOfDocument:`/`scrollToEndOfDocument:`, que o
/// Playwright replica como comandos de edição do Mac). O equivalente do Mac
/// é Cmd+←/→, coberto no cenário seguinte. Observado aqui: WebKit e Firefox
/// não movem o caret com Home nem End; o Chromium move com Home e ignora
/// End. Ver README (achado M1).
final Object? _macHomeEndSkip = Platform.isMacOS
    ? 'macOS: Home/End rolam o documento (convenção Cocoa); ver Cmd+←/→'
    : null;

/// Cenários que reproduzem bugs CONHECIDOS e não corrigidos (ver README)
/// ficam pulados, com o código do achado no motivo, para a suíte continuar
/// sendo um sinal verde/vermelho útil. `DQ_RUN_KNOWN_BUGS=1` os executa —
/// é como se confere se um achado foi resolvido.
Object? _knownBug(bool applies, String reason) =>
    applies && Platform.environment['DQ_RUN_KNOWN_BUGS'] != '1'
        ? 'BUG CONHECIDO $reason'
        : null;

/// Último parágrafo do bloco de abertura do documento de demonstração.
const String _introTail = 'a tela mostra.';

void main() {
  ServerSocket? lease;

  setUpAll(() async {
    lease = await CrossBrowserLease.acquire();
    await CrossBrowserServer.ensure();
  });
  tearDownAll(() async {
    await CrossBrowserServer.close();
    await lease?.close();
  });

  for (final engine in crossBrowserSelectedEngines()) {
    group(engine, () => _scenarios(engine));
  }
}

void _scenarios(String engine) {
  late CrossBrowserSession s;
  var issueMark = 0;

  setUpAll(() async => s = await CrossBrowserSession.start(engine));
  tearDownAll(() async => s.stop());

  setUp(() => issueMark = s.issues.length);
  tearDown(() async {
    // Todo cenário termina sem erro de console/pageerror novo. Um erro
    // engolido pela UI ainda é um bug de compatibilidade.
    final errors = s.errorsSince(issueMark);
    if (errors.isNotEmpty) {
      await s.writeJson('errors-${DateTime.now().millisecondsSinceEpoch}', [
        for (final e in errors) {'kind': e.kind, 'text': e.text}
      ]);
    }
    expect(errors, isEmpty, reason: 'erros no console durante o cenário');
  });

  final keyboard = () => s.page.keyboard;

  /// Novo parágrafo vazio logo depois do texto de abertura, com o caret nele.
  Future<void> freshParagraph() async {
    await s.open();
    await s.clickAfterText(_introTail);
    await keyboard().press('Enter');
    await s.settle();
    await _eventually(() => s.caretBlockText(), equals(''),
        what: 'parágrafo novo vazio');
  }

  // -------------------------------------------------------------------------

  test('monta o editor sem erros de console', () async {
    await s.open();
    final pages = await s
        .eval<int>("() => document.querySelectorAll('.dq-office-page').length");
    expect(pages, greaterThan(0));
    final editable = await s.eval<int>('''() => document.querySelectorAll(
        '.dq-office-page-content[contenteditable="true"]').length''');
    expect(editable, greaterThan(0), reason: 'superfícies editáveis');
    await s.screenshot('mounted');
  });

  test('digita acentos via keyboard.type e via insertText', () async {
    await freshParagraph();
    // keyboard.type: letras ASCII viram keydown/keypress/keyup reais; as que
    // não existem no layout US (á, ç…) chegam como inserção de texto do
    // protocolo — o mesmo caminho de um teclado ABNT2 com tecla morta já
    // resolvida.
    const typed = 'Ação rápida: á é ç ã õ';
    await keyboard().type(typed);
    await _eventually(() => s.caretBlockText(), equals(typed),
        what: 'texto digitado com keyboard.type');

    const inserted = ' Inserção: ÁÉÇÃÕ ü';
    await keyboard().insertText(inserted);
    await _eventually(() => s.caretBlockText(), equals('$typed$inserted'),
        what: 'texto inserido com insertText');
    await s.screenshot('accents');
  });

  test('Enter, Backspace, Delete e setas editam pelo modelo', () async {
    await freshParagraph();
    await keyboard().type('abcdef');
    await _eventually(() => s.caretBlockText(), equals('abcdef'));

    await keyboard().press('Backspace');
    await _eventually(() => s.caretBlockText(), equals('abcde'),
        what: 'Backspace no fim');

    await keyboard().press('ArrowLeft');
    await keyboard().press('ArrowLeft');
    await keyboard().press('Backspace');
    await _eventually(() => s.caretBlockText(), equals('abde'),
        what: 'ArrowLeft×2 + Backspace');

    await keyboard().press('Delete');
    await _eventually(() => s.caretBlockText(), equals('abe'),
        what: 'Delete à frente do caret');

    await keyboard().type('X');
    await _eventually(() => s.caretBlockText(), equals('abXe'));

    await keyboard().press('Enter');
    await _eventually(() => s.caretBlockText(), equals('e'),
        what: 'Enter divide o parágrafo');
    await keyboard().press('ArrowUp');
    await _eventually(() => s.caretBlockText(), equals('abX'),
        what: 'ArrowUp sobe para o parágrafo anterior');
    await keyboard().press('ArrowDown');
    await _eventually(() => s.caretBlockText(), equals('e'),
        what: 'ArrowDown volta');
    // Caret no início do bloco 'e' (o Enter o deixou lá; ArrowUp/Down
    // preservam a coluna 0): Backspace junta os parágrafos.
    await keyboard().press('ArrowLeft');
    await keyboard().press('ArrowRight');
    await keyboard().press('Backspace');
    await _eventually(() => s.caretBlockText(), equals('abXe'),
        what: 'Backspace no início junta os parágrafos');
  });

  test('Shift+setas estendem a seleção e a digitação a substitui', () async {
    await freshParagraph();
    await keyboard().type('primeira segunda');
    await _eventually(() => s.caretBlockText(), equals('primeira segunda'));
    for (var i = 0; i < 7; i++) {
      await keyboard().press('Shift+ArrowLeft');
    }
    await _eventually(
        () async => (await s.nativeSelection()).text, equals('segunda'),
        what: 'Shift+ArrowLeft ×7');
    await keyboard().type('terceira');
    await _eventually(() => s.caretBlockText(), equals('primeira terceira'),
        what: 'digitar substitui a seleção');
    await keyboard().press('Shift+ArrowLeft');
    await keyboard().press('Shift+ArrowLeft');
    await keyboard().press('Shift+ArrowRight');
    await _eventually(() async => (await s.nativeSelection()).text, equals('a'),
        what: 'Shift+ArrowRight reduz a seleção');
  });

  test('Home/End levam o caret ao início/fim da linha', skip: _macHomeEndSkip,
      () async {
    await freshParagraph();
    await keyboard().type('meio');
    await keyboard().press('Home');
    await keyboard().type('[');
    await _eventually(() => s.caretBlockText(), equals('[meio'),
        what: 'Home + digitação');
    await keyboard().press('End');
    await keyboard().type(']');
    await _eventually(() => s.caretBlockText(), equals('[meio]'),
        what: 'End + digitação');
    await keyboard().press('Shift+Home');
    await _eventually(
        () async => (await s.nativeSelection()).text, equals('[meio]'),
        what: 'Shift+Home seleciona até o início da linha');
  });

  if (Platform.isMacOS) {
    test('Cmd+←/→ (início/fim de linha no macOS) movem o caret', () async {
      await freshParagraph();
      await keyboard().type('meio');
      await keyboard().press('Meta+ArrowLeft');
      await keyboard().type('[');
      await _eventually(() => s.caretBlockText(), equals('[meio'),
          what: 'Meta+ArrowLeft + digitação');
      await keyboard().press('Meta+ArrowRight');
      await keyboard().type(']');
      await _eventually(() => s.caretBlockText(), equals('[meio]'),
          what: 'Meta+ArrowRight + digitação');
    });
  }

  test('duplo clique seleciona a palavra', () async {
    await s.open();
    final rect = await s.textRect('demonstração', charIndex: 4);
    expect(rect, isNotNull);
    await s.settle();
    final settled = (await s.textRect('demonstração', charIndex: 4))!;
    await s.page.mouse.dblclick(settled.centerX, settled.centerY);
    await _eventually(() async => (await s.nativeSelection()).text.trim(),
        equals('demonstração'),
        what: 'seleção por duplo clique');
    // A quickbar/realce acompanha: digitar substitui a palavra.
    await keyboard().type('exemplo');
    await s.waitForText('Documento de exemplo do editor');
  });

  // Regressão do achado W1 (WebKit): a busca de palavra do WebKit não via
  // fronteira entre os blocos `position:absolute` da projeção.
  test('duplo clique na borda do parágrafo não atravessa para o vizinho',
      () async {
    await freshParagraph();
    await keyboard().type('alfa beta gama');
    await keyboard().press('Enter');
    await keyboard().type('delta');
    await _eventually(() => s.caretBlockText(), equals('delta'));

    Future<String> doubleClickWord(String word) async {
      await s.textRect(word, charIndex: 1);
      final r = (await s.textRect(word, charIndex: 1))!;
      await s.page.mouse.dblclick(r.centerX, r.centerY);
      await s.settle();
      // Clique simples longe dali: o próximo duplo clique não vira triplo.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return (await s.nativeSelection()).text.trim();
    }

    // "mostra." + "alfa": o UAX #29 junta letras em volta do ponto.
    expect(await doubleClickWord('alfa'), 'alfa');
    // "gama" + "delta" sem separador nenhum entre os blocos.
    expect(await doubleClickWord('gama'), 'gama');
    expect(await doubleClickWord('delta'), 'delta');
  });

  // Regressão do achado F1 (Firefox): ArrowUp/ArrowDown nativos do Gecko não
  // atravessam as linhas `position:absolute` da projeção.
  test('ArrowUp/ArrowDown percorrem as linhas visuais mantendo a coluna',
      () async {
    await s.open();
    // Parágrafo de três linhas: "Parágrafo 2 … / quebra de linha … /
    // geração do PDF." — a terceira é curta.
    final r = (await s.textRect('Parágrafo 2 da seção 1', charIndex: 12))!;
    await s.page.mouse.click(r.left + 1, r.centerY);
    await s.settle();
    Future<(String, int)> caret() async {
      final raw = await s.eval<List<Object?>>('''() => {
        const sel = getSelection();
        const n = sel.focusNode;
        return [n.nodeType === 3 ? n.data.slice(0, 20) : '<' + n.nodeName + '>',
                sel.focusOffset];
      }''');
      return (raw[0] as String, raw[1] as int);
    }

    final start = await caret();
    expect(start.$1, startsWith('Parágrafo 2 da seção'));
    final expected = <(String, String)>[
      ('ArrowDown', 'quebra de linha a tr'),
      ('ArrowDown', 'geração do PDF.'),
      ('ArrowDown', 'Parágrafo 3 da seção'),
      ('ArrowUp', 'geração do PDF.'),
      ('ArrowUp', 'quebra de linha a tr'),
      ('ArrowUp', 'Parágrafo 2 da seção'),
    ];
    for (final (key, line) in expected) {
      await keyboard().press(key);
      await _eventually(() async => (await caret()).$1, equals(line),
          what: '$key deve levar à linha "$line"');
    }
    // De volta à linha de partida, na MESMA coluna (coluna-alvo preservada
    // ao passar pela linha curta "geração do PDF.").
    expect((await caret()).$2, start.$2, reason: 'coluna preservada');

    await keyboard().press('Shift+ArrowDown');
    await _eventually(
        () async => (await s.nativeSelection()).text.length, greaterThan(40),
        what: 'Shift+ArrowDown estende a seleção uma linha');
  });

  test('atalhos Ctrl/Meta+B/I/U e desfazer/refazer', () async {
    await freshParagraph();
    await keyboard().type('alfa beta gama');
    await _eventually(() => s.caretBlockText(), equals('alfa beta gama'));

    Future<void> selectWord(String word) async {
      final r = (await s.textRect(word, charIndex: 1))!;
      await s.page.mouse.dblclick(r.centerX, r.centerY);
      await _eventually(
          () async => (await s.nativeSelection()).text.trim(), equals(word),
          what: 'seleção de "$word"');
    }

    await selectWord('alfa');
    await keyboard().press('ControlOrMeta+b');
    await _eventually(() async => _weight(await s.runStyle('alfa')),
        greaterThanOrEqualTo(600),
        what: 'ControlOrMeta+B aplica negrito');

    await selectWord('beta');
    await keyboard().press('ControlOrMeta+i');
    await _eventually(
        () async => (await s.runStyle('beta'))?['fontStyle'], equals('italic'),
        what: 'ControlOrMeta+I aplica itálico');

    await selectWord('gama');
    await keyboard().press('ControlOrMeta+u');
    await _eventually(
        () async => '${(await s.runStyle('gama'))?['textDecoration']}',
        contains('underline'),
        what: 'ControlOrMeta+U aplica sublinhado');

    // Desfazer o sublinhado, refazer com Ctrl/Meta+Y e de novo com
    // Ctrl/Meta+Shift+Z (as duas convenções do Word/macOS).
    await keyboard().press('ControlOrMeta+z');
    await _eventually(
        () async => '${(await s.runStyle('gama'))?['textDecoration']}',
        isNot(contains('underline')),
        what: 'ControlOrMeta+Z desfaz');
    await keyboard().press('ControlOrMeta+y');
    await _eventually(
        () async => '${(await s.runStyle('gama'))?['textDecoration']}',
        contains('underline'),
        what: 'ControlOrMeta+Y refaz');
    await keyboard().press('ControlOrMeta+z');
    await _eventually(
        () async => '${(await s.runStyle('gama'))?['textDecoration']}',
        isNot(contains('underline')));
    await keyboard().press('ControlOrMeta+Shift+z');
    await _eventually(
        () async => '${(await s.runStyle('gama'))?['textDecoration']}',
        contains('underline'),
        what: 'ControlOrMeta+Shift+Z refaz');
    await s.screenshot('shortcuts');
  });

  test('desfazer/refazer digitação', () async {
    await freshParagraph();
    await keyboard().type('desfazer isto');
    await _eventually(() => s.caretBlockText(), equals('desfazer isto'));
    await keyboard().press('ControlOrMeta+z');
    await _eventually(() async => s.hasRunText('desfazer isto'), isFalse,
        what: 'ControlOrMeta+Z remove a digitação');
    await keyboard().press('ControlOrMeta+Shift+z');
    await _eventually(() async => s.hasRunText('desfazer isto'), isTrue,
        what: 'ControlOrMeta+Shift+Z restaura a digitação');
  });

  // Regressão do achado F2 (Firefox): depois do Ctrl/Meta+A a reprojeção
  // remonta as páginas e o Gecko deixava o foco no <body>; e, com a seleção
  // atravessando páginas, a tecla não gerava beforeinput.
  test('Ctrl/Meta+A e digitar substitui o documento inteiro', () async {
    await s.open();
    await s.clickAfterText(_introTail);
    await keyboard().press('ControlOrMeta+a');
    await keyboard().type('Tudo novo');
    await _eventually(() => s.eval<String>('''() => document.querySelector(
            '.dq-office-page[data-page="0"] .dq-office-page-content')
            ?.textContent || \'\''''), equals('Tudo novo'),
        what: 'o documento inteiro virou o texto digitado');
    await _eventually(() => s.eval<int>('''() => document.querySelector(
            '.dq-office-pages').children.length'''), equals(1),
        what: 'sobra uma página');
    await keyboard().type(' e mais');
    await _eventually(() => s.caretBlockText(), equals('Tudo novo e mais'),
        what: 'o foco continua no editor depois da substituição');
    await keyboard().press('ControlOrMeta+z');
    await _eventually(
        () async => s.hasRunText('Documento de demonstração'), isTrue,
        what: 'desfazer devolve o documento');
  });

  /// Seleciona da penúltima linha da página 1 até o início da segunda linha
  /// da página 2 — pelo teclado (três Shift+↓ na coluna 0) ou pelo mouse
  /// (Shift+clique) —, apaga com Backspace e digita "XY". O parágrafo da
  /// junção tem de ser: texto antes da seleção + "XY" + texto depois dela.
  Future<void> crossPageDelete({required bool viaMouse}) async {
    await s.open();
    final geometry = await s.eval<Map<Object?, Object?>>('''() => {
      const linesOf = page => [...document.querySelectorAll(
          '.dq-office-page[data-page="' + page + '"] .dq-office-page-content '
          + '.dq-office-line')];
      const a = linesOf(0).at(-2), b = linesOf(1)[1];
      const canvas = document.querySelector('.dq-office-canvas');
      const c = canvas.getBoundingClientRect();
      canvas.scrollTop += a.getBoundingClientRect().top - (c.top + c.height / 3);
      const ra = a.getBoundingClientRect(), rb = b.getBoundingClientRect();
      // Texto do fragmento de bloco antes/depois do início de [line].
      const split = (line) => {
        const block = line.closest('.dq-office-block');
        const first = Number(block.querySelector('.dq-office-line')
            .getAttribute('data-char-start'));
        const at = Number(line.getAttribute('data-char-start')) - first;
        return [block.textContent.slice(0, at), block.textContent.slice(at)];
      };
      return {ax: ra.left + 1, ay: ra.top + ra.height / 2,
              bx: rb.left + 1, by: rb.top + rb.height / 2,
              prefix: split(a)[0], suffix: split(b)[1].slice(0, 24)};
    }''');
    double n(Object? v) => (v as num).toDouble();
    await s.settle();
    await s.page.mouse.click(n(geometry['ax']), n(geometry['ay']));
    if (viaMouse) {
      await keyboard().down('Shift');
      await s.page.mouse.click(n(geometry['bx']), n(geometry['by']));
      await keyboard().up('Shift');
    } else {
      for (var i = 0; i < 3; i++) {
        await keyboard().press('Shift+ArrowDown');
      }
    }
    await s.settle();
    final pagesOfSelection = await s.eval<List<Object?>>('''() => {
      const sel = getSelection();
      const page = node => (node.nodeType === Node.TEXT_NODE
          ? node.parentElement : node).closest('.dq-office-page')
          ?.getAttribute('data-page');
      return [page(sel.anchorNode), page(sel.focusNode)];
    }''');
    expect(pagesOfSelection, ['0', '1'],
        reason: 'a seleção nativa vai da página 1 à página 2');
    await keyboard().press('Backspace');
    await keyboard().type('XY');
    await _eventually(() async => (await s.caretParagraphText()) ?? '',
        startsWith('${geometry['prefix']}XY${geometry['suffix']}'),
        what: 'Backspace apagou a seleção e a digitação continua na junção');
  }

  // Regressão dos achados F2 (Firefox: sem beforeinput sobre seleção entre
  // páginas) e C1 (Chromium: Shift+↓ depois da quebra devolvia o foco à
  // página da âncora). No WebKit é o achado W2, NÃO corrigido.
  test(
      'Shift+↓ através da quebra de página: Backspace apaga e junta',
      skip: _knownBug(engine == 'webkit',
          'W2: o WebKit prende a seleção nativa ao editing host da âncora'),
      () => crossPageDelete(viaMouse: false));

  // Regressão do achado A1 (todas as engines): Shift+clique não estendia a
  // seleção para outra página — cada página é um contenteditable e a
  // extensão nativa não sai do editing host da âncora. No WebKit continua
  // valendo o W2.
  test(
      'Shift+clique através da quebra de página: Backspace apaga e junta',
      skip: _knownBug(engine == 'webkit',
          'W2: o WebKit prende a seleção nativa ao editing host da âncora'),
      () => crossPageDelete(viaMouse: true));

  test('insere tabela pela ribbon e digita nas células com Tab', () async {
    await freshParagraph();
    await s.showRibbonTab(3);
    await s.clickSelector('button[title="Tabela"]');
    await s.clickSelector('[title="3 × 3"]');
    await s.page.waitForSelector('.dq-office-table-cell',
        timeout: const Duration(seconds: 20));
    await s.settle();
    final cells = ['A1', 'B1', 'C1', 'A2', 'B2'];
    for (var i = 0; i < cells.length; i++) {
      if (i > 0) await keyboard().press('Tab');
      await keyboard().type(cells[i]);
    }
    await _eventually(
        () => s.eval<List<Object?>>('''() => [...document.querySelectorAll(
            '.dq-office-table-cell')].map(c => c.textContent.trim())'''),
        equals(['A1', 'B1', 'C1', 'A2', 'B2', '', '', '', '']),
        what: 'conteúdo das células após Tab');
    await s.screenshot('table');
  });

  test('cabeçalho: duplo clique entra, digita e duplo clique no corpo sai',
      () async {
    await s.open();
    final header = (await s.rectOf('.dq-office-header'))!;
    await s.page.mouse.dblclick(header.centerX, header.top + header.height / 2);
    await s.page.waitForSelector('.dq-office-hf-surface',
        timeout: const Duration(seconds: 10));
    await s.settle();
    final region = await s.eval<String?>('''() => document.querySelector(
        '.dq-office-hf-surface')?.getAttribute('data-dq-office-region')''');
    expect(region, 'header');

    // Caret no fim do texto do cabeçalho, digitação real.
    await s.clickAfterText(
      'Administração',
    );
    await keyboard().type(' CAB-XB');
    await _eventually(() => s.eval<String>('''() => document.querySelector(
            '.dq-office-hf-surface')?.textContent || \'\''''),
        contains('Administração CAB-XB'),
        what: 'digitação dentro do cabeçalho');

    // Sair: duplo clique no corpo, como no Word.
    final body = (await s.textRect('Documento de demonstração'))!;
    await s.page.mouse.dblclick(body.centerX, body.centerY);
    await _eventually(
        () => s.eval<int>(
            "() => document.querySelectorAll('.dq-office-hf-surface').length"),
        equals(0),
        what: 'modo cabeçalho fechado');
    await _eventually(() => s.eval<String>('''() => document.querySelector(
            '.dq-office-page .dq-office-header')?.textContent || \'\''''),
        contains('CAB-XB'),
        what: 'cabeçalho da página recomposto com a edição');

    // Rodapé: mesma coisa, só entrar e sair.
    await s.eval<void>('''() => document.querySelector('.dq-office-footer')
        .scrollIntoView({block: 'center'})''');
    await s.settle();
    final footer = (await s.rectOf('.dq-office-footer'))!;
    await s.page.mouse.dblclick(footer.centerX, footer.top + 8);
    await _eventually(() => s.eval<String?>('''() => document.querySelector(
            '.dq-office-hf-surface')?.getAttribute('data-dq-office-region')'''),
        equals('footer'),
        what: 'modo rodapé aberto');
    await keyboard().press('ControlOrMeta+End');
    await keyboard().type(' RODAPE-XB');
    await _eventually(() => s.eval<String>('''() => document.querySelector(
            '.dq-office-hf-surface')?.textContent || \'\''''),
        contains('RODAPE-XB'),
        what: 'digitação no rodapé');
    await s.screenshot('footer-editing');
  });

  test('colar HTML: formatação chega ao documento', () async {
    await freshParagraph();
    const html = '<p>antes <b>COLADO-NEGRITO</b> <i>COLADO-ITALICO</i></p>';
    const text = 'antes COLADO-NEGRITO COLADO-ITALICO';
    final path = await _paste(s, html: html, text: text);
    printOnFailure('caminho de colagem: $path');
    stdout.writeln('[cross_browser][$engine] colagem via: $path');
    await _eventually(() async => _weight(await s.runStyle('COLADO-NEGRITO')),
        greaterThanOrEqualTo(600),
        what: 'negrito colado ($path)');
    expect((await s.runStyle('COLADO-ITALICO'))?['fontStyle'], 'italic');
    expect(await s.hasRunText('antes'), isTrue);
  });

  test('composição IME (acento/CJK) é reconciliada no modelo', () async {
    await freshParagraph();
    await keyboard().type('IME:');
    await _eventually(() => s.caretBlockText(), equals('IME:'));
    final path =
        await _composeIme(s, steps: const ['に', 'にほ', 'にほん'], commit: '日本');
    stdout.writeln('[cross_browser][$engine] IME via: $path');
    await _eventually(() => s.caretBlockText(), equals('IME:日本'),
        what: 'texto composto ($path)');
    // O modelo é a fonte de verdade: a digitação seguinte continua do ponto
    // certo e o desfazer remove a composição inteira.
    await keyboard().type('!');
    await _eventually(() => s.caretBlockText(), equals('IME:日本!'),
        what: 'digitação depois da composição');
  });

  group('corpus de produção', () {
    test('ETP: abre, 19 páginas, edita e exporta DOCX e PDF', () async {
      final etp = crossBrowserEtpCorpus();
      if (!etp.existsSync()) {
        markTestSkipped('ETP ausente (${etp.path}): resources/ não versionado');
        return;
      }
      await s.open();
      await s.openDocx(etp);
      final pages = await s.settledPageCount();
      final firstPage = await s.eval<String>('''() => document.querySelector(
          '.dq-office-page[data-page="0"] .dq-office-page-content')
          ?.textContent || \'\'''');
      await s.writeJson('etp-open', {'pages': pages, 'firstPage': firstPage});
      await s.screenshot('etp-open');
      expect(pages, 19, reason: 'o ETP tem 19 páginas no Word');
      expect(firstPage, contains('ESTUDO TÉCNICO PRELIMINAR'));

      // Edição real: clique no fim de um trecho da 1ª página e digitação.
      await s.clickAfterText('ESTUDO TÉCNICO PRELIMINAR');
      await keyboard().type(' XBTOKEN');
      await s.waitForText('XBTOKEN');

      final docx = await s.exportVia('button[title="Exportar DOCX"]');
      expect(docx.failure, isNull, reason: 'download DOCX falhou');
      expect(docx.bytes, isNotEmpty);
      expect(docx.bytes.take(2), [0x50, 0x4b], reason: 'assinatura PK');
      final documentXml = ZipArchive.decodeBytes(Uint8List.fromList(docx.bytes))
          .readString('word/document.xml');
      expect(documentXml, contains('XBTOKEN'),
          reason: 'a edição está no DOCX exportado');

      final pdf = await s.exportVia('button[title^="Exportar PDF"]',
          timeout: const Duration(minutes: 5));
      expect(pdf.failure, isNull, reason: 'download PDF falhou');
      expect(pdf.bytes, isNotEmpty);
      expect(ascii.decode(pdf.bytes.take(5).toList()), '%PDF-');
      final reader = PdfReader(Uint8List.fromList(pdf.bytes));
      expect(reader.pageCount, 19, reason: 'PDF com as páginas da tela');
      stdout.writeln('[cross_browser][$engine] ETP: $pages páginas; '
          'DOCX ${docx.bytes.length} bytes (${docx.filename}); '
          'PDF ${pdf.bytes.length} bytes, ${reader.pageCount} páginas');
    }, timeout: const Timeout(Duration(minutes: 15)));

    test('TR: rolagem e seleção num documento longo sem travar', () async {
      final tr = crossBrowserTrCorpus();
      if (!tr.existsSync()) {
        markTestSkipped('TR ausente (${tr.path}): resources/ não versionado');
        return;
      }
      await s.open();
      final openWatch = Stopwatch()..start();
      await s.openDocx(tr);
      final pages =
          await s.settledPageCount(timeout: const Duration(minutes: 5));
      openWatch.stop();
      expect(pages, greaterThan(100), reason: 'TR tem ~140 páginas');

      // Rolagem com a roda do mouse real; mede quanto cada passo leva para a
      // página responder (uma avaliação JS é atendida só entre tarefas).
      final canvas = (await s.rectOf('.dq-office-canvas'))!;
      await s.page.mouse.move(canvas.centerX, canvas.centerY);
      final stepMs = <int>[];
      // Rola até ~60% do documento. O deslocamento por evento de roda varia
      // por engine (o Firefox converte o delta e rola ~1/3 do Chromium), por
      // isso o critério é a POSIÇÃO alcançada, não o número de eventos.
      final scrollHeight = await s.eval<num>(
          "() => document.querySelector('.dq-office-canvas').scrollHeight");
      num scrollTop = 0;
      for (var i = 0; i < 200 && scrollTop < scrollHeight * 0.6; i++) {
        final watch = Stopwatch()..start();
        await s.page.mouse.wheel(0, 2400);
        await s.settle();
        stepMs.add(watch.elapsedMilliseconds);
        scrollTop = await s.eval<num>(
            "() => document.querySelector('.dq-office-canvas').scrollTop");
      }
      expect(scrollTop, greaterThan(scrollHeight * 0.5),
          reason: 'a roda rolou o canvas até o meio do documento');
      final status = await s.statusPageText();

      await s.screenshot('tr-scrolled');

      // Seleção no meio do documento: clique + Shift+clique entre duas linhas
      // de corpo (fora de tabela) visíveis. Se a janela atual só mostra
      // tabela, rola mais um pouco com a roda.
      List<Object?>? para;
      for (var attempt = 0; attempt < 40 && para == null; attempt++) {
        para = await s.eval<List<Object?>?>('''() => {
          const canvas = document.querySelector('.dq-office-canvas');
          const c = canvas.getBoundingClientRect();
          // Linhas visíveis agrupadas pelo contêiner: o corpo ou UMA célula
          // (o meio do TR é uma tabela longa de requisitos; atravessar
          // células viraria seleção de células, outro cenário).
          const groups = new Map();
          for (const line of document.querySelectorAll(
              '.dq-office-page-content .dq-office-line')) {
            const b = line.getBoundingClientRect();
            if (b.width < 60 || b.top < c.top + 60 || b.bottom > c.bottom - 60 ||
                (line.textContent || '').trim().length < 10) continue;
            const key = line.closest('.dq-office-table-cell') || 'body';
            if (!groups.has(key)) groups.set(key, []);
            groups.get(key).push(line);
          }
          const pick = groups.get('body')?.length >= 2 ? groups.get('body')
              : [...groups.values()].find(g => g.length >= 3);
          if (!pick) return null;
          const a = pick[0].getBoundingClientRect();
          const b = pick[pick.length - 1].getBoundingClientRect();
          return [a.left + 2, a.top + a.height / 2,
                  b.right - 2, b.top + b.height / 2];
        }''');
        if (para == null) {
          await s.page.mouse.wheel(0, 800);
          await s.settle();
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
      expect(para, isNotNull, reason: 'há texto montado no meio do TR');
      final p = para!.map((v) => (v as num).toDouble()).toList();
      await s.page.mouse.click(p[0], p[1]);
      final selWatch = Stopwatch()..start();
      await keyboard().down('Shift');
      await s.page.mouse.click(p[2], p[3]);
      await keyboard().up('Shift');
      await s.settle();
      selWatch.stop();
      final selection = await s.nativeSelection();
      expect(selection.text.length, greaterThan(50),
          reason: 'Shift+clique estendeu a seleção');

      // Ctrl/Meta+A no documento inteiro e uma tecla de seta: não trava.
      final allWatch = Stopwatch()..start();
      await keyboard().press('ControlOrMeta+a');
      await s.settle();
      await keyboard().press('ArrowRight');
      await s.settle();
      allWatch.stop();

      stepMs.sort();
      final evidence = {
        'pages': pages,
        'openMs': openWatch.elapsedMilliseconds,
        'wheelStepMedianMs': stepMs[stepMs.length ~/ 2],
        'wheelStepMaxMs': stepMs.last,
        'statusAfterScroll': status,
        'shiftClickMs': selWatch.elapsedMilliseconds,
        'selectAllMs': allWatch.elapsedMilliseconds,
        'selectedChars': selection.text.length,
      };
      await s.writeJson('tr-scroll', evidence);
      stdout.writeln('[cross_browser][$engine] TR: ${jsonEncode(evidence)}');
      expect(stepMs.last, lessThan(5000),
          reason: 'nenhum passo de rolagem trava a página por 5 s');
      expect(allWatch.elapsedMilliseconds, lessThan(10000),
          reason: 'selecionar tudo e sair da seleção não trava');
    }, timeout: const Timeout(Duration(minutes: 20)));
  });
}

// ---------------------------------------------------------------------------
// Colagem e IME
// ---------------------------------------------------------------------------

/// Cola [html]/[text] no caret atual. Devolve o caminho usado.
///
/// 1. **Clipboard real** (Chromium): concede `clipboard-read/write`, escreve
///    um `ClipboardItem` com `text/html` + `text/plain` e pressiona
///    ControlOrMeta+V real. O `paste` nasce do browser, com o
///    `clipboardData` dele.
/// 2. **ClipboardEvent sintético** (Firefox e WebKit): o Playwright não
///    concede permissão de clipboard no Firefox (o Juggler não expõe) e, no
///    WebKit, só `clipboard-read`; além disso `navigator.clipboard.write`
///    fora de um gesto do usuário é rejeitado nas duas engines. Nesses casos
///    despachamos `new ClipboardEvent('paste', {clipboardData: dt})` com um
///    `DataTransfer` preenchido — o mesmo objeto que o handler `_paste` do
///    editor lê. O que fica sem cobertura é só a ponte SO→browser.
Future<String> _paste(CrossBrowserSession s,
    {required String html, required String text}) async {
  if (s.isChromium) {
    await s.context.grantPermissions(['clipboard-read', 'clipboard-write'],
        origin: s.baseUri.origin);
    final wrote = await s.eval<bool>('''async ([html, text]) => {
      try {
        await navigator.clipboard.write([new ClipboardItem({
          'text/html': new Blob([html], {type: 'text/html'}),
          'text/plain': new Blob([text], {type: 'text/plain'}),
        })]);
        return true;
      } catch (e) { return false; }
    }''', arg: [html, text]);
    if (wrote) {
      await s.page.keyboard.press('ControlOrMeta+v');
      await s.settle();
      if (await s.hasRunText('COLADO-NEGRITO')) return 'clipboard real';
    }
  }
  final dispatched = await s.eval<bool>('''([html, text]) => {
    const sel = getSelection();
    const node = sel?.focusNode;
    const el = node && (node.nodeType === Node.ELEMENT_NODE
        ? node : node.parentElement);
    const target = el?.closest('[contenteditable="true"]');
    if (!target) return false;
    const dt = new DataTransfer();
    dt.setData('text/html', html);
    dt.setData('text/plain', text);
    const event = new ClipboardEvent('paste', {
      clipboardData: dt, bubbles: true, cancelable: true});
    // O Firefox aceita `clipboardData` no construtor mas entrega um
    // DataTransfer VAZIO (types == []), e versões do WebKit o ignoram:
    // define o nosso na instância, que é o que o handler lê.
    Object.defineProperty(event, 'clipboardData', {value: dt});
    target.dispatchEvent(event);
    return true;
  }''', arg: [html, text]);
  if (!dispatched) throw StateError('sem superfície editável com foco');
  return 'ClipboardEvent sintético';
}

/// Simula uma composição IME e confirma [commit].
///
/// * Chromium: `Input.imeSetComposition` + `Input.insertText` via CDP — o
///   browser gera `compositionstart/update/end` e `beforeinput`
///   (`insertCompositionText`) confiáveis e escreve o candidato no DOM, como
///   um IME de verdade.
/// * Firefox/WebKit: nem o Juggler nem o protocolo WebKit do Playwright têm
///   comando de composição. A simulação despacha `compositionstart`, muta o
///   nó de texto como o IME faria (o editor deixa o browser escrever durante
///   a composição), `compositionupdate` e `compositionend` — exercitando o
///   reconciliador da view, que é o código do editor envolvido.
Future<String> _composeIme(CrossBrowserSession s,
    {required List<String> steps, required String commit}) async {
  if (s.isChromium) {
    final cdp = await s.context.newCDPSession(s.page);
    try {
      for (final step in steps) {
        await cdp.send('Input.imeSetComposition', {
          'text': step,
          'selectionStart': step.length,
          'selectionEnd': step.length,
        });
      }
      await cdp.send('Input.insertText', {'text': commit});
    } finally {
      await cdp.detach();
    }
    await s.settle();
    return 'CDP Input.imeSetComposition';
  }
  await s.eval<void>('''([steps, commit]) => {
    const sel = getSelection();
    let node = sel.focusNode;
    let offset = sel.focusOffset;
    const host = (node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement)
        .closest('[contenteditable="true"]');
    host.dispatchEvent(new CompositionEvent('compositionstart',
        {bubbles: true, data: ''}));
    // O IME escreve num nó de texto no caret; cria um se o caret estiver
    // num elemento (bloco vazio ou fronteira de run).
    if (node.nodeType !== Node.TEXT_NODE) {
      const text = document.createTextNode('');
      const ref = node.childNodes[offset] || null;
      node.insertBefore(text, ref);
      node = text;
      offset = 0;
    }
    const start = offset;
    let current = '';
    for (const step of [...steps, commit]) {
      node.replaceData(start, current.length, step);
      current = step;
      const range = document.createRange();
      range.setStart(node, start + step.length);
      range.collapse(true);
      sel.removeAllRanges();
      sel.addRange(range);
      host.dispatchEvent(new CompositionEvent('compositionupdate',
          {bubbles: true, data: step}));
    }
    host.dispatchEvent(new CompositionEvent('compositionend',
        {bubbles: true, data: commit}));
  }''', arg: [steps, commit]);
  await s.settle();
  return 'CompositionEvent sintético + mutação DOM';
}

// ---------------------------------------------------------------------------

int _weight(Map<String, Object?>? style) =>
    int.tryParse('${style?['fontWeight']}') ??
    ('${style?['fontWeight']}' == 'bold' ? 700 : 400);

/// Repete [probe] até casar com [matcher] (ou estoura [timeout]) e então faz
/// o `expect` — a projeção é assíncrona (rAF), então ler uma vez só é flaky.
Future<void> _eventually<T>(
  Future<T> Function() probe,
  Matcher matcher, {
  String? what,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final deadline = DateTime.now().add(timeout);
  late T value;
  while (true) {
    value = await probe();
    if (matcher.matches(value, {})) return;
    if (DateTime.now().isAfter(deadline)) break;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  expect(value, matcher, reason: what);
}
