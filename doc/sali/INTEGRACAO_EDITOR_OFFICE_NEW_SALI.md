# Integração do editor Office (dart_quill) no new_sali

Guia das APIs que o new_sali usa para criar, editar, guardar e imprimir
ETP, TR, minutas, decretos e ofícios com o editor paginado estilo Word
(`package:dart_quill/dart_quill_office.dart`).

Tudo o que está aqui funciona igual no browser (editor) e no servidor
(backend Dart sem DOM): o mesmo compositor de páginas alimenta a tela e o PDF.

---

## 1. Persistência: JSON no banco

O formato canônico é o `OfficeDocumentSnapshot`, que contém:

- o corpo, os cabeçalhos e rodapés e as notas de rodapé, como árvores JSON;
- as seções, os estilos e as partes DOCX preservadas.

Há duas formas de serializá-lo:

| Modo | Quando usar | Imagens |
|---|---|---|
| `OfficeJsonAssetMode.embedded` | uma coluna `jsonb` autocontida | `data:` URI / base64 dentro do JSON |
| `OfficeJsonAssetMode.separate` | imagens em tabela/arquivo próprio, deduplicadas | referências `dq-asset:sha256:<hex>;<mime>` + lista de assets |

```dart
// No editor:
final saved = await editor.exportJson(mode: OfficeJsonAssetMode.separate);
await db.salvarDocumento(id, saved.encode());          // JSON sem binários
for (final asset in saved.assets) {                    // id = 'sha256:…'
  await db.salvarAsset(asset.id, asset.mediaType, asset.bytes);
}

// Reabrir:
await editor.openJson(jsonDoBanco,
    loadAsset: (ref) => db.lerAsset(ref.id));          // carrega 1x por id
```

No servidor, sem editor:
- `officeSnapshotToJson(snapshot, mode: ...)`;
- `officeSnapshotFromJson(json, assets: {...})`;
- `officeSnapshotFromJsonAsync(json, loadAsset: ...)`.

`officeJsonAssetRefs(json)` lista os assets de que um JSON precisa (útil para
pré-carregar ou para limpar órfãos).

O id `sha256:` é o hash do conteúdo, então a mesma imagem (o brasão do
timbre, por exemplo) é guardada uma vez para todos os documentos.

## 2. DOCX e DOC

- Abrir:
  - `OfficeDocxCodec().import(bytes)` devolve `.snapshot`;
  - no editor, use a aba **Arquivo**.
- Salvar DOCX:
  - no editor, `await editor.exportDocxAsync()`;
  - no servidor, `OfficeDocxCodec().exportEdited(snapshot, doc)`.
- O que o usuário não tocou volta byte a byte: blocos, cabeçalhos e notas
  intocadas mantêm o XML original.
- Abrir `.doc` (Word 97–2003), com `package:dart_quill/dart_quill_doc.dart`:
  - `isLegacyWordDocument(bytes)` detecta o formato;
  - `convertDocToDocx(bytes)` devolve `.docx` e `.warnings` (avisos em
    português sobre o que não foi convertido);
  - o resultado segue o caminho DOCX normal; a aba **Arquivo** já aceita
    `.doc`.
- Conteúdo que o Word mostra mas o editor não sabe editar como tal:
  - inserções controladas (`w:ins`): exibidas como texto; o parágrafo
    editado é gravado com a revisão aceita;
  - exclusões controladas (`w:del`): invisíveis, preservadas no arquivo;
  - controles de conteúdo (`w:sdt` de texto, de bloco e de célula, como as
    caixas "Sim/Não" das listas de verificação): o conteúdo vira texto
    editável; os de bloco voltam embrulhados ao salvar, os protegidos ou
    vinculados a XML continuam intocáveis.

## 3. Modelos com campos variáveis

Lacunas no texto: `{{orgao}}`, `{{numero_processo}}`, `{{data_extenso}}`.
Também são reconhecidos `«campo»`/`[[campo]]` (`OfficeTemplateSyntax`) e os
campos do Word `MERGEFIELD`/`DOCVARIABLE`. Uma lacuna pode estar partida em
vários runs de formatação: o editor a encontra mesmo assim.

