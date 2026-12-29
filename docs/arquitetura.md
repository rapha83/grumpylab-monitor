# Arquitetura do GrumpyLab

O app conecta o aparelho diretamente aos computadores cadastrados. Não há servidor central. O [assistente com QR Code](pareamento.md) instala um serviço de leitura com comandos fixos. O [cadastro manual](conexoes.md) usa o SSH já configurado pelo operador.

| Área | Responsabilidade |
| --- | --- |
| `App/` | Ciclo de vida, interface UIKit, conexões, Keychain e histórico local |
| `Sources/MonitorCore/` | Modelos, interpretação das leituras, agregação e regras de alerta |
| `Native/DesktopRDP/` | Integração do cliente RDP com o app |
| `scripts/pairing/` | Assistente e serviço dedicado de leitura |
| `scripts/collector.py` | Consultas opcionais no computador monitorado |
| `Tests/` | Testes isolados do núcleo e das ferramentas Python |

## Identidade das máquinas

O catálogo local no Keychain guarda nome, plataforma, ícone, grupo, favorito e ordem. As três identidades iniciais mantêm os sufixos de conta da versão 0.4.2. Na ausência do catálogo, o app usa essas identidades sem regravar as credenciais. O primeiro ajuste no gerenciador salva o catálogo. Novos cadastros recebem UUIDs permanentes.

A chave de leitura continua por dispositivo. Perfil de monitoramento, perfil e chave privada de terminal, destino de tela e certificado continuam em contas próprias por identidade. Arquivar retira a máquina da coleta e permite restaurar o mesmo ID. A leitura de um catálogo inválido interrompe a coleta e impede sobrescrita nos Ajustes. Os índices da interface servem apenas à seleção na lista atual.

## Interface universal

O UIKit mantém uma instância do monitor durante a sessão. O iPad em largura ampla mostra até três máquinas por linha. O iPhone Duo prioriza consulta rápida. Fechado, mostra um resumo de cada máquina. Aberto em paisagem, a visão geral compara três máquinas quando a área útil tem pelo menos 740 × 440 pontos e não há divisão ativa. Em retrato, o painel usa duas colunas a partir de 620 × 490 pontos. A aba Máquinas usa lista e detalhe com rolagem independente. Ao redimensionar a janela, o painel conserva a máquina, a página e o período. Em janelas estreitas, volta a uma coluna.

