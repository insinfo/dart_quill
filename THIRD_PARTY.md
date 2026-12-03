# Inventário de terceiros (`THIRD_PARTY`)

Inventário de proveniência exigido pelo plano
([doc/PLANO_EDITOR_DOCX_PAGINADO_AVANCADO.md](doc/PLANO_EDITOR_DOCX_PAGINADO_AVANCADO.md),
§16). Cada componente portado está ligado ao upstream, à licença e ao lugar
onde vive neste repositório. O texto integral das licenças BSD-3-Clause e
MIT aplicáveis está em [LICENSE](LICENSE); o texto MIT do ProseMirror está
reproduzido ao fim deste arquivo.

## Ports incorporados (código de produção)

| Componente | Upstream | Versão de referência | Licença | Onde neste repositório |
|---|---|---|---|---|
| Quill | <https://github.com/slab/quill> | 2.0.3 | BSD-3-Clause | `lib/src/core/`, `lib/src/blots/`, `lib/src/formats/`, `lib/src/modules/`, `lib/src/delta/`, `lib/src/ui/`, temas e assets CSS derivados |
| quill-table-better | <https://github.com/attoae/quill-table-better> | 1.2.3 | MIT | `lib/src/table_better/`, `assets/quill-table-better.css` |
| ProseMirror (model) | <https://github.com/ProseMirror/prosemirror-model> | linha 1.x | MIT | `lib/src/document_engine/model/` |
| ProseMirror (transform) | <https://github.com/ProseMirror/prosemirror-transform> | linha 1.x | MIT | `lib/src/document_engine/transform/` |
| ProseMirror (state) | <https://github.com/ProseMirror/prosemirror-state> | linha 1.x | MIT | `lib/src/document_engine/state/` |
| ProseMirror (history) | <https://github.com/ProseMirror/prosemirror-history> | linha 1.x | MIT | `lib/src/document_engine/history/` |
| ProseMirror (commands) | <https://github.com/ProseMirror/prosemirror-commands> | linha 1.x | MIT | `lib/src/document_engine/commands/` |
| ProseMirror (test-builder / schema-list) | <https://github.com/ProseMirror/prosemirror-test-builder> | linha 1.x | MIT | `lib/src/document_engine/test_builder/`, `lib/src/document_engine/schema_list/` |
| Apache POI — POIFS (leitura OLE2/CFB) e `util.LittleEndian` | <https://github.com/apache/poi> | 5.x (trunk de 2026), via o port Dart `poe` do mesmo autor | Apache-2.0 | `lib/src/office/document/doc/poifs/` |
| Apache POI — HWPF (modelo do Word 97–2003: FIB, piece table, bin tables/FKP, SPRMs, stylesheet, fontes, listas, seções, notas, cabeçalhos) e leitura de registros OfficeArt (`ddf`) | <https://github.com/apache/poi> | 5.x (trunk de 2026) | Apache-2.0 | `lib/src/office/document/doc/hwpf/` |

O port ProseMirror chegou a este repositório pela vendorização do port Dart
do projeto `docx_rendering` (mesmo autor), em 2026-08-02.

O port do Apache POI (importação de `.doc`) é somente leitura: criptografia,
macros/VBA e toda a escrita foram removidos. Cada arquivo portado abre com a
classe Java de origem ("Port of org.apache.poi…"). As divergências
deliberadas do Java (operando de `sprmPChgTabs` com `cb` de 1 byte, como no
[MS-DOC]; PAP do parágrafo montado sobre o estilo com a cadeia `istdBase`
resolvida, e não só o grpprl próprio do estilo) estão
comentadas no próprio código. A conversão para WordprocessingML
(`doc_to_docx.dart`, `docx_xml.dart`) é implementação própria, que segue o
percurso do `AbstractWordConverter` do POI. O texto integral da Apache
License 2.0 está em
[lib/src/office/document/doc/LICENSE-APACHE-2.0.txt](lib/src/office/document/doc/LICENSE-APACHE-2.0.txt),
e o aviso do POI está reproduzido no [NOTICE](NOTICE).

## Dados linguísticos incorporados

| Componente | Upstream | Versão de referência | Licença | Onde neste repositório |
|---|---|---|---|---|
| Padrões de hifenização do português (`hyph-pt`) | hyph-utf8 — <https://github.com/hyphenation/tex-hyphen> (`hyph-pt.pat.txt`, `hyph-pt.hyp.txt`) | 1.4 (2024-07-13) | BSD-3-Clause | `lib/src/document_engine/layout/hyphenation_pt.dart` (dados gerados; o algoritmo de Liang em `hyphenation.dart` é implementação própria) |

