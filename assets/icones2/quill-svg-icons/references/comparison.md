# Análise comparativa — ferramentas e skills para ícones do Quill

Data: 30/11/2026. Objetivo: criar, reconstruir e manter SVGs pequenos, editáveis e próximos da referência Word em português, incluindo comandos futuros.

A escolha mais adequada para a coleção atual é **a skill local + geometria SVG direta + VectorCraft CLI para conferência**, usando **TraceDraw para recuperar o CDR**. `generate-icons` acrescenta um método útil de projeto de bibliotecas, especialmente para uma família nova. As opções desempenham funções diferentes e não precisam competir por uma única posição.

## O que foi efetivamente verificado

| Recurso | Evidência nesta tarefa | Limite |
|---|---|---|
| Reconstrução local | 323 SVGs recompostos de fonte autocontida e comparados byte a byte | É reprodução do resultado existente, não nova geração visual |
| Renderização | 323 ícones × 5 tamanhos = 1.615 renders; pranchas revisadas | Não mede equivalência a todos os ícones do Word |
| VectorCraft 0.25.1 | Leitura, PNG de prancha, seis ciclos SVG→SVG e inicialização/listagem MCP | Não desenhamos a família pelo MCP |
| TraceDraw 0.54.1 | Leitura do CDR v27, extração SVG, seis ciclos SVG→SVG e inicialização/listagem MCP | Não operamos a janela via MCP |
| `generate-icons` | README, SKILL, formato da fonte e código do validador consultados | Skill e builder não foram executados neste projeto |
| CorelDRAW 2026 | Instalação localizada | Nenhum teste de exportação ou operação de interface |
| Projeto Rust 01 | README e ajuda da CLI consultados | Não foi executada vetorização comparativa |
| `dart_ui` | Fonte Fluent, registro Dart e disponibilidade de componentes SVG conferidos | Não testamos a renderização dos ícones no framework |
| Draw Better SVG / SVG Skill | Documentação pública consultada | Sem instalação ou execução local |

As verificações de MCP usaram processos headless temporários. Não instalaram servidores no cliente nem concederam acesso à janela aberta. Dados: `validacao-original.json`, schemas MCP e `test-results.json`, na pasta desta análise.

## Ferramentas de produção

| Opção | Papel nesta coleção | Vantagem prática | Limitação e decisão |
|---|---|---|---|
| SVG direto + scripts | Autoria, normalização e reconstrução | Controle preciso sobre paths, nomes, escala e diferenças entre versões | Exige inspeção visual; é o formato principal escolhido |
| VectorCraft CLI | Conferir estrutura, renderizar e converter | Lote reproduzível e avisos explícitos de exportação | Teste pequeno não demonstra superioridade geral; preferido na automação SVG deste trabalho |
| VectorCraft MCP | Comandos geométricos/documento e prévia | Schemas locais incluem desenho, paint, inspeção e preview | Handshake/listagem comprovados; fluxo de desenho MCP ainda não ensaiado |
| TraceDraw CLI | Recuperar o CDR fornecido | Leu o arquivo v27 sem reportar objetos ignorados | Exportação da página contém bitmap de fundo; extrair os objetos corretos |
| TraceDraw MCP | Abrir/editar/exportar via scripts | Os oito tools observados cobrem documento, script e histórico | O modelo precisa inspecionar as saídas; modo de janela tem configuração própria |
| CorelDRAW | Editor do documento nativo | O original já é CDR e o app está instalado | Sem dados locais para alegar que exporta melhor ou pior |
| Rust 01 | Alternativa se só houver bitmap | CLI documentada de vetorização | Desnecessário para vetores já existentes; não há benchmark desta tarefa |
| `dart_ui` + Fluent | Fonte vetorial e consumo futuro | 257 itens vieram da base MIT já disponível | Não é o motor/editor usado para criar todos os SVGs; respeitar a licença |
| CairoSVG + Pillow + FontTools | Raster de teste, comparação e contornos | Renderiza os mesmos arquivos em tamanhos controlados e transforma glifos em paths | Cairo tem dependência nativa; testes automáticos não julgam beleza |