O DashboardSurface consulta as regiões de divisão do UIKit no SDK 27.1 ou posterior. Quando a dobra está ativa, organiza os painéis lado a lado ou um acima do outro e respeita as margens da região. Uma divisão muito próxima da borda usa apenas o lado maior. O iPadOS 15 continua com o caminho de layout sem essa API. [Guia do Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) · [Áreas reservadas no UIKit](https://developer.apple.com/documentation/uikit/uiview/reservedregion)

## Coleta

Uma tarefa principal por host em primeiro plano, sem chamadas sobrepostas na mesma sessão. O cliente SwiftNIO SSH mantém uma conexão principal por máquina. Com WSL configurado, a lista de distros e a leitura de memória usam conexões próprias, abertas sob demanda. Isso evita que um servidor Windows com comando SSH restrito repita a primeira consulta nos outros canais. O app reutiliza as conexões entre rodadas e fecha todas ao sair do primeiro plano. Depois de cada rodada aguarda cinco segundos nos Macs e no Linux e três no Windows. Depois de quatro amostras leves, sem modelos ou alertas ativos, o intervalo passa a dez segundos. A atividade volta a reduzir o intervalo. A demonstração atualiza a cada dois segundos.

- No Linux, a consulta fixa lê dados do kernel e do sistema de arquivos. A leitura da GPU prefere NVIDIA e usa AMD quando a primeira não responde. O cadastro mantém o tipo de sistema e um identificador independente do nome.
- O [coletor opcional](coletor.md) usa uma sessão SSH separada para não bloquear o painel de sensores. Um ciclo começa cinco segundos após o fim do anterior. Os campos adicionais do catálogo são opcionais. Sem ativação explícita, o monitor mantém a sequência de consultas anterior.
- Nos Macs, o comando fixo consulta capacidade, disco, contadores de rede, ocupação da GPU e uma amostra de sensores quando disponível. A taxa de rede usa o intervalo real entre leituras. Se qualquer contador reiniciar ou a interface mudar, a taxa correspondente fica indisponível.
- No Windows, o PowerShell consulta CPU pelo contador total de tempo de processador, com recurso a LoadPercentage na ausência do contador. Também recebe memória, disco e totais acumulados da rede. A soma das interfaces inclui adaptadores virtuais e pode contabilizar tráfego interno. A taxa depende de duas leituras válidas. O driver NVIDIA informa GPU, temperatura, potência, ventoinha e VRAM. O WSL é opcional. A lista de distros ativas vem antes da consulta de memória da distribuição selecionada. Existe uma pequena janela entre a verificação e a consulta na qual o estado pode mudar.
- No macOS, o monitor lê o oMLX por `GET /admin/api/activity` e o Ollama por `GET /api/ps`. No Windows, o coletor pode incluir o Ollama na leitura de hardware, independentemente do WSL. As APIs ficam no loopback de cada máquina.
- Um serviço de leitura com suporte a ambos os modelos pode enviar duas linhas, `GL-MODELS/2 omlx <base64>` e `GL-MODELS/2 ollama <base64>`. Cada uma contém a resposta JSON de uma API. Uma linha ausente ou inválida no par afeta apenas aquele serviço. A chave do oMLX permanece no Mac. O formato antigo `GL-MODELS/1 <base64>` ainda funciona para o oMLX do Mac A e o Ollama do Mac B e do Windows.
- Com o monitoramento habilitado e sem coletor, cada Mac pode usar as portas configuradas separadamente por túnel SSH. Só o pedido ao oMLX pode receber o cabeçalho de autenticação. Cadastros antigos preservam a porta original. O app não tenta abrir túneis adicionais quando recebe a resposta do coletor.
- Quando um Mac anuncia `GL-ACTIVITY/1`, o app envia o comando fixo `grumpylab-activity-v1` entre as rodadas de sensores. Cada consulta devolve os modelos dos dois serviços. O app aguarda 600 ms entre uma resposta e a próxima consulta. A leitura rápida continua mesmo com um serviço fora do ar. Se ambos falharem, a próxima rodada de sensores retoma a tentativa.
- O oMLX informa `tokens_per_second` ou os valores para calcular `generated_tokens / elapsed_seconds`. A geração tem prioridade sobre o carregamento. Cada Mac mantém o próprio histórico e uma fonte ausente deixa uma lacuna. O Ollama informa modelos em memória. O app usa o avanço de `expires_at` em duas amostras do mesmo modelo como indício de uso recente, limitado a prazos futuros menores que um dia. A renovação não mede geração ou tok/s.
- Os comandos e caminhos das APIs são fixos. O único argumento de processo configurável é o nome da distro, com limite de tamanho e alfabeto permitido. Todos os dados de conexão ficam no Keychain do dispositivo.

## Taxas de geração

Uma integração opcional de log, externa ao coletor genérico, pode filtrar os últimos 128 KiB de `server.log` na própria máquina. O app recebe até 48 medições por leitura. O texto do log, os pedidos e as respostas ficam fora desse protocolo.

- `GL-LOG/1 <arquivo> <tamanho>` identifica a geração do arquivo e seu tamanho em bytes.
- `GL-RATE/1 <fim> <slot> <tarefa> <tipo> <tokens> <taxa>` usa a posição em bytes após a linha completa. O tipo `L` indica a janela de geração `tg_3s`, `F` a média final de `eval time` e `P` o processamento de entrada. A soma usa apenas medições `L` recentes. O formato do log varia com a versão e o mecanismo de inferência.
- O coletor pode incluir as capacidades verificadas por `/api/show` na entrada de cada modelo de `/api/ps`. O app exclui candidatos exclusivos de embeddings. Se a máquina tiver vários geradores possíveis, a taxa fica em uma série sem atribuição. A legenda distingue instâncias de nomes iguais em outras máquinas e serviços.
- O app ignora os registros anteriores à abertura, retomada, rotação ou truncamento. O cursor impede leituras duplicadas. Uma taxa expira em sete segundos. Após uma falha de leitura, o app recupera médias novas por até 90 segundos se o trecho ainda estiver disponível. O eixo representa o horário de coleta.
- O coletor do oMLX pode enviar `GL-STATS/1 <prompt> <cache> <prefill>` com os totais de entrada, de tokens reaproveitados e a velocidade média de prefill da sessão. O gráfico usa a velocidade de prefill atual quando disponível.

## Estado e falhas

`Monitor` reúne leituras, amostras detalhadas de até uma hora e resumos de até 24 horas, estado dos serviços e eventos locais. Os parsers puros em `Sources/MonitorCore` deixam leituras ausentes como opcionais. A falha de um serviço preserva a leitura da máquina. Uma falha no comando da máquina interrompe a exibição de dados atuais e introduz lacunas nos gráficos.

A resolução DNS e a conexão TCP têm prazos separados de seis segundos cada. O prazo de cada consulta é de oito segundos. Há recuo progressivo até um minuto e limite de 1 MiB por resposta. Após três falhas de transporte o estado passa a inacessível. Recusa da chave ou divergência de identidade bloqueia novas tentativas na sessão. Pausar ou sair do primeiro plano fecha as conexões. Mudar de fonte ou de modo limpa as leituras.

### Histórico curto

O app mantém as séries ao vivo em memória. RecentHistory agrupa os últimos 15 minutos em intervalos de cinco segundos, a última hora em minutos e o restante em cinco minutos. A gravação consolida tudo em períodos de cinco minutos. A média usa a soma e a quantidade de leituras válidas. Uma janela descarta o primeiro bloco quando ele começa fora do período solicitado. Esse recorte pode deixar de fora parte de um intervalo. Pausas e leituras ausentes introduzem lacunas.

HistoryFile usa uma fila serial, proteção de arquivo completa e substituição atômica em Caches. O app grava na virada de um período de cinco minutos, ao interromper a coleta e ao mudar a retenção. O arquivo guarda IDs internos de máquinas, nomes de modelos, serviços, contadores, estatísticas e até 256 transições. Eventos exibe até 80 registros. O arquivo exclui destinos, chaves, argumentos, nomes de processos e texto dos eventos. Se exceder 4.000.000 bytes, a gravação descarta primeiro os períodos mais antigos. Uma atualização exclusiva de retenção dispensa regravar o Keychain.

## Terminal

No Duo, `DashboardTabs` hospeda uma só instância do painel em contêineres nativos. Tanto o menu quanto o detalhe passam por `TerminalLock`. Um ator serializa as operações com o verificador de senha no Keychain. O perfil interativo tem uma chave própria por máquina e exige autenticação do proprietário para conectar. Nenhum token das APIs de modelos integra esse perfil.

`InteractiveSSH` usa uma nova conexão do SwiftNIO SSH, valida a identidade do servidor e aguarda confirmação do PTY e do shell. O SwiftTerm recebe apenas os bytes da sessão. O app não atende solicitações remotas de links ou da área de transferência. A saída fica oculta quando o app perde o foco. O segundo plano encerra a sessão. [Uso e limites](acesso-remoto.md)

## Verificação

`swift test` cobre parsers, rotação de várias ventoinhas, campos ausentes, dados de modelos, histórico, endereços privados, WSL, geometria da dobra, seleção de terminal, verificação de senha e bloqueio por tentativas. No iPad, confira a passagem de **Gerando** para **Ocioso**, a última taxa e a leitura simultânea de WSL e Ollama. Valide a transição entre telas do Duo também no aparelho.

## Alertas e idioma

Cada item do catálogo pode ter um campo opcional de regras. Os dados das conexões e as chaves continuam nos itens originais do Keychain. As sequências de amostras ficam na memória da sessão. O histórico local preserva as transições de alerta e de conectividade. Ao reabrir, o app valida as regras e considera a última medição desatualizada até receber um novo valor. O monitor avalia apenas a leitura principal de cada máquina. Consultas de modelos, WSL e Docker não contam como novas amostras. A faixa e Eventos abrangem todas as máquinas monitoradas, inclusive as ocultas por filtro.

O projeto inclui Localizable.strings e InfoPlist.strings em pt-BR e en. Os estados usados na lógica dos modelos permanecem independentes da tradução exibida. O teste de idiomas compara as chaves e o número de argumentos dos dois catálogos.
