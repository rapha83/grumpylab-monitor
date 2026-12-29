# GrumpyLab Monitor

[![versão 1.0.0](https://img.shields.io/badge/vers%C3%A3o-1.0.0-238636)](CHANGELOG.md)
[![licença MIT + Commons Clause](https://img.shields.io/badge/licen%C3%A7a-MIT_%2B_Commons_Clause-007ec6)](LICENSE)
[![iOS e iPadOS 15+](https://img.shields.io/badge/iOS_%7C_iPadOS-15%2B-8250df)](docs/instalacao.md)
[![Swift com UIKit](https://img.shields.io/badge/Swift-UIKit-f05138)](docs/desenvolvimento.md)
[![Python 3.10+ para pareamento](https://img.shields.io/badge/pareamento-Python_3.10%2B-007ec6)](docs/pareamento.md)

**Use o iPad como painel do seu laboratório ou acompanhe seus servidores pelo iPhone.** O GrumpyLab reúne computadores macOS, Windows e Linux em uma só tela. Você pode ver quais máquinas estão sob carga, quanto de memória de vídeo cada GPU usa e quantos tokens por segundo os modelos de IA geram.

Para coletar métricas, o app se conecta por SSH a cada máquina, na rede local ou na nuvem. Você não precisa manter um servidor central. Se precisar investigar um problema, abra o terminal ou a tela remota no próprio app. Cada um desses acessos exige autorização separada.

**[Instalar](docs/instalacao.md) · [Parear por QR](docs/pareamento.md) · [Configurar SSH](docs/conexoes.md) · [Guia de uso](docs/uso.md) · [English](docs/english.md)**

![Visão geral no iPad com três máquinas simuladas, geração de tokens, uso da GPU e modelos em memória](docs/images/ipad.png)

Na demonstração acima, os modelos A e B geram **26 e 19 tokens por segundo**. A soma no gráfico é **45 tok/s**. O modelo C está carregado e ocioso, então fica fora da soma.

<details>
<summary>Ver o painel no iPhone Duo</summary>

<p align="center">
  <img src="docs/images/iphone-duo.png" width="380" alt="Visão geral na tela externa do iPhone Duo com cartões de três máquinas simuladas e navegação lateral">
</p>

</details>

## Versão 1.0.0

O app abre em **Demonstração**, com dados fictícios. Experimente os gráficos, troque de máquina e explore as abas do painel antes de configurar uma conexão.

| Aba | O que você pode fazer |
| --- | --- |
| **Visão geral** | Compare CPU, memória, disco e tráfego de rede entre máquinas. Acompanhe a geração de tokens ao lado do uso de GPU, temperatura e potência. |
| **Máquinas** | Selecione uma GPU ou compare até [32 placas por máquina](docs/hardware.md). Com o [coletor opcional](docs/coletor.md), ordene processos por CPU, GPU ou RAM e veja o consumo de CPU e memória dos contêineres Docker em execução. |
| **Modelos** | Veja em qual máquina e serviço cada modelo está carregado. Compare a média e o pico de geração no período escolhido e consulte o uso de contexto quando disponível. |
| **Eventos** | Identifique quando uma máquina ficou inacessível e quando voltou. Configure [alertas por máquina](docs/instalacao.md#alertas) para temperatura da CPU e da GPU, memória e disco. |

Os gráficos começam nos **últimos 5 minutos**. Você pode consultar de 1 minuto a 24 horas, conforme os dados disponíveis. O histórico local é opcional e ocupa até 4 MB por aparelho. **A coleta e os alertas só funcionam em primeiro plano.** Para usar o iPad como painel fixo, ative **Manter tela ligada**. O bloqueio automático do sistema volta a valer quando o app perde o foco.

### Monitoramento de modelos de IA

O gráfico separa as curvas por modelo, serviço e máquina. A soma **Σ** considera as taxas simultâneas disponíveis. O GrumpyLab consulta os serviços no computador monitorado, sem redirecionar os pedidos dos seus clientes de IA.

| Serviço | Dados disponíveis |
| --- | --- |
| **oMLX** | Atividade, taxa de geração, fila e uso de contexto quando informados pelo serviço. |
| **Ollama** | Modelos carregados e indícios de uso recente. Para exibir tok/s, é necessária uma [integração de log compatível](docs/arquitetura.md#taxas-de-geração). O coletor padrão não lê esse log. |
| **LM Studio** | Instâncias carregadas e limite de contexto. O app não estima tok/s para esse serviço. |
| **vLLM** | Taxa média por modelo calculada entre duas leituras dos contadores de geração do Prometheus. |

### Terminal e tela remota

- **Terminal SSH** — Use o shell da conta no macOS, escolha entre o shell padrão, Bash e Zsh no Linux ou abra PowerShell e WSL no Windows.
- **Tela remota** — Acesse o Compartilhamento de Tela do Mac, o RDP do Windows ou VNC/RDP no Linux. A sessão começa em modo de visualização. Ative o controle para usar o mouse virtual, clicar com o botão direito e arrastar janelas.
- **iPhone Duo** — Na tela externa, a navegação fica na lateral. No [Modo Mesa](docs/uso.md#usar-como-painel-fixo), acompanhe o gráfico na parte superior e use a base para selecionar uma máquina ou abrir uma sessão.

Os perfis e as chaves ficam no Keychain de cada aparelho. O [acesso remoto](docs/acesso-remoto.md) usa uma senha local do app, com opção de Touch ID ou Face ID.

## Primeiros passos

Você precisa de um Mac com Xcode compatível, uma conta Apple para assinar o app e um iPhone ou iPad com sistema 15 ou posterior. O instalador usa Python 3.9 ou superior. Confira os [requisitos de compilação](docs/desenvolvimento.md#bibliotecas-de-tela-remota) se estiver usando o código-fonte.

1. **No Mac**, na raiz do projeto, execute `./Install-GrumpyLab.command --check`. Conecte e desbloqueie o aparelho. Abra [Install-GrumpyLab.command](Install-GrumpyLab.command) e confira a equipe e o identificador do app.
2. **No computador monitorado**, escolha o [assistente de leitura](docs/pareamento.md) ou use um [servidor SSH existente](docs/conexoes.md). O assistente requer Python 3.10 ou superior e uma rede privada.
3. **No app**, abra **Ajustes → Conexões → Gerenciar máquinas → +**. Leia o QR e compare o código nos dois lados ou escolha o cadastro manual. Salve a fonte **Conexões** e confira a primeira leitura em **Máquinas**.

**Já usa o GrumpyLab?** Atualize por cima da instalação anterior com o mesmo identificador de app, equipe e acesso ao Keychain. Confira o [guia de atualização](docs/lancamento.md#atualizar-um-aparelho) antes de trocar de Mac ou renovar a assinatura.

## Escolha o acesso necessário

| Objetivo | Caminho recomendado |
| --- | --- |
| Somente métricas em rede privada | [Pareamento por QR](docs/pareamento.md) com serviço de leitura |
| Monitorar um servidor em nuvem | [SSH manual](docs/conexoes.md) com chave do servidor conferida por um canal independente |
| Ver processos, serviços de IA e contêineres | [Coletor opcional](docs/coletor.md) |
| Executar comandos ou controlar a tela | [Terminal e tela remota](docs/acesso-remoto.md), com autorização própria |

O pareamento por QR autoriza apenas leitura. A tela remota exige um destino em rede privada, acessível diretamente ou por VPN. No SSH manual, as permissões efetivas dependem da conta e das restrições configuradas no servidor. Não publique portas de tela remota na internet.

## Documentação do projeto

- [Uso diário e diagnóstico](docs/uso.md) · [Dados e privacidade](docs/privacidade.md) · [Relato de segurança](SECURITY.md)
- [Arquitetura](docs/arquitetura.md) · [Compilação e testes](docs/desenvolvimento.md) · [Como contribuir](CONTRIBUTING.md)
- [Alterações da versão](CHANGELOG.md) · [Pacotes e verificação](docs/lancamento.md)

O planejamento prevê gestão de Docker e serviços na 1.1 e automação na 1.2. Coleta contínua, widgets e notificações estão em avaliação, sem versão definida.

## Licença

O código próprio e a documentação são disponibilizados sob [MIT com Commons Clause v1.0](LICENSE). É permitido usar internamente, modificar e redistribuir gratuitamente, mantendo os avisos. A licença restringe a venda do software e a oferta remunerada de produtos ou serviços cujo valor derive integral ou substancialmente dele. Consulte o texto integral antes de redistribuir.

Esta é uma licença de código disponível com restrição comercial. [Bibliotecas e recursos de terceiros](THIRD_PARTY.md) têm licenças próprias.
