# Guia de estilo — ícones estilo Word do dart_quill

Tudo aqui está implementado em `tool/build_word_icons.dart`. Este guia
explica as decisões, para que um modelo de linguagem (ou uma pessoa)
desenhe ícones novos que não se distingam dos existentes.

## 1. Grade e nitidez

- Tela **20×20** (`viewBox="0 0 20 20"`). Área útil ~**2..18**; deixe ao
  menos 1,5 px de respiro. Exceção: `paste` em **28×28** (único botão
  grande da ribbon, desenhado em 28 px no CSS do editor).
- Atributos herdados do `<svg>` raiz: `fill="none"`,
  `stroke-linecap="round"`, `stroke-linejoin="round"`. O traço padrão tem
  **1 px**.
- Um traço de 1 px centrado numa coordenada inteira ocupa duas meias
  colunas de pixel e vira uma faixa cinza de 2 px. Por isso:

| Elemento | Regra | Exemplo bom | Exemplo ruim |
|---|---|---|---|
| Linha horizontal/vertical de 1 px (`hl`, `vl`) | eixo em **x.5** | `hl(8.5, 3, 17)` | `hl(8, 3, 17)` |
| `rect` com contorno de 1 px | `x`,`y` em x.5; `w`,`h` inteiros | `rect(2.5, 3.5, 15, 13)` | `rect(3, 3, 14, 14)` |
| `rect` com contorno de 2 px | `x`,`y` inteiros | `rect(3, 3, 14, 14, sw: 2)` | — |
| `rect` só preenchido | **todas** as bordas inteiras | `rect(9, 13, 2, 2, s: null, …)` | `rect(9, 13.5, 2, 2, …)` |
| Diagonal, arco, círculo | livre | `p('M7.5 12.5 13.5 3')` | — |

- Centro óptico: com bordas em x.5 o centro natural cai em 10 ou 10.5; um
  desvio de meio pixel é aceitável, um borrão não. Quando o centro não
  fecha, mude a largura do objeto em 1 px (ex.: tabela 2.5..16.5 para o
  divisor cair em 9.5) em vez de pôr a linha em coordenada inteira.
- `scripts/validate_icons.py --strict` verifica `hl`/`vl` e `rect`
  automaticamente. Caminhos livres (`p`) com trechos retos não são
  verificados: alinhe-os você mesmo.

## 2. Paleta

Só estas constantes (o validador lê a lista do gerador):

| Constante | Hex | Uso |
|---|---|---|
| `ink` | `#424242` | contorno principal, letras grandes |
| `ink2` | `#8A8A8A` | linhas de "texto" dentro de páginas, quebra de texto |
| `dot` | `#A6A6A6` | pontilhado (bordas não aplicadas, divisores fracos) |
| `white` | `#FFFFFF` | corpo de páginas, folhas, janelas |
| `blue` | `#0F6CBD` | acento principal: setas, marcadores, faixas, seleção |
| `blueMid` | `#479EF5` | montanha das imagens, barras secundárias |
| `blueFill` | `#CFE4FA` | preenchimento claro do objeto "ativo" |
| `orange` / `orangeFill` | `#E07A00` / `#FFD898` | prancheta do Colar, cerdas do pincel |
| `red` / `redFill` | `#D13438` / `#F7B9BD` | excluir, erro, cor da fonte, linha marcada |
| `green` | `#107C41` | inserir (+), confirmar (✓), atualizar |
| `yellow` / `yellowDark` | `#FFC83D` / `#C98F00` | realce, pasta, sol, aviso |
| `gray` | `#9E9E9E` | virola do pincel, tampa do marca-texto |
| `blueSoft` | `#9CC8F0` | marca-d'água |
| `greenMid` | `#5CB85C` | caixas secundárias do SmartArt |
| `blueGlow` | `#B4D6FA` | brilho atrás do "A" de efeitos de texto |
| `bluePale` | `#E5F1FB` | imagem atrás do texto |
| `shadow` | `#C8C8C8` | sombra de imagem |
| `checker` | `#E0E0E0` | quadriculado de transparência |
| `yellowPale` | `#FFE08A` | frente da pasta aberta |
| `rulerFill` | `#FFF4CE` | corpo da régua |
| `purple` | `#8764B8` | fatia da roda de cores |

Regra de cor: **um acento por ícone**. O corpo fica em `ink` + `white`; o
acento marca a ação (o "+" verde de inserir, a linha azul que se move, o
"×" vermelho de excluir). Ícones com várias cores são exceção e têm
motivo: roda de cores, esquemas de cores, gráficos, SmartArt, bibliografia.

## 3. Primitivas do gerador