Copyright (C) 1987, 1994, 1996, 2015 Pedro J. de Rezende; 1996, 2015
J. Joao Dias Almeida; 2024 Leonardo Araujo e Aline Benevides. O texto
integral da licença BSD-3-Clause do `hyph-pt` (com as cláusulas que citam a
Universidade de Campinas e a Universidade do Minho) está reproduzido no
cabeçalho de `hyphenation_pt.dart`.

## Testes derivados de upstream

| Origem | Licença | Onde |
|---|---|---|
| Suítes do ProseMirror (model/transform/state/history/commands) | MIT | `test/unit/document_engine/` (casos portados junto com os módulos) |
| Goldens do Quill 2.0.3 e do quill-table-better 1.2.3 | BSD-3-Clause / MIT | `test/goldens/` |
| Amostras do Apache POI (`test-data/document/*.doc` e `test-data/spreadsheet/noHeaderFooter47244.xls`, criadas para a suíte do POI) | Apache-2.0 | `test/assets/doc/` (exceto `textutil-paragraphs.doc`, gerado neste repositório com o `textutil` do macOS, e `word-mac-shapes-comments.doc`, gerado neste repositório com o Word para Mac a partir de um DOCX escrito à mão) |

## Implementação própria (sem upstream)

ZIP/deflate, XML, OPC, DOCX reader/writer, fontes TrueType (parser, subset,
GPOS), PDF writer, layout/paginação (`lib/src/document_engine/layout/`),
codecs Office (`lib/src/document_engine/office/`), a view/entrada
(`lib/src/document_engine/view/`) e o componente de UI
(`lib/src/document_engine/ui/`) foram escritos neste repositório. A camada
de extensões é INSPIRADA no conceito do Tiptap (MIT), sem código portado.

## Ativos gráficos incorporados

| Componente | Upstream | Licença | Onde neste repositório |
|---|---|---|---|
| Quill Icons (fonte colorida da família `assets/icones2`) | Microsoft Fluent UI System Icons, vetores do CDR fornecido e desenhos do projeto | Origens mistas; Fluent sob MIT | `lib/assets/icons/quill/`, adaptador `lib/assets/office_word_icons.css` |

O editor usa a fonte TrueType externa `quill-icons.ttf`, sem SVGs embutidos
no código ou no CSS. O manifesto distribuído em
`lib/assets/icons/quill/manifest.json` registra a origem de cada símbolo;
`lib/assets/icons/quill/licencas/` preserva as atribuições e o texto MIT do
Fluent. A licença MIT não se estende aos vetores fornecidos em `assets/icones.cdr`.
A conversão em fonte mantém a origem dos desenhos. O gerador
`tool/build_icon_css.dart` empacota esses arquivos e preserva as classes
`dq-icon-*` do editor.

## Métricas tipográficas incorporadas

| Componente | Upstream fixado | SHA-256 do arquivo-fonte | Licença | Onde neste repositório |
|---|---|---|---|---|
| Carlito Regular | <https://github.com/google/fonts/blob/2d85e20401920891efb7cd6272d6339685df2820/ofl/carlito/Carlito-Regular.ttf> | `f6418f708baede9789daef5d458c0f53d2a888af9820e8062934e504fedc6595` | SIL Open Font License 1.1 | avanços compactos em `lib/src/office/document/fonts/metrics_data.dart`, gerados por `tool/gen_font_metrics.dart` |

