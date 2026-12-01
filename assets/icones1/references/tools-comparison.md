# Análise comparativa das ferramentas

Avaliação feita em 30/11/2026, num Mac M4, ao criar os 301 ícones desta
pasta. A pergunta era: **qual ferramenta permite a um modelo de linguagem
produzir ícones de 20 px impecáveis, parecidos com os do Word, de forma
repetível?** As notas valem para esse uso, não para ilustração em geral.

## Resumo

| Papel | Ferramenta escolhida | Por quê |
|---|---|---|
| Desenhar | **Código** (gerador Dart `tool/build_word_icons.dart`) | Único meio de garantir cada traço em x.5 e de refazer 301 ícones de forma idêntica. |
| Validar | **`validate_icons.py`** (Python, biblioteca padrão) | Pega borrões de meio pixel que o olho não vê numa folha reduzida. |
| Renderizar SVG → PNG | **VectorCraft CLI 0.25.1** | Render fiel, rápido, sem janela; também lê `.cdr`. |
| Gravar `.cdr` | **TraceDraw CLI 0.54.1** (`tracedraw-cli`) | Grava `.cdr` v7–27, confere o arquivo (`check`) e faz a ida e volta. |
| Ampliar e montar folhas | **ImageMagick 7** | `-filter point` e `montage` (mas **não** para renderizar SVG). |
| Retoque humano final | **CorelDRAW 2026** ou **TraceDraw** | Abrem o `.cdr` com cada ícone num grupo nomeado. |
| Conferir no CSS real | **Navegador** (painel do Claude / Chrome) | `preview.html` servido por HTTP local. |
| Não usar para ícones | **Vector01** (`MyRustProjects/01`), **dart_ui** | Vetorizador de bitmap / framework de UI: não são ferramentas de desenho de ícone. |

## Critérios

1. **Precisão de pixel:** consegue pôr um traço de 1 px exatamente em x.5?
2. **Automação por agente:** CLI ou MCP que um modelo use sem interface
   gráfica, de forma determinística.
3. **Fidelidade de render:** o PNG que sai é o que o navegador mostra?
4. **Formato `.cdr`:** lê? grava?
5. **Repetibilidade:** dá para regenerar o conjunto inteiro depois de mudar
   uma cor ou uma regra?
6. **Risco:** efeitos colaterais (janelas, travamentos, perda de dados).

## Matriz (1 = ruim, 5 = ótimo)

| Ferramenta | Precisão de pixel | Automação | Render fiel | `.cdr` | Repetível | Risco | Papel |
|---|---|---|---|---|---|---|---|
| Código (gerador Dart) | **5** | **5** | n/a | via TraceDraw | **5** | baixo | desenho |
| VectorCraft 0.25.1 (CLI/MCP) | 3 | 4 | **5** | lê, não grava | 3 | baixo | render, leitura `.cdr` |
| TraceDraw 0.54.1 (CLI/MCP) | 3 | 4 | 4 | **lê e grava** | 3 | **médio** | `.cdr` |
| CorelDRAW 2026 (27.2) | 4 (à mão) | 1 | 5 | **nativo** | 1 | baixo | retoque humano |
| Vector01 (`01`) | 1 | 4 | n/a | não | 2 | alto (licença) | nenhum |
| dart_ui | n/a | n/a | n/a | não | n/a | — | nenhum |
| ImageMagick 7 | n/a | 5 | **1 em SVG** | não | 5 | baixo | montagem |
| Navegador | n/a | 3 | **5** | não | 3 | baixo | conferência |

## Ferramenta por ferramenta

### Código — gerador Dart (escolhido para desenhar)

- **O que é:** cada ícone é uma composição de primitivas (`hl`, `vl`,
  `rect`, `page`, `px`, `badgeX`…) em coordenadas explícitas.
- **A favor:** precisão total (o validador prova); a paleta é um lugar só;
  regenerar os 301 ícones leva **0,8 s**; diffs legíveis no git; o mesmo
  código gera SVG, CSS, folha, manifesto e prévia; sem dependência além do
  Dart que o projeto já usa.
- **Contra:** o modelo desenha "às cegas" e precisa do ciclo
  render → olhar → corrigir; curvas orgânicas (mão, pincel) pedem várias
  iterações.
- **Veredito:** é a melhor ferramenta para um modelo de linguagem, porque
  as coordenadas que ele escreve são exatamente as que vão para o arquivo.

### VectorCraft 0.25.1 (CLI + app + MCP)

- **O que é:** ilustração vetorial em Rust; `vectorcraft-cli` com
  `convert`, `run` (lote de comandos) e `mcp`. O catálogo tem **1641
  comandos**.
- **Medido:** renderiza um SVG de 20 px em ~65 ms; os 301 ícones, com
  ampliação e montagem, em **9,3 s**. Leu o `icones.cdr` do usuário, mas
  avisou que deixou de fora texto, bitmaps, misturas e contornos do CDR.
- **A favor:** o render de referência deste fluxo; lê muitos formatos
  (`.cdr`, `.ai`, `.afdesign`, PDF, EPS…); headless, sem janela.
- **Contra:** **não grava `.cdr`**. Desenhar pelo MCP é possível, mas cada
  forma vira um comando JSON em pontos tipográficos, e o alinhamento ao
  pixel teria de ser imposto de fora, sem ganho sobre escrever o SVG direto.
