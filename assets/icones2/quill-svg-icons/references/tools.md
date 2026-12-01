# Ferramentas locais, CLI e MCP

## Papéis diferentes

A skill orienta decisões; o modelo propõe/edita geometria; CLI/MCP executam operações; o renderizador permite ver a saída. Instalar uma skill não instala nem disponibiliza automaticamente um MCP. SVG escrito diretamente é o formato de trabalho principal para ícones pequenos.

`local-tools.json` registra caminhos observados em 30/11/2026. Confira a existência e `--help` antes de reutilizar em outra instalação. Caminhos com espaços precisam de aspas. Scripts usam subprocess com lista de argumentos, sem interpolação via shell.

## VectorCraft CLI: fluxo principal de conferência

```sh
VC="/Volumes/ssd_dock/tools/vectorcraft-cli-0.25.1-macos-universal/vectorcraft-cli"
"$VC" --help
"$VC" info work/icone.svg
"$VC" --safe-mode convert work/icone.svg work/icone-roundtrip.svg
"$VC" --safe-mode convert work/icone.svg work/icone-preview.png --scale 4
```

Confira as dimensões reais do PNG: a conversão interpreta as unidades da entrada e opções como ppi/scale. Para comparar pixels, normalize explicitamente ambas as imagens ao mesmo tamanho. Não conclua fidelidade pelo tamanho do arquivo exportado.

Para repetir a comparação utilizada:

```sh
work/icon-venv/bin/python "$SKILL/scripts/compare_tools.py" \
  --icons work/reconstruido --out work/comparacao
```

O script faz seis ciclos por ferramenta e guarda SVGs, saídas do processo e erro médio RGB. Não compara diretamente o renderizador interno de cada app: ambos os SVGs resultantes são rasterizados com CairoSVG a 96 px sobre branco.

## TraceDraw: entrada CDR

O executável `tracedraw-cli` oferece `info`, `convert`, `thumbnail` e outros comandos; a interface MCP pertence ao executável `tracedraw`.

```sh
TD="/Applications/TraceDraw.app/Contents/MacOS/tracedraw-cli"
"$TD" info "/Volumes/ssd_dock/MyProjectsDart/dart_quill/assets/icones.cdr"
"$TD" convert work/icone.svg work/icone-tracedraw.svg
```

O CDR v27 informado tinha duas páginas, 47 objetos no resumo, zero ignorados. Os 37 ícones aproveitados vieram da primeira página; não confunda contagem de objetos internos com contagem de ícones finais.

## MCP sem configuração global

Comandos de processo, se o cliente já permitir um servidor stdio:

```sh
"/Applications/TraceDraw.app/Contents/MacOS/tracedraw" --mcp
"/Volumes/ssd_dock/tools/vectorcraft-cli-0.25.1-macos-universal/vectorcraft-cli" --safe-mode mcp --headless
```

Inicialize o protocolo e consulte `tools/list`. Use o schema retornado, não invente parâmetros baseando-se no nome da ferramenta. `references/tracedraw-mcp-schema.json` e `vectorcraft-mcp-schema.json` guardam os schemas observados para consulta offline. Confirme-os novamente se a versão mudar.

Em 30/11/2026, inicialização e listagem responderam nas versões TraceDraw 0.54.1 e VectorCraft 0.25.1. Os servidores foram encerrados ao final. Não houve desenho via MCP nesse teste, alteração da configuração global do cliente ou conexão à janela do usuário.

TraceDraw disponibilizou `new_document`, `open`, `run_script`, `document_info`, `export`, `save`, `undo`, `redo`. Para desenhar, consulte o schema de `run_script` e a documentação do objeto JavaScript, inspecione o documento e exporte para arquivos de trabalho. [Documentação oficial](https://github.com/tracedraw/tracedraw/blob/main/docs/behavior/mcp.md).

VectorCraft disponibilizou, entre outras, `draw_path`, `draw_shape`, `set_paint`, `doc_inspect`, `render_preview`, `command_list`, `command_run`, `command_batch`, `export`. As coordenadas do servidor são pontos no espaço do documento; o novo documento informado era 612×792. Ajuste a prancheta/unidades explicitamente antes de criar uma grade de ícones. [Documentação oficial](https://github.com/storytold/vectorcraft/blob/main/docs/mcp.md).

`tracedraw --mcp-window` atua na janela aberta e requer a opção de permitir edição por agentes nas preferências. É outro modo: não o habilite como consequência implícita de gerar arquivos. O fluxo headless já atende a reconstrução desta coleção.

## CorelDRAW, 01 e dart_ui

CorelDRAW 2026 estava instalado; não foi operado nem comparado por exportação. Use quando a tarefa pedir edição manual/nativa do CDR, preservando o original.

O projeto Rust 01 fornece `vector01-cli vectorize` para bitmap→vetor. Só é candidato quando faltar geometria vetorial, e o resultado exige revisão de curvas. Não foi usado na criação desta coleção, nem teve benchmark de qualidade aqui.

`dart_ui` foi fonte de glifos Fluent e possui componentes SVG. Ele não foi usado como renderizador do teste. Não execute validações de todo o framework para uma entrega que altera apenas assets; ao integrar no app, aí confira o comportamento real do consumidor.