O binário Carlito **não** é distribuído. Somente os avanços necessários ao
layout são gerados da fonte OFL; a caixa vertical da face de compatibilidade é
normalizada para 1,15 em pelo gerador. Carlito é usada como substituta métrica
de Calibri quando o documento declara essa família e não fornece uma face.
Copyright 2013 The Carlito Project Authors, com Reserved Font Name “Carlito”.
O texto integral da SIL OFL 1.1 acompanha a fonte no [upstream fixado](https://github.com/google/fonts/blob/2d85e20401920891efb7cd6272d6339685df2820/ofl/carlito/OFL.txt).

### Variantes de peso e itálico das métricas de fallback

As variantes Bold, Italic e BoldItalic de Arial/Times New Roman/Courier New
são geradas, respectivamente, das famílias Liberation Sans/Serif/Mono
[2.1.5](https://github.com/liberationfonts/liberation-fonts/releases/tag/2.1.5).
As três variantes Carlito usam a mesma revisão Google Fonts fixada acima.
São incorporadas apenas tabelas de métricas, não binários de fonte.
`tool/gen_font_metrics.dart` aceita `--bold` e `--italic`, registra a variante
correspondente e recusa geração duplicada. Os avanços vêm dos arquivos
originais; Carlito mantém a normalização vertical descrita acima.

Liberation: Digitized data copyright (c) 2010 Google Corporation, com nomes
reservados Arimo, Tinos e Cousine; Copyright (c) 2012 Red Hat, Inc., com nome
reservado Liberation. SIL OFL 1.1, reproduzida em
[fontes/licenses/Liberation-OFL.txt](lib/src/office/document/fonts/licenses/Liberation-OFL.txt).
Carlito: Copyright 2013 The Carlito Project Authors, nome reservado Carlito,
SIL OFL 1.1, conforme upstream fixado acima.

| Arquivo-fonte | SHA-256 |
|---|---|
| `LiberationMono-Bold.ttf` | `bd62a0672d0b9b6710b01df434c80ad54fa5f0835207eb7b17b7a761463067bb` |
| `LiberationMono-BoldItalic.ttf` | `79451f3c09fe25116098853b7a2ca6e2436220ccc11af022979adbcf195be130` |
| `LiberationMono-Italic.ttf` | `605c01c711b44480a7508d349dfbf3264e81fa43d69e61cfa7d10b86e764c4d1` |
| `LiberationSans-Bold.ttf` | `788abee4c806d660e8aee46689dd8540cd4bb98da03dcc9d171ce3efd99a9173` |
| `LiberationSans-BoldItalic.ttf` | `698da70fc191cc5f33ad4d6d3fe830fe4624b898ea2e3169955928b7c491f1ee` |
| `LiberationSans-Italic.ttf` | `e5bae5c4cde31f22142753855f4f8fb86da6ff39955ed3c0a11248b0d16948b0` |
| `LiberationSerif-Bold.ttf` | `d754ba427cfe0bca54ae052384baa8f842da5bd6550ad4da024ac441e7a7d5ce` |
| `LiberationSerif-BoldItalic.ttf` | `f17db8af71e24d2066b587546021d4f0b296be389512b658dec3c09affeb11a7` |
| `LiberationSerif-Italic.ttf` | `0e3dea9f8d613e006ccfa62201f33e265d19167bd0907725c3e145368b04fc2e` |
| `Carlito-Bold.ttf` | `bb5d20f79b82599ec72983597437373a80f2d2085fa91fc144fd74e876a594db` |
| `Carlito-BoldItalic.ttf` | `b32928186c119599e03ca6a1ffc680fdcb7fac95772f4b95d989cf6cd3861517` |
| `Carlito-Italic.ttf` | `0b019225e58d702bfedcbd35c21696769f8ee115cb6343f84c2f240312450d1c` |

Exemplo de regeneração (repetir por família/variante):

```sh
dart run tool/gen_font_metrics.dart 'times new roman' /caminho/LiberationSerif-Bold.ttf lib/src/office/document/fonts/metrics_data.dart --bold
```

## Fontes examinadas apenas em auditoria — nenhum CÓDIGO incorporado

Conforme o §16 do plano: ONLYOFFICE/EuroOffice DocumentServer (AGPL-3.0 —
código; apenas os ícones CC BY-SA 4.0 acima foram incorporados), iText
(AGPL-3.0/comercial), LibreOffice (licença mista), capturas do Word Online
(proprietário). Dessas fontes não há código, tradução de código ou bundle
neste repositório. PDFBox/FontBox, pdf.js e Apache POI (Apache-2.0) foram
autorizados como referência com atribuição, mas até esta data nenhum código
deles foi incorporado; se vier a ser, este inventário e o NOTICE devem ser
atualizados ANTES do merge.

## Dependências de runtime (pub.dev)

| Package | Licença | Papel |
|---|---|---|
| `web` | BSD-3-Clause | bindings tipados do browser (allowlist §11.5) |
| `html` | MIT-like (dart-lang) | parsing HTML5 (allowlist §11.5) |

---

## Texto da licença MIT — ProseMirror

Copyright (C) 2015-2017 by Marijn Haverbeke <marijnh@gmail.com> and others

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