| Função | Desenha |
|---|---|
| `p(d, {s, f, w, dash, extra})` | `<path>` com contorno `s` e/ou preenchimento `f` |
| `fl(d, color)` | `<path>` só preenchido |
| `rect(x, y, w, h, {s, f, rx, sw, dash})` | retângulo |
| `circle(cx, cy, r, {s, f, sw})` | círculo |
| `hl(y, x0, x1, {c, dash})` / `vl(x, y0, y1, …)` | linha reta de 1 px com ponta reta (use para tudo que é horizontal/vertical) |
| `g(body, transform)` | grupo transformado (espelhar com `matrix(-1 0 0 1 20 0)`, girar) |
| `page(x0, y0, x1, y1, {fold, fill})` | página com canto dobrado |
| `sheet(x0, y0, x1, y1, {fill})` | folha sem dobra, cantos arredondados |
| `window(x0, y0, x1, y1, {bar})` | janela com barra de título |
| `picture(x0, y0, x1, y1, {sun})` | moldura de imagem com montanha (e sol) |
| `glyphA(x0, y0, x1, y1, {c, w, bar})` | letra "A" em traço |
| `px(text, x, y, color)` | texto na fonte de pixel 3×5 (A B C D F L P T Z 0 1 2 3 %) |
| `bitmap(rows, x, y, color)` | bitmap livre (`'1'` = pixel) — para glifos maiores, como o "ab" do tachado |
| `badgePlus` / `badgeX` / `badgeCheck(cx, cy)` | selo redondo de 7 px no canto (use `14.5, 14.5`) |
| `pencil({dx, dy, body})` | lápis a 45°, ponta em (8.5+dx, 17.5+dy) |
| `gear(cx, cy, {ro, ri, teeth, hole})` | engrenagem |
| `star(cx, cy, ro, ri, {points})` | estrela |
| `person(cx, top)` | pessoa (cabeça e ombros) |
| `bookOpen()`, `eye(cy)`, `globe(cx, cy, r)`, `envelope(…)`, `folder({open})`, `refresh({c})` | objetos recorrentes |
| `tableInsert(where)` / `tableDelete(what)` | tabela 3×3 com linha/coluna destacada |

Para ampliar a fonte de pixel, acrescente a letra em `pxFont` como 5
linhas de 3 caracteres (`'1'` aceso, `'.'` apagado).

## 4. Receitas por família

- **Documento/página** (`blankpage`, `footnote`, `accept`): `page` ou
  `sheet` em 4.5..15.5 × 2.5..17.5; linhas de texto internas com
  `hl(y, 6.5, 13.5, c: ink2)` a cada 2–3 px; ação no canto com selo.
- **Ação sobre um objeto** (`new`, `delete-row`, `finish-merge`): objeto
  em ~2.5..13.5 e selo em `14.5, 14.5` (verde +, vermelho ×, verde ✓).
- **Parágrafo** (`align-*`, `spacing-*`, `indent-*`): 4 linhas em y = 4.5,
  8.5, 12.5, 16.5, de 3 a 17; linha curta termina em 12 (esquerda) ou começa
  em 8 (direita); a seta do movimento em `blue`.
- **Tabela** (`inserttable`, `insert-row-above`): grade 2.5..17.5 com
  divisores em 7.5/12.5; cabeçalho em `blue` (inserir tabela) ou a
  linha/coluna nova em `blueFill`.
- **Bordas** (`border-*`): grade 3.5..17.5 com o meio em 10.5; tudo
  pontilhado em `dot` (`dash '1 1'`), as bordas aplicadas em `ink` por cima.
- **Quebra de texto** (`wrap-*`): imagem 6×8 em `blueFill` no centro; linhas
  `ink2` em y = 3.5, 6.5, 9.5, 12.5, 15.5 cortadas conforme o modo.
- **Organizar** (`arrange-*`): quadrados brancos com contorno `ink`; o objeto
  selecionado em `blueFill` com contorno `blue`; a ordem de desenho define
  quem fica na frente.
- **Letras** (`bold`, `italic`, `underline`): glifos grandes (12 px de
  altura) preenchidos ou em traço de 1,5–1,6 px; N/I/S como no Word PT-BR.
- **Janelas e modos de exibição** (`new-window`, `split`): `window` com barra
  azul; dois painéis lado a lado com 1 px de folga.

## 5. Anatomia de um ícone

`accept` (aceitar alteração):

```dart
'accept': i20(page(3.5, 2.5, 13.5, 16.5) +            // página 10×14, dobra de 3
    hl(7.5, 5.5, 11.5, c: ink2) +                      // linha de texto (y em x.5)
    hl(10.5, 5.5, 9.5, c: ink2) +                      // linha curta
    badgeCheck(14.5, 14.5)),                           // ação: ✓ verde no canto
```

Página branca com contorno `ink`, texto em `ink2`, uma única cor de acento
(o verde do selo) e todas as retas em x.5.

## 6. Checklist antes de entregar

- [ ] Validador `--strict` sem erros nem avisos.
- [ ] Folha 4x revisada: nada borrado, peso igual ao dos vizinhos.
- [ ] Um acento de cor (ou exceção justificada).
- [ ] Nome kebab-case, no mapa certo (`icons` × `extended`).
- [ ] `dart analyze tool/build_word_icons.dart` limpo.
- [ ] `.cdr` regenerado (`scripts/export_cdr.sh`) se a folha mudou.
