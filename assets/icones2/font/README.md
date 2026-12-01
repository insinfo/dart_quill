# Quill Icons

355 comandos; fonte TrueType gerada em Dart puro a partir dos SVGs de `icones2`.

- `quill-icons.ttf`: cores originais em COLR/CPAL, com duas paletas (clara/escura) e fallback monocromático de contorno.
- `quill-icons-mono.ttf`: família **Quill Icons Mono**, sem tabelas de cor.
- `quill-icons.css` / `quill-icons-mono.css`: escolha um deles; classes `.qi .qi-search`, etc.
- `codepoints.json`: mapa Unicode estável; preserve-o ao ampliar a família.
- `grid-color.png` / `grid-mono.png`: grade completa, renderizada do TTF em Dart.
- `grid-{color,mono}-{light,dark}.png`: quatro combinações de estilo/tema.
- `preview.html`: galeria com seletor claro/escuro/sistema, estilo e tamanho.
- `visual-validation.json`: comparação independente em cinco tamanhos.
- `licencas/`: atribuições dos desenhos incorporados. A fonte tem origens mistas.

Regerar a partir da raiz do projeto:

```sh
dart tool/icon_font.dart build
```

Somente renderizar a fonte (não precisa dos SVGs):

```sh
dart tool/icon_font.dart render --font assets/icones2/font/quill-icons.ttf \
  --mapping assets/icones2/font/codepoints.json --out /tmp/grade.png --size 48 --samples 32
```

API e limites: [documentação do conversor](../../../lib/src/icon_font/README.md).
A aproximação vetorial tem tolerância configurável; não há hinting nem suporte
a todos os recursos de SVG. Os SVGs coloridos originais são a referência clara;
a fonte inclui uma segunda paleta escura. Use `--theme dark --color false`
para rasterizar os contornos claros sobre fundo escuro. No CSS, use
`data-qi-theme="light"`, `"dark"` ou `"auto"` no contêiner.