- **Veredito:** é o renderizador e o leitor de `.cdr` do fluxo, não o lugar
  onde se desenha.

### TraceDraw 0.54.1 (`tracedraw-cli` + app + MCP)

- **O que é:** editor clean-room no estilo do CorelDRAW, em Rust.
  `tracedraw-cli` tem `convert`, `check`, `info`, `inspect`, `thumbnail`.
  Também tem MCP (`tracedraw --mcp`), scripts em JavaScript e VBA.
- **Medido:** `.svg` → `.cdr` → `check` → render da ida e volta em
  **0,24 s**. O `check` respondeu "no findings", e a ida e volta reproduziu
  a folha fielmente, com cada ícone num grupo.
- **A favor:** o único da lista que **grava `.cdr`** (v7 a 27, escolhido em
  `TRACEDRAW_CDR_VERSION`); confere o arquivo que gravou.
- **Contra / risco:** o binário `tracedraw` (sem `-cli`) é o editor
  gráfico, e **até `tracedraw --help` abre a janela e não termina**. Isso
  travou um comando nesta avaliação. Use sempre `tracedraw-cli`.
- **Veredito:** a ponte para o mundo `.cdr`. Para desenhar, mesma
  conclusão do VectorCraft.

### CorelDRAW 2026 (27.2.0.135)

- **O que é:** o editor profissional, dono do formato `.cdr`.
- **A favor:** melhor para uma pessoa ajustar curvas finas olhando; abre o
  `word_icons_sheet.cdr` com cada ícone num grupo nomeado.
- **Contra:** o pacote para macOS não traz CLI (só o app, `CorelDRW` e
  `VGCore.dylib`). Um agente só o operaria pela interface gráfica, clicando:
  lento, frágil e impossível de reproduzir. Ajustes feitos nele também não
  voltam sozinhos para o gerador.
- **Veredito:** é a ferramenta do retoque humano. Se um ajuste feito no
  CorelDRAW deve ficar, transcreva as coordenadas para o gerador.

### Vector01 (`/Volumes/ssd_dock/MyRustProjects/01`)

- **O que é:** vetorizador de bitmaps (reconstrução do Vector Magic), com
  CLI e MCP.
- **Por que não:** o caminho natural seria vetorizar capturas de tela dos
  ícones do Word, e isso **copia a arte da Microsoft**, o que não é
  aceitável. Além disso, o traço que sai da vetorização de um bitmap de
  20 px tem nós em coordenadas arbitrárias, nunca em x.5, e por isso borra.
- **Uso legítimo:** transformar um rascunho **seu** (feito à mão) num
  ponto de partida, que depois é redesenhado no gerador.

### dart_ui

- **O que é:** framework de UI em Dart. Embute as fontes de ícones
  Material, Tabler, Phosphor e **Fluent System Icons** (licença MIT, da
  Microsoft).
- **Por que não:** não é ferramenta de desenho, e as fontes são glifos
  monocromáticos. Os ícones coloridos da ribbon do Word não estão no
  Fluent System Icons.
- **Nota:** se um dia a meta for "monocromático no estilo Fluent", usar o
  Fluent System Icons (MIT, com atribuição) seria legítimo. Esta família,
  porém, é desenho próprio e não copia esses caminhos.

### ImageMagick 7

- **Medido:** renderizando os mesmos SVGs, o render do ImageMagick difere
  do VectorCraft em **RMSE de 0,11 a 0,29**. O motivo: o renderizador
  embutido (MSVG) **descarta os contornos**, e a tesoura e o disquete
  saíram em branco.
- **Uso correto:** só ampliar (`-filter point -resize 400%`) e montar folhas
  (`montage`, com `-font` e `-label` antes dos arquivos).

### Navegador (painel do Claude / Chrome)

- **A favor:** é onde os ícones vão viver. O `preview.html` mostra a faixa
  em tamanho real e o zoom de pixel do render do próprio navegador.
- **Contra:** o painel do Claude é estreito e as capturas saem reduzidas
  (um ícone fica com ~6 px), o que não serve para julgar nitidez. Ele também
  não carrega SVGs relativos por `file://`; precisa de servidor HTTP
  (`.claude/launch.json`, entrada `word-icons`).
- **Veredito:** confere a integração (CSS, fundo da ribbon, hover). A
  nitidez se julga nas folhas 4x.

## Tempos medidos do ciclo (301 ícones)

| Etapa | Tempo |
|---|---|
| Gerar (SVG, CSS, folha, manifesto, prévia) | 0,8 s |
| Validar (modo estrito) | 0,04 s |
| `.cdr` + `check` + render da ida e volta | 0,24 s |
| Render 1x + ampliação 4x + 7 folhas rotuladas | 9,3 s |

## O que o validador encontrou que a revisão visual não pegou

Na primeira passada, depois de o conjunto já ter sido revisado a olho, o
validador apontou **18 linhas de 1 px em coordenada inteira** (borradas em
1x) e **32 retângulos com borda em fração de pixel**. Todos foram
corrigidos. A lição: para um modelo, a revisão visual sozinha não basta. A
regra precisa ser verificada por máquina.
