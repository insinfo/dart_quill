# SVG → TrueType → PNG, em Dart puro

Conversor e rasterizador independentes do DOM, Flutter e dos pacotes do projeto.
O núcleo importa somente `dart:convert`, `dart:math` e `dart:typed_data`.
A CLI usa também `dart:io` para ler e gravar arquivos. Não invoca aplicativos,
FFI, serviços, fontes do sistema ou executáveis de conversão.

Entrada pública: `package:dart_quill/dart_quill_icon_font.dart`.
Também é possível copiar a pasta `icon_font` e importar `icon_font.dart` em um
projeto Dart sem dependências.

## Construir a família e as grades

Na raiz do repositório:

```sh
dart tool/icon_font.dart build --input assets/icones2 --out assets/icones2/font
```

Produz `quill-icons.ttf` (colorida), `quill-icons-mono.ttf` (monocromática),
CSS para cada variante, `codepoints.json`, `grid-color.png`, `grid-mono.png`
e `build-report.json`. Também produz as quatro grades `grid-{mono,color}-{light,dark}.png`
e `preview.html`, com seleção de tema, estilo e tamanho. Quando existe `manifest.json`, somente seus SVGs são
convertidos; as pranchas de catálogo não entram na fonte.

A CLI preserva automaticamente as alocações existentes em `codepoints.json`,
inclusive as de nomes retirados. Mantenha esse arquivo sob controle de versão.
Para iniciar uma família diferente, escolha outra pasta de saída.

```sh
dart tool/icon_font.dart render \
  --font assets/icones2/font/quill-icons.ttf \
  --mapping assets/icones2/font/codepoints.json \
  --out /tmp/grade.png --size 48 --columns 10 --samples 32
```

`--color false` usa os contornos monocromáticos da fonte colorida.
`--theme light` e `--theme dark` selecionam o tema; o build sempre grava
as quatro grades. `grid-mono.png`/`grid-color.png` usam o tema selecionado.
O padrão é `--mono-style outline`; `silhouette` é uma opção explícita para
pictogramas sólidos, não a apresentação padrão desta família. O comando
`render` lê apenas a fonte e o mapa opcional; não acessa SVGs. As grades têm
rótulos desenhados com um pequeno alfabeto de pixels 5×7 embutido no
código, sem fonte externa. O PNG usa RGBA de 8 bits, perfil sRGB, filtro Sub,
DEFLATE com LZ77/Huffman fixo, CRC-32 e Adler-32 próprios.

## API

```dart
import 'dart:io';
import 'package:dart_quill/dart_quill_icon_font.dart';

final icon = SvgIcon.parse('search', File('search.svg').readAsStringSync());
final result = IconFontBuilder(family: 'Minha Família').build([icon]);
File('icons.ttf').writeAsBytesSync(result.bytes);
File('icons-mono.ttf').writeAsBytesSync(result.monochromeBytes);

final font = TrueTypeIconFont(result.bytes);
final raster = IconFontRasterizer(font, samples: 32);
final codePoint = result.codePoints['search']!;
File('search.png').writeAsBytesSync(raster.render(codePoint, size: 96).toPng());
File('grade.png').writeAsBytesSync(raster.grid(
  [codePoint], columns: 1, iconSize: 48, labels: ['search'],
).toPng());
```

`render` tem fundo transparente por padrão; `grid`, branco. Cores são inteiros
`0xRRGGBBAA`. É possível fornecer `background`, `foreground` e `color: false`.
`IconImage.pixels` expõe os bytes RGBA para integrar outro pipeline.

Para uma nova versão, passe `codePoints: mapaAnterior` a `build`. A alocação
padrão começa em U+E000, na área de uso privado Unicode. A API também aceita
as áreas privadas suplementares, com `cmap` formato 12.

No navegador, carregue o CSS gerado e use, por exemplo:

```html
<link rel="stylesheet" href="font/quill-icons.css">
<button aria-label="Localizar"><span class="qi qi-search" aria-hidden="true"></span></button>
```

O adaptador SVG existente `.dq-icon-*` continua disponível. O CSS da fonte
usa `.qi` e não altera automaticamente o editor.

## Contornos e temas

O monocromático preserva os contornos dos objetos, a ordem de sobreposição e
os espaços internos. Quando um elemento SVG tem fill e stroke, seu fill passa
a recortar os objetos anteriores; apenas o stroke vira tinta. Isso evita que
`arrange-front` e `arrange-back` se tornem a mesma mancha preenchida. Os recortes
são espaços transparentes reais nos glifos, não polígonos pintados de branco.

Contornos já definidos por paths preenchidos (letras, traços expandidos, símbolos
pequenos) permanecem preenchidos: aplicar um novo stroke à borda de todos esses
paths duplicaria os traços. Símbolos que dependem da cor têm variantes de
contorno próprias em `assets/icones2/monochrome/`, apontadas por `monochromeFile`
no manifest e preservadas com SHA-256 na fonte canônica. A API aceita
`SvgIcon.parse(name, colorSvg, monochromeSvg: outlineSvg)`.

```dart
final raster = IconFontRasterizer(font, samples: 32, theme: IconTheme.dark);
final png = raster.grid(codePoints, color: false).toPng();
```