```dart
// Quais campos o modelo pede (corpo, cabeçalhos, rodapés E notas de rodapé):
final nomes = editor.templateFieldNames();

// Preencher (um único passo de desfazer); o valor herda a formatação da lacuna,
// e "\n" vira quebra de linha:
editor.fillTemplateFields({
  'orgao': 'Secretaria Municipal de Administração',
  'numero_processo': '12.345/2026',
}, missing: OfficeTemplateMissing.error); // keep | remove | error

// Inserir uma lacuna no cursor (para quem monta modelos):
editor.insertTemplateField('orgao');
```

No servidor, para gerar o documento final a partir de um modelo `.docx`:

```dart
final docx = officeFillDocxTemplate(bytesDoModelo, valores);
```

Também existem `officeFillTemplateSnapshot` e `officeFillTemplateToDocx`.

## 4. Fontes: só APIs, nenhuma fonte embutida no pacote

O pacote não traz arquivos de fonte de texto. Quem as fornece é o
new_sali, que já serve as fontes do PDF. Para medir e embutir uma fonte, o
editor e o PDF pedem os bytes por um `OfficeFontLoader`:

```dart
final loader = officeFontLoaderFromSources({
  'Arial': OfficeFontSources(
    regular: '/fonts/arial.ttf', bold: '/fonts/arialbd.ttf',
    italic: '/fonts/ariali.ttf', boldItalic: '/fonts/arialbi.ttf'),
  'Carlito': OfficeFontSources(regular: '/fonts/Carlito-Regular.ttf'),
},
  fetch: (url) => http.readBytes(Uri.parse(url)),   // cada URL buscada 1x
  policy: OfficeFontPolicy(
    allowedFamilies: {'Arial', 'Carlito', 'Times New Roman'},
    aliases: {'Calibri': 'Carlito'},
    fallbackFamily: 'Arial'),
);

// Editor:
OfficeWordEditor.mount(..., options: OfficeWordEditorOptions(fontLoader: loader));

// Backend (PDF com as mesmas quebras de linha da tela):
final pdf = await officeSnapshotToPdf(snapshot, fontLoader: loader);
```

Outras formas de montar loaders:
- `officeFontLoaderChain([cacheLocal, servidor])` tenta cada loader em ordem;
- `officeFontLoaderFromFaces(faces)` usa faces que já estão em memória.

Sem loader, o PDF sai com as fontes-padrão do PDF e com as métricas
compatíveis embutidas, que são só tabelas de largura e não arquivos de fonte.

## 5. Notas de rodapé

- **Editor:**
  - **Referências → Inserir Nota de Rodapé**, ou Ctrl+Alt+F;
  - um duplo clique na nota (ou na chamada) edita o texto no próprio pé da
    página, e Esc volta ao texto logo depois da chamada;
  - a numeração é a ordem das chamadas no documento: inserir, apagar ou mover
    uma nota renumera as demais, e desfazer a inserção leva a nota junto.
- **Página:**
  - as notas ficam acima do rodapé, com o separador de 2" do Word;
  - a linha que contém a chamada só fica na página se a nota também couber
    nela;
  - a tela e o PDF usam a mesma composição.
- **DOCX:**
  - importa e exporta `footnotes.xml`;
  - os formatos `w:footnotePr` (decimal, romano, letras, `*†‡§`) e as marcas
    personalizadas são suportados;
  - uma nota apagada sai do arquivo, então o texto apagado não fica escondido
    nele.
- **API** (o `controller` é o `OfficeWordEditor`):
  - `officeInsertFootnote(c, text:)`;
  - `officeFootnoteList(c)`, que devolve número, texto, id e posição;
  - `officeSetFootnoteText(c, id, texto)` e `officeSetFootnoteContent(c, id, doc)`;
  - `officeDeleteFootnote(c, id)`;
  - `officeGoToFootnote(c, forward:)`.
- **Modelo de dados:** cada nota é um átomo `footnote` no corpo, com o texto
  em `attrs.noteDoc`. Por isso ela viaja no mesmo JSON do corpo, sem tabela à
  parte.
