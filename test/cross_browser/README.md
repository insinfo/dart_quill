# Suíte cross-browser do editor Word (Chromium · Firefox · WebKit)

Testes ponta a ponta do editor paginado (`OfficeWordEditor`, exemplo
`example/office_editor`) nas **três** engines, com o pacote
[`playwright`](https://pub.dev/packages/playwright) 0.1.1 — port nativo em Dart
do Playwright (CDP no Chromium, Juggler no Firefox, protocolo do Playwright no
WebKit; sem Node). Até esta suíte só o Chromium tinha sido validado
(`test/e2e`, Puppeteer).

Toda interação é **entrada real do protocolo** (`page.keyboard`,
`page.mouse`, file chooser, download). As únicas simulações por script são a
colagem e a composição IME fora do Chromium — ver [Limitações](#limitações-do-playwright-dart-e-das-engines).

| Arquivo | Papel |
| --- | --- |
| `office_editor_cross_browser_test.dart` | os cenários, um `group` por engine |
| `support/cross_browser_app.dart` | build dart2js, servidor estático, sessão Playwright por engine, utilidades (cliques por geometria de texto, leitura da seleção, download real, etc.) |

## Instalar os browsers

Do diretório raiz do repositório (o `playwright` é dev_dependency):

```bash
dart pub get
dart run playwright install chromium firefox webkit
dart run playwright list        # confere o que está instalado
```

Os binários vão para o cache do Playwright (`~/Library/Caches/ms-playwright`
no macOS, `~/.cache/ms-playwright` no Linux, `%LOCALAPPDATA%\ms-playwright`
no Windows). O `playwright_core` 0.1.1 espera as revisões chromium-1234
(Chrome for Testing 151), firefox-1535 (Firefox 152) e webkit-2364
(WebKit 26.6). No Linux o WebKit/Firefox ainda pedem as libs do sistema
(o port Dart não tem `install-deps`: instale os pacotes da distribuição, ou
use `npx playwright install-deps` uma vez).

## Rodar

```bash
# as três engines, em série (uma engine por vez)
DQ_BROWSERS=chromium,firefox,webkit dart test test/cross_browser -j 1 -r expanded

# uma engine só
DQ_BROWSERS=webkit dart test test/cross_browser -j 1

# um cenário só
DQ_BROWSERS=firefox dart test test/cross_browser -j 1 -n "ArrowUp/ArrowDown"
```

O primeiro passo compila o exemplo com `dart compile js` (~20 s) para
`build/cross_browser/app/` — sem `build_runner`, para não disputar
`.dart_tool/build` com as suítes Puppeteer. A recompilação só acontece quando
algum `.dart` de `lib/` ou de `example/office_editor/web/` é mais novo que o
`main.dart.js`. A suíte completa leva ~70 s nas três engines.

| Variável | Efeito |
| --- | --- |
| `DQ_BROWSERS` | engines, separadas por vírgula: `chromium` (`chrome`), `firefox`, `webkit` (`safari`). Padrão: as três |
| `DQ_HEADED=1` | abre janelas visíveis |
| `DQ_REBUILD=1` | força a recompilação dart2js |
| `DQ_DART2JS_OPT` | nível do dart2js (padrão `-O2`) |
| `DQ_RESOURCES` | diretório com os DOCX de produção. Sem ela, procura `resources/` no diretório atual e nos ACIMA dele (um worktree em `.claude/worktrees/*` usa o `resources/` do checkout principal) |
| `DQ_LOCK_PORT` | porta da trava de sessão (padrão 45873, a MESMA das suítes Puppeteer de `test/e2e`: uma suíte de browser espera a outra terminar). `0` desliga |
| `DQ_RUN_KNOWN_BUGS=1` | executa também os cenários pulados por bug conhecido não corrigido (W2) |

Artefatos (screenshots, downloads DOCX/PDF, JSON de evidência, erros de
console) ficam em `build/cross_browser/artifacts/`, prefixados pela engine.

Sem os DOCX de `resources/` (não versionados) os cenários de corpus são
pulados com `markTestSkipped`.

Cada cenário falha se aparecer **qualquer** erro novo de console,
`pageerror` ou resposta HTTP ≥ 400. A exceção são os 404 de `fonts/*`: o
loader de fontes do exemplo sonda `fonts/<Família>-<Variante>.ttf|otf` e trata
404 como "não tenho" (comportamento documentado em
`example/office_editor/web/main.dart`).

## Matriz de resultados

macOS 27 (arm64), Dart 3.6.2, Chrome for Testing 151 / Firefox 152 / WebKit
26.6, headless. Rodada final: **55 passam, 5 pulados, 0 falhas**.

Legenda: ✅ passa · ✅¹ passa depois de correção feita nesta entrega (falhava
antes) · ⏭ pulado (motivo na coluna) · ❌ falha conhecida.

| Cenário | Chromium | Firefox | WebKit |
| --- | :-: | :-: | :-: |
| monta o editor sem erros de console | ✅ | ✅ | ✅ |
| acentos via `keyboard.type` e via `insertText` (á é ç ã õ Á É Ç Ã Õ ü) | ✅ | ✅ | ✅ |
| Enter, Backspace, Delete e setas (←→↑↓) | ✅ | ✅¹ F1 | ✅ |
| Shift+setas estendem a seleção; digitar substitui | ✅ | ✅ | ✅ |
| Home/End (Shift+Home) | ⏭ M1 | ⏭ M1 | ⏭ M1 |
| Cmd+←/→ (início/fim de linha no macOS) | ✅ | ✅ | ✅ |
| duplo clique seleciona a palavra | ✅ | ✅ | ✅ |
| duplo clique na borda do parágrafo não atravessa | ✅ | ✅ | ✅¹ W1 |
| ArrowUp/ArrowDown percorrem as linhas mantendo a coluna | ✅ | ✅¹ F1 | ✅ |
| Ctrl/Meta+B/I/U + desfazer/refazer (Z, Y, Shift+Z) | ✅ | ✅ | ✅¹ W1 |
| desfazer/refazer digitação | ✅ | ✅ | ✅ |
| Ctrl/Meta+A e digitar substitui o documento | ✅ | ✅¹ F2 | ✅ |
| Shift+↓ através da quebra de página + Backspace | ✅¹ C1 | ✅¹ F1/F2 | ⏭ ❌ W2 |
| Shift+clique através da quebra de página + Backspace | ✅¹ A1 | ✅¹ A1 | ⏭ ❌ W2 |
| tabela pela ribbon (Inserir → Tabela → 3×3) + Tab entre células | ✅ | ✅ | ✅ |
| cabeçalho/rodapé: duplo clique entra, digita, duplo clique sai | ✅ | ✅ | ✅ |
| colar HTML (negrito/itálico preservados) | ✅ clipboard real | ✅ evento sintético | ✅ evento sintético |
| composição IME (に → にほ → にほん → 日本) | ✅ CDP real | ✅ simulada | ✅ simulada |
| ETP real: abre pelo input de arquivo, 19 páginas, texto da 1ª página, edita, exporta DOCX (PK + edição no `document.xml`) e PDF (`%PDF-`, 19 páginas) por download real | ✅ | ✅ | ✅ |
| TR real (140 páginas): rolagem com roda até ~60 %, Shift+clique, Ctrl/Meta+A, sem travar | ✅ | ✅ | ✅ |

Medidas do TR (rodada final):

| | Chromium | Firefox | WebKit |
| --- | --: | --: | --: |
| abrir + paginar 140 páginas | 3,6 s | 4,8 s | 3,5 s |
| passo de rolagem (mediana / máx.) | 49 / 57 ms | 47 / 62 ms | 77 / 96 ms |
| Shift+clique | 76 ms | 164 ms | 165 ms |
| Ctrl/Meta+A + seta | 149 ms | 182 ms | 231 ms |

Exportação do ETP editado, idêntica nas três engines: DOCX de 187 788 bytes
e PDF de 93 317 bytes com 19 páginas.

Os downloads do ETP são o arquivo que o browser de fato baixou (evento
`download` do Playwright), não o Blob interceptado: confirma que o
`revokeObjectURL` no `Timer.run` de `html_dom.dart` não corta o download em
nenhuma das três engines.

## Achados

Todos reproduzidos com entrada real nas engines e cobertos por cenário da
suíte. Conferido rodando a suíte inteira (`DQ_RUN_KNOWN_BUGS=1`) com o
`editor_view.dart` de `HEAD`: falham exatamente os 11 cenários marcados ✅¹ e
⏭ ❌ na matriz, e nenhum outro.

### Corrigidos (todos em `lib/src/document_engine/view/editor_view.dart`)

**F1 — Firefox: ArrowUp/ArrowDown não navegam entre linhas.** Cada
`.dq-office-line` é `position:absolute` (renderer), e a busca de linha do
Gecko não atravessa caixas posicionadas. Reprodução: clique no meio da 1ª
linha do "Parágrafo 2 da seção 1" e ArrowDown → o caret vai para o
CONTÊINER `div.dq-office-page-content` (offset 18, entre blocos); o próximo
ArrowDown pula para o "Parágrafo 16"; ArrowUp não se move ou vai para o
offset 0 da página. Shift+↓ não seleciona nada. Chromium e WebKit fazem o
certo. Correção: no Gecko (`_gecko`, por `userAgent`), `_handlePageArrow`
resolve também a seta vertical DENTRO da página, com a mesma geometria que já
usava para cruzar páginas (linha mais próxima acima/abaixo, caractere mais
perto do x). Ganhou coluna-alvo (`_verticalGoal`), invalidada por edição,
zoom ou relayout — sem ela, passar por uma linha curta deslocava a coluna.
Também vale com texto selecionado e sem Shift (colapsa e move).

**F2 — Firefox: Ctrl/Meta+A seguido de digitação não faz nada.** Duas causas:
(a) o selectAll muda a janela de páginas e a reprojeção remonta as páginas,
removendo a superfície que tinha o foco; o Chromium/WebKit devolvem o foco ao
editing host quando a seleção é escrita, o Gecko deixa no `<body>` →
`_restoreLostFocus` (em `dispatch`) refoca a MESMA página, só quando o foco
não foi para lugar nenhum; (b) com a seleção atravessando superfícies
editáveis (páginas), o Gecko não dispara `beforeinput` para tecla
imprimível, Backspace, Delete e Enter (o `keypress` acontece e nada muda) →
`_handleGeckoCrossSurfaceEdit` transforma a tecla na mesma transação do
`beforeinput`. Vale para Ctrl+A, Shift+↓ e Shift+clique através da quebra.

**W1 — WebKit: duplo clique seleciona através de parágrafos.** A busca de
palavra do WebKit não vê fronteira entre os blocos `position:absolute`.
Reprodução: parágrafo "…a tela mostra." seguido de "alfa beta gama" e
"delta": duplo clique em "alfa" seleciona `mostra.alfa` (o UAX #29 junta
letras em volta do ponto); em "gama" seleciona `gamadelta1` (até o "1" do
título seguinte). Consequência: Ctrl+B "no alfa" punha negrito no fim do
parágrafo anterior. Correção: `_handleDoubleClick` recorta a seleção nativa
ao textblock do ponto clicado e às `hardBreak` em volta dele (no
Chromium/Firefox a seleção já está dentro do bloco e nada muda).

**C1 — Chromium (e WebKit): Shift+↓ depois da quebra de página encolhe a
seleção.** A view já cruzava a fronteira (`_handlePageArrow`), mas a
Shift+seta seguinte, dentro da página nova, ficava com o browser, que limita
a extensão ao editing host da ÂNCORA: o foco voltava para o fim da página
anterior. Reprodução (Chromium): penúltima linha da página 1, três Shift+↓,
Backspace → só o resto da página 1 é apagado. Correção: com a âncora em outra
página (`spansPages`, a mesma regra que `_handleWordArrow` já tinha), a view
resolve a seta.

**A1 — todas as engines: Shift+clique em outra página não estende a
seleção.** Chromium/WebKit param no fim da página da âncora; o Firefox
recomeça a seleção na página clicada. Correção: o `pointerdown` guarda a
âncora do modelo e `_handleMouseUp` aplica a seleção âncora → ponto clicado
quando as páginas diferem (Chromium e Firefox aceitam a seleção entre hosts
escrita por script; WebKit não, ver W2).

Validação das correções: `dart test test/unit/document_engine` (672 testes)
e `dart test -p chrome test/browser/office_word_ux_regressions_test.dart
test/browser/office_editor_view_test.dart` passam. A única falha em
`test/browser/office_example_flow_test.dart` ("a barra de ferramentas usa os
comandos nomeados") é pré-existente: falha igual com o `editor_view.dart` de
`HEAD`.

### Não corrigidos

**W2 — WebKit: nenhuma seleção nativa atravessa páginas.** O WebKit prende
toda seleção ao editing host da âncora, inclusive a escrita por script:
`getSelection().setBaseAndExtent(textoPág1, 2, textoPág2, 3)` resulta em foco
no FIM da página 1 (Chromium e Firefox mantêm a página 2). Como cada página é
um `contenteditable` próprio (`lib/src/document_engine/layout/dom_renderer.dart:185`),
o `selectionchange` seguinte devolve ao modelo a seleção encolhida
(`syncSelectionFromDom`, `editor_view.dart:348`). Reprodução: penúltima linha
da página 1, três Shift+↓ (ou Shift+clique na página 2), Backspace + "XY" → só
o fim da página 1 é apagado. Cenários: os dois "através da quebra de página"
(pulados no WebKit; `DQ_RUN_KNOWN_BUGS=1` os executa). Hipótese de correção:
ou um único editing host para todas as páginas (mudança de arquitetura no
renderer), ou seleção autoritativa do MODELO quando ela atravessa páginas —
`syncSelectionFromDom` ignorando a versão encolhida, edição pelo modelo (como
`_handleGeckoCrossSurfaceEdit`) e um realce desenhado pela própria view, já que
o realce nativo mostraria só a parte da página da âncora (apagar texto que o
usuário não vê selecionado seria pior que o bug). Grande demais para esta
entrega. O Ctrl/Meta+A no WebKit funciona (cenário passa).

**M1 — macOS: Home/End não movem o caret (observação, não bug).** No Mac o
Playwright envia Home/End com os comandos Cocoa `scrollToBeginningOfDocument:`
/`scrollToEndOfDocument:` (convenção do macOS: rolam o documento). Observado:
WebKit e Firefox não movem o caret com nenhum dos dois; o Chromium move com
Home e ignora End. O equivalente Mac (Cmd+←/→) passa nas três engines; o
cenário Home/End é pulado só no macOS e roda no Linux/Windows. Se o produto
quiser o comportamento do Word para Mac (Home/End = início/fim de linha), a
view teria de tratar as teclas — decisão de produto, não compatibilidade.

**Cabeçalho/rodapé e caixas de texto no Firefox (não verificado):** a
correção F1 depende do índice de página da projeção do corpo
(`_positions.pageIndexOf`); dentro da superfície do cabeçalho/rodapé e das
caixas de texto a seta vertical continua nativa e, com várias linhas, deve
ter o mesmo defeito do F1. O cenário de cabeçalho cobre digitação, não setas.

## Limitações do Playwright Dart e das engines

Separadas dos bugs do editor: nada aqui é defeito do `dart_quill`.

- **Clipboard:** permissões de clipboard só existem no Chromium
  (`clipboard-read`/`clipboard-write`); o Juggler (Firefox) não expõe nenhuma
  e o WebKit só `clipboard-read` — igual ao Playwright upstream.
  `navigator.clipboard.write` fora de gesto do usuário é rejeitado no
  Firefox/WebKit. Por isso: Chromium cola de verdade (ClipboardItem +
  Ctrl/Meta+V real, `paste` gerado pelo browser); Firefox/WebKit recebem um
  `ClipboardEvent('paste')` sintético. No Firefox o `clipboardData` passado ao
  construtor chega VAZIO (`types == []`), então o harness define o
  `DataTransfer` na instância (`Object.defineProperty`). Fica sem cobertura só
  a ponte SO → browser. O headless do Chromium usa clipboard próprio: a
  suíte não toca o clipboard do sistema (conferido com `pbpaste` antes/depois).
- **IME:** só o Chromium tem composição pelo protocolo
  (`Input.imeSetComposition` via `context.newCDPSession`), que gera
  `compositionstart/update/end` e `beforeinput` confiáveis. Nem o Juggler nem
  o protocolo WebKit do Playwright têm comando de composição (nem no
  upstream). No Firefox/WebKit a suíte simula: `compositionstart`, mutação do
  nó de texto como o IME faria (o editor deixa o browser escrever durante a
  composição), `compositionupdate` e `compositionend` — exercita o
  reconciliador (`reconciler.dart`) na engine, mas não a máquina de IME do
  browser. **Composição IME real no Safari/Firefox continua não certificada**
  (teclas mortas do ABNT2 no macOS também passam por composição).
- **Teclado:** `keyboard.type` digita por `insertText` os caracteres fora do
  layout US (á, ç…) — cobre o resultado de uma tecla morta, não a sequência
  de teclas. No macOS o Playwright aplica os comandos de edição Cocoa (ver
  M1).
- **Roda do mouse:** o mesmo `mouse.wheel(0, 2400)` rola ~2400 px no
  Chromium/WebKit e ~675 px no Firefox; o cenário do TR mede posição
  alcançada, não número de eventos.
- **API:** desde o `playwright` 0.2.0 o timeout do Playwright é
  `PlaywrightTimeoutException` (implementa o `TimeoutException` de
  `dart:async`, que o pacote reexporta) — os dois imports convivem sem
  `hide`. `Keyboard`, `Mouse` e `Touchscreen` são exportados desde a 0.1.2.
- Nenhum travamento, crash de browser ou falha de download/file chooser do
  Playwright Dart foi observado nas três engines.