`render` continua transparente por padrão; a tinta e a paleta respeitam o tema.
`grid` escolhe fundo, tinta e rótulos do tema. `foreground`/`background` podem
sobrescrever as cores. A fonte colorida contém duas paletas CPAL: **0 clara,
1 escura**. Tinta neutra, papel, preenchimentos claros e acentos recebem cores
apropriadas; não é inversão de bitmap. `IconFontBuilder.darkPaletteOverrides`
permite substituir cores RGBA da segunda paleta. Fontes externas com apenas
uma paleta continuam usando-a; não há recoloração implícita dessas fontes.

No CSS gerado, use um contêiner `data-qi-theme="light"`, `"dark"` ou `"auto"`.
`auto` acompanha `prefers-color-scheme`. A versão monocromática usa a cor do
texto; a colorida usa `font-palette` para selecionar a paleta embutida.

```html
<div data-qi-theme="dark">
  <span class="qi qi-arrange-front" aria-hidden="true"></span>
</div>
```

O tema não pinta o fundo do seu aplicativo; escolha uma superfície compatível.
Abra `assets/icones2/font/preview.html` para comparar as duas variantes nos
cinco tamanhos e alternar claro/escuro/sistema.

## Precisão e formatos

- Curvas cúbicas e quadráticas são subdivididas adaptativamente usando a
  distância dos controles ao segmento como limite. Arcos usam uma subdivisão
  limitada pela flecha da elipse. Padrão: **0,002 unidade na grade normalizada
  de 24**, antes da quantização.
- A fonte usa **8192 unidades/em**. A quantização introduz no máximo meia
  unidade de fonte por coordenada. A aproximação é vetorial; não há traçado
  de bitmap. Os glifos gerados usam segmentos lineares TrueType, não mantêm
  os Béziers originais como controles quadráticos. Não se promete igualdade
  matemática nem identidade de pixels entre motores.
- Contornos, curvas, junções, terminações e pontilhados viram áreas preenchidas.
  O extrator de fronteiras divide interseções e resolve `evenodd`, sobreposições
  e recortes brancos para o fallback monocromático.
- **COLR v0 / CPAL v0** preservam cores sólidas, transparência por tinta e ordem
  das camadas. A versão monocromática usa fronteiras com interiores recortados e variantes
  específicas de contorno. Branco opaco é interpretado como recorte.
  A informação cromática não existe nessa variante.
- Os SVGs retangulares são centralizados proporcionalmente em um em quadrado.
  Desenhos que ultrapassam o `viewBox` não são recortados pelo conversor; devem
  ser preparados dentro dele. Não há motor de layout SVG/CSS geral.
- A linha de base ocupa um em completo, evitando deslocamento por arredondamento
  de linha de base fracionária em tamanhos inteiros. Não são geradas instruções
  de hinting. O rasterizador integra a cobertura horizontal de cada pixel e
  amostra de 1 a 64 sublinhas verticais (8 por padrão; CLI usa 16).

## SVG suportado e limites explícitos

Suporta `path` com M/L/H/V/C/S/Q/T/A/Z, coordenadas relativas, repetições e
notação exponencial; `rect` com cantos arredondados; `circle`, `ellipse`,
`line`, `polygon`, `polyline` e grupos. Suporta herança de fill/stroke,
`fill-rule`, opacidade de tinta, miter/bevel/round, butt/square/round,
dasharray/dashoffset e transformações affine (matrix/translate/scale/rotate/skew).
Cores: hexadecimal RGB/RGBA e os nomes black/white/red/green/blue/transparent.

Rejeita filtros, máscaras, clipping, gradientes, texto, imagens, referências
externas, `use`, CSS, `currentColor`, SVG aninhado, DTD/entidades, opacidade de
grupo e opacidade de elemento que exija isolar fill + stroke. Construções não
suportadas falham com o nome do ícone; não são ignoradas silenciosamente.

O leitor da fonte suporta sfnt TrueType, `loca` curto/longo, `cmap` 4/12,
glifos simples com curvas quadráticas e compostos com transformações e encaixe
por pontos. Suporta COLR v0 e múltiplas paletas CPAL v0/v1. Não interpreta
bytecode de hinting, variações, CFF/OTF, WOFF, coleções, shaping, COLR v1,
bitmaps de cor ou tabelas SVG de fontes. É um rasterizador de ícones, não um
motor tipográfico completo. Limites de complexidade e dimensões evitam
alocações descontroladas, mas o parser não deve ser tratado como uma sandbox
para arquivos hostis.

## Validação

```sh
dart analyze lib/src/icon_font lib/dart_quill_icon_font.dart tool/icon_font.dart
dart test test/unit/icon_font/icon_font_test.dart
```

`tool/verify_icon_font_browser.dart` produz um HTML independente com os SVGs,
a fonte e PNGs gerados em Dart, para comparação pelo Canvas do navegador em
16/20/24/32/48 px. O navegador e FontTools foram usados somente na validação;
não participam da conversão ou rasterização entregue. O relatório da família
está em `assets/icones2/font/visual-validation.json`.

Referências de implementação: [OpenType sfnt](https://learn.microsoft.com/en-us/typography/opentype/spec/otff),
[glyf](https://learn.microsoft.com/en-us/typography/opentype/spec/glyf),
[COLR](https://learn.microsoft.com/en-us/typography/opentype/spec/colr),
[CPAL](https://learn.microsoft.com/en-us/typography/opentype/spec/cpal) e
[arcos SVG](https://www.w3.org/TR/SVG11/implnote.html#ArcImplementationNotes).
