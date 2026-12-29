# GrumpyLab Monitor

[![versão 1.0.0](https://img.shields.io/badge/vers%C3%A3o-1.0.0-238636)](CHANGELOG.md)
[![licença MIT + Commons Clause](https://img.shields.io/badge/licen%C3%A7a-MIT_%2B_Commons_Clause-007ec6)](LICENSE)
[![iOS e iPadOS 15+](https://img.shields.io/badge/iOS_%7C_iPadOS-15%2B-8250df)](docs/instalacao.md)
[![Swift com UIKit](https://img.shields.io/badge/Swift-UIKit-f05138)](docs/desenvolvimento.md)
[![Python 3.10+ para pareamento](https://img.shields.io/badge/pareamento-Python_3.10%2B-007ec6)](docs/pareamento.md)

Acompanhe computadores macOS, Windows e Linux no iPhone ou iPad. O GrumpyLab lê métricas por SSH, compara GPUs e modelos de IA e exibe interrupções e recuperações. Para interagir com uma máquina, configure separadamente o terminal ou a tela remota.

**[Instalar](docs/instalacao.md) · [Parear por QR](docs/pareamento.md) · [Configurar SSH](docs/conexoes.md) · [Guia de uso](docs/uso.md) · [English](docs/english.md)**

![Visão geral no iPad com três máquinas simuladas, geração de tokens, uso da GPU e modelos em memória](docs/images/ipad.png)

<details>
<summary>Ver o painel no iPhone Duo</summary>

<p align="center">
  <img src="docs/images/iphone-duo.png" width="380" alt="Visão geral na tela externa do iPhone Duo com cartões de três máquinas simuladas e navegação lateral">
</p>

</details>

## Versão 1.0.0

O app começa em **Demonstração**. Explore o painel com dados fictícios antes de liberar qualquer acesso. Os cadastros reais ficam em cada aparelho. A coleta e os alertas funcionam enquanto o app está em primeiro plano.

| Recurso | O que você pode acompanhar |
| --- | --- |
| Máquinas | CPU, memória, disco, tráfego, sensores e processos disponíveis |
| GPUs | Até 32 placas por máquina, com gráfico individual ou agregado [conforme o driver](docs/hardware.md) |
| Modelos | oMLX, Ollama, LM Studio e vLLM. As taxas de geração dependem dos contadores disponíveis |
| Eventos | Falhas de conexão e limites por máquina, com aviso de recuperação |
| Histórico | Gráficos de 5 minutos por padrão. Cache opcional limitado a 4 MB e até 24 horas |
| Acesso remoto | Terminal SSH, PowerShell ou WSL. VNC e RDP em rede privada ou VPN |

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

O pareamento autoriza apenas leitura. No SSH manual, as permissões efetivas dependem da conta e das restrições configuradas no servidor. Não publique portas de tela remota na internet.

## Documentação do projeto

- [Uso diário e diagnóstico](docs/uso.md) · [Dados e privacidade](docs/privacidade.md) · [Relato de segurança](SECURITY.md)
- [Arquitetura](docs/arquitetura.md) · [Compilação e testes](docs/desenvolvimento.md) · [Como contribuir](CONTRIBUTING.md)
- [Alterações da versão](CHANGELOG.md) · [Pacotes e verificação](docs/lancamento.md)

O planejamento prevê gestão de Docker e serviços na 1.1 e automação na 1.2. Coleta contínua, widgets e notificações estão em avaliação, sem versão definida.

## Licença

O código próprio e a documentação são disponibilizados sob [MIT com Commons Clause v1.0](LICENSE). É permitido usar internamente, modificar e redistribuir gratuitamente, mantendo os avisos. A licença restringe a venda do software e a oferta remunerada de produtos ou serviços cujo valor derive integral ou substancialmente dele. Consulte o texto integral antes de redistribuir.

Esta é uma licença de código disponível com restrição comercial. [Bibliotecas e recursos de terceiros](THIRD_PARTY.md) têm licenças próprias.