A documentação oficial descreve os modos e comandos do [TraceDraw MCP](https://github.com/tracedraw/tracedraw/blob/main/docs/behavior/mcp.md) e do [VectorCraft MCP](https://github.com/storytold/vectorcraft/blob/main/docs/mcp.md). Os schemas observados localmente têm prioridade para a versão instalada.

## `generate-icons` versus esta skill

O [generate-icons](https://github.com/sergiobanhos/generate-icons) lê o design system, formaliza o estilo e propõe uma amostra antes de expandir. Sua [skill](https://github.com/sergiobanhos/generate-icons/blob/main/SKILL.md) exige autoria original, sem copiar paths de bibliotecas. É uma boa opção para iniciar uma família própria; não é um importador CDR.

| Aspecto | `generate-icons` | `quill-svg-icons` |
|---|---|---|
| Contexto | Design system de projetos variados | Biblioteca Quill/Word já existente |
| Fonte | Formas e tons declarados em JSON | SVGs completos, metadados e hashes |
| Origem | Desenhos originais exigidos pelo workflow | CDR do usuário, Fluent MIT e desenhos novos |
| Temas/componentes | Fluxo documentado para temas e frameworks web | SVG/CSS/sprite; baseline claro e contrato Dart |
| Reconstrução | Build do formato próprio | Reprodução exata dos 323 SVGs entregues |
| Verificação local | Documentação/código examinados | Scripts executados e resultados registrados |

O [validador](https://github.com/sergiobanhos/generate-icons/blob/main/scripts/validate.py) inspecionado verifica esquema, nomes, tons, área útil e SVG, aproximando curvas por amostragem. Ele não mede semelhança com Word. O [formato da fonte](https://github.com/sergiobanhos/generate-icons/blob/main/references/source-format.md) usa tons; portanto, não se deve alimentar os SVGs atuais diretamente ao builder esperando compatibilidade automática.

## Skills complementares

**Draw Better SVG:** a documentação propõe etapas de composição/geometria/estilo, renderização nos tamanhos reais e uma página de revisão com anotações. Minha avaliação é que esse método pode ajudar em ícones novos mais difíceis de acertar. Não substitui a fonte de reconstrução ou a análise de licenças. Não foi executada aqui. [Fonte oficial](https://github.com/arlinamid/draw-better-svg).

**SVG Skill:** descreve orientação para SVG de produção, abrangendo ícones e outras figuras. Pode ser uma referência geral de markup; esta skill local é mais específica sobre o CDR, os nomes do Quill e a coleção existente. Não foi executada aqui. [Fonte oficial](https://github.com/linyaosky/svg-skill).

Penpot, Pencil, Recraft, SVG Repo e Icons8 aparecem no texto anexado. Não foram instalados, testados ou necessários nesta tarefa; suas capacidades, preços e configurações não foram usados para decidir o fluxo local. Não os classifico por qualidade com base apenas na descrição anexada.

## Como interpretar os números

No teste anterior dos seis símbolos — paste, cut, bold, insertimage, comment e border-no — o SVG reexportado pelo VectorCraft teve erro RGB médio zero; o TraceDraw teve máximo 0,003, na escala 0–255. Ambos preservaram muito bem a aparência dos exemplos. Isso não prova diferença perceptível entre eles.

Método: entrada e saída SVG rasterizadas pelo mesmo CairoSVG, com tamanho 96×96 e composição sobre branco. Portanto, o teste mede alterações introduzidas pela importação/exportação, não uma comparação entre os motores internos de raster dos aplicativos. Tempos incluem iniciar processos e não servem como benchmark de desenho. `scripts/compare_tools.py` repete esse ensaio e guarda o relatório.

Também não há comparação quantitativa entre Claude Opus e GPT Astra. A utilidade da skill decorre do procedimento, das ferramentas disponíveis e dos critérios visuais, não de uma garantia de capacidade idêntica entre modelos. Um agente sem acesso a arquivos não executa o build; sem visão ou ferramenta de inspeção visual, pode validar estrutura, mas não afirmar revisão visual.

## Recomendação por situação

- **Reconstruir a coleção atual:** `library.py build` a partir da fonte incluída; nenhum app gráfico é necessário.
- **Corrigir alguns ícones:** desenhar SVG, registrar a alteração na cópia da fonte, renderizar os tamanhos reais e verificar os vizinhos.
- **Recuperar novos elementos do CDR:** TraceDraw CLI e extração por objeto; conferir ids e cores.
- **Trabalhar com editor vetorial por agente:** começar headless, descobrir schemas MCP e ensaiar um documento novo; não usar a janela real como teste implícito.
- **Iniciar outra identidade visual:** considerar o método de `generate-icons`; definir primeiro se a família deve ser totalmente original ou pode reutilizar fontes licenciadas.
- **Integrar ao editor:** conservar `.dq-icon-*`, as cores semânticas e os rótulos acessíveis; testar no app quando essa integração for solicitada.

A comparação recomenda um fluxo para esta tarefa. Ela não certifica que os ícones são oficiais da Microsoft, que todos são originais ou que um aplicativo é universalmente superior.