- **Limitações atuais:**
  - uma nota longa demais para caber na página não continua na página
    seguinte (Word: "continuação da nota");
  - tabelas dentro de notas são preservadas no DOCX, mas não são desenhadas.

### Notas de fim

- **Editor:** **Referências → Inserir Nota de Fim**, ou Ctrl+Alt+D. A edição
  é a mesma da nota de rodapé (duplo clique, Esc).
- **Página:** as notas de fim ficam logo depois do texto, no fim do
  documento, com o separador de 2". Quando não cabem, continuam nas páginas
  seguintes, bloco a bloco. A tela e o PDF usam a mesma composição.
- **Numeração:** própria, separada da das notas de rodapé; romanos minúsculos
  (i, ii, iii) por padrão, ou o formato de `w:endnotePr`.
- **DOCX:** importa e exporta `endnotes.xml`, com os estilos `EndnoteText` e
  `EndnoteReference`. Uma nota de fim apagada sai do arquivo.
- **API:**
  - `officeInsertEndnote(c, text:)`;
  - `officeEndnoteList(c)`;
  - `officeFootnoteList(c, all: true)` lista as duas;
  - `officeSetFootnoteText`, `officeDeleteFootnote` e `officeGoToFootnote(c,
    endnote: true)` valem para as duas.
- **Modelo:** é o mesmo átomo `footnote`, com `kind: 'endnote'` e `noteId`
  com prefixo `e` (`e3`), para não colidir com as notas de rodapé.

## 5b. Comentários

- **Editor:**
  - **Revisão → Novo Comentário**, **Inserir → Comentário**, ou Ctrl+Alt+M;
  - sem seleção, o comentário vai na palavra do cursor;
  - o trecho comentado aparece realçado, com uma marca no ponto do
    comentário;
  - o painel **Comentários** (Revisão → Mostrar Comentários) fica à direita
    das páginas, com um cartão por comentário (autor, data e texto
    editável). Clicar no cartão seleciona o trecho, e o cartão do trecho em
    que está o cursor fica destacado;
  - Revisão → **Excluir** (este ou todos), **Anterior** e **Próximo**.
- **Autor:** `OfficeWordEditorOptions(userName: 'Maria Silva', userInitials:
  'MS')`. Sem iniciais, elas são derivadas do nome.
- **DOCX:**
  - importa e exporta `comments.xml`, com autor, data e iniciais;
  - um comentário intocado volta byte a byte;
  - um comentário editado mantém o `w14:paraId` (o vínculo das respostas);
  - um comentário apagado sai do arquivo, junto com os marcadores do trecho
    e as entradas em `commentsExtended`/`commentsIds`/`commentsExtensible`;
  - comentários de `.doc` também chegam como comentários.
- **PDF:** sai sem marcação (sem realce e sem balões), como o "Sem
  marcação" do Word.
- **API** (exportada por `package:dart_quill/dart_quill_office.dart`):
  - `officeInsertComment(c, text:, author:)`;
  - `officeCommentList(c)`, com id, autor, data, texto e trecho;
  - `officeSetCommentText(c, id, texto)`;
  - `officeDeleteComment(c, id)` e `officeDeleteAllComments(c)`;
  - `officeSelectComment(c, id)` e `officeGoToComment(c, forward:)`.
- **Limitações:** as respostas e o estado "resolvido"
  (`commentsExtended.xml`) são preservados, mas aparecem como comentários
  independentes e não há botão de resolver.

## 5c. Formas, WordArt, caixas de texto, Letra Capitular e campos

- **Formas (Inserir → Formas):**
  - galeria com cerca de 120 formas do Word, em 8 categorias (linhas,
    retângulos, formas básicas, setas largas, fluxograma etc.);
  - a aba de formato da forma tem: Alterar Forma, Preenchimento, Contorno
    (cor, espessura, traço), Setas, Estilos de WordArt e Girar/Inverter;
  - autoformas de arquivos DOCX e `.doc` são desenhadas na tela e no PDF;
  - as cores do tema (`schemeClr`, `wps:style`) são resolvidas pelo
    `theme1.xml` do pacote;
  - forma intocada volta com o XML original; editada, só os atributos
    alterados são reescritos.
