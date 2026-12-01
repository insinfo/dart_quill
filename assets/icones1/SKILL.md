---
name: word-icons
description: Constrói, reconstrói, corrige ou estende a família de ícones SVG coloridos "estilo Word" da ribbon do OfficeWordEditor do dart_quill (assets/word_icons). Use quando pedirem um ícone novo para o editor avançado, ajuste de um ícone existente, regeneração do conjunto, exportação para CorelDRAW/TraceDraw (.cdr) ou revisão de nitidez dos ícones.
---

# word-icons — ícones SVG estilo Word do dart_quill

Família de ícones **originais**, desenhados em código, na linguagem visual
da ribbon do Word (Fluent): contorno grafite de 1 px, acentos de cor,
preenchimentos claros, nítidos em 20 px. Hoje: **301 ícones** — 119 que o
editor já usa e 182 da família estendida (recursos do Word que o editor
avançado ainda não tem).

A **fonte da verdade é o gerador** `tool/build_word_icons.dart`. Os SVGs,
o CSS, a folha e o `.cdr` são saídas: nunca edite um SVG à mão — ele será
sobrescrito na próxima geração.

## Mapa da pasta

| Caminho | O que é |
|---|---|
| `SKILL.md` | Este fluxo de trabalho. |
| `README.md` | Resumo para pessoas. |
| `svg/<nome>.svg` | Um ícone por arquivo (saída). |
| `word_icons.css` | Classes `dq-icon-<nome>` coloridas; substituto direto de `lib/assets/office_word_icons.css` (saída). |
| `word_icons_sheet.svg` / `.cdr` | Todos numa folha, um grupo por nome, para CorelDRAW/TraceDraw (saída). |
| `manifest.json` | Inventário: nome, tamanho, conjunto `editor`/`extended` (saída). |
| `preview.html` | Folha de conferência no navegador (saída). |
| `scripts/build.sh` | Ciclo completo: gerar → validar → `.cdr` → folhas de revisão. |
| `scripts/validate_icons.py` | Regras de grade, nitidez, paleta e cobertura. |
| `scripts/render_review.sh` | Render 1x (VectorCraft) ampliado 4x sem suavizar, em folhas rotuladas. |
| `scripts/export_cdr.sh` | `.svg` → `.cdr` com o `tracedraw-cli`, checagem e ida e volta. |
| `references/style-guide.md` | Paleta, grade, primitivas do gerador e receitas por família. |
| `references/tools-comparison.md` | Análise comparativa das ferramentas (o porquê das escolhas). |

## Fluxo para criar ou mudar um ícone

1. **Leia antes de desenhar.** `references/style-guide.md` (regras e
   primitivas) e, no gerador, um ícone parecido com o que você vai fazer —
   reaproveite a receita dele.
2. **Escolha o nome.** Kebab-case, em inglês, no estilo dos existentes
   (`insert-row-above`, `spacing-after`). Se o editor já referencia o nome
   em `lib/assets/office_word_icons.css`, ele vai no mapa `icons`; se é um
   recurso ainda inexistente, vai no mapa `extended`. Um nome só pode
   existir em um dos dois (o gerador recusa repetidos).
3. **Desenhe no gerador**, compondo primitivas (`hl`, `vl`, `rect`, `p`,
   `page`, `sheet`, `px`, `badgeX`…) numa grade 20×20. Cores só pelas
   constantes da paleta; se faltar uma, crie a constante no topo do arquivo
   (com comentário do uso) — o validador lê a paleta de lá.
4. **Gere e valide:**
   ```bash
   dart run tool/build_word_icons.dart
   python3 assets/word_icons/scripts/validate_icons.py --strict
   ```
   Corrija **todo** erro e aviso. O validador pega o que o olho não pega
   numa folha reduzida: linha de 1 px em coordenada inteira (vira 2 px
   cinza), retângulo com borda em meio pixel, cor fora da paleta.
5. **Olhe o resultado em 1x.** Os ícones vivem em 20 px; julgue nesse
   tamanho:
   ```bash
   sh assets/word_icons/scripts/render_review.sh nome-do-icone outro-icone
   ```
   Abra cada `sheet_*.png` que o script listar (ferramenta de leitura de
   imagem) e compare com os vizinhos da mesma família: peso do traço,
   margens, quantidade de cor. Itere até ficar limpo.
6. **Feche o ciclo** (gera tudo, valida, exporta `.cdr`, refaz as folhas):
   ```bash
   sh assets/word_icons/scripts/build.sh
   ```
