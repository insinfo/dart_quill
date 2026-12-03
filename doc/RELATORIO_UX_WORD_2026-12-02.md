# Auditoria de experiência do editor avançado — 02/12/2026

## Referência e escopo

Referência principal: Microsoft Word para macOS, em português (Brasil), aberto e inspecionado pelo desktop nesta sessão, além das capturas fornecidas pelo usuário. Diferenças de comportamento, atalhos, diálogos, iconografia, alinhamento e recursos são bugs de compatibilidade. Este documento não certifica paridade integral com o Word.

Aplicação executada: `example/office_editor`, em `http://localhost:8080`, com `dart run build_runner serve web:8080`. Testes manuais pelo navegador integrado, mouse, teclado e área de transferência; testes adicionais em Chrome real. Documento inicial: demonstração de 34 páginas. As edições manuais foram feitas em documentos de teste. O documento real aberto pelo usuário foi preservado na aba original; uma segunda aba recebeu uma cópia para testar caixas de texto. Alterações locais que já existiam no checkout foram preservadas.

## Correções reproduzidas e retestadas

| ID | Problema anterior | Correção e evidência |
|---|---|---|
| UX-01 | Inserir exibia ícone + emoji simultaneamente; menus escondiam rótulos e cortavam nomes dos grupos. | Um ícone por comando, rótulos textuais, tamanhos maiores nos comandos principais e linhas compactas nos grupos de três comandos. Ver capturas abaixo. |
| UX-02 | Digitar a primeira letra em Localizar devolvia o foco ao documento. Navegar para página distante também roubava o foco. | A projeção da seleção preserva o campo externo focado e seu caret, inclusive durante rolagem e paginação. Busca manual por “Seção 24”, com 25 ocorrências, chegou à página 32. |
| UX-03 | Escape ao fechar Localizar deixava o foco no corpo da página web. | Fechamento devolve o foco e a seleção ao editor. |
| UX-04 | Diálogos abriam sem foco inicial e não continham a navegação por teclado. | Foco inicial, Tab/Shift+Tab cíclicos, Ctrl+Tab entre abas, Enter para confirmar, Enter em Cancelar para cancelar e Escape com retorno ao documento. Atalhos do documento não atravessam o modal. |
| UX-05 | Ctrl+A criava AllSelection no modelo, mas não uma seleção nativa utilizável. | Mapeamento dos extremos da seleção total, preservação das fronteiras no modelo e retorno ao início ao substituir todo o documento. Validado Ctrl+A → Backspace → colar texto e desfazer. |
| UX-06 | Ctrl+D não abria Fonte. | Atalho abre o diálogo Fonte e mantém a seleção; Enter aplica, desfazer restaura. |
| UX-07 | Tab na última célula não acrescentava linha, ao contrário do Word. | Acrescenta linha e posiciona o caret na primeira célula numa transação. Teste manual: tabela 2×2 passou a 3×2 e recebeu “A3”. Testes antigos que exigiam a divergência foram atualizados. |
| UX-08 | Contagem concatenava palavras entre parágrafos e células. | Usa separadores de bloco ao contar. O documento manual passou de 8 para 13 palavras após inserir A1/B1/A2/B2/A3. A demonstração passa de 21.388 para 21.989 palavras. |
| UX-09 | Configurar Página mostrava medidas vazias: HTML number rejeitava `2,00` em value e `0,1` em step. | Normalização no contrato HTML; o navegador continua apresentando vírgula conforme locale. Confirmar sem editar preserva medidas originais em twips. |
| UX-10 | Layout tinha Quebras abaixo de Margens, ícones pequenos e menus sem miniaturas. | Cinco comandos alinhados em uma linha; ícones de 28 px; previews com proporções de página/margens; campos de recuo e espaçamento separados e com unidades. |
| UX-11 | Menus não ofereciam navegação consistente por teclado. | Foco inicial; setas, Home/End, Enter/Espaço e Escape. Testado Margens → seta para Estreita → Enter; escolha altera o layout. |
| UX-12 | Cursor vertical gigante ao lado da caixa selecionada no cabeçalho. | A seleção de nó mantém o foco para operações sobre o objeto, mas oculta o caret nativo. Seleção textual restaura o caret normal. Reproduzido na aba original e retestado na cópia. |
| UX-13 | Duplo clique não abria edição in-place. | Selecionar sem alterar o documento não recria o DOM quando a janela de páginas é a mesma. O elemento permanece entre os cliques e o navegador entrega dblclick. Testados entrada, seleção total, duas linhas de texto, Escape e reentrada. |
| UX-14 | Texto antigo aparecia por baixo da superfície de edição. | A projeção antiga da caixa é ocultada durante a edição; a região ativa substitui sua cópia do cabeçalho. A faixa de edição inclui a altura dos objetos flutuantes. |
| UX-15 | Botão direito no cabeçalho abria menu do navegador e faltava Editar Texto. | O menu do editor também recebe eventos das superfícies de cabeçalho e caixa; Editar Texto entra na caixa selecionada. Testado manualmente no cabeçalho. |
| UX-16 | Salvar com caixa ainda em edição não incluía o texto pendente. Fechar o cabeçalho deixava a sessão da caixa ativa. | Flush antes de exportar; fechamento/troca da região grava a caixa primeiro. DOCX baixado com a caixa ainda aberta contém as duas linhas novas em `word/header2.xml`; foco permaneceu na caixa. |
| UX-17 | Exportar reserializava cabeçalhos/rodapés não editados. | Só variantes efetivamente alteradas são enviadas ao codec. XML de quatro partes de região do corpus foi comparado byte a byte após exportações síncrona e assíncrona. |
| UX-18 | Editar uma região e salvar podia perder imagens do timbre. | Relações de imagens e hyperlinks são resolvidas e gravadas na parte de cabeçalho/rodapé correspondente, em vez de `document.xml`. Teste de importar → editar cabeçalho → exportar → reimportar preserva os data URIs das imagens. |
| UX-19 | Régua continuava usando as margens da página ao selecionar/editar caixa de texto ou célula. | Origem, faixa branca, recuos e tabulações passam a usar os limites internos do objeto/célula. Divisas da tabela continuam visíveis. Arrastar recuo da caixa entra no editor dela e não modifica o parágrafo da âncora. Voltar ao corpo restaura as margens da página. |
| UX-20 | Moldura do cabeçalho e régua ficavam deslocadas após redimensionar a janela ou mudar a barra de rolagem. | ResizeObserver recalcula superfícies, adornos e régua quando canvas/páginas mudam de tamanho. Na janela de 1.000 px, página em x=95,6406 e moldura em x=95,5938: diferença inferior a 0,05 px, em vez do deslocamento de aproximadamente 112 px reproduzido antes. |
| UX-21 | Texto parecia apagado ao levar a caixa para cima da distância inicial do cabeçalho. | O texto permanecia no DOM/modelo; era recortado porque a superfície começava na distância do cabeçalho, não na borda física da página. A superfície passa a incluir essa faixa superior, mantendo o conteúdo normal na distância configurada. Teste manual com offsetY negativo preserva todas as linhas. |
| UX-22 | Entrar no cabeçalho deslocava o timbre e a caixa 18 px para cima. | `overflow:hidden` permitia rolagem automática interna quando o caret recebia foco. A região usa `overflow:clip`, que não cria área rolável. Antes/depois de entrar, topo da caixa permanece em 229,71875 px. |
| UX-23 | Redimensionar pelas alças superiores/esquerdas mostrava uma posição durante o arrasto e gravava outra. | Tamanho e deslocamento são gravados juntos, compensando o alinhamento horizontal. No teste manual NW, topo passou de 229,72 para 188,73 px, mantendo direita em 953,70 e base em 305,38 px. Um Cmd+Z restaurou a geometria anterior. O gesto inicia um evento separado de histórico. |
| UX-24 | Aba Exibir inexistente; faltavam ajuste à página, diálogo de zoom e controle de réguas. | Exibir agora oferece Foco/Esc, Régua, Linhas de Grade, Zoom, 100%, Uma Página e Largura da Página. Diálogo com presets, porcentagem, OK e Cancelar. Zoom mantém histórico/seleção e também escala editores ativos de cabeçalho e caixa. Outros comandos de Exibir continuam pendentes. |
| UX-25 | Barra de status ignorava a seleção e não contava texto das caixas. | Conta seleção do editor ativo, inclusive caixa e células; seleção da caixa do documento real mostra 12 palavras. Sem seleção volta ao total; selecionar imagem conserva o total. Contagem total usa texto das caixas do corpo, com separadores. |
| UX-26 | Véu modal cancelava a ativação nativa de rádios/checkboxes. | Cliques dentro do diálogo não chegam ao cancelamento do véu; leitura/escrita usa `checked`. O teste de preset 150% falhou antes da correção e passou depois; Enter confirma, Escape cancela. |
| UX-27 | Faltava Painel de Navegação; a busca era um popup que podia fechar ao trocar a ribbon. | Barra lateral persistente com Páginas, Títulos e Localizar; checkbox em Exibir e clique no status da página. Miniaturas reais renderizadas sob demanda, mapa hierárquico com recolhimento e resultados com trechos destacados. Navegação não modifica o documento. |
| UX-28 | Barra de palavras não abria estatísticas detalhadas. | Clique abre Contar Palavras com páginas, palavras, caracteres com/sem espaços, parágrafos e linhas; respeita seleção, inclusive caixa e editor in-place. Opção de incluir caixas; Tab, Enter e Escape. Caixa do cabeçalho real: 12 palavras, 75 caracteres sem espaços, 84 com espaços, 4 parágrafos e 4 linhas. Precisão integral frente ao Word segue pendente. |
| UX-29 | Na primeira implementação das miniaturas, clicar na página 140 deixava o status em 139. | Corrigido o deslocamento que omitia o espaço inicial do canvas; verificado manualmente Página 140 de 140, retorno à página 1 e teste Chrome da página 2. Miniaturas usam escala visual para preservar proporção das bordas de tabela. |
| UX-30 | Estatísticas da caixa selecionada incluíam o parágrafo e a linha de sua âncora; seleção começando na segunda linha contava também a primeira. | Contagem da caixa usa seu documento interno e suas linhas; intervalos de linha respeitam a fronteira inicial da seleção. Regressões específicas cobrem ambos os casos. |
| UX-31 | Clique em outra imagem/texto deixava a edição da caixa ativa; o corpo não recebia duplo clique para sair do cabeçalho. | Clique em outra projeção grava a caixa e posiciona a seleção no destino. O corpo continua protegido contra edição no modo cabeçalho, mas recebe o duplo clique que encerra esse modo e retorna o caret ao ponto clicado. Testado no DOCX real. |
| UX-32 | Editar caixa no corpo esmaecia o documento inteiro; alças desapareciam durante a edição. | Esmaecimento restrito ao modo cabeçalho/rodapé. Oito alças permanecem durante edição interna; iniciar arrasto pela alça grava o texto e seleciona o objeto antes do gesto. Controles de fonte mantêm a sessão ativa. |
| UX-33 | Alças circulares azuis e contorno tracejado ao redor de todo o cabeçalho divergiam das capturas do Word. | Alças quadradas brancas com bordas cinza; limite inferior azul do cabeçalho e etiqueta azul. Ausência de rotação/âncora e demais diferenças continuam abertas. |
| UX-34 | Duas edições rápidas da caixa eram desfeitas juntas; desfazer o conteúdo recém-digitado também desfazia a inserção da caixa. | A gravação da sessão fecha os grupos de histórico antes e depois. Cada sessão fica independente da inserção e das ações adjacentes; regressões verificam dois desfazeres e dois refazeres. |
| UX-35 | Digitar, desfazer tudo dentro da caixa e sair criava uma alteração sem efeito no documento. | Comparação estrutural do conteúdo, além da identidade: uma sessão que retorna ao texto original não grava nem acrescenta evento de histórico. |
| UX-36 | Cmd+Shift+Z abria a barra de formatação textual no canto superior esquerdo, sobre a ribbon. | O término de seleção por teclado é reconhecido apenas nas teclas de seleção. Seleção de objeto não abre barra textual; sem geometria ou ponteiro, não se inventa a posição (0, 0). Cmd+A dentro da caixa continua abrindo a barra junto ao texto. |
| UX-37 | Régua vertical continuava com a área útil da página ao selecionar ou editar uma caixa. | Origem e faixa branca acompanham os limites internos da caixa, inclusive no cabeçalho e com zoom. Ao sair, voltam à página. A referência foi conferida no Word local. |
| UX-38 | Régua vertical não mudava de página ao editar cabeçalho de outra página/seção; a numeração era deslocada em relação à margem. | Usa a página da região ativa e sua configuração de seção. Marcações partem da origem útil, com conversão exata de centímetros para twips em ambas as réguas; tabulações só arredondam ao gravar no modelo. |
| UX-39 | Ao rolar, a régua contextual podia incorporar a posição antiga da superfície do cabeçalho. | Superfícies são reposicionadas antes de réguas e alças. Regressão Chrome com rolagem de 60 px falhou antes e passou depois; verificação manual adicional com rolagem de 720 px manteve os recuos internos alinhados. |
| UX-40 | Cabeçalhos e rodapés criados na sessão desapareciam ao exportar DOCX; documento novo e snapshot também omitiam regiões. | Exportação cria partes, relações, content types e referências de seção. Três caminhos de origem e versões síncrona/assíncrona cobertos; criado, baixado e reaberto no navegador e no Word. |
| UX-41 | Primeira página e pares/ímpares não persistiam; ativar uma variante ausente podia editar o cabeçalho padrão. | Flags gravadas no DOCX; variantes ausentes começam vazias, sessão muda para a região correta e conteúdo padrão permanece. Alternar, editar, salvar e reabrir verificados. |
| UX-42 | Leitura de settings usava nome fixo, ignorando o relacionamento OPC quando a parte tinha outro nome. | Reader síncrono e assíncrono resolvem a parte pelo relacionamento. Configuração de pares/ímpares preservada ao reabrir `settings1.xml`. |
| UX-43 | Digitar após Ctrl+A deixava a primeira letra no final da frase, no corpo, cabeçalho e caixa. | O caret passa a usar o fim efetivo da inserção, incluindo o parágrafo criado ao substituir todo o documento. Três regressões Chrome falharam antes (caret 1 em vez de 2 após “T”) e passaram depois. |
| UX-44 | Ctrl+A seguido de Enter não substituía o conteúdo; o laço tentava dividir a posição 0 fora do parágrafo. | A divisão usa uma posição textual válida no documento após a remoção, e o caret segue o fim da divisão. Regressão Chrome falhou antes e passou depois; Shift+Enter também retestado. |
| UX-45 | Os cinco comandos de Arquivo apareciam apenas como texto, sem ícones. | Aplicados os glifos existentes de abrir, PDF, salvar como e baixar, com rótulos permanentes e botões grandes alinhados. Fonte e geometria verificadas no Chrome, além de captura do aplicativo compilado. |
| UX-46 | Régua vertical sem marcadores para ajustar a altura das linhas da tabela selecionada. | Marcadores acompanham as bordas projetadas na página ativa, inclusive no cabeçalho e com zoom. Arrasto altera a linha indicada ao soltar; Escape/pointercancel e clique parado não alteram o documento. Altura persiste no DOCX. |
| UX-47 | Desfazer o redimensionamento podia apagar também a tabela recém-inserida no cabeçalho. | A operação de altura inicia um grupo próprio no histórico. Regressão falhou antes e passou após separar o gesto da inserção anterior. |
| UX-48 | Alterar margens pelo menu/régua ou por Configurar Página apagava colunas, cor, bordas e marca-d’água; a ação direta também perdia a grade de texto. | Os dois caminhos agora copiam a configuração existente e alteram somente os campos informados. Duas regressões falharam antes e passaram após a correção; verificados layout visual e round-trip de colunas, grade e bordas no DOCX. |
| UX-49 — implementação corrigida; comparação visual com Word pendente | Cor da página e marca-d’água configuradas na aba Design não eram gravadas na exportação DOCX. | Cor RGB e marca textual VML passam pelos caminhos novo, snapshot e bytes síncrono/assíncrono. Reabertura manual do DOCX confirma fundo e MINUTA; preservados timbre, palavras, imagens/links nos testes. Abertura do arquivo produzido no Word ainda não verificada; ver rodada 15. |
| UX-50 | Cor da página mudava somente a seção do cursor, divergindo da propriedade global `w:background` do DOCX. | A alteração/remoção propaga somente a cor a todas as seções, preservando dimensões e margens individuais. Regressão com capa/corpo/anexo falhou antes e passou depois. |
| UX-51 | Aba Design tinha ícones pequenos sem nomes visíveis e Cor da Página usava o caractere `▤`. | Três comandos grandes com ícones da fonte e nomes visíveis. Teste em Chrome verifica carregamento dos glifos, tamanho de 28 px e ausência de sobreposição a 560 e 1.100 px. |
| UX-52 — corrigido no cenário reproduzido | Exportar e reabrir a demonstração mudava a paginação de 34 para 22 páginas; títulos pretos reabriam azuis e menores. | O DOCX de documento novo agora recebe os estilos efetivamente usados pelo compositor: Arial 12 e títulos pretos nos tamanhos exibidos. Exportação/reabertura manual manteve 34 páginas e 21.989 palavras. Teste compara a geometria de todas as páginas. Paridade com a paginação nativa do Word continua pendente. |
| UX-53 — corrigido | Documentos novos/Delta só tinham cartões fixos; criar e modificar estilos exigia importar DOCX antes. Alterar Normal também ignorava parágrafos sem styleId. | Catálogo inicial real com Normal e Título 1–6, compartilhado com a exportação; criação/modificação e persistência de estilos no primeiro DOCX. Normal atualiza também seus parágrafos implícitos. |
| UX-54 — corrigido | Listas HTML dos diálogos exibiam uma opção, mas entregavam string vazia ao confirmar: fonte/base/alinhamento/entrelinha do estilo se perdiam. | O adaptador DOM lê e escreve HTMLSelectElement, inclusive no proxy de evento. Regressão em Chrome confirma seleção nativa, confirmação e exportação/reimportação. |
| UX-55 — corrigido | Criar estilo a partir de um título novo mostrava Arial 12 sem negrito, embora a tela desenhasse Arial 24 em negrito. A ribbon também mostrava o tamanho incorreto. | A leitura efetiva do tamanho usa a mesma escala de títulos do compositor; a criação reconhece o negrito do título quando não há valor explícito. |
| UX-56 — corrigido no corpo | Desfazer Modificar Estilo restaurava os parágrafos, mas deixava o catálogo alterado; renomear/remover da galeria não tinham histórico e criar um estilo não era desfeito por inteiro. | Definições e parágrafos entram no mesmo evento reversível. Criar/aplicar no corpo é uma única operação; renomear e remover têm eventos próprios. Exportar após desfazer usa a definição restaurada. Históricos entre corpo/regiões continuam separados. |
| UX-57 — corrigido para propriedades editáveis no corpo | Alterar um estilo base não atualizava seus derivados. Renomear/editar podia gravar os valores herdados como próprios. A lista de bases permitia ciclos. | Catálogo separa propriedades declaradas de resolvidas; recompõe cadeias e parágrafos derivados, preservando overrides explícitos. XML dos derivados não tocados permanece intacto. Diálogo exclui o próprio estilo e seus descendentes; API rejeita ciclos. |
| UX-58 — corrigido no cenário reproduzido | Após mudança global de fonte/tamanho, a paginação reaproveitava páginas antigas: a demonstração mostrava 35 páginas e reabria com 43. | Convergência de sufixo só ocorre após a última posição alterada; operações sem faixa segura recompõem o documento. Reteste manual manteve 43 páginas antes/depois do DOCX. |
| UX-59 — corrigido no fluxo de estilos | Aplicar/modificar estilo não solicitava as novas faces ao fontLoader; elas só eram solicitadas ao abrir o documento. | Ações de estilo solicitam as faces usadas após a alteração. Teste com loader confirma a solicitação. Essa correção isolada não resolveu UX-58; a causa da paginação era o reaproveitamento incorreto. |

## Testes manuais realizados

| Fluxo | Resultado observado |
|---|---|
| Abrir demonstração e paginar | 34 páginas, documento acessível. |
| Localizar consulta com vários caracteres | Consulta mantida integralmente; foco preservado. |
| Enter / Shift+Enter na busca | Avança / retorna entre ocorrências. |
| Escape na busca e nos diálogos | Fecha e devolve foco ao documento. |
| Ctrl+A e Backspace | Documento inteiro removido, mantendo uma página vazia editável. |
| Colar texto com acentos e duas linhas | Texto e parágrafos preservados. |
| Ctrl+B / Ctrl+I / Ctrl+U | Negrito, itálico e sublinhado visíveis na seleção e na ribbon. |
| Ctrl+Z / Ctrl+Y | Desfaz e refaz formatação. |
| Ctrl+D | Abre Fonte com foco inicial. |
| Inserir → Tabela → 2×2 | Tabela inserida; abas contextuais aparecem. |
| Tab entre células e no fim | Navegação entre células e criação da terceira linha. |
| Exportar DOCX e reabrir pelo seletor de arquivo | Duas linhas de texto, tabela 3×2 e 13 palavras preservadas; sem erros de console. |
| Exportar PDF | Arquivo de uma página; renderização inspecionada, tabela, acentos, cabeçalho e rodapé presentes. |
| Layout → Orientação → Paisagem | Página e régua mudam de largura; demonstração repaginada para 36 páginas. |
| Layout → Margens Personalizadas | Valores aparecem; Escape cancela. |
| `?mode=view` | Sem botões de edição e sem elementos contenteditable=true. |
| `?mode=flow` | Barra compacta e superfície de edição presentes; não certifica equivalência ao Layout da Web do Word. |

## Comparação direta com o Word do usuário e pendências

O Word instalado foi aberto em um documento descartável. A aba Layout e o menu Margens foram inspecionados via acessibilidade e screenshot do desktop.

- **Preset Normal:** nesta instalação, 2,5 cm superior/inferior e 3 cm esquerda/direita. A referência local prevalece sobre a documentação genérica da Microsoft que descreve margens de uma polegada. O preset foi restaurado para esses valores; Moderada mostra 1,91 cm nas laterais.
- **Layout:** Word usa uma linha de controles grandes alinhados, miniaturas no menu Margens, ícones distintos em Retrato/Paisagem, grupos Recuar e Espaçamento com unidades visíveis, e grupo Organizar. Corrigidos a sobreposição de Quebras/Margens, os tamanhos dos ícones, as miniaturas de Margens/Orientação/Tamanho e as unidades cm/pt. Ainda faltam Margens Espelhadas e os comandos completos de Organizar.
- **Recursos ausentes nas capturas do editor:** abas Desenhar, Referências, Correspondências e Revisão; comandos como equações, formas, notas de rodapé, sumário, comentários e controle de alterações não estão disponíveis na ribbon atual. Ausência é pendência de compatibilidade, não teste aprovado.
- **Exibir:** implementados os controles de UX-24. Painel de Navegação implementado em UX-27. Ainda faltam modos equivalentes a Web/Rascunho/Contorno, múltiplas páginas, organização/divisão de janelas e demais comandos do Word. O diálogo Zoom ainda não tem a prévia visual do Word.
- **Diálogos:** corrigir a navegação não torna seus campos e organização idênticos aos do Word; Fonte, Configurar Página e Localizar/Substituir ainda precisam de comparação de conteúdo e estrutura.

### Diferenças que continuam abertas

- **Decoração e fidelidade (UX-49/52):** cor RGB e marca textual já são gravadas/lidas. Falta comparar visualmente o DOCX produzido no Word, cobrir marcas por variante/seção, opacidade e tamanho automático do Word. Gradientes/cores de tema continuam sem representação editável própria. A mudança de 34 para 22 páginas ao reabrir a demonstração foi corrigida na rodada 16 (UX-52). Ainda falta comparar a paginação produzida pelo Word nativo.

- A primeira captura mostrava Word com 51 páginas e o editor com 140; capturas posteriores mostram **140 no próprio Word**. Portanto 51 versus 140 não basta para concluir um erro de paginação: é necessário comparar o mesmo arquivo/estado após a paginação terminar. A cópia exportada antes das correções de relações abriu com 137 páginas; essa rodada não certifica fidelidade completa de round-trip do documento real.
- A contagem da seleção foi corrigida (UX-25), mas o algoritmo ainda separa palavras por espaços. A diferença do total real em relação ao Word, regras de pontuação/campos/notas continuam pendentes. O diálogo Contar Palavras foi implementado em UX-28, mas ainda exige comparação de todas as regras de campos, notas, caracteres compostos e seleção de células descontínuas. A opção atual cobre caixas de texto; não oferece notas de rodapé/fim ainda ausentes no editor. Não se declara equivalência exata do total.
- Linha azul/etiqueta do cabeçalho e alças quadradas corrigidas em UX-33. A régua horizontal é contextual à caixa/célula (UX-19) e a vertical acompanha a caixa (UX-37). Marcadores e arrasto de alturas de linhas implementados em UX-46. Arrasto das margens verticais, casos complexos de mesclagem/linhas divididas e equivalência de todos os modificadores do gesto ainda estão pendentes.
- O adorno ainda carece de alça de rotação e âncora visual. O menu de objetos ainda não tem toda a estrutura de Agrupar/Trazer para Frente/Enviar para Trás/Formatar Forma do Word.
- A edição entra por duplo clique ou Editar Texto e sai com Escape, clique em outra parte do documento ou fechamento da região. Sessões rápidas agora têm grupos separados de desfazer (UX-34), mas salvar cada sessão no documento continua sendo uma única transação. Essa limitação foi corrigida na rodada 24: o histórico interno agora é preservado e integrado à sequência do documento. Seleções complexas também exigem cobertura adicional.
- Criação e exportação de regiões/variantes implementadas em UX-40–42. Ainda falta modelar cabeçalhos/rodapés independentes por seção e “Vincular ao anterior”: a UI usa um conjunto global por tipo e o codec associa partes novas à seção final. Documentos com várias seções exigem essa ampliação; não há declaração de equivalência nesse caso.
- Delta Quill exporta o corpo; não preserva o pacote completo de layout/cabeçalhos/rodapés. Foi inadequado como cópia fiel do documento real; a reprodução de cabeçalho foi feita via DOCX.
- Não há declaração de paridade integral de atalhos macOS, diálogos ou recursos com o Word. As abas e recursos ausentes listados acima continuam bugs de compatibilidade.

### Documento real e evidências da segunda rodada

A aba original com o documento do usuário não foi recarregada nem substituída. As capturas abaixo são da cópia de teste: ela foi gerada **antes** da correção das relações das imagens do cabeçalho e já estava sem o timbre. Isso não é evidência de recuperação dessa imagem na cópia antiga; a preservação após a correção foi verificada separadamente com o corpus DOCX e comparação dos dados das imagens.

![Edição dentro da caixa](screenshots/ux-2026-12-02/caixa-edicao-in-place.jpg)

![Seleção sem cursor gigante](screenshots/ux-2026-12-02/caixa-selecionada-sem-cursor.jpg)

![Layout e miniaturas de margens](screenshots/ux-2026-12-02/layout-margens-corrigido.jpg)

## Terceira rodada: régua, geometria e Exibir

Reimportado o arquivo original de `resources/PGCTIC1_-_TR_-_SISTEMA_GESTAO_PUBLICA__Recuperação_Automática_.docx` em uma terceira aba de teste. O timbre e a caixa estão presentes; 140 páginas. As abas anteriores, inclusive a cópia que o usuário estava editando, não foram recarregadas nem substituídas. A aba de teste foi deixada aberta na versão atualizada.

Verificações manuais adicionais:

- Caixa selecionada e caixa em edição: origem da régua dentro da caixa; Cmd+A seleciona seu texto; status mostra 12 palavras.
- Célula “Serviço / Mês”: origem e recuos da régua acompanham a célula, mantendo marcadores de colunas.
- Janela de 1.000 px e retorno ao tamanho normal: cabeçalho/régua permanecem alinhados. Override de viewport removido ao terminar.
- Diálogo Zoom → 150% → OK: caixa continua selecionada, régua contextual e status em 150%. Retorno a 100%.
- Desmarcar/marcar Régua: esconde/restaura; Foco → Escape: restaura a interface.
- Arrastar canto superior esquerdo para próximo da borda física do papel: texto inteiro visível com offset negativo; Cmd+Z restaura tamanho e posição.
- Sem erros de console observados na aba da versão final.

![Régua contextual e seleção dentro da caixa](screenshots/ux-2026-12-02/regua-contextual-caixa.jpg)

![Régua da célula ativa](screenshots/ux-2026-12-02/regua-contextual-celula.jpg)

![Caixa ampliada para cima preservando o texto](screenshots/ux-2026-12-02/caixa-redimensionada-texto-preservado.jpg)

![Aba Exibir e diálogo de zoom](screenshots/ux-2026-12-02/exibir-dialogo-zoom.jpg)

## Quarta rodada: navegação e estatísticas

Inspecionado o painel lateral da instalação local do Word, com miniaturas e abas de navegação. A implementação oferece páginas, títulos e busca; revisão e reorganização de seções por arrastar continuam ausentes. A estrutura exata dos controles ainda difere do Word para macOS e permanece pendência visual.

Usada a terceira aba de testes, recarregada e reimportada a partir do DOCX original em `resources`. As abas originais do usuário foram preservadas. O arquivo em disco não foi sobrescrito.

- Miniaturas reais do timbre, caixa e tabelas; somente quatro prévias montadas no teste do documento de 140 páginas. Clique na página 140 exibe **Página 140 de 140**; clique na 1 retorna ao início.
- Mapa do documento mostra títulos importados como “CONDIÇÕES GERAIS DA CONTRATAÇÃO”, “REQUISITOS DA CONTRATAÇÃO” e seus subtítulos. Clique em título distante testado também na demonstração de 34 páginas. Títulos dentro de tabelas e caixas ficam fora do mapa.
- Busca “contratação”: 107 resultados, trechos destacados e manutenção do campo ao trocar a aba da ribbon. A pesquisa mantém seu escopo no editor ativo; busca unificada por todas as regiões/notas ainda não está implementada.
- Régua contextual retestada com a barra lateral aberta: página e régua começam em x=365,640625 px; caixa em x=895,984375 px, largura de 187,71875 px e origem interna em 8.099 twips. Seleção de caixa e edição in-place usam contexto `textBox`; célula “ITEM” usa `tableCell`.
- Cmd+A dentro da caixa seleciona seu texto e mostra 12 palavras. O texto original foi mantido. Diálogo da caixa confirma quatro parágrafos e quatro linhas, sem contar a âncora.
- O painel em `mode=view` permite busca e navegação, mas oculta substituição e impede alterações por esses comandos.
- Fechar o diálogo mantém seleção e conteúdo. Navegação e estatísticas não geram alterações de documento nos testes automatizados.

![Miniaturas do documento real](screenshots/ux-2026-12-02/navegacao-miniaturas.jpg)

![Busca com trechos destacados](screenshots/ux-2026-12-02/navegacao-busca.jpg)

![Contagem da caixa e régua contextual](screenshots/ux-2026-12-02/contagem-caixa-dialogo.jpg)

Referências auxiliares: [painel de navegação do Word](https://support.microsoft.com/en-us/word/use-the-navigation-pane-in-word) (a Microsoft distingue as versões Windows/Mac) e [contagem de palavras](https://support.microsoft.com/en-us/word/training/show-word-count?ad=us&rs=en-us&ui=en-us). O Word local e as capturas do usuário continuam sendo a referência visual principal.

## Quinta rodada: saída da caixa e régua contextual

Retestada a régua solicitada nas novas capturas do usuário, tanto com o objeto selecionado quanto durante a edição in-place. A referência visual desta rodada foram as capturas fornecidas: a tentativa de nova inspeção do Word pelo desktop expirou, portanto não se registra uma nova comparação interativa bem-sucedida com o Word nesta rodada.

- Reimportado o DOCX original na terceira aba. Selecionar a caixa mostra contexto `textBox`, origem interna em **8.099 twips**, caixa em x=765,984375 px e régua/página em x=235,640625 px. A faixa branca começa dentro da caixa, respeitando seu recuo interno; a parte anterior fica cinza com numeração regressiva.
- Duplo clique entra na caixa mantendo a régua contextual e as oito alças quadradas. O caret fica dentro do texto, sem cursor gigante ao lado.
- Digitado ` TESTE` no título da caixa. Clique no timbre encerrou a sessão da caixa e preservou o texto alterado; o cabeçalho permaneceu ativo. Duplo clique no título do corpo encerrou o cabeçalho e removeu o esmaecimento.
- Clique na célula “ESPECIFICAÇÃO” mudou a régua para `tableCell`, origem em **1.936 twips**, mantendo divisas das colunas. Ao voltar ao corpo, o contexto é `page`.
- Testes Chrome cobrem saída por clique com escrita posterior no corpo, preservação da sessão ao usar Fonte, início de arrasto pela alça e transição caixa → imagem → corpo no cabeçalho.
- Ao terminar, reimportado o original para remover ` TESTE` da cópia. A aba ficou aberta em Exibir, com caixa selecionada e régua contextual. Arquivo original em disco e abas anteriores preservados. Nenhum erro de console observado.

![Caixa selecionada com régua contextual](screenshots/ux-2026-12-02/regua-caixa-selecionada-round5.jpg)

![Edição in-place com alças e régua contextual](screenshots/ux-2026-12-02/regua-caixa-edicao-alcas.jpg)

![Régua da célula ESPECIFICAÇÃO](screenshots/ux-2026-12-02/regua-celula-ativa-round5.jpg)

## Sexta rodada: histórico das caixas e barra flutuante

Três regressões de unidade falharam antes das correções: duas sessões rápidas fundidas no mesmo undo, inserção de caixa fundida à edição de conteúdo e gravação desnecessária após desfazer tudo dentro da caixa. As três passaram após a correção.

Validação manual em uma aba descartável da demonstração, usando o código recompilado:

- Inserir → Caixa de Texto, digitar “Conteúdo preservado”, Escape, Cmd+Z: a caixa continua existindo e fica vazia.
- Segundo Cmd+Z: a caixa é removida. Dois Cmd+Shift+Z: caixa e texto são restaurados.
- A sequência revelou uma barra textual indevida em (0, 0). Corrigido o reconhecimento de Shift no término da seleção; repetir a sequência deixou zero barras flutuantes sobre a ribbon.
- Duplo clique na caixa restaurada e Cmd+A: texto integral selecionado e barra textual em x=320,80 / y=203,39 px, junto à seleção. Portanto a correção mantém a formatação de texto selecionado disponível.
- Nenhum erro de console observado. A aba descartável foi fechada; abas do documento real não foram recarregadas.

![Caixa e texto restaurados, sem barra sobre a ribbon](screenshots/ux-2026-12-02/undo-caixa-refazer-corrigido.jpg)

Validação desta rodada: **473 testes executados e aprovados** (442 de unidade de UI/view + 31 regressões de UX em Chrome), `dart analyze lib test example/office_editor` sem problemas e `git diff --check` com `cr-at-eol` sem erros. As outras 23 verificações Chrome e 70 do codec mantêm os resultados da quinta rodada, sem nova execução nesta sexta rodada. O conjunto acumulado contém 566 testes; isso não certifica paridade integral com o Word.

## Sétima rodada: régua vertical contextual e escala

Inspeção visual do Word local confirmou faixa vertical branca limitada à área útil da caixa selecionada e origem relativa ao objeto. A árvore de acessibilidade também apresentou marcadores verticais próprios da caixa. Uma tentativa posterior de selecionar a célula no Word expirou; não se concluiu nova validação da régua vertical para tabelas.

- Implementada atualização da régua vertical sem recriar suas marcações quando a geometria não mudou. Seleção e edição in-place da caixa compartilham a mesma faixa.
- Na cópia do DOCX real, caixa entre y=229,71875 e y=305,375 px; faixa útil entre y=234,53125 e y=300,59375 px, respeitando os insets de 72 twips. Origem em 713 twips e fim em 1.704 twips, relativos à página.
- Em 150%, os recuos observados foram 7,21875 px no topo e 7,1875 px embaixo, compatíveis com 7,2 px e arredondamento de projeção. Retorno a 100% preservou seleção e texto.
- Após rolagem real de 720 px, recuos permaneceram 4,8125 e 4,78125 px. O teste Chrome cobre a mesma relação com rolagem de 60 px, sem alteração de documento.
- A escala passou a usar 1 cm = 1440/2,54 twips, sem arredondar cada quarto de centímetro. Medida no navegador em 100%: **37,79527 px por cm**. Parada de 3,25 cm agora é gravada como 1.843 twips; compositor e teste de arrasto foram verificados com a conversão corrigida.
- Regressões verificam cabeçalho da segunda página e seção com altura diferente da primeira. A geometria da régua segue a seção efetiva.
- Usada nova cópia de teste na aba 5; documento original em disco e abas anteriores preservados. Nenhum texto foi alterado nessa cópia. Deixada selecionada a caixa do cabeçalho, zoom em 100%, sem erros de console.

![Referência local do Word: régua vertical da caixa](screenshots/ux-2026-12-02/word-regua-vertical-caixa.jpg)

![Editor: faixa vertical limitada à caixa](screenshots/ux-2026-12-02/regua-vertical-caixa.jpg)

Validação desta rodada: **475 testes executados e aprovados** (442 de unidade UI/view e 33 regressões Chrome). `dart analyze lib test example/office_editor` sem problemas. `git diff --check` com `cr-at-eol` sem erros. Os demais conjuntos mantêm as verificações anteriores; o total acumulado é 568 testes, sem declaração de paridade integral com o Word.

## Oitava rodada: regiões novas sobrevivem ao DOCX

Correção da perda silenciosa ao criar um cabeçalho/rodapé que não existia no arquivo. Antes, `_applyEditedRegionGroup` simplesmente ignorava uma variante sem parte original; o caminho de documento novo nem recebia as regiões. Agora os caminhos de documento novo, bytes de origem e snapshot transportam as regiões editadas. Nomes de partes e IDs de relações são alocados sem sobrescrever partes existentes, inclusive órfãs. Regiões intocadas continuam byte a byte; imagens e hyperlinks ficam relacionados à parte correta.

“Primeira Página Diferente” e “Páginas Pares e Ímpares Diferentes” passam a ser persistidas. Uma variante ausente é criada vazia; a sessão ativa passa a editar essa variante e mantém o foco. Desligar e religar a opção conserva os conteúdos separados. A leitura de `settings` passou a seguir o relacionamento OPC, tanto no reader normal quanto no cooperativo.

Verificações desta rodada:

- Nova aba de teste (6), sem modificar as abas anteriores. Corpo da demonstração substituído por uma frase de teste; cabeçalho “Cabeçalho criado no navegador” e rodapé “Rodapé criado no navegador” inseridos pela ribbon. Exportação e reimportação pela aba Arquivo preservaram ambos.
- No DOCX reaberto, criadas as variantes de primeira página com “Cabeçalho exclusivo da primeira página” e “Rodapé exclusivo da primeira página”. Após nova exportação/reimportação, as duas opções estavam marcadas e os textos corretos apareciam. Desativar a primeira página restaurou “Cabeçalho criado no navegador”; reativar restaurou o texto exclusivo.
- O DOCX baixado pelo navegador foi aberto no Microsoft Word para macOS. Abriu sem diálogo de reparo, em Modo de Compatibilidade. A árvore de acessibilidade do Word identificou os textos em “Cabeçalho da primeira página -Seção 1-” e “Rodapé da primeira página -Seção 1-”. Documento de teste deixado aberto, sem salvar alterações pelo Word.
- Regressões cobrem origem nova/bytes/snapshot, exportação síncrona/assíncrona, partes preexistentes não sobrescritas, imagem e hyperlink na parte correta, flags ligadas/desligadas, edição com a sessão ainda aberta, foco após trocar variante e preservação das medidas da página.
- Observação adicional a investigar: ao substituir toda a demonstração com a entrada automatizada `typeText`, o primeiro “T” da frase apareceu no final. Colagem nos cabeçalhos/rodapés manteve a ordem correta. Isso foi preservado nas capturas. A causa foi isolada e corrigida na nona rodada (UX-43): o caret era reposicionado antes da primeira letra após substituir AllSelection; não era perda na exportação.

![Primeira página após reabrir DOCX no editor](screenshots/ux-2026-12-02/cabecalho-novo-docx-reaberto.jpg)

![Mesmo DOCX aberto no Word](screenshots/ux-2026-12-02/word-docx-regioes-novas.jpg)

**575 testes executados e aprovados nesta rodada:** 446 de UI/view, 72 do codec DOCX e 57 em Chrome (34 regressões UX + 23 testes de view/editor). `dart analyze lib test example/office_editor` sem problemas; `git diff --check` com `cr-at-eol` sem erros. As falhas intermediárias de geometria da página e leitura de `settings1.xml` foram corrigidas e os conjuntos completos acima reexecutados. Não se declara paridade integral com o Word.

## Nona rodada: digitação após selecionar tudo

Reproduzida a observação da rodada anterior em Chrome, em três superfícies: corpo de documento com 120 parágrafos, cabeçalho e edição interna de caixa de texto. Depois de Ctrl+A e `beforeinput` com “T”, o texto estava correto, mas tanto a seleção do modelo quanto o caret nativo voltavam à posição 1, antes da letra. A próxima entrada era inserida à esquerda de “T”.

A causa estava em `_transactionFor`: mapear o início antigo (posição 0 da seleção total) não identifica o fim do texto quando a substituição precisa criar um parágrafo. A correção usa `selectionToInsertionEnd`, o mesmo mecanismo de `Selection.replaceWith`, nas inserções de texto e quebra de linha. Apagamentos e divisão de parágrafo conservam seu tratamento próprio.

Evidência automatizada: os três testes novos falharam antes da alteração e passaram depois. Cada um envia os trechos “T”, “es”, “te” e “ 😀”, verificando conteúdo, posição no modelo e seleção nativa após cada entrada e permitindo que `selectionchange` seja processado entre elas. O resultado é “Teste 😀”, com o caret após o emoji.

**506 testes executados e aprovados nesta rodada:** 446 de UI/view e 60 em Chrome (37 regressões UX + 23 de view/editor). Análise `dart analyze lib test example/office_editor` e verificação de whitespace sem problemas. Os 72 testes de codec permanecem com a evidência da rodada anterior, sem nova execução nesta mudança do laço de entrada.

Limite desta rodada: o controle manual CUA deixou de estar disponível durante a continuidade da sessão. A reprodução e o reteste foram feitos em Chrome real pelo runner, com eventos de entrada disparados pelos testes; não houve nova verificação por teclado físico/controle desktop nem nova captura visual. O comportamento de composição IME permanece fora desta correção. As demais pendências de paridade continuam abertas.

## Décima rodada: Enter após selecionar tudo

A investigação de UX-43 foi ampliada para os eventos de quebra. No Chrome, `insertParagraph` após Ctrl+A mantinha o conteúdo anterior: a transação removia a seleção, mas tentava dividir a posição 0, que é a fronteira do documento e não uma posição dentro do parágrafo criado automaticamente. A operação não chegava ao dispatch. `insertLineBreak` já passou na reprodução inicial.

A correção resolve uma posição textual válida após a remoção, divide nesse ponto e coloca o caret no fim efetivo da divisão. O teste retoma a digitação com “Novo texto” e verifica que só esse texto permanece, no último parágrafo, com a seleção nativa sincronizada. A regressão de Shift+Enter verifica um único parágrafo com `hardBreak` seguido do texto.

**508 testes executados e aprovados:** 446 de UI/view e 62 em Chrome (39 regressões UX + 23 de view/editor). Análise estática dirigida sem problemas e diff sem erros de whitespace. Logs desta rodada: `/tmp/dart_quill_round10_before.log`, `/tmp/dart_quill_round10_after.log`, `/tmp/dart_quill_round10_units.log`, `/tmp/dart_quill_round10_browser.log` e `/tmp/dart_quill_round10_analyze.log`.

A validação comprova a correção da operação sem efeito e a continuidade da edição. O controle manual de navegador/desktop segue indisponível; não se declara nesta rodada comparação visual da quantidade de marcas de parágrafo com o Word nem cobertura completa de teclas estruturais em listas/tabelas. Essas verificações, a iconografia restante e os demais recursos ausentes continuam no escopo da auditoria.

## Décima primeira rodada: ícones da aba Arquivo

Os comandos Abrir DOCX, Abrir Delta, Exportar PDF, Exportar DOCX e Exportar Delta agora usam a fonte Quill Icons do projeto. Os glifos `open`, `export-pdf` e `save-as` foram incluídos no CSS gerado; `download` já existia. Os cinco botões usam o mesmo tamanho e alinhamento dos controles grandes da ribbon, com os formatos visíveis abaixo dos ícones. Títulos acessíveis e ações de arquivo foram preservados.

**108 testes aprovados nesta rodada:** 67 do editor (incluindo importação e exportação DOCX/Delta/PDF), 40 regressões em Chrome e um e2e de iconografia executado no aplicativo compilado. O novo teste de navegador aguarda a fonte carregar e verifica glifos, rótulos, alinhamento e ausência de sobreposição nas larguras de 560 e 1100 px. O e2e verifica a integração dos assets e gera a captura abaixo, inspecionada visualmente: cinco ícones presentes, rótulos legíveis e grupos separados. Não foram reexecutadas todas as suítes das rodadas anteriores.

`dart analyze lib test example/office_editor` sem problemas; gerador com `--check` verifica **127 classes** e os assets da fonte; diff verificado com `core.whitespace=cr-at-eol`. Logs: `/tmp/dart_quill_round11_units.log`, `/tmp/dart_quill_round11_browser.log`, `/tmp/dart_quill_round11_e2e.log` e `/tmp/dart_quill_round11_analyze.log`.

![Aba Arquivo com ícones no aplicativo compilado, captura automatizada](screenshots/ux-2026-12-02/arquivo-icones.png)

A captura é de Chrome controlado pelo teste e2e, não de interação manual no desktop. O controle CUA continua indisponível. A correção trata a ausência dos ícones; a aba Arquivo ainda não reproduz toda a organização e os recursos de arquivo do Word. As demais pendências desta auditoria continuam abertas.

## Décima segunda rodada: altura de linhas pela régua vertical

A régua passa a desenhar marcadores nas bordas inferiores das linhas da tabela ativa. Usa as posições da projeção na página selecionada; para o corpo, consulta somente o DOM daquela página, evitando medir todas as linhas de um documento longo a cada atualização. A altura inicial vem do grafo de páginas, desconsiderando cópias de cabeçalho repetido. O gesto aplica uma única alteração de conteúdo no `pointerup`, na view que iniciou o arrasto, preservando a seleção textual e as demais linhas. Uma alteração concorrente do documento ou troca de view invalida o gesto.

Clique sem deslocamento, botão secundário, `pointercancel` e Escape não gravam altura. Os marcadores expõem valor em centímetros para acessibilidade; setas ajustam um ponto por vez e preservam o foco após a atualização. Alturas automáticas passam a mínimas (`atLeast`); uma regra `exact` já existente é preservada. O teste de desfazer no cabeçalho revelou que o gesto estava sendo agrupado com a criação da tabela: corrigido com uma fronteira própria no histórico.

Verificação no aplicativo e no Word local:

- O controle CUA voltou a estar disponível durante esta rodada. Aberta uma nova aba no Chrome pelo controle de desktop, com o editor em `localhost:8080`; substituída apenas a demonstração desta aba por uma tabela 3×3 com “Primeira linha”. Arrastado o primeiro marcador da régua 40 px para baixo: a primeira linha cresceu e as linhas seguintes desceram. Cmd+Z restaurou a altura, mantendo o texto.
- Criado um documento descartável novo no Microsoft Word com tabela 3×3 e o mesmo texto. A árvore de acessibilidade apresentou três `ruler_row_marker`. O arrasto pela API nativa retornou `AXError.failure`; ajustar o valor do marcador pela acessibilidade funcionou, aumentou somente a primeira linha e mostrou “Desfazer Altura da Linha”. Cmd+Z restaurou a altura anterior. Não foi feita alteração em documento original do usuário.
- As capturas abaixo registram as duas interfaces após aumentar a primeira linha. Escalas e margens são diferentes; são evidência do comportamento, não comparação pixel a pixel.

![Editor: primeira linha ampliada pela régua](screenshots/ux-2026-12-02/regua-linha-arrasto.png)

![Word: altura alterada pelo marcador contextual](screenshots/ux-2026-12-02/word-regua-linha.png)

**512 testes aprovados:** 446 de UI/view e 66 em Chrome (43 regressões UX e 23 de view/editor). Os novos cenários verificam corpo/cabeçalho, zoom 150%, posição da alça, prévia sem mutação, cancelamento, botão secundário, desfazer, teclado, preservação do texto e exportação/reimportação DOCX. Uma tabela de 70 linhas verifica os marcadores da página selecionada a 125% e a remoção ao sair da tabela. `dart analyze lib test example/office_editor` sem problemas; diff sem erros com `core.whitespace=cr-at-eol`.

Logs desta validação: `/tmp/dart_quill_round12_units.log`, `/tmp/dart_quill_round12_all_browser.log` e `/tmp/dart_quill_round12_analyze.log`. As suítes próprias do codec não foram reexecutadas; os dois testes novos de navegador exercitam o round-trip das alturas. Ainda faltam validação de tabelas aninhadas/mescladas, linhas individuais divididas entre páginas, modificadores Alt/Shift e arrasto das margens verticais. A documentação da Microsoft também descreve [o ajuste de altura pelos marcadores da régua](https://support.microsoft.com/en-us/word/resize-a-table-column-or-row). Não se declara paridade integral com o Word.

## Décima terceira rodada: alterar margens sem apagar configuração

Ao preparar o arrasto das margens verticais, foi encontrada uma perda de dados no caminho compartilhado de margens. `setMarginsTwips` construía uma nova `PageSetupTwips` somente com medidas de papel/margens/cabeçalho/rodapé; `officePageSetupFromForm` preservava adicionalmente a grade, mas ainda descartava colunas e decoração. Ambos agora usam `copyWith`. A implementação das novas alças verticais permanece pendente; a prioridade desta rodada foi eliminar essa perda antes de reutilizar o caminho.

Duas regressões, uma para a ação de margem e outra para o formulário, falharam inicialmente porque a contagem de colunas passava de 2 para null. Depois da correção verificam também espaçamento entre colunas, grade de texto, cor, marca-d’água, bordas, distância da borda e distâncias de cabeçalho/rodapé. A exportação/reimportação verifica medidas, colunas, grade e bordas no DOCX.

Validação no Chrome pelo controle desktop: na demonstração, selecionadas Duas colunas, marca-d’água MINUTA, cor `#f2f2f2` e borda dupla. Alterada a margem superior de 2 para 3 cm pelo diálogo e, depois, aplicado o preset Estreita. A página foi recomposta, mantendo os quatro recursos. A tentativa de `setValue` do controlador de acessibilidade não mudou o campo; a medida foi digitada e observada como 3 antes de confirmar. O arquivo baixado como `Estudo Técnico Preliminar (2).docx` contém margens de 720 twips, duas colunas com espaço de 720 twips e bordas duplas de 12 oitavos de ponto.

![Duas colunas e decoração preservadas após mudar a margem superior para 3 cm](screenshots/ux-2026-12-02/margens-preservam-decoracao.png)

A inspeção desse mesmo DOCX descobriu **UX-49**: o fundo e a marca-d’água não são serializados. A correção de UX-48 preserva esses valores durante a edição, mas não resolve a lacuna de exportação. Não se certifica a preservação integral da decoração no Word.

**48 testes direcionados aprovados** (`design_tab_test`, `page_setup_dialog_test` e `ruler_interaction_test`). Análise `dart analyze lib test example/office_editor` sem problemas e diff verificado com `core.whitespace=cr-at-eol`. Logs: `/tmp/dart_quill_round13_units.log` e `/tmp/dart_quill_round13_analyze.log`. As suítes completas de UI, Chrome e codec conservam suas evidências anteriores e não foram reexecutadas nesta alteração dos dois construtores.

## Décima quarta rodada: cor no DOCX e controles de Design

O fundo RGB da folha agora é lido de `w:document/w:background` e armazenado nas configurações globais do snapshot. Exportar documento novo ou editar um arquivo existente grava a cor no envelope de `document.xml`, fora do corpo e de `sectPr`. Remover a cor apaga esse elemento. Quando a cor não muda, o prefixo XML original permanece intacto, inclusive ao trocar margens. Não se reanalisa o corpo inteiro para essa propriedade.

A regressão do codec cobre criação, importação síncrona/assíncrona, edição pelo snapshot, edição pelos bytes originais, troca de cor, remoção assíncrona, preservação do texto e alteração de margem sem reescrever o fundo. A cor passa a valer para todas as seções também na UI: o teste com capa/corpo em retrato e anexo em paisagem reproduziu `null` na segunda seção antes da correção. Depois, todas as páginas recebem/removem a cor, mantendo as dimensões de cada seção. A exportação recebe a configuração da última seção, para não substituir a paisagem pela geometria da capa.

A inspeção desktop da aba Design revelou três controles pequenos, dois sem rótulo visível e o terceiro com o glifo textual `▤`. Eles agora seguem o padrão dos comandos grandes de Layout, com ícones `watermark`, `paracolor` e `border-all` e rótulos completos. O teste de geometria real em Chrome foi ampliado de Arquivo para Design e passa nas larguras de 560 e 1.100 px.

**589 testes aprovados nesta rodada:** 449 de UI/view, 73 do codec DOCX e 67 em Chrome (44 regressões UX e 23 de view/editor). `dart analyze lib test example/office_editor` sem problemas; 127 classes de ícones e assets conferidos pelo gerador; diff sem erros de whitespace. Logs: `/tmp/dart_quill_round14_ui.log`, `/tmp/dart_quill_round14_codec.log`, `/tmp/dart_quill_round14_browser.log` e `/tmp/dart_quill_round14_analyze.log`.

### Comparação desktop e limites desta rodada

No Word, foi aberto um documento novo e inspecionado Design → Marca-d’Água. O diálogo oferece texto/imagem, fonte, tamanho, negrito/itálico, transparência, cor e orientação horizontal/diagonal. Antes de conseguir salvar a referência, o controlador desktop falhou (`input_required`, depois timeout). O Chrome foi reaberto para validação manual; a captura confirmou os problemas da aba Design antes da correção, mas novas ações retornaram `noWindowsAvailable`, inclusive após tentar elevar a janela e recarregar. O servidor recompilou com sucesso; não se confunde essa falha da ferramenta de controle com falha do editor.

Por isso, **não foi concluída a inspeção manual pós-correção nem a abertura do DOCX colorido no Word nesta rodada**. A validação da correção é automatizada em Chrome e no codec. A marca-d’água permanece aberta em UX-49: ainda falta implementá-la no DOCX, conferir a preservação dos cabeçalhos e validar a abertura no Word. Esta rodada não certifica paridade integral.

## Décima quinta rodada: marca-d’água textual no DOCX

Foi localizado `resources/word_reference/watermark.docx`, um documento de teste já existente gerado pelo Word, com MINUTA no cabeçalho padrão. Seu XML usa `w:pict`, `v:shapetype` 136 e `v:shape` com nome `PowerPlusWaterMarkObject`; o texto usa Calibri a `1in` (72 pt), cor silver e rotação 315°. A fixture foi incorporada em `test/assets/docx/word_watermark.docx`, com os nomes de autor em `docProps/core.xml` substituídos por um identificador genérico. O corpo já continha apenas texto de teste. Cabeçalhos, mídia, relações e demais partes foram mantidos.

A importação reconhece a marca textual como decoração da seção, sem acrescentar objeto opaco ao conteúdo editável. A exportação cria partes de cabeçalho relacionadas quando necessário, grava a marca atrás do texto e preserva os textos/imagens existentes. Trocar texto/orientação/fonte/tamanho/cor e remover a marca também funciona nos caminhos de exportação do codec. Apenas formas com nome de marca-d’água e `v:textpath` são tratadas; desenhos comuns não são removidos deliberadamente. O desenho original fica intacto quando não há alteração da marca. Referência auxiliar do formato: [TextPath na documentação Microsoft](https://learn.microsoft.com/en-us/windows/win32/vml/msdn-online-vml-textpath-element).

Ao editar o cabeçalho, a marca original é recolocada no primeiro parágrafo, com os namespaces de seu contexto. Uma regressão detectou a linha adicional criada pela primeira implementação; o teste agora exige um único parágrafo. Outras verificações cobrem IDs de forma/tipo sem duplicação, namespaces declarados, XML/OPC válidos, caracteres especiais no texto, as três variantes, cabeçalho ausente, preservação de imagens/hyperlinks/relações e remoção sem apagar o corpo nem a cor de fundo. A fixture do Word é testada tanto na importação síncrona quanto na assíncrona.

### Teste manual no navegador integrado

O acesso direto ao navegador integrado voltou a estar disponível. Em uma aba de teste nova, aplicada MINUTA e cor `#f2f2f2`, exportado `Estudo Técnico Preliminar (3).docx` e reaberto pelo seletor de arquivos do editor. A marca e a cor permaneceram; a marca foi inspecionada no centro da folha e a aba Design mostra os três comandos com ícones e nomes completos. A inspeção independente do ZIP confirmou `w:background` F2F2F2 e MINUTA nos três cabeçalhos. `header1.xml` mantém o timbre “PREFEITURA MUNICIPAL — Secretaria de Administração”; todas as partes XML foram aceitas pelo parser namespace-aware do Python.

![Aba Design, fundo e documento reaberto](screenshots/ux-2026-12-02/marca-cor-docx-reaberto.jpg)

![Marca MINUTA atrás do texto no centro da página reaberta](screenshots/ux-2026-12-02/marca-cor-docx-reaberto-centro.jpg)

O mesmo teste revelou **UX-52**: 34 páginas antes da exportação e 22 após reabrir, mantendo 21.989 palavras. Títulos antes pretos também reabriram azuis e menores. A causa ainda não havia sido isolada nesta rodada; foi corrigida na rodada 16 abaixo. A preservação da decoração não deve ser apresentada como preservação integral do layout.

**594 testes aprovados:** 527 em VM (449 UI/view, 73 codec e 5 novos de marca-d’água) e 67 em Chrome. Análise `dart analyze lib test example/office_editor` sem problemas; diff sem erros com `core.whitespace=cr-at-eol`. Logs: `/tmp/dart_quill_round15_units.log`, `/tmp/dart_quill_round15_browser.log` e `/tmp/dart_quill_round15_analyze.log`.

### Pendências específicas

A abertura do DOCX produzido no Word continua sem verificação: a tentativa desktop nesta rodada expirou, e a consulta ao conector não encontrou sessão Word conectada. A fixture real melhora a cobertura do formato, mas não substitui essa abertura. A largura inicial do WordArt exportado é estimada; ainda falta conferir tamanho/posição visual no Word. Também faltam representação de marcas distintas por variante, opacidade/efeitos/autoajuste do Word e edição/exportação de marcas em seções intermediárias. Não se declara equivalência integral dessas opções.

## Décima sexta rodada — estilos e paginação no primeiro salvamento

**UX-52:** o editor desenhava documentos novos em Arial 12, mas o pacote DOCX inicial inseria estilos de outro modelo: Calibri 11 no corpo, títulos azuis e menores, espaçamento e regras de manutenção de parágrafos diferentes. Na reabertura, o importador aplicava esses estilos, alterando a aparência e a paginação sem alteração do texto.

A exportação de documentos novos agora constrói estilos Normal e Heading1–6 coerentes com os padrões do compositor. Os tamanhos de título usam uma função compartilhada e são quantizados em meios pontos, a precisão do DOCX. O template padrão de `DocxReader.createEmpty()` continua disponível para os demais consumidores; o codec fornece explicitamente seu conjunto de estilos. Documentos importados continuam usando os estilos do pacote original.

### Teste de experiência no navegador

Na demonstração recém-carregada em `http://localhost:8080`:

1. Antes de exportar: **34 páginas e 21.989 palavras**, títulos pretos.
2. Arquivo → Exportar DOCX; arquivo produzido: `~/Downloads/Estudo Técnico Preliminar (4).docx`.
3. Arquivo → Abrir DOCX, selecionando o arquivo produzido e aguardando o término da importação.
4. Depois de reabrir: **34 páginas e 21.989 palavras**. A captura da primeira página confirma os mesmos títulos, tamanhos, quebras de linha e posição do cabeçalho.

![Documento antes de exportar](screenshots/ux-2026-12-02/docx-estilos-antes-exportar.jpg)

![Mesmo documento após reabrir o DOCX](screenshots/ux-2026-12-02/docx-estilos-apos-reabrir.jpg)

### Regressão e verificações

O novo teste `test/unit/document_engine/office/docx_layout_roundtrip_test.dart` reproduzia a falha **34 → 22 páginas** antes da correção. Agora compara, em todas as páginas, posições verticais dos blocos, alturas de linha, segmentação do texto, família/tamanho da fonte, negrito e cor, incluindo os seis níveis de títulos.

**794 testes aprovados:** 727 em VM (incluindo a suíte de layout nesta rodada) e 67 em Chrome serial. `dart analyze lib test example/office_editor` sem problemas. Logs: `/tmp/dart_quill_round16_units.log`, `/tmp/dart_quill_round16_browser.log`, `/tmp/dart_quill_round16_analyze.log`. O servidor foi reconstruído após falha do cache de build ao observar arquivos de testes novos na dependência local; a compilação terminou com sucesso e o teste manual usou a versão atual.

Esta correção verifica a estabilidade da exportação/reabertura no próprio editor. Não certifica a mesma quantidade de páginas no Microsoft Word nem todas as combinações de estilos, tabelas e objetos de documentos reais.

## Décima sétima rodada — estilos em documentos novos e listas dos diálogos

### Reprodução e correções

No navegador, a demonstração sem DOCX de origem só oferecia quatro cartões; o painel Mais estilos não tinha Criar e o botão direito em Normal não abria o menu de edição. Documentos novos agora recebem um catálogo independente por documento, com Normal e Título 1–6. O mesmo XML inicial alimenta a UI e o DOCX. Estilos criados/alterados são aplicados ao pacote no primeiro salvamento, e abrir outro documento novo reinicia o catálogo.

Modificar Normal passa a alcançar parágrafos que usam implicitamente o estilo padrão. Teste manual: mudar Normal de 12 para 16 pontos ampliou os parágrafos da demonstração e repaginou de 34 para 39 páginas, mantendo 21.989 palavras. Os títulos com tamanho próprio permaneceram com seu tamanho.

![Normal modificado em documento novo](screenshots/ux-2026-12-02/normal-novo-modificado.jpg)

O teste manual seguinte encontrou **UX-54**, invisível no DOM simulado: escolher Verdana no diálogo e confirmar gravava `w:rFonts` vazio, perdia a base e usava os valores padrão de alinhamento/entrelinha. A implementação de `DomElement.value` tratava input/textarea, mas não select. O adaptador nativo e o proxy de alvo de evento agora suportam leitura e escrita de `HTMLSelectElement.value`.

Também foi corrigido **UX-55**: o diálogo de criação e o tamanho da fonte na ribbon ignoravam o tamanho implícito de headings. Criar a partir do primeiro título da demonstração agora inicia com **24 pontos e negrito**, como a página.

### Validação manual após as correções

1. Mais estilos → Criar Novo Estilo; nome **Destaque de teste**, baseado em Título 1.
2. Escolher Verdana, 18 pontos, negrito, Centralizado e Duplo; confirmar. A ribbon refletiu Verdana 18.
3. Exportar `~/Downloads/Estudo Técnico Preliminar (6).docx`, reabrir e acessar Modificar no cartão do estilo.
4. O diálogo reaberto manteve **Título 1, Verdana, 18, negrito, Centralizado e Duplo**. Documento com 34 páginas e 21.989 palavras.

![Estilo personalizado preservado na reabertura](screenshots/ux-2026-12-02/estilo-novo-reaberto-corrigido.jpg)

A captura `estilo-novo-reaberto.jpg` registra a falha intermediária de fonte vazia, antes da correção do select; a captura acima é a verificação final.

### Testes e limites

**617 testes aprovados:** 549 em VM (UI/view, codec, marca-d’água, round-trip de layout e catálogo) e 68 em Chrome. Análise de `lib test example/office_editor` sem problemas; diff sem erros. Logs: `/tmp/dart_quill_round17_units.log`, `/tmp/dart_quill_round17_browser.log`, `/tmp/dart_quill_round17_analyze.log`.

As regressões novas cobrem catálogo inicial e seu isolamento, criar/exportar/reabrir estilo, Normal implícito, formatação efetiva de título e controles select no DOM real. O teste de select falhava com fonte vazia antes da correção. Os testes de round-trip de paginação da rodada anterior continuam aprovados.

Esta rodada não torna o diálogo idêntico ao Word: ainda faltam propriedades como cor/itálico/sublinhado do estilo, tipo e estilo do parágrafo seguinte. A propagação para derivados foi corrigida na rodada 19 para as propriedades editáveis do corpo; a propagação para cabeçalhos/rodapés continua pendente. O desfazer do catálogo, que nesta rodada só tinha cobertura dos parágrafos, foi corrigido para as operações do corpo na rodada 18. A abertura deste DOCX no Word nativo não foi verificada nesta rodada.

## Décima oitava rodada — desfazer/refazer de definições de estilo

### Falha reproduzida

No navegador, Modificar Normal de 12 para 16 pontos produziu 39 páginas. Desfazer voltou a 34 páginas, mas reabrir Modificar Normal ainda mostrava **16 pontos**. A tela e o catálogo divergiam, e o próximo salvamento conservava a definição alterada. A regressão automatizada reproduziu também a ausência de undo de renomear/remover e a criação de estilo que permanecia no catálogo após desfazer.

### Correção

Um plugin de estado mantém snapshots independentes do catálogo. Um passo reversível acompanha a mesma transação que altera os parágrafos, sem inserir metadados de sessão no conteúdo do documento. Desfazer/refazer restaura definições, ordem/visibilidade da galeria e lista de estilos editados usada pela exportação. Cada operação de estilo tem limites explícitos no histórico para não se misturar à digitação imediatamente seguinte.

Criar estilo e aplicá-lo à seleção do corpo agora formam uma única operação. Renomear e remover da galeria entram no histórico mesmo sem alterar texto. Restaurar um catálogo intacto também restaura a condição que evita reescrever estilos do pacote de origem desnecessariamente.

### Verificação na interface e no arquivo

- Normal 12 → 16: **34 → 39 páginas**.
- Desfazer: **34 páginas** e diálogo Normal mostrando **12 pontos**.
- Refazer: **39 páginas**.
- Desfazer novamente, exportar `~/Downloads/Estudo Técnico Preliminar (7).docx` e reabrir: **34 páginas e 21.989 palavras**.

![Definição Normal restaurada pelo desfazer](screenshots/ux-2026-12-02/estilo-normal-desfazer.jpg)

![DOCX salvo após desfazer e reaberto](screenshots/ux-2026-12-02/docx-desfazer-estilo-reaberto.jpg)

### Verificações automatizadas e limites

**621 testes aprovados:** 552 em VM e 69 em Chrome. Regressões cobrem definição e parágrafos no mesmo undo, criação/aplicação, rename/remoção, refazer, separação da digitação, catálogo exportado após undo e atalhos Ctrl+Z/Ctrl+Y no DOM real. Análise `dart analyze lib test example/office_editor` sem problemas; diff sem erros. Logs: `/tmp/dart_quill_round18_units.log`, `/tmp/dart_quill_round18_browser.log`, `/tmp/dart_quill_round18_analyze.log`.

A operação global de estilo ainda não propaga alterações às raízes de cabeçalho/rodapé. A propagação aos estilos derivados foi corrigida na rodada 19. Criar a partir de uma região usa o histórico do catálogo no corpo e o histórico local da aplicação; unificar esses históricos é pendência. Os diálogos continuam com os campos limitados descritos na rodada anterior. Nenhuma dessas lacunas é considerada paridade concluída com o Word.

## Décima nona rodada — herança e paginação após mudanças globais

### Herança de estilos

O catálogo armazenava apenas valores resolvidos, perdendo a distinção entre valor próprio e herdado. Agora conserva a formatação declarada de cada estilo e os padrões do documento. Alterar a base recalcula a cadeia, seus previews e os parágrafos afetados no corpo, na mesma operação de desfazer/refazer. A exportação grava propriedades próprias; os estilos derivados não editados continuam com seu XML original e herdam pelo `basedOn`.

Regressões verificam herança em três níveis, tamanho explícito igual ao antigo tamanho da base (deve continuar explícito), troca de base, renomear sem congelar herança, serialização/restauração do histórico, exportação e desfazer/refazer. O diálogo não oferece o próprio estilo nem seus descendentes como base; a API também rejeita ciclos sem modificar o catálogo.

Teste manual: mudar Normal para **Cambria 15** fez Título 1 herdar **Cambria** e manter **24 pontos**, seu tamanho próprio. Desfazer/restaurar alterou corpo e derivados juntos. A alteração de estilo também passou a solicitar as faces ao loader, quando configurado.

![Título herda a família e mantém tamanho próprio](screenshots/ux-2026-12-02/titulo-herda-fonte-preserva-tamanho.jpg)

### Bug de paginação descoberto no mesmo teste

O primeiro teste mostrou **35 páginas antes de salvar e 43 depois de reabrir**. A hipótese inicial de carregamento de fontes não explicou a diferença: solicitar as faces não mudou as 35 páginas. A regressão com as 24 seções da demonstração reproduziu uma diferença entre o grafo da tela e uma composição integral do DOCX reaberto.

A causa era a convergência incremental: ela comparava uma fronteira de página e reutilizava todo o restante do grafo antigo, mesmo quando havia outras alterações adiante. Agora a view calcula a extensão de todas as alterações nas coordenadas finais da transação e o compositor só reutiliza páginas após essa extensão. Marcas/atributos/passos que não fornecem faixa segura levam a recomposição integral. As edições locais com faixa conhecida continuam com reaproveitamento; a suíte incremental verifica equivalência e reuso real.

**Reteste final:** Normal Cambria 15 → **43 páginas** antes de exportar; exportação em `~/Downloads/Estudo Técnico Preliminar (10).docx`; reabertura → **43 páginas**, mantendo **21.989 palavras**. Título 1 continuou Cambria 24.

![Paginação correta antes de exportar](screenshots/ux-2026-12-02/heranca-paginacao-corrigida-antes.jpg)

![Paginação após reabrir o DOCX](screenshots/ux-2026-12-02/heranca-paginacao-corrigida-reaberto.jpg)

As contagens 35 e 39 registradas em testes anteriores de alterações globais eram observações com a reutilização incorreta ainda presente; não devem ser usadas como referência de paginação final. As capturas `heranca-docx-reaberto.jpg` e `heranca-fonte-carregada.jpg` registram etapas do diagnóstico, não a validação final.

### Verificações e pendências

**826 testes aprovados:** 757 em VM, incluindo toda a suíte de layout, e 69 em Chrome. Análise `dart analyze lib test example/office_editor` sem problemas; diff sem erros. Logs: `/tmp/dart_quill_round19_units.log`, `/tmp/dart_quill_round19_browser.log`, `/tmp/dart_quill_round19_analyze.log`. O teste de geometria compara posições de blocos, alturas de linha, texto, família e tamanho antes/depois do DOCX; outro cobre alterações distantes na primeira e última parte do documento.

Continuam pendentes a propagação dos estilos às raízes de cabeçalho/rodapé e a herança completa de propriedades ainda não editáveis (cor/itálico/sublinhado e outras). No reteste, o cabeçalho herdou Normal apenas na reimportação, evidenciando essa pendência. Operações sem faixa segura agora recompõem todas as páginas, o que pode custar mais em documentos longos; otimizações futuras precisam provar a extensão afetada antes de reutilizar páginas. Paridade da paginação com o Word nativo continua sem certificação.

## Rodada 20 — estilos nas regiões e continuidade dos atalhos

### UX-60 — cabeçalhos e rodapés só atualizavam ao reabrir DOCX — corrigido para parágrafos das regiões

Modificar Normal atualizava o corpo, mas deixava cabeçalhos e rodapés com a apresentação antiga. A propagação agora percorre as raízes simples e as variantes `default`, `first` e `even`, incluindo parágrafos de tabelas. A região aberta também recebe a atualização, mantendo a seleção e o conteúdo. O caminho inverso do catálogo re-resolve os documentos atuais ao desfazer/refazer, sem restaurar uma cópia antiga que apagaria texto digitado posteriormente na região.

O teste cobre estilos derivados com fonte/tamanho próprios, marcas de texto importadas, todas as variantes e exportação. Outro modifica o estilo com o cabeçalho aberto, digita texto, desfaz/refaz a alteração global pelo histórico do corpo e verifica que o texto novo permanece.

### UX-61 — alinhamento direto perdido durante a atualização — corrigido

No teste visual desta rodada, o cabeçalho centralizado passou para a esquerda ao modificar Normal. O alinhamento explícito armazenado em `attrs.align` não entrava na comparação da cascata; o novo mapa `style` o encobria. A atualização agora considera esse valor, com precedência do mapa resolvido quando já existe. Regressões de modelo e Chrome verificam que o centro visual do cabeçalho e do rodapé continua coincidindo com o centro da página.

### UX-62 — Ctrl+Y deixava de funcionar após Ctrl+Z com recomposição — corrigido

A atualização das regiões recompõe o documento, removendo a superfície que estava focada. O primeiro atalho funcionava, mas o seguinte já não chegava ao editor. A remontagem preserva agora o foco quando ele estava no corpo. O teste em Chrome envia Ctrl+Z e Ctrl+Y consecutivos, sem refocar entre eles, e confere os tamanhos realmente renderizados nas duas regiões.

### Experiência no navegador

No demo em `localhost:8080`, alterei Normal de Arial 12 para Cambria 15 usando a galeria e o diálogo. O cabeçalho passou a Cambria 15 imediatamente, mantendo seu alinhamento central. Desfazer restaurou Arial e 34 páginas; refazer reaplicou a alteração. Após concluir a paginação, o documento tinha **43 páginas e 21.989 palavras**, tanto antes quanto depois de exportar e reabrir `Estudo Técnico Preliminar (11).docx`. O cabeçalho manteve a mesma aparência. Não houve erros no console consultado.

- [Cabeçalho atualizado e centralizado](screenshots/ux-2026-12-02/estilo-regioes-centralizado.jpg).
- [Mesmo documento reaberto](screenshots/ux-2026-12-02/estilo-regioes-reaberto.jpg).
- `estilo-regioes-atualizado.jpg` registra a etapa intermediária com o alinhamento incorreto; não é a evidência final.

### Verificações e limites desta rodada

**830 testes aprovados: 760 em VM e 70 em Chrome.** Análise de `lib`, `test` e `example/office_editor` sem problemas. Verificação dos assets confirmou 127 classes de ícones; diff sem erros de whitespace. Logs: `/tmp/dart_quill_round20_units.log`, `/tmp/dart_quill_round20_browser.log` e `/tmp/dart_quill_round20_analyze.log`.

A propagação corrigida não certifica toda a edição de estilos do Word. Permanecem pendentes:

- propagação para documentos internos das caixas de texto (`textBoxDoc`), inclusive quando a caixa está em edição;
- histórico único entre corpo, cabeçalhos, rodapés e caixas: os atalhos dentro da região ainda operam seu histórico local; o desfazer global testado nesta rodada pertence ao corpo;
- herança das propriedades ainda não editáveis no diálogo, como cor, itálico e sublinhado;
- distinção completa entre formatação direta e herdada quando ambas têm exatamente o mesmo valor no DOCX importado.

As demais pendências de recursos e comparação com o Word registradas nas rodadas anteriores continuam abertas.

## Rodada 21 — estilos, texto invisível e digitação em caixas

### UX-63 — modificar estilo não chegava ao conteúdo das caixas — corrigido

A propagação de estilos percorria apenas os nós da raiz, mas `textBoxDoc` guarda outra árvore de documento como atributo do objeto. A atualização agora entra nessa árvore, inclusive em caixas do cabeçalho/rodapé e em conteúdo legado que só possuía texto plano. Preserva texto, dimensões e atributos do objeto; conteúdo rico inválido é mantido sem conversão destrutiva. O texto ainda em edição é gravado antes de montar a transação global, e a superfície aberta recebe a nova cascata sem fechar nem perder a seleção.

Testes de modelo cobrem caixas ricas e legadas no corpo, cabeçalho e rodapé, persistência no DOCX, undo/redo global, edição antes/depois da mudança e conteúdo inválido. O histórico global continua pertencendo ao corpo; sua unificação com os históricos locais permanece pendente.

### UX-64 — edição gravava numa view do corpo já descartada — corrigido

A sessão conservava a instância da view que era dona da caixa ao abri-la. Zoom, carregamento de fontes ou alteração de estilos podem remontar o corpo durante a sessão; gravar na view descartada não atualizava o documento atual. Para caixas do corpo, a sessão agora resolve a view atual do orquestrador. O teste digita, altera estilo, desfaz/refaz, muda o zoom com a caixa aberta e só então sai, conferindo o texto e a formatação gravados.

### UX-65 — texto da caixa ficava invisível após receber foco — corrigido

Reprodução manual no demo longo: inserir caixa, digitar “Caixa preservada”, modificar Normal de 12 para 18 pontos. A caixa ficou visualmente vazia, embora o DOM ainda contivesse o texto. A superfície interna estava em `y = 267,4 px`, mas sua página editável em `y = -736,6 px`: `overflow: hidden` permitia uma rolagem interna automática de aproximadamente 1.004 px ao focar a página alta. A superfície usa agora `overflow: clip`, como o cabeçalho já usava, preservando o recorte sem criar um scrollport interno.

### UX-66 — repaginação do corpo roubava a seleção da caixa — corrigido

Uma raiz coberta por edição de cabeçalho/caixa continuava escrevendo sua seleção nativa, inclusive nas fatias assíncronas de paginação. O foco podia continuar na caixa, mas `beforeinput` não encontrava uma seleção pertencente àquela raiz e não inseria o texto. A view possui agora controle explícito de escrita da seleção nativa: o corpo suspende essa escrita enquanto outra região está ativa, e o cabeçalho também a suspende enquanto sua caixa está sendo editada. A confirmação do diálogo restaura a seleção da raiz ativa após fechar o grupo do histórico global.

Os dois testes novos em Chrome usam 160 parágrafos e paginação progressiva em fatias de uma página. Esperam sua conclusão e verificam: texto em 18 pontos, seleção nativa dentro da caixa, `scrollTop` interno zero, topo do conteúdo alinhado à superfície, digitação posterior e persistência ao sair depois de mudar o zoom. Há um caso no corpo e outro no cabeçalho.

### Teste manual e evidências

No navegador, inseri a caixa no demo, digitei “Caixa preservada”, alterei Normal para 18 pontos e continuei digitando “ depois”. O conteúdo permaneceu visível e editável. Saí com Escape, exportei `Estudo Técnico Preliminar (12).docx` e reabri pelo botão Abrir DOCX. A caixa reapareceu com **“Caixa preservada depois” em 18 pontos**; a paginação final permaneceu em **68 páginas**, com **21.992 palavras** depois de gravar a sessão. Sem erros no console consultado.

- [Texto visível e edição mantida](screenshots/ux-2026-12-02/caixa-estilo-edicao-preservada.jpg).
- [Caixa após reabrir DOCX](screenshots/ux-2026-12-02/caixa-estilo-reaberta.jpg).
- [Falha intermediária: quadro vazio com texto deslocado](screenshots/ux-2026-12-02/caixa-estilo-diagnostico.jpg).

### Validação e pendências

**836 testes aprovados: 764 em VM e 72 em Chrome.** Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dart_quill_round21_units.log`, `/tmp/dart_quill_round21_browser.log`, `/tmp/dart_quill_round21_analyze.log`.

A pendência de propagação para `textBoxDoc` da rodada 20 foi tratada. Continuam abertos o histórico único entre raízes, a granularidade do desfazer ao sair da caixa, a herança de propriedades ainda não editáveis e os demais recursos de paridade com o Word enumerados anteriormente. A reprodução de texto invisível desta rodada foi corrigida; não se presume que ela explique toda ocorrência histórica de desaparecimento de texto em documentos diferentes.

## Rodada 22 — histórico das regiões ao fechar e reabrir

### UX-67 — fechar o cabeçalho/rodapé apagava seu histórico — corrigido

A sessão descartava a view e, junto dela, o `EditorState` com o histórico. O conteúdo era salvo, mas reabrir a mesma região criava uma pilha vazia de desfazer/refazer. O estado agora é conservado por destino (cabeçalho/rodapé e variante), independente da página que o projeta. Reabrir restaura seleção e histórico; a digitação de uma nova sessão é separada da anterior. Abrir outro documento limpa os estados anteriores.

Alterações globais de estilo também re-resolvem os estados das regiões fechadas, sem criar eventos extras de histórico local. A reutilização exige que o documento armazenado corresponda ao documento atual da região; conteúdo substituído externamente não ressuscita uma árvore antiga.

Testes de modelo cobrem fechar/reabrir, undo e redo em sessões distintas, separação de cabeçalho/rodapé e variantes, conservação de histórico após estilo global e descarte ao abrir outro documento. Os testes de isolamento de variantes e atualização de estilo exercitam diretamente a pilha regional, não afirmam que a escolha da pilha pela interface já seja global.

### UX-68 — conteúdo inicial do cabeçalho podia desaparecer ao entrar em edição — corrigido

A página mostrava o texto fornecido em `options.headerText`/`footerText`, mas `regionForPage` consultava apenas as raízes internas. Sem uma raiz interna ainda criada, o modo de edição montava um documento vazio. A resolução da região passa a usar o mesmo fallback de conteúdo que a projeção da página. Os testes conferem o texto original antes de digitar, evitando o falso positivo de testar apenas se o modo abriu.

### Teste manual no navegador

Recarreguei o demo, abri Inserir → Cabeçalho → Editar Cabeçalho e confirmei o conteúdo “PREFEITURA MUNICIPAL — Secretaria de Administração”. Digitei “Teste ”, fechei o modo, reabri e usei o atalho de desfazer: o prefixo foi removido. Fechei e reabri novamente e usei o atalho de refazer: o prefixo voltou. O documento permaneceu com 34 páginas.

- [Cabeçalho desfeito após reabrir](screenshots/ux-2026-12-02/cabecalho-historico-desfeito.jpg).
- [Cabeçalho refeito após nova reabertura](screenshots/ux-2026-12-02/cabecalho-historico-refeito.jpg).

### Validação e trabalho restante

**843 testes aprovados: 769 em VM e 74 em Chrome.** Os dois novos testes em Chrome enviam Ctrl+Z/Ctrl+Y após reabrir cabeçalho e rodapé e verificam também a seleção nativa. Análise de `lib`, `test` e `example/office_editor` sem problemas; assets dos ícones e diff verificados. Logs: `/tmp/dart_quill_round22_units.log`, `/tmp/dart_quill_round22_browser.log`, `/tmp/dart_quill_round22_analyze.log`.

Esta é a conservação do histórico regional, **não sua unificação com o corpo e as caixas**. Ainda é necessário coordenar a escolha do evento mais recente entre raízes: por exemplo, depois de editar o cabeçalho e voltar ao corpo, desfazer deve alcançar a edição do cabeçalho; após uma mudança global de estilo, desfazer dentro da região deve alcançar essa mudança global. A ordem de redo e sua invalidação por novas edições também precisam ser únicas. Essas exigências permanecem abertas, junto das demais pendências de paridade com o Word.

## Rodada 23 — ordem de desfazer/refazer entre corpo e regiões

### UX-69 — desfazer escolhia a raiz focada, não a última edição — corrigido entre corpo, cabeçalho e rodapé

Foi introduzido um coordenador que ordena os eventos dos históricos existentes do corpo e das variantes de cabeçalho/rodapé. Ele não cria outra cópia dos documentos nem outro algoritmo de inversão de steps: conserva o agrupamento e o limite de profundidade do histórico regional e determina qual evento deve ser desfeito/refeito em seguida.

Comportamentos validados:

- editar corpo, cabeçalho, rodapé e corpo novamente; desfazer quatro vezes percorre a ordem inversa, refazer reconstrói a ordem original;
- Ctrl+Z no corpo alcança o cabeçalho fechado, abre a região e restaura sua seleção;
- uma nova edição em outra raiz invalida a sequência global de redo, sem ressuscitar o ramo descartado;
- modificar um estilo global a partir do cabeçalho e desfazer primeiro o estilo, depois o texto anterior;
- conteúdo de uma caixa já fechada entra na sequência por sua raiz dona; desfazer distingue editar a caixa de inserir a caixa;
- atingir o limite regional de histórico não deixa entradas globais apontando para eventos já descartados;
- abrir outro documento limpa a sequência global.

Os atalhos de teclado e os botões passam pela mesma coordenação nas views de corpo/cabeçalho/rodapé. Trocar de raiz separa grupos de digitação, mesmo quando os eventos ocorrem dentro do intervalo de agrupamento. A alteração de estilo pode remontar o corpo durante undo; o foco é devolvido à view atual após a operação.

### UX-70 — refazer podia focar um cabeçalho fora da área visível — corrigido no fluxo reproduzido

No teste manual, o texto foi refeito corretamente, mas o canvas estava rolado 280 px e a superfície do cabeçalho começava em `y = -93 px`, acima da área visível. Focar o overlay não rola o canvas irmão até ele. Após undo/redo, o orquestrador agora consulta a posição DOM da seleção restaurada, ajusta a rolagem se a linha estiver fora da área visível e reposiciona as superfícies.

O teste em Chrome usa 100 parágrafos e viewport de editor com altura limitada; verifica que a linha do cabeçalho restaurado permanece dentro dos limites verticais do canvas, além da seleção nativa na região.

### Experiência no navegador

No demo de 34 páginas, digitei “CORPO ” no título e “CAB ” no cabeçalho. Fechei o cabeçalho e usei o atalho de desfazer no corpo: a primeira operação retirou “CAB ”, a segunda retirou “CORPO ”. Dois atalhos de refazer restauraram ambos, com o cabeçalho ativo e visível. Nenhum clique adicional foi necessário para retomar a sequência de atalhos.

- [Primeiro desfazer alcança o cabeçalho](screenshots/ux-2026-12-02/historico-global-primeiro-desfazer.jpg).
- [Resultado final com cabeçalho visível](screenshots/ux-2026-12-02/historico-global-regiao-visivel.jpg).
- `historico-global-refeito.jpg` e `historico-global-rolagem-diagnostico.jpg` registram a etapa intermediária com o cabeçalho fora da área visível; não são a validação final.

### Validação e limites

**852 testes aprovados: 776 em VM e 76 em Chrome.** Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dart_quill_round23_units.log`, `/tmp/dart_quill_round23_browser.log`, `/tmp/dart_quill_round23_analyze.log`.

A ordem global de corpo/cabeçalho/rodapé está implementada. **A caixa ainda aberta mantém o histórico local de sua sessão**; ao fechar, a sessão entra como uma operação na raiz dona. Unificar esses eventos internos e preservar a granularidade depois de sair da caixa continuam pendentes. Mudanças de geometria/flags de seção também ainda não compõem uma única sequência reversível com o texto. A navegação em páginas distantes ainda não compostas pela paginação progressiva precisa de cobertura adicional. Permanecem as demais lacunas de recursos e paridade com o Word documentadas anteriormente.

## Rodada 24 — histórico interno das caixas integrado ao documento

### UX-71 — sair da caixa perdia os grupos internos de desfazer — corrigido

A caixa agora participa do mesmo coordenador de histórico do corpo, cabeçalhos e rodapés. Sair e reabrir preserva seu estado, seleção e grupos de digitação. Desfazer no corpo pode reabrir a caixa e desfazer apenas seu último grupo; refazer restaura os grupos na ordem original. Inserir o objeto continua sendo um evento separado de editar seu conteúdo.

Cada caixa recebe uma identidade de edição estável antes de montar o documento ou na transação de inserção. O histórico procura essa identidade, não uma posição antiga. A cópia recebe outra identidade, mesmo quando colada antes da original. Excluir e desfazer a exclusão restaura a identidade original. Gravar o conteúdo interno usa alterações de atributos sem adicionar um segundo evento de histórico nem substituir o átomo no mapeamento do dono.

A gravação continua sendo adiada até sair, salvar/exportar ou executar operações que exigem sincronização. Isso evita repaginar todo o documento a cada tecla. Após desfazer/refazer dentro da caixa, o conteúdo também é sincronizado com o modelo do documento.

### UX-72 — desfazer estilo descartava o histórico da caixa — corrigido

A nova regressão reproduziu uma perda de histórico após modificar Normal e desfazer: o dono restaurava atributos implícitos (`style: null`), enquanto o cache da caixa mantinha a representação explícita equivalente (Arial 12). A comparação exata invalidava o cache. Agora atributos e marcas são reconciliados sem substituir o texto quando sua estrutura e conteúdo permanecem iguais. A cascata de estilos atualiza também os estados das caixas fechadas.

### Validação de comportamento

- Dois grupos de digitação, saída, inserção de texto antes da caixa, exclusão do objeto e sequência completa de undo/redo.
- Duas caixas distintas no cabeçalho, fechamento da região e restauração de cada histórico.
- Cópia antes da original, edição da cópia e undo/redo sem transferir texto ou histórico entre objetos.
- Mudança global de estilo com caixa aberta e fechada; desfazer primeiro o estilo, depois o texto, e refazer ambos.
- Mudança de posição no dono durante uma sessão aberta; a gravação reencontra o objeto pela identidade.
- Em Chrome, eventos nativos de digitação e atalhos percorrem corpo e caixa, tanto no corpo quanto no cabeçalho. A seleção nativa permanece dentro da caixa reaberta e aceita nova digitação.

No navegador do demo de 34 páginas, digitei `PRIMEIRO`, depois ` SEGUNDO`, saí com Escape e usei Cmd+Z: a caixa reabriu com apenas `PRIMEIRO`. Outro desfazer esvaziou o texto, e dois Cmd+Shift+Z restauraram `PRIMEIRO SEGUNDO`. Repeti no cabeçalho com `CAB A` e ` CAB B`, fechando a região antes de desfazer; a edição interna reabriu na caixa correta. Nenhum erro apareceu no console durante a verificação final.

Evidências:

- [Caixa reaberta após desfazer o segundo grupo](screenshots/ux-2026-12-02/caixa-historico-granular-desfeito.jpg).
- [Dois grupos restaurados](screenshots/ux-2026-12-02/caixa-historico-granular-refeito.jpg).
- [Desfazer a partir do corpo reabre a caixa do cabeçalho](screenshots/ux-2026-12-02/caixa-cabecalho-historico-desfeito.jpg).

**911 testes distintos aprovados: 833 em VM e 78 em Chrome.** A execução ampla de VM aprovou 832 testes; a guarda adicional de identidade foi verificada em nova execução dos 31 testes de histórico/edição de caixas, incluindo um teste novo (833 distintos). A cobertura ampla desta rodada inclui também clipboard e extensões, além das suítes da rodada 23. Análise estática sem problemas; verificação dos assets confirmou 127 classes de ícones; `diff --check` sem erros.

Logs: `/tmp/dart_quill_round24_units.log`, `/tmp/dart_quill_round24_final_focused.log`, `/tmp/dart_quill_round24_browser.log`, `/tmp/dart_quill_round24_analyze.log`, `/tmp/dart_quill_round24_final_analyze.log`, `/tmp/dart_quill_round24_icons.log`.

O servidor de desenvolvimento tinha um erro confirmado no cache do build envolvendo testes de um pacote dependente. Foi encerrado, seu cache de build foi limpo com `build_runner clean` e o servidor foi recompilado com sucesso em `http://localhost:8080` antes da validação manual.

### Pendências mantidas

A limitação de histórico interno das caixas descrita na rodada 23 está resolvida nos fluxos acima. Continuam pendentes: histórico único para geometria/flags de seção, navegação a regiões em páginas distantes ainda não compostas, edição de caixas aninhadas e a cobertura de todas as combinações de formatação/estrutura do Word. As demais funcionalidades ausentes listadas neste relatório não foram consideradas resolvidas por esta rodada. O histórico de edição pertence à sessão do editor e não é exportado no DOCX.

## Rodada 25 — configuração de página reversível e folhas largas

### UX-73 — margens, orientação e opções de cabeçalho não entravam no desfazer — corrigido

A configuração da página era alterada diretamente em campos do editor, fora do histórico. Agora um estado documental próprio conserva geometria, lista de seções, opções de primeira página/pares e ímpares e os indicadores usados pela exportação. Um step reversível integra esse estado ao mesmo histórico já usado pelo texto, estilos e caixas.

Foram incluídos papel/orientação, margens, distâncias de cabeçalho/rodapé, colunas e espaçamento, grade, cor, bordas e marca-d’água. O agrupamento separa cada alteração confirmada das edições de texto vizinhas. Confirmar valores iguais não cria evento nem invalida redo; cancelar o diálogo também não cria evento. Undo/redo recompõe a página, atualiza os controles e conserva o texto. As variantes de cabeçalho conservam conteúdo e histórico ao ligar/desligar suas opções; a identidade do cabeçalho padrão é a mesma antes e depois de criar variantes.

Cobertura nova:

- texto → margem → orientação → texto; quatro undo/redo em ordem;
- margem alterada com uma caixa aberta, preservando edição e histórico interno;
- primeira página diferente → texto da primeira página → desativar opção; undo/redo preserva as duas variantes;
- margem de seção intermediária sem alterar a capa ou o anexo em paisagem;
- exportação DOCX após undo e redo verifica orientação e flags efetivamente reimportadas;
- serialização/inversão do step conserva decoração, grade, colunas e distâncias;
- abrir outro documento limpa as operações anteriores.

### UX-74 — desfazer quebra de seção deixava configuração residual — corrigido

A ação marcava o parágrafo e acrescentava uma configuração de seção em caminhos separados. A quebra do texto podia ser desfeita enquanto a lista de seções permanecia alterada. A transação da quebra agora inclui o step da configuração, formando um único evento reversível. O teste desfaz a orientação da segunda seção, desfaz a quebra, refaz ambas e verifica que uma orientação nova após desfazer a quebra afeta a página inteira, sem seção residual. Inserir quebra de seção dentro de cabeçalho ou caixa é recusado.

### UX-75 — paisagem e zoom cortavam a borda esquerda fora da área rolável — corrigido

Descoberto no teste manual da orientação. Com viewport de 835 px, a página de 1122,5 px estava em `left = -151,25 px`, mesmo com `scrollLeft = 0`. O início do título e das linhas ficava inacessível. A faixa das páginas usava centralização dentro de uma largura menor que a folha.

A faixa agora cresce até a largura necessária, conserva no mínimo a largura disponível e inclui 26 px de espaço lateral. Folhas menores continuam centralizadas; folhas maiores ampliam a área rolável. Na repetição manual, a página passou a `left = 26 px` e a largura rolável passou de 971 para 1175 px. O teste em Chrome verifica as duas bordas via rolagem, zoom de 200%, undo para retrato e centralização após ampliar a janela.

### Experiência no navegador e evidências

- Demo: trocar retrato por paisagem mudou 34 para 36 páginas; Cmd+Z restaurou 34 e Cmd+Shift+Z restaurou 36.
- Margem esquerda alterada de 2 para 3 cm pelo diálogo; após desfazer, reabrir o diálogo mostrou 2 cm novamente.
- Primeira Página Diferente ativada, texto `PRIMEIRA` digitado; dois desfazeres retiraram primeiro o texto e depois a opção; dois refazeres restauraram ambos, com a região da primeira página em edição.
- Console sem erros durante a verificação final.

Capturas:

- [Margem original restaurada no diálogo](screenshots/ux-2026-12-02/margem-historico-restaurada.jpg).
- [Paisagem com borda esquerda acessível](screenshots/ux-2026-12-02/paisagem-borda-esquerda-corrigida.jpg).
- [Opção e texto da primeira página refeitos](screenshots/ux-2026-12-02/primeira-pagina-historico-refeito.jpg).
- `orientacao-historico-refeito.jpg` documenta a etapa intermediária que revelou o recorte; não é a imagem final da correção visual.

A tentativa de acessar o Microsoft Word pelo desktop nesta rodada retornou timeout em cerca de cinco segundos, sem permitir nova observação da interface. Não se declara comparação ao vivo com o Word nesta rodada; permanecem como referências suas capturas e as verificações anteriores.

### Validação e limites

**925 testes distintos aprovados: 843 em VM e 82 em Chrome.** A execução ampla de VM aprovou 842; a execução final dos dez testes de configuração incluiu um teste adicional (843 distintos). Chrome: 59 regressões de UX e 23 testes de view/editor. Análise de `lib`, `test` e exemplo sem problemas, 127 classes de ícones e assets verificados, `diff --check` sem erros.

Logs: `/tmp/dart_quill_round25_units.log`, `/tmp/dart_quill_round25_settings.log`, `/tmp/dart_quill_round25_chrome_final.log`, `/tmp/dart_quill_round25_browser_remaining.log`, `/tmp/dart_quill_round25_analyze.log`, `/tmp/dart_quill_round25_icons.log`.

A pendência de integrar geometria e flags ao histórico, descrita nas rodadas 23/24, foi tratada para os controles existentes. Isso não implementa recursos de seção ainda ausentes nem elimina os limites já registrados de exportação de seções intermediárias. A navegação para páginas ainda não compostas, todas as combinações de cabeçalhos por seção, caixas aninhadas e os demais recursos de paridade continuam pendentes. O modo de edição ativo após cada operação de configuração também precisa de comparação mais ampla com o Word, além dos fluxos cobertos aqui.

## Rodada 26 — seção ativa e recomposição do cabeçalho/rodapé

### UX-76 — configuração usava a seleção antiga do corpo — corrigido nos fluxos testados

Ao entrar no cabeçalho/rodapé de outra página, a seleção do corpo fica estacionada. A resolução da seção continuava lendo essa seleção; Layout podia mostrar a geometria da capa e alterar suas margens enquanto o usuário editava o cabeçalho do anexo em paisagem.

Com uma região ativa, o editor agora conta as quebras de seção anteriores ao primeiro bloco da página editada, usando a mesma informação de entrada que o compositor. Os testes mantêm o cursor do corpo na primeira seção e abrem cabeçalho e rodapé da segunda: a largura mostrada é a paisagem, alterar a margem afeta somente a segunda seção, e undo/redo preserva a capa.

### UX-77 — região aberta continuava compondo na largura antiga — corrigido

O reposicionamento atualizava a largura da superfície e da moldura, mas o compositor da view regional ainda tinha as margens e largura anteriores. O texto em edição podia quebrar em posições diferentes da projeção final.

A view ganhou uma operação de recomposição que conserva o mesmo estado, seleção, plugins e histórico. O cabeçalho/rodapé solicita essa operação quando mudam a largura do papel ou as margens laterais. A região dona de uma caixa aberta continua com a escrita da seleção nativa suspensa: recompor o cabeçalho não rouba o caret da caixa nem troca sua view dona. A atualização respeita a proteção já existente para composição IME; combinações com todos os métodos IME ainda não foram auditadas.

Cobertura adicionada:

- geometria da segunda seção com cabeçalho e rodapé ativos, mantendo a seleção do corpo na primeira;
- aumento da quantidade de linhas após estreitar a área útil, com identidade de estado/view e seleção preservadas;
- undo/redo do texto e das margens após recompor e reabrir a região;
- caixa aberta dentro do cabeçalho preserva texto, seleção e dono após mudar margens;
- Chrome verifica as quebras de linha reais, a seleção nativa dentro de cabeçalho/rodapé e caixa, e a digitação seguinte.

### Verificação manual no navegador

No demo, entrei no cabeçalho e confirmei uma linha com “PREFEITURA MUNICIPAL — Secretaria de Administração”. Pelo diálogo Configurar Página, alterei as margens laterais de 2 cm para 6 cm. O cabeçalho aberto passou imediatamente para duas linhas; o campo editável continuou focado. Digitei `NOVO `, desfiz texto e margens, e refiz ambos sem clicar novamente no conteúdo. A paginação retornou às 34 páginas originais ao desfazer a geometria. O console permaneceu sem erros.

- [Cabeçalho recomposto com margens novas](screenshots/ux-2026-12-02/cabecalho-recomposto-margens.jpg).
- [Texto e recomposição restaurados por refazer](screenshots/ux-2026-12-02/cabecalho-recomposicao-refeita.jpg).

### Validação e limites

**932 testes aprovados: 847 em VM e 85 em Chrome** (62 regressões de UX + 23 testes de view/editor). Análise estática sem problemas; 127 classes de ícones/assets validados; `diff --check` sem erros.

Logs: `/tmp/dart_quill_round26_units.log`, `/tmp/dart_quill_round26_chrome.log`, `/tmp/dart_quill_round26_browser_remaining.log`, `/tmp/dart_quill_round26_analyze.log`.

Continuam exigindo cobertura o remapeamento da página ativa quando uma repaginação elimina páginas anteriores ao cabeçalho editado, a navegação para páginas ainda não compostas e todas as combinações de variantes/cabeçalhos por seção. Esta rodada não altera os limites de exportação de seções intermediárias nem acrescenta os recursos do Word ainda ausentes no backlog.

## Rodada 27 — página ativa durante repaginação

### UX-78 — cabeçalho/rodapé ficava associado ao número antigo da página — corrigido nos fluxos testados

Ao mudar o tamanho do papel, a mesma posição do conteúdo pode passar a outra página. A sessão de cabeçalho/rodapé guardava apenas o índice anterior. Agora guarda uma âncora no corpo e resolve a página correspondente no novo mapa de posições. A configuração de seção também usa essa âncora, sem depender da seleção antiga do corpo. A virtualização mantém disponível a página da região ativa.

Dois testes de modelo cobrem cabeçalho e rodapé numa seção que perde páginas: a região acompanha o conteúdo, conserva texto/seleção e a próxima alteração de margem continua afetando a seção correta.

### UX-79 — paginação progressiva ocultava ou deslocava a edição distante — corrigido nos fluxos testados

Durante a recomposição parcial, a região aguarda sua página ser composta; a caixa de texto aberta acompanha essa suspensão. Quando a página fica disponível, superfície, caixa e réguas são reposicionadas. O foco volta à edição, respeitando um controle ou diálogo que o usuário tenha focado nesse intervalo.

O teste manual também revelou que reposicionar o overlay não rolava o canvas: o cabeçalho correto ficava milhares de pixels abaixo da área visível. A recomposição agora revela a linha editada. Os testes Chrome verificam a linha dentro dos limites do canvas, seleção nativa, foco e digitação posterior, com e sem caixa de texto no cabeçalho.

### Verificação manual no navegador

No demo, editei o cabeçalho distante com `DISTANTE ` e alterei a altura do papel de 29,70 cm para 38,80 cm pelo diálogo Configurar Página. Na repetição com a correção, a sessão passou da página 16 para a página 12; o documento passou de 34 para 26 páginas. O texto permaneceu visível e recebeu `DEPOIS ` sem novo clique no conteúdo. Console sem erros.

- [Cabeçalho remapeado, visível e recebendo texto](screenshots/ux-2026-12-02/cabecalho-pagina-remapeada.jpg).

### UX-80 — desfazer configuração de página sai do cabeçalho — corrigido na rodada 28

No teste manual, desfazer o texto funcionou, mas desfazer em seguida a alteração do papel ativou o histórico do corpo e fechou a região. A ativação do histórico global do corpo ainda chama a saída do cabeçalho. Precisa distinguir alterações de configuração de página de edições de texto do corpo e preservar a região quando apropriado, inclusive na paginação progressiva.

### Validação e limites

A execução ampla desta rodada aprovou **936 testes: 849 em VM e 87 em Chrome**. Após acrescentar a correção de rolagem, foram repetidos os 499 testes de UI/view e os 87 testes Chrome. Análise estática sem problemas; 127 classes de ícones/assets validados; `diff --check` sem erros.

Logs: `/tmp/dart_quill_round27_units.log`, `/tmp/dart_quill_round27_browser.log`, `/tmp/dart_quill_round27_final_units.log`, `/tmp/dart_quill_round27_final_browser.log`, `/tmp/dart_quill_round27_analyze.log`.

A mudança não resolve todas as combinações de primeira página/paridade, âncoras de páginas vazias ou reativação de raízes distantes pelo histórico. A comparação visual continua apoiada nas capturas do Word fornecidas e nas verificações anteriores; não houve nova sessão funcional de automação do Word nesta rodada. Permanecem as limitações de exportação de seções intermediárias e os recursos ausentes registrados no backlog.

## Rodada 28 — desfazer/refazer sem sair da região

### UX-80 — histórico de configuração fechava cabeçalho e caixa — corrigido nos fluxos testados

O coordenador global ativava a raiz do corpo antes de qualquer undo/redo registrado nela. As configurações de página usam esse histórico, embora possam ser alteradas enquanto o usuário edita cabeçalho, rodapé ou caixa. A ativação encerrava essas sessões.

Agora a integração inspeciona a transação que será desfeita/refeita, sem aplicá-la: se todos os steps são de configuração de página, executa o histórico do corpo preservando o editor ativo. Eventos que também alteram o documento, como inserir uma quebra de seção, continuam ativando o corpo. O foco volta à view atual após a operação, inclusive quando a configuração remonta o corpo.

Quatro regressões de modelo reproduziram a falha antes da correção: cabeçalho/rodapé, com/sem caixa. Após a correção, verificam região, instância de edição, seleção, texto e sequência global. Uma quinta regressão assegura que desfazer quebra de seção ainda retorna ao corpo.

### UX-81 — histórico regional reabria o número antigo da página — corrigido com página já composta

Ao ampliar o teste Chrome para desfazer/refazer a geometria em páginas distantes, dois casos falharam: a ativação do histórico de cabeçalho/rodapé usava o índice capturado na abertura da sessão. Depois da repaginação, isso podia desmontar a região correta e alterar a âncora de página.

Se a raiz regional já está ativa, sua sessão é mantida. Para reabrir uma região fechada, o histórico busca a página da âncora no mapa de posições atual. A reativação de uma raiz fechada cuja página ainda não foi composta continua exigindo cobertura própria; não está comprovada por estes testes.

### Teste manual e evidências

No demo, digitei `ANTES ` no cabeçalho, alterei o papel de 29,70 cm para 38,80 cm e digitei `DEPOIS `. Dois Cmd+Z restauraram o texto anterior e as 34 páginas, mantendo o cabeçalho aberto. Dois Cmd+Shift+Z refizeram a geometria e o texto; a digitação de `CONTINUA ` permaneceu no cabeçalho, com 26 páginas.

Repeti com uma caixa de texto no cabeçalho, invertendo a mudança de altura. Desfazer manteve `CAIXA ` em edição; refazer e continuar a digitação produziu `CAIXA DEPOIS CONTINUA`. Console sem erros.

- [Cabeçalho após desfazer configuração](screenshots/ux-2026-12-02/cabecalho-configuracao-undo-preservado.jpg).
- [Cabeçalho após refazer e continuar digitando](screenshots/ux-2026-12-02/cabecalho-configuracao-redo-preservado.jpg).
- [Caixa ainda editável após refazer configuração](screenshots/ux-2026-12-02/caixa-configuracao-redo-preservado.jpg).

Os quatro testes Chrome de paginação progressiva agora incluem undo/redo de texto e geometria, página remapeada, seleção/foco nativos, visibilidade da linha e digitação seguinte, tanto no cabeçalho quanto no rodapé, com e sem caixa.

### Validação e limites

**943 testes aprovados: 854 em VM e 89 em Chrome** (66 regressões de UX + 23 testes de view/editor). Análise estática sem problemas; 127 classes de ícones/assets validados; `diff --check` sem erros.

Logs: `/tmp/dart_quill_round28_before.log` (reprodução das quatro falhas), `/tmp/dart_quill_round28_units.log`, `/tmp/dart_quill_round28_browser.log`, `/tmp/dart_quill_round28_progressive.log`, `/tmp/dart_quill_round28_analyze.log`.

O objetivo de equivalência completa ao Word continua aberto: esta rodada não implementa os recursos ausentes do backlog, não resolve exportação de geometria de seções intermediárias e não comprova todas as combinações de variantes, páginas vazias e navegação durante composição parcial.

## Rodada 29 — configurações de seções no DOCX

### UX-82 — quebra criada e geometria intermediária desapareciam ao salvar — corrigido nos fluxos testados

O editor mantinha a lista de configurações das seções, mas a exportação transmitia somente a configuração final. Uma quebra criada na UI existia como `style.sectionBreak` no modelo e não ganhava o `w:sectPr` necessário no DOCX. A reprodução inicial criou duas seções; ao salvar e importar, restava apenas uma.

Os caminhos de exportação de documento novo, snapshot, bytes originais e bytes originais assíncronos agora recebem a lista de configurações. Cada parágrafo que encerra uma seção grava sua geometria em `w:pPr/w:sectPr`; a última configuração vai para o `sectPr` final do corpo. Orientação, tamanho, margens, distâncias de cabeçalho/rodapé e colunas foram cobertos. A alteração apenas do espaçamento entre colunas também passa a ser gravada.

O patch preserva referências e propriedades desconhecidas do XML de seção e os demais elementos do parágrafo. Geometrias importadas sem alteração mantêm o XML do corpo intacto no caso testado, sem invalidar desnecessariamente os hints de paginação. A lista explícita é validada contra a quantidade de fronteiras no modelo, para não salvar uma associação silenciosamente incorreta.

### UX-83 — cabeçalho/rodapé novo precisava começar na primeira seção — corrigido

Ao gerar seções em um documento novo, manter as referências aos cabeçalhos apenas na seção final deixaria as anteriores sem essas regiões no Word: a herança avança no documento. A primeira seção nova agora recebe as referências globais, permitindo que as seguintes as herdem. Referências de seções importadas permanecem preservadas.

### Integração do seletor de arquivos — corrigida e retestada

O primeiro teste de reabertura via automação falhou porque o input de arquivo era criado fora do DOM; o seletor não conseguia resolver seu nó. O adaptador agora mantém um input oculto anexado ao documento enquanto o seletor está aberto e o remove em `change`/`cancel`. A reabertura pela mesma ferramenta funcionou após a alteração. Isso comprova a correção do fluxo automatizado usado nesta auditoria; não foi constatado que todo usuário manual sofria da mesma falha.

### Verificação manual no navegador

No demo, inseri uma quebra de seção pelo menu Layout → Quebras → Próxima Página e apliquei Paisagem à primeira seção, mantendo Retrato na seguinte. Exportei por Arquivo → DOCX e reabri por Arquivo → Abrir DOCX.

O arquivo `/Users/isaque/Downloads/Estudo Técnico Preliminar (13).docx` contém dois `sectPr`: 16838 × 11906 twips e 11906 × 16838 twips. Após reabrir, as páginas mediram aproximadamente 1122,52 × 793,72 px e 793,72 × 1122,52 px a 100%, respectivamente. A contagem permaneceu em 35 páginas e 21989 palavras; cabeçalho e rodapé ficaram visíveis nas duas seções. Console sem erros.

- [Documento antes de reabrir](screenshots/ux-2026-12-02/secoes-orientacao-antes-salvar.jpg).
- [Paisagem e retrato preservados após reabrir, zoom 50%](screenshots/ux-2026-12-02/secoes-orientacao-docx-reaberto.jpg).

### Validação e limites

**950 testes aprovados: 861 em VM e 89 em Chrome**. Análise estática sem problemas; 127 classes de ícones/assets validados; `diff --check` sem erros.

Novos casos: exportação de três seções com geometrias/colunas/distâncias distintas; edição de seções intermediárias pelos três caminhos de arquivos importados; preservação de bookmark, início da numeração e alinhamento vertical; XML sem alteração quando a geometria não mudou; referências de cabeçalho/rodapé na primeira seção nova; quebra e orientação criadas pela UI.

Logs: `/tmp/dart_quill_round29_before.log`, `/tmp/dart_quill_round29_sections.log`, `/tmp/dart_quill_round29_units.log`, `/tmp/dart_quill_round29_browser.log`, `/tmp/dart_quill_round29_analyze.log`.

Esta rodada resolve a limitação anterior de exportação das geometrias intermediárias nos fluxos testados. Continuam exigindo auditoria a sincronização da lista de seções ao apagar/copiar fronteiras por edição livre, a inserção de seções em arquivos com cabeçalhos diferentes por seção, variantes de primeira página/paridade e a implementação de “Vincular ao Anterior”. Quebras contínuas e por paridade permanecem ausentes; os demais recursos faltantes do Word continuam no backlog.

## Rodada 30 — edição livre das fronteiras de seção

### UX-84 — apagar e dividir parágrafos desassociava as configurações de seção — corrigido nos fluxos testados

A lista de geometrias era atualizada pelos comandos explícitos de Layout, mas não acompanhava a edição comum do texto. Apagar uma fronteira deixava a configuração antiga na lista; Enter podia duplicar a marca de seção nos dois fragmentos do parágrafo.

A reconciliação agora acompanha os tokens de fechamento dos parágrafos através das transações. Enter mantém a fronteira no segundo fragmento, sem criar outra seção. Apagar a fronteira elimina a configuração anterior e a seção unida recebe a configuração seguinte, conforme o [comportamento documentado do Word](https://support.microsoft.com/en-us/word/delete-a-section-break). A atualização faz parte do mesmo evento de histórico: desfazer/refazer restaura texto e geometria juntos. Substituir todo o conteúdo também remove as fronteiras, mantendo a configuração final.

### UX-85 — Backspace/Delete não uniam parágrafos entre superfícies de páginas — corrigido

Na fronteira de dois parágrafos, o fallback removia apenas um dos dois tokens estruturais. Além disso, ao chegar ao limite de uma página, o navegador pode não emitir `beforeinput`, pois a próxima página é outro `contenteditable`. O editor agora trata Backspace/Delete nesses limites e remove o intervalo correto, preservando o restante do documento e o histórico. Os testes em Chrome cobrem os dois caminhos: teclado e `beforeinput`, nas duas direções.

### UX-86 — copiar/colar seção perdia sua geometria ou criava quebra ao copiar palavras — corrigido para a área de transferência do editor

Copiar uma seleção que inclui o fechamento da seção transporta sua configuração. Colar no mesmo documento ou em outro aplica essa configuração somente à fronteira copiada. Selecionar apenas palavras de um parágrafo que encerra uma seção não copia a quebra. O mecanismo é compartilhado pelos comandos da ribbon e pelo clipboard HTML nativo; os metadados transitórios são removidos após a colagem.

Foram cobertos cópia interna, colagem em outro documento, cópia/colagem com `ClipboardEvent` e `DataTransfer` reais em Chrome, seleção parcial, exportação e undo/redo. A interoperabilidade de quebras pelo HTML copiado diretamente do Word ainda precisa de auditoria.

### UX-87 — última quebra apagada reaparecia no DOCX importado — corrigido

Dois testes novos falharam antes da correção: depois de unir três seções até restar uma, exportar o documento importado recriava uma fronteira guardada no XML original do parágrafo. O editor agora transmite a configuração explícita da seção única quando houve alteração estrutural. Isso permite remover o `sectPr` antigo, em vez de preservá-lo como conteúdo não editado. Os caminhos snapshot, bytes síncrono e bytes assíncrono passaram após a correção.

### Teste manual e evidência do arquivo

Reabri a amostra da rodada 29, com a primeira seção em paisagem e a seguinte em retrato. Posicionei o cursor no fim de “Estudo” e pressionei Delete. O título voltou a “Estudo Técnico Preliminar”, o documento passou de 35 para 34 páginas e a primeira página adotou retrato. Cmd+Z restaurou as 35 páginas; Cmd+Shift+Z retornou às 34.

Exportei e reabri `/Users/isaque/Downloads/Estudo Técnico Preliminar (13) (1).docx`: permaneceram **34 páginas e 21989 palavras**, com página medindo aproximadamente **793,72 × 1122,52 px** a 100%. A inspeção de `word/document.xml` confirmou **um único `sectPr`, 11906 × 16838 twips, portrait**.

- [Após apagar a fronteira](screenshots/ux-2026-12-02/secao-excluida-adota-retrato.jpg).
- [DOCX salvo e reaberto sem a fronteira antiga](screenshots/ux-2026-12-02/secao-excluida-docx-reaberto.jpg).

### Validação e limites

**965 testes aprovados: 870 em VM e 95 em Chrome**. `dart analyze lib test example/office_editor` sem problemas; 127 classes de ícones/assets verificados; `diff --check` sem erros.

A validação desta rodada inclui os testes anteriores e 15 novos casos: nove em VM e seis em Chrome. Logs: `/tmp/dart_quill_round30_import_before.log`, `/tmp/dart_quill_round30_import_after.log`, `/tmp/dart_quill_round30_final_units.log`, `/tmp/dart_quill_round30_final_browser2.log` e `/tmp/dart_quill_round30_final_analyze.log`.

Esta rodada cobre fronteiras em parágrafos de primeiro nível, Enter, união, remoção de blocos, substituição total e clipboard do editor. Permanecem pendentes cabeçalhos diferentes por seção, “Vincular ao Anterior”, quebras contínuas/paridade e os recursos das abas ainda ausentes. Não foi certificada paridade integral com o Word.

## Rodada 31 — Várias Páginas e foco na página selecionada

### UX-88 — comando Várias Páginas ausente — implementado e testado

A aba Exibir e o diálogo Zoom agora oferecem Várias Páginas. O comando calcula um zoom inicial que acomoda duas folhas inteiras; a grade mostra a quantidade de colunas que cabe na largura disponível conforme o zoom e a janela. Uma Página e Largura da Página retornam à coluna única. O ícone `multiple-pages` já existente na biblioteca Quill Icons foi incluído no pacote do editor.

O modo mantém o mesmo documento, grafo de páginas, seleção, histórico e geometria de exportação. A disposição é apenas visual. A virtualização passa a montar as linhas visíveis, mais a margem de segurança e as páginas fixadas pela seleção. Páginas de tamanhos diferentes compartilham a altura da maior folha de cada linha; réguas, navegação, cabeçalhos e caixas acompanham a página correta.

A referência é a [documentação oficial de zoom do Word](https://support.microsoft.com/en-us/excel/zoom-in-or-out-of-a-document-presentation-or-worksheet), que inclui Uma Página, Várias Páginas e Largura da Página, além das capturas do Word fornecidas pelo usuário. A tentativa de inspeção pelo aplicativo Microsoft Word nesta rodada terminou em timeout da automação; não foi obtida uma nova comparação ao vivo.

### UX-89 — devolver o foco rolava para outra página — corrigido

O teste manual navegou até a página 24 e fechou o painel de navegação; o editor saltou para páginas anteriores. `focus()` focava a primeira superfície montada, mesmo quando o cursor estava em outra página. Agora procura a superfície que contém a seleção e só usa a primeira como fallback quando a posição não está projetada. O painel reorganiza a grade antes de restaurar o foco.

A suíte completa expôs ainda outra causa: remontar a janela virtualizada e restaurar a seleção nativa podia alterar a rolagem que a navegação acabara de definir. As atualizações da janela e da quantidade de colunas agora preservam `scrollTop`/`scrollLeft` durante a projeção. A alteração só de CSS para desativar scroll anchoring não resolveu o caso e foi retirada.

Uma regressão em Chrome reproduziu o salto antes da correção. O reteste manual manteve **Página 24 de 34**, com as folhas 23 e 24 lado a lado e a régua sobre a folha da seleção. Foram cobertas também a coluna única e a volta ao modo múltiplo pelo diálogo Zoom.

### UX-90 — slider divergente e status no intervalo entre páginas — corrigidos

O comando ajustou o zoom para 46%, mas o input range aceitava passos de 10 e expunha 50%, divergindo do rótulo e da escala real. O slider agora aceita passos de 1%; os botões +/− mantêm os incrementos existentes de 10 pontos percentuais.

Quando o topo do viewport estava no espaço entre linhas de folhas, o status podia anunciar a linha anterior, já fora da tela. A resolução da primeira linha visível agora reconhece esse intervalo. Em Várias Páginas, se a seleção está nessa linha, a barra indica a folha selecionada, inclusive a da direita. Com cabeçalho/rodapé ativo, indica a página da região editada.

### Verificação manual

Na demonstração de **34 páginas e 21989 palavras**, Exibir → Várias Páginas apresentou duas folhas lado a lado a **46%**. Digitei na folha direita: a barra passou a Página 2, o texto foi inserido no lugar correto e Cmd+Z o removeu. Naveguei até Página 24, fechei o painel e conferi a permanência nas folhas 23/24. Testei Uma Página e a opção Várias páginas do diálogo Zoom. O slider e o rótulo passaram a concordar em 46%.

- [Duas folhas lado a lado](screenshots/ux-2026-12-02/varias-paginas-duas-folhas.jpg).
- [Página 24 após fechar a navegação](screenshots/ux-2026-12-02/varias-paginas-navegacao-24.jpg).
- [Cabeçalho ativo na folha direita](screenshots/ux-2026-12-02/varias-paginas-cabecalho-direito.jpg): página e moldura em x=423 px, larguras 365,109375 e 365,09375 px; status Página 2 de 34.

### Validação e limites

**973 testes aprovados: 872 em VM e 101 em Chrome**. Análise estática sem problemas, 128 classes de ícones/assets verificadas e `diff --check` sem erros.

Testes novos cobrem: geometria de linhas com seções mistas; identidade do documento/grafo/histórico; edição real na folha direita e undo/redo; virtualização de várias colunas; navegação profunda; redução da largura da janela; régua vertical; cabeçalho e caixa de texto na folha direita; diálogo de zoom, cancelamento e estado marcado; fechamento da navegação nos dois modos e retorno pelo diálogo.

Logs: `/tmp/dart_quill_round31_nav_debug.log` (falha reproduzida), `/tmp/dart_quill_round31_nav_fix.log`, `/tmp/dart_quill_round31_dialogdeep_fix.log`, `/tmp/dart_quill_round31_units_complete.log`, `/tmp/dart_quill_round31_browser_complete.log` e `/tmp/dart_quill_round31_analyze_complete.log`.

A disposição implementada é a grade de páginas com rolagem vertical. Não implementa o modo de movimento horizontal “Lado a Lado”, Layout da Web, Contorno, Rascunho, janelas divididas ou o seletor visual de uma grade arbitrária no diálogo Zoom. Essas funções e os recursos ausentes das demais abas permanecem no backlog de compatibilidade com o Word.

## Rodada 32 — Referências, sumário automático e tabulações no DOCX

### UX-91 — sumário inexistente — implementado no escopo descrito

A aba **Referências** passa a oferecer Sumário Automático, Sumário Personalizado, Atualizar Tabela e Remover Sumário. A inserção usa os títulos do corpo, cria indicadores persistentes e campos reais `TOC`/`PAGEREF`, calcula as páginas depois da própria inserção e permite desfazer/refazer a operação inteira em uma etapa. A prévia de composição não troca o documento nem o grafo atualmente mostrado.

O diálogo de atualização distingue **apenas números de página** de **sumário inteiro**. A primeira opção conserva o texto das entradas; a segunda relê os títulos, incluindo adições e exclusões. F9 com o cursor no campo e botão direito → Atualizar Campo abrem o mesmo diálogo. F9 fora do campo não atualiza um sumário distante e não atravessa um diálogo já aberto. Ctrl/Cmd+clique nos links internos leva ao indicador do título. Inserção/atualização ficam indisponíveis durante a edição de cabeçalho ou caixa, para não alterar inadvertidamente a seleção do corpo.

Inserir um sumário com o cursor no campo existente substitui o atual em uma etapa de histórico, sem aninhar campos. Atualizar um entre vários sumários não reescreve o cache dos demais. Ambos os casos têm regressões específicas.

O diálogo personalizado permite escolher quantidade de níveis, presença dos números, alinhamento à direita e preenchimento nenhum/pontos/traços. Um teste encontrou perda das opções quando o sumário inicialmente não tinha títulos: o parágrafo vazio agora guarda as mesmas tabulações das entradas. Ao excluir um título, a atualização só dos números apresenta erro de indicador ausente; a atualização inteira remove a entrada correspondente.

Os links do sumário deixaram de herdar o sublinhado genérico de hyperlinks. Essa apresentação acompanha a remontagem das páginas virtualizadas sem alterar links comuns ou a formatação explícita do texto. Os comandos da aba receberam ícones da fonte e largura suficiente para os rótulos.

Referências funcionais: [Atualizar um sumário — Microsoft](https://support.microsoft.com/en-us/word/update-a-table-of-contents) e [Atualizar campos — Microsoft](https://support.microsoft.com/en-us/word/update-fields). A aparência também considera as capturas fornecidas pelo usuário. Nesta rodada não foi feita nova inspeção do aplicativo Word; a abertura do DOCX produzido no Word nativo permanece sem verificação.

### UX-92 — tabulações editadas não eram exportadas — corrigido

A exportação aplicava recuos e espaçamento do estilo de apresentação, mas ignorava `style.tabs`. Um sumário com preenchimento e alinhamento podia reabrir sem essas propriedades. O codec agora grava as tabulações explícitas, incluindo posição, alinhamento e líder, sobrepondo as propriedades importadas quando há edição. A correção beneficia também tabulações alteradas pela régua. As propriedades existentes continuam preservadas quando não há override.

O teste de ida e volta falhou antes da correção (`hyphen` virou `none`) e passou depois. Cobertura inclui sumário padrão com tabulação à direita/pontos e personalizado sem números, limitado a dois níveis, com tabulação à esquerda/traços.

### Verificação manual e evidências

Na demonstração original de **34 páginas e 21989 palavras**, Referências → Sumário Automático inseriu **25 entradas** e repaginou para **35 páginas e 22090 palavras**. As entradas exibiram números de 1 a 34. Ctrl/Cmd+clique em “17. Seção 17” levou ao título na página 24. O primeiro teste de F9, após focar uma superfície virtualizada diferente da seleção, perdeu foco; o reteste com clique dentro do sumário abriu corretamente o diálogo. Esse resultado também foi coberto em Chrome.

Foram testados Cancelar, F9, Atualizar Campo pelo botão direito, atualização inteira e exportação/reabertura pelo seletor DOCX. No arquivo reaberto, Sumário Personalizado com números desmarcados substituiu as 25 entradas existentes sem duplicá-las (22065 palavras); Cmd+Z restaurou as entradas com números. A reabertura final manteve **35 páginas, 22090 palavras, alinhamento à direita e pontos**, com Atualizar Tabela disponível.

O arquivo de teste final ficou em `/Users/isaque/Downloads/Estudo Técnico Preliminar (15).docx`. Inspeção do `word/document.xml`: **1 campo TOC, 25 campos PAGEREF, 26 indicadores, 50 hyperlinks internos e 25 tabulações à direita com preenchimento pontilhado**. Essa inspeção não substitui uma abertura no Word.

- [Sumário inserido e comandos de Referências](screenshots/ux-2026-12-02/sumario-automatico-referencias.jpg).
- [Diálogo aberto por F9](screenshots/ux-2026-12-02/sumario-atualizar-dialogo.jpg).
- [DOCX reaberto com pontos e números alinhados](screenshots/ux-2026-12-02/sumario-docx-reaberto.jpg).

### Validação e pendências

**984 testes aprovados: 879 em VM e 105 em Chrome**. Análise estática sem problemas; 129 classes de ícones/assets verificadas; `diff --check` sem erros.

Onze testes novos cobrem inserção/histórico/exportação, atualização parcial versus inteira, sumário sem títulos, indicador excluído, sumário de 80 títulos ocupando várias páginas, preservação de opções no DOCX, diálogo/F9/Escape, links após reabertura, cancelamento e menu contextual. O caso longo compara cada número do sumário com a página real do título após a paginação.

Logs: `/tmp/dart_quill_round32_toc_units.log`, `/tmp/dart_quill_round32_toc_browser.log`, `/tmp/dart_quill_round32_units_complete.log`, `/tmp/dart_quill_round32_browser_complete.log` e `/tmp/dart_quill_round32_analyze_complete.log`.

A aba Referências permanece **parcial**. Ainda faltam notas de rodapé/fim, citações/bibliografia, índice remissivo, sumário de ilustrações e demais fluxos do Word. Este sumário usa nós de título do corpo e números físicos de página; não implementa numeração romana/reinício por seção, mapeamento livre de estilos/níveis de estrutura, títulos dentro de tabelas/caixas, todas as opções de campo do Word, nem galeria de modelos/estilos TOC editáveis. Sumários importados dentro de controles de conteúdo `w:sdt` ainda podem permanecer opacos e não recebem este fluxo de atualização. A preservação do campo e dos links foi testada no editor, sem certificar equivalência visual integral no Word.

## Rodada 33 — sumários importados dentro de controles de conteúdo do Word

### UX-93 — sumário `w:sdt` ficava opaco e fora da edição — corrigido para controles de parágrafos sem proteção

O leitor tratava todo `w:sdt` como bloco opaco, inclusive quando seu conteúdo era um sumário com parágrafos, hyperlinks e campos TOC/PAGEREF já suportados. A importação do editor agora expõe esses parágrafos e conserva um envelope do controle nos metadados Word. O compositor pode paginar e editar o conteúdo; a exportação reagrupa os parágrafos e restaura `w:sdtPr`, `w:sdtEndPr`, atributos, identificador e demais metadados do envelope.

Quando o grupo está intocado, o writer reaproveita o XML original do controle. Quando há alteração, substitui somente seu conteúdo, sem reutilizar texto antigo. A mesma lógica atende exportação a partir de snapshot, bytes síncronos/assíncronos e documento novo. A estrutura é a descrita pela [Microsoft para SdtContentBlock](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.sdtcontentblock?view=openxml-3.0.1): conteúdo de bloco dentro de um controle estruturado.

A atualização inteira conserva o vínculo ao controle; remover/substituir alcança também seu título e os parágrafos finais. A identificação não depende do nome inglês `TOCHeading`, pois documentos podem usar IDs de estilos localizados. Um teste usa `TituloDoSumario` e um parágrafo vazio após o campo. Desfazer restaura tanto o conteúdo quanto os metadados.

### Compatibilidade dos dados de origem

Expandir um bloco em vários parágrafos muda seus ordinais. O mapa de origem passa a declarar `expandedTocControls`; ao exportar snapshots antigos sem esse sinalizador, o leitor conserva a estrutura opaca anterior. Isso impede que uma edição num snapshot antigo duplique o controle ou associe parágrafos aos blocos errados. A compatibilidade foi coberta nos caminhos de bytes síncrono e assíncrono.

Controles com bloqueio, vínculo a dados ou semântica temporária continuam opacos, assim como controles com estrutura aninhada ainda não suportada. A alteração não libera edição de conteúdo protegido nem remove seus metadados.

### Teste manual e evidências

Foi usado o [DOCX de teste com controle de sumário](../test/assets/docx/toc_content_control.docx), gerado por `tocContentControlFixture` em `test/support/test_helpers.dart`. É uma **fixture OOXML sintética**, não um arquivo produzido e certificado pelo aplicativo Word. Ela contém duas entradas, títulos em páginas distintas, hyperlinks, campos aninhados, metadados no controle e um bloco XML opaco externo.

O navegador abriu **3 páginas e 9 palavras**. Ctrl/Cmd+clique em “Título original” levou ao título; acrescentei “ revisado” pelo teclado/colar. Atualizar apenas números manteve a entrada antiga. Atualizar o sumário inteiro passou a mostrar “Título original revisado”, com páginas 2 e 3. Exportar e reabrir manteve **3 páginas, 11 palavras** e F9 continuou abrindo Atualizar Sumário.

O arquivo salvo ficou em `/Users/isaque/Downloads/toc_content_control.docx`. A inspeção de `word/document.xml` confirmou **um único `w:sdt`**, ID **4242**, tag **preservar-metadados**, o cache atualizado e o bloco `w:customXml` externo preservado.

- [Sumário importado e editável](screenshots/ux-2026-12-02/sumario-sdt-importado.jpg).
- [Sumário atualizado e reaberto](screenshots/ux-2026-12-02/sumario-sdt-atualizado-reaberto.jpg).

A tentativa de inspeção no aplicativo Microsoft Word terminou em timeout da automação. Não foi validada a abertura do arquivo salvo no Word nativo nesta rodada.

O watcher do exemplo reteve um erro de asset após a criação/remoção de um helper de teste. O helper foi integrado ao arquivo de suporte existente; confirmei o processo do servidor, encerrei esse processo, limpei somente o build do exemplo e reiniciei o servidor. A recompilação terminou com sucesso e os testes visuais usaram a versão nova. Log atual: `/tmp/dart_quill_office_server_round33.log`.

### Validação e limites

**1009 testes aprovados: 903 em VM e 106 em Chrome.** A suíte principal teve 885 testes em VM; outros 18 testes de assinatura, quebra de texto e conversor DOCX também passaram. Análise estática sem problemas, 129 classes de ícones/assets verificadas e `diff --check` sem erros.

Sete testes novos cobrem: importação síncrona/assíncrona equivalente; preservação byte a byte sem edição; edição sem restaurar cache antigo; os quatro caminhos de exportação; controles protegidos/vinculados; snapshots antigos; atualização, remoção, substituição e histórico com título localizado/parágrafo final; projeção e atualização pelo diálogo em Chrome.

Logs: `/tmp/dart_quill_round33_sdt_units.log`, `/tmp/dart_quill_round33_sdt_browser.log`, `/tmp/dart_quill_round33_toc_final.log`, `/tmp/dart_quill_round33_units_complete.log`, `/tmp/dart_quill_round33_browser_complete.log`, `/tmp/dart_quill_round33_additional_docx.log` e `/tmp/dart_quill_round33_analyze_complete.log`.

O suporte não é um editor genérico de controles de conteúdo. Continuam pendentes controles aninhados/com tabelas, comportamento de bloqueios e vínculo a dados, cópia/movimentação parcial entre controles e a galeria visual do Word. A atualização inteira ainda usa a apresentação gerada pelo editor; a preservação integral dos estilos TOC personalizados ao regenerar entradas precisa de trabalho adicional. Permanecem também numeração por seção/romana, demais opções dos campos e os recursos ausentes das outras abas. Esta rodada não certifica paridade integral com o Word.

## Rodada 34 — estilos e tabulação do sumário após atualização

### UX-94 — atualizar o sumário inteiro apagava os estilos dos níveis — corrigido nos atributos suportados

A reprodução usou `test/assets/docx/toc_custom_styles.docx`, fixture sintética com um controle TOC e estilos personalizados: `Sumrio1` (nome `toc 1`, Times New Roman 14, negrito e roxo), `IndiceDetalhes` (nome `Sumário 2`, tamanho 11, itálico e verde) e `TOC3` (tamanho 10, sublinhado e azul). Não é um arquivo gerado pelo Word nativo. O teste falhou antes da correção: o primeiro parágrafo atualizado perdia o identificador `Sumrio1`.

Ao regenerar as entradas, o editor agora resolve o estilo TOC por nível pelo identificador ou nome, incluindo nomes localizados, aplica fonte, tamanho, negrito, cor, itálico, sublinhado, recuos e espaçamentos suportados pelo catálogo e preserva o vínculo ao estilo no DOCX. Um novo título de terceiro nível recebe seu estilo correspondente. A atualização apenas dos números mantém as alterações diretas existentes; a atualização inteira reaplica os estilos dos níveis. Desfazer restaura o documento anterior em uma etapa.

Referência funcional: a documentação oficial permite modificar os estilos dos níveis do sumário em [Format or customize a table of contents in Word](https://support.microsoft.com/en-us/word/format-or-customize-a-table-of-contents-in-word). Esta rodada não repetiu a comparação no aplicativo Word; as tentativas recentes de acessar o aplicativo pelo desktop expiraram.

### UX-95 — atualização deslocava a tabulação dos números — corrigido no cenário reproduzido

A posição importada de 9000 twips era substituída pela largura útil da página, 9026 twips. No navegador isso movia os números 1,734375 px para a direita. A leitura do campo agora conserva a posição da tabulação existente e a atualização a reutiliza. Inserções novas continuam calculando a posição pela largura útil.

Teste manual no editor compilado: abrir a fixture, Referências → Atualizar Tabela → Atualizar o sumário inteiro → OK, exportar DOCX e reabrir o arquivo baixado. O documento manteve 3 páginas e 9 palavras; as coordenadas dos títulos e números ficaram idênticas antes, depois e após reabrir. A exportação usada foi `/Users/isaque/Downloads/toc_custom_styles.docx`.

![Sumário com estilos importados](screenshots/ux-2026-12-02/sumario-estilos-importados.jpg)

![Sumário atualizado e reaberto](screenshots/ux-2026-12-02/sumario-estilos-atualizados-reaberto.jpg)

### UX-96 — números de níveis com fontes distintas não terminam no mesmo ponto — aberto nesta rodada; tratado na rodada 35

Na mesma fixture, ambos os níveis usam tabulação direita em 9000 twips, mas a borda direita do número de primeiro nível fica em 729,34375 px e a do segundo em 722,828125 px, diferença de 6,515625 px. A divergência existe na importação original e permanece igual após atualizar e reabrir. A atualização não é sua origem.

A investigação identificou que o exemplo não possui arquivos de fonte em `web/fonts`, e o caminho de fallback do compositor mede por família com as métricas embarcadas, enquanto o DOM utiliza a fonte disponível no navegador, inclusive peso e itálico. Essa é uma hipótese sustentada pelo código para a diferença observada, ainda sem teste isolado que determine toda a contribuição de cada variante. Corrigir medição/projeção e comparar com fonte real/Word permanece pendente; não foi aplicado um deslocamento fixo para mascarar o erro.

### Validação e limites desta rodada

**1011 testes aprovados: 904 em VM e 107 em Chrome.** A suíte principal teve 886 testes em VM; os outros 18 cobrem assinatura, quebra de texto e conversor DOCX. Análise estática sem problemas, 129 classes de ícones/assets verificadas e `diff --check` sem erros. Os dois testes novos cobrem estilos de três níveis, propriedades visuais, preservação da tabulação, atualização parcial/inteira, novo nível, undo e exportação/reabertura. O teste Chrome compara fonte, tamanho, cor, peso, itálico e coordenadas horizontais de títulos e números.

Logs: `/tmp/dart_quill_round34_styles_before.log`, `/tmp/dart_quill_round34_styles_after.log`, `/tmp/dart_quill_round34_styles_browser.log`, `/tmp/dart_quill_round34_units_complete.log`, `/tmp/dart_quill_round34_browser_complete.log`, `/tmp/dart_quill_round34_additional_docx.log` e `/tmp/dart_quill_round34_analyze_complete.log`.

A preservação dos atributos suportados resolve parte da pendência da rodada 33. Ainda faltam propriedades de estilo que o catálogo não representa, tabulações diferentes por nível/múltiplas tabulações, opções avançadas do campo, numeração por seção/romana e confirmação visual no Word nativo. UX-96 e as demais lacunas de recursos continuam abertas. Não há certificação de paridade integral com o Word.

## Rodada 35 — métricas por variante e alinhamento dos números

### UX-96 — medição ignorava negrito/itálico no fallback — corrigido no cenário reproduzido

A hipótese da rodada 34 foi confirmada: sem uma face TTF carregada, `LayoutComposer` consultava as métricas apenas pela família. Texto desenhado em Times New Roman Bold/Italic era medido como Regular. O teste Chrome falhou antes da correção com diferença de 6,515625 px entre números que compartilham a mesma tabulação direita.

`FontRegistry` agora registra, resolve e armazena em cache a combinação família/peso/itálico, inclusive através de aliases. A interface anterior continua válida; variantes ausentes usam a regular. O compositor utiliza a variante na medição horizontal e vertical. Fontes reais fornecidas pela aplicação continuam sendo a autoridade preferencial. Foram geradas 12 tabelas de variantes: Bold, Italic e BoldItalic para Arial, Times New Roman, Courier New e Carlito. As primeiras três famílias usam métricas compatíveis de Liberation 2.1.5; Carlito usa a revisão já fixada no projeto. Origem, hashes e licença estão em `THIRD_PARTY.md`; nenhum binário de fonte foi acrescentado ao pacote.

A conferência dos dados gerados comparou **6474 avanços das 12 variantes** com seus arquivos-fonte. Uma verificação adicional com as fontes Arial, Times New Roman e Courier New instaladas no macOS encontrou os mesmos avanços nas quatro frases amostradas, em cada uma das quatro variantes. Isso verifica as amostras, não toda a tipografia ou paginação do Word.

Teste manual: importar a fixture da rodada 34, atualizar o sumário inteiro, exportar DOCX e reabrir. As bordas direitas passaram a 722,078125 px e 722,015625 px: diferença de **0,0625 px**, antes e depois de reabrir. O documento manteve 3 páginas e 9 palavras. O novo teste Chrome também verifica as quatro variantes de Arial, Times New Roman e Courier New, com tolerância de 0,25 px entre as bordas.

![Sumário com variantes alinhadas](screenshots/ux-2026-12-02/sumario-variantes-alinhadas.jpg)

O PDF exportado foi renderizado com Poppler e as três páginas foram inspecionadas. A extração geométrica confirmou que ambos os números terminam em **522 pt**. Os recursos do PDF usam Times-Bold e Times-Italic. O arquivo testado foi `/Users/isaque/Downloads/toc_custom_styles.pdf`; a reabertura DOCX usou `/Users/isaque/Downloads/toc_custom_styles (1).docx`.

![Página do PDF com números alinhados](screenshots/ux-2026-12-02/sumario-variantes-pdf.png)

### UX-97 — paginação do corpus TR mudou para 141 páginas — aberto; teste mantido falhando

A suíte ampla detectou um impacto ainda não resolvido: o corpus TR, cuja referência existente exige **140 páginas**, passou a **141 páginas**, tanto com quanto sem os hints de paginação do DOCX. A página 53 contém um parágrafo vazio real (`b750`, posição 146728), que transbordou da página anterior e é seguido por uma quebra manual. O Anexo III e a tabela longa começam agora na página 54. A medição com as fontes TTF reais instaladas também produz 141 páginas nesse corpus. A fronteira textual da página 19 também mudou com o fallback; não foi certificada como equivalente ao Word.

Não foi apagado o parágrafo do documento, nem alterada a expectativa de 140 páginas para esconder a divergência. O teste `TR mantém 140 páginas, anexos e tabela em cache e paginação natural` continua falhando e deve orientar a próxima investigação. A igualdade das larguras amostradas com as fontes reais justifica a correção da medição, mas **não prova** que a nova paginação está correta. O acesso ao Word pelo desktop voltou a expirar nesta rodada, e não havia sessão Word conectada no controle de documentos. A comparação nativa dessa fronteira permanece pendente.

### Validação e limites desta rodada

**1035 testes passaram; 1 teste continua falhando.** Detalhamento: suíte principal VM, 886 aprovados e 1 falha (UX-97); Chrome, 108 aprovados; suítes adicionais de registro/carregamento de fontes, assinatura, quebra de texto e conversor DOCX, 41 aprovados. Análise estática sem problemas, 129 classes de ícones/assets verificadas e `diff --check` sem erros. Não se trata de uma suíte totalmente verde.

Logs: `/tmp/dart_quill_round35_alignment_before.log`, `/tmp/dart_quill_round35_alignment_after.log`, `/tmp/dart_quill_round35_metrics_units.log`, `/tmp/dart_quill_round35_variants_browser.log`, `/tmp/dart_quill_round35_units_complete.log`, `/tmp/dart_quill_round35_browser_final.log`, `/tmp/dart_quill_round35_additional_units.log`, `/tmp/dart_quill_round35_analyze_final.log`, `/tmp/dart_quill_round35_metrics_probe.log` e `/tmp/dart_quill_round35_blank_probe.log`.

O fallback continua sendo aproximado para versões distintas de fontes, kerning, shaping e caracteres fora das tabelas. A documentação do exemplo foi corrigida para deixar esse limite explícito. A correção é da medição usada pelo editor avançado; o exportador Delta linear possui seu próprio caminho e não foi refeito nesta rodada. UX-97 e as demais pendências de paridade permanecem abertas.

## Rodada 36 — recuo herdado nas células e referência PDF do Word

### UX-98 — primeira linha saía da borda da célula — corrigido no cenário reproduzido

O estilo `Textonormal` do corpus TR contém recuo esquerdo de 788 twips e deslocamento pendente (`hanging`) de 431 twips. Diversos parágrafos das tabelas substituem esses valores com `left="0"` e `firstLine="0"`. A mesclagem tratava `firstLine` e `hanging` como propriedades independentes e conservava o `hanging` herdado. O resultado era um recuo de primeira linha de **−431 twips**, fazendo o texto invadir a célula anterior.

A mesclagem agora trata as duas representações como alternativas da mesma propriedade: `firstLine` explícito, inclusive zero, cancela `hanging` herdado; `hanging` explícito cancela `firstLine` herdado. Quando ambos aparecem no mesmo nível, `hanging` prevalece. Recuos esquerdo/direito continuam herdados separadamente. Referências: [Indentation — Open XML](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.indentation?view=openxml-3.0.1) e [análise de formatação de parágrafos do python-docx](https://github.com/python-openxml/python-docx/blob/master/docs/dev/analysis/features/text/paragraph-format.rst).

O teste falhou antes da correção (esperado zero, obtido −431) e passou depois. A fixture cobre estilos derivados, corpo, tabela, substituição nos dois sentidos, importação síncrona/assíncrona e exportação de documento editado. O teste Chrome compara a posição real do texto com a margem da célula e repete a conferência após exportar/reabrir. No teste manual do TR no navegador, o texto passou a começar dentro das células.

![Texto antes, invadindo a célula anterior](screenshots/ux-2026-12-02/tabela-recuo-herdado-antes.png)

![Texto após corrigir a herança do recuo](screenshots/ux-2026-12-02/tabela-recuo-herdado-depois.png)

### UX-97 — diferença de paginação — permanece aberta

Foi encontrado no próprio repositório o arquivo `resources/PGCTIC1_-_TR_-_SISTEMA_GESTAO_PUBLICA__Recuperação_Automática_.pdf`. Os metadados identificam Microsoft Word LTSC como produtor e **140 páginas**. Esta referência permite comparar o resultado nativo sem depender da sessão desktop, cujo acesso havia expirado. As páginas 51 a 53 foram renderizadas com Poppler e inspecionadas.

No PDF do Word, a página 52 inclui as linhas R4–R15 da tabela de riscos e a seção APROVAÇÃO; o Anexo III começa na página 53. Após corrigir o recuo, o editor continua com **141 páginas**: a página 52 contém a tabela de riscos, a página 53 agora contém APROVAÇÃO e a data, e o Anexo III começa na página 54. Portanto, a descrição de página 53 vazia da rodada 35 já não representa o resultado atual. Nenhum parágrafo foi removido para forçar a contagem, e a expectativa de 140 páginas permanece no teste.

![Página 52 do PDF de referência do Word](screenshots/ux-2026-12-02/tabela-pagina52-word-referencia.png)

![Página 53 do editor, ainda divergente](screenshots/ux-2026-12-02/tr-pagina53-aprovacao-pendente.png)

### Validação e limites desta rodada

**1037 testes passaram; 1 continua falhando (UX-97).** Suíte principal: 887 aprovados em VM e uma falha de paginação; Chrome: 109 aprovados; suítes adicionais: 41 aprovados. Análise estática sem problemas, 129 classes de ícones/assets verificadas e `diff --check` sem erros. Não há suíte totalmente verde nem certificação de paridade com o Word.

Logs: `/tmp/dart_quill_round36_indent_before.log`, `/tmp/dart_quill_round36_indent_after.log`, `/tmp/dart_quill_round36_indent_browser.log`, `/tmp/dart_quill_round36_units_complete.log`, `/tmp/dart_quill_round36_browser_complete.log`, `/tmp/dart_quill_round36_additional_units.log` e `/tmp/dart_quill_round36_analyze_complete.log`. O PDF diagnóstico após a correção está em `/tmp/dart_quill_round36_editor.pdf`; as imagens preservadas acima registram antes/depois e referência. A investigação da divergência anterior ao anexo continua necessária.

## Rodada 37 — imagem inline, espaço de linha e página extra

### UX-99 — espaçamento múltiplo inflava a altura reservada à imagem — corrigido no cenário reproduzido

A comparação das páginas 46 e 47 com o PDF Word LTSC isolou outra causa da paginação: o gráfico da matriz de riscos, com altura física de **2717 twips / 135,85 pt**, recebia também o multiplicador de entrelinha 1,15 do parágrafo. A linha passava a reservar **3125 twips / 156,25 pt**. Por isso a imagem era enviada à página 47 e deslocava as tabelas seguintes.

O compositor agora aplica a entrelinha à medida tipográfica e depois garante espaço para a extensão física da imagem. A regra de altura exata continua respeitada; a regra mínima e a grade continuam consideradas. Não houve redução da imagem nem alteração do conteúdo DOCX. Os dois testes novos falharam antes da correção e passaram depois: altura inline com espaçamento simples/múltiplo/mínimo/exato e permanência da matriz na página 46 do corpus.

![Página 46 antes: imagem deslocada para a página seguinte](screenshots/ux-2026-12-02/imagem-matriz-pagina46-antes.png)

![Página 46 após: imagem no espaço disponível](screenshots/ux-2026-12-02/imagem-matriz-pagina46-depois.png)

![Página 46 no PDF Word LTSC](screenshots/ux-2026-12-02/imagem-matriz-pagina46-word.png)

O PDF diagnóstico foi renderizado com Poppler; páginas 46 e 47 inspecionadas. A imagem exportada mede 232,30 × 135,85 pt e começa em y=595,85 pt, contra y=595,59 pt no PDF Word, diferença vertical de **0,26 pt**. O navegador recompilado foi recarregado e o DOCX original importado pela interface: **140 páginas, 77485 palavras**, imagem presente na página 46. A captura usa a opção Página inteira (57%).

![Conferência manual no navegador](screenshots/ux-2026-12-02/imagem-matriz-pagina46-navegador.jpg)

### UX-97 — contagem recuperada; fronteiras de texto ainda divergentes

O TR voltou a **140 páginas**, com e sem os hints de paginação do DOCX. A tabela longa voltou às páginas **53 a 140**, em 88 páginas, como exige o teste existente. A expectativa original foi preservada.

O mesmo teste agora avança até outra divergência: a página 19 começa com “devidamente configurados” no editor e com “pela empresa proponente” na referência. Também foram observadas diferenças nas fronteiras anteriores aos anexos. Portanto, recuperar a contagem não encerra UX-97 nem comprova paginação integral equivalente ao Word. O teste permanece falhando; não foi ajustado ao resultado do editor.

### Validação e limites desta rodada

**1039 testes passaram; 1 continua falhando.** Suíte principal: 889 aprovados em VM e uma falha (UX-97); Chrome: 109 aprovados; suítes adicionais: 41 aprovados. Análise estática sem problemas e `diff --check` sem erros. As novas verificações cobrem o cálculo e o corpus; a interface foi conferida manualmente, além da suíte Chrome existente.

Logs: `/tmp/dq37_inline_before.log`, `/tmp/dq37_inline_after.log`, `/tmp/dq37_units.log`, `/tmp/dq37_browser.log`, `/tmp/dq37_extra.log` e `/tmp/dq37_analyze.log`. PDF diagnóstico: `/tmp/dart_quill_round37_editor.pdf`. A comparação geométrica desta rodada cobre a imagem isolada e as páginas 46–47, não todas as combinações de imagens com texto, efeitos, regras de linha e fontes. As demais pendências de paridade continuam abertas.

## Rodada 38 — numeração, precisão de largura e texto cortado no zoom

### UX-100 — recuo zerado fazia texto sobrepor o número — corrigido

Ao corrigir a herança de `firstLine`/`hanging` na rodada 36, o recuo efetivo dos parágrafos numerados com override `left="0" firstLine="0"` passou corretamente a zero. Isso expôs uma condição incompleta no compositor: ele só calculava o sufixo da numeração quando havia recuo pendente negativo. O número e o texto acabavam desenhados na mesma posição. A comparação da primeira página com o PDF Word LTSC confirmou a sobreposição.

A numeração explicitamente resolvida agora calcula o sufixo também com recuo de primeira linha zero ou positivo. Tabulação, espaço e ausência de separador têm seus comportamentos próprios; as linhas de continuação mantêm o recuo do parágrafo. Listas criadas pelo editor sem numeração OOXML explícita conservam seu tratamento existente. O teste cobre sufixos, marcador na margem, primeira linha positiva e continuações. Referência: [LevelSuffix — conteúdo entre número e texto](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.levelsuffix?view=openxml-3.0.1).

Na interface, o item 1.1 agora desenha o número em x=0 e começa o texto em **47,2 px / 708 twips** relativos ao bloco. A separação se mantém após exportar e reabrir DOCX.

### UX-101 — arredondamento por palavra acrescentava linhas às tabelas — corrigido no caso reproduzido

A primeira célula descritiva do TR tem largura útil de 2015 twips. O Word coloca “Migração / Implantação” na primeira linha. O editor quebrava depois da barra e usava quatro linhas em vez de três. Arredondar cada palavra e espaço separadamente somava erro suficiente para reprovar a frase no limite da contração de espaços do texto justificado.

A tokenização agora arredonda o avanço acumulado de cada run, preservando as frações entre palavras/espaços, e reinicia esse acumulador em tabulações. Não houve alteração de fonte, tamanho, texto, largura da célula nem relaxamento artificial do limite de justificação. O teste reproduziu quatro linhas antes e três depois. O Chrome também verifica o texto da primeira linha e sua extensão visual, desconsiderando apenas o espaço separador final preservado para mapear a seleção.

![Antes: números sobrepostos e célula com quebra adicional](screenshots/ux-2026-12-02/tr-numeracao-sobreposta-antes.png)

![Após: numeração separada e tabela com três linhas](screenshots/ux-2026-12-02/tr-numeracao-quebras-corrigidas.png)

![Primeira página de referência do Word](screenshots/ux-2026-12-02/tr-pagina1-word-referencia.png)

### UX-102 — texto da tabela atravessava a borda em zoom reduzido — corrigido no cenário reproduzido

A conferência manual em Página inteira (57%) revelou texto cortado nas linhas da tabela. O contêiner da linha herdava a fonte de **13 px** da interface, enquanto sua altura já era **8,74 px** e seus caracteres usavam fonte escalada. Essa caixa tipográfica invisível do CSS deslocava os caracteres para baixo.

O contêiner da linha agora recebe a família e o tamanho escalado do texto. Peso e itálico do contêiner permanecem neutros para não transferir a formatação do primeiro run aos seguintes. O teste Chrome falhou antes, pois o texto ultrapassava a linha a 57%, e passou depois para 30%, 57%, 75%, 100%, 150% e 200%, sem alteração do documento. A tolerância geométrica considera o arredondamento dos limites de fonte em pixels do Chromium.

Na conferência do TR, a fonte do contêiner passou a **7,6 px**. A borda inferior da linha ficou em y=514,359375 px e a do texto em y=513,625 px, dentro da linha.

![Antes da correção de zoom](screenshots/ux-2026-12-02/numeracao-tabela-reaberto.jpg)

![Após: texto contido nas linhas a 57%](screenshots/ux-2026-12-02/tabela-zoom57-corrigido.jpg)

### UX-97 — regressão automatizada resolvida; comparação integral ainda pendente

O teste existente `TR mantém 140 páginas, anexos e tabela em cache e paginação natural` passou **sem mudar suas expectativas**. Isso confirma 140 páginas com/sem hints, 88 páginas da tabela longa (53–140), os inícios de página verificados, a quebra do item 14 do anexo e a ausência de invasão do rodapé nesses cenários. A imagem da matriz continua na página 46. As expectativas desse teste não equivalem a comparar todas as 140 páginas com o Word; diferenças de aparência e outras fronteiras ainda precisam de auditoria. A regressão das rodadas 35–37 está resolvida dentro dessa cobertura, sem certificação de paridade integral.

Teste manual: recarregar o editor compilado, importar TR pela interface, conferir número/célula, exportar DOCX, reabrir e selecionar Página inteira. Resultado: **140 páginas e 77485 palavras** antes/depois. Arquivo de reabertura: `/Users/isaque/Downloads/PGCTIC1_-_TR_-_SISTEMA_GESTAO_PUBLICA__Recuperação_Automática_ (2).docx`. O PDF diagnóstico `/tmp/dart_quill_round38_editor.pdf` teve sua primeira página renderizada e comparada com a referência.

### Validação desta rodada

**1044 testes distintos passaram: 892 na suíte principal VM, 111 no Chrome e 41 nas suítes adicionais.** Após a última mudança no renderer, os 232 testes de layout/editor-view foram repetidos e passaram; são subconjunto dos 892 e não foram contados duas vezes. Análise estática sem problemas. Ícones/assets e `diff --check` verificados. A suíte exercitada voltou a ficar verde; o objetivo amplo de equivalência ao Word permanece incompleto.

Logs: `/tmp/dq38_numbering_before.log`, `/tmp/dq38_numbering_after.log`, `/tmp/dq38_rounding_before.log`, `/tmp/dq38_rounding_after.log`, `/tmp/dq38_units.log`, `/tmp/dq38_browser_final.log`, `/tmp/dq38_extra.log`, `/tmp/dq38_zoom_before.log`, `/tmp/dq38_renderer_units.log` e `/tmp/dq38_analyze_final.log`. A primeira tentativa de teste visual mediu também o espaço final invisível; a versão final mede os caracteres pintados. Uma primeira comparação de offsets normalizados foi substituída por tolerância de pixel físico devido à quantização dos limites de fonte em tamanhos pequenos; o teste continua detectando o corte original.

## Rodada 39 — imagem alinhada com o texto e espaçamento exato

### Comparação direta no Word para macOS

O acesso ao aplicativo nativo voltou a funcionar. Foi aberto um DOCX sintético separado, sem alterar os documentos existentes: cinco parágrafos Arial 10 com texto antes/depois de uma imagem de 30 × 45 pt, usando espaçamento simples, 1,15, duplo, mínimo de 20 pt e exato de 12 pt. A referência foi exportada pelo próprio Word, com a opção local **Melhor impressão**, para `/tmp/dq39_inline_word.pdf`.

### UX-103 — imagem e texto usavam baselines diferentes — corrigido no cenário reproduzido

Antes, o compositor reservava a altura da imagem, mas mantinha a baseline do texto próxima do topo. O PDF centralizava a imagem na linha, enquanto o navegador usava `vertical-align:middle`. Na primeira linha da amostra, o topo do texto no PDF era **75,12 pt**, contra **109,18 pt** no Word: diferença de aproximadamente 34 pt.

Agora a base da imagem coincide com a baseline. Linhas que também têm texto reservam espaço para descendentes e para a entrelinha adicional. O espaçamento múltiplo não multiplica a dimensão física da imagem; parágrafos compostos apenas por imagem mantêm a reserva física validada na matriz de riscos do TR. A projeção DOM alinha os segmentos à baseline do grafo sem introduzir posições lógicas adicionais.

Na primeira linha, o topo do texto passou a **109,07 pt**, e a imagem ocupa exatamente **72–117 pt**, como no Word. Nas outras linhas da amostra ainda há diferenças acumuladas inferiores a 1 pt, registradas como pendência de precisão tipográfica; esta correção não certifica equivalência total de métricas.

### UX-104 — imagem alta invadia outras linhas com espaçamento exato — corrigido no cenário reproduzido

O Word recorta a parte da imagem que excede a altura exata da linha. O editor antes desenhava a imagem completa, centralizada, invadindo o espaço anterior. O navegador e o PDF passam a recortar a imagem nos limites verticais da linha, mantendo sua dimensão original e sem deformá-la. No cenário de 12 pt, só a faixa inferior da imagem fica visível, como na referência.

![Referência exportada pelo Word](screenshots/ux-2026-12-02/imagens-inline-word.png)

![PDF do editor após correção](screenshots/ux-2026-12-02/imagens-inline-pdf-corrigido.png)

![Editor no navegador](screenshots/ux-2026-12-02/imagens-inline-corrigidas.jpg)

### Verificação de edição e round-trip

A amostra foi aberta no navegador, exportada para DOCX e reaberta: **1 página e 38 palavras**. Digitar `teste` após a imagem aumentou a contagem para 39; Cmd+Z restaurou 38, preservando as imagens. A primeira tentativa de digitação contínua da ferramenta perdeu sua referência ao elemento após a reprojeção; a sequência por teclas individuais confirmou o fluxo real de edição e desfazer.

Os testes Chrome verificam baseline, descendentes e recorte em 57%, 100% e 150%, sem mutação do documento ao mudar o zoom. A expectativa inicial do teste usava 80% do corpo para a caixa visual da fonte; foi corrigida para usar a ascensão registrada da Arial, compatível com a geometria medida pelo Chromium. O teste PDF verifica a matriz de imagem ancorada na baseline e o operador de recorte.

### Validação e limites desta rodada

**1073 testes distintos passaram: 893 na suíte principal VM, 112 no Chrome, 41 nas suítes adicionais e 27 de infraestrutura/exportação PDF.** O teste de imagem em Chrome foi repetido após o último ajuste de projeção e passou. A suíte mantém a regressão de 140 páginas do TR e a imagem da matriz na página 46. Análise estática sem problemas; 129 classes de ícones/assets e `diff --check` verificados.

Logs: `/tmp/dq39_units.log`, `/tmp/dq39_browser.log`, `/tmp/dq39_extra.log`, `/tmp/dq39_focused.log`, `/tmp/dq39_pdf.log`, `/tmp/dq39_browser_focused_final.log` e `/tmp/dq39_analyze_final.log`. O script diagnóstico `/tmp/dq39_fixture.dart` regrava seu PDF em `/tmp/dq39_inline_editor_before.pdf`; apesar do nome histórico, a última versão desse arquivo contém a correção. As capturas versionáveis acima representam o resultado final.

Pendências: diferenças tipográficas inferiores a 1 pt na amostra; interpolação de imagens pequenas no PDF (a imagem ampliada de dois pixels aparece suavizada no Word); cobertura de imagens pequenas combinadas com sobrescrito/subscrito, fontes mistas, alinhamento vertical de parágrafo e outras modalidades de compatibilidade. O objetivo amplo de paridade com o Word continua em andamento.

## Rodada 40 — suavização de imagens, sobrescrito/subscrito e atalhos

### UX-105 — PDF ampliava imagens sem suavização — corrigido

A inspeção do PDF exportado pelo Word confirmou `/Interpolate true` no XObject da imagem; o editor omitia essa propriedade. O writer agora solicita interpolação tanto para a imagem quanto para sua máscara alfa. A mudança não reamostra nem altera os bytes originais.

Verificação com Poppler, na mesma resolução e faixa horizontal da imagem sintética ampliada: a referência do Word apresentou **19 tons distintos**, o PDF anterior **2**, e o PDF corrigido **19**. O teste automatizado verifica a propriedade nos XObjects de cor e transparência. O cenário de imagem JPEG repetida continua compartilhando o mesmo recurso.

![Imagem ampliada com suavização no PDF](screenshots/ux-2026-12-02/imagens-inline-pdf-suavizado.png)

### UX-106 — sobrescrito/subscrito gravados no modelo não apareciam — renderização corrigida; precisão ainda parcial

O esquema, a ribbon e o codec já preservavam a marca `script`, mas `LayoutComposer`, DOM e PDF não a aplicavam. Foi criado um documento sintético com `x² H₂O` em Arial de 10, 20 e 30 pt, aberto no Word e exportado por **Imprimir → PDF → Salvar**. Referência local: `/Users/isaque/Downloads/dq40_script_word.pdf`.

O grafo agora distingue o tamanho original da fonte, o tamanho reduzido do glifo e seu deslocamento de baseline. Larguras são medidas com a fonte reduzida; o espaçamento das linhas mantém as métricas do tamanho original. Os dois renderizadores aplicam o deslocamento, incluindo sublinhado/tachado no PDF. A marca e o tamanho original permanecem no documento e sobrevivem à exportação/reimportação DOCX.

Na referência, glifos de script em fonte original 10/20/30 pt aparecem com **6,48/12,96/19,44 pt**; o editor usa **6,5/13/19,5 pt**. O perfil implementado usa redução a 65%, elevação de 35% para sobrescrito e descida de 10% para subscrito. **Esses deslocamentos ainda são aproximações**, não uma implementação completa dos parâmetros e regras tipográficas do Word para todas as fontes. Na amostra, os topos dos glifos de script no PDF ficaram a menos de 1 pt da referência, mas outras fontes, compatibilidades e tamanhos precisam de comparação. O item permanece parcialmente aberto nesse aspecto.

![Sobrescrito e subscrito no Word](screenshots/ux-2026-12-02/sobrescrito-word.png)

![Sobrescrito e subscrito no PDF do editor](screenshots/ux-2026-12-02/sobrescrito-pdf.png)

![Sobrescrito e subscrito no navegador](screenshots/ux-2026-12-02/sobrescrito-editor.jpg)

### UX-107 — faltavam atalhos para sobrescrito/subscrito — corrigido nos atalhos exercitados

Adicionados Ctrl/Cmd+Shift+Mais para sobrescrito, Ctrl/Cmd+Shift+Menos para subscrito e o alias Ctrl/Cmd+=. São aceitas as representações `+`/`=` e `-`/`_` que o navegador entrega conforme o teclado. A referência dos atalhos principais é a [documentação oficial do Word](https://support.microsoft.com/en-us/word/format-text-as-superscript-or-subscript-in-word).

Repetir o mesmo comando remove sua formatação; passar de subscrito a sobrescrito substitui o atributo. A extensão age na seleção e também nas marcas da digitação seguinte. Testes VM exercitam Ctrl e Cmd e a troca de atributo. Chrome verifica os botões, o deslocamento real dos caracteres, desfazer e os eventos de teclado consumidos, evitando o zoom do navegador quando o editor está focado.

### Nova pendência detectada — tamanho definido apenas no estilo direto do parágrafo

Um documento sintético com `style.sizePt=20` no parágrafo, mas sem marcas de tamanho nos runs, voltou do DOCX com 12 pt. O teste de round-trip de script usa tamanho explícito de run, como o documento comparado com Word e a alteração usual pela ribbon; isso **não resolve** a perda do tamanho definido apenas no parágrafo. Deve ser investigada separadamente na cascata/exportação de propriedades. Também permanece pendente a comparação de imagens pequenas com scripts e fontes mistas.

### Validação desta rodada

A suíte principal passou com **894 testes**, incluindo a regressão do TR em 140 páginas. Após adicionar os atalhos, os **19 testes de extensões** passaram novamente (18 já pertenciam à suíte e um é novo). Mais **113 testes Chrome**, **41 adicionais de fontes/DOCX** e **27 de infraestrutura/serviços PDF** passaram: **1076 testes distintos**. Os quatro testes de imagem do renderer já pertencem à suíte principal e não foram contados duas vezes.

Análise estática sem problemas; assets de ícones e `diff --check` verificados. Logs: `/tmp/dq40_units.log`, `/tmp/dq40_keys.log`, `/tmp/dq40_browser_final.log`, `/tmp/dq40_extra.log`, `/tmp/dq40_pdf.log`, `/tmp/dq40_analyze_final.log`. O teste visual inicial detectou que usar `inline-block` para deslocar o script criava uma caixa com altura indevida; o renderer final usa deslocamento relativo de spans inline e o teste passou.

A amostra foi aberta e inspecionada no navegador com 1 página e 15 palavras. Os PDFs de referência e do editor foram renderizados e inspecionados. O objetivo de paridade completa com o Word permanece ativo.

## Rodada 41 — 03/12/2026 — tipografia do parágrafo ao salvar DOCX

### UX-108 — tamanho, família e negrito definidos no parágrafo eram perdidos — corrigido no cenário reproduzido

A pendência da rodada 40 foi reproduzida em um teste antes da correção: um parágrafo com `style.family=Courier New`, `style.sizePt=20` e `style.bold=true`, contendo texto sem marcas explícitas, voltava como Arial. O compositor considera esses valores como padrão dos runs, mas o exportador usava somente as marcas de cada trecho. O mesmo caminho atendia células de tabela e parágrafos vazios.

O exportador agora calcula as diferenças entre a apresentação do parágrafo e a cascata dos estilos do próprio arquivo que está sendo salvo. Essas diferenças são usadas como padrão dos runs; marcas explícitas continuam tendo prioridade. A marca de fim de parágrafo recebe os valores correspondentes, preservando também a fonte e a altura dos parágrafos vazios. Valores já herdados não são gravados como overrides desnecessários. O helper consulta os estilos do pacote de exportação, sem depender de um cache de importação anterior.

### Testes de regressão

O teste que falhou antes passou após a correção. Ele cobre texto sem marcas, uma exceção em Arial 10 pt, parágrafo vazio e célula de tabela, pelos caminhos de documento novo, edição a partir de snapshot e exportação assíncrona a partir do DOCX. O documento de entrada permanece intacto. Um segundo teste verifica que Arial 12 normal, quando já herdado, não cria `w:rFonts`, `w:sz` ou `w:b` diretos no XML do corpo.

### Verificação no Word e no navegador

Criada amostra com Courier New, Times New Roman e Arial, cada uma em 20 pt e negrito, acompanhada de um trecho explicitamente em Arial 10 pt. O arquivo `/tmp/dq41_paragraph_fonts.docx` foi aberto no Word; a ribbon confirmou **Courier New / 20 / Negrito ligado** no primeiro parágrafo, e a captura mostra as três famílias e as exceções.

No editor, a amostra foi aberta, exportada e reaberta pelo seletor de arquivos. O resultado continuou com **1 página e 27 palavras**. A leitura da geometria/CSS após reabrir confirmou Courier New, Times New Roman e Arial em **26,67 px (20 pt)**, exceções em **13,33 px (10 pt)** e peso **700**. Arquivo baixado: `/Users/isaque/Downloads/dq41_paragraph_fonts.docx`.

![Word mostrando as fontes exportadas](screenshots/ux-2026-12-02/fontes-paragrafo-word.png)

![Editor após exportar e reabrir](screenshots/ux-2026-12-02/fontes-paragrafo-reaberto.jpg)

### Validação e limites

**1051 testes distintos passaram nesta rodada: 897 na suíte principal VM, 113 no Chrome e 41 adicionais de fontes/DOCX.** A regressão de 140 páginas do TR continua verde. Análise estática sem problemas; ícones/assets e `diff --check` verificados. A quantidade corresponde às suítes executadas nesta rodada; a infraestrutura PDF não foi alterada nem repetida integralmente.

Logs: `/tmp/dq41_before.log`, `/tmp/dq41_focused.log`, `/tmp/dq41_units.log`, `/tmp/dq41_browser.log`, `/tmp/dq41_extra.log` e `/tmp/dq41_analyze_final.log`. O arquivo do codec manteve CRLF e seus dados preservados; não foi formatado integralmente.

Esta correção cobre os padrões tipográficos que o compositor já consome do parágrafo: família, tamanho e negrito. Permanecem em investigação os conflitos de formatação direta desligada versus estilo herdado, a precisão dos scripts descrita na rodada 40 e as demais lacunas de compatibilidade. Não representa certificação de paridade completa com o Word.

## Rodada 42 — realce de texto (03/12/2026)

### UX-109 — cor escolhida não aparecia na tela nem no PDF: corrigido

Reproduzido pela interface: selecionar `pt`, abrir Cor do Realce do Texto e escolher amarelo alterava o modelo, mas o trecho continuava transparente. O compositor não propagava a marca `background` e os renderizadores não a desenhavam. Agora a cor acompanha cada trecho, incluindo tabulações, com a geometria da fonte; não altera o texto nem a quebra de linha.

Reabri o DOCX preservado antes da atualização. O amarelo de `pt` e o ciano do terceiro parágrafo apareceram no editor e no PDF exportado. Abri o mesmo DOCX no Microsoft Word instalado e confirmei os dois realces. Pela interface, **Sem cor** removeu o amarelo e **Desfazer** o restaurou. As 27 palavras foram preservadas.

### UX-110 — realce importado removido podia reaparecer: corrigido

O `w:highlight` preservado nos metadados podia sobrescrever a marca editável removida/trocada. A exportação agora cancela explicitamente o realce antigo quando a cor editável muda. Regressão cobre amarelo importado, remoção e troca por verde, tanto na exportação editada síncrona quanto na assíncrona, seguidas de reabertura.

### Evidências e validação

![Realce no editor](screenshots/ux-2026-12-02/realce-editor.png)

![Mesmo DOCX no Word](screenshots/ux-2026-12-02/realce-word.png)

![Realce no PDF exportado](screenshots/ux-2026-12-02/realce-pdf.png)

**1013 testes passaram: 899 VM e 114 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq42_units.log`, `/tmp/dq42_browser.log`, `/tmp/dq42_analyze.log`. A regressão de renderização falhou antes da correção (`/tmp/dq42_before.log`) e passou depois. A suíte de 140 páginas do TR permanece verde.

Limites: esta rodada confirma cor visível, remoção/desfazer e persistência. Ainda faltam a reprodução completa do botão dividido com a última cor escolhida do Word e testes exaustivos de realce combinado com sombreamento herdado. Não representa paridade completa.

## Rodada 43 — menu Aa e botões divididos de cor (03/12/2026)

### UX-111 — faltavam as cinco opções de maiúsculas/minúsculas: corrigido

A captura enviada pelo usuário mostra o menu completo do Word. O editor tinha apenas um botão que trocava a seleção inteira entre caixa alta e baixa. Foi substituído por um dropdown com as cinco opções e os rótulos da referência: primeira letra da frase, minúsculas, MAIÚSCULAS, cada palavra e alternar caixa.

A transformação agora percorre os trechos preservando suas marcas, objetos, parágrafos e células; mantém a seleção e constitui uma operação de desfazer. Com o cursor dentro de uma palavra, atua sobre essa palavra. Regressões cobrem acentos em português, frase atravessando trechos com formatações distintas, múltiplos parágrafos, tabela e expansão `straße → STRASSE` (incluindo consistência entre Dart VM e navegador).

Teste manual: selecionei `pt`, abri o dropdown e apliquei MAIÚSCULAS. O resultado `PT` conservou fonte Courier New, negrito e realce. Desfazer restaurou o conteúdo original. O Chrome automatizado executou todas as cinco opções e verificou a preservação de marcas e parágrafos.

### UX-112 — botões de cor sem indicador/última cor: corrigido

Realce e cor da fonte agora possuem botão dividido: o ícone aplica a última cor usada e a seta abre a paleta. Ribbon e barra contextual compartilham essa preferência por editor. A faixa sob o ícone mostra a cor escolhida, substituindo a faixa fixa da fonte de ícones. Ajustado também o alinhamento da seta do menu Aa para ficar ao lado do ícone.

Teste manual: escolhi verde para `PT` pela paleta e reapliquei a mesma cor em `New` clicando no ícone. Remoção, desfazer e os dois caminhos de aplicação foram verificados. O teste Chrome confirma a cor computada dos trechos, sem depender só da presença de uma marca no modelo.

![Menu de maiúsculas e minúsculas](screenshots/ux-2026-12-02/menu-maiusculas-minusculas.png)

![Indicador verde e botão dividido](screenshots/ux-2026-12-02/realce-botao-dividido.png)

### Validação, publicação e pendências

**660 testes passaram nesta rodada: 545 VM de UI/view/extensões e 115 Chrome.** Após o ajuste final de alinhamento/indicador, os dois testes dos controles foram repetidos e passaram. Análise estática sem problemas. Logs: `/tmp/dq43_units.log`, `/tmp/dq43_browser.log`, `/tmp/dq43_final_controls.log`, `/tmp/dq43_analyze.log`.

A pedido do usuário, as alterações acumuladas até a rodada 42 foram commitadas e enviadas ao `origin/main` no commit `b6db665`. Esta rodada segue em um commit separado com o menu Aa, botões de cor, testes e evidências.

Ainda pendentes: ciclo por Shift+F3, diferenças linguísticas de capitalização em idiomas além dos casos testados, modo de pincel de realce do Word quando não há seleção, navegação completa por teclado na paleta e as lacunas das rodadas anteriores. O dropdown e os botões corrigidos não significam que todos os recursos da Página Inicial estejam completos.

## Rodada 44 — Shift+F3, cursor e paleta acessível (03/12/2026)

### UX-113 — Shift+F3 não alterava a seleção: corrigido

Comparei em um documento novo no Word instalado, sem modificar os documentos do usuário. Resultados observados:

| Entrada em minúsculas | Primeira pressão de Shift+F3 |
| --- | --- |
| `uma frase de teste` | `Uma Frase De Teste` |
| `uma frase, outra frase` | `Uma Frase, Outra Frase` |
| `uma frase. outra frase` | `Uma frase. Outra frase` |
| Dois parágrafos, `uma frase` e `outra frase` | `Uma frase` e `Outra frase` |

Pressões seguintes produzem MAIÚSCULAS e depois minúsculas. Uma seleção mista `uMa fRaSe` passou diretamente para `UMA FRASE` no Word. O editor agora implementa esse ciclo, preserva marcas e mantém a seleção; cada conversão pode ser desfeita. O atalho atua apenas na superfície de edição, inclusive dentro de caixa de texto, e não captura Shift+F3 nos campos da ribbon nem no modo somente leitura.

No navegador, a amostra `pt` percorreu `Pt → PT → pt` com Shift+F3. A regressão automatizada cobre as quatro entradas da tabela, marcas de negrito, desfazer e edição isolada dentro da caixa.

### UX-114 — conversão no caret selecionava a palavra: corrigido

O teste nativo confirmou que o Word transforma a palavra em torno do cursor, mantendo a seleção vazia. O editor selecionava a palavra inteira. Agora preserva o cursor e ajusta seu deslocamento quando a conversão expande caracteres, como `ß → SS`. Testes verificam posição normal e posição após expansão; a palavra de uma caixa é transformada sem alterar o corpo.

### UX-115 — paleta incompleta e sem navegação: corrigido

A paleta nativa mostrou 15 cores, incluindo preto, e os nomes localizados. O editor não oferecia preto e anunciava apenas códigos hexadecimais. Foram acrescentados preto e os nomes em português, estado de cor escolhida, “Sem cor” separado da grade e foco visível.

A seta do botão abre a paleta por ArrowDown/ArrowUp. Setas percorrem as amostras; Home/End chegam aos extremos; Enter/Espaço aplicam; Escape fecha sem alterar a formatação e devolve foco ao botão. Tab sai da paleta. Na interface real, abri por teclado, movi de amarelo para verde, apliquei com Enter e confirmei a cor computada; Escape devolveu o foco ao botão.

![Paleta com nomes, preto e foco visível](screenshots/ux-2026-12-02/paleta-foco-teclado.png)

### Validação e limites

**663 testes passaram: 545 VM e 118 Chrome.** Análise estática sem problemas e `diff --check` limpo. Logs: `/tmp/dq44_units.log`, `/tmp/dq44_browser.log`, `/tmp/dq44_analyze.log`; os testes direcionados também passaram (`/tmp/dq44_browser_focused.log`).

A seleção de cores e o cancelamento foram comparados no Word nativo. As teclas de navegação dentro da paleta nativa não produziram mudança de foco observável nesta configuração do macOS; portanto, a navegação implementada e testada no editor é uma melhoria de acessibilidade, sem alegação de equivalência exata ao foco nativo. A opção nativa “Somente Alto Contraste”, o modo pincel de realce e a galeria completa de cores de tema permanecem pendentes. Regras linguísticas de capitalização mais complexas e seleção retangular de células também precisam de comparação adicional.

## Rodada 45 — negrito herdado e seleção mista (03/12/2026)

### UX-116 — desligar negrito herdado não mudava o título: corrigido

A ausência de uma marca de negrito significava herdar o estilo do parágrafo; remover a marca não conseguia desligar o negrito de um título. O editor agora preserva uma negação explícita da propriedade, usada pelo compositor, pelo botão da faixa e pela exportação DOCX. Os valores desligados de negrito, itálico, sublinhado e tachado sobrevivem à importação e aos caminhos de salvamento novo, editado e assíncrono. Outros metadados do trecho, como a fonte East Asia, são preservados.

A seleção de fontes considera as variantes necessárias para trechos com negrito desligado. O HTML copiado inclui a negação de negrito/itálico; a colagem externa de CSS arbitrário continua fora da cobertura desta rodada.

### UX-117 — seleção mista usava qualquer trecho em negrito: corrigido

No Word nativo, foram comparados `alfa beta` com apenas o primeiro trecho em negrito e com apenas o segundo. O botão fica desativado na seleção mista, e o comando usa o primeiro trecho: primeiro trecho em negrito desliga todos; primeiro trecho normal liga todos. Esse comportamento foi implementado e testado no navegador, junto com a desativação do negrito herdado e sua reabertura em DOCX.

**Pendência observada (tratada na rodada 47 nos cenários comparados):** “Limpar Toda a Formatação” precisava reproduzir a distinção do Word entre seleção de parágrafo inteiro (retorna ao estilo Normal) e seleção parcial (mantém o estilo do parágrafo). Não foi considerada corrigida nesta rodada.

## Rodada 46 — guia da coluna e faixa contextual de tabela (03/12/2026)

### UX-118 — faltava guia tracejada ao pressionar a divisa na régua: corrigido

A guia existente só aparecia no movimento e ficava recortada à faixa de 22 px da régua. Agora aparece no `pointerdown`, acompanha o limite da coluna em coordenadas visuais e se estende até o fim da área visível do documento, sem cobrir a barra de status. A geometria considera o zoom e o deslocamento horizontal da página.

Soltar aplica uma única alteração. Escape e `pointercancel` removem a prévia sem alterar o documento; um clique sem arrasto também não cria alteração. O gesto verifica se a projeção e o documento continuam sendo os mesmos antes de gravar.

No navegador local, foi pressionado o primeiro controle da tabela de quatro colunas enviada pelo usuário, capturada a guia ainda com o botão pressionado, arrastada a divisa e desfeita a alteração. A guia desapareceu após soltar. Testes Chrome verificam início, acompanhamento, extensão, cancelamento, clique sem movimento e aplicação em 100% e 150%, com deslocamento horizontal.

![Guia tracejada desde a régua até o fim do documento visível](screenshots/ux-2026-12-02/guia-coluna-regua.png)

### UX-119 — entrar na tabela não ativava Design da Tabela: corrigido

A faixa agora ativa **Design da Tabela** na transição de fora para dentro da tabela. Uma aba escolhida manualmente continua ativa enquanto a seleção permanece nesse contexto. Sair oculta as abas de tabela; entrar novamente ativa Design da Tabela. O comportamento foi verificado com cliques reais e coberto por teste de regressão.

### Validação conjunta das rodadas 45–46

**1.065 testes passaram: 942 VM e 123 Chrome.** Incluem layout, interface, comandos, clipboard, fontes, assinatura, quebra de texto e caminhos de importação/exportação DOCX. `dart analyze lib test example/office_editor` não apontou problemas. A verificação de ícones validou 129 classes; `git diff --check` limpo. Logs: `/tmp/dq46_units.log`, `/tmp/dq46_browser.log`, `/tmp/dq46_extra.log`, `/tmp/dq46_analyze.log`.

O documento aberto foi exportado antes da recarga e restaurado de `/Users/isaque/Downloads/dq41_paragraph_fonts (1) (1).docx`. Esta rodada não representa paridade completa com o Word: permanecem as pendências de recursos e fidelidade descritas acima, incluindo a galeria completa de estilos de tabela.

## Rodada 47 — Limpar Toda a Formatação (03/12/2026)

### UX-120 — limpar removia marcas, mas não restaurava o estilo correto: corrigido nos cenários comparados

A comparação foi feita no Word nativo com `alfa beta`, estilo Título 1, seleção parcial, seleção do texto inteiro sem a marca de parágrafo e cursor dentro/final da palavra. O Word mantém o estilo do parágrafo na seleção parcial; ao limpar o parágrafo inteiro ou com apenas o cursor, retorna a Normal. No cursor, limpa a palavra corrente e mantém diferenças de formatação direta nas palavras vizinhas.

O editor agora segue esses casos. Na seleção parcial, restaura fonte, tamanho, negrito, itálico, sublinhado e cor herdados do estilo, em vez de simplesmente apagar as marcas achatadas da importação. Na limpeza integral, remove formatação direta de parágrafo, retorna ao estilo Normal do próprio documento e conserva a quebra de seção. O texto e os objetos inline não são substituídos. Links continuam presentes. Desfazer restaura a operação inteira.

Foram testadas limpeza no corpo e no cabeçalho, preservação da seleção, restauração de estilo com cor, formatação direta vizinha ao cursor e salvamento síncrono/assíncrono sobre um DOCX importado. A comparação manual no navegador confirmou que limpar apenas `beta` mantém o título e limpar `alfa beta` inteiro retorna a Normal.

### UX-121 — limpar apagava realce que o Word conserva: corrigido

No Word nativo, aplicar realce amarelo e clicar em Limpar Formatação mantém o realce. A implementação anterior removia indiscriminadamente todas as marcas. Agora preserva `background` e a propriedade Word de realce, inclusive ao salvar e reabrir DOCX.

![Word mantém realce após limpar](screenshots/ux-2026-12-02/limpar-formatacao-word-realce.png)

![Editor mantém realce e retorna ao estilo Normal](screenshots/ux-2026-12-02/limpar-formatacao-editor-realce.png)

### Validação e pendências

**795 testes passaram: 670 VM e 125 Chrome.** A suíte de estilos foi repetida após fortalecer o teste de edição sobre DOCX importado; todos passaram. Análise estática sem problemas e `diff --check` limpo. Logs: `/tmp/dq47_units.log`, `/tmp/dq47_browser_final.log`, `/tmp/dq47_styles_final.log`, `/tmp/dq47_analyze_final.log`.

Ainda requerem comparação adicional: seleções que começam/terminam parcialmente em vários parágrafos, listas multinível, estilos de caractere complexos e efeitos herdados que o catálogo ainda não representa. A distinção entre propriedade herdada e formatação direta de valor idêntico continua limitada pelo achatamento feito na importação. A galeria de estilos comprimida em janelas estreitas também continua pendente. Os testes manuais desta rodada usaram uma aba separada; o documento do usuário na aba original foi preservado.


## Rodada 48 — Ribbon clássica responsiva (03/12/2026)

### Referência examinada

As capturas do Word Online fornecidas pelo usuário mostram a sequência: reduzir rótulos da área de transferência, reorganizar Fonte em três linhas, recolher Parágrafo e Fonte em botões e manter um cartão de estilo inteiro. Abaixo da largura mínima dos grupos, setas laterais percorrem a faixa, sem barra de rolagem visível. Abas excedentes ficam em um menu.

O exemplo salvo em `resources/word.example` foi consultado. O arquivo `appchrome.min.js` contém os controles `LeftPaddle`, `RightPaddle` e contêineres dos grupos. A implementação do editor foi feita no código próprio; nenhum script do Word foi incorporado. A tentativa de acessar o link do documento pelo navegador integrado chegou à tela de entrada da Microsoft, portanto a comparação desta rodada se baseia nas capturas e no exemplo salvo, não em uma sessão autenticada do Word Online.

### UX-122 — galeria ilegível e comandos cortados em janela estreita: corrigido

A faixa mede a largura do contêiner do editor. A galeria preserva cartões inteiros de 92 px, com espaço reservado para as setas; o avanço da galeria também usa passos inteiros. Área de Transferência perde os rótulos menores quando necessário; Fonte passa a três linhas e os grupos Parágrafo/Fonte se recolhem progressivamente. Edição organiza os três comandos verticalmente.

Os grupos recolhidos abrem os controles existentes em um painel do overlay, preservando eventos, estado e seleção. Fechar o painel ou ampliar a janela devolve os controles ao grupo original. Campos editáveis aceitam foco; botões continuam preservando a seleção do documento. Os botões e painéis usam os ícones já existentes no editor.

### UX-123 — comandos e guias inacessíveis abaixo da largura mínima: corrigido

Setas à esquerda/direita percorrem os grupos quando a faixa compactada ainda excede a janela. A barra de rolagem da faixa fica oculta. Essa navegação também atende as demais abas, inclusive contextuais. O menu “Mais guias” permite acessar as abas excedentes e mantém visível a guia ativa.

### Testes de experiência e evidências

Teste manual em aba separada com larguras de 1.400, 1.000, 800, 600 e 420 px: compactação, expansão, abertura do painel Fonte, rolagem lateral e acesso aos comandos à direita. No texto `Teste de faixa responsiva`, apliquei negrito, tamanho 18 pt e realce verde pelo painel Fonte. A inspeção do DOM confirmou o mesmo texto em negrito, 24 px (18 pt) e fundo `#00ff00`. A aba original do usuário não foi recarregada. A largura temporária do navegador foi restaurada e a aba de teste fechada.

![Faixa expandida](screenshots/ux-2026-12-02/ribbon-responsiva-1400.png)

![Fonte em três linhas e Parágrafo recolhido](screenshots/ux-2026-12-02/ribbon-responsiva-800.png)

![Painel Fonte em janela estreita](screenshots/ux-2026-12-02/ribbon-responsiva-fonte.png)

![Rolagem por setas em 420 px](screenshots/ux-2026-12-02/ribbon-responsiva-420.png)

### Validação e pendências

**797 testes passaram: 670 VM e 127 Chrome.** As novas regressões verificam cartões inteiros de 1.500 até 420 px e de volta, grupos recolhidos, setas de rolagem, menu de guias, preservação da seleção, negrito, tamanho digitado, paleta aninhada e restauração dos controles após ampliar a janela. `dart analyze lib test example/office_editor`: sem problemas. Verificação de ícones: 129 classes válidas. Logs: `/tmp/dq48_units.log`, `/tmp/dq48_browser.log`, `/tmp/dq48_analyze.log`.

Esta rodada corrige a adaptação da faixa clássica; não implementa ainda as opções “Single Line Ribbon”, “Show tabs only” e “Adjust automatically” mostradas no menu do Word Online. Grupos de outras abas têm acesso por setas, mas ainda não reproduzem todas as etapas específicas de compactação do Word. A matriz completa de recursos e fidelidade permanece pendente; esta validação não certifica paridade integral.


## Rodada 49 — Modos da faixa e abertura temporária (03/12/2026)

### Comparação direta com Word Online

A sessão autenticada foi localizada no Google Chrome pelo controle de desktop. Foi possível inspecionar `Ribbon Display Options`, ativar `Single Line Ribbon` e `Show tabs only`, abrir Home temporariamente e usar Escape. O Word mantém o documento no mesmo lugar ao abrir os comandos sobre a página. Na faixa de uma linha, fonte e parágrafo têm menus para comandos secundários. Ao terminar a comparação, as preferências do Word foram restauradas para `Classic Ribbon` e `Adjust automatically`; nenhum texto do documento de referência foi editado.

### UX-124 — faltavam layout de uma linha e opções de exibição: implementado

O botão “Opções de Exibição da Faixa” oferece Faixa clássica, Faixa de uma linha, Sempre mostrar a faixa e Mostrar somente guias. O modo de uma linha reorganiza Página Inicial, conserva os comandos de formatação, usa nomes compactos na galeria e menus para opções secundárias de fonte/parágrafo. As outras abas também usam uma linha com rolagem por setas quando necessário. O modo escolhido permanece ao trocar de aba ou reconstruir os controles, sem gravar alterações no documento.

### UX-125 — recolher a faixa sem perder comandos ou deslocar a página: implementado

Em “Somente guias”, clicar em uma guia abre os comandos temporariamente sobre a página. Clique fora ou Escape fecha a faixa; Escape retorna o foco ao editor ativo. Trocar o layout nesse modo volta a recolher os comandos. O menu permite fixar a faixa novamente. O duplo clique numa guia também alterna entre fixa e recolhida.

Teste manual no navegador: o topo do canvas permaneceu em **57 px** antes e depois da abertura temporária. Após Escape, a faixa tinha altura zero e o elemento focado era `dq-office-page-content`.

### UX-126 — foco dos painéis e popups após redimensionamento: corrigido

Painéis de grupos recolhidos e menus de comandos secundários recebem foco ao abrir. Escape fecha o painel e devolve o foco ao seu botão. Ao redimensionar o contêiner, popups transitórios são fechados para não ficarem ancorados em controles que mudaram de posição ou desapareceram. Controles do painel se acomodam à largura disponível.

No teste manual, “Mais opções de fonte” → Sobrescrito atuou sobre o texto selecionado; a projeção mostrou fonte reduzida e deslocamento vertical, e Desfazer restaurou o texto normal. Foram retestadas troca de layout, abertura do grupo Fonte em 600 px e seleção preservada. A aba de teste foi fechada e o tamanho temporário do navegador restaurado.

![Faixa em uma linha](screenshots/ux-2026-12-02/ribbon-uma-linha.png)

![Somente guias](screenshots/ux-2026-12-02/ribbon-somente-guias.png)

![Comandos temporariamente sobre a página](screenshots/ux-2026-12-02/ribbon-temporaria.png)

### Validação e limites

**799 testes passaram: 670 VM e 129 Chrome.** As novas regressões cobrem alternância entre layouts sem editar o documento, comandos secundários, desfazer, foco/Escape, fechamento por clique externo, troca de layout enquanto recolhida, geometria da página e descarte de popup após resize. A suíte Chrome foi repetida após ajustar a troca de layout recolhida; quatro regressões focadas foram repetidas após distinguir menus de superfícies de documento na camada de overlay. Análise estática sem problemas; 129 classes de ícones verificadas. Logs: `/tmp/dq49_units.log`, `/tmp/dq49_browser_final.log`, `/tmp/dq49_analyze_final.log`, `/tmp/dq49_final_focus.log`.

Ainda pendentes: reproduzir os critérios de “Adjust automatically”, persistir preferências entre sessões e refinar a ordem de compactação de cada grupo/aba para todas as larguras do Word Online. O agrupamento da faixa simplificada ainda não é idêntico em todas as larguras; essa divergência continua no backlog. As demais pendências do editor não foram encerradas por esta rodada.

## Rodada 50 — Ajuste automático e preferências persistentes (03/12/2026)

### Comparação com a sessão real e o exemplo salvo do Word Online

O exemplo em `resources/word.example` mostra uma meta de aproximadamente **67% de área para edição** e etapas de redução que incluem “somente guias”. A comparação de desktop confirmou o efeito: com `Classic Ribbon` e `Adjust automatically`, reduzir a área lógica disponível pelo zoom do Chrome recolheu a faixa; restaurar 100% a expandiu. A referência foi usada para compreender comportamento, sem copiar sua implementação.

Na primeira tentativa, o atalho de zoom com foco no documento acionou sobrescrito. As três operações foram desfeitas imediatamente; a verificação final mostrou Undo desabilitado, sobrescrito inativo e as 314 palavras originais. Os testes seguintes de zoom usaram foco na barra de endereços. O Word terminou em faixa clássica, ajuste automático e zoom do navegador de 100%.

### UX-127 — faltava “Ajustar automaticamente”: implementado

O novo modo é o padrão quando não há preferência salva. Compara a área de edição com a área do **contêiner do editor**, para também funcionar quando incorporado a uma parte da janela. Recolhe os comandos quando a faixa expandida deixa menos de aproximadamente 67% para edição e volta a expandir quando há espaço. Calcula a área hipotética expandida mesmo enquanto recolhida, evitando alternância contínua. Reage a mudanças de tamanho, sem alterar o documento, o histórico ou roubar foco durante o resize.

As escolhas “Sempre mostrar a faixa” e “Mostrar somente guias” prevalecem sobre o automatismo. A faixa de uma linha requer menos altura. Guias ocultas continuam acessíveis pelo menu de excedentes mesmo quando os comandos estão recolhidos.

### UX-128 — layout e exibição eram perdidos ao recarregar: corrigido

As escolhas de layout e exibição são persistidas em `dart_quill.office.ribbon.v1`, com versão do formato. O valor contém somente `version`, `layout` e `display`; não inclui texto, seleção ou conteúdo do documento. Preferências inválidas ou de versão desconhecida são ignoradas. O adaptador de armazenamento é opcional; falhas de leitura/escrita não impedem o funcionamento da interface.

### Testes de experiência e evidências

No editor real em aba de teste, 1.000 × 450 px recolheu a faixa e 1.000 × 900 px a expandiu. Escolhi uma linha e somente guias, recarreguei a página e confirmei ambos os modos restaurados; clicar em Página Inicial reabriu os comandos temporariamente. Ao terminar, restaurei faixa clássica e ajuste automático, removi o tamanho temporário e fechei a aba de teste.

![Word Online recolhido automaticamente](screenshots/ux-2026-12-02/word-ajuste-automatico-recolhido.png)

![Editor com ajuste automático em 450 px de altura](screenshots/ux-2026-12-02/ribbon-auto-450.png)

![Uma linha e abertura temporária após recarregar](screenshots/ux-2026-12-02/ribbon-preferencias-recarregadas.png)

### Validação e limites

**802 testes passaram: 670 VM e 132 Chrome.** As três novas regressões verificam resize repetido sem oscilação, prioridade das escolhas manuais, área adicional da faixa de uma linha, ausência de edição/histórico, restauração após remontar e rejeição de preferências inválidas. Sete testes focados passaram antes da suíte completa. Análise estática sem problemas; 129 classes de ícones verificadas. Logs: `/tmp/dq50_focus.log`, `/tmp/dq50_units.log`, `/tmp/dq50_browser.log`, `/tmp/dq50_analyze.log`. O caso de armazenamento bloqueado possui tratamento defensivo, mas não foi simulado nesta rodada.

O critério foi adaptado à área do componente, em vez de depender da janela inteira como na referência. Não é uma certificação de pontos de corte idênticos em todos os navegadores, painéis laterais e fontes. Permanecem pendentes as etapas particulares de compactação dos demais grupos/abas e o agrupamento exato de todos os comandos na faixa simplificada. As outras pendências de compatibilidade registradas neste relatório continuam abertas.

## Rodada 51 — Regras de compactação próprias de Inserir e Layout (03/12/2026)

### Comparação direta com Word Online

Na sessão autenticada do Chrome, inspecionei Inserir e Layout com a faixa clássica fixada aberta, reduzindo a largura lógica por zoom do navegador. Em 250%, Inserir recolheu o grupo `Header & Footer` num botão; abri esse botão e confirmei os comandos internos. Layout manteve Recuar/Espaçamento expostos e ofereceu rolagem lateral, em vez de aplicar o recolhimento de Parágrafo da Página Inicial. Ao terminar, restaurei zoom de 100%, `Adjust automatically` e Home, sem editar texto.

### UX-129 — regra de Parágrafo aplicada à aba errada: corrigido

A compactação procurava grupos pelo rótulo em todas as abas. Assim, o Parágrafo de Layout recebia o comportamento do Parágrafo de Página Inicial, embora seus comandos e sua apresentação sejam diferentes. As regras agora são definidas por aba. Em Layout, os quatro campos de recuo/espaçamento continuam no grupo e ficam acessíveis pela rolagem da faixa.

### UX-130 — Cabeçalho e Rodapé não recolhia em Inserir: corrigido

Quando falta largura, Inserir transforma o grupo num botão com ícone próprio e rótulo completo em duas linhas. O painel contém os mesmos controles de Cabeçalho, Rodapé e Número de Página, incluindo seus menus. Escape devolve foco ao botão; ampliar a janela fecha o painel e restaura os controles no grupo, sem duplicá-los.

### Teste de experiência

Em aba de teste de 600 px, abri o grupo, depois Cabeçalho → Editar Cabeçalho, e confirmei a sessão contextual de cabeçalho. Fechei a sessão e, em Layout com 420 px, rolei a faixa até visualizar os quatro campos. Em 1.500 px, Inserir voltou a mostrar o grupo completo. O tamanho temporário foi removido e a aba de teste fechada.

![Grupo Cabeçalho e Rodapé recolhido em 600 px](screenshots/ux-2026-12-02/inserir-grupo-cabecalho-600.png)

![Campos de Layout acessíveis em 420 px](screenshots/ux-2026-12-02/layout-campos-420.png)

### Validação e pendências

**134 testes em Chrome passaram**, incluindo as duas novas regressões de Inserir/Layout e as demais regressões de seleção, paginação, cabeçalho e edição. Quatro testes focados passaram antes da suíte completa. `dart analyze lib test example/office_editor`: sem problemas. Logs: `/tmp/dq51_focus.log`, `/tmp/dq51_browser.log`, `/tmp/dq51_analyze.log`. A suíte VM não foi repetida nesta rodada de apresentação e interação da faixa; seu último resultado é o da rodada 50.

Ainda não há paridade integral: outras abas e grupos precisam de comparação das etapas de redução, e a faixa simplificada ainda tem diferenças de organização. Permanecem também as ausências de funcionalidades registradas nas rodadas anteriores. Esta rodada corrige duas diferenças observadas, sem encerrar a auditoria geral.

## Rodada 52 — Realçar vários trechos sem reabrir a paleta (03/12/2026)

### Referência e falha reproduzida

A pendência do modo pincel de realce estava registrada nas rodadas 43/44. O botão aplicava a cor a uma seleção, mas com apenas o cursor preparava uma marca para digitação e não realçava os próximos trechos selecionados. O fluxo esperado é ativar sem seleção, marcar vários trechos e encerrar com Escape ou Parar de Realçar, conforme a [documentação oficial da Microsoft](https://support.microsoft.com/en-us/word/apply-or-remove-highlighting). Nesta rodada a referência comportamental foi essa documentação; não houve nova comparação no Word nativo.

### UX-131 — modo de realce contínuo: implementado

Sem seleção, o botão principal ou a escolha de cor inicia o modo de realce. O botão fica pressionado e o ponteiro sobre o texto muda para um marcador. Cada seleção feita com o botão principal do mouse recebe somente a cor de fundo; outras marcas permanecem. O modo continua ativo entre trechos. A paleta permite trocar a cor e usar Sem cor como apagador. Uma seleção já existente, fora desse modo, continua recebendo a cor imediatamente como antes.

Escape, outro clique no botão principal ou Parar de Realçar na paleta encerra o modo. Cada gesto tem sua própria operação de desfazer. Clique direito não pinta. O estado pertence a cada editor e é descartado ao abrir outro documento ou desmontar o editor. O comportamento atua na raiz ativa, incluindo cabeçalho e caixa de texto; dentro da caixa, o primeiro Escape cancela o realce, e o próximo volta a encerrar a edição da caixa.

### Experiência no navegador

Em uma aba isolada, ativei o realce com o cursor, arrastei sobre `aalfa` e depois `gama`, sem reabrir a paleta. Os dois trechos ficaram amarelos, enquanto `beta` e `delta` permaneceram sem fundo. Escape deixou o botão inativo. Um clique em Desfazer removeu o realce de `gama` e preservou `aalfa`. A aba de teste foi fechada e o viewport temporário restaurado.

![Dois trechos realçados por gestos sucessivos](screenshots/ux-2026-12-02/realce-continuo-dois-trechos.png)

### Validação e limites

**806 testes distintos validados: 670 VM e 136 Chrome.** A primeira execução VM encontrou uma falha na regra que proíbe imagens `data:` no CSS. O cursor foi movido para `lib/assets/office_highlight_cursor.svg`; o arquivo foi aberto e renderizado no navegador e os 79 testes do arquivo afetado passaram no reteste. Os outros 591 testes VM já haviam passado. As novas regressões cobrem dois gestos independentes, desfazer/refazer, apagador, clique direito, cancelamento pela paleta/Escape/botão, ausência de marca de digitação na ativação, cabeçalho, caixa de texto e abertura de outro documento. Análise estática sem problemas. Logs: `/tmp/dq52_focus.log`, `/tmp/dq52_browser.log`, `/tmp/dq52_units.log`, `/tmp/dq52_unit_recheck.log`, `/tmp/dq52_analyze_final.log`.

O modo contínuo foi validado para seleção textual com mouse. A seleção retangular de células, gestos de toque/caneta e todas as combinações de arrasto entre páginas ainda precisam de comparação específica. A digitação após o cancelamento continua seguindo as marcas do contexto normal do editor; o modo não introduz uma marca de digitação ao ser ativado. Permanecem as demais diferenças de recursos e fidelidade registradas neste relatório.

## Rodada 53 — Pincel de Formatação e atalhos de formato (03/12/2026)

### Referência e diagnóstico

A documentação oficial do Word descreve aplicação única, duplo clique para reutilizar o pincel e Escape para encerrar; a inclusão da marca de parágrafo determina a cópia de propriedades de parágrafo. Os atalhos atuais são Ctrl+Alt+C/V no Windows e Cmd+Option+C/V no Mac. Referências: [Pincel de Formatação](https://support.microsoft.com/en-us/word/use-the-format-painter) e [atalhos do Word](https://support.microsoft.com/en-us/accessibility/word/keyboard-shortcuts-in-word). Nesta rodada a comparação foi com essas instruções; não houve nova sessão de edição no Word nativo.

O pincel anterior guardava marcas numa variável global, atendia somente ao mouseup do canvas, não capturava fonte/tamanho herdados do estilo e removia todas as marcas do destino, inclusive links. Não oferecia aplicação contínua, estado pressionado, cursor próprio ou cancelamento por Escape.

### UX-132 — Pincel de Formatação: corrigido

O estado agora pertence a cada editor. Clique aplica uma vez; duplo clique mantém o modo ativo entre seleções. O botão indica ativação e o ponteiro usa um asset SVG de pincel. Escape ou novo clique encerra. Realce contínuo e pincel são mutuamente exclusivos. Abrir outro documento e desmontar o editor descartam o formato capturado.

O formato inclui fonte, tamanho e negrito efetivos, além das marcas visuais. Links e metadados não visuais do destino permanecem. Cada aplicação tem seu próprio passo de desfazer. A captura de um parágrafo completo permite aplicar suas propriedades, conservando a identidade e a quebra de seção do destino. Selecionar apenas o texto copia o formato dos caracteres. O mecanismo atende corpo, cabeçalho e edição da caixa de texto; Escape durante o pincel não encerra a caixa.

### UX-133 — copiar e colar somente formato: implementado

Ctrl+Alt+C/V e Cmd+Option+C/V capturam/aplicam formato na raiz editável ativa. A aplicação sem seleção abrange a palavra sob o cursor. Os atalhos não são interceptados nos campos da ribbon nem no modo de leitura. A combinação com Shift permanece disponível para os comandos de colagem existentes.

### Experiência no navegador

Na demonstração isolada, selecionei o título “Estudo Técnico Preliminar”, dei duplo clique em Pincel e arrastei sobre o início dos dois primeiros parágrafos. Ambos receberam 24 pt e negrito; o restante continuou em 12 pt. Escape desativou o pincel. Cmd+Z reverteu somente o segundo trecho, mantendo o primeiro formatado. A captura abaixo mostra os dois trechos antes de desfazer. Fechei a aba de teste e restaurei o viewport.

![Pincel aplicado em dois trechos sucessivos](screenshots/ux-2026-12-02/pincel-continuo-dois-trechos.png)

### Validação e limites

**809 testes distintos validados: 670 VM e 139 Chrome.** A execução Chrome completa passou em 138 casos e encontrou uma falha no novo teste que procurava o botão Pincel enquanto a guia contextual de cabeçalho estava aberta. O teste foi corrigido para retornar à Página Inicial e passou no reteste isolado, incluindo a aplicação efetiva dentro da caixa e o cancelamento sem sair dela. Os testes cobrem preservação de links, fonte/tamanho/negrito herdados, aplicação única/contínua, desfazer, cópia de parágrafo com preservação de seção e ID, atalhos Windows/Mac e isolamento entre editores. Análise estática sem problemas; 129 classes e assets de ícones verificados. Logs: `/tmp/dq53_focus.log`, `/tmp/dq53_browser.log`, `/tmp/dq53_box_recheck.log`, `/tmp/dq53_units.log`, `/tmp/dq53_analyze_final.log`.

A cobertura desta rodada é de formatação textual. Pincel de bordas/estilo de tabelas, formatação de formas, seleção retangular de células e gestos de toque/caneta continuam pendentes de implementação ou comparação específica. Não representa equivalência completa com o Word.

## Rodada 54 — navegação até as extremidades do documento (03/12/2026)

### UX-134 — Ctrl/Cmd+Home/End não atravessava o documento: corrigido

Na demonstração de 34 páginas, posicionei o cursor no título e pressionei Cmd+End e Ctrl+End. O cursor continuou no título e o canvas permaneceu no início. Não havia comando de navegação correspondente no modelo; cada página é uma superfície editável separada. A referência oficial documenta Ctrl+Home/End no Windows e Cmd+Home/End no Mac, com Shift para estender a seleção: [atalhos do Word](https://support.microsoft.com/en-us/accessibility/word/keyboard-shortcuts-in-word).

A view agora trata esses atalhos na raiz ativa. Sem Shift, move o caret ao começo/fim; com Shift, conserva a âncora e move a extremidade da seleção. A página de destino é projetada e o canvas mostra o caret. O salto ao fim durante a paginação progressiva conclui a cauda ainda não composta antes de posicionar a seleção, sem confundir o fim da primeira fatia com o fim do documento. A geração anterior de paginação é cancelada para não reintroduzir um grafo parcial depois do salto.

A ação não modifica conteúdo nem formatação. Dentro do cabeçalho/rodapé ou da caixa de texto, opera apenas naquela raiz. Campos de fonte e outros controles da interface conservam seus próprios atalhos. A guarda existente de composição IME permanece anterior ao tratamento da navegação.

### Experiência no navegador

Após a correção, Cmd+End levou o caret ao último parágrafo da página 34 e a barra de status mostrou “Página 34 de 34”. Cmd+Shift+Home voltou ao início com seleção; colar uma frase substituiu o documento inteiro e reduziu-o a uma página. Desfazer restaurou o documento de 34 páginas, e os saltos para fim/início continuaram funcionando. O teste foi feito em uma aba isolada, fechada ao terminar; o viewport temporário foi restaurado.

![Caret e status na última página após Cmd+End](screenshots/ux-2026-12-02/navegacao-fim-documento.png)

A suspeita de rolagem incorreta depois de substituir todo o conteúdo não foi reproduzida nos dois cenários desta rodada: a frase substituta permaneceu visível tanto partindo do início quanto depois de rolar até páginas intermediárias. Isso não certifica todos os cenários de zoom, layout e seleção.

### Validação e limites

**811 testes passaram: 670 VM e 141 Chrome**, em execução serial das suítes de navegador. As duas novas regressões verificam documento com 350 parágrafos e paginação inicialmente parcial, seleção com âncora preservada, geometria visível do destino, retorno ao início, atalhos Ctrl/Cmd, ausência de alterações no documento, respeito ao campo Fonte e isolamento da navegação nas raízes de cabeçalho/caixa. Análise estática sem problemas. Logs: `/tmp/dq54_focus.log`, `/tmp/dq54_browser.log`, `/tmp/dq54_units.log`, `/tmp/dq54_analyze.log`.

Esta correção cobre as extremidades da raiz editável, não todos os atalhos de movimento do Word. Navegação por palavra/parágrafo, PageUp/PageDown, deslocamento entre linhas/páginas e seleção por teclado em tabelas ainda precisam de auditoria sistemática. O salto explícito ao fim conclui a paginação restante de forma síncrona; o custo em documentos muito grandes precisa de medição e eventual progresso/cancelamento, sem reduzir a navegação a uma página já carregada.

## Rodada 55 — navegação e seleção por parágrafo (03/12/2026)

### Comparação no Word nativo

Criei documentos temporários no Word para Mac, sem modificar o documento que já estava aberto. Com três parágrafos, Cmd+↓ levou o cursor do primeiro ao segundo; Cmd+Shift+↓ selecionou o segundo parágrafo até o início do terceiro. No meio do segundo, Cmd+↑ voltou ao seu início, confirmado ao selecionar a primeira letra com Shift+→. Em outro documento temporário com tabela 2×2, dois Cmd+↓ partindo do parágrafo anterior chegaram à segunda célula, confirmando a ordem das células. Selecionar tudo e pressionar Cmd+↑ recolheu a seleção no início do documento. Os documentos temporários foram fechados sem salvar; o documento preexistente permaneceu intacto.

A documentação oficial também lista Ctrl+↑/↓ no Windows, Cmd+↑/↓ no Mac e Shift para seleção: [atalhos do Word](https://support.microsoft.com/en-us/accessibility/word/keyboard-shortcuts-in-word).

![Seleção de um parágrafo no Word nativo](screenshots/ux-2026-12-02/word-selecao-paragrafo.png)

### UX-135 — movimento por parágrafo parado ou limitado à projeção: corrigido

Antes da correção, Cmd+Home seguido de Cmd+↓ no editor mantinha o cursor no começo de “Estudo Técnico Preliminar”. O comando não tinha tratamento no modelo. Agora Ctrl/Cmd+↓ avança ao início do próximo bloco textual; na última posição, permanece no fim. Ctrl/Cmd+↑ vai ao início do parágrafo atual ou, se já estiver nele, ao início do anterior. Quebras visuais de linha/página e `hardBreak` não viram parágrafos adicionais. Parágrafos vazios e parágrafos dentro das células são percorridos na ordem estrutural.

Com Shift, a âncora permanece fixa enquanto a extremidade da seleção se move. Sem Shift, uma seleção existente usa seu início para subir e seu fim para descer, independentemente do sentido em que foi criada. A navegação não altera conteúdo, marcas ou estrutura. Campos da ribbon continuam tratando seu próprio teclado; durante IME o comando não é disparado. Na caixa de texto, o destino pertence à raiz da caixa.

Se o destino estiver além da paginação já composta, o editor continua a composição somente até alcançá-lo e permite que as fatias em segundo plano completem o restante. A página de destino é montada e o caret fica visível no canvas.

### Experiência no navegador

Depois da correção, Cmd+↓ saiu do título para o início do parágrafo introdutório. Cmd+Shift+↓ selecionou as duas linhas visuais desse parágrafo e Cmd+Shift+↑ reduziu a seleção até o mesmo ponto inicial. Em nova aba, Cmd+A seguido de Cmd+↑ recolheu a seleção no início do título, reproduzindo a observação do Word. As abas isoladas foram fechadas e o viewport foi restaurado.

![Parágrafo com duas linhas selecionado no editor](screenshots/ux-2026-12-02/editor-selecao-paragrafo.png)

### Validação e limites

**814 testes passaram: 670 VM e 144 Chrome**, com execução serial no navegador. As três novas regressões cobrem subida/descida, seleção em ambos os sentidos e seleção total, parágrafo vazio, quebra manual de linha, múltiplos parágrafos em célula, travessia de tabela, última/primeira posição, composição parcial até o destino, caret visível, atalhos Mac dentro de caixa, IME e preservação da seleção ao operar o campo Fonte. Análise estática sem problemas. Logs: `/tmp/dq55_browser.log`, `/tmp/dq55_units.log`, `/tmp/dq55_analyze.log`.

Permanecem sem certificação a navegação por palavras, a movimentação vertical simples entre páginas, PageUp/PageDown, seleções retangulares, campos complexos e todas as combinações de tabelas mescladas. A referência nativa desta rodada foi o Word para Mac; a variante Ctrl foi exercitada pelos testes Chrome, sem nova sessão nativa Windows.

## Rodada 56 — setas atravessam as áreas editáveis das páginas (03/12/2026)

### UX-136 — cursor preso na fronteira entre páginas: corrigido

Na demonstração de 34 páginas, cliquei na última linha da primeira página, levei o cursor ao fim com End e pressionei →. A seleção nativa permaneceu em “geração do PDF.”, offset 15. Pressionar ↓ também manteve o cursor nessa posição. Cada página usa seu próprio `contenteditable`, e o navegador não atravessava essa fronteira sozinho.

A view agora faz a passagem apenas quando a seta precisa sair da página. Dentro da página, a navegação continua pertencendo ao navegador. As setas horizontais calculam a próxima posição do modelo ou o parágrafo vizinho. A travessia usa limites de grafemas, com a dependência oficial [characters](https://pub.dev/packages/characters), para não avançar ao meio de um emoji composto ou de uma letra com acento combinante. As setas verticais escolhem uma posição na primeira/última linha visual da página vizinha, buscando a coordenada horizontal mais próxima do caret. Shift conserva a âncora. A página de destino é montada, recebe foco e o caret é revelado no canvas; a composição parcial continua até alcançar o destino quando necessário.

### UX-137 — afinidade do caret numa quebra visual: corrigida

Um offset do modelo pode corresponder tanto ao fim de uma linha quanto ao início da seguinte. Nos testes com um parágrafo dividido entre páginas, subir retornava um caractere adiante porque a medição escolhia o fim da linha anterior. O mapeamento agora aceita uma linha específica como raiz, e a view conserva a página/linha visual escolhida para o caret. A leitura da posição vertical de origem usa o endpoint nativo, que distingue os dois lados da quebra. A afinidade é descartada quando o documento muda e é usada somente para o offset correspondente.

### Experiência no navegador

Depois da correção, → saiu do fim de “geração do PDF.” na página 1 e chegou ao início de “Parágrafo 16 da seção 1” na página 2. ← retornou ao ponto inicial. ↓ chegou ao offset 16 da primeira linha da página 2, mantendo aproximadamente a coluna visual, e ↑ retornou ao offset 15 na linha final da página 1. Shift+↓ selecionou o intervalo entre esses pontos. A aba isolada foi fechada e o viewport restaurado.

![Seleção por seta vertical atravessando a página](screenshots/ux-2026-12-02/setas-entre-paginas.png)

### Validação e limites

**836 testes passaram: 689 VM e 147 Chrome.** A bateria VM incluiu adicionalmente os 19 testes de mapeamento modelo/DOM. Foram acrescentadas três regressões Chrome: passagem horizontal/vertical com Shift durante composição parcial; avanço de grafemas em um parágrafo longo com acentos combinantes, emoji com tom de pele/ZWJ e bandeira; preservação da linha visual e caret visível ao descer/subir entre páginas a 75% e 125%. O novo teste VM confirma a escolha explícita de uma linha no offset compartilhado de uma quebra suave. Análise estática sem problemas. Logs: `/tmp/dq56_focus.log`, `/tmp/dq56_browser.log`, `/tmp/dq56_units.log`, `/tmp/dq56_analyze.log`.

A inclusão de `characters` alterou o grafo de pacotes; o servidor encerrou as compilações com mensagem explícita pedindo reinício. Após confirmar o encerramento e a ausência de listener na porta 8080, atualizei as dependências do exemplo e reiniciei o servidor, recompilado com sucesso. Log atual: `/tmp/dart_quill_office_server_round56.log`.

Esta rodada valida a passagem em texto da esquerda para a direita. A travessia horizontal de parágrafos RTL continua delegada ao navegador e requer correção/comparação específica. Também permanecem pendentes PageUp/PageDown, atalhos de página, manutenção da coluna desejada em sequências longas de linhas curtas, páginas vazias de paridade e combinações de múltiplas colunas, células mescladas, cabeçalhos de tabela repetidos e objetos junto à fronteira. Os testes desta rodada não certificam toda a navegação do Word.

## Rodada 57 — navegação por tela/página e barra contextual fora do canvas (03/12/2026)

### Referência e reprodução

Na demonstração de 34 páginas, PageDown deslocava o canvas, mas a seleção DOM permanecia no título, offset 0, página 1. Cmd+PageDown também não movia o cursor à página seguinte. O navegador rolava o contêiner sem conhecer o documento dividido em vários `contenteditable`.

Comparei com um documento temporário de 60 parágrafos no Word para Mac: partindo do início, PageDown levou o cursor ao parágrafo 18, ainda na primeira página; Cmd+PageDown levou ao parágrafo 29, início da segunda página. A posição foi confirmada selecionando o parágrafo com Cmd+Shift+↓. O Word mostrou um alerta genérico ao preparar inicialmente o documento; após dispensá-lo, o texto temporário foi inserido e os comandos funcionaram. O documento de teste foi fechado sem salvar e o Documento1 original foi preservado. A distinção entre tela e página também consta nos [atalhos oficiais do Word](https://support.microsoft.com/en-us/accessibility/word/keyboard-shortcuts-in-word).

### UX-138 — PageUp/PageDown mantinham o cursor na página anterior: corrigido

A view passa a tratar esses comandos sobre a raiz ativa. O deslocamento usa a altura visível do canvas, com 48 px de sobreposição, procura a linha visual mais próxima do destino e conserva aproximadamente a coordenada horizontal do caret. A rolagem acompanha o cursor. Shift mantém a âncora da seleção, e a posição final respeita limites de grafemas, inclusive acentos combinantes, emoji ZWJ e bandeiras. A página necessária é montada mesmo quando fora da janela virtualizada; a paginação parcial avança somente até cobrir o destino.

### UX-139 — Ctrl/Cmd+PageUp/PageDown sem salto de página: corrigido

Ctrl (Windows) ou Cmd (Mac) salta para a primeira posição editável da página anterior/seguinte, enquadra essa página no canvas e admite Shift para ampliar/reduzir a seleção. A implementação usa a geometria projetada das folhas em vez de assumir uma altura fixa. Conteúdo, formatação e histórico não são alterados pela navegação.

### UX-140 — barra de formatação sobre a ribbon após selecionar por tela: corrigido

O teste manual revelou uma barra flutuante em y=0 após Shift+PageDown: o início da seleção tinha saído do viewport, e o overlay limitava a barra ao topo do editor, cobrindo a ribbon. A barra textual agora é dispensada quando sua posição medida fica fora da área vertical de edição. Uma seleção visível com espaço acima continua oferecendo os controles. Esta regra não altera menus da ribbon nem barras de objetos/tabelas.

### Experiência no navegador

Depois da correção, PageDown saiu do título para “Parágrafo 11 da seção 1”. Cmd+PageDown chegou ao início de “Parágrafo 16 da seção 1”, na página 2, com o topo da folha enquadrado. Shift+PageDown selecionou 2.174 caracteres; Shift+PageUp voltou à mesma âncora e recolheu a seleção. Cmd+PageUp retornou ao título da primeira página. A captura final confirmou zero barras flutuantes sobre a ribbon. As abas isoladas foram fechadas e o viewport restaurado.

![Seleção por tela sem barra flutuante sobre a ribbon](screenshots/ux-2026-12-02/selecao-por-tela.png)

### Validação e limites

**840 testes passaram: 689 VM e 151 Chrome**, com execução serial no navegador. As quatro novas regressões cobrem salto para início de página durante composição parcial, variantes Ctrl/Cmd, Shift, deslocamento por viewport e retorno a 75%/125%, travessia em parágrafo longo com grafemas compostos e barra contextual fora/dentro do canvas. A análise estática não apontou problemas. A verificação da barra usa retângulos do mesmo sistema de coordenadas; uma tentativa inicial que misturava altura do retângulo com clientHeight falhou em três testes VM, foi corrigida e a bateria inteira passou novamente. Logs finais: `/tmp/dq57_focus.log`, `/tmp/dq57_browser.log`, `/tmp/dq57_units.log`, `/tmp/dq57_analyze.log`.

O deslocamento por tela usa uma sobreposição de 48 px; não foi certificada equivalência pixel a pixel ao deslocamento do Word em todas as alturas de janela. Permanecem por auditar combinações com múltiplas colunas, folhas vazias de paridade, cabeçalhos de tabela repetidos, células mescladas, objetos e navegação por página dentro de regiões pequenas de cabeçalho/caixa. Os atalhos Ctrl foram testados em Chrome; a comparação nativa desta rodada foi macOS. Também continuam pendentes as limitações anteriores de navegação RTL e preservação da coluna desejada em sequências longas de linhas curtas. Não há certificação de paridade integral com o Word.

## Rodada 58 — palavras entre páginas e direção da seleção (03/12/2026)

### Referência e reprodução

Na demonstração de 34 páginas, posicionei o cursor após “geração do PDF.” na última linha da página 1. Option+→ manteve o offset 15 nessa mesma página. A navegação por palavras continuava entregue ao navegador, que não atravessava as superfícies editáveis separadas.

No Word para Mac, usei dois documentos temporários. Shift+Option+→ ampliou a seleção sucessivamente até “alfa”, “alfa beta”, “alfa beta, gama”, “ação” e “d’água”; separou `123,45` em dois passos e atravessou `👩🏽‍💻` inteiro. Partindo do fim de “alfa beta”, o mesmo comando selecionou o separador e “gama” do parágrafo seguinte. Na direção contrária, partindo do início de “gama”, Shift+Option+← alcançou “beta” do parágrafo anterior. Os documentos temporários foram fechados sem salvar; Documento1 permaneceu preservado. As combinações Option no Mac e Ctrl no Windows constam nos [atalhos oficiais do Word](https://support.microsoft.com/en-us/accessibility/word/keyboard-shortcuts-in-word).

### UX-141 — navegação por palavras presa ao contenteditable da página: corrigido

A view calcula a passagem de palavra quando o destino fica em outra página. Option+→ no Mac chega ao fim da palavra; Ctrl+→ chega ao início da seguinte. ← usa o início da palavra anterior. A composição avança até o destino se ele ainda não foi paginado, a view monta a página e revela o caret. A seleção com Shift conserva a âncora. Dentro da mesma página, o comportamento continua nativo, exceto enquanto uma seleção iniciada em outra página precisa manter sua âncora.

Os offsets são calculados em UTF-16, respeitando grafemas inteiros. Letras, números, marcas combinantes e apóstrofos internos pertencem à palavra; símbolos/emoji são unidades indivisíveis. Palavras que atravessam vários fragmentos visuais e runs de formatação permanecem inteiras. Alt+→/← só recebe esse tratamento em plataforma Mac; Cmd+setas, Ctrl+Alt e composição IME não são capturados pelo novo tratamento.

### UX-142 — âncora invertida ao restaurar uma seleção para trás: corrigido

O teste manual repetindo Shift+Option+← revelou que a seleção perdia a âncora da página seguinte. A view escrevia sempre um Range crescente (`from` → `to`) e lia somente os limites normalizados. Assim, uma seleção para trás era restaurada como seleção para frente; uma inversão com os mesmos limites também passava despercebida.

O adaptador web agora informa a direção da seleção e oferece uma capacidade opcional para gravar âncora e foco com `setBaseAndExtent`. A view usa essa capacidade ao restaurar seleções textuais e sincroniza inversões mesmo quando `from` e `to` não mudam. Adaptadores existentes sem essa capacidade conservam o caminho anterior. A continuidade de Shift+palavra entre páginas é tratada pelo modelo para impedir que o navegador restrinja a seleção à superfície do foco.

### Experiência no navegador

Depois da correção, Option+→ saiu de “geração do PDF.” e chegou ao offset 9, depois de “Parágrafo”, na página 2. Option+← retornou ao início desse parágrafo. Shift+Option+← atravessou para “PDF.” na página 1 mantendo a âncora em página 2/offset 0. Repetir o comando moveu o foco do offset 11 para 8; inverter para → o levou a 10, ainda com a mesma âncora. A captura mostra o intervalo pintado pelo editor. A aba isolada foi fechada e o viewport restaurado.

![Seleção por palavra preservando âncora entre páginas](screenshots/ux-2026-12-02/selecao-palavra-entre-paginas.png)

### Validação e limites

**844 testes passaram: 689 VM e 155 Chrome**, com execução serial no navegador. As quatro novas regressões verificam composição parcial e âncora com Shift; palavra longa com acentos combinantes, apóstrofo e mudança de marca atravessando páginas; emoji/bandeira e modificadores reservados; leitura/restauração de seleção para trás, inversão do mesmo intervalo e repetição entre páginas. A análise estática não apontou problemas. Logs: `/tmp/dq58_focus.log`, `/tmp/dq58_browser.log`, `/tmp/dq58_units.log`, `/tmp/dq58_analyze.log`.

A cobertura desta rodada é de navegação em texto da esquerda para a direita, com as sequências e caracteres descritos acima. Não foi certificada a segmentação linguística de chinês/japonês/tailandês, movimento visual em RTL, todas as combinações de pontuação/símbolos, salto a partir de seleção não vazia sem Shift, nem tabelas mescladas/objetos na fronteira. A variante Ctrl foi exercitada em Chrome; a comparação nativa foi Word para Mac. O Range nativo do navegador pode devolver string vazia entre contenteditables, embora seus endpoints e o realce do modelo estejam corretos; esta rodada verificou os endpoints e o realce, sem afirmar correção de todas as operações nativas externas sobre essa seleção. A paridade integral com o Word permanece em andamento.

## Rodada 59 — copiar/colar formatação em outros aplicativos (03/12/2026)

### Copiar e recortar entre páginas: verificados

A investigação partiu da string vazia que o Range nativo pode devolver entre `contenteditable`s. Na demonstração, copiar do fim da página 1 até o fim de “Parágrafo” na página 2 entregou `\nParágrafo` em `text/plain`, além de HTML. Copiar/recortar para trás entregou o trecho correto, e Cmd+Z restaurou o conteúdo. A implementação usa o recorte do modelo, não `Selection.toString()`. Foi acrescentada regressão Chrome para cópia e recorte de uma seleção invertida entre páginas, incluindo conteúdo exato, âncora e undo.

### UX-143 — cor, realce e fonte perdidos na cópia externa: corrigido

Selecionei “Texto com cor e realce”, apliquei negrito, amarelo e vermelho. A projeção mostrava essas propriedades, mas o HTML enviado à área de transferência era apenas `<p><strong>Texto com cor e realce</strong></p>`. A cópia interna preservava os dados no atributo privado do Slice, mascarando a perda para aplicativos que só leem o HTML comum.

A serialização externa agora inclui cor, realce, família, tamanho em pontos, espaçamento entre letras e tags de subscrito/sobrescrito. Mantém o recorte interno para o round-trip exato no Quill. Fonte/tamanho padrão do compositor acompanham o contêiner HTML; família e tamanho resolvidos no estilo de cada parágrafo também são emitidos. Marcas explícitas continuam prevalecendo sobre os valores herdados.

A primeira comparação no Word confirmou vermelho/amarelo/negrito, mas revelou Times New Roman no lugar de Arial, pois o HTML ainda não declarava a fonte padrão. Após incluir os valores do compositor, uma nova colagem em documento temporário no Word mostrou **Arial 12, negrito, vermelho e realce amarelo**, confirmados pela ribbon e pela captura. Nenhum documento original foi alterado; os dois documentos temporários foram fechados sem salvar.

![HTML do editor colado no Word com Arial, vermelho e realce amarelo](screenshots/ux-2026-12-02/word-colagem-cor-realce.png)

### UX-144 — HTML externo descartava estilos e separava spans em parágrafos: corrigido

O parser reconhecia apenas algumas tags semânticas; não lia os estilos de `span` e tratava um span solto como contêiner de blocos. Agora acumula e substitui marcas conforme a hierarquia de elementos, preservando spans adjacentes no mesmo parágrafo. Aceita fonte, tamanho pt/px, cor, realce (`background-color` e `mso-highlight`), peso/itálico, sublinhado/tachado, posição sub/super e espaçamento de letras. Valores explícitos `normal` e `none` removem as marcas herdadas correspondentes; os flags negativos continuam representados no modelo. Tags não visuais como `script` e `style` não viram texto do documento.

A verificação no navegador colou de volta o HTML copiado após retirar o atributo interno: a projeção manteve Arial 16 px (12 pt), vermelho RGB(192,0,0) e amarelo RGB(255,255,0). Essa verificação usa o HTML externo do editor; não equivale a uma certificação de todos os formatos de clipboard produzidos pelo Word.

### UX-145 — quebra manual de linha desaparecia da área de transferência: corrigido

`hardBreak` não era representado no texto puro e virava um elemento vazio no HTML. Agora sai como nova linha em `text/plain` e `<br>` no HTML, que o parser converte novamente em `hardBreak`. O teste Chrome confirmou duas linhas visuais dentro do mesmo parágrafo após copiar e colar sem metadados internos; desfazer removeu a colagem inteira.

### Validação e limites

**851 testes passaram: 694 VM e 157 Chrome**, com execução serial no navegador. Cinco novas regressões VM cobrem estilos inline sem metadados privados, defaults e fonte herdada, spans adjacentes/precedência, quebra manual e CSS com sub/super. Duas novas regressões Chrome cobrem cópia/colagem externa com aparência medida no DOM e undo, e copiar/recortar seleção invertida entre páginas. A análise estática não apontou problemas. Logs finais: `/tmp/dq59_clipboard.log`, `/tmp/dq59_focus.log`, `/tmp/dq59_browser.log`, `/tmp/dq59_units.log`, `/tmp/dq59_analyze.log`.

Permanecem pendentes a estrutura externa de tabelas/listas/imagens/caixas, alinhamento/recuos/entrelinha e toda a cascata de estilos de parágrafo, CSS por classes/folhas externas, temas e formatos de clipboard não HTML. Fonte/tamanho resolvidos do parágrafo estão cobertos; isso não certifica todas as propriedades herdadas. Esta rodada não declara equivalência completa da colagem com o Word nem da importação de HTML arbitrário.

## Rodada 60 — tabelas no HTML da área de transferência

### UX-146 — colar tabela externa transformava células em parágrafos: corrigido

Reprodução manual em aba isolada: colar HTML com três linhas, cabeçalho ocupando duas colunas e uma célula ocupando duas linhas produzia apenas os textos “Cabeçalho”, “Grupo”, “Primeiro” e “Segundo”. Não havia tabela editável. O parser agora reconhece `table`, seções, linhas e células, preserva células vazias e tabelas aninhadas e converte `rowspan` em reinício/continuação de mesclagem no modelo Office. `colspan`, `rowspan="0"` e linhas inteiramente cobertas por mesclagens mantêm a estrutura.

Após a correção, o mesmo HTML exibiu a tabela com as duas mesclagens. Cliquei na última célula, acrescentei “ editável” e confirmei a edição sem desfazer a estrutura. A guia contextual Design da Tabela ficou ativa.

![Tabela externa editável com mesclagens](screenshots/ux-2026-12-02/tabela-colada-mesclagens.png)

### UX-147 — copiar tabela emitia parágrafos HTML aninhados inválidos: corrigido

O HTML copiado anteriormente representava tabela, linhas e células como `<p>`, tornando a estrutura inútil para outros editores. Agora usa `table/tr/td/th`, com os spans resolvidos tanto para células com `rowspan` nativo quanto para continuações `vMerge` de documentos Word. O texto puro usa tabulações entre colunas e quebras entre linhas, incluindo posições vazias de células mescladas. Larguras absolutas de `colgroup`, fundo de célula e alinhamento vertical são lidos e escritos.

Copiei a tabela pelo teclado no editor e colei seu HTML, sem o atributo privado do Quill, num documento temporário do Microsoft Word local. O Word reconheceu **Tabela, 3 Linhas, 2 Colunas** e exibiu ambas as mesclagens. O primeiro ensaio revelou que o Word ignorava a fonte herdada do contêiner externo da tabela; a escrita agora explicita fonte e tamanho padrão também nos parágrafos das células. O segundo ensaio confirmou Arial no controle de fonte do Word. Os documentos temporários foram fechados sem salvar; o documento original permaneceu aberto.

![Tabela copiada para o Word com mesclagens e Arial](screenshots/ux-2026-12-02/word-tabela-colada-mesclagens.png)

### Validação e limites

Seis novas regressões VM cobrem término de rowspan na seção de linhas, mesclagens e texto tabulado, células vazias/linha coberta, tabela aninhada, larguras/fundo/alinhamento e exportação de `rowspan` nativo. Uma regressão Chrome usa eventos reais de clipboard com `DataTransfer`, verifica a projeção das células, edição, cópia sem metadados privados, nova colagem e desfazer.

**858 testes distintos passaram:** suíte de 699 VM e 158 Chrome, seguida da suíte focada de clipboard (44 testes) após acrescentar uma regressão para `rowspan="0"` limitado à seção. A análise estática final não apontou problemas. Logs: `/tmp/dq60_units.log`, `/tmp/dq60_browser.log`, `/tmp/dq60_clipboard.log`, `/tmp/dq60_focus.log` e `/tmp/dq60_analyze.log`.

A estrutura foi validada em HTML produzido pelo teste e pelo Quill e na colagem de saída para Word. **Ainda não foi validada a leitura de todas as variantes de HTML geradas pelo clipboard nativo do Word.** Permanecem diferenças de aparência: tabela sem larguras explícitas usa ajuste automático no Word e ocupa a largura útil no Quill; os padrões visuais de `th` (negrito/alinhamento central) não são ainda equivalentes. Bordas detalhadas, padding, altura de linha, larguras percentuais, CSS de classes e estilos herdados de tabela continuam pendentes. As pendências de listas, imagens e caixas no HTML externo da rodada anterior também permanecem. Não há alegação de paridade completa.

## Rodada 61 — cabeçalhos, alinhamento e largura de tabelas no clipboard

### UX-148 — formatação do cabeçalho e alinhamento eram perdidos ao colar: corrigido

Colei o mesmo HTML no Quill e no Microsoft Word local: uma tabela com `th` padrão, outro `th` explicitamente sem negrito e alinhado à esquerda, uma célula centralizada, um número à direita e um parágrafo externo à direita. Antes da correção, todos os textos ficaram à esquerda e o cabeçalho perdeu o negrito no Quill. No Word, os alinhamentos e a exceção do segundo cabeçalho foram respeitados.

O parser agora aplica negrito e centralização padrão aos cabeçalhos HTML, permite sobrescrever ambos por CSS e resolve `text-align` e o atributo HTML `align` nos parágrafos/células. A herança passa por contêineres, linhas e células; CSS local prevalece sobre `align`, e parágrafos vazios também guardam o alinhamento. `align` da própria tabela não é confundido com alinhamento de texto. O HTML de saída explicita o alinhamento resolvido de cada bloco.

A verificação no navegador mediu, nas quatro células, `center/left/center/right` e pesos `700/400/400/400`. A colagem do HTML copiado pelo editor, sem seus metadados privados, manteve essas escolhas no Word, inclusive “Valor” sem negrito e “Assinatura” à direita.

### UX-149 — largura explícita ignorada e colunas redistribuídas na colagem: parcialmente corrigido

A tabela de referência declarava 360 pt, mas o Quill a expandia até a largura útil da página. Agora uma largura absoluta de tabela sem grade é convertida em larguras de coluna no modelo; são aceitos pt, px, cm, mm e polegadas. No teste, 360 pt resultaram em **480 px a 100%**, confirmados na geometria DOM. Valores de coluna em mapas com `widthTwips` ou `unit: twips` também são escritos com a unidade correta.

Na saída, o HTML passa a incluir largura total e larguras nas células, além do `colgroup`. O primeiro ensaio no Word revelou que apenas `colgroup` não impedia redistribuir as colunas pelo conteúdo; depois de explicitar as larguras em `td/th`, o Word manteve as duas colunas iguais. Tabelas sem grade explícita saem com largura relativa de 100%, correspondente ao uso da largura disponível no layout atual do Quill.

**Pendência preservada:** quando a entrada informa somente largura total e nenhuma largura de coluna, o Quill distribui igualmente; o Word pode calcular proporções pelo conteúdo. Não foi implementado o algoritmo de ajuste automático intrínseco. Entrada com larguras percentuais, larguras declaradas exclusivamente nas células, interação de larguras conflitantes e limite de tabelas maiores que a página precisam de cobertura própria. A correção respeita dimensões absolutas e melhora a saída, mas não certifica a geometria de toda tabela HTML.

![Cabeçalho, alinhamento e largura no Quill](screenshots/ux-2026-12-02/tabela-colada-alinhamento.png)

![HTML do Quill colado no Word](screenshots/ux-2026-12-02/word-tabela-alinhamento.png)

### Validação e limites

**862 testes passaram: 703 VM e 159 Chrome**, com execução serial das suítes de navegador. A análise estática final não apontou problemas. Logs: `/tmp/dq61_clipboard.log`, `/tmp/dq61_focus.log`, `/tmp/dq61_units.log`, `/tmp/dq61_browser.log` e `/tmp/dq61_analyze.log`.

Três novas regressões VM cobrem cabeçalho/exceções CSS, herança/prioridade de alinhamento e largura absoluta/unidades de coluna. Uma regressão Chrome cola HTML por evento de clipboard, mede largura e estilos renderizados, verifica HTML copiado e desfaz a colagem. Os documentos temporários do Word foram fechados sem salvar; o documento original não foi editado.

Continuam pendentes estilos de tabela por classes/folhas externas, padrões completos de espaçamento e bordas do Word, ajuste intrínseco de colunas e os demais limites da rodada anterior. Esta rodada resolve o padrão visual de `th` e os alinhamentos físicos esquerdo/centro/direito/justificado; valores lógicos `start/end`, bidi e a cascata CSS completa não foram implementados aqui.

## Rodada 62 — listas externas, subníveis e contadores

### UX-150 — listas numeradas viravam marcadores e subitens eram concatenados: corrigido

Colei o mesmo HTML no editor e no Word local: lista numerada com dois itens, sublista alfabética no primeiro e uma lista com marcadores após um parágrafo. Antes da correção, o Quill exibiu marcadores no lugar dos números e juntou “Subitem alfa” e “Subitem beta” ao texto do primeiro item. O Word mostrou os itens separados, com sequência 1/a/b/2.

O parser passa a reconhecer os contêineres `ol/ul` e percorrer seus itens e sublistas. Preserva tipo, nível, marcas inline e alinhamento; formatos alfabéticos e romanos usam as propriedades de numeração já consumidas pelo editor. Itens vazios são preservados e listas dentro de células continuam listas. O teste Chrome encontrou também perda do primeiro marcador ao colar em um parágrafo vazio: os recortes de lista agora mantêm suas bordas estruturais, impedindo que o primeiro item seja fundido como parágrafo comum.

### UX-151 — um único contador misturava numeração de pais e filhos: corrigido

A composição de listas editáveis usava um ordinal único. Agora há um contador por nível: visitar filhos não avança o pai, retornar ao pai reinicia os níveis inferiores e um parágrafo fora da lista encerra a sequência. A composição de células, cabeçalhos/rodapés e caixas também usa contadores locais, em vez de passar ordinal zero. Marcadores resolvidos de DOCX continuam tendo precedência sobre a numeração calculada.

A paginação guarda uma assinatura do conjunto de contadores para validar reuso e reconstrói o estado anterior ao retomar uma composição parcial. Uma regressão com 270 itens verifica os marcadores na composição completa, página a página e na recomposição incremental após transformar um item pai em filho. Essa verificação evita reusar páginas com numeração de pais desatualizada, mesmo quando a página começa com o mesmo ordinal de filho.

No teste manual, Enter após “Subitem beta” criou “c. Subitem gama”; a linha principal seguinte continuou “2. Segundo item”.

![Lista colada e editada no Quill](screenshots/ux-2026-12-02/listas-coladas-niveis.png)

### UX-152 — HTML copiado tinha itens sem contêineres de lista: corrigido

A escrita agora agrupa itens em `ol/ul` e coloca sublistas dentro do item pai. Formatos decimal, letras e romanos usam o atributo HTML `type`. O texto puro inclui marcadores e tabulação por nível; marcadores já resolvidos do documento são respeitados nessa saída. A rota interna continua carregando o recorte original com seus atributos.

Copiei a lista editada pelo teclado e colei seu HTML sem os metadados privados num documento temporário do Word. A tela do Word mostrou 1/a/b/c/2, negrito no trecho “item”, o parágrafo separador e a lista de marcadores. Os documentos temporários foram fechados sem salvar, preservando o documento original aberto.

![Lista copiada do Quill para Word](screenshots/ux-2026-12-02/word-listas-coladas-niveis.png)

### Validação e limites

**1.056 testes distintos passaram: 896 VM e 160 Chrome.** A suíte VM desta rodada inclui todo o diretório de layout, além das suítes anteriores. O teste focado de clipboard foi repetido após corrigir a inserção em parágrafo vazio. A análise estática final não apontou problemas. Logs: `/tmp/dq62_units.log`, `/tmp/dq62_browser.log`, `/tmp/dq62_focusvm.log`, `/tmp/dq62_focuschrome.log`, `/tmp/dq62_clipboard.log` e `/tmp/dq62_analyze.log`.

Três novas regressões VM de clipboard cobrem hierarquia/tipos/texto puro, listas em células/itens vazios e listas mistas com reinício após parágrafo. Uma regressão de paginação compara os contadores em composição completa, parcial e incremental. Uma regressão Chrome verifica itens editáveis, marcadores projetados, desfazer uma edição em grupo separado e conteúdo copiado. O ensaio manual adicional verificou Enter e colagem de saída no Word.

**Pendências:** `ol start`, `li value`, `reversed`, reinício entre listas adjacentes sem parágrafo separador, numeração composta como 1.1.1, símbolos personalizados/checklists no HTML externo, seleção parcial que começa no meio de uma sequência e HTML de listas do Word baseado em `mso-list`/classes. Saltos de níveis sem pais, conteúdo complexo com vários blocos por item, regras completas de recuo/entrelinha/espaçamento e a contagem alfabética além de Z também exigem trabalho específico. A hierarquia e as sequências básicas foram verificadas; a aparência ainda não é idêntica à do Word em todos esses casos.

## Rodada 63 — desfazer e refazer colagem/recorte

### UX-153 — digitação rápida era desfeita junto com a colagem: corrigido

Reprodução com entradas reais de teclado no navegador: selecionar o documento de demonstração, colar “Colado”, digitar `x` e pressionar Cmd+Z imediatamente. Antes da correção, o editor voltou ao documento inteiro de demonstração: apagou a digitação **e** desfez a colagem em uma única ação. No Microsoft Word local, a mesma sequência manteve “Colado”; a interface ofereceu “Desfazer Colar” e “Refazer Digitação”, comprovando ações separadas.

A colagem agora abre e fecha seu próprio grupo no histórico. A fronteira anterior impede incorporar a digitação precedente; a posterior impede incorporar a seguinte. Isso vale para a colagem nativa e para a colagem interna da faixa, que usam a mesma operação. Os metadados do recorte continuam disponíveis aos plugins documentais.

Após a correção, o primeiro Cmd+Z deixou “Colado”; o segundo restaurou o documento anterior. Dois Cmd+Shift+Z restauraram “Coladox”. O teste usou a sequência imediata, sem inserir espera para contornar a falha.

![Primeiro desfazer mantém o texto colado](screenshots/ux-2026-12-02/desfazer-apos-colar.png)

### UX-154 — recorte também se misturava a edições vizinhas: corrigido

A operação de recortar agora tem as mesmas fronteiras de histórico, tanto pelo evento nativo quanto pelo botão da faixa. No ensaio manual, recortei “Coladox” pelo botão, digitei outro caractere e desfiz: o primeiro desfazer deixou o documento vazio, e o segundo restaurou o texto recortado. A colagem pelo botão foi igualmente desfeita separadamente da digitação posterior.

### Validação e limites

**870 testes passaram: 709 VM e 161 Chrome.** Esta rodada executou as suítes de UI, view, clipboard, extensões, mapeamento DOM, histórico e codecs; a suíte completa de layout havia sido executada na rodada 62 e não foi repetida, pois o compositor não mudou aqui. A análise estática final não apontou problemas. Logs: `/tmp/dq63_clipboard.log`, `/tmp/dq63_focuschrome.log`, `/tmp/dq63_units.log`, `/tmp/dq63_browser.log` e `/tmp/dq63_analyze.log`.

Duas novas regressões VM verificam digitar → colar/recortar → digitar, três desfazeres e três refazeres, sem esperas temporais. Uma regressão Chrome aciona os botões Recortar e Colar e verifica as fronteiras com os atalhos de histórico. A regressão Chrome de sublistas da rodada anterior deixou de inserir artificialmente `closeHistory` antes da edição: agora depende do comportamento corrigido da colagem.

A verificação manual comparou com o Word e cobriu teclado, faixa, desfazer e refazer. O documento temporário do Word foi fechado sem salvar e a aba de teste foi encerrada. Não foram alteradas as regras gerais de agrupamento da digitação nem declarada paridade de todo o histórico; operações IME, colaboração e todas as combinações de formatação/objetos ainda exigem testes próprios.

## Rodada 64 — seleção, cópia e recorte de células

### UX-155 — seleção de linha desaparecia na sincronização nativa: corrigido

No navegador, clicar em “Selecionar linha” podia terminar com o intervalo nativo colapsado; a sincronização substituía a seleção retangular por um cursor. Copiar/recortar então não fazia nada. A seleção de células agora sobrevive a esse intervalo colapsado dentro da região selecionada. Um novo clique no documento volta a iniciar uma seleção de texto.

Validação manual: selecionar a primeira linha da tabela 2×2 mantém as duas células destacadas. Cmd+C devolve `Alfa\tBeta`. Selecionar a primeira coluna devolve `Alfa\nGama`.

![Duas células da linha selecionadas](screenshots/ux-2026-12-02/selecao-linha-copia-completa.png)

### UX-156 — copiar células considerava somente a primeira faixa: corrigido nos recortes testados

O caminho de cópia herdado usava apenas `from`/`to` da primeira célula. Isso era especialmente grave no recorte pela faixa: a exclusão percorria todas as células, mas a cópia interna guardava somente a primeira. A cópia do editor agora produz uma tabela fechada com todas as células selecionadas, mantendo atributos das linhas/células, mesclagem horizontal e o segmento correspondente da grade de larguras. Texto puro usa tabulações e quebras de linha.

### UX-157 — recortar linhas/colunas não removia a estrutura como o Word: corrigido para os casos testados

No Microsoft Word local, selecionei e recortei a primeira linha de uma tabela `Alfa/Beta; Gama/Delta`: restou uma linha com Gama e Delta. Em outro documento temporário, recortar a primeira coluna deixou uma tabela de duas linhas e uma coluna com Beta e Delta.

O teclado e a faixa agora compartilham a operação de recorte: linhas completas simples são removidas; colunas completas removem as células e suas larguras da grade; selecionar a tabela inteira remove a tabela. Um retângulo interior esvazia todas as células selecionadas e mantém as demais. As fronteiras de histórico da rodada 63 continuam aplicadas.

No navegador, Cmd+X na primeira linha deixou Gama/Delta; Cmd+Z restaurou as quatro células. Recortar a primeira coluna pelo botão deixou Beta/Delta, e desfazer restaurou tudo. Os documentos temporários do Word e a aba isolada foram fechados ao terminar.

### Validação e pendências

**876 testes passaram: 714 VM e 162 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq64_table.log`, `/tmp/dq64_chrome.log`, `/tmp/dq64_units.log`, `/tmp/dq64_browser.log` e `/tmp/dq64_analyze.log`. Cinco novas regressões VM cobrem linhas, colunas, retângulo interior, tabela inteira e mesclagem horizontal com larguras. Uma regressão Chrome aciona a seleção de linha pela faixa, copia e recorta pelo evento de clipboard, desfaz e repete o recorte pelo botão.

Ainda pendem a equivalência de recortes que atravessam mesclagens verticais, cópia isolada de continuações `vMerge`, linhas sem células próprias por `rowspan`, colagem matricial sobre células existentes e seleções nativas de texto atravessando células. Para recorte de linhas em tabelas com mesclagem vertical, esta rodada preserva a estrutura e limpa o conteúdo selecionado; isso **ainda diverge do Word**. A captura também mostra a contagem de seleção indicando uma palavra para duas células com uma palavra cada: o contador ainda considera a primeira faixa e precisa ser corrigido. Não se declara paridade completa de tabelas.

## Rodada 65 — estatísticas de células selecionadas

### UX-158 — diálogo contava apenas a primeira célula: corrigido

A seleção retangular contém múltiplas faixas. O diálogo usava somente a primeira para texto e limites de posição; por isso subcontava palavras, caracteres, parágrafos e linhas. Agora reúne o conteúdo de todas as faixas e testa a interseção das linhas projetadas com cada faixa, sem incluir células intermediárias não selecionadas.

Referência verificada no Microsoft Word local com `Alfa/Beta; Gama/Delta`: selecionar a primeira linha e abrir Contar Palavras resulta em **1 página, 2 palavras, 8 caracteres com/sem espaços, 2 parágrafos e 2 linhas**. O Quill apresentou os mesmos valores. Selecionar a primeira coluna também apresentou 2 palavras, 8 caracteres, 2 parágrafos e 2 linhas; Beta não entrou na contagem entre Alfa e Gama.

![Contagem da linha no Word](screenshots/ux-2026-12-02/word-contagem-linha.png)

![Contagem da linha no Quill](screenshots/ux-2026-12-02/contagem-linha-duas-celulas.png)

### UX-159 — barra de status mostrava a primeira célula: corrigido conforme referência observada

A observação direta refinou a pendência da rodada 64: com a **linha estruturalmente selecionada**, o Word manteve **4 palavras** na barra e mostrou **2 palavras** no diálogo. Portanto a barra do Quill agora mantém o total do documento em seleções de células, em vez de exibir a primeira célula ou substituir esse total pela soma da seleção. O comportamento das seleções comuns de texto e de caixas não foi alterado nesta rodada.

### Validação e limites

**163 testes em Chrome passaram**, incluindo as três suítes de UI/view/editor; análise estática sem problemas. Logs: `/tmp/dq65_focus.log`, `/tmp/dq65_browser.log` e `/tmp/dq65_analyze.log`. As alterações ficaram na contagem da UI; as 714 regressões VM aprovadas na rodada 64 não foram repetidas.

Regressão Chrome nova cobre a linha, uma coluna com faixas descontínuas, tabela inteira, valores do diálogo e total da barra, além de confirmar que abrir/fechar o diálogo não modifica o documento. Testes manuais foram feitos no Word e no navegador em documentos temporários, encerrados após a verificação.

Esta correção não resolve as pendências estruturais de mesclagem vertical e colagem matricial da rodada 64. Estatísticas de continuações de mesclagens, tabelas aninhadas, idiomas sem separadores de palavras e notas de rodapé/fim ainda exigem comparação específica. O diálogo do Word observado oferece incluir notas de rodapé/fim; o Quill ainda oferece apenas caixas de texto, outra diferença pendente.

## Rodada 66 — colagem estrutural de tabelas e foco

### UX-160 — colar uma coluna criava conteúdo aninhado indevido: corrigido para matrizes simples de mesmo tamanho

Referência no Microsoft Word local: selecionar a primeira coluna de `Alfa/Beta; Gama/Delta` e colar uma tabela HTML de duas linhas e uma coluna (`Um; Dois`) preenche as células de destino. Beta e Delta permanecem na coluna vizinha. O negrito de Um é mantido. No Quill anterior, a primeira célula passou a mostrar símbolos de objetos e a segunda ficou vazia: o caminho genérico inseria uma tabela dentro da primeira célula e esvaziava as demais.

A colagem agora distribui os conteúdos por linha/coluna quando a seleção estrutural e a tabela recebida são matrizes simples de mesmas dimensões. O conteúdo de parágrafos e runs viaja com a formatação; a grade, dimensões e bordas do destino são preservadas. O mesmo caminho atende clipboard nativo e botão Colar.

No navegador, confirmei `Um/Beta; Dois/Delta`, um único elemento de tabela e quatro células. Também copiei a coluna preenchida pelo botão Copiar, selecionei a vizinha e colei pelo botão: resultado `Um/Um; Dois/Dois`.

![Referência de colagem de coluna no Word](screenshots/ux-2026-12-02/word-colagem-coluna.png)

![Colagem distribuída no Quill](screenshots/ux-2026-12-02/colagem-coluna-corrigida.png)

### UX-161 — linha colada sobre seleção de linha deve inserir antes: corrigido para grades simples compatíveis

A comparação corrigiu uma suposição inicial: no Word, selecionar uma linha completa e colar outra linha **insere antes** da linha selecionada, sem apagar a anterior. Esse comportamento agora existe no Quill quando as quantidades de colunas coincidem. As linhas inseridas ficam selecionadas e desfazer remove somente a inserção.

Teste manual: colar `Novo/Par` antes de `Um/Beta; Dois/Delta` produziu três linhas `Novo/Par; Um/Beta; Dois/Delta`. Cmd+Z restaurou as duas linhas anteriores.

![Linha inserida antes da seleção](screenshots/ux-2026-12-02/colagem-linha-inserida.png)

### UX-162 — seleção estrutural após reprojeção perdia foco e histórico: corrigido

O teste manual da primeira implementação mostrou Cmd+Z sem efeito imediatamente após colar. Os limites de conteúdo de uma célula ficam fora dos nós de texto projetados; restaurar o Range nesses limites não recuperava o foco. A seleção nativa agora usa os extremos textuais da primeira célula, enquanto a seleção retangular continua representada pelas sobreposições. Não foi necessário clicar no documento entre colar, desfazer e refazer para a sequência final funcionar.

O histórico também convertia `CellSelection` num marcador de seleção textual. Foi adicionado marcador próprio de células para restaurar a estrutura e acompanhar mapeamentos de posições; se as células deixam de existir, ele resolve para uma seleção válida próxima. O ensaio final confirmou duas células destacadas antes e depois de desfazer/refazer a colagem.

### Validação e limites

**896 testes passaram: 732 VM e 164 Chrome.** Análise estática sem problemas. A validação incluiu UI, view, clipboard, extensões, mapeamento DOM, estado, histórico e codecs. Logs: `/tmp/dq66_table.log`, `/tmp/dq66_focus.log`, `/tmp/dq66_units.log`, `/tmp/dq66_browser.log` e `/tmp/dq66_analyze.log`.

Cinco regressões VM novas cobrem inserção de várias linhas, distribuição de coluna com célula vazia, retângulo interior com textos de comprimentos diferentes, preservação do caminho de célula única e mapeamento do marcador de seleção após edição/exclusão. A regressão Chrome verifica clipboard real por eventos, negrito, ausência de tabela aninhada, número de células, inserção de linha, desfazer/refazer e restauração de `CellSelection`. Testes manuais usaram teclado real e botões da faixa; o documento temporário do Word e a aba isolada foram encerrados.

**Pendências:** tamanhos incompatíveis, repetição de matriz menor numa seleção maior, texto com tabulações, mesclagens de origem/destino e transferência de bordas/sombreamento por opções de colagem ainda exigem implementação e comparação. A distribuição desta rodada não cobre esses casos. No Word, colar uma tabela sobre uma única célula estruturalmente selecionada de fato cria uma tabela aninhada; esse caminho foi preservado, mas sua projeção e edição no Quill ainda não têm paridade. O comportamento de um retângulo interior foi coberto por regressão do modelo, sem comparação manual independente no Word nesta rodada.

## Rodada 67 — texto, tabulações e repetição nas células selecionadas

### UX-163 — texto simples limpava as demais células selecionadas: corrigido

No Word local, selecionei a primeira coluna de `Alfa/Beta; Gama/Delta` e colei `Comum`: as duas células selecionadas receberam Comum, enquanto Beta e Delta permaneceram intactas. No Quill antes da correção, o resultado era `Comum/Beta; vazio/Delta`.

A operação agora interpreta texto sobre uma seleção estrutural de várias células como conteúdo a distribuir. Um único valor é repetido em cada célula. Os nós e marcas do texto são preservados durante a separação. Seleções de texto comuns e destino de célula única continuam no caminho de colagem anterior.

### UX-164 — parágrafos e tabulações não eram distribuídos pela grade: corrigido nos casos testados

No Word, colar `Um\nDois` sobre a coluna selecionada produz Um na primeira célula e Dois na segunda. Selecionar a tabela inteira e colar `A\tB\nC\tD` preenche a grade 2×2. O Quill passou a reproduzir ambos: parágrafos definem linhas e tabulações definem colunas. Quebras de linha internas (`hardBreak`) continuam dentro da célula.

Texto sobre uma linha inteira preenche suas células; não usa a inserção de linhas reservada à colagem de uma tabela com largura compatível, implementada na rodada 66. Os testes verificam essa distinção.

![Texto tabulado distribuído no Word](screenshots/ux-2026-12-02/word-colagem-texto-tabulado.png)

![Texto tabulado distribuído no Quill](screenshots/ux-2026-12-02/colagem-texto-tabulado.png)

### UX-165 — tabela menor que a seleção não preenchia as células: corrigido para repetição exata

Comparei uma tabela HTML de uma célula contendo **Único** com negrito, colada sobre a coluna de duas células selecionadas: o Word repetiu o valor nas duas células. O Quill agora faz o mesmo, mantendo o negrito. A implementação também permite repetir uma matriz menor quando suas dimensões dividem exatamente as dimensões da seleção; a comparação manual desta rodada cobriu a matriz 1×1.

### Validação e limites

**900 testes passaram: 735 VM e 165 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq67_table.log`, `/tmp/dq67_focus.log`, `/tmp/dq67_units.log`, `/tmp/dq67_browser.log` e `/tmp/dq67_analyze.log`.

Três novas regressões VM verificam repetição de valor, parágrafos/tabulações com marcas e células vazias, e preenchimento de linha sem inserção estrutural. Uma regressão Chrome cobre texto simples, dois parágrafos, tabela 1×1, tabulações, negrito, desfazer/refazer e preservação das células vizinhas. Os quatro casos também foram exercitados com entrada real no navegador e comparados com o Word. Documentos temporários foram fechados após o teste.

Permanecem pendentes dimensões não divisíveis, origem maior que o destino, tratamento de delimitadores finais vindos de planilhas, células mescladas, bordas/sombreamento de origem e projeção/edição de tabelas aninhadas. A seleção/caret após cada modalidade de colagem ainda precisa de comparação completa: o Quill mantém a seleção estrutural para permitir operações seguintes; a referência do Word mostrou cursor textual em alguns casos. A repetição de matrizes maiores que 1×1 ainda não foi comparada manualmente nesta rodada. Não se declara paridade de todas as modalidades de colagem.

## Rodada 68 — origem maior e repetição parcial na colagem

### UX-166 — dimensões não divisíveis voltavam à colagem genérica: corrigido para preenchimento de células simples

No Word local, colei uma tabela de três linhas (`Um; Dois; Três`) sobre duas células selecionadas de uma coluna. O Word preencheu apenas Um e Dois, preservando a outra coluna e sem acrescentar linhas. Em outra prova, uma origem de duas linhas sobre três células selecionadas produziu `Um; Dois; Um`: a repetição não depende de divisibilidade exata.

O Quill exigia dimensões divisíveis; nos outros casos usava o caminho genérico, que podia aninhar a tabela na primeira célula e esvaziar as demais. O preenchimento agora percorre exclusivamente as células selecionadas, repetindo os índices da origem quando ela é menor e ignorando a parte que excede o destino quando ela é maior. Não aumenta a tabela nessa modalidade.

![Repetição parcial no Word](screenshots/ux-2026-12-02/word-colagem-repeticao-parcial.png)

![Repetição parcial no Quill](screenshots/ux-2026-12-02/colagem-repeticao-parcial.png)

### UX-167 — quebra final fazia texto se acumular na primeira célula: corrigido no cenário comparado

Colei `Um\nDois\n` sobre uma coluna de duas células. No Word, o resultado foi Um/Dois. No Quill anterior, a primeira célula recebeu os dois parágrafos e a segunda ficou vazia. A quebra final cria um item adicional no recorte; o tratamento de dimensões maiores agora limita o preenchimento à seleção, preservando a semântica dos dados sem remover globalmente parágrafos vazios. A regressão também usa CRLF (`Um\r\nDois\r\n`).

### Comparação inconclusiva e recuperação do Word

Ao testar uma linha de três colunas sobre uma linha selecionada de duas colunas, o Microsoft Word encerrou inesperadamente e exibiu seu Relatório de Erros. Não foi possível verificar o resultado desse caso; ele não é usado como evidência de comportamento esperado. Reiniciei pelo próprio aviso, e o Word recuperou `Documento1 - Recuperado`, com o texto original `alfa beta`, deixado aberto. A falha ocorreu no documento temporário `Documento23`; não foram feitas alterações no documento original.

A inserção estrutural de linhas com grade de colunas incompatível permanece pendente e não foi generalizada nesta rodada. Nenhuma equivalência com esse cenário inconclusivo é declarada.

### Validação e limites

**903 testes passaram: 737 VM e 166 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq68_table.log`, `/tmp/dq68_focus.log`, `/tmp/dq68_units.log`, `/tmp/dq68_browser.log` e `/tmp/dq68_analyze.log`.

Duas novas regressões VM cobrem origem maior e repetição parcial; a regressão Chrome exercita ambos, a quebra final CRLF, preservação de células fora do retângulo, desfazer e refazer. No navegador, verifiquei três valores sobre duas células e dois valores sobre três células, incluindo desfazer sem remover a linha criada antes da colagem. A aba isolada foi encerrada.

Permanecem pendentes células mescladas, inserção de linhas com grade incompatível, repetição horizontal comparada manualmente, integração completa com dados de planilhas e equivalência do caret após todas as modalidades de colagem. O tratamento desta rodada não resolve a projeção/edição de tabelas aninhadas.

## Rodada 69 — tabelas aninhadas visíveis e editáveis (03/12/2026)

### UX-168 — tabela dentro de célula aparecia como caracteres substitutos

A colagem já preservava o modelo da tabela interna, mas o compositor passava esse nó pelo quebrador de linhas de parágrafo. As células internas acabavam projetadas como objetos substitutos, sem grade editável. O `PageGraph` agora compõe tabelas recursivamente, usando a largura interna da célula, suas margens e o espaço ocupado pelos parágrafos anteriores e posteriores. DOM e PDF percorrem essa estrutura; as posições internas entram no mapa de páginas e acompanham os deslocamentos do documento. O parágrafo obrigatório após uma tabela não é mais eliminado visualmente pela regra de colapso de parágrafos finais vazios.

No Word para macOS, colei uma tabela HTML externa de uma linha e duas colunas, com os parágrafos `Antes`/`Depois` e uma tabela interna 2×2 à esquerda, além de `Vizinha` à direita. O Word apresentou a hierarquia e sete palavras. Repeti o cenário no editor: as seis células apareceram, editei `Um` para `Um editado`, naveguei com Tab até `Dois` e verifiquei Cmd+Z/Cmd+Shift+Z. Selecionar e copiar a linha interna produziu `Um editado\tDois`, sem incluir `Antes`, `Depois` ou `Vizinha`.

![Tabela aninhada no Word](screenshots/ux-2026-12-02/word-tabela-aninhada.png)
![Tabela aninhada editável no editor](screenshots/ux-2026-12-02/tabela-aninhada-editavel.png)

### UX-169 — régua e propriedades ignoravam a grade interna

As consultas de geometria agora percorrem as tabelas internas e somam o deslocamento da célula externa ao posicionar as divisas horizontais. Os marcadores de altura usam as duas linhas internas. A largura inicial do arrasto da primeira coluna desconta a origem da tabela; antes, o deslocamento de uma tabela dentro da segunda célula externa seria incorporado à largura da coluna. Uma regressão específica verifica o arrasto de 800 para 1.100 twips, preservando a outra coluna e a grade externa.

### UX-170 — estatísticas e PDF omitiam linhas da tabela interna

A contagem de linhas e páginas da seleção agora percorre as tabelas internas. O diálogo mostrou sete linhas e sete parágrafos no cenário, e oito palavras após acrescentar `editado`. O teste Chrome confirma duas linhas ao selecionar a linha interna. A exportação DOCX, reimportada pelo codec e aberta novamente no editor, manteve duas tabelas e o texto editado. O teste PDF lê de volta os sete textos e compara os caminhos síncrono e assíncrono; não foi realizada inspeção visual do PDF nesta rodada.

### Validação e limites

**1.099 testes distintos passaram: 932 VM e 167 Chrome.** A execução ampla VM incluiu toda a pasta de layout (930 testes naquele momento); depois passaram as duas regressões adicionais de paginação e arrasto, junto das respectivas suítes focadas. Análise estática sem problemas. Logs: `/tmp/dq69_units.log`, `/tmp/dq69_nested.log`, `/tmp/dq69_ruler.log`, `/tmp/dq69_focus.log`, `/tmp/dq69_browser.log` e `/tmp/dq69_analyze.log`.

A linha externa que contém tabela interna é mantida inteira na paginação, evitando perder o conteúdo durante a divisão de linhas. A regressão verifica sua transferência para a página seguinte e o mapeamento do texto interno nessa página. **Continua pendente dividir uma tabela aninhada longa entre páginas**, sobretudo quando uma única linha externa excede a área útil. Também permanecem pendentes equivalência de AutoAjuste ao conteúdo (o Word deixa o HTML sem largura mais estreito), redistribuição de larguras quando a grade interna já ocupa toda a célula e os demais cenários de mesclagem/colagem registrados nas rodadas anteriores. O arrasto manual confirmou alteração da coluna interna, mas a recomposição ainda reduz proporcionalmente a grade ao ultrapassar a largura disponível; não é declarada equivalência desse gesto com o Word.

O documento temporário `Documento2` do Word foi descartado; `Documento1 - Recuperado` permaneceu intacto. A aba isolada de teste do navegador foi encerrada.

## Rodada 70 — larguras no contexto da tabela e colagem assimétrica (03/12/2026)

### UX-171 — AutoAjuste usava a página em vez da célula externa

No Word para macOS, colei uma tabela externa de 500 px, com colunas de 180/320 px, e uma tabela interna de 240 px. O controle de coluna da régua alterou a largura interna; em seguida, **AutoAjuste de Janela** expandiu a tabela interna até a célula externa, preservando a tabela externa. A tentativa inicial de arrasto pelo desktop retornou erro de acessibilidade, sem mudança de estado; a comparação de largura foi feita pelo valor acessível do próprio marcador, e não é apresentada como verificação do gesto de arrastar.

O editor agora consulta a área disponível no `PageGraph`: conteúdo da célula externa para tabelas aninhadas, largura da coluna da seção para tabelas do corpo. Não utiliza mais indiscriminadamente a largura útil da página. No navegador, a tabela interna passou de 240 para 312 px, dentro de uma célula de 320 px com 4 px de margem em cada lado. As colunas externas permaneceram em 180/320 px. Cmd+Z restaurou 240 px; Cmd+Shift+Z reaplicou 312 px.

![AutoAjuste no Word](screenshots/ux-2026-12-02/word-autoajuste-tabela-interna.png)
![AutoAjuste contextual no editor](screenshots/ux-2026-12-02/autoajuste-tabela-interna.png)

### UX-172 — controles do cabeçalho consultavam medidas do corpo

AutoAjuste, spinner de largura, Propriedades da Tabela e distribuição de linhas consultam agora a projeção da região ativa. Os testes Chrome repetem o cenário no corpo e no cabeçalho: largura inicial de 800 twips, AutoAjuste de duas colunas para 1.293/2.587 twips dentro de uma célula de 4.000 twips, distribuição para 1.940/1.940 e preservação da tabela externa. No cenário de cabeçalho, o corpo não muda. A exportação DOCX contém as medidas da região correspondente.

**Distribuir colunas** também usa a largura efetivamente projetada. Isso evita gravar de volta uma grade maior que a célula externa quando o compositor a havia reduzido para caber. Uma regressão parte de uma grade declarada de 40.000 twips, confirma a largura projetada e verifica que distribuir grava exatamente esse total visível, sem redimensionar a tabela.

### UX-173 — colagem ignorava larguras declaradas em td/th

O HTML da comparação expôs outro defeito: apesar de declarar 180 e 320 px nas células, a tabela externa era colada com duas colunas de 250 px. O importador usava apenas `colgroup` ou dividia a largura total igualmente.

A importação agora considera larguras absolutas de células, percentuais quando há largura absoluta da tabela, células mescladas e posições ocupadas por `rowspan`. Medidas explícitas de `col`/`colgroup` têm precedência. O teste visual confirmou 180/320 px na tabela externa e 120/120 px na interna, antes do AutoAjuste. Testes adicionais verificam 80/160 px aninhados, unidades em pontos, preenchimento da coluna sem largura com a sobra, `colspan`/`rowspan`, precedência de `colgroup` e cópia HTML de ida e volta.

### Validação e limites

**1.106 testes distintos passaram: 937 VM e 169 Chrome.** A suíte ampla executou 936 testes VM; a regressão adicional de distribuição foi validada na suíte de propriedades (21 testes). Análise estática sem problemas. Logs: `/tmp/dq70_tables.log`, `/tmp/dq70_properties.log`, `/tmp/dq70_focus.log`, `/tmp/dq70_units.log`, `/tmp/dq70_browser.log` e `/tmp/dq70_analyze.log`.

Permanecem pendentes AutoAjuste **ao Conteúdo**, a atualização automática de larguras proporcionais após mudanças de página/célula e a negociação de largura mínima entre tabelas aninhadas. Na referência, ampliar a coluna interna além do espaço disponível fez o Word redistribuir também as colunas externas; o editor ainda reduz a grade interna para caber. Essa diferença não foi resolvida nesta rodada. Percentuais sem uma largura absoluta de referência, grades incompletas sem largura total e restrições conflitantes de HTML não estão cobertos como equivalência completa com o algoritmo do Word. A paginação de tabelas aninhadas longas continua pendente conforme a rodada 69.

O documento temporário `Documento3` do Word foi descartado; o documento recuperado original permaneceu intacto. A aba isolada do navegador foi encerrada.

## Rodada 71 — AutoAjuste ao Conteúdo funcional e contínuo (03/12/2026)

### UX-174 — comando permanecia desabilitado

No Word para macOS, colei uma tabela de 500 px com `A`/`B` na primeira coluna e `Texto de exemplo`/`Outra frase` na segunda. **AutoAjuste de Conteúdo** compactou a tabela e manteve a segunda coluna mais larga. Depois de acrescentar `palavra maior` à primeira célula, a primeira coluna cresceu sem reaplicar o comando.

O item **AutoAjuste ao Conteúdo** foi habilitado. O compositor calcula as larguras naturais das linhas e das palavras com as fontes e tamanhos resolvidos, acrescentando margens internas e recuos. Células mescladas impõem uma largura sobre o conjunto de colunas que ocupam. Quando o conteúdo excede a área disponível, a grade usa o espaço entre as medidas mínimas e preferidas, e o texto quebra dentro das células. O cálculo participa da composição normal e dos caches existentes: digitar recompõe a grade, sem uma segunda medição de texto na interface.

No navegador, a tabela de 500 px compactou para cerca de 154 px, com primeira coluna de 18,66 px e segunda de 135,19 px. Acrescentar `palavra maior` ampliou a primeira coluna para cerca de 120,06 px. Os dois aplicativos usaram fontes diferentes na colagem (Times New Roman no Word e Arial no exemplo); esses números não constituem uma comparação de igualdade de métricas entre eles.

![AutoAjuste contínuo no Word](screenshots/ux-2026-12-02/word-autoajuste-conteudo.png)
![AutoAjuste contínuo no editor](screenshots/ux-2026-12-02/autoajuste-conteudo-dinamico.png)

### UX-175 — modo persistente, largura fixa e diálogo de propriedades

O modo é representado por propriedades OOXML já suportadas pelo codec: `w:tblLayout=autofit` e largura preferida automática. Exportar/reimportar DOCX mantém o ajuste dinâmico. As regressões Chrome cobrem tabela no corpo e tabela aninhada, incluindo as larguras depois da reabertura e a preservação da grade externa.

**Largura Fixa da Coluna**, largura explícita pela régua/spinner e distribuição da grade congelam as medidas projetadas, encerrando o modo ao conteúdo. A alteração de largura em Propriedades da Tabela também usa a grade projetada, preservando as demais colunas. Confirmar o diálogo sem alterar a largura não desliga o AutoAjuste.

Verificação manual no navegador: Cmd+Z desfez somente a digitação; o segundo Cmd+Z desfez o AutoAjuste, restaurando a tabela de 500 px. Cmd+Shift+Z refez as duas operações. Depois de escolher Largura Fixa, acrescentar `com mais texto` produziu uma segunda linha, mantendo a primeira coluna em aproximadamente 120,06 px.

### Validação e limites

**1.112 testes distintos passaram: 941 VM e 171 Chrome.** A execução ampla VM passou com 940 testes; a regressão adicional de largura explícita foi validada junto da suíte de propriedades (25 testes). A suíte Chrome completa passou; após o ajuste do diálogo, as duas regressões de AutoAjuste passaram novamente. Análise estática sem problemas. Logs: `/tmp/dq71_tables.log`, `/tmp/dq71_properties.log`, `/tmp/dq71_units.log`, `/tmp/dq71_focus.log`, `/tmp/dq71_browser.log` e `/tmp/dq71_analyze.log`.

Além do teste manual, as regressões verificam crescimento após edição, congelamento de largura, quebra sob área limitada, fonte de 10 versus 24 pontos e célula abrangendo duas colunas. O PDF consome o mesmo grafo; não foi realizada inspeção visual específica de PDF nesta rodada.

A habilitação do comando resolve a ausência registrada nas rodadas anteriores. **Não comprova equivalência integral do algoritmo de AutoAjuste do Word.** Continuam pendentes a negociação da largura mínima com tabelas externas, ajustes automáticos de importação sem um modo explícito, combinações complexas de percentuais e restrições conflitantes, objetos flutuantes, comparação do encolhimento após exclusão de texto e paginação de tabelas aninhadas longas. A tabela interna mantém suas próprias regras de largura quando a tabela externa é ajustada; ainda não existe uma negociação conjunta completa entre níveis.

O documento temporário `Documento4` do Word foi descartado, sem alterar o documento recuperado original. A aba isolada do navegador foi encerrada.

## Rodada 72 — AutoAjuste à Janela acompanha a página e a célula externa (03/12/2026)

### UX-176 — exclusão de texto após AutoAjuste ao Conteúdo

Comparado em um documento descartável do Word para macOS, com tabela de duas colunas e Arial 12. Após AutoAjuste de Conteúdo, excluir ` palavra maior` de `A palavra maior` reduziu a primeira coluna de aproximadamente 3,15 cm para 0,47 cm; a segunda coluna manteve sua largura. O editor também encolheu a primeira coluna, de 120,06 px para 18,66 px, mantendo a segunda em 135,19 px. Isso confirma o comportamento de redução contínua já implementado na rodada 71, agora coberto por regressão de exclusão. As medidas absolutas não comprovam igualdade de métricas entre os aplicativos.

![Word após excluir texto](screenshots/ux-2026-12-02/word-autoajuste-exclusao.png)
![Editor após excluir texto](screenshots/ux-2026-12-02/autoajuste-exclusao.png)

### UX-177 — AutoAjuste à Janela virava uma largura fixa

**Reprodução:** aplicar AutoAjuste à Janela em retrato e mudar a orientação para paisagem. No Word, a tabela se amplia até a nova margem direita. No editor antes da correção, continuava com 642,52 px, apesar do aumento da página.

O comando agora grava largura preferida de 100% (`w:tblW` percentual, valor 5000), e o compositor recalcula a grade proporcionalmente à área disponível. Isso também permite interpretar larguras percentuais importadas, como 50%. A mesma regra usa a largura interna da célula externa nas tabelas aninhadas. O menu segue a ordem observada no Word: Conteúdo, Janela, Largura Fixa.

**Verificação manual após a correção:** a tabela passou de 642,52 px para 971,33 px ao mudar para paisagem. Cmd+Z voltou a 642,52 px; Cmd+Shift+Z restabeleceu 971,33 px. As regressões Chrome verificam alteração da página e da célula externa, retorno à geometria anterior, desfazer/refazer do comando, exportação/reabertura DOCX e congelamento posterior com Largura Fixa. Ajustes explícitos de coluna usam as medidas atualmente projetadas e encerram o modo percentual.

![Word em paisagem após AutoAjuste de Janela](screenshots/ux-2026-12-02/word-autoajuste-janela-paisagem.png)
![Editor em paisagem após AutoAjuste à Janela](screenshots/ux-2026-12-02/autoajuste-janela-paisagem.png)

### UX-178 — margens internas mudavam na reabertura DOCX

A regressão de tabela aninhada revelou uma perda de geometria: a tabela interna media 392 px antes da exportação e 385,59 px depois. Tabelas Quill sem propriedades Word usam 60 twips de margem interna em cada lado, mas o exportador omitia essas margens; na reabertura, passavam a valer os padrões Word de 108 twips nas laterais e zero acima/abaixo.

A exportação agora explicita as margens de 60 twips apenas para tabelas sem propriedades Word. Propriedades importadas continuam preservadas. A tabela interna reaberta manteve sua largura no teste Chrome. A fixture de preservação XML foi adaptada para substituir o novo `tblPr` explícito, mantendo suas verificações de ordem, ranges e propriedades da tabela.

### Validação e limites

**1.116 testes distintos passaram: 943 VM e 173 Chrome.** Na execução ampla VM, 942 passaram e uma fixture que esperava `tblPr` vazio falhou; após adaptar a fixture à exportação explícita de margens, os 84 testes do codec passaram. A suíte Chrome completa passou. Análise estática sem problemas. Logs: `/tmp/dq72_units.log`, `/tmp/dq72_codec.log`, `/tmp/dq72_browser.log` e `/tmp/dq72_analyze.log`.

A largura percentual acompanha a geometria disponível; a negociação de larguras mínimas e preferidas entre células no modo Janela ainda não reproduz integralmente o algoritmo do Word. Percentuais acima de 100% continuam limitados à área disponível, seguindo a restrição existente do compositor. Permanecem pendentes percentuais conflitantes, objetos flutuantes, paginação de tabelas aninhadas longas e negociação conjunta de AutoAjuste entre níveis. Não foi feita inspeção visual de PDF nesta rodada.

O documento temporário `Documento5` foi descartado no Word, preservando `Documento1 - Recuperado`. A aba de teste isolada do editor foi encerrada.

## Rodada 73 — paginação de tabelas aninhadas longas (03/12/2026)

### UX-179 — tabela interna ultrapassava a folha sem continuar na próxima

**Reprodução manual:** uma tabela externa de uma linha e duas células, contendo uma tabela interna de 65 linhas, com parágrafos antes e depois e texto na célula vizinha. O Word para macOS distribuiu o documento em duas páginas; a linha interna 37 iniciou a segunda página. Antes da correção, o editor mostrava uma única página, contendo a tabela inteira para além da folha.

A fragmentação deixou de rejeitar toda linha que contenha tabelas internas. O compositor agora procura uma fronteira válida em todos os níveis: não corta linhas de texto, respeita controle de viúvas/órfãs, `cantSplit` e grupos com mesclagem vertical. Uma linha interna longa também pode continuar na página seguinte. Os fragmentos mantêm identidades e posições do documento, suas coordenadas relativas e a continuidade das células externas. Parágrafos antes/depois e conteúdo das células vizinhas são distribuídos sem repetição.

**Verificação manual após a correção:** duas páginas no editor, também com a linha interna 37 iniciando a segunda folha. A linha 55 foi editada para `Editado Linha interna 55`, houve quebra visual de linha dentro da célula e Cmd+Z restaurou o texto. Uma nova edição e cópia do documento confirmaram 336 palavras e uma única ocorrência das linhas verificadas (335 palavras antes da edição). A igualdade da fronteira neste exemplo não comprova igualdade de métricas para todos os documentos; o Word usou sua tipografia de colagem e o editor usou Arial.

![Continuação no Word](screenshots/ux-2026-12-02/word-tabela-interna-paginada.png)
![Continuação no editor](screenshots/ux-2026-12-02/tabela-interna-paginada.png)
![Edição na segunda página](screenshots/ux-2026-12-02/tabela-interna-paginada-editavel.png)

### UX-180 — posições e controles podiam apontar para a página errada

As posições eram acumuladas na ordem de visita às páginas, que difere da ordem do documento quando uma célula continua e sua vizinha termina na primeira página. A busca binária podia associar o texto da vizinha à última página. O mapa agora mantém as entradas ordenadas por posição do documento, com prioridade para a continuação em posições coincidentes.

A consulta de geometria contextual também passa a escolher primeiro a página do cursor e depois a tabela mais interna. Todos os fragmentos mantêm o intervalo completo da tabela no modelo; usar apenas esse intervalo fazia a consulta retornar sempre o primeiro fragmento. As regressões verificam a página de cada bloco projetado e a presença do bloco no fragmento contextual escolhido.

### Validação e limites

**1.123 testes distintos passaram: 948 VM e 175 Chrome.** A execução ampla VM teve 947 aprovações e um erro na nova fixture, que tentava criar um nó de texto vazio. Corrigida a construção do parágrafo vazio, os 10 testes de tabelas aninhadas passaram. A suíte Chrome completa passou. Análise estática sem problemas. Logs: `/tmp/dq73_units.log`, `/tmp/dq73_nested.log`, `/tmp/dq73_browser.log` e `/tmp/dq73_analyze.log`.

Os testes verificam tabelas com um e três níveis de aninhamento; ausência de perda/duplicação de texto; limites verticais de todas as projeções; linha interna longa; linha indivisível; grupo com mesclagem vertical; edição, desfazer e reabertura DOCX no navegador. O PDF foi validado por extração de texto e igualdade das saídas síncrona/assíncrona, sem inspeção visual específica de PDF nesta rodada.

Ficam pendentes a comparação de cabeçalhos repetidos em tabelas internas, quebras manuais dentro desses conteúdos, grupos indivisíveis maiores que uma página e combinações com objetos flutuantes. A restrição anterior de manter **toda** tabela aninhada atômica foi removida; as restrições explícitas de indivisibilidade continuam respeitadas.

O documento temporário `Documento6` foi descartado no Word. A aba isolada de teste foi encerrada.

## Rodada 74 — Dividir Tabela e histórico de edição (03/12/2026)

### UX-181 — faltava Dividir Tabela na faixa contextual

A aba **Tabela Layout → Mesclar** agora inclui **Dividir Tabela**. O comando separa antes da primeira linha da seleção, cria um parágrafo entre as tabelas e posiciona o cursor nesse parágrafo. Quando a seleção está na primeira linha, insere somente um parágrafo antes da tabela. As linhas e larguras são preservadas; a nova tabela recebe identidade própria. Em tabelas aninhadas, a operação atua na tabela interna, mantendo a célula e a tabela externas.

Comparei com o Word para macOS em documentos temporários: tabela de três linhas dividida antes de “Gama”; comando na primeira linha; divisão atravessando uma célula com mesclagem vertical. Neste último caso, o texto permanece na metade superior e a metade inferior começa vazia. A implementação trata tanto `rowspan` com posições omitidas quanto continuações OOXML `vMerge`, que passam a iniciar a mesclagem na tabela inferior.

![Word: divisão antes da segunda linha](screenshots/ux-2026-12-02/word-dividir-tabela.png)
![Word: divisão atravessando mesclagem vertical](screenshots/ux-2026-12-02/word-dividir-tabela-mesclada.png)
![Editor: duas tabelas e cursor no parágrafo separador](screenshots/ux-2026-12-02/dividir-tabela.png)

### UX-182 — digitação imediata se agrupava com a divisão no histórico

O primeiro teste manual encontrou um agrupamento indevido: dividir e digitar “Separador” eram desfeitos juntos. O comando agora fecha o grupo do histórico depois de os plugins documentais concluírem a operação. No reteste, o primeiro Cmd+Z removeu somente a digitação, o segundo restaurou a tabela original e Cmd+Shift+Z reaplicou a divisão. O foco voltou ao editor e a faixa mudou para Página Inicial ao sair da tabela, como na referência observada.

### Validação

**1.132 testes passaram: 955 VM e 177 Chrome.** Análise estática sem problemas. As execuções amplas finais passaram integralmente; a regressão nova de navegador detectou e confirmou a correção do agrupamento de histórico durante o desenvolvimento.

Sete testes novos de modelo cobrem conteúdo, larguras, formatação, primeira linha, seleção retangular invertida, tabela aninhada, mesclagem vertical nas duas representações e operação fora de tabela. Dois testes novos em Chrome exercitam o botão, foco, digitação, desfazer/refazer, exportação e reabertura DOCX de tabelas simples e aninhadas, incluindo negrito e sombreamento aplicado no editor. Logs: `/tmp/dq74_units.log`, `/tmp/dq74_browser.log`, `/tmp/dq74_analyze.log` e `/tmp/dq74_split_browser.log`.

Os documentos temporários `Documento7` e `Documento8` foram descartados no Word. As abas isoladas do editor foram encerradas. O comentário obsoleto que dizia que AutoAjuste ao Conteúdo estava desabilitado também foi atualizado.

### UX-183 — pendência encontrada: sombreamento de célula colada de HTML

A fixture com `<td style="background-color: yellow">` perdeu o sombreamento na primeira exportação/reimportação DOCX, antes de executar Dividir Tabela. O importador HTML grava `cell.backgroundColor`, mas esse caminho não preenche `word.shading`, usado pelo codec. Esta pendência foi corrigida na rodada 75, abaixo. Na rodada 74, para testar a preservação pela divisão sem mascarar essa diferença, a regressão aplica o sombreamento pelo comando do editor antes da primeira exportação e confirma sua preservação na segunda.

Ainda não foram validados todos os estilos condicionais de tabela, extensões OOXML desconhecidas, cabeçalhos repetidos ou exportação das combinações de mesclagens divididas. O teste das mesclagens nesta rodada cobre a operação no modelo e a comparação visual com o Word; não certifica todas essas combinações no DOCX. Atalho específico de Dividir Tabela não foi adicionado sem confirmação na plataforma.

## Rodada 75 — formatação de tabelas coladas e abertura no Word (03/12/2026)

### UX-183 — corrigida a perda de sombreamento no DOCX

O importador HTML agora grava o sombreamento tanto na apresentação da célula quanto nas propriedades OOXML usadas na exportação. Cores opacas por nome CSS, hexadecimal curto/completo e `rgb()` são normalizadas para RGB hexadecimal de seis dígitos. Também são preservados `colspan`/`gridSpan` e alinhamento vertical explícito. As continuações de uma mesclagem vertical recebem a largura horizontal e as propriedades da célula de origem.

A regressão de Dividir Tabela da rodada 74 deixou de aplicar sombreamento pelo comando do editor antes da primeira exportação: agora usa diretamente o HTML colado e continua passando. Uma fixture nova combina mesclagem de duas colunas e duas linhas, fundo amarelo e alinhamento inferior, célula azul com alinhamento central e célula verde com alinhamento superior.

### UX-184 — Word encolhia a tabela exportada e não mostrava suas bordas

O primeiro arquivo desta rodada reabria corretamente no nosso editor, mas ao abri-lo no **Microsoft Word** a tabela de 500 px ficava estreita e sem bordas. A grade `tblGrid` sozinha não fixava a largura no Word. O importador agora grava largura da tabela, layout fixo quando a grade está resolvida, larguras preferenciais das células incluindo mesclagens, margens internas e bordas correspondentes à apresentação já usada pelo editor.

A segunda exportação foi aberta novamente no Word e mostrou a largura esperada, bordas, mesclagens e as três cores. O mesmo arquivo foi reaberto no editor. Essa comparação detectou uma diferença que o ciclo apenas dentro do próprio editor não revelava.

![Referência: HTML colado no Word](screenshots/ux-2026-12-02/word-tabela-html-formatada.png)
![Antes: DOCX perdia largura e bordas no Word](screenshots/ux-2026-12-02/word-html-docx-largura-antes.png)
![Depois: arquivo exportado aberto no Word](screenshots/ux-2026-12-02/word-html-docx-formatado.png)
![Depois: mesmo arquivo reaberto no editor](screenshots/ux-2026-12-02/tabela-html-docx-formatada.png)

### Validação e limites

**1.136 testes passaram: 957 VM e 179 Chrome.** Análise estática sem problemas. Logs finais: `/tmp/dq75_units.log`, `/tmp/dq75_browser.log` e `/tmp/dq75_analyze.log`.

A rodada acrescenta dois testes VM e dois testes Chrome. Os testes verificam cores normalizadas, gridSpan/vMerge, alinhamento, largura, bordas, exportação síncrona e cooperativa, tabelas simples e aninhadas, geometria antes/depois de reabrir, edição, desfazer e segunda exportação. A validação manual usou colagem, Exportar DOCX e Abrir DOCX pela interface, além da abertura dos arquivos gerados no Word. O documento temporário `Documento9` foi descartado; os arquivos de teste abertos no Word foram fechados sem edição; abas de teste encerradas.

Cores com transparência parcial, HSL, cores herdadas da linha/tabela, estilos de borda CSS complexos e a totalidade das regras de dimensionamento HTML ainda precisam de comparação e implementação. Valores transparentes não são convertidos silenciosamente em preenchimento opaco. A apresentação conserva seu valor CSS, mas não há equivalência de transparência de célula certificada no DOCX. Também foi observada uma diferença no atributo legado `bgcolor="#0f0"`: o Word não aplicou essa cor na colagem, enquanto o editor aceita a notação curta; a comparação visual principal usa `style="background-color:#00ff00"`.

## Rodada 76 — Dividir Células com diálogo e grade bidimensional (03/12/2026)

### UX-185 — comando só dividia células já mescladas e inseria tudo na mesma linha

O comando da ribbon e da barra flutuante agora abre **Dividir células**, com número de colunas e de linhas, valores iniciais 2 e 1, OK, Cancelar e a opção de mesclar a seleção antes da divisão. Para uma única célula, essa opção fica desativada, como no Word observado. Enter confirma, Escape cancela, Tab ignora o controle desativado e valores inválidos mantêm o diálogo aberto com uma mensagem.

A operação reconstrói a grade compartilhada: subdividir horizontalmente cria as colunas necessárias e mantém a largura das células das outras linhas por `gridSpan`; subdividir verticalmente cria linhas e prolonga as vizinhas por `vMerge`. Também resolve células com `rowspan` omitido e continuações OOXML. Os parágrafos são distribuídos entre as colunas novas; na divisão somente em linhas, permanecem na primeira célula. Marcas e blocos são preservados, as novas células ficam selecionadas e a operação tem desfazer/refazer atômico.

A comparação foi repetida em um documento temporário limpo no Word: uma divisão 2 × 1 distribuiu os três parágrafos como **Primeiro + Segundo / Terceiro**; uma divisão 1 × 3 manteve os três na primeira célula e a vizinha mesclada sobre as três linhas. As capturas finais de referência substituem as tentativas iniciais em que ações sucessivas dificultavam identificar a quantidade de divisões aplicada.

Na revisão foi protegido também o caso de altura explícita de linha: a altura é repartida proporcionalmente entre os novos segmentos, conservando a soma e a regra de altura, em vez de triplicar a restrição original. Esse caso tem regressão de modelo, mas ainda não foi comparado visualmente com todas as regras de altura do Word.

![Referência: diálogo do Word](screenshots/ux-2026-12-02/word-dividir-celulas-dialogo.png)
![Referência: divisão horizontal única no Word](screenshots/ux-2026-12-02/word-dividir-celulas-colunas.png)
![Referência: divisão vertical única no Word](screenshots/ux-2026-12-02/word-dividir-celulas-linhas.png)
![Editor: diálogo Dividir Células](screenshots/ux-2026-12-02/dividir-celulas-dialogo.png)
![Editor: parágrafos distribuídos em colunas](screenshots/ux-2026-12-02/dividir-celulas-colunas.png)
![Editor: linhas e célula vizinha preservadas](screenshots/ux-2026-12-02/dividir-celulas-linhas.png)
![DOCX gerado pelo editor aberto no Word](screenshots/ux-2026-12-02/word-dividir-celulas-docx.png)

### Validação e limites

**1.146 testes passaram: 965 VM e 181 Chrome.** Análise estática sem problemas. Logs finais: `/tmp/dq76_units.log`, `/tmp/dq76_browser.log` e `/tmp/dq76_analyze.log`.

Oito regressões VM cobrem divisão horizontal/vertical, distribuição de parágrafos, colunas com larguras distintas, `colspan` com `rowspan`, continuações `vMerge`, seleção múltipla com e sem mesclagem prévia, altura explícita, desfazer/refazer, rejeição de quantidades inválidas e exportação cooperativa a partir de DOCX importado. Duas regressões Chrome exercitam o botão, foco, Tab, Cancelar/Escape, validação, Enter, undo/redo e reimportação. A verificação manual usou o diálogo real, desfazer, exportação e abertura do arquivo no Microsoft Word; o DOCX conservou conteúdo, largura e mesclagem vertical da vizinha. O documento temporário `Documento11` foi descartado, o DOCX foi fechado sem edição e a aba de teste encerrada.

A seleção múltipla está coberta no modelo, mas suas combinações com mesclagens irregulares, tabelas aninhadas, alturas exatas, cabeçalhos repetidos e estilos condicionais ainda precisam de comparação específica com o Word. A interface limita cada quantidade a 63; limites máximos específicos do Word para linhas e grades com muitas subdivisões ainda não estão certificados. A distribuição de blocos complexos e tabelas internas entre colunas também exige comparação adicional. Esta rodada não declara paridade completa das operações de tabela.

## Rodada 77 — padrões contextuais de Dividir Células (03/12/2026)

### UX-186 — seleção múltipla usava os mesmos padrões de uma célula única

A comparação direta com o Word mostrou que selecionar duas células da mesma linha propõe **4 colunas × 1 linha**, com “Mesclar células antes de dividir” marcado. Selecionar a tabela 2 × 2 propõe **4 colunas × 2 linhas**. O editor da rodada 76 ainda propunha sempre 2 × 1, alterando o resultado esperado ao confirmar sem editar os campos.

Os valores iniciais agora acompanham a extensão da seleção. Ao desmarcar a mesclagem prévia, o diálogo muda para 2 × 1 por célula; quando a seleção atravessa linhas, o campo de linhas fica desativado. Ao marcar novamente, volta aos padrões da seleção. Isso também foi confirmado depois de digitar manualmente 6 colunas e 4 linhas no Word: a troca de modo descarta esses valores e restaura os padrões, em vez de convertê-los proporcionalmente.

O controle de Tab consulta o estado atual dos campos, para ignorar também campos desativados depois da abertura. Continuações verticais OOXML não são contadas como células lógicas adicionais: selecionar uma única célula mesclada não habilita indevidamente “Mesclar células antes de dividir”.

![Word: duas células propõem quatro colunas](screenshots/ux-2026-12-02/word-dividir-multiplas-dialogo.png)
![Word: resultado da divisão da linha](screenshots/ux-2026-12-02/word-dividir-multiplas-resultado.png)
![Word: seleção 2 × 2 dividida em 4 × 2](screenshots/ux-2026-12-02/word-dividir-retangulo.png)
![Editor: divisão independente desativa linhas](screenshots/ux-2026-12-02/dividir-multiplas-sem-mesclar.png)
![Editor: divisão com mesclagem prévia](screenshots/ux-2026-12-02/dividir-multiplas-resultado.png)
![Editor: divisão independente das células](screenshots/ux-2026-12-02/dividir-multiplas-independente.png)

### Validação e limites

**1.151 testes passaram: 965 VM e 186 Chrome.** Análise estática sem problemas. Logs finais: `/tmp/dq77_units.log`, `/tmp/dq77_browser.log` e `/tmp/dq77_analyze.log`.

Cinco novas regressões Chrome cobrem seleção de linha e de retângulo, ambos os modos, alternância após edição manual de quantidades, habilitação dinâmica, navegação Tab, distribuição do conteúdo, desfazer/refazer, exportação/reimportação de DOCX e identificação de uma célula lógica com continuação vertical. A validação manual no editor repetiu selecionar tabela, abrir diálogo, trocar modos, confirmar e desfazer. O resultado com mesclagem prévia foi comparado visualmente com o Word. Os documentos temporários `Documento12` e `Documento13` foram descartados; a aba local foi encerrada.

A tabela HTML colada no Word tinha larguras automáticas diferentes das calculadas pelo editor; por isso esta rodada certifica os padrões do diálogo e a distribuição estrutural observada, não igualdade de todas as larguras. Permanecem pendentes padrões para seleções com mesclagens irregulares e grades heterogêneas, limites máximos específicos de linhas e colunas, regras de alturas exatas e todas as combinações de conteúdo aninhado. O resultado sem mesclagem prévia tem cobertura no editor e no DOCX, mas a comparação nativa desta rodada concentrou-se nos estados do diálogo e no resultado com mesclagem prévia.

## Rodada 78 — Converter Tabela em Texto (03/12/2026)

### UX-187 — comando de conversão ausente na guia contextual

Adicionado **Converter em Texto** ao grupo Dados de Tabela Layout, usando o ícone vetorial `table-to-text` já existente. O diálogo oferece Marcas de Parágrafo, Tabulações, Vírgulas, Outro caractere e Converter tabelas aninhadas. Tabulações é o padrão; Cancelar/Escape não modifica o documento, Enter confirma e um separador personalizado inválido mantém o diálogo aberto com uma mensagem. Digitar o caractere personalizado seleciona automaticamente “Outro”.

A comparação nativa mostrou que, na instalação portuguesa usada nesta auditoria, a opção rotulada “Vírgulas” produz **ponto e vírgula seguido de espaço** (`; `). O comando acompanha esse resultado observado; outras configurações regionais ainda exigem parametrização. O caractere personalizado aceita um único grafema.

A conversão conserva os blocos internos das células e as marcas dos runs. Por exemplo, a célula com **Alfa** e um segundo parágrafo `Segundo`, seguida da célula `Beta`, vira `Alfa` em um parágrafo e `Segundo\tBeta` no seguinte. Cada linha da tabela termina em uma quebra de parágrafo. O texto resultante fica selecionado, como no Word, e a conversão tem desfazer/refazer atômico.

Com o cursor em uma célula, ou uma única célula selecionada numa tabela com várias colunas, o Word observado converte a tabela inteira. Uma seleção de linhas completas converte apenas essas linhas e mantém as demais como tabela; o editor agora faz o mesmo, inclusive conservando tabelas antes e depois do trecho convertido. Converter uma tabela interna atua na tabela mais profunda que contém a seleção. A opção de tabelas aninhadas transforma seu conteúdo recursivamente ou conserva os blocos de tabela, conforme escolhida.

![Word: opções da conversão](screenshots/ux-2026-12-02/word-converter-tabela-dialogo.png)
![Word: texto convertido com tabulações](screenshots/ux-2026-12-02/word-converter-tabela-texto.png)
![Editor: diálogo de conversão](screenshots/ux-2026-12-02/converter-tabela-dialogo.png)
![Editor: conversão com formatação preservada](screenshots/ux-2026-12-02/converter-tabela-texto.png)
![Editor: conversão apenas da primeira linha](screenshots/ux-2026-12-02/converter-tabela-parcial.png)
![DOCX da conversão parcial aberto no Word](screenshots/ux-2026-12-02/word-converter-tabela-docx.png)

### Validação e limites

**1.164 testes passaram: 974 VM e 190 Chrome.** Análise estática sem problemas. O verificador de ícones confirmou 129 classes, fonte, CSS e atribuição. Logs finais: `/tmp/dq78_units.log`, `/tmp/dq78_browser.log` e `/tmp/dq78_analyze.log`.

Nove regressões VM verificam separadores, parágrafos internos, negrito, seleção resultante, desfazer/refazer, linha intermediária com tabelas antes/depois, célula única, tabelas aninhadas nos dois modos, conversão da tabela interna e DOCX. Quatro regressões Chrome exercitam os quatro modos do diálogo, Cancelar, validação do caractere personalizado, Enter, seleção, histórico e exportação cooperativa/reimportação de um documento inicialmente importado de DOCX. O fluxo manual verificou conversão completa, desfazer, conversão parcial e abertura do arquivo gerado no Word. `Documento14` foi descartado, o DOCX foi fechado sem alterações e a aba local foi encerrada.

Permanece uma diferença de largura para tabelas coladas de HTML sem largura explícita: o editor ocupa a largura disponível, enquanto o Word ajusta a tabela remanescente ao conteúdo. A captura do DOCX evidencia essa diferença, que não foi resolvida por esta conversão. A comparação nativa da opção de tabelas aninhadas, seleções irregulares com mesclagens, objetos flutuantes dentro de células e conversão inversa de texto em tabela continuam pendentes. A preservação de tabelas aninhadas está coberta pelo modelo/DOCX, sem alegar igualdade visual em todas as combinações.

## Rodada 79 — largura automática de tabelas coladas (03/12/2026)

### UX-188 — tabela HTML sem largura ocupava a página inteira no editor

A diferença registrada na rodada 78 foi reproduzida com a mesma tabela 2 × 2 no Word e no editor. No Word, o HTML sem largura explícita ficou compacto; no editor, faltavam propriedades de AutoAjuste no modelo e a grade recebia a largura disponível da página.

O importador agora grava `layout: autofit` e largura `auto` quando não há uma grade absoluta resolvida nem largura percentual válida. O compositor já implementa AutoAjuste ao Conteúdo; assim, a tabela nasce compacta e cresce ou encolhe com a edição. Grades absolutas resolvidas por largura da tabela, células ou `colgroup` continuam fixas. Larguras percentuais da tabela passam a ser gravadas como percentuais OOXML, sem serem confundidas com ausência de largura; percentuais inválidos, infinitos ou abaixo da precisão representável não causam exceção.

A cópia para HTML externo também foi corrigida: uma tabela com AutoAjuste ao Conteúdo é emitida com `width:auto`, sem reintroduzir colunas fixas antigas. O HTML emitido preserva larguras percentuais quando esse é o modo da tabela. O ciclo de copiar/colar externo não deve transformar uma tabela automática em uma tabela de página inteira.

![Word: tabela HTML sem largura explícita](screenshots/ux-2026-12-02/word-html-largura-automatica.png)
![Editor: tabela compacta após colar](screenshots/ux-2026-12-02/html-largura-automatica.png)
![Editor: a segunda coluna cresce durante a edição](screenshots/ux-2026-12-02/html-largura-automatica-edicao.png)
![DOCX automático exportado e aberto no Word](screenshots/ux-2026-12-02/word-html-largura-automatica-docx.png)

### Validação e limites

**1.169 testes passaram: 977 VM e 192 Chrome.** Análise estática sem problemas. Logs finais: `/tmp/dq79_units.log`, `/tmp/dq79_browser.log` e `/tmp/dq79_analyze.log`.

Três regressões VM cobrem importação automática, percentuais válidos/inválidos, cópia externa sem largura fixa obsoleta e DOCX. Duas regressões Chrome cobrem tabelas no corpo e aninhadas, largura compacta, crescimento com digitação, desfazer/refazer e preservação de geometria depois da exportação cooperativa/reimportação. A comparação manual repetiu a mesma colagem no Word e no editor; o arquivo gerado depois de editar foi aberto no Word e permaneceu compacto, com a segunda coluna mais larga. `Documento15` foi descartado, o arquivo exportado foi fechado sem edição e a aba local encerrada.

Ainda precisam de comparação as combinações de largura parcial em apenas algumas células, restrições CSS `min-width`/`max-width`, percentuais de células sem largura da tabela e os algoritmos completos de distribuição do Word para conteúdo longo e mesclagens. A validação de percentuais desta rodada cobre o modelo e o HTML externo; não certifica todas as combinações visuais de percentuais em tabelas aninhadas. A correção resolve o caso de largura automática observado nas rodadas 78 e 79, sem declarar equivalência total de layout HTML.

## Rodada 80 — Converter Texto em Tabela (03/12/2026)

### UX-189 — faltava a conversão inversa no menu Tabela

Depois da conversão de tabela em texto da rodada 78, ainda faltava selecionar texto e transformá-lo em tabela. O menu **Inserir → Tabela** agora oferece **Converter Texto em Tabela…**, habilitado para uma seleção de parágrafos compatível. O diálogo oferece número de colunas, número de linhas calculado, largura inicial automática ou em centímetros, AutoAjuste ao Conteúdo, AutoAjuste à Janela e separadores por parágrafo, tabulação, separador regional ou caractere personalizado.

A comparação foi feita no Word para Mac, em `Documento16`, com `Alfa<TAB>Beta` e `Gama<TAB>Delta`. O Word sugeriu duas colunas e duas linhas, selecionou tabulações e largura inicial automática. Alterar para três colunas criou duas linhas, com a terceira célula vazia em cada linha. Alterar para uma coluna recalculou quatro linhas e produziu Alfa, Beta, Gama e Delta em sequência. A implementação reproduz essas duas distribuições: cada parágrafo inicia uma linha nos modos de separador por caractere; no modo parágrafos, os parágrafos são distribuídos sucessivamente pelas colunas.

A transformação preserva fragmentos ricos, inclusive negrito e formatação de parágrafo, e remove somente os separadores. Uma seleção parcial deixa o texto anterior e posterior fora da tabela. Selecionar texto dentro de uma célula permite criar uma tabela aninhada; seleções que atravessam células ou abrangem uma tabela inteira não são convertidas por esse comando. A tabela resultante fica selecionada, a faixa ativa Design da Tabela, e a operação pode ser desfeita/refeita de uma vez. Largura fixa aceita vírgula decimal; valores inválidos e separadores personalizados com mais de um caractere mantêm o diálogo aberto com mensagem de erro. Cancelar/Escape preservam o documento.

A largura disponível vem da seção da página ou do conteúdo da célula envolvente. O DOCX grava largura fixa, automática ou percentual conforme o modo escolhido, além das bordas e margens das células. A opção **Vírgulas** usa `;`, seguindo o separador regional observado na conversão inversa da instalação pt-BR; o caractere efetivo pode ser escolhido em **Outro**.

![Word: diálogo Converter texto em tabela](screenshots/ux-2026-12-02/word-converter-texto-tabela-dialogo.png)
![Word: resultado com uma coluna e quatro linhas](screenshots/ux-2026-12-02/word-converter-texto-tabela-resultado.png)
![Editor: diálogo de conversão](screenshots/ux-2026-12-02/converter-texto-tabela-dialogo.png)
![Editor: três colunas com AutoAjuste ao Conteúdo](screenshots/ux-2026-12-02/converter-texto-tabela-resultado.png)
![DOCX convertido aberto no Word](screenshots/ux-2026-12-02/word-converter-texto-tabela-docx.png)

### Validação e limites

**1.185 testes passaram: 989 VM e 196 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq80_units.log`, `/tmp/dq80_browser.log`, `/tmp/dq80_analyze.log` e `/tmp/dq80_focused.log`.

Doze regressões VM cobrem distribuição em uma/duas/três colunas, separadores, campos vazios, marcas em runs diferentes, seleção parcial, tabela aninhada, rejeição de seleção entre células, desfazer/refazer e exportação DOCX comum e por mapa de origem. Quatro regressões Chrome exercitam o menu e diálogo, os quatro separadores, validação, cancelamento, recálculo de linhas, três modos de largura, medidas com vírgula decimal, desfazer/refazer e exportação cooperativa/reimportação.

Na comparação manual, a amostra convertida no navegador com três colunas e AutoAjuste ao Conteúdo foi exportada e aberta no Word: manteve duas linhas, terceira coluna vazia, largura compacta, bordas e negrito na primeira linha. `Documento16` foi descartado, o DOCX exportado foi fechado sem alterações e a aba local encerrada. O documento recuperado do usuário permaneceu intacto.

Continuam pendentes a comparação nativa de todos os separadores e sua detecção automática, preferências de locale, opções persistidas entre aberturas, seleção envolvendo listas/estruturas heterogêneas, caixas de texto e objetos flutuantes, bem como a paridade visual exata da disposição dos campos do diálogo. Os testes de tabela aninhada desta rodada validam o modelo; não certificam todas as combinações de mesclagem, seções e paginação no Word.

## Rodada 81 — caneta de borda e desenho de linhas duplas (03/12/2026)

### UX-190 — Design da Tabela não permitia escolher espessura, linha ou cor da borda

O Word para Mac foi inspecionado com uma tabela de teste em `Documento17`. O menu Espessura da Caneta oferece **¼, ½, ¾, 1, 1 ½, 2 ¼, 3, 4 ½ e 6 pt**. Esses nove valores agora estão disponíveis na guia Design da Tabela. Foram adicionados Estilo de Caneta, com Sem borda, Simples, Pontilhado, Tracejado (intervalo grande) e Duplo, e Cor da Caneta, com Automático e a paleta de cores padrão do editor. Os menus mostram amostras e identificam a escolha atual.

A configuração é compartilhada pela ribbon e pelos comandos de borda da barra flutuante da tabela. Escolher uma medida/cor/linha não modifica o documento; aplicar Todas, Externas, Internas ou uma aresta usa a configuração escolhida. Sem Bordas continua removendo as arestas, independentemente da caneta. Cada aplicação fica isolada no histórico. As propriedades são gravadas em `word.borders` e sobrevivem à exportação DOCX.

**Diferença ainda aberta:** no Word, escolher a espessura também ativou Pincel de Borda. A implementação desta rodada prepara os comandos de aplicação explícita; ainda não implementa pintura por arrasto nem sua ativação automática. O menu nativo também contém outras linhas compostas, ondas e efeitos 3D. Essas variantes não foram adicionadas como controles sem renderização correspondente.

![Word: nove espessuras de caneta](screenshots/ux-2026-12-02/word-bordas-espessuras.png)
![Word: catálogo completo de tipos de linha](screenshots/ux-2026-12-02/word-bordas-estilos.png)
![Editor: menu de espessuras](screenshots/ux-2026-12-02/bordas-espessuras.png)

### UX-191 — aplicar borda perdia a seleção retangular de células

A regressão foi reproduzida ao formatar uma linha inteira e depois pedir Sem Bordas: a primeira alteração de atributos fazia o mapeamento tratar a fronteira das células como removida, colapsando a seleção. O comando agora recompõe a mesma `CellSelection`, pois as células não mudam de posição. É possível aplicar, remover e desfazer bordas consecutivamente sobre as mesmas células. O teste de navegador também verifica a manutenção das quatro células selecionadas.

### UX-192 — bordas duplas tinham peso e geometria diferentes no editor, Word e PDF

A amostra com caneta dupla vermelha de **3 pt** foi exportada e aberta no Word. A comparação revelou que o editor interpretava a medida como a espessura total das duas linhas e do vão, enquanto o Word desenhava cada traço com o peso escolhido. O compositor agora fornece ao DOM/PDF o espaço total da borda dupla, preservando o valor original em oitavos de ponto no DOCX.

A borda CSS também deslocava os descendentes posicionados da célula, fazendo o texto avançar sobre a borda direita quando a espessura aumentava. O DOM agora desenha as bordas numa camada decorativa, centrada nas divisas da grade, sem alterar a origem do conteúdo, a geometria semântica da célula ou a captura de eventos. O compositor garante espaço interno mínimo para as bordas duplas e usa esse espaço no AutoAjuste ao Conteúdo.

No PDF havia dois problemas adicionais: quatro arestas iguais eram convertidas num único retângulo sólido, e o caminho de linhas duplas separadas não deixava o vão correto entre traços. A renderização agora usa dois contornos fechados para uma moldura dupla uniforme, ou dois traços separados para uma aresta isolada. A inspeção visual encontrou e corrigiu os cantos abertos que surgiram na primeira tentativa com traços independentes.

![Editor: bordas duplas vermelhas após correção](screenshots/ux-2026-12-02/bordas-duplas-vermelhas.png)
![Mesmo DOCX aberto no Word](screenshots/ux-2026-12-02/word-bordas-duplas-docx.png)
![PDF final renderizado com Poppler — corpo da amostra DOCX](screenshots/ux-2026-12-02/bordas-duplas-pdf.png)

### Validação e limites

**1.196 testes passaram: 996 VM e 200 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq81_units.log`, `/tmp/dq81_browser.log`, `/tmp/dq81_analyze.log`, `/tmp/dq81_focused.log` e `/tmp/dq81_pdf_focused.log`.

Cinco regressões VM cobrem bordas personalizadas, preservação das células fora da seleção, isolamento dos valores da caneta, remoção, projeção e DOCX. Duas regressões PDF verificam traços separados, espessura, vão e contornos fechados. Quatro regressões Chrome cobrem os quatro estilos visíveis, os controles, cor, peso, seleção retangular, limites do texto dentro da célula, desfazer/refazer e exportação cooperativa. O teste antigo de DOM foi atualizado para verificar a camada decorativa centrada, sem eventos ou conteúdo acessível duplicado.

O Word foi usado para inspecionar os menus e abrir o DOCX exportado com bordas vermelhas. O PDF também foi exportado pela interface; depois da correção final dos cantos, o corpo da mesma amostra DOCX foi renderizado novamente pelo motor PDF e inspecionado em PNG com Poppler. `Documento17` foi descartado, o DOCX foi fechado sem edição e todas as abas locais de teste foram encerradas. O documento recuperado do usuário permaneceu intacto.

Ainda faltam a galeria e a cascata condicional dos estilos de tabela, as opções de cabeçalho/totais/primeira e última coluna/faixas, o pincel de borda, cores de tema e personalizadas e os demais tipos de linha do Word. A comparação desta rodada não certifica todas as regras de prioridade em arestas compartilhadas, tabelas mescladas, margens zero, alturas exatas, bordas diagonais ou espessuras subpixel. Também não certifica o desenho de cantos com combinações diferentes de linhas/cores em cada aresta. A guia Design da Tabela continua em desenvolvimento.

## Rodada 82 — Pincel de Borda em tabelas

### UX-193 — faltava pintar uma divisa pelo gesto de arrastar

O Word para macOS foi inspecionado em um documento temporário (`Documento18`). Escolher a espessura ativou **Pincel de Borda**, com a instrução “Clique e arraste para aplicar formatação a bordas de tabela”. O modo permaneceu ligado depois do gesto e foi desligado por Esc. O histórico registrou “Bordas e sombreamento”. A captura dessa primeira amostra não permite certificar o desenho exato do traço nativo; a comparação visual conclusiva desta rodada é a abertura no Word do DOCX produzido pelo editor, abaixo.

O editor agora oferece **Pincel de Borda** em Design da Tabela. Escolher estilo, espessura ou cor ativa a ferramenta. Clicar no botão alterna o modo e Esc o encerra. O foco volta ao documento ao ativar a ferramenta, permitindo que Esc funcione mesmo depois de fechar o menu da caneta.

Ao pressionar uma divisa, uma prévia azul indica as arestas que serão pintadas. O arrasto percorre segmentos na mesma direção, dentro da mesma tabela. Soltar aplica a caneta de uma vez, com um evento de histórico por gesto. O modo continua ativo para a próxima borda. Esc durante o arrasto e `pointercancel` descartam a prévia sem editar o documento. A superfície de pintura intercepta o gesto antes dos manipuladores de seleção e redimensionamento; pintar não muda a grade nem substitui texto.

As duas células que compartilham a divisa recebem a mesma borda. Isso também permite apagá-la com “Sem borda”, sem deixar prevalecer a borda antiga da célula vizinha. O algoritmo preserva as demais arestas, os atributos, as mesclagens e a seleção retangular. Tabelas aninhadas são resolvidas no próprio contexto, sem pintar as bordas da tabela externa. Os adornos acompanham as atualizações de layout, zoom e rolagem fora de um gesto ativo.

![Word: ferramenta Pincel de Borda](screenshots/ux-2026-12-02/word-pincel-borda.png)
![Editor: divisa vertical pintada de vermelho](screenshots/ux-2026-12-02/pincel-borda-vertical.png)
![Editor: dois gestos, divisas vertical e horizontal](screenshots/ux-2026-12-02/pincel-borda-cruzamento.png)
![DOCX exportado aberto no Word](screenshots/ux-2026-12-02/word-pincel-borda-docx.png)

### Validação e limites

**1.201 testes passaram: 999 VM e 202 Chrome.** Análise estática sem problemas. Verificação dos ícones: 129 classes e assets válidos. Logs: `/tmp/dq82_units.log`, `/tmp/dq82_browser.log`, `/tmp/dq82_analyze.log` e `/tmp/dq82_focused.log`.

Três testes VM cobrem divisa de célula mesclada com múltiplos vizinhos, preservação de seleção, isolamento de tabela aninhada, remoção em ambos os lados e alvos inválidos. Dois testes Chrome cobrem ativação pela espessura, prévia, arrasto em duas linhas, permanência do modo, Esc, cancelamento de ponteiro, preservação do texto, desfazer/refazer e DOCX. As quatro regressões anteriores da caneta também passaram.

No navegador, uma tabela 2×2 com Alfa/Beta/Gama/Delta recebeu uma borda vertical e uma horizontal vermelhas de 3 pt. Esc desligou o modo. Cmd+Z removeu apenas o segundo gesto e Cmd+Shift+Z o restaurou. O DOCX foi exportado pela interface e aberto no Word, que exibiu as duas divisas vermelhas e as quatro palavras. O arquivo foi fechado sem edição; o documento recuperado do usuário permaneceu intacto. A aba local temporária foi encerrada.

Ainda pendentes: galeria e cascata condicional de estilos de tabela, opções de cabeçalho/totais/faixas, cores de tema e personalizadas e demais estilos de linha. Esta rodada não certifica pintura diagonal, interseções ambíguas nos cantos, pintura parcial de uma aresta de célula mesclada, tabelas que cruzam páginas, equivalência do cursor gráfico ao pincel nativo ou arrasto combinado com rolagem/zoom. O pincel usa cursor em cruz e pinta arestas completas das células atingidas. Esses limites permanecem no backlog de paridade com o Word.

## Rodada 83 — preservar seleção ao formatar células e sair do pincel

### UX-194 — sombreamento e propriedades de células descartavam a seleção

Reprodução manual: selecionar a tabela 2×2 inteira, escolher amarelo em Sombreamento e depois azul. A primeira operação coloria as quatro células, mas convertia a seleção retangular em um cursor na primeira célula. Por isso a segunda cor atingia apenas Alfa, deixando Beta/Gama/Delta amarelas.

No Word para macOS (`Documento19`, temporário), selecionar a tabela pelo controlador e escolher amarelo e azul claro manteve as quatro células selecionadas. A barra de status permaneceu em **4 de 4 palavras** e a segunda cor atingiu a tabela inteira.

A causa estava no mapeamento dos passos de substituição de atributos: o token de abertura da célula era marcado como removido, apesar de sua posição e conteúdo continuarem iguais. A correção restaura explicitamente a seleção retangular apenas nos comandos que alteram atributos sem mudar a estrutura. O comportamento agora é compartilhado por bordas, sombreamento e aplicação de propriedades de tabela/células. Cada escolha de sombreamento também começa um evento de histórico próprio, permitindo desfazer azul para amarelo mesmo quando as escolhas são rápidas.

![Antes: segunda cor atingia só Alfa](screenshots/ux-2026-12-02/sombreamento-selecao-antes.png)
![Word: seleção preservada após duas cores](screenshots/ux-2026-12-02/word-sombreamento-selecao.png)
![Depois: azul aplicado às quatro células](screenshots/ux-2026-12-02/sombreamento-selecao-depois.png)

O teste manual final também aplicou Alinhar abaixo, voltou a Design da Tabela e escolheu Sem cor, sem refazer a seleção. As quatro células perderam a cor juntas; Cmd+Z restaurou o azul nas quatro.

### UX-195 — Esc do pincel também executava um comando de seleção

Durante o teste combinado, ativar a caneta de 3 pt, pressionar Esc e sombrear a tabela ainda atingia somente a primeira célula. O atalho padrão do documento era executado antes do manipulador do pincel no contêiner externo. Ele alterava a seleção mesmo que Esc tivesse como finalidade encerrar a ferramenta.

A view agora permite que a ferramenta ativa consuma a tecla antes da navegação/seleção do documento. O Pincel de Borda usa essa prioridade para Esc; as demais teclas continuam pelo caminho normal. O manipulador anterior é restaurado ao desativar a ferramenta, trocar a view ativa ou descartá-la. Eventos de composição IME não entram nessa interceptação.

A comparação foi repetida no Word (`Documento20`, temporário): selecionar as quatro células, ativar Pincel de Borda e pressionar Esc desliga a ferramenta e mantém **4 de 4 palavras** selecionadas. No editor corrigido, a mesma sequência seguida de sombreamento amarelo atingiu as quatro células.

![Word: seleção após Esc do pincel](screenshots/ux-2026-12-02/word-pincel-esc-selecao.png)
![Editor: sombreamento após Esc preserva o conjunto](screenshots/ux-2026-12-02/pincel-esc-preserva-selecao.png)

### Validação e limites

**1.204 testes passaram: 1.000 VM e 204 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq83_units.log`, `/tmp/dq83_browser.log`, `/tmp/dq83_analyze.log`, `/tmp/dq83_focused_unit.log` e `/tmp/dq83_focused_browser.log`.

Uma regressão VM cobre seleção parcial de quatro células em uma grade 3×3, com âncora invertida, duas cores, remoção da cor, alinhamento vertical e margens; as células externas e o texto permanecem intactos. Duas regressões Chrome exercitam a faixa e a barra flutuante, conferindo seleção, cor real no DOM, desfazer/refazer, Sem cor, saída do pincel por Esc e preservação do preenchimento no DOCX exportado/reimportado. As regressões de arrasto/cancelamento do pincel também passaram.

As abas locais de teste foram encerradas. `Documento19` e `Documento20` foram descartados; o documento recuperado do usuário permaneceu intacto. A validação DOCX desta rodada foi automatizada; não houve nova abertura manual de DOCX exportado.

Permanecem as lacunas de estilos/cores de tema de tabelas, os limites do pincel descritos na rodada 82 e as demais pendências de paridade. Esta correção não altera a semântica de seleção após operações estruturais como mesclar, dividir ou excluir células.

## Rodada 84 — nove posições de alinhamento dentro das células

### UX-196 — Tabela Layout só oferecia três alinhamentos verticais

A comparação no Word para macOS mostrou o grupo Alinhamento com uma grade de nove comandos: as combinações de superior/centro/inferior com esquerda/centro/direita. Na largura da janela usada, o grupo estava recolhido em um menu. Escolher “Alinhar à Parte Inferior Direita” marcou esse comando e criou uma única ação de histórico “Alinhar Abaixo à Direita”.

O editor tinha apenas Alinhar acima, Alinhar ao centro e Alinhar abaixo, que mudavam somente a posição vertical. A aba Tabela Layout agora exibe a grade 3×3, com os nomes observados no Word, estado pressionado conforme o conteúdo selecionado e ícones vetoriais desenhados em CSS. A moldura da célula e as linhas internas indicam os dois eixos; não há dependência de emoji ou de novos glifos de fonte.

Cada comando altera a posição vertical das células e o alinhamento dos parágrafos selecionados em uma operação de histórico. A seleção retangular, os demais atributos, o texto e suas marcas são preservados. O alinhamento horizontal também é atualizado no mapa de estilo do parágrafo, para que um valor importado não continue sobrepondo a escolha nova. Seleções com posições diferentes não mostram uma opção comum como ativa.

![Word: grade de nove posições no grupo recolhido](screenshots/ux-2026-12-02/word-alinhamento-nove-posicoes.png)
![Editor: inferior direito nas quatro células](screenshots/ux-2026-12-02/alinhamento-inferior-direito.png)
![Editor: centralizado nos dois eixos](screenshots/ux-2026-12-02/alinhamento-centralizado.png)

O teste manual também encontrou um problema de foco: depois de editar Altura e clicar em alinhamento, Cmd+Z podia ficar fora do editor. O comando agora devolve o foco ao documento. No reteste, editar a altura para 3 cm, aplicar inferior direito, centralizar e pressionar Cmd+Z restaurou inferior direito nas quatro células, sem desfazer a altura.

O DOCX foi exportado pela interface e aberto no Word. As quatro palavras ficaram na parte inferior direita das células, e Alfa manteve o negrito.

![DOCX exportado e aberto no Word](screenshots/ux-2026-12-02/word-alinhamento-docx.png)

### Validação e limites

**1.214 testes passaram: 1.009 VM e 205 Chrome.** Análise estática sem problemas; verificação dos 129 ícones de fonte e assets passou. Logs: `/tmp/dq84_units.log`, `/tmp/dq84_browser.log`, `/tmp/dq84_analyze.log`, `/tmp/dq84_focused_units.log` e `/tmp/dq84_focused_browser.log`.

Nove regressões VM cobrem cada combinação, seleção de uma linha em grade 3×3, células externas intactas, preservação de texto e exportação/reimportação DOCX. Uma regressão Chrome percorre os nove botões, verifica posições reais dos runs nos dois eixos, limites das células, seleção, uma única opção ativa, desfazer/refazer após foco num campo da faixa e DOCX com negrito. O teste antigo da aba foi atualizado para o novo comando combinado.

`Documento21` foi usado como amostra temporária no Word e descartado. O DOCX exportado foi fechado sem edição e a aba local foi encerrada. O documento recuperado do usuário permaneceu intacto.

A rodada não certifica alinhamento em texto vertical, tabelas com direção RTL ou todas as combinações de tabelas aninhadas/mescladas. A Direção do Texto continua pendente. Os novos botões acompanham a faixa existente, mas ainda não foi reproduzido o recolhimento específico do grupo Alinhamento em um único menu como no Word.

**Falha adicional observada, ainda pendente:** colar HTML com `<tr style="height:100px">` não preservou a altura da linha; o editor mostrou altura mínima de conteúdo. Para o teste de alinhamento, a altura foi definida pelo campo Altura do próprio editor. Essa perda na importação HTML precisa de uma correção própria.

## Rodada 85 — alturas das linhas na colagem e cópia HTML

### UX-197 — colar tabelas HTML descartava a altura das linhas

A falha registrada na rodada 84 foi reproduzida com uma tabela de duas linhas: `<tr style="height:100px">` e `<tr style="height:40pt">`. O Word para macOS preservou as alturas; o importador HTML do editor criava as linhas sem esses atributos, reduzindo ambas à altura do conteúdo. A cópia para HTML também omitia as medidas.

A importação agora converte alturas positivas em px, pt, cm, mm, polegadas e números sem unidade para twips. A declaração CSS prevalece sobre o atributo HTML `height`; `!important` é aceito. Altura CSS comum vira altura mínima, permitindo crescimento conforme o conteúdo. A extensão do Word `mso-height-rule:exactly` preserva altura exata. Uma célula sem rowspan pode aumentar a altura mínima da sua linha. A cópia HTML emite a altura em pontos e a regra exata, quando presente, mesmo sem os metadados internos do editor.

![Word: colagem com linhas de alturas diferentes](screenshots/ux-2026-12-02/word-colagem-altura-html.png)
![Editor: alturas preservadas após colar](screenshots/ux-2026-12-02/colagem-altura-html.png)

No teste manual do navegador, Cmd+Z restaurou o documento anterior; Cmd+Shift+Z restaurou a tabela com as duas alturas. A aba temporária foi encerrada. A comparação no Word usou `Documento22`, descartado ao concluir; o documento recuperado do usuário permaneceu intacto.

### Validação e limites

**1.225 testes passaram: 1.018 VM e 207 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq85_units.log`, `/tmp/dq85_browser.log` e `/tmp/dq85_analyze.log`.

Nove novos testes VM cobrem unidades, precedência CSS, altura de célula, valores inválidos, regra exata, tabelas aninhadas e rowspan. Duas regressões Chrome verificam a altura real no DOM, crescimento da altura mínima, manutenção da altura exata com conteúdo maior, desfazer/refazer, cópia sem metadados privados e exportação/reimportação DOCX. A validação DOCX desta rodada foi automatizada; não houve nova abertura manual do arquivo exportado.

A altura de uma célula com rowspan ainda não é distribuída entre as várias linhas. Alturas percentuais e regras CSS externas não são resolvidas pelo importador. A amostra também evidenciou uma pendência separada: sem alinhamento vertical explícito, o Word centralizou o texto nas células HTML, enquanto o editor o alinhou ao topo. Esta rodada corrige as medidas, sem certificar paridade integral da colagem HTML.

## Rodada 86 — alinhamento vertical na colagem HTML

### UX-198 — células HTML sem alinhamento explícito ficavam no topo

A comparação no Word para macOS confirmou a pendência da rodada 85. Em uma tabela com linhas de 80 px, a célula sem alinhamento explícito ficou centralizada verticalmente. As opções `top` e `bottom` foram respeitadas. Na segunda linha, `valign="bottom"` foi herdado pela célula sem configuração própria; as células com `middle` e `top` mantiveram suas exceções.

O importador agora resolve o alinhamento da célula, da linha e do grupo de linhas (`thead`, `tbody`, `tfoot`), com padrão centralizado. Aceita CSS inline e `valign`, normaliza maiúsculas e `!important`, e registra o resultado nos atributos usados pelo layout e pelo DOCX. A busca para na tabela atual: o alinhamento da célula externa não vaza para tabelas aninhadas. Continuações de mesclagens verticais preservam o alinhamento da célula de origem.

Na cópia, células nativas sem atributo de alinhamento passam a emitir `vertical-align:top`. Isso conserva a aparência do editor ao colar em aplicativos que usam o padrão HTML centralizado. A cópia interna com metadados continua reconstruindo a árvore original sem acrescentar atributos.

![Word: padrão centralizado e exceções por linha/célula](screenshots/ux-2026-12-02/word-html-alinhamento-vertical.png)
![Editor: a mesma amostra HTML](screenshots/ux-2026-12-02/html-alinhamento-vertical.png)

O DOCX exportado pela interface foi aberto no Word. As seis células mantiveram as posições esperadas: centro, topo, base, base, centro e topo.

![Word: DOCX exportado preserva os alinhamentos](screenshots/ux-2026-12-02/word-html-alinhamento-docx.png)

### Validação e limites

**1.229 testes passaram: 1.021 VM e 208 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq86_units.log`, `/tmp/dq86_browser.log`, `/tmp/dq86_analyze.log`, `/tmp/dq86_focused_browser.log` e `/tmp/dq86_merged_retest.log`. A execução ampla passou em 207 testes Chrome; o teste restante ainda usava a expectativa HTML anterior e passou no reteste isolado após a atualização dessa expectativa.

Três regressões VM verificam padrão/herança/exceções, cópia externa com alinhamento nativo de topo, round-trip interno exato, tabelas aninhadas, mesclagens e DOCX. Uma regressão Chrome mede a posição real dos textos, verifica desfazer/refazer, recola o HTML sem metadados privados e exporta/reimporta DOCX. Expectativas antigas de strings HTML foram atualizadas para os atributos explícitos; as verificações de estrutura, conteúdo e mesclagem permanecem.

`Documento23` foi uma amostra temporária descartada. O DOCX exportado foi fechado sem edição e a aba de teste foi encerrada. O documento recuperado do usuário permaneceu intacto.

Ainda não há resolução de folhas CSS externas/classes nem reprodução de alinhamento por baseline ou deslocamentos percentuais. Esta correção cobre topo, centro e base e não certifica todas as regras de cascata CSS ou a totalidade da colagem de tabelas do Word.

## Rodada 87 — grupos responsivos de Tabela Layout

### UX-199 — grupos da faixa contextual não se recolhiam

A pendência registrada na rodada 84 era o grupo Alinhamento permanecer expandido, embora o Word o apresentasse como um botão com menu quando faltava espaço. A infraestrutura responsiva do editor já recolhia Fonte/Parágrafo e Cabeçalho e Rodapé, mas não incluía nenhum grupo de Tabela Layout. Nessa aba, todos os comandos permaneciam expandidos e dependiam da rolagem horizontal.

Tabela Layout agora recolhe progressivamente Dados, Alinhamento, Tamanho da Célula, Mesclar, Linhas e Colunas e Tabela, conforme a largura medida no contêiner do editor. Cada botão abre os controles reais do grupo, preservando eventos, seleção, valores e estados ativos. As setas continuam disponíveis quando nem todos os grupos recolhidos cabem. Ao ampliar a janela, os controles retornam à faixa, sem duplicação.

O menu Alinhamento conserva os nove comandos. Escolher um deles fecha o painel e devolve o foco ao documento, permitindo desfazer/refazer imediatamente. Escape fecha sem alterar a tabela e retorna o foco ao botão de expansão.

Referência visual do Word já inspecionada na rodada 84:

![Word: Alinhamento recolhido](screenshots/ux-2026-12-02/word-alinhamento-nove-posicoes.png)
![Editor: grupos recolhidos em 800 pixels](screenshots/ux-2026-12-02/tabela-ribbon-alinhamento-800.png)
![Editor: acesso por setas e menu em 420 pixels](screenshots/ux-2026-12-02/tabela-ribbon-alinhamento-420.png)

### Validação e limites

**1.230 testes passaram: 1.021 VM e 209 Chrome.** Análise estática sem problemas; verificação de ícones e assets passou. Logs: `/tmp/dq87_units.log`, `/tmp/dq87_browser.log`, `/tmp/dq87_analyze.log`, `/tmp/dq87_icons.log` e `/tmp/dq87_focused_browser.log`.

A nova regressão Chrome percorre 2.000, 800, 420, 2.000 e 600 pixels, verifica recolhimento/restauração, nove controles únicos, seleção de células preservada, foco, Escape, aplicação de inferior direito e desfazer/refazer. Também amplia a janela com o menu aberto e verifica sua restauração sem perda do estado ativo.

O teste manual no navegador usou 800 e 420 pixels. Em 420, a seta à direita revelou Alinhamento/Dados; o painel ficou dentro da janela e refletiu inferior direito como opção ativa depois da aplicação. A largura temporária foi restaurada e a aba de teste encerrada. A comparação desta rodada utilizou a referência do Word já registrada, sem abrir ou modificar documentos do usuário.

A sequência de recolhimento usa as dimensões e os grupos atualmente disponíveis no editor; não foi certificada uma correspondência pixel a pixel com todos os estados do Word. Direção do Texto permanece pendente, assim como as demais diferenças de conteúdo e apresentação da faixa registradas no relatório.

## Rodada 88 — direção do texto: comparação e preservação no DOCX

### UX-200 — direção da célula se perdia ao reconstruir o documento

A investigação começou pela opção Direção do Texto, ainda desabilitada no editor. No Word para macOS, clicar no comando do grupo Alinhamento girou o texto da célula selecionada e recalculou sua geometria. O painel permaneceu aberto após essa ação. A implementação futura precisa considerar esse comportamento, as medidas da célula e os ícones de alinhamento orientados conforme o texto.

![Word: direção do texto aplicada à primeira célula](screenshots/ux-2026-12-02/word-tabela-texto-vertical.png)

Foi encontrada uma falha independente da renderização: `WpTableCellProperties` não lia `w:textDirection`; portanto, o atributo não entrava no snapshot do editor. A reconstrução de um DOCX a partir desse modelo podia perder a direção original. O caminho que preservava XML bruto podia manter o atributo, mas isso não garantia os caminhos que regeneram a célula.

O modelo DOCX, a conversão para/de snapshot e o writer agora preservam `textDirection`. O atributo é emitido com escape XML e não é acrescentado ao mapa quando ausente. O teste antes da correção retornou `null` em vez de `tbRl`; depois, os seis valores testados sobreviveram à reconstrução e às exportações após editar o conteúdo. Os valores correspondem às direções documentadas pela Microsoft em [TextDirectionValues](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.textdirectionvalues?view=openxml-3.0.1).

Uma amostra foi gerada, importada para o modelo, editada e exportada de novo sem aproveitar o pacote original. O arquivo reconstruído foi aberto no Word: a primeira célula manteve o texto a 90°, a segunda a 270° e a terceira horizontal. O caractere `!` inserido após a importação também permaneceu.

![Word: direções preservadas no DOCX reconstruído](screenshots/ux-2026-12-02/word-direcao-docx-reconstruido.png)

### Validação e implementação restante

**1.236 testes passaram: 1.027 VM e 209 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq88_before.log` (falha reproduzida), `/tmp/dq88_directions.log`, `/tmp/dq88_units.log`, `/tmp/dq88_browser.log` e `/tmp/dq88_analyze.log`.

Seis regressões cobrem `lrTb`, `tbRl`, `btLr`, `lrTbV`, `tbRlV` e `tbLrV`, verificando importação, reconstrução, exportação editada síncrona/assíncrona, texto preservado e uma única ocorrência do atributo no XML final. A amostra manual é `/tmp/dq88-direcao-preservada.docx`, gerada pelo script temporário `.dart_tool/dq88_direction_fixture.dart`. `Documento24` foi descartado; o arquivo reconstruído foi fechado sem edição. O documento recuperado do usuário permaneceu intacto.

**A funcionalidade Direção do Texto ainda não está implementada na tela.** Esta rodada corrige a perda do dado; não habilita o comando nem afirma que o editor renderiza texto vertical. A conclusão dessa funcionalidade exige:

- Representar orientação e dimensões locais no `TableCellBox`, preservando-as em deslocamentos e fragmentação entre páginas.
- Compor linhas no eixo correto, resolver altura/largura, margens, alinhamento e células mescladas.
- Usar a mesma transformação no DOM e no PDF, incluindo recorte e tabelas aninhadas.
- Validar cursor, seleção, clique, edição, IME e navegação dentro do conteúdo girado.
- Só então habilitar o comando contextual, com histórico, estado e comportamento comparados ao Word.

## Rodada 89 — texto girado nas células, edição e PDF

### UX-201 — Direção do Texto não desenhava nem editava o conteúdo vertical

A preservação do DOCX da rodada 88 foi ligada ao compositor, à tela e ao PDF. O comando **Tabela Layout → Alinhamento → Direção do Texto** agora alterna horizontal, 90° e 270° nas células selecionadas. A alteração pertence ao histórico e preserva o texto e a seleção. O painel recolhido da faixa permanece aberto após girar, conforme observado no Word.

O grafo de páginas passa a representar a orientação e a extensão local do texto. A composição troca os eixos das margens, mede as linhas pela altura disponível e considera a espessura do texto no AutoAjuste. Tela e PDF aplicam a mesma transformação, com recorte físico da célula; bordas e fundo permanecem no lugar. Os nove comandos de alinhamento são convertidos para os eixos locais: superior direito, por exemplo, continua indicando a posição física superior direita, inclusive com conteúdo girado.

O teste manual encontrou outro defeito: apenas girar o DOM deixava as setas do navegador nos eixos horizontais. Na primeira versão, pressionar ↓ no texto a 90° saltou para a próxima célula. No Word, a mesma sequência avançou dentro do texto vertical. O editor agora move por grafemas no eixo vertical e procura a coluna visual adjacente no eixo horizontal. Shift estende a seleção; um emoji não é dividido ao avançar.

### Verificações executadas

- Importei a amostra reconstruída da rodada 88 no editor atualizado: uma célula a 90°, outra a 270° e outra horizontal.
- Cliquei na primeira, pressionei ↓ e digitei `Z`: a inserção ficou na primeira célula (`!Sentido 9Z0 graus`). Desfiz; na segunda, ↑ e `Y` produziram `Sentido 27Y0 graus`, sem modificar a vizinha. Desfiz novamente.
- Abri o grupo Alinhamento recolhido e percorri horizontal → 90° → 270° na segunda célula. O texto permaneceu editável e a opção de alinhamento ativo acompanhou a orientação.
- Exportei o PDF pela própria interface, renderizei com Poppler e inspecionei a imagem. As orientações e posições corresponderam à tela. O sinal `!` encostado à borda da primeira célula decorre da margem superior zero da amostra; não houve perda de caracteres.
- A regressão Chrome verifica seleção de várias células, ciclo completo, quatro alinhamentos físicos em ambas as rotações, desfazer/refazer, setas, seleção de emoji, digitação e exportação/reimportação DOCX.
- Quatro regressões de layout verificam dimensões locais, AutoAjuste, altura natural, deslocamento de fragmentos e transformação/recorte do PDF.

![Editor: texto a 90° e 270° com comando contextual](screenshots/ux-2026-12-02/texto-girado-celulas.png)
![PDF exportado pela interface](screenshots/ux-2026-12-02/texto-girado-pdf.png)

**1.243 testes passaram: 1.033 VM e 210 Chrome.** A seleção VM desta rodada também inclui os dois testes existentes de `pdf_writer_test.dart`; por isso, dois do aumento de contagem não são novos testes. Análise estática sem problemas. Logs: `/tmp/dq89_units.log`, `/tmp/dq89_browser.log`, `/tmp/dq89_analyze.log`. O teste de layout foi repetido após remover um campo intermediário não utilizado e acrescentar a asserção de recorte do PDF.

A comparação do teclado foi realizada no Word instalado, com a amostra temporária; a inserção de teste foi desfeita antes de fechar. O documento recuperado do usuário não foi editado.

### Diferenças que continuam abertas

Esta rodada habilita os modos latinos horizontal/90°/270°; não conclui a paridade completa do comando. Os modos verticais asiáticos continuam preservados no DOCX, mas sem renderização específica. Os ícones dos nove alinhamentos ainda não giram como os do Word, e Direção do Texto ainda usa um botão textual.

Linhas contendo células giradas ficam inteiras na paginação; divisão entre páginas, linhas maiores que uma página e quebras manuais dentro delas precisam de tratamento específico. A largura de composição é calculada antes de outras células ampliarem a altura final da linha, sem recomposição posterior. AutoAjuste com tabelas aninhadas dentro de células giradas também permanece incompleto. Não foram certificados IME, texto bidirecional, navegação com modificadores, transição nas extremidades, todas as combinações de mesclagem ou cópia de direção por HTML externo. Esses itens permanecem bugs/pendências de compatibilidade, não recursos concluídos.

## Rodada 90 — saída vertical de células giradas pelo teclado

### UX-202 — cursor preso nas extremidades do texto vertical

No Word instalado, usei a mesma amostra de três células da rodada 88. Clicar no fim do texto a 90°, pressionar ↓ e digitar `Z` colocou o caractere no parágrafo abaixo da tabela, não na célula vizinha. Desfiz a inserção e fechei a amostra sem salvar alterações. O editor consumia a seta mesmo sem encontrar outro grafema e deixava o cursor preso na célula.

A navegação vertical agora consulta a grade da tabela ao atingir o limite do texto girado. Havendo uma célula na linha adjacente, entra pela extremidade correspondente à orientação: o início lógico de texto a 270° fica na parte inferior. Ao sair da tabela, encontra o texto do corpo antes/depois dela. Se um snapshot importado terminar diretamente na tabela, ↓ cria um parágrafo de saída editável, com operação no histórico. Shift conserva a âncora da seleção.

Na interface do editor, importei a amostra e percorri a primeira célula até o último caractere. A seta seguinte levou ao corpo; digitar `Saída pelo teclado` criou o texto abaixo da tabela. As três células conservaram o conteúdo original e a faixa deixou o contexto de tabela. A aba temporária foi encerrada depois de capturar a evidência.

![Saída vertical da tabela para texto no corpo](screenshots/ux-2026-12-02/texto-girado-saida-teclado.png)

### Validação e diferenças restantes

**1.245 testes passaram: 1.033 VM e 212 Chrome.** Análise estática sem problemas. Logs da seleção completa: `/tmp/dq90_units.log`, `/tmp/dq90_browser.log`, `/tmp/dq90_analyze.log`.

As duas novas regressões Chrome falharam antes da correção (`/tmp/dq90_before.log`) e passaram depois (`/tmp/dq90_after.log`). Cobrem 90°/270°, entrada na linha acima/abaixo, retorno ao corpo, seleção com Shift e desfazer a criação do parágrafo terminal. A comparação manual com o Word certificou a saída inferior da amostra; a matriz de duas linhas foi validada por testes do editor, sem uma comparação visual equivalente nesta rodada.

A navegação horizontal entre células giradas continua divergente: no Word, → saiu da primeira para a segunda célula, e ← retornou da segunda para a primeira; o editor ainda limita essa busca às colunas de texto dentro da célula atual. Permanecem pendentes a posição horizontal preferida em sucessivas trocas de linha, os modificadores de teclado e os casos de mesclagem/navegação aninhada listados anteriormente. A correção desta rodada não declara a navegação inteira equivalente ao Word.

## Rodada 91 — navegação horizontal entre células giradas

### UX-203 — setas laterais ficavam presas e o fim do trecho tinha geometria errada

A comparação foi repetida no Word instalado, usando `/tmp/dq88-direcao-preservada.docx`. Ao clicar no meio da primeira célula a 90°, pressionar → e digitar `R`, o Word produziu `RSentido 270 graus` na segunda célula. Na segunda, ← retornou à coluna de texto da primeira na altura do cursor: a inserção de `L` perto de 310 pixels resultou em `!SentidoL 90 graus`, e o teste anterior perto de 340 pixels resultou em `!Sentido 90 gLraus`. Da segunda célula, → entrou no início do texto horizontal da terceira. Na primeira coluna, ← manteve o cursor no lugar. Todas as inserções de teste foram desfeitas; a amostra foi fechada sem salvar.

O editor agora consulta a grade quando não existe outra coluna de texto na direção horizontal dentro da própria célula. → entra no início da célula seguinte. ← entra na coluna visual mais à direita da célula anterior, escolhendo a posição mais próxima da altura do cursor. O cálculo respeita o fim de uma célula com `colspan`, sem confundir o próximo slot com a próxima célula. Se não há vizinha, o cursor permanece no lugar.

O primeiro teste da correção ainda falhou porque o adaptador calculava todo cursor colapsado pela borda esquerda/direita de um glifo. Em texto girado, isso inventava um cursor vertical; no fim do trecho, sua coordenada X saltava para o outro lado do glifo e parecia outra coluna. O adaptador agora utiliza o retângulo nativo quando ele representa um cursor horizontal decorrente da rotação. A medição horizontal convencional conserva o comportamento anterior.

### Teste manual e regressão

Na interface atualizada, → seguido de `R` produziu `RSentido 270 graus`, como no Word. Depois de desfazer, clicar no meio da segunda célula, pressionar ← e digitar `L` produziu `!Sentido 90 gLraus` na primeira, sem alterar as vizinhas. O documento de teste e a aba temporária foram encerrados.

![Editor: retorno à célula anterior](screenshots/ux-2026-12-02/texto-girado-seta-horizontal.png)

A nova regressão Chrome verifica passagem direita/esquerda entre 90°/270°/horizontal, limite esquerdo, célula com duas colunas, âncora da seleção, documento intacto e geometria do cursor no início/meio/fim em zoom 75% e 125%. Falha anterior: `/tmp/dq91_before.log`; validação focada após corrigir o adaptador: `/tmp/dq91_after.log`.

**1.246 testes passaram: 1.033 VM e 213 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq91_units.log`, `/tmp/dq91_browser.log`, `/tmp/dq91_analyze.log`.

### Diferença de seleção ainda reproduzida

**Shift+→ entre células giradas ainda não foi igualado ao Word.** O editor estende uma seleção textual contínua até o início da próxima célula e preserva a âncora no modelo. A captura do Word mostrou outra cobertura visual, incluindo texto na segunda célula; a captura do editor marcou apenas o trecho final da primeira. O teste automatizado da âncora não prova equivalência visual nem a semântica de copiar/excluir essa seleção. Esse caso continua aberto e requer comparação do conteúdo selecionado e das operações posteriores, além da pintura.

![Word: seleção após Shift e seta direita](screenshots/ux-2026-12-02/word-texto-girado-seta-horizontal.png)
![Editor: diferença de seleção pendente](screenshots/ux-2026-12-02/texto-girado-selecao-horizontal-pendente.png)

Também permanecem abertas as combinações de células mescladas verticalmente, linhas com fontes de alturas diferentes, afinidade nas quebras automáticas, direção RTL e manutenção da altura preferida após atravessar várias colunas de texto. A referência manual desta rodada certifica os casos descritos, não todas essas combinações.

## Rodada 92 — seleção estrutural com Shift e exclusão de células

### UX-204 — seleção pelo teclado tratava células inteiras como trecho de texto

A rodada anterior registrou uma diferença visual em Shift+→ entre células giradas. A nova comparação no Word mostrou que a diferença também era semântica. Na amostra de três células, Shift+→ a partir do meio da primeira selecionou as duas primeiras células inteiras. **Delete** (exclusão para frente) limpou seus textos e manteve as três células; **Backspace** removeu as duas colunas selecionadas, preservando apenas a célula `Texto horizontal`. Desfazer restaurou a tabela. As edições foram feitas na amostra temporária e desfeitas antes de fechar o Word.

![Word: Delete limpa as células e conserva a terceira](screenshots/ux-2026-12-02/word-celulas-giradas-limpar-selecao.png)

Ao atravessar horizontalmente uma fronteira de célula girada com Shift, o editor agora cria uma `CellSelection` retangular usando as células da âncora e do destino. O conteúdo copiado passa a incluir ambas as células completas. A seleção deixa de ser o intervalo textual que cobria somente o final da primeira.

O tratamento de exclusão também foi corrigido para seleções de células. Delete limpa todos os conteúdos selecionados conservando a grade e os atributos. Backspace usa a operação estrutural já utilizada pelo recorte: remove linhas/colunas completas e preserva as demais. Essa distinção vale tanto para `keydown` quanto para exclusões recebidas apenas por `beforeinput`, sem depender do intervalo nativo de foco na primeira célula. O histórico permite desfazer/refazer a operação.

### Validação na interface e testes

Importei a mesma amostra no editor, cliquei no texto da primeira célula e usei Shift+→. As duas células ficaram selecionadas. Delete limpou ambas e manteve a terceira; após desfazer, Backspace deixou apenas a terceira coluna; outro desfazer restaurou os três textos. A aba de teste foi encerrada.

![Editor: conteúdo limpo com grade preservada](screenshots/ux-2026-12-02/celulas-giradas-limpar-selecao.png)
![Editor: colunas removidas por Backspace](screenshots/ux-2026-12-02/celulas-giradas-excluir-colunas.png)

**1.247 testes passaram: 1.033 VM e 214 Chrome.** Análise estática sem problemas. Logs: `/tmp/dq92_units.log`, `/tmp/dq92_browser.log`, `/tmp/dq92_analyze.log`.

A regressão nova verifica seleção estrutural, cópia das duas células, Delete, Backspace, larguras da coluna restante, preservação dos atributos, desfazer/refazer e os eventos de exclusão sem `keydown`. A regressão da rodada 91 foi corrigida para esperar células inteiras com Shift; a antiga expectativa de seleção textual descrevia um comportamento diferente do Word. Ambas falharam antes da correção (`/tmp/dq92_before.log`) e passaram na validação focada (`/tmp/dq92_after.log`).

### Diferenças ainda abertas

A equivalência da primeira seleção e das operações acima não encerra todo o fluxo. Ao continuar a sequência com Shift+← após Shift+→, o Word selecionou a tabela inteira nesta amostra com orientações mistas; essa extensão sucessiva ainda precisa ser modelada e testada no editor. A aparência da seleção continua diferente: o editor usa o preenchimento retangular existente, e a barra flutuante de texto ainda aparece após a seleção por teclado. Seleções interiores que não abrangem linhas/colunas inteiras e mesclagens verticais exigem comparação adicional da exclusão; a operação atual conserva sua grade ao limpar. As demais pendências das rodadas anteriores permanecem abertas.


## Rodada 93 — ícones contextuais no grupo Alinhamento

### UX-205 — os ícones não acompanhavam a direção do texto da célula

A referência do Word registrada em `word-tabela-texto-vertical.png` mostra os nove ícones de alinhamento com linhas verticais quando o texto da célula está girado. No editor, as linhas permaneciam horizontais. Além disso, Direção do Texto e Margens da Célula eram botões apenas textuais, apesar de a fonte do projeto já conter os dois pictogramas.

Os nove ícones agora acompanham as orientações horizontal, 90° e 270°. A conversão de alinhamento compensa a rotação para manter a posição física indicada pelo comando: superior esquerdo continua superior esquerdo. Direção do Texto e Margens da Célula passaram a usar os pictogramas existentes, com ícone acima do rótulo e disposição lado a lado. As duas classes foram incluídas no gerador de CSS da fonte, sem adicionar imagens rasterizadas.

### Validação na interface

Importei a amostra temporária com três células no editor e abri Tabela Layout → Alinhamento recolhido. Verifiquei os ícones com texto a 90°, alterei para 270° e depois para horizontal. O painel preservou os comandos e o estado ativo. O botão Margens da Célula abriu Propriedades da Tabela na aba Célula, com os valores existentes; cancelei o diálogo e fechei a aba de teste.

![Alinhamento contextual com texto a 90°](screenshots/ux-2026-12-02/icones-alinhamento-90.png)
![Alinhamento contextual com texto a 270°](screenshots/ux-2026-12-02/icones-alinhamento-270.png)

### Regressões e limites

A regressão de direção de texto foi ampliada para medir os ícones efetivamente visíveis, abrindo o grupo quando recolhido. Ela verifica a orientação das linhas, as posições físicas dos cantos e a presença dos dois pictogramas. Também mantém a cobertura de edição, alinhamento, desfazer/refazer e exportação DOCX. O teste de recolhimento dos grupos passou nas larguras de 2.000, 800, 420 e 600 pixels.

**792 testes passaram nesta rodada: 578 testes VM de interface e 214 Chrome.** Análise estática de `lib`, `test` e `example/office_editor` sem problemas. O verificador confirmou 131 classes do editor e os assets da fonte. Logs: `/tmp/dq93_units.log`, `/tmp/dq93_browser.log`, `/tmp/dq93_analyze.log`; validação focada em `/tmp/dq93_focused.log`. As demais suítes VM da rodada 92 não foram repetidas para esta alteração visual.

A aparência ainda não é idêntica em cada pixel ao Word. Para uma seleção com direções diferentes, o editor usa ícones horizontais como apresentação neutra; esse caso ainda exige comparação específica com o Word. Permanecem as pendências de seleção, navegação, paginação e outros modos da faixa registradas nas rodadas anteriores.


## Rodada 94 — alinhamento acessível na faixa de uma linha

### UX-206 — a grade de alinhamento era recortada na faixa simplificada

Ao selecionar uma tabela, ativar Faixa de uma linha e ampliar a janela para 2.000 pixels, o grupo Alinhamento deixava de ficar recolhido. Sua grade mantinha três fileiras e 72 pixels de altura dentro de uma faixa de 42 pixels, cortando os comandos superiores e inferiores. Em janelas menores, o recolhimento automático escondia esse defeito.

![Antes: primeira e última fileiras cortadas](screenshots/ux-2026-12-02/alinhamento-linha-unica-antes.png)

O grupo agora declara que precisa ser recolhido no modo de linha única, independentemente da largura da janela. O controle abre a mesma grade completa em um painel, preservando os nove comandos, Direção do Texto e Margens da Célula. Ao voltar à faixa clássica, os grupos retomam a expansão conforme o espaço disponível. A mudança segue o padrão de grupos expansíveis observado nas referências do Word Online fornecidas pelo usuário; esta rodada não certifica a composição exata da guia contextual de tabelas do Word Online.

Também corrigi os rótulos dos grupos recolhidos nesse modo. A largura fixa fazia Tamanho da Célula ocupar três linhas em uma faixa de uma linha. Os controles agora medem a largura de seus nomes sem quebrá-los; quando o conjunto não cabe, as setas existentes permitem rolar a faixa.

### Verificação na interface

Criei uma tabela de duas linhas e duas colunas no documento de demonstração, ativei Tabela Layout e alternei para Faixa de uma linha. Em 2.000 pixels, o botão Alinhamento abriu os nove comandos sem recorte. Apliquei Inferior Direita, reduzi a janela para 600 pixels, rolei a faixa pela seta e reabri o grupo: o comando continuava marcado. Os rótulos permaneceram em uma linha. Ao terminar, restaurei a faixa clássica e o tamanho padrão da janela e fechei a aba de teste.

![Depois: grade inteira no painel](screenshots/ux-2026-12-02/alinhamento-linha-unica-depois.png)
![Painel acessível em 600 pixels](screenshots/ux-2026-12-02/alinhamento-linha-unica-600.png)

### Regressão

A nova regressão falhou antes da mudança (`/tmp/dq94_before.log`). Ela cobre 2.000, 1.200 e 600 pixels, retorno à janela larga, tamanho e limites dos nove botões no painel, rótulos em uma linha, Escape com retorno do foco, aplicação de alinhamento, preservação da seleção, desfazer e retorno à faixa clássica. Os três testes focados passaram (`/tmp/dq94_focused.log`).

**793 testes passaram nesta rodada: 578 VM de interface e 215 Chrome.** Análise estática de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq94_units.log`, `/tmp/dq94_browser.log` e `/tmp/dq94_analyze.log`.

As demais pendências deste relatório continuam abertas. Esta correção resolve o recorte e o acesso aos comandos neste grupo; não afirma paridade completa de todas as guias, tamanhos de janela ou recursos do Word.


## Rodada 95 — digitação e barra flutuante em seleção de células

### Comportamento de digitação confirmado no Word

Comparei a amostra de três células (90°, 270° e horizontal) no Word instalado e no editor. Após selecionar as duas primeiras com Shift+→ e digitar `Novo`, o Word substituiu o conteúdo inteiro da **primeira célula** e manteve a segunda e a terceira. Repeti com dois parágrafos na primeira célula: ambos foram substituídos por um único parágrafo, sem eliminar colunas. O editor já apresentou o mesmo resultado nos dois casos. Essa observação distingue digitação de Delete, que limpa todas as células selecionadas conforme a rodada 92.

![Word: digitar substitui somente a primeira célula](screenshots/ux-2026-12-02/word-digitar-celulas-selecionadas.png)
![Editor: mesmo resultado de substituição](screenshots/ux-2026-12-02/editor-digitar-celulas-selecionadas.png)

As alterações no Word foram desfeitas antes de fechar as duas amostras temporárias. O documento recuperado do usuário não foi editado.

### UX-207 — barra de texto aparecia ao selecionar células pelo teclado

A comparação também confirmou a pendência da rodada 92: Shift+→ selecionava células no Word sem abrir a barra flutuante, enquanto o editor mostrava uma barra de formatação de texto acima da tabela. O evento `keyup` tratava qualquer seleção não vazia como seleção textual, sem distinguir `CellSelection`.

![Word: seleção de células pelo teclado sem barra](screenshots/ux-2026-12-02/word-selecao-celulas-teclado.png)
![Antes: barra textual indevida no editor](screenshots/ux-2026-12-02/celulas-teclado-barra-indevida.png)

O término da seleção estrutural pelo teclado agora oculta a barra flutuante, preservando a faixa contextual. A seleção por mouse continua usando seu tratamento específico de tabela. A aparência do preenchimento das células ainda difere do Word e permanece pendente.

![Depois: seleção estrutural sem barra textual](screenshots/ux-2026-12-02/celulas-teclado-sem-barra-texto.png)

### Validação

Na interface, selecionei as duas primeiras células da amostra de dois parágrafos, confirmei a ausência da barra, digitei `Novo` e desfiz: os dois parágrafos voltaram. A aba de teste foi fechada.

A nova regressão falhou antes da correção pela presença da barra (`/tmp/dq95_before.log`). Ela cobre seleção estrutural, `keyup`, substituição dos dois parágrafos da primeira célula, digitação subsequente no mesmo caret, preservação integral das outras células e dos atributos/larguras, desfazer e refazer. Os testes focados também verificaram os controles da barra de tabela e a seleção textual visível (`/tmp/dq95_focused.log`).

**794 testes passaram nesta rodada: 578 VM de interface e 216 Chrome.** Análise estática de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq95_units.log`, `/tmp/dq95_browser.log` e `/tmp/dq95_analyze.log`.

Continuam abertas a extensão sucessiva da seleção com Shift em orientações mistas, a aparência da seleção e as demais pendências das rodadas anteriores. Não foi certificada nesta rodada a digitação sobre células contendo imagens, tabelas aninhadas, composição IME ou mesclagens verticais.


## Rodada 96 — extensão progressiva da seleção de células

### UX-208 — Shift e setas deixavam de ampliar a seleção estrutural

A primeira seleção com Shift+→ já criava duas células selecionadas, mas a continuação ficava entregue ao navegador. Na amostra a 90°, Shift+↓ não ampliava a seleção para a terceira coluna, ao contrário do Word. Confirmei o comportamento em amostras de uma e duas linhas, com células a 90°, 270° e texto horizontal misturados.

![Word: Shift+↓ amplia a seleção de origem a 90°](screenshots/ux-2026-12-02/word-celulas-shift-baixo.png)
![Word: Shift+↑ reduz para a célula de origem](screenshots/ux-2026-12-02/word-celulas-shift-cima.png)
![Editor antes: seleção continuava nas duas primeiras células](screenshots/ux-2026-12-02/celulas-shift-extensao-antes.png)

Nas seleções progressivas observadas, os eixos continuam os da célula de origem, mesmo quando a extremidade chega a outra orientação. Com origem a 90°, ↓/↑ avançam/recuam colunas e ←/→ avançam/recuam linhas. Com origem a 270°, essas relações se invertem. No documento de duas linhas, os movimentos produziram retângulos de quatro células, preservando a âncora.

![Word: retângulo com origem a 90°](screenshots/ux-2026-12-02/word-celulas-shift-retangulo.png)
![Word: retângulo com origem a 270°](screenshots/ux-2026-12-02/word-celulas-shift-retangulo-270.png)

A view agora trata esses movimentos no modelo: identifica âncora e extremidade, converte a seta para os eixos da origem e usa o mapa da tabela para recalcular o retângulo. A operação muda somente a seleção e mantém foco e visibilidade da extremidade. Ela cobre destinos dentro da tabela que permanecem a partir da célula de origem na ordem do documento; sair desse domínio ainda requer o tratamento textual descrito abaixo.

![Editor depois: extensão para três colunas](screenshots/ux-2026-12-02/celulas-shift-extensao-depois.png)
![Editor depois: retângulo em duas linhas](screenshots/ux-2026-12-02/celulas-shift-retangulo-depois.png)

### Diferença ainda aberta: retorno à seleção textual

A comparação da sequência inversa mudou o diagnóstico anterior: partir do meio da célula a 270°, selecionar a célula anterior com Shift+← e então usar Shift+↓ fez o Word voltar a selecionar um trecho **dentro da célula de origem**. Na amostra, a acessibilidade informou “entido 27”. Isso exige preservar a posição textual original, além das posições das células. A CellSelection atual guarda apenas a âncora e a extremidade de células; a nova navegação retangular não resolve essa transição.

![Word: seleção inversa retorna a um trecho de texto](screenshots/ux-2026-12-02/word-celulas-selecao-inversa-retorno-texto.png)

Também permanece aberta a saída pelos limites da tabela. Na amostra de uma linha, Shift+← após a seleção progressiva alcançou a tabela inteira e a região após ela no Word. Essa transição não deve inserir parágrafos ou alterar o documento apenas para representar a seleção. Mesclagens, direção RTL e passagem entre tabelas também precisam de comparação específica.

### Validação

Repeti no editor a extensão para três colunas, a redução até uma célula e os retângulos com origem a 90° e 270°. As amostras temporárias no Word foram apenas selecionadas, sem alterações de conteúdo; a aba de teste do editor foi fechada.

A nova regressão falhou antes da correção (/tmp/dq96_before.log) e passou depois. Ela verifica as sequências nos dois sentidos de rotação, posições de âncora/extremidade, todas as células de cada retângulo e preservação integral do documento. Os testes focados também mantêm a cobertura de Delete, Backspace, digitação e histórico (/tmp/dq96_focused.log).

**836 testes passaram: 619 VM de interface, view e estado, mais 217 Chrome.** Análise estática de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq96_units.log`, `/tmp/dq96_browser.log` e `/tmp/dq96_analyze.log`.

## Rodada 97 — estilos condicionais importados de tabelas

### UX-209 — o editor ignorava o sombreamento do estilo de tabela

Reproduzido com o mesmo DOCX no Word para macOS e no editor. A amostra contém cinco linhas, três colunas, um estilo baseado em outro, cabeçalho azul, primeira coluna verde, canto superior esquerdo laranja e faixas horizontais alternadas. Uma célula tem amarelo aplicado diretamente. Antes, somente o amarelo aparecia no editor; os valores de `tblStylePr` nem eram lidos.

A correção separa a apresentação herdada das propriedades diretas da tabela e das células. O importador preserva as definições de `styles.xml` e armazena os dados necessários ao layout. O compositor resolve as regiões sobre a grade atual: inserir uma linha recalcula as faixas, sem congelar a cor da linha importada. A resolução respeita `basedOn`, opções `tblLook`, tamanhos de faixa, primeiras/últimas linhas e colunas, cantos e formatação direta. Bordas e margens são herdadas por lado; um lado ausente não apaga os outros. Bordas condicionais também participam da altura externa das linhas.

As regras de precedência e ativação foram conferidas na documentação da Microsoft: [ordem das regiões condicionais](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/2ac331d4-cf1e-4fa0-8bca-6da74411e284), [opções de tblLook](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tablelook?view=openxml-3.0.1) e [requisitos para os cantos](https://learn.microsoft.com/el-gr/openspecs/office_standards/ms-oi29500/14452bbe-be4d-4dbb-90e6-3d23ae9361bc). A comparação visual desta rodada cobre a amostra RGB descrita acima; não equivale à certificação de todos os estilos do Word.

### Evidências e experiência real

- [Amostra no Word](screenshots/ux-2026-12-02/word-estilo-tabela-condicional.png).
- [Editor antes: cores do estilo ausentes](screenshots/ux-2026-12-02/estilo-tabela-condicional-antes.png).
- [Editor depois: cabeçalho, coluna, canto e faixas](screenshots/ux-2026-12-02/estilo-tabela-condicional-depois.png).
- [Inserir linha acima recalcula o sombreamento](screenshots/ux-2026-12-02/estilo-tabela-inserir-linha.png).
- [DOCX exportado reaberto no Word](screenshots/ux-2026-12-02/word-estilo-tabela-exportado.png).

No navegador, importei a amostra, acrescentei “— editado” ao texto, inseri uma linha pela faixa, desfiz a inserção e exportei o DOCX. O Word reabriu o resultado com cinco linhas, o texto alterado e as mesmas cores. As janelas de amostra e abas de teste foram fechadas; o documento original aberto no Word não foi editado.

### Validação

O teste inicial falhou mostrando fundos nulos em vez das cores do estilo (`/tmp/dq97_before.log`). Seis regressões VM cobrem a cascata, faixas de tamanho dois e zero, opções explícitas sobre a máscara, cantos, células com extensão de coluna, bordas, transparência direta, inserção de linha, PDF e salvamento síncrono/assíncrono. Os três caminhos de salvamento mantêm `styles.xml` byte a byte e não acrescentam sombreamento direto às células herdadas. Salvar sem editar continua devolvendo os bytes originais.

Uma regressão Chrome verifica as cores computadas do DOM, inserção pela faixa, desfazer/refazer e reabertura do arquivo salvo. **1.265 testes passaram: 1.047 VM de layout, codec e interface; 217 Chrome existentes e a nova regressão Chrome.** Logs: `/tmp/dq97_units.log`, `/tmp/dq97_browser.log`, `/tmp/dq97_chrome_focused.log`. Análise estática de `lib`, `test` e `example/office_editor` sem problemas (`/tmp/dq97_analyze.log`).

A execução ampla também revelou uma fragilidade do teste de numeração: ele confundia o arquivo temporário `~$...docx` do Word com um segundo documento do corpus. O filtro agora ignora arquivos de bloqueio, mantendo a validação do documento real.

### Pendências de estilos de tabela

Esta rodada não adiciona a galeria nem as seis opções visuais da faixa. Ainda faltam a cascata de `pPr`/`rPr` dos estilos de tabela, cores de tema com tint/shade, padrões de sombreamento e condições explícitas `cnfStyle`. A apresentação de bordas, margens, alinhamento vertical e direção de célula passa pelo resolvedor, mas a inspeção manual desta rodada se concentrou nas cores e no fluxo de edição/exportação.

Também precisa ser revisto o comando “Sem cor” sobre estilos herdados: o código atual remove a formatação direta e, portanto, revela a cor herdada. É necessário comparar esse comando com o Word e definir a substituição explícita apropriada. A galeria não deve ser declarada concluída enquanto os efeitos de texto e esses controles continuarem pendentes.

## Rodada 98 — “Sem cor” sobre estilos de tabela

### UX-210 — remover sombreamento fazia reaparecer a cor herdada

No Word para macOS, apliquei **Design da Tabela → Sombreamento → Sem Cores** à segunda célula do cabeçalho azul da amostra da rodada 97. A célula ficou sem fundo; as demais mantiveram suas cores. Salvei apenas a amostra temporária e inspecionei seu DOCX: o Word grava `<w:shd w:val="clear" w:color="auto" w:fill="auto"/>`. Portanto, remover `shading` do modelo não representa esse comando: a ausência permite que o estilo volte a pintar a célula.

O comando do editor agora grava essa substituição explícita no formato Word e `background: transparent` na apresentação. Isso também impede que fundos legados de células coladas em HTML/CSS reapareçam. O restante dos atributos, texto e seleção é preservado. A pendência “Sem cor” registrada na rodada 97 está corrigida.

### Validação visual e salvamento

- [Sem Cores aplicado no Word](screenshots/ux-2026-12-02/word-tabela-sem-cor.png).
- [Sem cor aplicado no editor](screenshots/ux-2026-12-02/editor-tabela-sem-cor.png).
- [Arquivo exportado pelo editor reaberto no Word](screenshots/ux-2026-12-02/word-tabela-sem-cor-exportado.png).

No navegador, a paleta removeu o azul herdado da célula escolhida. **Cmd+Z** restaurou o azul e **Cmd+Shift+Z** restaurou a transparência, confirmada também pelo estilo computado do DOM. A exportação abriu no Word com a célula transparente e as outras cores preservadas. As amostras foram fechadas; o documento original aberto no Word não foi alterado.

### Testes

A regressão falhou antes da correção: as células selecionadas continuavam azuis (`/tmp/dq98_before.log`). Os testes agora cobrem um retângulo de células com estilo herdado, preservação da seleção, células externas, exportação/reabertura e fundos CSS legados. O teste Chrome usa os botões da paleta, verifica as cores efetivas, desfazer/refazer e salvamento.

**1.268 testes distintos passaram: 1.049 VM e 219 Chrome.** A execução VM ampla passou 1.048 casos e apontou uma expectativa antiga de `null` no teste de seleção invertida. Essa expectativa foi atualizada para a transparência explícita do Word, e os 39 testes do arquivo passaram novamente. Logs: `/tmp/dq98_units.log`, `/tmp/dq98_focused.log` e `/tmp/dq98_browser.log`. Análise estática sem problemas (`/tmp/dq98_analyze.log`).

A galeria de estilos de tabela, a cascata de texto dos estilos e as demais pendências registradas continuam abertas; esta rodada corrige especificamente a remoção de sombreamento.

## Rodada 99 — tipografia dos estilos de tabela importados

### UX-211 — fonte e alinhamento do estilo da tabela eram ignorados

A comparação usou o mesmo DOCX no Word para macOS e no editor: base Courier New 14 pt, itálico vermelho e alinhamento à direita; cabeçalho Courier New 18 pt, negrito azul e centralizado. A segunda célula do cabeçalho tem uma exceção direta em Arial 10 pt sem negrito. Antes da correção, o importador só considerava `tcPr` dos estilos condicionais; `pPr` e `rPr` não participavam da apresentação.

O importador agora lê as propriedades de parágrafo e de texto, inclusive regiões sem `tcPr`, e resolve a cadeia `basedOn` e as regiões condicionais na grade importada. A ordem é padrões do documento, estilo da tabela, estilo de parágrafo, estilo de caractere e formatação direta. A amostra confirma que as exceções continuam prevalecendo. Recuos e espaçamentos são combinados por campo; `firstLine` explícito substitui `hanging`, inclusive quando vale zero. As regras foram confrontadas com a documentação Microsoft sobre [hierarquia dos estilos](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/f20aa1bd-46a8-4833-bf1c-ee47082e12ba) e [precedência das regiões condicionais](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/2ac331d4-cf1e-4fa0-8bca-6da74411e284).

### Edição, controles e salvamento

A projeção editável guarda os valores diretos originais e a apresentação herdada. Na exportação, alterações de texto não gravam toda a aparência como formatação direta: `styles.xml` permanece intacto e o parágrafo continua dependente do estilo da tabela. Alterar negrito, tamanho ou alinhamento produz a substituição direta correspondente. Ao copiar um parágrafo para fora da tabela, ou exportar sem o pacote que contém o estilo original, a aparência é materializada para evitar a perda da fonte.

No navegador, conferi a fonte Courier New e o tamanho 18 nos controles da Página Inicial, digitei `!` no primeiro cabeçalho e exportei. Reabri esse resultado no Word: texto alterado, fonte, negrito, cores e alinhamento preservados. Fechei a amostra e a aba de teste; o documento original aberto no Word não foi editado.

- [Referência no Word](screenshots/ux-2026-12-02/word-texto-estilo-tabela.png).
- [Tabela importada no editor](screenshots/ux-2026-12-02/editor-texto-estilo-tabela.png).
- [Resultado editado e exportado, reaberto no Word](screenshots/ux-2026-12-02/word-texto-estilo-tabela-exportado.png).

### Validação e limite desta etapa

A regressão inicial falhou por ausência do alinhamento central (`/tmp/dq99_before.log`). Cinco testes VM cobrem a cascata, exceções diretas, estilos de parágrafo/caractere, regiões somente textuais, recuos, importação síncrona/assíncrona, edição parcial, exportação sem achatar a herança e cópia para fora da tabela. O novo teste Chrome verifica os estilos computados do texto, a fonte na faixa, remoção do negrito, desfazer/refazer e reabertura.

**1.274 testes distintos passaram: 1.054 VM e 220 Chrome.** A suíte Chrome completa passou antes do refinamento para cópia externa; depois dele, os 1.054 testes VM e a nova regressão Chrome passaram novamente. Análise estática de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq99_units.log`, `/tmp/dq99_browser.log`, `/tmp/dq99_chrome_focused.log` e `/tmp/dq99_analyze.log`.

A tipografia é resolvida **na importação**. Ainda falta atualizar essa projeção durante alterações estruturais que mudem a região da célula, como inserir uma linha antes do cabeçalho, e durante troca do estilo/opções da tabela. Cores e bordas já têm atualização dinâmica pela rodada 97; a tipografia ainda não. Copiar entre tabelas de estilos diferentes também exige tratar o contexto de destino. A galeria e suas opções não estão concluídas; essa pendência continua bloqueando a declaração de paridade com o Word.

## Rodada 100 — tipografia acompanha alterações estruturais da tabela

### UX-212 — antiga linha de cabeçalho mantinha a fonte ao virar linha de dados

Comparei a inserção de uma linha acima do cabeçalho no Word para macOS e no editor, usando o DOCX da rodada 99. No Word, a antiga primeira linha passa a usar Courier New 14 pt, itálico vermelho e alinhamento à direita; a exceção Arial 10 pt permanece. O editor agora recalcula a região da célula e reproduz essa mudança. A linha nova recebe a tipografia do cabeçalho. Digitei `Novo` nessa linha e inseri outra acima: o texto digitado também passou ao estilo de dados, sem ficar preso à formatação anterior.

A atualização funciona no corpo, no cabeçalho/rodapé e durante a edição de caixas de texto. As propriedades diretas são recuperadas da apresentação anterior antes da troca de região. Links, objetos inline e posições de seleção são preservados; a atualização participa da mesma operação de desfazer. A exportação mantém a herança do estilo, sem gravar fonte, tamanho e alinhamento herdados como exceções diretas em cada trecho.

A grade lógica agora considera colunas omitidas no início e no fim das linhas. A resolução de texto também considera células mescladas verticalmente que alcançam a última linha. Isso evita aplicar estilos de primeira/última coluna ou última linha ao lugar errado.

- [Inserção de linha no Word](screenshots/ux-2026-12-02/word-tabela-tipografia-inserir-linha.png).
- [Mesma operação no editor](screenshots/ux-2026-12-02/editor-tabela-tipografia-inserir-linha.png).

### Validação

Seis testes VM novos cobrem inserção e exclusão de cabeçalho, texto digitado em linha nova, exceções diretas, links, imagem inline, seleção de células, desfazer/refazer, colunas omitidas, mesclagem vertical e exportação/reabertura. Três testes Chrome novos verificam a atualização visual no corpo, no cabeçalho e na caixa de texto. Nos dois últimos, a primeira execução encontrou apenas uma expectativa numérica inadequada (`14.0pt` no VM versus `14pt` em JavaScript); a expectativa foi corrigida e o tamanho computado também foi verificado.

**1.283 testes distintos passaram: 1.060 VM (`layout`, `office`, `ui`) e 223 Chrome nas três suítes do editor, executadas serialmente.** Análise estática de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq100_units.log`, `/tmp/dq100_browser.log`, `/tmp/dq100_regions.log` e `/tmp/dq100_analyze.log`.

### Pendências observadas

A galeria de estilos e suas opções continuam incompletas. Alterar globalmente definições de estilos de parágrafo/caractere e copiar conteúdo entre tabelas com contextos diferentes ainda exigem atualizar o contexto de destino; esta rodada não conclui esses fluxos. Documentos Delta antigos sem os metadados de herança também não ganham esse contexto retroativamente.

Na comparação visual, a altura da linha vazia inserida ainda difere do Word. A causa precisa ser confirmada com as propriedades da linha; não foi tratada como resolvida nesta rodada. A seleção após inserir acima também permanece na linha original no editor, enquanto na amostra do Word foi para a linha nova. Essas diferenças permanecem registradas para a próxima correção. O documento original aberto no Word não foi alterado; somente a amostra temporária foi usada e descartada. A aba de teste foi fechada.

## Rodada 101 — altura e seleção da linha inserida

### UX-213 — inserir acima/abaixo descartava a altura da linha de referência

No Word para macOS, abri Propriedades da Tabela → Linha antes e depois de inserir acima. A linha original e a linha nova apresentam **1,06 cm, Pelo menos**, correspondentes aos 600 twips do arquivo. A nova linha inteira fica selecionada. O comando do editor criava uma linha sem propriedades de altura e mantinha a seleção antiga, explicando as duas diferenças registradas na rodada 100.

`Inserir linha acima/abaixo` agora copia a altura explícita e sua regra, sem reutilizar identificadores ou XML da linha original, e seleciona as células da nova linha. A inserção e a seleção fazem parte de uma única transação, com rolagem para o resultado. Desfazer recupera o documento e a seleção anteriores; refazer seleciona novamente a linha nova. A tipografia condicional continua se atualizando pela rodada 100.

No navegador, importei a mesma amostra, cliquei em uma célula, usei Tabela Layout → Acima e abri as propriedades da nova linha: **1,06 cm, Pelo menos**. A altura renderizada da célula foi 41,33 px, incluindo bordas. A seleção é desenhada por sobreposições separadas das células; não é um atributo `aria-selected` no elemento da célula.

- [Altura da nova linha no Word](screenshots/ux-2026-12-02/word-linha-inserida-altura.png).
- [Altura da nova linha no editor](screenshots/ux-2026-12-02/editor-linha-inserida-altura.png).

### Validação e escopo

A regressão falhou antes da correção porque a linha inserida não tinha `heightTwips` (`/tmp/dq101_before.log`). O novo teste VM cobre acima/abaixo, linha vazia, seleção da linha, desfazer/refazer e altura após exportação/reabertura. O teste Chrome existente foi ampliado para conferir altura renderizada e persistência da seleção após os eventos assíncronos de foco, inclusive as três sobreposições visuais de seleção.

**1.284 testes distintos passaram: 1.061 VM (`layout`, `office`, `ui`) e 223 Chrome nas três suítes do editor, executadas serialmente.** Análise estática de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq101_units.log`, `/tmp/dq101_browser.log`, `/tmp/dq101_chrome_focused.log` e `/tmp/dq101_analyze.log`.

Esta correção trata os comandos de inserir acima/abaixo. A inserção por Tab no fim da tabela usa outro caminho e ainda precisa da mesma comparação de altura com o Word. Inserções envolvendo mesclagens e seleção de várias linhas também continuam exigindo comparação específica. As pendências da galeria e dos contextos de estilos registradas na rodada 100 permanecem. O documento original do usuário no Word não foi editado; a amostra temporária foi fechada sem salvar, e a aba de teste foi encerrada.

## Rodada 102 — Tab preserva a altura da última linha

### UX-214 — linha acrescentada por Tab perdia a altura definida

Comparei o mesmo DOCX no Word para macOS e no editor. No Word, Tab na última célula cria a sexta linha, posiciona o cursor na primeira célula e mantém **1,06 cm, Pelo menos** nas propriedades da linha. O caminho de Tab do editor já colocava o cursor no destino correto, mas criava a linha com propriedades de altura vazias. A regressão reproduziu essa ausência antes da correção (`/tmp/dq102_before.log`).

A inserção por Tab agora usa a mesma cópia de altura/regra dos comandos Acima/Abaixo, preservando seu comportamento de colocar o cursor na primeira célula. A transação também solicita rolagem para a nova linha. As células novas mantêm as larguras e propriedades de célula já suportadas, mas deixam de copiar `id`, `cellId` e metadados de assinatura/posição da célula original. O plugin de identidade atribui IDs novos, evitando reutilizar a identidade de uma célula importada.

No navegador, cliquei na última célula, pressionei Tab e digitei `x`: o texto apareceu na primeira célula da sexta linha. Conferi **1,06 cm, Pelo menos** na faixa e no diálogo; a célula renderizada mede 41,33 px com bordas. O Word original do usuário ficou intacto; fechei a amostra temporária sem salvar e encerrei a aba de teste.

- [Linha criada por Tab no Word](screenshots/ux-2026-12-02/word-linha-tab-altura.png).
- [Linha criada por Tab e editada no navegador](screenshots/ux-2026-12-02/editor-linha-tab-altura.png).

### Validação e pendências

O novo teste VM cobre altura mínima/exata, largura, identidades novas, cursor, desfazer e exportação/reabertura. O novo teste Chrome aciona o evento de teclado Tab com foco na página e verifica altura renderizada, tipografia condicional, IDs únicos, Shift+Tab, desfazer/refazer e DOCX exportado. A amostra manual confirma altura mínima; altura exata foi validada automaticamente.

**1.314 testes distintos passaram: 1.090 VM (`layout`, `office`, `ui` e `view/editor_view_test.dart`) e 224 Chrome nas três suítes do editor, executadas serialmente.** O total inclui 28 testes existentes da superfície de edição acrescentados ao escopo desta execução; não são 28 testes novos. Análise estática de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq102_units.log`, `/tmp/dq102_browser.log`, `/tmp/dq102_chrome_focused.log` e `/tmp/dq102_analyze.log`.

A cópia de formatação direta de parágrafos ao acrescentar linhas ainda precisa de comparação própria com o Word. Também permanecem as pendências de inserção sobre mesclagens/seleção de várias linhas e da galeria de estilos. Esta rodada fecha a pendência de altura por Tab registrada na rodada 101, sem declarar esses outros fluxos concluídos.

## Rodada 103 — seis opções de estilo na aba Design da Tabela

### UX-215 — opções de aparência ausentes da faixa contextual

A aba do editor oferecia sombreamento e bordas, mas faltavam as seis opções presentes no Word: **Linha de Cabeçalho, Linha de Totais, Primeira Coluna, Última Coluna, Linhas em Tiras e Colunas em Tiras**. Implementei as seis caixas de seleção em duas colunas e três linhas, com estado ligado à tabela ativa. Os controles atuam também em tabelas no cabeçalho e no texto de uma caixa.

No Word para macOS, desmarquei Linha de Cabeçalho e depois Linhas em Tiras no DOCX de referência. O primeiro comando retirou a aparência de cabeçalho e mudou a tipografia; o segundo retirou as faixas alternadas. A primeira coluna verde e a célula amarela com formatação direta permaneceram. Repeti as mesmas ações no navegador e conferi esses resultados. Linha de Totais controla a aparência da última linha; não insere uma linha nem calcula valores. Linha de Cabeçalho controla a aparência da primeira linha e permanece independente da opção de repetir o cabeçalho na impressão.

As opções alteram `tblLook` da tabela inteira, sincronizando máscara e booleanos explícitos e preservando atributos/bits desconhecidos. A mudança não grava a aparência herdada como formatação direta. Cada alternância tem sua própria etapa de desfazer e preserva a seleção. Os controles refletem desfazer/refazer e o estado após reabrir o DOCX.

### Responsividade e teclado

O grupo se recolhe quando falta largura e permanece recolhido na faixa de uma linha. O painel oferece as mesmas seis caixas, sem cortar as linhas inferiores. No navegador, Espaço alternou o cabeçalho na faixa normal e no painel; Escape fechou o painel e devolveu o foco ao botão do grupo. O teste automático cobre largura de 560 px e faixa de uma linha em 1.400 px.

- [Word com Linha de Cabeçalho desmarcada](screenshots/ux-2026-12-02/word-opcoes-estilo-sem-cabecalho.png).
- [Mesmo estado no editor](screenshots/ux-2026-12-02/editor-opcoes-estilo-sem-cabecalho.png).
- [Opções no painel da faixa de uma linha](screenshots/ux-2026-12-02/editor-opcoes-estilo-faixa-unica.png).

### Validação e limites

Três testes VM novos cobrem as seis flags, inversão das flags de faixas, precedência dos booleanos explícitos, XML opcional inválido, seleção de células, preservação da configuração de repetição de cabeçalho, efeitos visuais/textuais, formatação direta, histórico e exportação sem alterar `styles.xml`. Quatro testes Chrome novos cobrem os controles no corpo, no cabeçalho e na caixa de texto, aparência computada, reabertura, estados de checkbox e painel responsivo com Escape.

**1.321 testes distintos passaram: 1.093 VM (`layout`, `office`, `ui` e `view/editor_view_test.dart`) e 228 Chrome nas três suítes do editor, executadas serialmente.** Análise estática de `lib`, `test` e `example/office_editor` sem problemas. A verificação de ícones confirmou 131 classes e os assets de fonte/CSS/atribuição. Logs: `/tmp/dq103_units.log`, `/tmp/dq103_browser.log`, `/tmp/dq103_chrome_focused.log`, `/tmp/dq103_regions.log` e `/tmp/dq103_analyze.log`.

Esta rodada entrega as opções de aparência do estilo já associado à tabela. A **galeria para escolher/trocar estilos de tabela continua pendente**, assim como a validação completa de temas e dos contextos de estilos copiados entre tabelas. Em uma tabela cujo estilo não define determinada região, ligar a opção pode não alterar sua aparência, como ocorre com uma opção sem propriedades aplicáveis. A paridade completa não está demonstrada. A amostra do Word foi fechada sem salvar; a faixa do navegador voltou ao modo clássico antes de encerrar a aba de teste.

## Rodada 104 — galeria responsiva dos estilos de tabela do documento

### UX-216 — faltava escolher o estilo da tabela

A aba Design da Tabela agora oferece cartões para os estilos de tabela presentes no `styles.xml`, com miniaturas, identificação do estilo ativo, navegação entre cartões e painel **Mais estilos de tabela**. O catálogo reutiliza a resolução de herança do importador, conserva a ordem por prioridade/declaração e acompanha cópias e serialização do histórico. Aplicar um cartão troca a identidade do estilo e sua apresentação herdada; não converte cores, bordas ou tipografia herdadas em formatação direta.

Comparei no Word para macOS a troca de **Exemplo condicional** para **Base condicional** na amostra de cinco linhas. O Word retirou o cabeçalho azul/laranja, mudou a tipografia herdada para Courier New 14 pt, itálico, vermelho e alinhamento à direita, mantendo a exceção Arial 10 pt e a célula amarela aplicada diretamente. Repeti a troca no navegador e conferi o mesmo resultado. A definição original de `styles.xml` permanece idêntica após exportar e reabrir; `tblStyle` passa a indicar o estilo escolhido. Cada troca constitui uma etapa de desfazer e não altera as opções `tblLook`.

O grupo **Estilos de Tabela** se recolhe quando falta espaço e na faixa de uma linha. No navegador, abri o painel, usei Tab e Enter para aplicar o segundo cartão e confirmei o estado ativo. Escape no painel Mais estilos devolve o foco ao botão Mais; outro Escape no grupo recolhido devolve o foco ao botão Estilos de Tabela. Os testes cobrem a faixa de 560 px, o modo de uma linha, além de tabelas no cabeçalho e no texto da caixa.

### UX-217 — aplicar estilo a tabela sem estilo congelava a fonte anterior

A nova regressão reproduziu uma tabela importada sem `tblStyle` que mantinha 12 pt ao receber um estilo de 18 pt (`/tmp/dq104_unstyled_before.log`). A importação só registrava a origem direta/herdada dos runs quando já existia tipografia de estilo de tabela. Passei a registrar essa origem e o contexto de texto em todas as tabelas importadas. Assim, a troca posterior substitui os valores herdados, preservando Arial 10 pt quando explicitamente aplicado. A regressão verifica fonte, tamanho e desfazer.

### UX-218 — faixa alternada começava na linha errada ao trocar estilo

O Word mostrou faixas azuis nas linhas 1, 3 e 5 ao escolher Base condicional, embora Linha de Cabeçalho continuasse marcada: esse estilo não define região de cabeçalho. O resolvedor do editor excluía a primeira linha apenas pela flag, deslocando as faixas. Agora a exclusão da primeira/última linha depende também da existência da respectiva região de estilo. A comparação manual e a regressão de exportação/reabertura confirmam a sequência observada.

### Evidências e validação

- [Troca para Base condicional no Word](screenshots/ux-2026-12-02/word-galeria-tabela-base.png).
- [Mesmo estilo no editor](screenshots/ux-2026-12-02/editor-galeria-tabela-base.png).
- [Galeria acessível na faixa de uma linha](screenshots/ux-2026-12-02/editor-galeria-tabela-recolhida.png).

**1.328 testes distintos passaram: 1.096 VM (`layout`, `office`, `ui` e `view/editor_view_test.dart`) e 232 Chrome nas três suítes do editor, executadas serialmente.** Foram acrescentados três testes VM e quatro Chrome. A análise de `lib`, `test` e `example/office_editor` não encontrou problemas. A verificação de ícones confirmou as 131 classes e assets. Logs: `/tmp/dq104_units.log`, `/tmp/dq104_browser.log`, `/tmp/dq104_focused.log`, `/tmp/dq104_chrome_focused.log` e `/tmp/dq104_analyze.log`.

A amostra do Word foi fechada sem salvar. A faixa do navegador voltou ao modo clássico e a aba temporária foi fechada.

### Pendências

A galeria desta rodada oferece **os estilos já definidos no documento**. O catálogo completo de estilos predefinidos do Word, inclusive para documentos novos sem estilos de tabela, continua pendente; nesses documentos o grupo informa a ausência de estilos. Também continuam pendentes a resolução completa de cores de tema, edição/criação de definições de estilos de tabela, equivalência de todos os detalhes das miniaturas, migração de Deltas antigos sem metadados de herança e cópia entre contextos de estilos diferentes. A correção de faixas foi verificada para as linhas; a equivalência das combinações de faixas verticais ainda exige comparação própria. Não há declaração de paridade completa.

## Rodada 105 — estilos básicos em documentos novos e largura preservada no Word

### UX-219 — documentos novos não tinham estilos de tabela

Documentos novos agora incluem seis definições: **Tabela com grade, Tabela de Grade Clara, Simples Tabela 1, Simples Tabela 2, Simples Tabela 3 e Tabela Simples 4**. São estilos de tabela reais em `styles.xml`, com propriedades de parágrafo, bordas, regiões condicionais e faixas; a galeria não aplica somente cores diretamente nas células. Os nomes internos padronizados recebem os rótulos em português, preservando nomes personalizados diferentes.

Criei uma tabela temporária 3 × 3 no Word para macOS, selecionei as variações básicas e salvei `/tmp/dq105-estilos-basicos.docx` para conferir as definições produzidas pelo Word. As seis definições entregues são independentes de IDs localizados da tabela normal; incorporam as margens de célula 108/0 twips e mantêm os valores RGB de fallback dos atributos de tema. O documento original do usuário não foi alterado.

A amostra condicional dos testes foi ajustada para continuar isolando seus dois estilos personalizados, removendo os estilos básicos do pacote gerado antes de inserir suas definições. Documentos DOCX importados continuam usando seu próprio catálogo: esta rodada não injeta automaticamente a biblioteca em arquivos de origem.

### UX-220 — opções e estilo iniciais divergiam do Word

No Word, a tabela nova iniciou com **Tabela com grade**, Linha de Cabeçalho, Primeira Coluna e Linhas em Tiras ativados. O editor inseria uma tabela sem estilo e sem `tblLook`. A inserção agora grava `04A0` e associa Tabela com grade quando essa definição está disponível no catálogo, incluindo a apresentação herdada e o contexto de texto. As bordas desse estilo são de ½ pt. As opções continuam independentes da repetição de cabeçalho na impressão.

### UX-221 — tabela nova encolhia ao abrir o DOCX no Word

O teste manual de exportação encontrou uma divergência que os testes de reabertura apenas no editor não detectavam: a tabela ocupava a largura útil no navegador, mas encolhia ao conteúdo no Word. A inspeção do arquivo confirmou `<w:tblGrid/>` vazio e ausência de larguras preferenciais nas células.

A inserção agora divide a área disponível entre as colunas e grava tanto `colWidths`/`tblGrid` quanto `tcW` em cada célula. A área vem da projeção da seção ativa; dentro de uma caixa usa sua área interna e, em tabela aninhada, a área interna da célula externa. Mantém a largura automática de tabela usada pelo Word, com preferências explícitas de coluna. A segunda exportação abriu no Word com três colunas de larguras preservadas, cabeçalho em negrito e faixas cinza. Também reabri o arquivo no navegador e conferi o estilo ativo e a galeria com seis cartões.

### Evidências e validação

- [Tabela de Grade Clara em documento novo do Word](screenshots/ux-2026-12-02/word-tabela-nova-grade-clara.png).
- [Tabela nova estilizada no navegador](screenshots/ux-2026-12-02/editor-tabela-nova-simples.png).
- [Falha de largura na primeira exportação](screenshots/ux-2026-12-02/word-tabela-nova-largura-antes.png).
- [Largura preservada na segunda exportação aberta no Word](screenshots/ux-2026-12-02/word-tabela-nova-exportada.png).
- [Seis estilos preservados na reabertura no editor](screenshots/ux-2026-12-02/editor-seis-estilos-basicos.png).

**1.334 testes distintos passaram: 1.098 VM (`layout`, `office`, `ui` e `view/editor_view_test.dart`) e 236 Chrome nas três suítes do editor, executadas serialmente.** Foram acrescentados dois testes VM e quatro Chrome. Cobrem catálogo inicial, rótulos, bordas, faixas, tipografia, exportação/reabertura dos seis estilos, inserção pela faixa, opções iniciais, desfazer/refazer e largura em colunas, caixas e células. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs finais: `/tmp/dq105_units.log`, `/tmp/dq105_browser.log` e `/tmp/dq105_analyze.log`; verificações focadas: `/tmp/dq105_focused.log`, `/tmp/dq105_chrome_focused.log` e `/tmp/dq105_width_before.log` (este último já verifica a correção de largura).

Os arquivos de exportação de teste estão em Downloads com o prefixo `dq105-documento-novo`. Fechei as amostras do Word e a aba temporária do editor.

### Pendências observadas

A **Tabela Simples 5** depende de fonte de tema e ainda não foi incluída, assim como as famílias coloridas e o catálogo completo do Word. A resolução de temas e a disponibilização segura dos estilos básicos em DOCX importados continuam pendentes. As capturas também mostram uma diferença entre o alinhamento da borda esquerda da tabela e o início do texto externo no Word; esta rodada corrige a largura, não demonstra equivalência desse posicionamento. Ao abrir o Delta de teste, o cabeçalho da demonstração permaneceu, fluxo que requer correção própria. Nenhum desses itens está considerado concluído.

## Rodada 106 — abrir Delta sem conteúdo e página herdados

### UX-222 — cabeçalho e rodapé da demonstração reapareciam ao abrir Delta — corrigido

Na rodada 105, abrir um Delta contendo somente um parágrafo manteve o cabeçalho `PREFEITURA MUNICIPAL — Secretaria de Administração` e o rodapé da demonstração. O problema também chegava ao DOCX exportado. A importação substituía o corpo, mas deixava as regiões ausentes, acionando os textos padrão configurados na montagem do editor.

O comando **Arquivo → Abrir Delta** agora fornece cabeçalho e rodapé explicitamente vazios. Isso funciona tanto para o envelope `{ "ops": [...] }` quanto para uma lista de operações. A mudança fica no comando de abertura de arquivo; não altera o contrato da API genérica `openDocument`.

### UX-223 — geometria do documento anterior contaminava o Delta — corrigido

Como o Delta não descreve a página, o comando agora inicia a configuração padrão do editor (A4, margens de 2 cm), em vez de manter orientação, margens, colunas e cor da página anterior. A regressão cobre também abertura durante edição de cabeçalho, descarte de variantes de primeira página/paridade e exportação sem reutilizar o pacote DOCX anterior.

### Verificação no navegador e no Word

Abri uma aba nova em `localhost:8080`, confirmei que a demonstração continha as regiões e abri `/tmp/dq105-documento-novo.json` pelo seletor real. A página passou a mostrar somente **Teste de estilos de tabela** e a contagem de cinco palavras. Exportei o DOCX pelo botão e abri o resultado no Microsoft Word: uma página, cinco palavras, sem o cabeçalho e rodapé da demonstração. A inspeção do pacote confirmou texto apenas em `word/document.xml`; as regiões exportadas estavam vazias. Fechei a amostra e a aba temporária.

![Delta aberto sem conteúdo herdado](screenshots/ux-2026-12-02/editor-delta-sem-regioes-herdadas.png)

![Exportação do Delta aberta no Word](screenshots/ux-2026-12-02/word-delta-sem-regioes-herdadas.png)

### Validação

**1.335 testes distintos passaram: 1.099 VM e 236 Chrome**, com as três suítes de navegador executadas serialmente. Acrescentei uma regressão de isolamento de documento e ampliei a existente para verificar regiões e exportação. As exportações síncrona e assíncrona são reimportadas e inspecionadas. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq106_units.log`, `/tmp/dq106_browser.log`, `/tmp/dq106_analyze.log`.

O Delta continua sendo um formato de corpo, sem persistência de cabeçalhos, rodapés e configuração de página. Esta rodada elimina a contaminação na abertura; não acrescenta essas informações ao formato. Permanecem as pendências de estilos, temas e alinhamento de tabelas descritas na rodada 105.

## Rodada 107 — modo de compatibilidade e alinhamento de tabelas exportadas

### UX-224 — DOCX novos abriam em modo antigo e deslocavam tabelas — corrigido

A diferença observada na rodada 105 tinha uma causa no pacote exportado: documentos novos não continham a declaração de `compatibilityMode`. A documentação [MS-DOCX da Microsoft](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-docx/90138c4d-eb18-4edc-aa6c-dfb799cb1d0d) define 12 como padrão e 15 para o conjunto atual de recursos. O arquivo de comparação criado pelo Word declarava 15; o exportado pelo editor não tinha parte de configurações e abria com **Modo de Compatibilidade** no título.

Fiz uma comparação controlada no Word: copiei a exportação da rodada 105, acrescentando somente a parte de configurações, seu relacionamento e tipo de conteúdo, com modo 15. O texto externo continuou na mesma posição, mas a borda esquerda passou a acompanhar esse texto; anteriormente, a borda ficava aproximadamente uma margem de célula à esquerda. Não foi necessário introduzir recuo artificial nas tabelas.

`OfficeDocxCodec.exportDocument` agora declara modo 15 em uma parte de configurações válida. As opções de cabeçalhos pares/ímpares compartilham essa parte sem apagar a compatibilidade. As rotas de edição de documentos importados preservam as configurações de origem, sem converter silenciosamente documentos antigos.

### Verificação pelo fluxo real

Em uma aba nova, abri o Delta de teste, inseri uma tabela 3 × 3 pela faixa e digitei **Nome**, **Quantidade** e **Valor**, navegando com Tab. Exportei pelo botão DOCX e abri o resultado no Word. A amostra abriu sem “Modo de Compatibilidade”, com a borda alinhada ao parágrafo externo e as três colunas preservadas. Reabri o DOCX no editor e confirmei o conteúdo. Fechei as amostras temporárias.

![Tabela no editor antes de exportar](screenshots/ux-2026-12-02/editor-tabela-exportacao-moderna.png)

![Tabela exportada aberta no Word](screenshots/ux-2026-12-02/word-tabela-exportacao-moderna.png)

A comparação isolada de modo, usando o arquivo antigo da rodada 105, está em [word-tabela-modo15-comparacao.png](screenshots/ux-2026-12-02/word-tabela-modo15-comparacao.png). Ela mantém propositalmente o cabeçalho herdado daquele arquivo, já corrigido para novas aberturas de Delta na rodada 106.

### Validação e limite

**1.337 testes distintos passaram: 1.101 VM e 236 Chrome**, executando as suítes de navegador serialmente. Dois novos testes cobrem a parte relacionada, tipo de conteúdo, modo 15, combinação com cabeçalhos pares/ímpares e preservação dos modos 12, 14 e 15 nas três rotas de edição/exportação. Análise sem problemas. Logs: `/tmp/dq107_units.log`, `/tmp/dq107_browser.log`, `/tmp/dq107_analyze.log`.

Esta correção resolve a divergência da exportação de documentos novos. O compositor ainda não diferencia o deslocamento legado das tabelas de documentos importados em modos anteriores a 15; essa pendência permanece aberta. Também continuam pendentes estilos de tabela adicionais e resolução completa de temas.

## Rodada 108 — alinhamento de tabelas importadas em modos antigos

### UX-225 — compositor ignorava o modo de compatibilidade das tabelas — corrigido nos casos verificados

O leitor agora interpreta `w:compat/w:compatSetting` com nome `compatibilityMode` e URI do Word; quando ausente, usa o padrão 12. A importação síncrona e assíncrona leva esse dado para a apresentação da tabela. O compositor diferencia tabelas antigas das de modo 15, preservando o dado original na exportação.

Comparei no Word uma amostra de modo 12 com alinhamento à esquerda, recuo de 360 twips, margem de célula de 300 twips, centralização e alinhamento à direita. Em tabelas de nível superior, o deslocamento legado considera a margem da célula inicial à esquerda ou a margem da célula final à direita; a centralização permanece sobre a grade. Uma segunda amostra confirmou que a margem direta da primeira célula substitui a margem padrão nesse cálculo. O ajuste não é aplicado novamente às tabelas aninhadas. O cache de composição distingue esse contexto.

### Verificação de UX e persistência

Abri as duas amostras no Microsoft Word e no editor pelo seletor de DOCX. As bordas e o texto agora apresentam os deslocamentos relativos observados no Word: o primeiro texto acompanha o parágrafo externo quando não há recuo; com recuo, ambos se afastam pela medida declarada. A tabela centralizada permanece no centro, e a alinhada à direita avança sua borda pela margem interna. A tabela dentro da célula mantém a borda no início do conteúdo dessa célula.

![Referência de alinhamentos no Word](screenshots/ux-2026-12-02/word-tabelas-alinhamento-legado.png)

![Mesmos alinhamentos no editor](screenshots/ux-2026-12-02/editor-tabelas-alinhamento-legado.png)

Na segunda amostra, digitei **editado** na primeira célula e exportei pelo botão DOCX. O pacote salvo contém o texto novo e continua declarando modo 12. As partes preservadas não são convertidas para modo 15. As amostras temporárias do Word e a aba do navegador foram fechadas.

### Divergência adicional encontrada — ajuste automático da tabela aninhada

A segunda comparação também revelou uma diferença de largura: o Word expande a grade aninhada muito estreita para acomodar palavras, enquanto o editor mantém as larguras declaradas e quebra o texto. Portanto, as capturas abaixo comprovam a posição inicial corrigida, mas **não** equivalência de largura, quebra de texto ou altura da tabela aninhada. Esse ajuste automático continua pendente.

![Margem direta e tabela aninhada no Word](screenshots/ux-2026-12-02/word-legado-margem-celula-aninhada.png)

![Margem direta corrigida e largura aninhada ainda divergente](screenshots/ux-2026-12-02/editor-legado-margem-celula-aninhada.png)

### Validação e limites

Quatro regressões cobrem configuração ausente e modos 12, 14 e 15, importação síncrona/assíncrona, recuo, margens de tabela/célula, alinhamento à esquerda/centro/direita, aninhamento e reabertura após exportação. Esta rodada não demonstra paridade para tabelas flutuantes, RTL, exceções de alinhamento por linha ou bordas compostas largas. Tabelas novas inseridas dentro de documentos antigos ainda precisam herdar o modo do documento; o dado tratado aqui vem das tabelas importadas.

**1.341 testes distintos passaram: 1.105 VM e 236 Chrome**, com as suítes de navegador executadas serialmente. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs finais: `/tmp/dq108_units.log`, `/tmp/dq108_browser.log`, `/tmp/dq108_analyze.log`.

## Rodada 109 — tabelas novas herdam a compatibilidade do documento

### UX-226 — primeira tabela inserida em DOCX antigo usava alinhamento moderno — corrigido

Na rodada anterior, o modo estava disponível nas tabelas importadas, mas não no documento. Assim, inserir a primeira tabela em um DOCX antigo não tinha de onde obter a regra de alinhamento. O corpo agora carrega `compatibilityMode`, preenchido pelas importações síncrona e assíncrona, inclusive quando os recursos do pacote não são incluídos no snapshot. Documentos novos do editor usam 15 por padrão.

A inserção consulta o modo no corpo do documento, também quando a edição acontece em cabeçalho ou caixa de texto. A tabela recebe o modo antes da primeira composição. Desfazer/refazer mantém esse dado. Abrir um documento novo depois de um arquivo antigo restaura o padrão moderno, sem herdar a configuração anterior.

### Verificação no navegador e no Word

Abri `/tmp/dq109-legado-sem-tabela.docx`, um documento de modo 12 sem tabelas. Inseri uma tabela 2 × 2 pela faixa, digitei **Primeira** e **Segunda** navegando com Tab e exportei pelo botão DOCX. No editor, o texto da primeira célula acompanha o parágrafo externo e a borda fica uma margem interna à esquerda. Abri a exportação no Word: o mesmo alinhamento foi preservado e o título continuou indicando **Modo de Compatibilidade**, como esperado para esse arquivo. Fechei a amostra e a aba temporária.

![Tabela nova em documento antigo no editor](screenshots/ux-2026-12-02/editor-tabela-nova-documento-legado.png)

![Tabela exportada mantendo o modo antigo no Word](screenshots/ux-2026-12-02/word-tabela-nova-documento-legado.png)

### Validação

**1.348 testes distintos passaram: 1.106 VM e 242 Chrome**, com as suítes de navegador executadas serialmente. Seis novas regressões Chrome cobrem documentos sem tabelas em modo legado implícito ou modo 15, inserção no corpo/cabeçalho/caixa, posição da grade, desfazer/refazer, exportação e abertura posterior de documento novo.

A primeira execução de unidade identificou que a adição do atributo padrão alterava a amostra usada por um teste de assinatura com hash fixo. O teste agora reconstrói explicitamente o documento histórico sem atributos, conservando o hash esperado e o algoritmo. Uma regressão adicional comprova que o atributo de compatibilidade participa da assinatura atual. A suíte completa passou após esse ajuste; não houve mudança no algoritmo de assinatura.

Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs finais: `/tmp/dq109_units.log`, `/tmp/dq109_browser.log`, `/tmp/dq109_analyze.log`. Testes focados de inserção: `/tmp/dq109_focused.log`.

A pendência de herança citada na rodada 108 está corrigida. O ajuste automático de largura das tabelas aninhadas e as demais limitações de composição registradas continuam abertos.

## Rodada 110 — AutoAjuste de tabelas importadas e aninhadas

### UX-227 — grade preferida impedia crescimento pelo conteúdo — corrigido nos cenários verificados

Tabelas Word sem `tblLayout=fixed` usavam a grade declarada como largura rígida. Na amostra aninhada da rodada 108, as três colunas internas de 400 twips quebravam **Nome**, **Quantidade** e **Valor** em várias linhas. O Word expande essas colunas e a primeira célula externa para acomodar as palavras.

A composição agora considera a grade uma preferência e mede a largura mínima do conteúdo também no AutoAjuste implícito. A tabela externa incorpora a largura necessária à aninhada. Colunas que já comportam o conteúdo conservam a preferência; o modo de largura fixa conserva sua regra. O crescimento continua limitado à área disponível.

Na largura percentual, o cálculo redistribui primeiro o espaço entre colunas e aumenta o total somente quando necessário para o conteúdo. Abri no Word uma amostra de largura 50%, grade 1:2:1 e **CABECALHO c0/c1/c2**: o Word distribui as três colunas igualmente, com **CABECALHO** inteiro e o identificador na linha seguinte. O editor reproduz esse resultado. O teste anterior de proporção passou a usar texto curto para isolar a regra 1:2:1; uma regressão separada cobre as palavras maiores.

A regra de largura mínima foi consultada na [documentação Microsoft de GrowAutofit](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.growautofit?view=openxml-3.0.1). A opção que permite crescer além da margem não foi implementada nesta rodada.

### UX-228 — linha vazia extra abaixo de tabela aninhada — corrigido

O parágrafo vazio obrigatório que termina uma célula importada ganhava altura após uma tabela aninhada. O Word não mostrava essa linha extra na amostra. O parágrafo permanece no modelo e mantém sua posição de edição, mas sem altura enquanto vazio. Digitar nele restaura a altura normal; há regressão para esse comportamento.

### Comparação visual e regressões encontradas durante a correção

Reabri as amostras no navegador e comparei com o Word desktop. A tabela interna passa a mostrar as três palavras sem fragmentação e termina junto à borda inferior da primeira linha externa. A amostra percentual reproduz as colunas iguais observadas no Word.

![AutoAjuste da tabela aninhada no editor](screenshots/ux-2026-12-02/editor-autoajuste-aninhado.png)

![AutoAjuste percentual no Word](screenshots/ux-2026-12-02/word-autoajuste-percentual.png)

![AutoAjuste percentual no editor](screenshots/ux-2026-12-02/editor-autoajuste-percentual.png)

A primeira execução completa detectou duas regressões, corrigidas antes da publicação:

- Uma tabela aninhada de largura percentual usava a página como referência ao medir o pai. Agora usa a célula que a contém; o teste de AutoAjuste à Janela, redimensionamento e reabertura DOCX passou novamente.
- Restrições de células mescladas eram repartidas igualmente entre trechos de grade muito desiguais. Isso inflava divisões estreitas e alterava a paginação do TR. A distribuição agora usa o espaço disponível da grade preferida. O corpus mantém 140 páginas, incluindo as 88 páginas da tabela maior, tanto com cache quanto na paginação natural.

### Validação e limites

Quatro novos testes de composição cobrem crescimento por palavras, preservação de largura suficiente/fixa, aninhamento e parágrafo terminal, células mescladas e limite da página. Uma nova regressão cobre a redistribuição percentual. A suíte Chrome existente cobre AutoAjuste à Janela, variação da célula externa, desfazer/refazer, exportação e reabertura.

**1.353 testes distintos passaram: 1.111 VM e 242 Chrome**, com as suítes Chrome executadas serialmente. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs finais: `/tmp/dq110_units_final.log`, `/tmp/dq110_browser_final.log`, `/tmp/dq110_analyze_final.log`. A conferência visual final foi refeita depois das correções de regressão.

Esta rodada não comprova paridade completa de AutoAjuste: crescimento além das margens, exceções por linha, tabelas flutuantes, RTL e todas as combinações de mesclagem continuam exigindo comparação. A hipótese de largura mínima para conteúdo aninhado percentual também merece ampliar as amostras para palavras maiores que a célula externa.

## Rodada 111 — redimensionamento manual preserva AutoAjuste

### UX-229 — mudar uma coluna desativava o AutoAjuste — corrigido

Comparei o marcador de coluna da régua do Word usando a amostra percentual da rodada anterior. Aumentei a primeira coluna e depois solicitei uma largura menor que a palavra **CABECALHO**. O Word manteve a palavra inteira e limitou a redução à largura mínima do conteúdo. O DOCX salvo confirmou que a tabela continuava em AutoAjuste (sem `tblLayout=fixed`) e conservava a largura percentual.

O editor convertia tabelas de AutoAjuste ao Conteúdo ou à Janela para largura fixa ao alterar uma coluna. Isso permitia quebrar a palavra em fragmentos e impedia que a coluna acompanhasse futuras necessidades do conteúdo. Alterações pela régua, borda, campo **Largura** e diálogo de propriedades agora gravam uma largura preferida sem desativar AutoAjuste. O comando explícito **Largura Fixa da Coluna** continua disponível e permanece fixo.

Nos controles da interface, a referência para recalcular uma largura percentual é a área que contém a tabela: página/coluna ou célula externa, usando o grafo da região ativa. A API de operações aceita essa referência como argumento opcional; chamadas externas que não a informem passam a usar largura preferida absoluta, preservando AutoAjuste.

### UX-230 — alterar uma coluna podia restaurar a grade antiga das vizinhas — corrigido

O AutoAjuste implícito do Word também pode produzir larguras diferentes de `tblGrid`. A edição manual agora começa pelas larguras projetadas nesses casos, preservando as colunas vizinhas. Antes, apenas os modos explícitos de AutoAjuste eram reconhecidos como dinâmicos.

### Verificação no navegador e no Word

Abri no editor a amostra salva pelo Word, selecionei a primeira célula e usei **Tabela Layout → Largura** para solicitar 1 cm. A largura efetiva continuou em aproximadamente 2,99 cm, suficiente para **CABECALHO**, e o campo passou a refletir essa medida ao sair dele. As outras colunas não mudaram. Exportei pelo botão DOCX e abri o resultado no Word desktop: as três colunas e as quebras de linha permaneceram equivalentes. Fechei a amostra e a aba temporária.

![Largura manual respeitando o mínimo no editor](screenshots/ux-2026-12-02/editor-coluna-manual-autoajuste.png)

![DOCX exportado reaberto no Word](screenshots/ux-2026-12-02/word-coluna-manual-exportada.png)

### Validação e limites

Oito regressões de unidade exercitam AutoAjuste implícito, explícito ao conteúdo, percentual e largura fixa, pelos caminhos de operação direta e propriedades. Verificam aumento, redução abaixo da palavra e preservação das vizinhas. Duas regressões Chrome usam o campo real da faixa, desfazer/refazer e exportação/reimportação DOCX. O teste anterior que esperava desativação automática foi atualizado para a regra observada no Word.

**1.363 testes distintos passaram: 1.119 VM e 244 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq111_units.log`, `/tmp/dq111_browser_final.log`, `/tmp/dq111_analyze_final.log`. Os testes novos do campo numérico foram ajustados para emitir o evento nativo `change`; o helper de campos de texto tentava selecionar caracteres em um `input type=number`, operação não suportada pelo navegador.

Esta rodada não confirma todos os gestos modificados por Shift/Alt, nem o comportamento de distribuir colunas com todas as combinações de mesclagem. A comparação nativa do marcador usou seu controle de acessibilidade, após o arrasto por coordenadas não produzir alteração confiável. O teste visual no editor usou o campo de largura; os caminhos de régua e borda compartilham a operação corrigida e continuam cobertos pelas regressões existentes.

## Rodada 112 — largura fixa e distribuição de tabelas Delta

### UX-231 — largura fixa não era gravada para tabelas sem metadados Word — corrigido

A comparação no Word mostrou uma distinção entre os comandos: alterar uma coluna mantém AutoAjuste (rodada 111), enquanto **Distribuir Colunas Uniformemente** ativa `tblLayout=fixed`. Na amostra com grade 2500/600/1800 twips, o Word gravou 1633/1633/1634 twips e permitiu a quebra de **CABECALHO** para manter as colunas iguais.

No editor, a operação de largura fixa dependia da existência prévia de metadados Word. Uma tabela importada de Delta podia parecer fixa na tela por ter `colWidths`, mas sair no DOCX sem a declaração `fixed`; o Word poderia então recalcular as colunas pelo conteúdo. Os comandos explícitos **Largura Fixa da Coluna** e **Distribuir Colunas** agora gravam a configuração também nessas tabelas, preservando as margens internas originais do Delta.

![Distribuição nativa no Word ativa largura fixa](screenshots/ux-2026-12-02/word-distribuir-colunas-fixas.png)

### UX-232 — conversão para propriedades Word perdia a grade visível no DOCX — corrigido nos comandos de AutoAjuste

Ao exportar a primeira amostra Delta corrigida, as larguras estavam certas, mas as bordas visíveis do editor não apareciam no Word. A inicialização das propriedades Word agora inclui a grade padrão de 0,75 pt e as margens de 60 twips que já eram usadas pelo compositor para tabelas Delta. Isso se aplica aos comandos que introduzem essas propriedades: AutoAjuste ao Conteúdo, à Janela, Largura Fixa e distribuição. Tabelas com propriedades Word existentes conservam suas próprias bordas e estilos.

### Teste de experiência e exportação

Importei `/tmp/dq112-delta.json` pela aba Arquivo. A tabela tinha colunas de 160, 40 e 100 px e os textos **CABECALHO**, **X** e **Y**. Usei **Tabela Layout → Distribuir Colunas**, exportei DOCX e abri no Word. Após a correção, as três colunas têm 100 px no editor (1500 twips), **CABECALHO** quebra na primeira e a grade continua visível no Word. As capturas abaixo são da versão final.

![Tabela Delta distribuída no editor](screenshots/ux-2026-12-02/editor-delta-colunas-distribuidas.png)

![Exportação com larguras fixas e bordas no Word](screenshots/ux-2026-12-02/word-delta-colunas-distribuidas.png)

A primeira amostra de referência foi descartada antes da comparação porque a geração por ElementTree alterou namespaces do XML e o Word recusou sua abertura. A amostra válida preservou os namespaces originais. Não houve recuperação automática nem alteração dos documentos do usuário.

### Validação e limites

**1.367 testes distintos passaram: 1.121 VM e 246 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq112_units.log`, `/tmp/dq112_browser.log`, `/tmp/dq112_analyze.log`.

Duas regressões de unidade cobrem os comandos fixo/distribuir sem metadados prévios, margens, bordas, XML, reimportação e digitação de palavra longa após reabrir. Duas regressões Chrome partem de Delta real, acionam os controles da faixa e verificam desfazer/refazer e DOCX.

A distribuição em tabelas importadas com AutoAjuste foi confirmada como correta para a amostra simples. Ainda faltam combinações de seleção parcial, mesclagem e modificadores de arrasto. Esta rodada não comprova a preservação de toda formatação de tabelas Delta exportadas diretamente, sem passar por um desses comandos.

## Rodada 113 — exportação direta de tabelas Delta

### UX-233 — pixels da grade Delta eram exportados como twips — corrigido

Importei uma tabela Delta de três colunas, declaradas como mapas `width` de 40, 160 e 100 px. Sem aplicar qualquer comando de AutoAjuste, exportei pelo botão DOCX e abri no Word. A tabela ficou muito menor e perdeu a distribuição vista no editor. O XML confirmou a causa: `tblGrid` tinha 40/160/100 **twips**, em vez de 600/2400/1500.

O compositor já interpretava esses mapas como pixels CSS; o exportador os tratava como twips. Ambos agora usam a mesma conversão em `office/table_width.dart`. Números simples de grades Word e valores explicitamente marcados como twips continuam nessa unidade. Valores decimais em pixels são convertidos e arredondados uma única vez. A correção alcança a exportação síncrona e a cooperativa assíncrona.

### UX-234 — exportação direta omitia modo fixo e grade padrão — corrigido

A tabela Delta sem metadados Word é composta com grade fixa, bordas pretas de 0,75 pt e margens internas de 60 twips. A exportação direta agora declara essas propriedades, sem exigir que o usuário passe por AutoAjuste antes. A rodada 112 havia corrigido apenas os comandos que introduzem propriedades Word.

Tabelas que já possuem propriedades Word não recebem esses padrões: seu modo, bordas e estilos declarados continuam sendo respeitados. Isso evita transformar uma tabela Word propositalmente sem bordas em uma grade preta.

### Comparação visual

Na amostra `/tmp/dq113-delta.json`, a coluna de 40 px divide **CABECALHO** em quatro linhas. Antes da correção, o Word mostrava o texto em uma linha, com colunas encolhidas e sem bordas. Repeti a importação e a exportação direta após corrigir: o Word manteve as larguras, a grade e as quatro linhas **CA / BE / CAL / HO**, como o editor. Fechei a amostra e a aba temporária.

![Tabela Delta original no editor](screenshots/ux-2026-12-02/editor-delta-exportacao-direta.png)

![Exportação direta antes da correção no Word](screenshots/ux-2026-12-02/word-delta-direto-antes.png)

![Exportação direta corrigida no Word](screenshots/ux-2026-12-02/word-delta-direto-corrigido.png)

### Validação e limites

Seis regressões cobrem pixels em texto, pixels decimais, números em twips, `widthTwips`, unidade explícita e preservação de propriedades Word. Os testes comparam grade, margens, bordas, conteúdo e número de linhas após exportação/reimportação, pelos caminhos síncrono e assíncrono. A amostra real também foi aberta no Word desktop.

**1.373 testes distintos passaram: 1.127 VM e 246 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq113_units.log`, `/tmp/dq113_browser.log`, `/tmp/dq113_analyze.log`.

Esta correção cobre grades com larguras declaradas válidas. Ainda é necessário ampliar a comparação para grades incompletas, larguras relativas em CSS, tabelas maiores que a área útil, mesclagens e toda a formatação CSS de células Delta. Não representa uma declaração de paridade completa da conversão Delta/DOCX.

## Rodada 114 — mesclagens, cores e alinhamento de células Delta no DOCX

### UX-235 — exportação direta perdia colspan/rowspan — corrigido

Importei `/tmp/dq114-mesclas.json` pela interface. A tabela tem três colunas de 100 px; **MESCLADA** ocupa duas colunas e duas linhas, com **A** e **B** à direita, e **C/D/E** na terceira linha. No editor, a grade estava correta. O DOCX exportado antes da correção abriu no Word com todas as células independentes: **B** caiu na primeira coluna e as duas primeiras linhas ficaram incompletas.

O exportador lia somente as propriedades `word`, ignorando `cell.colspan` e `cell.rowspan` vindos do Delta. Agora converte colspan em `w:gridSpan` e materializa as células de continuação exigidas pelo Word (`w:vMerge`). Essa adaptação atua numa cópia para exportação; não altera a árvore, posições ou histórico do editor. Tabelas com células de continuação Word existentes não recebem continuações duplicadas. Os caminhos síncrono e assíncrono usam a mesma conversão.

### UX-236 — fundo e alinhamento vertical Delta desapareciam no DOCX — corrigido

Na mesma amostra, amarelo, ciano e verde sumiam no Word. A apresentação da célula agora fornece `w:shd` e `w:vAlign`, incluindo propriedades diretas, mapas CSS e declarações CSS em texto. `middle` passa a `center`; cores opacas em hexadecimal, nomes e funções suportadas são convertidas para RGB. As continuações de mesclas recebem o mesmo fundo.

A conversão mantém propriedades Word que não estão sendo substituídas. A primeira execução ampla detectou dois testes de preservação falhando porque células sem propriedades ganhavam um elemento vazio; a correção mantém a ausência original. Os testes de estilos condicionais e de tipografia da tabela passaram novamente, incluindo salvamento sem edição e preservação de estilos herdados.

### Comparação visual e experiência

Exportei novamente pelo botão **Arquivo → DOCX**, abri o resultado no Word desktop e conferi a mescla retangular, as três cores e o alinhamento vertical. Reabri esse DOCX pelo botão **Arquivo → Abrir DOCX** do editor: a grade, o texto e as cores permaneceram. Fechei as amostras e a aba temporária.

![Tabela Delta original no editor](screenshots/ux-2026-12-02/editor-delta-celulas-mescladas.png)

![Mesclas e cores perdidas antes da correção](screenshots/ux-2026-12-02/word-delta-mesclas-antes.png)

![Mesclas e cores preservadas no Word](screenshots/ux-2026-12-02/word-delta-mesclas-corrigidas.png)

![DOCX reaberto no editor](screenshots/ux-2026-12-02/editor-delta-mesclas-reimportadas.png)

### Validação e limites

Nove regressões novas cobrem mesclas no início, meio e fim da linha, mesclas paralelas, colspan isolado, alinhamento, cores e imutabilidade do documento. Comparam posições, larguras e spans após exportar/reimportar por ambos os caminhos e após uma segunda exportação para evitar duplicação das continuações.

**1.382 testes distintos passaram: 1.136 VM e 246 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs finais: `/tmp/dq114_units.log`, `/tmp/dq114_browser.log`, `/tmp/dq114_analyze.log`.

Ainda faltam comparações de mesclas que atravessam páginas, grades esparsas malformadas, combinações de rowspan Delta com continuações Word na mesma tabela e CSS com transparência parcial. Bordas CSS personalizadas e toda a formatação de células não estão cobertas por esta correção. A evidência desta rodada é da exportação/reimportação, não de todos os comandos de edição de células mescladas.

## Rodada 115 — dividir células Delta sem perder grade ou larguras

### UX-237 — Dividir Células removia as bordas no DOCX — corrigido

Reabri a amostra Delta da rodada 114, cliquei em **MESCLADA** e usei **Tabela Layout → Dividir célula**, com duas colunas e duas linhas. O editor manteve as bordas, mas o arquivo exportado abriu no Word sem nenhuma delas. As quatro células amarelas pareciam uma única região de cor.

O comando introduzia um mapa de propriedades Word apenas com largura, layout e margens. Isso suprimia os padrões usados na exportação de tabelas sem metadados Word. A inicialização agora compartilha `officeTableWordProperties` com os comandos de AutoAjuste e o exportador: grade preta de 0,75 pt, margens internas de 60 twips e layout fixo. Mapas Word já existentes continuam preservados, inclusive tabelas intencionalmente sem bordas e margens personalizadas.

### UX-238 — divisão sem medidas projetadas ignorava larguras Delta — corrigido

A função de divisão só reconhecia números em twips na grade. Ao receber larguras Delta como mapas de pixels e nenhuma medida projetada pela interface, substituía todas por 1440 twips. Agora usa a mesma conversão de unidades do compositor e do exportador. Uma coluna de 40 px se divide em 20/20 px; a vizinha de 160 px mantém a largura. A interface já fornecia medidas projetadas no fluxo observado; esta regressão era do comando público quando usado diretamente.

### Experiência e evidências

Repeti a divisão pela interface, exportei pelo botão DOCX e abri no Word desktop. A grade interna das quatro células e as bordas externas permaneceram visíveis, com as cores e o conteúdo mantidos. As amostras foram fechadas após a conferência.

![Exportação da divisão antes da correção](screenshots/ux-2026-12-02/word-dividir-delta-sem-bordas.png)

![Células divididas no editor](screenshots/ux-2026-12-02/editor-dividir-delta-corrigido.png)

![Divisão com bordas preservadas no Word](screenshots/ux-2026-12-02/word-dividir-delta-corrigido.png)

### Validação e limites

Duas regressões de unidade cobrem larguras em pixels, bordas, margens, cores, desfazer/refazer, exportação síncrona/assíncrona e tabelas Word sem bordas. Uma regressão Chrome abre Delta real, aciona o diálogo de divisão, desfaz/refaz e exporta/reabre verificando as células resultantes.

**1.385 testes distintos passaram: 1.138 VM e 247 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq115_units.log`, `/tmp/dq115_browser.log`, `/tmp/dq115_analyze.log`.

Esta rodada cobre a divisão da célula mesclada da amostra e o comando sem medidas projetadas. Ainda faltam comparações de todas as combinações de mescla, estilos de borda, tabelas aninhadas e quebras entre páginas. O objetivo geral de paridade com Word permanece em andamento.

## Rodada 116 — propriedades da tabela sem efeitos colaterais

### UX-239 — alterar margem Delta perdia grade e outros padrões — corrigido

Na amostra Delta com célula mesclada e fundos amarelo/ciano/verde, abri **Tabela Layout → Propriedades da Tabela** e alterei apenas a margem padrão esquerda para 0,5 cm. Antes da correção, a tabela encolhia verticalmente no editor e o DOCX abria no Word sem bordas, com a última coluna estreitada.

O patch de propriedades criava um mapa Word vazio, eliminando implicitamente o layout fixo, as bordas e as margens Delta não editadas. Ele agora inicializa as propriedades de tabelas sem metadados Word pela mesma função compartilhada de padrões usada no exportador e nos demais comandos corrigidos. Propriedades Word existentes não recebem padrões novos.

### UX-240 — confirmar o diálogo reaplicava campos não alterados — corrigido

O formulário enviava margens de célula, largura preferida, alinhamento vertical e altura/estado de linhas mesmo quando o usuário só alterava uma margem da tabela. Isso criava formatação direta desnecessária, arredondava medidas não editadas e podia uniformizar células ou linhas com propriedades diferentes. O comando agora recebe somente os campos efetivamente alterados. Confirmar sem editar é uma operação sem mudança no documento; mudar a regra da altura continua enviando a altura correspondente.

### UX-241 — margens padrão efetivas apareciam vazias — corrigido

Os quatro campos da aba Tabela ficavam vazios para tabelas Delta, embora o compositor aplicasse 60 twips por lado. Agora mostram os valores efetivos: 0,11 cm nessa amostra. A resolução considera propriedades diretas, margens do estilo da tabela e os padrões Word ou Delta. O valor da tabela não é confundido com uma margem particular da célula selecionada. A exibição arredondada não regrava a medida original se o campo não for editado.

### Teste visual

Repeti a alteração da margem esquerda para 0,5 cm pela interface, exportei DOCX e abri no Word desktop. A célula mesclada, as cores, bordas e larguras permaneceram. A margem foi aplicada também à célula selecionada, sem criar nela uma margem direta que anulasse a alteração da tabela. Fechei a aba e os arquivos temporários após a conferência.

![Exportação anterior após alterar a margem](screenshots/ux-2026-12-02/word-margem-delta-antes.png)

![Margens efetivas mostradas no diálogo](screenshots/ux-2026-12-02/dialogo-margens-delta-efetivas.png)

![Margem alterada no editor](screenshots/ux-2026-12-02/editor-margem-delta-corrigida.png)

![Margem e grade preservadas no Word](screenshots/ux-2026-12-02/word-margem-delta-corrigida.png)

### Validação e limites

Duas regressões Chrome usam tabela Delta e tabela com estilo Word, margens particulares, alinhamentos distintos e alturas diferentes. Verificam os valores exibidos, confirmação sem mudanças, alteração isolada, preservação das células/linhas, desfazer/refazer e, para Delta, DOCX reaberto com bordas, larguras e margens corretas.

**1.387 testes distintos passaram: 1.138 VM e 249 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq116_units.log`, `/tmp/dq116_browser.log`, `/tmp/dq116_analyze.log`. O teste XML existente foi atualizado para exigir também as margens superior/inferior de 60 twips preservadas, em vez de esperar sua omissão.

O diálogo ainda precisa de auditoria para apresentação de valores mistos em seleções múltiplas e todos os controles equivalentes ao Word (por exemplo, posicionamento e quebra de texto ao redor da tabela). Esta rodada corrige a preservação dos campos não editados e as margens efetivas; não declara paridade completa do diálogo.

## Rodada 117 — alinhamento e recuo da tabela no diálogo

### UX-242 — faltavam alinhamento horizontal e recuo da tabela — corrigido

Abri **Propriedades da Tabela** no Word desktop com a amostra de teste. Na aba Tabela, observei **Esquerdo**, **Centralizar** e **Direita**, além de **Recuar a partir da esquerda**. Ao selecionar Centralizar, o Word desativa o recuo. Cancelei o diálogo sem alterar a amostra de referência.

O editor agora oferece os três seletores e o campo de recuo em centímetros. O recuo aceita valores positivos e negativos, fica desativado nos alinhamentos central/direito e conserva o valor anterior ao alternar. A aplicação grava `w:jc` e `w:tblInd` da tabela, preservando a formatação dos parágrafos nas células. Valores não editados continuam intocados.

A posição é calculada em relação à área disponível: coluna da página para tabelas de primeiro nível e área interna da célula para tabelas aninhadas. A infraestrutura de composição já representava esses atributos importados; a ausência estava nos controles e no comando de edição.

### UX-243 — confirmações rápidas do diálogo eram agrupadas no desfazer — corrigido

A regressão Chrome passou a exigir que um único desfazer retornasse ao estado imediatamente anterior ao último alinhamento. Ela encontrou que a alteração de recuo e uma confirmação rápida de alinhamento podiam ficar no mesmo evento do histórico. Cada aplicação de Propriedades da Tabela agora inicia seu próprio evento, preservando o cancelamento sem alterações.

### Comparação visual

Pela interface do editor, importei a tabela Delta com mescla e cores, abri Propriedades, selecionei Centralizar e confirmei o recuo desativado. A tabela foi para o centro da área útil. Exportei pelo botão DOCX e abri no Word: a centralização, grade, mesclas e cores permaneceram. Fechei as amostras e a aba temporária.

![Referência do diálogo Word com Centralizar selecionado](screenshots/ux-2026-12-02/word-propriedades-alinhamento.png)

![Controles de alinhamento no editor](screenshots/ux-2026-12-02/editor-propriedades-alinhamento.png)

![Tabela centralizada no editor](screenshots/ux-2026-12-02/editor-tabela-centralizada.png)

![DOCX centralizado aberto no Word](screenshots/ux-2026-12-02/word-tabela-centralizada-exportada.png)

### Validação e limites

Seis testes de unidade comparam posições na página e em tabela aninhada para os três alinhamentos, com recuo negativo, preservação das células, desfazer/refazer e exportação/reimportação síncrona e assíncrona. Uma regressão Chrome cobre os seletores, recuo desativado, cancelamento, troca dos três alinhamentos, histórico e reabertura do DOCX.

**1.394 testes distintos passaram: 1.144 VM e 250 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs finais: `/tmp/dq117_units.log`, `/tmp/dq117_browser.log`, `/tmp/dq117_analyze.log`.

A comparação manual no Word desta rodada validou a centralização e a regra de desativação do recuo. Os alinhamentos esquerdo/direito e o recuo negativo têm cobertura automatizada. Ainda faltam largura preferencial/unidades, disposição do texto ao redor da tabela, posicionamento e equivalência visual completa dos controles ao Word.

## Rodada 118 — largura preferencial da tabela em centímetros e porcentagem

### UX-244 — faltavam largura preferencial e escolha de unidade — corrigido

A aba Tabela de Propriedades não oferecia o controle **Largura preferencial** nem **Medida em**. Comparei no Word com uma amostra descartável contendo mesclas verticais/horizontais e cores. O Word permite ativar/desativar a preferência, alternar Centímetros/Percentual e converte a medida usando a largura disponível. Aplicar 50% preserva o modo fixo; desmarcar a preferência grava `auto/0` e mantém a grade visível da tabela fixa.

O editor agora oferece a caixa de seleção, o campo numérico e as duas unidades. Campo e unidade ficam desativados quando a preferência está desmarcada. A troca de unidade converte o valor; cancelar não altera o documento; largura vazia ou não positiva impede a confirmação. A largura percentual considera a área útil da página/coluna ou da célula que contém uma tabela aninhada.

A aplicação preserva as proporções das colunas, atualiza a grade e as larguras das células, incluindo mesclas, e mantém o modo fixo/AutoAjuste. A remoção da preferência conserva a grade projetada; cada confirmação continua sendo uma ação de desfazer. O leitor de larguras declaradas também passa a aceitar a representação em pixels do Delta pelo mesmo conversor usado no compositor.

### Teste real no navegador e no Word

Importei pelo diálogo do navegador a amostra Delta de três colunas, mescla 2×2 e cores. Ativei Largura preferencial, digitei 10 cm, alternei para Percentual, apliquei 50% e exportei DOCX pelo botão do editor. No Word, confirmei visualmente a tabela e reabri Propriedades: o campo mostrava **50%**, com mesclas, cores e bordas preservadas. Desmarquei a preferência na amostra descartável do Word e confirmei que a tabela fixa manteve sua largura. Fechei a amostra e a aba temporária.

![Referência Word com largura percentual](screenshots/ux-2026-12-02/word-largura-percentual-dialogo.png)

![Referência Word com tabela em cinquenta por cento](screenshots/ux-2026-12-02/word-tabela-cinquenta-por-cento.png)

![Largura preferencial no editor](screenshots/ux-2026-12-02/editor-largura-percentual-dialogo.png)

![Tabela com cinquenta por cento no editor](screenshots/ux-2026-12-02/editor-tabela-cinquenta-por-cento.png)

![DOCX exportado aberto no Word](screenshots/ux-2026-12-02/word-largura-percentual-exportada.png)

### Validação e limites

Oito testes de unidade verificam centímetros/porcentagem, tabelas na página/aninhadas e os modos fixo/automático. Cobrem proporções, geometria, manutenção do modo, duas rotas de exportação DOCX, reimportação e desfazer/refazer. Uma regressão Chrome verifica habilitação dos campos, conversão de unidades, confirmação sem alterações, cancelamento, rejeição de largura zero, aplicação de 50% e remoção com desfazer independente.

**1.403 testes distintos passaram: 1.152 VM e 251 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs finais: `/tmp/dq118_units.log`, `/tmp/dq118_browser.log`, `/tmp/dq118_analyze.log`.

A comparação manual cobriu uma tabela fixa com mesclas; as variantes aninhadas e AutoAjuste têm cobertura automatizada. Esta rodada não implementa disposição do texto ao redor da tabela nem posicionamento flutuante. Larguras maiores que a área disponível continuam sujeitas aos limites existentes do compositor; não foi feita uma auditoria desses casos extremos.

## Rodada 119 — largura total e preferência de coluna na mesma confirmação

### UX-245 — alterar tabela e coluna no mesmo diálogo perdia a largura total — corrigido

Reproduzi no Word e no editor usando uma tabela de três colunas com grade inicial de 600, 2.400 e 1.500 twips. No mesmo diálogo, defini tabela de **12 cm** e preferência da primeira coluna de **3 cm**. O Word preservou `tblW=6804 dxa` e `tcW=1701 dxa` para a coluna, redistribuindo a grade para aproximadamente 2.067/2.915/1.822 twips. O editor aplicava a largura total e depois sobrescrevia a grade com 1.701/2.400/1.500: a largura efetiva ficava em cerca de **9,88 cm**, apesar da preferência total de 12 cm.

A aplicação agora resolve a alteração de coluna antes de escalar a grade para a largura total. Uma preferência explícita de tabela não é sobrescrita pelo ajuste manual da coluna; o modo fixo/AutoAjuste é preservado. A mesma regra vale para largura percentual.

### UX-246 — largura da tabela sobrescrevia preferências de células — corrigido

A comparação mostrou que o Word mantém as preferências `tcW` independentes da grade renderizada. A implementação da rodada 118 reescrevia essas preferências ao aplicar a largura total. Isso também fazia o diálogo exibir a largura renderizada, em vez da preferência de coluna.

A largura total agora preserva as preferências existentes das células. No Delta, as larguras implícitas são materializadas antes da mudança da grade para que a exportação mantenha o comportamento observado no Word. A aba Coluna apresenta a preferência declarada quando existe; usa a projeção quando ela não existe. Removi também do campo de coluna a descrição técnica de XML e deixei a indicação de largura preferencial.

### Teste real e evidências

No Word, apliquei 12 cm/3 cm e reabri as duas abas: ambas as preferências estavam preservadas. Reproduzi o erro no editor antes da correção, recarreguei a versão corrigida e repeti o fluxo. A grade passou a ocupar 12 cm; reabrir Coluna mostrou 3 cm. Exportei pelo botão DOCX e abri no Word: a distribuição correspondeu à referência, com 12 cm na aba Tabela e 3 cm na aba Coluna. Foram usadas somente amostras descartáveis; fechei a amostra e a aba de teste.

![Preferência de coluna mantida no Word](screenshots/ux-2026-12-02/word-largura-combinada-coluna.png)

![Editor antes: largura total menor que a solicitada](screenshots/ux-2026-12-02/editor-largura-combinada-antes.png)

![Editor depois: grade ajustada à largura total](screenshots/ux-2026-12-02/editor-largura-combinada-depois.png)

![Preferência de coluna preservada no editor](screenshots/ux-2026-12-02/editor-largura-combinada-coluna.png)

![Resultado exportado aberto no Word](screenshots/ux-2026-12-02/word-largura-combinada-exportada.png)

### Validação e limites

Seis novos testes de unidade cobrem Delta e tabelas Word fixas/AutoAjuste, com preferência total absoluta/percentual. Verificam distribuição proporcional, preferências de células, preservação do modo, exportação/reimportação nas duas rotas DOCX e desfazer/refazer. A regressão Chrome reproduz as duas alterações na mesma confirmação, reabre o diálogo sem alterações, desfaz em uma operação e verifica as preferências após reimportar o DOCX. Os oito testes de largura da rodada 118 continuam passando.

**1.410 testes distintos passaram: 1.158 VM e 252 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq119_units.log`, `/tmp/dq119_browser.log`, `/tmp/dq119_analyze.log`.

A comparação manual desta rodada usou uma tabela simples de três colunas. Não amplia a cobertura manual para todos os conflitos entre preferências de células em linhas diferentes, mesclas complexas ou posicionamento flutuante. Esses casos continuam no backlog de equivalência com o Word.

## Rodada 120 — navegar e editar várias colunas no diálogo

### UX-247 — faltavam Coluna Anterior e Próxima Coluna — corrigido

No Word, a aba Coluna permite percorrer as colunas sem fechar Propriedades. Confirmei que a navegação é circular: Anterior na primeira vai para a última; Próxima na última volta à primeira. O foco retorna ao campo de largura e os valores já digitados permanecem no diálogo.

O editor agora oferece os dois botões e a indicação da coluna atual. As larguras ficam em rascunho por coluna e só são aplicadas na confirmação. Cancelar/Escape descarta o lote; um valor inválido, mesmo em uma coluna que deixou de estar visível, impede a confirmação e identifica a coluna. A seleção original é preservada e uma operação de desfazer restaura todas as larguras do lote.

Os botões de ação internos passaram a ser suportados pela base dos diálogos, com Tab e Enter. Enter em Próxima Coluna aciona a navegação, sem confirmar o formulário inteiro. Os botões ficam lado a lado e podem quebrar a linha em janelas estreitas.

### UX-248 — edição de preferências de coluna desconsiderava a largura total existente — corrigido

Ao navegar no Word e definir preferências de 2/4/3 cm, a largura total existente de **12 cm** permaneceu. A grade resultante foi 1.512/3.024/2.268 twips; as preferências das células continuaram em 1.134/2.268/1.701 twips. O caminho do diálogo agora conserva essa preferência total ao aplicar um lote de colunas, absoluto ou percentual, e usa as preferências declaradas como base da distribuição. O redimensionamento manual pela régua mantém seu comportamento independente.

### Teste real no navegador e no Word

Usei a amostra descartável de três colunas com largura total de 12 cm. No Word, percorri as colunas, alterei 2/4/3 cm e confirmei a grade resultante no arquivo salvo. No editor, carreguei pelo diálogo uma cópia anterior da amostra, usei Anterior para voltar à terceira coluna e Próxima por Enter para retornar à primeira. Editei as três larguras, voltei à primeira e confirmei que o valor 2 permanecia antes de aplicar.

A tabela resultante manteve os 12 cm. Exportei pelo botão DOCX, abri no Word e comparei a grade e a quebra de texto com a referência. Fechei o arquivo de teste e a aba temporária. Uma reinicialização da conexão desktop ocorreu durante a referência; conferi o estado real da janela e o XML salvo antes de continuar.

![Navegação entre colunas no Word](screenshots/ux-2026-12-02/word-navegacao-colunas.png)

![Coluna atual e valores preservados no editor](screenshots/ux-2026-12-02/editor-navegacao-colunas.png)

![Lote aplicado no editor](screenshots/ux-2026-12-02/editor-varias-colunas-aplicadas.png)

![DOCX com o lote aberto no Word](screenshots/ux-2026-12-02/word-varias-colunas-exportadas.png)

### Validação e limites

Nove testes de unidade cobrem lotes completos e colunas não adjacentes, modos fixo/AutoAjuste, largura total absoluta/percentual, alteração das duas linhas, preservação da seleção, duas rotas DOCX, desfazer/refazer e rejeição atômica de índices/larguras inválidos. Uma regressão Chrome cobre navegação circular, foco, Enter, cancelamento, confirmação sem alterações, validação de coluna oculta, aplicação, reabertura e exportação.

**1.420 testes distintos passaram: 1.167 VM e 253 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq120_units.log`, `/tmp/dq120_browser.log`, `/tmp/dq120_analyze.log`.

A indicação numérica identifica a coluna em edição. O realce visual temporário da coluna por trás do diálogo, as unidades percentuais por coluna e as regras para preferências divergentes entre células mescladas continuam pendentes de equivalência com o Word.

## Rodada 121 — seleção visível ao navegar pelas colunas

### UX-249 — navegação do diálogo não selecionava a coluna — corrigido

A rodada 120 alterava o número e a largura apresentados no diálogo, mas conservava a seleção anterior. Comparei novamente com o Word: Próxima Coluna muda a seleção real da tabela e Cancelar/Escape mantém a coluna escolhida. O cancelamento descarta as propriedades em rascunho, não a navegação. Essa observação substitui a regra de preservação da seleção original descrita na rodada anterior.

Anterior/Próxima agora selecionam as células da coluna correspondente, utilizando o mesmo realce das demais seleções de tabela. A régua contextual acompanha a coluna e o foco retorna ao campo de largura. A transação altera somente a seleção: não modifica o documento, não o marca como alterado e não adiciona uma etapa ao histórico. Cancelar mantém o realce, sem aplicar as larguras em rascunho.

### Teste real e evidências

No Word, abri a amostra descartável de três colunas, avancei da primeira para a segunda em Propriedades da Tabela e pressionei Escape. A segunda coluna permaneceu selecionada. Repeti o fluxo no editor com a mesma amostra: o realce apareceu por trás do diálogo e permaneceu após Cancelar, com o conteúdo e a geometria da tabela intactos. Fechei a amostra e a aba temporária de teste.

![Seleção mantida após Cancelar no Word](screenshots/ux-2026-12-02/word-coluna-selecionada-apos-cancelar.png)

![Coluna realçada enquanto o diálogo está aberto](screenshots/ux-2026-12-02/editor-coluna-realce-dialogo.png)

![Seleção mantida após Cancelar no editor](screenshots/ux-2026-12-02/editor-coluna-selecionada-apos-cancelar.png)

### Validação e limites

Quatro novas regressões Chrome cobrem tabelas simples e aninhadas, no corpo e no cabeçalho. Verificam as células selecionadas, a posição e a largura dos retângulos de realce, o foco no campo, a preservação do documento e do histórico, o estado de alteração e a seleção após Escape. A regressão de navegação circular também foi atualizada para verificar a seleção real e a reabertura na última coluna visitada.

**1.424 testes distintos passaram: 1.167 VM e 257 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq121_units.log`, `/tmp/dq121_browser.log`, `/tmp/dq121_analyze.log`.

A comparação manual usou uma tabela simples. Os casos de tabelas aninhadas e cabeçalho foram verificados automaticamente. Unidades percentuais por coluna, preferências divergentes em células mescladas e a reprodução visual exata do realce nativo continuam no backlog; esta rodada corrige a seleção e sua indicação com o realce já usado pelo editor.

## Rodada 122 — unidades percentuais nas propriedades das colunas

### UX-250 — faltava Medida em e percentuais importados apareciam em centímetros — corrigido no fluxo verificado

O Word oferece Centímetros/Percentual na aba Coluna. O editor só apresentava centímetros, inclusive ao reabrir uma célula com preferência percentual importada. Acrescentei o seletor e a leitura da unidade declarada. A navegação conserva a unidade e os valores em rascunho; Cancelar não aplica a conversão.

Na referência nativa, uma tabela de 12 cm com grade 1.512/3.024/2.268 twips e preferências de 2/4/3 cm exibiu 16,7% ao converter a primeira coluna. As outras colunas passaram a mostrar suas participações renderizadas, 44,4% e 33,3%. A conversão usa a largura da tabela, não a largura útil da página. O editor agora segue esse comportamento no fluxo comparado, preservando os valores de colunas já editadas no diálogo.

Os valores completos ficam separados da apresentação arredondada: uma preferência OOXML de 1.667 unidades de 1/50% aparece como 33,3%, mas simplesmente abrir, navegar e confirmar não a reescreve como 1.665. A alteração explícita grava `tcW` percentual e ajusta a grade mantendo a largura total. As transações continuam permitindo desfazer/refazer a confirmação inteira.

### Teste real no navegador, exportação e Word

Na amostra descartável, defini 25% na primeira coluna e, depois, 50% na segunda. O Word salvou a grade **1.701/3.402/1.701 twips** (3/6/3 cm), manteve `tblW=6804 dxa` e preferências `tcW=1250/2500/1667 pct`. Repeti o fluxo no editor pela interface, exportei pelo botão DOCX e abri o resultado no Word. A grade, a largura total e as três preferências no XML foram idênticas à referência. O texto CABECALHO passou a caber em uma linha em ambos. Fechei a aba temporária e os arquivos de teste.

![Largura percentual no Word](screenshots/ux-2026-12-02/word-coluna-percentual.png)

![Unidade percentual e navegação no editor](screenshots/ux-2026-12-02/editor-coluna-percentual.png)

![Resultado percentual aplicado no editor](screenshots/ux-2026-12-02/editor-coluna-percentual-aplicada.png)

![DOCX percentual exportado aberto no Word](screenshots/ux-2026-12-02/word-coluna-percentual-exportada.png)

### Validação e limites

Cinco novos testes VM cobrem preferências de tabela absolutas/percentuais, modos fixo/AutoAjuste, duas linhas, duas rotas DOCX, reimportação, desfazer/refazer e rejeição atômica de entradas inválidas. A nova regressão Chrome cobre conversão, navegação, cancelamento, aplicação, unidade na reabertura, preservação da precisão e desfazer/refazer.

**1.430 testes distintos passaram: 1.172 VM e 258 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq122_units.log`, `/tmp/dq122_browser.log`, `/tmp/dq122_analyze.log`.

A referência manual foi uma tabela simples de três colunas em modo fixo. Mesclas complexas, preferências divergentes entre linhas, mudanças simultâneas da largura total e das unidades, e a regra nativa para percentuais que excedem o espaço disponível ainda precisam de comparação. O editor rejeita um lote que deixaria uma coluna sem largura, com mensagem no diálogo. Ainda falta a caixa para retirar a preferência de largura da coluna; ela não foi simulada por um controle sem efeito.

## Rodada 123 — retirar a largura preferencial de uma coluna

### UX-251 — faltava a caixa Largura preferencial na aba Coluna — corrigido no fluxo verificado

Acrescentei a caixa que permite retirar a preferência de largura da coluna. Desmarcá-la desabilita o valor e a unidade; Cancelar descarta a alteração. A confirmação resolve a largura usando o espaço restante após as preferências das outras colunas, sem mudar a largura total ou o modo fixo/AutoAjuste da tabela. A operação inteira pode ser desfeita e refeita.

A comparação nativa revelou um detalhe: ao desmarcar, avançar e voltar à coluna, o Word volta a apresentar a caixa marcada e a largura original da grade em centímetros, mas mantém a redistribuição pendente. Reproduzi esse fluxo separando a largura apresentada da grade resultante. A navegação também conserva unidades distintas entre colunas, sem converter uma preferência percentual apenas por visitá-la.

### Comparação real, exportação e evidências

Usei uma amostra descartável de 12 cm, grade 3/6/3 cm e preferências 25%/50%/33,34%. Desmarcar a primeira coluna e confirmar no Word produziu grade **1.134/3.402/2.268 twips (2/6/4 cm)**, primeira preferência `1134 dxa`, demais preferências `2500/1667 pct`, `tblW=6804 dxa` e `tblLayout=fixed`. O mesmo fluxo pela interface do editor produziu exatamente esses atributos no DOCX exportado. Abri a exportação no Word: a distribuição e a quebra de CABECALHO em duas linhas coincidiram com a referência.

No segundo fluxo nativo, desmarcar, avançar, voltar e confirmar produziu a mesma grade 2/6/4 cm, mas manteve `1701 dxa` como preferência da primeira coluna — os 3 cm reapresentados pelo diálogo. Esse caso também está coberto. Ao reabrir, a caixa aparece marcada, como no Word, pois a largura resolvida foi materializada como preferência absoluta. As amostras e a aba temporária foram fechadas; o documento original do usuário não foi alterado.

![Largura preferencial desmarcada no Word](screenshots/ux-2026-12-02/word-coluna-sem-preferencia.png)

![Valor e unidade desabilitados no editor](screenshots/ux-2026-12-02/editor-coluna-sem-preferencia.png)

![Distribuição resultante no editor](screenshots/ux-2026-12-02/editor-coluna-automatica-aplicada.png)

![Exportação aberta e conferida no Word](screenshots/ux-2026-12-02/word-coluna-automatica-exportada.png)

### Validação e limites

Nove novos testes VM cobrem aplicação direta e após revisitar a coluna, modos fixo/AutoAjuste, preferências absolutas/percentuais, duas linhas, duas rotas DOCX, reimportação, seleção, desfazer/refazer e rejeição atômica de entradas inválidas. Duas novas regressões Chrome verificam desabilitação dos campos, Cancelar, desmarcar/remarcar sem alterações, navegação, aplicação, reabertura e unidades mistas.

**1.441 testes distintos passaram: 1.181 VM e 260 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq123_units.log`, `/tmp/dq123_browser.log`, `/tmp/dq123_analyze.log`.

A comparação manual cobriu uma coluna de tabela simples em modo fixo. A distribuição proporcional quando várias preferências são retiradas é uma regra implementada e testada, ainda não comparada ao Word. Mesclas, preferências divergentes entre linhas, retirada simultânea com mudança da largura total e casos sem espaço restante continuam pendentes de comparação nativa.

### UX-252 — importação sensível ao prefixo XML — investigação pendente

Uma amostra reserializada por ElementTree passou a usar `ns0:body` e falhou na importação com `FormatException: document.xml sem <w:body>`. A amostra foi refeita preservando os prefixos originais para concluir o teste desta rodada. Ainda é necessário construir uma amostra mínima com namespace alternativo, confirmar sua validade no Word e localizar todas as consultas sensíveis ao prefixo. A reserialização inicial também pode afetar declarações usadas por `mc:Ignorable`; portanto, esta observação isolada não comprova compatibilidade do arquivo de teste com o Word.

## Rodada 124 — importar DOCX com prefixos XML alternativos

### UX-252 — arquivo aceito pelo Word era rejeitado pelo editor — corrigido para WordprocessingML Transitional

Confirmei a descoberta da rodada anterior com uma amostra mínima que declara o namespace WordprocessingML usando `q`, sem dependência de declarações `mc:Ignorable` removidas por reserialização. O Word abriu o arquivo e exibiu duas linhas, com a primeira centralizada, azul e em negrito. O editor rejeitou os mesmos bytes com `FormatException: document.xml sem <w:body>`.

O importador agora normaliza os nomes de WordprocessingML pelo URI do namespace, em uma visão de leitura do pacote. Prefixos alternativos (`q`, `ns0`) e namespace padrão são reconhecidos. Os aliases originais continuam declarados para valores opacos; colisões em que `w` identifica outro namespace são realocadas, incluindo as listas de prefixos de compatibilidade MCE. Texto, comentários e valores comuns de atributos não são substituídos como se fossem nomes XML.

O arquivo original permanece separado dessa visão. Os testes verificam que a exportação sem edição conserva os bytes do pacote e que editar/exportar não perde a formatação nem modifica uma parte custom XML intocada. Documentos que já usam os prefixos canônicos passam sem reserialização pela normalização. O cache da visão é invalidado quando a parte é alterada ou removida pela API do pacote.

### UX-253 — abertura do corpo com atributos ou corpo vazio era rejeitada — corrigido

A extração do envelope exigia literalmente `<w:body>`. Agora aceita atributos, valores entre aspas contendo `>` e corpo vazio autocontido. Comentários e CDATA são ignorados ao localizar as tags, evitando confundir exemplos de marcação com o corpo real. As rotas síncrona e cooperativa compartilham a mesma regra.

### Teste real e evidências

Importei a amostra pela interface do editor, acrescentei `!` ao final da segunda linha e exportei pelo botão DOCX. Abri o resultado no Word: o texto editado, o negrito, a cor azul e a centralização permaneceram. Também reimportei a exportação no editor para conferir sua apresentação. Fechei as abas e as amostras descartáveis; o documento original do usuário permaneceu aberto e intocado.

![Amostra com prefixo alternativo aceita pelo Word](screenshots/ux-2026-12-02/word-docx-prefixo-alternativo.png)

![Texto editado e formatado no editor](screenshots/ux-2026-12-02/editor-docx-prefixo-alternativo.png)

![Exportação editada aberta no Word](screenshots/ux-2026-12-02/word-docx-prefixo-exportado.png)

### Validação e limites

Cinco novas regressões VM verificam aliases, namespace padrão, atributos qualificados, estilos com alias próprio, importação síncrona/cooperativa, preservação sem edição, três rotas de exportação editada, partes opacas, colisões de prefixos e envelope do corpo. Duas regressões Chrome conferem cor/negrito computados no DOM, edição, exportação, reimportação e desfazer/refazer com alias e namespace padrão.

**1.448 testes distintos passaram: 1.186 VM e 262 Chrome**, com execução serial das suítes Chrome. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq124_units.log`, `/tmp/dq124_browser.log`, `/tmp/dq124_analyze.log`.

Esta rodada trata o URI Transitional de WordprocessingML. Prefixos alternativos de DrawingML, relacionamentos, partes OPC e o formato OOXML Strict ainda não foram generalizados nem auditados. A comparação manual usou texto e formatação simples; não comprova todas as extensões XML de terceiros. A normalização de uma parte com aliases ainda ocorre de forma síncrona antes do parse cooperativo, portanto documentos grandes com aliases precisam de avaliação de responsividade.

### UX-254 — visibilidade do cursor após atalho de fim — observação pendente

Durante o teste manual, após enviar ControlOrMeta+End à superfície editável, o texto recebeu a digitação, mas a captura mostrou a área branca inferior da página. Ao reabrir e clicar no texto, ele voltou a ficar visível. É necessário reproduzir esse fluxo isoladamente e comparar o atalho nativo no macOS; o resultado da importação/exportação foi confirmado separadamente.

## Rodada 125 — conferir visibilidade após atalhos de início/fim

### UX-254 — salto após Command+End era provocado pelo refoco da automação — encerrado como não reproduzido com teclado nativo

A observação da rodada 124 foi reproduzida usando `locator.press` sobre a superfície `contenteditable` inteira: o comando refocava a página e sua rolagem mudava antes da entrada da tecla. Na amostra de duas linhas, a rolagem passou de 0 para 116 px após End e para 324 px após a digitação, deixando o texto acima da área visível. Essa sequência não isolava o comportamento do teclado do usuário.

Repeti a comparação usando entrada nativa, sem refocar um elemento a cada tecla. No Word, Command+End levou o cursor ao fim da segunda linha e a digitação permaneceu visível. No editor, a mesma sequência manteve `scrollTop=0`: o cursor ficou entre **301,39 e 318,39 px**, dentro do viewport de **161 a 688 px**. O texto foi inserido no fim correto. Portanto, esta evidência não justifica alterar a implementação de rolagem do editor.

Também comparei Home e End sem modificadores. Em ambos, End levou ao fim da primeira linha e Home ao início da mesma linha. Letras inseridas nas extremidades confirmaram os destinos. A amostra do Word foi restaurada com Desfazer antes de fechar; o documento original do usuário não foi alterado. A aba temporária foi fechada.

![Command+End seguido de digitação no Word](screenshots/ux-2026-12-02/word-fim-documento-cursor.png)

![Refoco da automação deslocava a página — não representa entrada nativa](screenshots/ux-2026-12-02/editor-fim-documento-refoco-automacao.png)

![Entrada nativa mantém texto e cursor visíveis no editor](screenshots/ux-2026-12-02/editor-fim-documento-teclado-nativo.png)

### Regressões e limites

Quatro novas regressões Chrome combinam Ctrl/Command+End, zoom de 100%/150% e três eventos consecutivos de digitação. Verificam a seleção no fim real, a ausência de rolagem quando o destino já está visível, o texto inserido e os limites do cursor dentro do viewport. Elas já passam antes de qualquer mudança de implementação, confirmando que esta rodada acrescenta cobertura e corrige a conclusão da investigação, sem alegar uma correção inexistente no produto.

**266 testes Chrome passaram nesta rodada**, executados em série; análise do arquivo de testes sem problemas. Logs: `/tmp/dq125_browser.log` e `/tmp/dq125_analyze.log`. A implementação de produção não mudou. Os 1.186 testes VM aprovados na rodada 124 não foram repetidos; a cobertura acumulada passa a 1.452 testes distintos.

A comparação nativa foi uma amostra curta de uma página. Os testes já existentes continuam cobrindo navegação em documento longo, paginação parcial, cabeçalho e caixa de texto. Isso não prova todos os atalhos ou todas as condições de rolagem do Word.

## Rodada 126 — navegação e altura nas propriedades das linhas

### UX-255 — faltavam Linha Anterior/Próxima Linha e a seleção contextual — corrigido no fluxo verificado

Comparei a aba Linha do Word com uma tabela descartável de três linhas: 1 cm mínimo, 1,5 cm exato e 2 cm mínimo. O Word oferece navegação circular e atualiza os campos e a seleção real da linha. Agora o editor oferece os dois botões, indica a linha atual, mantém o foco no campo aplicável e seleciona todas as células da linha visitada. Cancelar mantém essa seleção.

A comparação revelou uma diferença essencial em relação a tratar tudo como rascunho até OK: **o Word aplica as propriedades da linha atual quando se navega para outra**. Alterei a primeira para 1,2 cm, avancei, alterei a segunda para 1,7 cm, avancei novamente e cancelei. O arquivo salvo pelo Word manteve 680/964/1.134 twips. Um único Desfazer restaurou apenas a segunda para 850 twips, conservando a primeira em 680. O editor segue esse comportamento: cada edição aplicada pela navegação tem sua própria etapa no histórico; Cancelar descarta somente a edição atual ainda não aplicada.

### UX-256 — faltava Especifique a altura e a entrada decimal dependia do campo numérico nativo — corrigido

Acrescentei a caixa Especifique a altura. Desmarcá-la desabilita altura e regra; aplicar ou navegar retira a preferência `trHeight`. Ao voltar à linha, a caixa permanece desmarcada, o valor é 0 e a regra fica desabilitada, como na referência. O campo de altura agora aceita vírgula ou ponto decimal. Valores negativos, inválidos ou não finitos impedem aplicar/navegar e apresentam erro sem alterar o documento.

A opção de repetir cabeçalho permanece visível, porém desabilitada fora da primeira linha, em vez de desaparecer. Os valores de altura mínima/exata, quebra entre páginas e repetição são recarregados da linha visitada, sem aplicar valores antigos à nova linha.

### Teste real, exportação e evidências

No navegador, repeti a sequência 1,2 cm → Próxima Linha → 1,7 cm → Próxima Linha → Linha Anterior → Cancelar. A exportação manteve **680 twips mínimo, 964 twips exato e 1.134 twips mínimo**, correspondentes ao resultado nativo observado. Em seguida retirei a altura da primeira linha, avancei e voltei: a preferência estava desmarcada e desabilitada. Exportei novamente e abri no Word; a primeira linha ficou automática e a segunda conservou 1,7 cm exatos. O XML confirmou ausência de `trHeight` somente na primeira linha.

![Navegação de linhas nas propriedades do Word](screenshots/ux-2026-12-02/word-propriedades-navegacao-linha.png)

![Segunda linha e altura exata no editor](screenshots/ux-2026-12-02/editor-propriedades-navegacao-linha.png)

![Seleção mantida após Cancelar](screenshots/ux-2026-12-02/editor-linha-selecionada-apos-cancelar.png)

![Altura automática após revisitar a linha](screenshots/ux-2026-12-02/editor-linha-altura-automatica.png)

![DOCX exportado aberto no Word](screenshots/ux-2026-12-02/word-linhas-exportadas.png)

As amostras descartáveis e a aba temporária foram fechadas. O documento original do usuário permaneceu intocado.

### Validação e limites

Quatro novas regressões Chrome cobrem os fluxos de altura explícita/automática, no corpo e no cabeçalho: navegação circular sem edição não cria histórico; edição seguida de navegação é aplicada; Cancelar descarta a edição atual; seleção, valores, regras, cabeçalho, vírgula decimal, validação, desfazer/refazer e exportação/reimportação são verificados.

**1.456 testes distintos passaram: 1.186 VM e 270 Chrome**, com as suítes Chrome executadas em série. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq126_units.log`, `/tmp/dq126_browser.log`, `/tmp/dq126_analyze.log`.

A comparação manual usou tabela simples sem mesclas. Mesclas verticais, seleção inicial de várias linhas, alterações cruzadas entre abas e aceitação de sufixos de unidade no campo ainda precisam de comparação. A descoberta sobre aplicação durante a navegação também exige rever separadamente a hipótese de Cancelar na aba Coluna descrita nas rodadas anteriores; não foi estendida por suposição nesta rodada. A geometria visual completa do diálogo ainda difere do Word.

## Rodada 127 — aplicação das larguras ao navegar entre colunas

### UX-257 — Cancelar descartava alterações de colunas já visitadas — corrigido no fluxo verificado

A comparação com o Word nativo mostrou que **Coluna Anterior/Próxima Coluna aplica a alteração antes de navegar**. Cancelar descarta somente a edição ainda pendente na coluna atual. Cada alteração aplicada pela navegação tem seu próprio passo de Desfazer. Esta evidência substitui a hipótese de rascunho único até o OK descrita nas rodadas 120–123.

A amostra descartável tinha uma linha e três colunas, grade de 1.701 / 3.402 / 1.701 twips, tabela fixa com 6.804 twips e preferências de 25%, 50% e 33,34%. No Word, alterei a primeira para 30%, avancei, alterei a segunda para 40%, avancei e cancelei. O arquivo salvo conservou ambas as alterações: grade **2.041 / 2.722 / 2.041**, `tcW` **1500 / 2000 / 1667**, todos em `pct` (unidades de 1/50%). Um Desfazer restaurou somente a segunda preferência para 2500, com grade **2.041 / 3.402 / 1.361**. Refazer restaurou o resultado das duas alterações.

O editor agora valida e aplica as preferências antes de navegar, conserva a seleção contextual e separa o histórico dessas alterações. Valores inválidos impedem a navegação e exibem a mensagem de erro. Navegar sem editar continua sem alterar o documento ou criar histórico. A validação usa a grade atualizada, evitando calcular a segunda alteração contra a largura anterior. O comportamento de revisitar uma preferência automática continua coberto, com confirmação separada da remoção anterior.

### Teste real e exportação

Repeti no navegador 30% → Próxima Coluna → 40% → Próxima Coluna. Digitei 20% na terceira coluna e cliquei em Cancelar. As duas alterações anteriores permaneceram; os 20% pendentes foram descartados. A exportação produziu **exatamente a mesma grade e os mesmos três `tcW`** do Word nativo. Abri o DOCX exportado no Word e confirmei a tabela visualmente. Fechei as amostras e a aba temporária, mantendo o documento original do usuário intocado.

![Tabela no editor após cancelar a edição pendente](screenshots/ux-2026-12-02/editor-colunas-apos-cancelar.png)

![Referência do Word após desfazer e refazer a segunda alteração](screenshots/ux-2026-12-02/word-colunas-apos-cancelar.png)

![DOCX exportado pelo editor aberto no Word](screenshots/ux-2026-12-02/word-colunas-exportadas.png)

### Regressões e limites

Corrigi as expectativas antigas que tratavam todas as colunas como um único rascunho. Dois novos casos Chrome reproduzem os percentuais observados no Word, no corpo e no cabeçalho, incluindo Cancelar antes/depois da navegação, duas etapas de desfazer/refazer e exportação/reimportação. Os casos de centímetros, navegação circular, seleção, percentuais convertidos e largura automática também foram revalidados.

**1.458 testes distintos passaram: 1.186 VM e 272 Chrome**, com as suítes Chrome em série. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq127_units.log`, `/tmp/dq127_browser.log`, `/tmp/dq127_analyze.log`.

A comparação manual usou tabela simples sem mesclas. Alterações cruzadas entre abas, preferências conflitantes em várias linhas e seleção inicial de múltiplas colunas ainda precisam de comparação específica. O arranjo visual do diálogo e a paridade geral com o Word continuam pendentes; esta rodada corrige o comportamento de aplicação e histórico das colunas.

## Rodada 128 — Escape nos menus da faixa responsiva

### UX-258 — cancelar submenu fechava o grupo recolhido inteiro — corrigido

Voltei à sessão do Word Online indicada pelo usuário, sem editar seu documento. A guia Layout mantém os campos de parágrafo expostos e usa rolagem quando falta espaço, confirmando o comportamento já implementado. Na Página Inicial compacta, Fonte e Parágrafo se tornam grupos expansíveis. Ao cancelar os submenus de realce e de maiúsculas/minúsculas no grupo Fonte, o Word mantém o painel e devolve o foco ao controle que abriu o submenu. Na faixa ampla, o menu de maiúsculas/minúsculas aberto diretamente na faixa devolve o foco ao documento. O zoom do Chrome foi restaurado a 100%; a referência manteve as 314 palavras e Desfazer desabilitado.

No editor, reproduzi em 600 × 850 px: abrir Fonte → Aa → Escape removia ambos os níveis e focava a página. A causa era o tratamento de Escape no construtor compartilhado de menus, que executava `closeAll()`.

Agora o cancelamento identifica e fecha somente o popup do menu. Se seu controle pertence a um painel ainda aberto, o foco retorna a esse controle, inclusive quando o popup está ancorado no elemento que envolve o botão. Sem painel pai, o foco retorna ao documento ativo, preservando o comportamento observado na faixa ampla e nos menus de contexto. A alteração também permite cancelar um menu sem itens habilitados. Aplicar um comando mantém seu fluxo anterior de fechamento e execução; não foi alterado com base na observação de Cancelar.

### Verificação real e evidências

Após a correção, Escape no menu Aa manteve Fonte aberto e destacou o botão Aa. Enter real reabriu o menu; Escape voltou ao botão e outro Escape fechou o grupo, focando Expandir Fonte. Não houve alteração do texto. A aba temporária foi fechada e o tamanho do navegador foi restaurado.

![Word Online mantém Fonte e retorna ao botão Aa](screenshots/ux-2026-12-02/word-online-fonte-escape-submenu.png)

![Editor mantém Fonte e retorna ao botão Aa](screenshots/ux-2026-12-02/editor-fonte-escape-submenu.png)

Seis regressões Chrome cobrem os menus de Fonte e Parágrafo nas situações de faixa ampla, grupos recolhidos e somente guias. Verificam foco, reabertura, cancelamento em níveis, manutenção da faixa temporária até o último Escape e ausência de alterações no documento, seleção e histórico. O Enter real foi verificado manualmente, pois eventos sintéticos de teclado não executam o clique padrão dos botões nativos.

**1.464 testes distintos passaram: 1.186 VM e 278 Chrome**, com as suítes Chrome em série. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq128_units.log`, `/tmp/dq128_browser.log`, `/tmp/dq128_analyze.log`.

Esta rodada corrige a navegação de cancelamento nos menus compartilhados da faixa; não certifica todos os popups e diálogos nem todos os pontos de corte visuais do Word. A compactação de grupos não implementados, a geometria completa dos painéis e as demais diferenças do relatório continuam pendentes.

## Rodada 129 — foco visível na faixa estreita e nas galerias

### UX-259 — Tab focava estilos fora da janela — corrigido

Em 420 × 850 px, reproduzi com teclado real: partindo de Expandir Fonte, Tab alcançava Parágrafo, Normal e Título 1, mas a faixa permanecia em `scrollLeft = 0`. Normal ocupava x=343…435 e Título 1 x=437…529, fora da área útil da faixa (x=0…392, com seta à direita sobre os últimos 24 px). O foco existia, mas o usuário não conseguia enxergar o comando inteiro.

Agora a galeria revela seu cartão ao receber foco e, em seguida, a faixa revela esse mesmo controle, reservando o espaço das setas de rolagem. A rolagem é imediata para que a medição externa use a posição já corrigida da galeria. O mesmo tratamento atende à galeria de estilos de tabela, inclusive quando movida para um painel recolhido. Focar um controle não aplica formatação nem fecha o painel.

### Verificação real e evidência

Depois da correção, Tab colocou Título 1 em x=276…368, totalmente visível antes da seta: rolagem da faixa de 67 px e da galeria de 94 px. Shift+Tab revelou Normal no mesmo espaço e retornou a galeria a zero. A aba temporária foi fechada e o tamanho do navegador foi restaurado.

![Título 1 inteiro e com foco em faixa de 420 px](screenshots/ux-2026-12-02/editor-faixa-foco-visivel-420.png)

Quatro regressões Chrome verificam a galeria de parágrafo em 420 e 1.500 px e a galeria de tabela expandida e recolhida. Exercitam foco nos dois sentidos, limites de recorte e preservação do documento, seleção e histórico. O foco programático nesses testes suprime a rolagem automática do navegador; Tab e Shift+Tab reais foram testados manualmente no caso estreito.

**1.468 testes distintos passaram: 1.186 VM e 282 Chrome**, com as suítes Chrome em série. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq129_units.log`, `/tmp/dq129_browser.log`, `/tmp/dq129_analyze.log`.

Esta rodada trata o defeito de foco invisível encontrado durante a auditoria responsiva. Não afirma equivalência de toda a sequência de Tab, atalhos ou navegação por setas com o Word Online. As diferenças e funcionalidades pendentes das rodadas anteriores continuam abertas.

## Rodada 130 — manter o foco quando a faixa muda de tamanho

### UX-260 — recolher um grupo descartava o foco do teclado — corrigido

No editor a 1.500 × 850 px, usei Tab de Negrito para Itálico e reduzi a largura para 420 px. Após a reorganização, `document.activeElement` passou a `BODY`: o controle desapareceu e a navegação deixou de estar no grupo Fonte. A mesma operação também podia mover os controles de um painel aberto de volta à faixa, perdendo seu foco. A redefinição da rolagem durante o layout podia esconder novamente um cartão de estilo focado.

A faixa agora registra o controle focado antes de reorganizar seus grupos. Se o grupo se recolhe, entrega o foco ao botão que o expande. Se um painel se fecha porque a faixa voltou a ter espaço, preserva o controle original visível. Se o próprio botão de expansão desaparece, entrega o foco ao primeiro controle do grupo. Cartões que continuam focados são revelados novamente na galeria e na faixa. Quando o modo automático oculta toda a área de comandos, a guia ativa recebe o foco. Redimensionar enquanto se escreve no documento não transfere o foco para a faixa.

### Verificação real e evidência

Repeti a redução de 1.500 para 420 px: Expandir Fonte recebeu foco visível em x=191…248. Enter real abriu o painel e focou o campo Fonte. Focando Itálico no painel e voltando a 1.500 px, o painel fechou e o mesmo Itálico ficou focado na faixa. Não apliquei formatação ao documento. A aba temporária foi fechada e a dimensão do navegador restaurada.

![Foco preservado em Expandir Fonte após reduzir a janela](screenshots/ux-2026-12-02/editor-faixa-foco-apos-recolher.png)

Três regressões Chrome cobrem recolhimento, expansão, fechamento do painel por redimensionamento, cartão focado em larguras diferentes, ocultação automática por altura, ausência de roubo de foco do documento e preservação da seleção e histórico.

**1.471 testes distintos passaram: 1.186 VM e 285 Chrome**, com as suítes Chrome em série. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq130_units.log`, `/tmp/dq130_browser.log`, `/tmp/dq130_analyze.log`.

A referência Word Online continua sendo a base da estrutura responsiva, conforme as rodadas anteriores. Esta rodada reproduziu e corrigiu a perda de foco no editor; não certifica o destino exato do foco em cada transição do Word. O redimensionamento com foco dentro de submenus aninhados, todos os grupos e controles de abas contextuais ainda exige comparação específica.

## Rodada 131 — redimensionar com submenus da faixa abertos

### UX-261 — foco se perdia ao fechar submenu durante a reorganização — corrigido

A cobertura da rodada 130 ainda não alcançava o foco dentro de popups aninhados. Reproduzi em 600 × 850 px: abrir Fonte → Aa, com foco na primeira opção, e ampliar para 1.500 px. O painel e o menu fechavam, mas o foco passava a `BODY`.

O overlay agora resolve o controle de origem de um popup focado, inclusive quando o popup está ancorado em outro painel. A faixa captura essa origem antes de fechar os popups por redimensionamento e restaura o controle visível ou o botão do grupo recolhido. A posição do popup e o destino do foco podem ser diferentes: na paleta de realce, a referência geométrica continua sendo o botão dividido inteiro, enquanto o destino do foco é sua seta, evitando focar por engano a ação de aplicar a última cor. Popups persistentes não participam dessa resolução.

Também evitei restaurar a origem quando a largura da faixa não muda e o popup permanece aberto: nesse caso o foco precisa continuar no item do submenu.

### Verificação real e evidência

Após a correção, o mesmo fluxo compacta → ampla devolveu o foco a Aa; Enter real reabriu seu menu. Na paleta de realce, a mudança de 1.500 para 1.600 px devolveu o foco a “Opções de Cor do Realce do Texto”; Enter real reabriu as cores e focou Amarelo. Escape fechou a paleta. Não apliquei cores nem conversões de texto ao documento de teste. A aba temporária foi fechada e a dimensão do navegador restaurada.

![Seta de realce recebe foco após redimensionar e cancelar a paleta reaberta](screenshots/ux-2026-12-02/editor-realce-foco-apos-redimensionar.png)

Oito regressões Chrome cobrem Aa e realce nas transições 1.500→1.600, 1.500→420, 550→1.500 e 550→420 px. Verificam também que mudar somente a altura, com a faixa fixada, mantém o item focado e que documento, seleção e histórico ficam inalterados.

**1.479 testes distintos passaram: 1.186 VM e 293 Chrome**, com as suítes Chrome em série. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq131_units.log`, `/tmp/dq131_browser.log`, `/tmp/dq131_analyze.log`.

Esta rodada corrige os submenus reproduzidos no editor. Não certifica o destino exato do foco do Word em todas as transições de janela; diálogos modais, todos os menus de abas contextuais e o comportamento completo da faixa continuam exigindo auditoria.

## Rodada 132 — Referências → Adicionar Texto

### UX-262 — faltava definir o nível do texto pelo menu de Referências — implementado

Comparei com o Word para macOS em um documento descartável, preservando “Documento1 - Recuperado”. O menu Adicionar Texto contém Não Mostrar no Sumário e Nível 1, 2 e 3, com marca na opção atual. Escolher Nível 2 sobre texto normal aplicou o estilo `Ttulo2`, confirmado em `word/document.xml`. Não Mostrar no Sumário removeu o estilo do parágrafo, que voltou ao Normal; o texto permaneceu. A referência foi salva em `/Users/isaque/Downloads/dq132-adicionar-texto.docx` e fechada. Foi necessário aguardar a gravação do Word antes de ler o XML; a primeira leitura imediata ainda mostrava a versão anterior.

A faixa Referências agora oferece Adicionar Texto ao lado de Sumário e acima de Atualizar Tabela. Os três níveis aplicam os estilos de título do documento, reconhecendo os IDs localizados, e a remoção aplica Normal. Se o estilo necessário não estiver definido, ele é criado no catálogo e incluído no histórico. O menu reflete o nível da seleção; seleções mistas não exibem uma marca única. A operação usa a infraestrutura de estilos e preserva o texto e suas marcas diretas. Sumários passam a reconhecer esses parágrafos por seus níveis.

### Verificação real e evidência

No editor, substituí o corpo de uma aba descartável por “Texto para incluir no sumário”. Abri Referências → Adicionar Texto e escolhi Nível 2 com duas setas para baixo e Enter. O menu reaberto marcou Nível 2. Não Mostrar no Sumário retornou a 16 px/peso 400, preservando todas as palavras; Cmd+Z recuperou Nível 2. A aba de teste foi fechada e o tamanho do navegador foi restaurado.

![Adicionar Texto com Nível 2 marcado](screenshots/ux-2026-12-02/editor-adicionar-texto-nivel-2.png)

Seis regressões Chrome cobrem os três níveis, inclusão no sumário gerado, texto e itálico preservados, remoção, desfazer/refazer, DOCX após incluir e remover, estilos localizados/ausentes e seleção mista de vários parágrafos em um único desfazer.

**1.485 testes distintos passaram: 1.186 VM e 299 Chrome**, com as suítes Chrome em série. Análise de `lib`, `test` e `example/office_editor` sem problemas. Logs: `/tmp/dq132_units.log`, `/tmp/dq132_browser.log`, `/tmp/dq132_analyze.log`.

O botão usa o pictograma de sumário já presente no conjunto do editor; a ilustração específica de página com sinal de adição do Word ainda não foi reproduzida. A aplicação a estilos personalizados com níveis de estrutura definidos diretamente, listas multinível e todas as regiões/seleções complexas ainda precisa de comparação dedicada. Notas de rodapé/fim e os demais comandos ausentes de Referências continuam pendentes.

## Rodada 133 — ícone próprio de Adicionar Texto

### UX-263 — Adicionar Texto reutilizava o pictograma de Sumário — corrigido

A pendência visual da rodada 132 foi tratada com um SVG original: folha com dobra, linhas de texto e sinal verde de adição. O desenho distingue Adicionar Texto de Sumário e Atualizar Tabela. Segui a skill local `assets/icones2/quill-svg-icons/SKILL.md`, preservando a grade 24 × 24, o SVG editável, a proveniência e as paletas existentes. A nova entrada é `contents-add`, código `U+E163`, adicionada ao final das alocações. Nenhum vetor da Microsoft foi extraído para esse desenho.

A biblioteca canônica e os catálogos agora têm 356 ícones. As fontes colorida e monocromática e o pacote CSS/fontes usado pelo editor foram reconstruídos. As 355 entradas anteriores da biblioteca foram comparadas integralmente e permaneceram idênticas, incluindo SVG, hash, metadados e variantes monocromáticas. Seus códigos também permaneceram iguais. Uma comparação do rasterizador antes/depois em 24 px cobriu os 355 ícones × dois temas × cor/monocromático: **1.420 renderizações com pixels idênticos**. Esse resultado comprova preservação dos desenhos anteriores, não identidade visual com o Word.

### Verificação visual e no navegador

Inspecionei o novo ícone junto de Sumário e Atualizar Sumário em 16, 20, 24, 32 e 48 px, nos temas claro e escuro. Na aplicação real, conferi Referências em 1.100 e 420 px; a fonte Quill Icons estava carregada e o comando exibia `U+E163`. O menu abriu e Escape o fechou. A aba temporária foi fechada e o tamanho do navegador restaurado.

![Ícones de Sumário nos cinco tamanhos, tema claro](screenshots/ux-2026-12-02/icones-sumario-light.png)

![Ícones de Sumário nos cinco tamanhos, tema escuro](screenshots/ux-2026-12-02/icones-sumario-dark.png)

![Novo ícone de Adicionar Texto no editor](screenshots/ux-2026-12-02/editor-adicionar-texto-icone.png)

O validador canônico confirmou estrutura, hashes e identidade dos 356 SVGs com a fonte; o empacotador verificou as 132 classes públicas do editor. Passaram **321 testes distintos: 22 de conversão/rasterização de fontes e 299 em Chrome**, executados em série. A análise de `lib`, `test`, `example/office_editor` e `tool/build_icon_css.dart` terminou sem problemas. Logs: `/tmp/dq133_font.log`, `/tmp/dq133_font_tests.log`, `/tmp/dq133_compare.log`, `/tmp/dq133_browser.log`, `/tmp/dq133_analyze.log`.

A semântica de folha com adição acompanha a referência do Word, mas não foi medida equivalência pixel a pixel com seu ícone proprietário. As funcionalidades e demais divergências do editor continuam em auditoria.

## Rodada 134 — nível de sumário sem substituir o estilo personalizado

### UX-264 — Adicionar Texto apagava o estilo personalizado — corrigido

Criei um documento temporário no Word para macOS com o estilo de parágrafo **Estilo Auditoria**, baseado em Normal e com itálico. Em Referências → Adicionar Texto → Nível 2, o Word manteve o nome do estilo e o itálico; a ação foi identificada como “Estrutura de tópicos”. O DOCX salvo contém `<w:pStyle w:val="EstiloAuditoria"/>` e `<w:outlineLvl w:val="1"/>`. Ao escolher Não Mostrar no Sumário, manteve o estilo e removeu a propriedade direta de nível. A confirmação final de salvamento foi concluída e o documento temporário fechado; o documento original recuperado voltou a ficar ativo, com seu texto preservado.

O editor substituía qualquer estilo por Heading 1–3 ou Normal, o que perdia a apresentação específica do parágrafo. Agora distingue os estilos padrão de título/Normal dos demais estilos: nos demais, muda somente o nível de estrutura, mantendo o estilo, o mapa de formatação e as marcas do texto. Seleções mistas recebem o tratamento por parágrafo numa transação. O sumário e o menu consultam o nível explícito, inclusive a exclusão. A exclusão é gravada como nível 9 (corpo de texto), equivalente à ausência de nível neste caso e também capaz de sobrepor um nível herdado. Não se afirma identidade byte a byte com o XML gerado pelo Word.

A importação DOCX também passou a dar precedência ao nível efetivo explícito sobre o número inferido do nome do estilo: por exemplo, Heading1 com outlineLvl=1 reabre no nível 2, e com outlineLvl=9 reabre como parágrafo de corpo. Isso evita que a exclusão seja revertida ao reabrir o arquivo.

### UX-265 — navegação ignorava níveis diretos — corrigido

O Painel de Navegação só reconhecia nós do tipo heading. Ele agora usa a mesma resolução de nível do sumário. Em teste manual no editor, o parágrafo personalizado entrou na lista Títulos ao receber Nível 2 e saiu imediatamente ao escolher Não Mostrar no Sumário. Tabelas e caixas continuam excluídas desse mapa, conforme o comportamento já estabelecido.

### Evidências e validação

Importei no navegador o DOCX criado pelo próprio Word. Antes e depois de Nível 2, o trecho tinha o mesmo HTML de apresentação e a mesma fonte computada: `italic 16px / 21.33px Arial, sans-serif`. O menu marcou Nível 2; ao remover, marcou Não Mostrar no Sumário. A evidência visual mostra o texto mantendo seu itálico, sem assumir a aparência de Título 2.

![Nível 2 preservando o estilo e o itálico](screenshots/ux-2026-12-02/editor-sumario-estilo-personalizado.png)

Foram adicionadas quatro regressões Chrome para níveis 1–3 e seleção mista, cobrindo preservação, geração do sumário, menu, desfazer/refazer e exportação/reabertura. Três testes de codec cobrem a precedência de níveis explícitos e um teste de navegação cobre inclusão, exclusão e títulos convencionais. **1.493 testes distintos passaram: 1.190 VM e 303 Chrome**. Após o ajuste da navegação, as regressões direcionadas foram executadas novamente; não entram em dobro no total. Análise estática de `lib`, `test` e `example/office_editor` sem problemas.

Logs: `/tmp/dq134_units.log`, `/tmp/dq134_outline_view.log`, `/tmp/dq134_browser.log`, `/tmp/dq134_final_target.log`, `/tmp/dq134_analyze.log`. Referências locais de teste: `/tmp/dq134-custom-level2.docx` e `/Users/isaque/Downloads/dq134-custom-toc.docx`; não são dependências dos testes automatizados.

A comparação manual desta rodada cobre um estilo personalizado baseado em Normal. Combinações de estilos personalizados com herança profunda, listas multinível e regiões secundárias ainda precisam de comparação dedicada no Word. Notas de rodapé/fim e demais comandos ausentes de Referências continuam pendentes.

## Rodada 135 — Classificar na Página Inicial

### UX-266 — comando Classificar ausente — implementado para parágrafos

Comparei o comando no Word para macOS usando dois documentos temporários. O diálogo **Classificar Texto** apresenta Classificar por, Tipo, Crescente/Decrescente, duas chaves secundárias, opções de cabeçalho e Opções de Classificação. A classificação sem seleção alcançou os parágrafos do documento. O Word detectou automaticamente Número e Data a partir dos exemplos e produziu estas ordens:

- Texto: `10`, `2`, `abacate`, `Árvore`, `Banana`.
- Número: `texto`, `-4`, `1,5`, `2`, `10` — entradas sem número precederam os números na ordem crescente.
- Data: `10/02/2026`, `03/12/2026`, `02/01/2027`.

O comando foi acrescentado ao grupo Parágrafo, antes de Mostrar Tudo, com o ícone A/Z e seta já existente na biblioteca (`sort-ascending`). O pacote público passou a ter 133 classes, sem modificar a fonte ou os outros desenhos.

### Comportamento implementado

O diálogo permite texto, número e data, ordem crescente/decrescente, primeira linha de cabeçalho preservada e até três chaves quando os parágrafos contêm campos separados. Opções permite tabulação, vírgula ou um caractere personalizado, diferenciação de maiúsculas/minúsculas e idiomas Português (Brasil) e Inglês (Estados Unidos). Chaves secundárias ficam desabilitadas na classificação por parágrafos inteiros, como na referência observada. Números respeitam os separadores locais; datas numéricas e ISO são validadas pelo calendário. No navegador, a comparação textual usa `Intl.Collator`, incluindo acentos e diferenciação de caixa. A implementação VM dos testes usa uma comparação determinística; não se afirma equivalência universal de colação fora do navegador.

A operação move os nós completos, preservando texto, marcas e atributos de parágrafo. Uma seleção limita a operação aos seus parágrafos; terminar no início do próximo parágrafo não o inclui. Sem seleção, considera a raiz ativa. Desfazer/refazer trata a classificação como uma única ação. Cancelar ou Escape não modifica o documento; cancelar Opções volta ao diálogo principal com as escolhas anteriores. O componente de diálogo recebeu um retorno de cancelamento opcional para esse fluxo, mantendo o padrão dos outros diálogos.

### Testes manuais e regressões

No navegador, substituí o documento temporário pelo mesmo exemplo alfabético do Word, classifiquei por Enter e conferi a ordem resultante. Cmd+Z restaurou a ordem original. Em 420 px, o comando continuou acessível pelo grupo Parágrafo recolhido, e os diálogos principal e de opções ficaram inteiramente utilizáveis. Escape voltou de Opções para Classificar Texto e depois fechou o diálogo. O tamanho do navegador foi restaurado e a aba de teste fechada. Os documentos temporários do Word foram salvos como evidência local e fechados, restaurando o documento original.

![Classificar Texto no editor](screenshots/ux-2026-12-02/editor-classificar-texto.png)

![Classificar em 420 px](screenshots/ux-2026-12-02/editor-classificar-420.png)

Cinco testes VM cobrem números, datas, ordenação estável por três chaves, cabeçalho, alcance da seleção e detecção de tipo. Sete regressões Chrome cobrem os três resultados observados no Word, atributos e marcas, desfazer/refazer, DOCX, cancelamento aninhado, chave secundária numérica, cabeçalho, seleção parcial e recusa de achatamento de tabelas. As suítes completas de escritório/UI/layout/view e as três suítes Chrome passaram: **1.505 testes distintos (1.195 VM e 310 Chrome)**. Análise estática sem problemas; verificação do pacote de ícones também passou. Logs: `/tmp/dq135_units.log`, `/tmp/dq135_browser_verified.log`, `/tmp/dq135_analyze.log`.

### Pendências específicas

Classificação de linhas de tabela, inclusive células mescladas, ainda precisa ser implementada e comparada ao Word. Nesta rodada, a aplicação informa que a seleção deve conter somente parágrafos, sem transformar tabelas em texto. Ordenação atravessando quebras de seção também não está implementada. Datas por extenso, outros idiomas, ordenação de campos especiais e todas as combinações de opções ainda não foram validadas. As listas de idiomas e os controles de separador não reproduzem integralmente o diálogo nativo. Portanto, esta rodada não encerra a paridade do comando Classificar nem a auditoria geral.

## Rodada 136 — Classificar linhas de tabela (UX-267)

### Comparação no Word

Criei documentos temporários no Word para macOS com a tabela `Nome | Quantidade` e as linhas `Banana | 10`, `Abacate | 2`, `Banana | 3`. Com o cursor na tabela, Classificar abriu um diálogo contextual com os nomes da primeira linha como opções de coluna e “Com linha de cabeçalho” marcado. Escolher Quantidade alterou automaticamente o tipo para Número. A ordem resultante foi `Abacate | 2`, `Banana | 3`, `Banana | 10`, mantendo o cabeçalho. A tabela não tinha `w:tblHeader`: tratar a primeira linha como cabeçalho de classificação é distinto de repeti-la na paginação.

Em outro documento, selecionei somente as duas linhas intermediárias. O Word desabilitou a opção de cabeçalho, mostrou “Coluna 2” e ordenou apenas essas duas linhas; a última `Banana | 3` ficou no lugar. Os XMLs dos DOCX salvos confirmam os dois resultados, independentemente dos valores desatualizados que alguns controles de acessibilidade de células do Word exibiram. Referências locais: `/Users/isaque/Downloads/dq136-classificar-tabela.docx` e `/Users/isaque/Downloads/dq136-classificar-selecao.docx`.

Uma terceira tabela tinha uma célula mesclada verticalmente. O Word recusou imediatamente com “Não é possível classificar uma tabela que contém células mescladas.” e um botão OK. Referência: `/Users/isaque/Downloads/dq136-classificar-mescladas.docx`. Todos os documentos temporários foram salvos e fechados; o documento original foi restaurado.

### Implementação

Classificar agora reconhece tabelas pela seleção ativa, tanto pela Página Inicial quanto por **Tabela Layout → Dados → Classificar**, com o ícone existente. O cursor dentro da tabela classifica suas linhas; uma seleção entre células limita o comando às linhas selecionadas. A ordenação move linhas completas, preservando células, conteúdo rico, atributos e larguras. Tabelas aninhadas usam o contexto da tabela interna. Mesclagens e grades irregulares são recusadas antes de modificar o documento.

O diálogo usa as colunas como chaves, admite até três critérios, detecta texto/número/data ao escolher a coluna e permite preservar ou incluir a primeira linha. A troca de cabeçalho conserva os índices das colunas, os critérios e o foco do controle; cabeçalhos vazios, repetidos ou conflitantes usam nomes inequívocos `Coluna N`. Seleções que começam depois da primeira linha não tratam seu primeiro registro como cabeçalho. Cancelar Opções volta ao diálogo sem aplicar mudanças. Desfazer/refazer isola a classificação em uma etapa, inclusive quando o estilo condicional da tabela precisa ser recalculado na nova posição das linhas.

### Testes no navegador

Importei o DOCX da seleção parcial criado no Word, entrei em Tabela Layout e abri Classificar pelo grupo Dados recolhido. Escolher Quantidade exibiu Número; Enter produziu a ordem `2, 3, 10`, e Cmd+Z restaurou `2, 10, 3`. Em **420 × 760**, naveguei com a seta da faixa até Dados e usei o mesmo diálogo. Os campos, opções e botões ficaram dentro da janela; alternar cabeçalho manteve o foco e as colunas. Opções abriu e Escape retornou; Enter aplicou a ordenação. O DOCX com mesclagem mostrou o aviso esperado e manteve as células intactas. A dimensão do navegador foi restaurada e a aba temporária fechada.

![Classificar tabela](screenshots/ux-2026-12-02/editor-classificar-tabela.png)

![Classificar tabela em 420 px](screenshots/ux-2026-12-02/editor-classificar-tabela-420.png)

Sete novos testes VM cobrem escopo, seleção textual/retangular, tabela aninhada, seleção do nó, estabilidade, associação entre colunas e três representações de mesclagem. Cinco regressões Chrome substituem a antiga recusa genérica de tabelas: ordenação por número com cabeçalho, múltiplas chaves, seleção parcial, alerta de mesclagem e recálculo da tipografia condicional sem perder formatação direta. Incluem desfazer/refazer e exportação/reabertura DOCX. As suítes completas passaram: **1.516 testes distintos (1.202 VM e 314 Chrome)**. `dart analyze lib test example/office_editor` não encontrou problemas, e a verificação das 133 classes públicas de ícones passou. Logs: `/tmp/dq136_units.log`, `/tmp/dq136_browser.log`, `/tmp/dq136_analyze.log`.

### Pendências específicas

A classificação de linhas retangulares está implementada; a paridade integral de Classificar continua pendente. “Apenas coluna” e o campo “Usando” para classificar por subcampos dentro de uma célula ainda não foram implementados. Por isso, o diálogo de opções de tabela oferece idioma e distinção de maiúsculas/minúsculas, mas não exibe separadores sem efeito. Os estados persistidos pelo Word entre documentos, sua detecção de cabeçalho em todas as combinações de dados e os casos de classificação de parágrafos selecionados dentro de uma única célula ainda precisam de comparação. Datas por extenso, demais idiomas, objetos dentro das células e seleções atravessando tabelas/seções não estão cobertos integralmente. A recusa de células mescladas é o comportamento observado no Word, não uma promessa de reordenar mesclagens.

## Rodada 137 — Classificar somente as colunas selecionadas (UX-268)

### Referência no Word

No Word para macOS, selecionei uma coluna usando **Tabela → Selecionar → Coluna**. A opção **Apenas coluna**, em Opções de Classificação, ficou disponível; com apenas o cursor na tabela ela havia aparecido desabilitada na rodada anterior. Em uma tabela de três linhas, a primeira coluna continha `30, 10, 20` e a segunda `A, B, C`. Com Número, Crescente, Nenhuma linha de cabeçalho e Apenas coluna, o resultado foi `10 | A`, `20 | B`, `30 | C`. A tela e o XML do arquivo salvo `/Users/isaque/Downloads/dq137-apenas-coluna.docx` confirmam que só os valores da coluna selecionada mudaram de posição. O documento temporário foi fechado, restaurando o original.

Uma comparação preliminar com uma coluna intermediária e cabeçalho produziu um comportamento ainda não esclarecido no Word: voltar de Opções mudou a chave de “Coluna 2” para “Coluna 1” ou “ID”, e a tabela não mudou. Essa tentativa não foi usada como prova de ordenação de coluna intermediária. A evidência conclusiva desta rodada é a tabela simples sem cabeçalho descrita acima; a interação entre estado persistido, rótulos e índice da chave no Word permanece pendente.

### Correção

Adicionado **Apenas coluna** ao diálogo de opções de tabela. O controle fica disponível quando existe uma seleção retangular de células que cobre parte das colunas. A chave inicial passa a corresponder à primeira coluna selecionada, com detecção do tipo; ativar a opção limita as chaves às colunas desse retângulo. A opção começa desmarcada, e Cancelar não a grava. Se a chave anterior estava fora da seleção, ativar Apenas coluna volta à primeira coluna selecionada e atualiza também seu tipo, evitando classificar números como texto por conservar uma configuração da coluna anterior.

A ordenação independente mantém os atributos das linhas e todas as células externas ao retângulo no lugar. As células selecionadas são reordenadas juntas, preservando seu conteúdo e formatação. Seleções parciais respeitam também os limites de linha. Sem Apenas coluna, o comando continua movendo as linhas inteiras. Nos dois modos, a seleção final mantém as colunas originalmente selecionadas; antes ela passava a cobrir todas as colunas. Uma chamada inválida pedindo coluna isolada sem um retângulo válido não reordena o documento inteiro.

### Validação de UX e regressões

Importei no editor o DOCX criado no Word, selecionei a primeira coluna pela faixa e usei Classificar, Nenhuma linha de cabeçalho, Decrescente e Apenas coluna. O resultado foi `30 | A`, `20 | B`, `10 | C`, e Cmd+Z restaurou `10 | A`, `20 | B`, `30 | C`. Em **420 × 760**, acessei Dados pela rolagem da faixa, abri as opções, marquei Apenas coluna e cancelei os dois diálogos com Escape. A tabela permaneceu intacta. O viewport foi restaurado e a aba temporária fechada.

![Opção Apenas coluna](screenshots/ux-2026-12-02/editor-classificar-apenas-coluna.png)

![Opções em 420 px](screenshots/ux-2026-12-02/editor-apenas-coluna-420.png)

Três novos testes VM cobrem células e atributos externos preservados, retângulo de duas colunas com linhas parciais e recusa de escopo inválido. Quatro regressões Chrome cobrem os dois modos, seleção final, marcas, cancelamento, disponibilidade do controle, seleção parcial, desfazer/refazer e exportação/reabertura DOCX. As suítes completas passaram: **1.523 testes distintos (1.205 VM e 318 Chrome)**. Análise estática sem problemas e verificação das 133 classes públicas de ícones aprovada. A suíte Chrome foi repetida após a correção final do tipo ao limitar a chave à seleção. Logs: `/tmp/dq137_units.log`, `/tmp/dq137_browser_verified.log`, `/tmp/dq137_analyze.log`.

### Pendências

“Usando” e separadores para classificar subcampos dentro das células continuam ausentes. As combinações de coluna intermediária/cabeçalho e os estados persistidos do diálogo do Word ainda precisam de comparação conclusiva; os testes do editor nesses casos provam a preservação do escopo e dos dados, não a identidade de todos os estados do diálogo nativo. A detecção automática de cabeçalho em listas numéricas, classificação de parágrafos dentro de uma única célula, datas por extenso, outros idiomas e objetos nas células continuam pendentes. Esta rodada não encerra a paridade de Classificar nem a auditoria geral.

## Rodada 138 — Fórmulas em células de tabela (UX-269)

### Referência no Word

No Word para macOS, usei uma tabela com `Valor | Total`, `10 | 2`, `20 | 3` e uma última linha vazia. Na primeira célula dessa última linha, **Tabela → Fórmula** sugeriu `=SUM(ABOVE)`. Com **Formato do número** `0,00`, o resultado foi `30,00`. Reabrir o diálogo preservou expressão e formato. A expressão `=SUM(A2:A3)+B2*B3` produziu `36,00`. O arquivo `/Users/isaque/Downloads/dq138-formula-tabela.docx` contém os delimitadores de campo, a instrução `=SUM(A2:A3)+B2*B3 \# "0,00"` e o resultado em cache.

O menu **Colar função** apresentou ABS, AND, AVERAGE, COUNT, DEFINED, FALSE, IF, INT, MAX, MIN, MOD, NOT, OR, PRODUCT, ROUND, SIGN, SUM e TRUE. A lista de formatos incluiu inteiro, decimal, agrupamento de milhares, porcentagem e moeda brasileira. Também consultei a documentação oficial sobre [fórmulas em tabelas e atualização por F9](https://support.microsoft.com/pt-br/word/use-a-formula-in-a-word-table) e a [sugestão inicial de Cell.Formula](https://learn.microsoft.com/en-us/office/vba/api/word.cell.formula).

### Implementação

Adicionado **Fórmula** ao grupo **Dados** da guia contextual **Tabela Layout**, usando o ícone vetorial existente de equação. O diálogo oferece expressão, formato numérico editável com sugestões e inserção de funções na posição do cursor. A inserção de função também substitui uma seleção e mantém o cursor dentro dos parênteses. Alterar a expressão de um campo existente substitui esse campo, sem duplicá-lo. Cancelar mantém o documento intacto; uma expressão inválida permanece no formulário com a mensagem de validação.

O cálculo usa um analisador aritmético próprio, sem executar código. Inclui as 18 funções listadas, operações e comparações, referências A1 e RnCn, intervalos retangulares e ABOVE/BELOW/LEFT/RIGHT. IF avalia somente o ramo escolhido; referências a outras fórmulas são recalculadas com detecção de ciclos. Os formatos desta rodada são os sete modelos observados no Word, além do formato vazio. Há limites de tamanho e profundidade sintática e tratamento de divisão por zero e resultados não finitos.

O resultado é gravado como **campo OOXML editável**, com instrução, formato e cache, preservando as marcas do texto. **F9** atualiza fórmulas sob a seleção, inclusive em uma seleção de células; o menu contextual oferece **Atualizar Campo** e **Editar Campo…**. Inserção, edição e atualização têm limites próprios no histórico de desfazer/refazer.

### Validação de UX

Importei no navegador o arquivo criado no Word. O diálogo reconheceu `=SUM(A2:A3)+B2*B3` e `0,00`; mudar para `=SUM(ABOVE)` produziu `30,00`. Editei `10` para `15` diretamente na célula: o resultado ficou em cache até pressionar F9, quando passou a `35,00`. Cmd+Z restaurou `30,00`, mantendo a entrada `15`. Em **420 × 760**, acessei Dados pela rolagem da faixa, abri Fórmula e testei `=1/0`: o diálogo continuou legível, mostrou o erro e não alterou a tabela. Escape cancelou a edição.

Depois de atualizar novamente, exportei `/Users/isaque/Downloads/dq138-formula-tabela (1).docx`. O XML contém `=SUM(ABOVE) \# "0,00"` e `35,00`. O próprio Word abriu a exportação e identificou o resultado como **Campo = / Campo 35,00**. Fechei os documentos temporários, restaurei o original do Word, removi a substituição de viewport e fechei a aba temporária do editor.

![Fórmula importada do Word](screenshots/ux-2026-12-02/editor-formula-word.png)

![Validação de fórmula em 420 pixels](screenshots/ux-2026-12-02/editor-formula-420.png)

### Regressões e pendências

Cinco testes VM cobrem os resultados observados, as funções, referências, formatos, sintaxe inválida, resultados não finitos, campos e ciclos. Quatro testes Chrome cobrem o comando na faixa, edição de campo existente, inserção de função no cursor e sobre seleção, validação, cancelamento, marcas, F9, dependências, desfazer/refazer e exportação/reabertura DOCX.

As suítes completas passaram: **1.532 testes distintos (1.210 VM e 322 Chrome)**. Análise estática sem problemas e verificação das 133 classes públicas de ícones aprovada. Logs: `/tmp/dq138_units.log`, `/tmp/dq138_browser.log`, `/tmp/dq138_analyze.log`.

Ainda pendem referências a marcadores, referências abreviadas a linhas/colunas inteiras, formatos numéricos personalizados e outros idiomas, atualização automática ao abrir o documento e atualização conjunta com outros tipos de campo. Células mescladas, fórmulas aninhadas no mesmo parágrafo, campos divididos entre parágrafos e documentos com muitas dependências ainda precisam de comparação específica. A varredura direcional para em uma célula vazia e ignora texto não numérico; suas combinações com cabeçalhos e vazios precisam de comparação mais ampla com o Word. A apresentação dos erros e os detalhes nativos dos controles de lista também não têm paridade integral. **Colar marcador** ainda não foi implementado. Esta rodada não encerra a paridade de fórmulas nem a auditoria geral.

## Rodada 139 — Fórmulas com linhas e colunas inteiras (UX-270)

### Comparação no Word e diferença encontrada

Criei no Word para macOS uma tabela com `10 | 2 | 100`, `20 | 3 | 200` e uma terceira linha cujo resultado fica na primeira célula, seguida de `7 | 300`. Os resultados observados foram:

| Expressão na primeira célula da terceira linha | Resultado no Word |
| --- | ---: |
| `=SUM(A:A)` | 30 |
| `=SUM(1:1)` | 112 |
| `=SUM(A:B)+SUM(1:2)` | 377 |
| `=SUM(C1)` | 100 |
| `=SUM(R1)` | 0 |
| `=SUM(A1:Z1)+SUM(A1:A99)+SUM(Z99)` | 142 |

A documentação [Use a formula in a Word table](https://support.microsoft.com/en-us/word/use-a-formula-in-a-word-table) descreve referências A1 e RnCn, incluindo abreviações de linha/coluna. Porém, neste Word, `C1` foi interpretado como uma célula A1; `SUM(R)` e `SUM(C)` produziram erro de sintaxe. Por isso, a implementação desta rodada usa os intervalos inteiros **A:A / 1:1**, confirmados diretamente, e não redefine `C1` como primeira coluna. A divergência das abreviações R/C permanece registrada para comparação por plataforma/idioma.

Salvei os casos com resultados `377` e `142` em `/Users/isaque/Downloads/dq139-intervalos-inteiros.docx` e `/Users/isaque/Downloads/dq139-limites-intervalos.docx`. Inspeção independente do XML confirmou as expressões e os resultados em cache. Fechei o documento temporário e restaurei o original do Word.

### Correção e teste de experiência

O analisador agora reconhece intervalos de colunas como `A:A`, `A:B`, `AA:AB` e intervalos de linhas como `1:1`, `1:2`. A célula da fórmula continua excluída da própria soma. Referências maiores que a tabela passam a usar somente as células existentes, como no teste do Word; antes eram rejeitadas. Endereços muito grandes são limitados durante a leitura, sem criar células inexistentes nem deixar o índice inteiro transbordar. Sintaxes mistas ou fracionárias inválidas continuam sendo rejeitadas.

Importei o DOCX de referência no navegador e atualizei o campo por F9: `377` foi preservado pelo recálculo e a expressão apareceu corretamente no diálogo. Mudei para `SUM(A:A)`, obtendo `30`; inseri uma linha acima, colei `5` nas células selecionadas dessa linha e atualizei por F9: o resultado passou a `35`. Cmd+Z restaurou `30`, mantendo a linha inserida. No segundo arquivo, troquei `10` por `11` e F9 atualizou `142` para `144`, mostrando que a expressão com limites externos foi realmente recalculada. A aba temporária foi fechada.

![Intervalos inteiros importados do Word](screenshots/ux-2026-12-02/editor-formula-intervalos.png)

Três novos testes VM cobrem os resultados observados, preservação de C1, exclusão da própria célula, colunas após Z, índices enormes, células inexistentes e rejeição de intervalos inválidos. Dois testes Chrome cobrem diálogo, F9, desfazer/refazer, exportação/reabertura DOCX e inclusão de uma nova linha na soma da coluna.

As suítes completas passaram: **1.537 testes distintos (1.213 VM e 324 Chrome)**. Análise estática sem problemas; as 133 classes públicas de ícones e seus assets foram verificadas. Logs: `/tmp/dq139_units.log`, `/tmp/dq139_browser.log`, `/tmp/dq139_analyze.log`.

### Pendências

Continuam pendentes marcadores, formatos personalizados, atualização automática ao abrir, atualização conjunta de diferentes campos e os casos complexos de dependências, campos aninhados e células mescladas listados na rodada 138. As abreviações R/C e possíveis diferenças entre Word para Windows, macOS e idiomas exigem comparação específica; o teste desta rodada não prova equivalência dessas variantes. A auditoria geral continua aberta.

## Validação automatizada

Resultados da quinta rodada, incluindo navegação, estatísticas, saída da caixa e regressões anteriores:

- 439 testes de unidade de `test/unit/document_engine/ui` e `test/unit/document_engine/view/editor_view_test.dart`: passaram.
- 70 testes do codec DOCX: passaram novamente. Total desta validação: **562 testes** (509 de unidade + 53 em Chrome).
- 53 testes em Chrome, incluindo 30 regressões de UX: passaram com `--concurrency=1`. Foco de janela é global; execução concorrente de suítes que mudam foco produziu uma falha de interferência na rodada anterior, ausente na execução serial.
- `dart analyze lib test example/office_editor`: sem problemas.
- `dart run tool/build_icon_css.dart --check`: 124 classes do editor e assets da fonte verificados.
- `dart analyze` na raiz: 16 diagnósticos no exemplo AngularDart por dependência `ngdart` e template gerado ausentes. Esse exemplo não foi executado nem corrigido nesta auditoria do editor avançado.

Comandos reproduzíveis:

```sh
dart test test/unit/document_engine/ui test/unit/document_engine/view/editor_view_test.dart test/unit/document_engine/office/docx_codec_test.dart test/unit/document_engine/office/docx_watermark_test.dart
dart test test/browser/office_word_ux_regressions_test.dart test/browser/office_editor_view_test.dart test/browser/office_word_editor_test.dart -p chrome --concurrency=1
dart analyze lib test example/office_editor
dart run tool/build_icon_css.dart --check
```

## Evidências visuais

### Inserir antes — captura fornecida pelo usuário

![Inserir antes](screenshots/ux-2026-12-02/inserir-antes.png)

### Inserir após a primeira correção

![Inserir corrigido](screenshots/ux-2026-12-02/inserir-corrigido.jpg)

### Tab cria linha e contagem inclui células

![Tabela com terceira linha](screenshots/ux-2026-12-02/tabela-tab-e-contagem.jpg)

### Medidas restauradas em Configurar Página

![Medidas visíveis](screenshots/ux-2026-12-02/margens-campos-corrigidos.jpg)

### PDF exportado e renderizado

![PDF exportado](screenshots/ux-2026-12-02/pdf-exportado.png)

## Limites da cobertura

Não foram auditadas todas as combinações de tabelas mescladas, documentos reais complexos, imagens e caixas flutuantes, todos os atalhos específicos de plataforma, todos os métodos IME ou a totalidade das funções do Word. Os testes de regressão não substituem essa cobertura. Ausências e divergências restantes devem continuar no backlog de compatibilidade.

Fontes auxiliares: [atalhos oficiais do Word](https://support.microsoft.com/en-us/accessibility/word/keyboard-shortcuts-in-word), [margens no Word](https://support.microsoft.com/en-us/word/training/change-margins), além da instalação local e capturas do usuário, que são a referência visual e de locale desta auditoria.