- **WordArt (Inserir → WordArt):**
  - os 15 estilos da galeria do Word;
  - os efeitos `w14` (contorno, preenchimento, sombra, brilho, reflexo)
    sobrevivem à edição e são desenhados na tela e no PDF.
- **Caixas de texto e formas ancoradas à página ou à margem:** posicionadas
  igual na tela, no PDF e na quebra de texto ao redor.
- **Letra Capitular (Inserir → Letra Capitular):**
  - opções Nenhuma, Capitular e Na Margem, com diálogo de fonte, linhas e
    distância;
  - gravada como no Word (`w:framePr w:dropCap`).
- **Data e Hora / Campo (Inserir):**
  - os diálogos do Word, com formatos pt-BR;
  - os campos ficam atualizáveis (DATE, TIME, PAGE, NUMPAGES, AUTHOR,
    TITLE...);
  - AUTHOR e TITLE ficam vazios até o integrador chamar
    `officeSetFieldDocumentInfo`.

## 6. Cabeçalho e rodapé diferentes por seção

Documentos com várias seções (por exemplo, anexo em paisagem ou capa sem
timbre) têm cabeçalho e rodapé próprios em cada seção:

- **Vincular ao Anterior** (aba Cabeçalho e Rodapé):
  - desligado, a seção passa a ter conteúdo próprio, copiado do anterior;
  - ligado, ela volta a herdar.
- **Primeira página diferente** vale por seção, como no Word.
- **API:**
  - `editor.sectionIndexOfPage(i)`;
  - `editor.isRegionLinkedToPrevious(...)`;
  - `editor.setRegionLinkedToPrevious(...)`;
  - `OfficeDocxCodec.sectionRegionsOf(snapshot, schema)`.
- **Gravação:** uma parte de cabeçalho compartilhada por duas seções nunca é
  reescrita no lugar; a seção editada ganha uma parte própria.

## 7. Hifenização em português

A hifenização usa o algoritmo de Liang com os padrões do `hyph-pt`
(licença BSD-3), como no TeX/LibreOffice. Ela vale para parágrafos com
`w:autoHyphenation` ativo.

Para usar outro idioma ou um dicionário de exceções do órgão, passe ao
compositor uma implementação de `OfficeHyphenator`, por exemplo
`OfficeLiangHyphenator(padroes, exceptions: 'li-ci-ta-ção ...')`.

## 8. PDF no servidor

```dart
final resultado = OfficePdfService(fonts: fontes).fromSnapshot(snapshot);
// ou, já buscando as fontes:
final resultado = await officeSnapshotToPdf(snapshot, fontLoader: loader);
resultado.bytes; resultado.pageCount;
```

O PDF inclui:
- os cabeçalhos e rodapés de cada seção;
- a numeração de página;
- as notas de rodapé;
- a marca-d'água e as bordas de página.

## 9. Verificação com modelos reais

`tool/office_corpus_check.dart` passa um documento por todo o ciclo:
1. conversão `.doc`;
2. importação e conferência do texto com o `document.xml`;
3. paginação comparada com as páginas que o Word gravou;
4. PDF;
5. JSON nos dois modos;
6. exportação sem edição, validada;
7. edição com nota de rodapé e campo de modelo;
8. editor montado: digitar, exportar e reimportar.

`tool/office_corpus_run.dart` roda o verificador numa pasta inteira e
resume o resultado:

```sh
dart run tool/office_corpus_run.dart resources/modelos_licitacao --out relatorio.jsonl
```

Os modelos de licitação e contratos da AGU/CGU, PGUSP, SEAD-PI e BLL (368
arquivos) ficam em `resources/modelos_licitacao/`, fora do git. Resultado
atual:
- nenhum erro de importação, exportação ou edição;
- o texto bate em todos os documentos;
- 222 de 324 têm o mesmo número de páginas do Word, e 307 ficam a no máximo
  uma página de diferença, mesmo sem as fontes originais (métricas
  compatíveis);
- o único erro é um arquivo `.docx` que não é DOCX nem DOC
  (`lista_verificacao_compras_-e_servicos_sem_m-o_14-133.docx`).

Notas de fim, comentários, autoformas e WordArt aparecem na tela e no PDF
(os comentários só na tela).

