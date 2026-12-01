# Ícones estilo Word — dart_quill

301 ícones SVG coloridos, originais, na linguagem visual da ribbon do Word,
para o OfficeWordEditor:

- **119 já usados pelo editor**, com os mesmos nomes de
  `lib/assets/office_word_icons.css`;
- **182 da família estendida**, para recursos do Word que o editor ainda
  não tem (Revisão, Exibir, Referências, Correspondências…).

O desenho é em código (`tool/build_word_icons.dart`), numa grade de
20×20 com cada traço alinhado ao pixel, para ficar nítido em 1x.

| Arquivo | Para quê |
|---|---|
| `svg/` | Um SVG por ícone. |
| `word_icons.css` | Troca direta por `office_word_icons.css` (mesmas classes `dq-icon-*`). |
| `word_icons_sheet.cdr` / `.svg` | Todos numa folha, para editar no CorelDRAW/TraceDraw. |
| `manifest.json` | Inventário (nome, tamanho, conjunto). |
| `preview.html` | Folha de conferência (sirva por HTTP: entrada `word-icons` do `.claude/launch.json`). |
| `SKILL.md` | Instruções para modelos de linguagem construírem/estenderem o conjunto. |
| `references/style-guide.md` | Grade, paleta, primitivas e receitas. |
| `references/tools-comparison.md` | Análise comparativa das ferramentas usadas. |
| `scripts/` | `build.sh`, `validate_icons.py`, `render_review.sh`, `export_cdr.sh`. |

Regenerar, validar, exportar `.cdr` e montar as folhas de revisão:

```bash
sh assets/word_icons/scripts/build.sh
```

Requisitos: Dart (o do projeto), Python 3.8+, ImageMagick 7, VectorCraft
CLI e TraceDraw (caminhos configuráveis por `VECTORCRAFT_CLI` e
`TRACEDRAW_CLI`).