7. **Rode `dart analyze tool/build_word_icons.dart`** — o CI analisa a raiz.

## Regras de desenho (resumo — detalhes no style-guide)

- **Grade 20×20**, área útil ~2..18. Só o "Colar" grande usa 28×28.
- **Nitidez:** traço de 1 px horizontal/vertical em coordenada **x.5**;
  retângulo com contorno de 1 px em x.5 com largura/altura inteiras;
  retângulo só preenchido com bordas **inteiras**. Diagonais e curvas
  são livres (o antisserrilhado é esperado nelas).
- **Texto miúdo** (ABC, 123, PDF, ALT, dígitos de lista) só com a fonte de
  pixel 3×5 (`px`/`bitmap`). Glifo vetorial de 5 px vira borrão.
- **Letras grandes:** português, como o Word PT-BR — Negrito **N**,
  Itálico **I**, Sublinhado **S**.
- **Cor com parcimônia:** contorno `ink`; um acento por ícone (azul na
  maioria; laranja para colar/pincel; vermelho para excluir/erro/cor da
  fonte; verde para inserir/confirmar; amarelo para realce/pasta).
- **Sem** `<text>`, `<image>`, `<style>`, `<script>`, href externo.
- **Originalidade:** desenhe a partir de primitivas. Não copie caminhos de
  arquivos da Microsoft, do Fluent UI System Icons, do ONLYOFFICE nem de
  outro conjunto, e não vetorize capturas de tela do Word (nem com o
  Vector01/Trace Bitmap): além do problema de licença, o traço vetorizado
  de um bitmap de 20 px nunca fica alinhado ao pixel.

## Ferramentas e armadilhas conhecidas

Detalhes e notas na `references/tools-comparison.md`. O essencial:

| Tarefa | Use | Não use |
|---|---|---|
| Desenhar | Código no gerador Dart | Aplicativo gráfico (não garante x.5) |
| Renderizar SVG → PNG | `vectorcraft-cli convert x.svg x.png --ppi 72` | `magick x.svg` — **descarta os contornos** |
| Ampliar/montar folhas | `magick … -filter point -resize 400%`, `magick montage` | — |
| Gerar `.cdr` | `tracedraw-cli convert sheet.svg sheet.cdr` | VectorCraft (lê `.cdr`, não grava) |
| Ler o `.cdr` do usuário | `vectorcraft-cli convert icones.cdr x.svg` ou `tracedraw-cli convert` | — |
| Ver no navegador | servidor HTTP local (`.claude/launch.json`, entrada `word-icons`) | `file://` — o painel não carrega os SVGs relativos |

Armadilhas que já custaram tempo:

- **`tracedraw` ≠ `tracedraw-cli`.** O binário sem `-cli` é o editor
  gráfico: até `tracedraw --help` abre a janela e o comando nunca termina.
  Use sempre `/Applications/TraceDraw.app/Contents/MacOS/tracedraw-cli`.
- **`magick montage` sem rótulo:** passe `-font "/Library/Fonts/Arial
  Unicode.ttf"` e `-label '%t'` **antes** da lista de arquivos.
- **Leitura de `.cdr` pelo VectorCraft** deixa de fora texto, bitmaps,
  misturas e contornos ("CDR text, bitmaps, blends… were left out") — para
  referência de forma serve; para fidelidade total, use o `tracedraw-cli`.
- **Folhas reduzidas enganam:** num print de 800 px o ícone tem 6 px.
  Revise sempre pelas folhas 4x do `render_review.sh`.

Caminhos padrão (sobrescreva por variável de ambiente):
`VECTORCRAFT_CLI` (`/Volumes/ssd_dock/tools/vectorcraft-cli-0.25.1-macos-universal/vectorcraft-cli`),
`TRACEDRAW_CLI` (`/Applications/TraceDraw.app/Contents/MacOS/tracedraw-cli`),
`OUT` (pasta das folhas; padrão `$TMPDIR/word_icons_review`).

## Ligar ao editor

O editor só referencia classes `dq-icon-*`. Para usar o conjunto colorido,
troque `lib/assets/office_word_icons.css` por `word_icons.css` (mesmas
classes; o seletor que esconde o texto-fallback dos botões vem junto). O
contorno `ink` (#424242) foi pensado para a ribbon **clara**; um tema
escuro pede uma variante de paleta.

## Commits

Regra do repositório (CLAUDE.md): **nenhum** trailer de coautoria de IA em
commits ou descrições de PR.
