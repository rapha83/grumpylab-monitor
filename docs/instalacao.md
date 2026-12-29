# GrumpyLab 1.0.0

Para servidores em nuvem, veja o [guia de conexões](conexoes.md). Para máquinas já cadastradas, veja como [atualizar o inventário de hardware mantendo os acessos](hardware.md).

Para novas máquinas, o [assistente com QR Code](pareamento.md) instala um serviço de leitura separado. O cadastro manual continua disponível.

## App no iPad ou iPhone

1. No Mac, use o Xcode compatível com o aparelho, com sua conta Apple conectada e Python 3.9 ou posterior. Confira a [matriz de compatibilidade da Apple](https://developer.apple.com/xcode/system-requirements/). Mantenha a pasta do projeto completa. O pacote completo inclui o framework RDP. Em um clone ou no ZIP de fontes, a primeira compilação [exige ferramentas adicionais](desenvolvimento.md#bibliotecas-de-tela-remota).
2. Conecte o aparelho por USB, desbloqueie e confirme a confiança quando solicitada. Se houver mais de um aparelho elegível, o instalador pedirá a seleção.
3. Abra **Install-GrumpyLab.command** no Mac. Na primeira execução, confira o Team ID e o Bundle ID no Xcode. Em uma atualização, use exatamente os mesmos da versão instalada. Não apague o app. A troca da identidade pode criar outra instalação sem acesso ao Keychain anterior.
4. Confirme a compilação e instalação. A assinatura é feita pelo Xcode. Se o Xcode pedir aprovação do SwiftTermBuildInfoPlugin, confira a dependência fixada no projeto e aprove no próprio Xcode. O instalador verifica assinatura, validade do perfil, versão, número de build e aparelho antes de transferir.
5. Após sucesso, apenas o Team ID e o Bundle ID ficam em ~/Library/Application Support/GrumpyLab/signing.json. Uma divergência interrompe o fluxo. Nenhum dado de conexão dos computadores é necessário para instalar o app.

Para verificar as ferramentas sem listar aparelhos, execute `./Install-GrumpyLab.command --check`. A verificação não assina, não instala e não avalia a conta Apple. O instalador aceita DEVELOPER_DIR, DEVICE_UDID, DEVELOPMENT_TEAM e BUNDLE_ID no ambiente. O script alternativo de desenvolvimento é descrito no [guia de compilação](desenvolvimento.md).

Em iOS ou iPadOS 15 e 16, selecione um Xcode que reconheça o aparelho como destino físico. Para transferência USB, o assistente usa pymobiledevice3 já instalado, no PATH ou indicado pelo caminho do executável em GRUMPYLAB_USB. O instalador não baixa esse programa e não entrega a ele a conta Apple. Para aparelhos a partir do iOS 17, usa devicectl. Assinatura e renovação são etapas distintas. O assistente não altera agendamentos de renovação.

## Assinatura e atualização

A assinatura de desenvolvimento tem prazo de validade. Se o app parar de abrir, verifique o perfil no Xcode e compile novamente com a mesma equipe e o mesmo identificador. Atualize no lugar. Cada dispositivo precisa de um perfil válido e mantém suas próprias chaves. O instalador não configura renovação automática. Consulte as [opções de conta da Apple](https://developer.apple.com/support/compare-memberships/).

## Coletor no computador

O coletor é opcional. Use a mesma conta da leitura SSH, com Python 3.9 ou posterior. Mantenha os dois instaladores junto de collector.py. No projeto, os três arquivos estão em scripts.

- No macOS, abra **Install-Collector.command**.
- No Linux, entre na pasta e rode `sh Install-Collector.command`.
- No Windows, abra **Install-Collector.cmd**. É necessário ter o Python Launcher (py) no PATH.

Confirme com **s** ou **y**. A instalação verifica a cópia em ~/.grumpylab/collector.py, mantém ports.json e dispensa a substituição de uma cópia idêntica. Passe --check para verificar Python e a configuração sem instalar ou consultar os serviços. Ative **Coletor local** no cadastro da máquina no app. O script não habilita SSH, não altera permissões do Docker e não cria serviços. Comandos SSH restritos precisam permitir a consulta do coletor. Veja [como funciona a coleta](coletor.md).

## Histórico local

Em **Ajustes → Histórico local**, escolha **Desligado**, **1 h**, **6 h** ou **24 h** e salve. Cada aparelho guarda seus próprios resumos de cinco minutos. Os gráficos abrem em 5 min. O período de retenção padrão de 24 h inclui apenas períodos de coleta em primeiro plano. O app descarta dados vencidos durante o uso e ao reabrir. Enquanto está fechado, o arquivo pode permanecer no aparelho até a próxima abertura. O sistema pode limpar o cache antes. Se o arquivo alcançar 4 MB, os resumos mais antigos saem primeiro. **Desligado** apaga o arquivo e mantém apenas a sessão em memória, com até uma hora de dados para os gráficos.

Em **Máquinas**, a disponibilidade corresponde à proporção de leituras de hardware bem-sucedidas entre as tentativas válidas. Três falhas consecutivas de transporte registram uma interrupção em **Eventos**. A próxima leitura válida marca a recuperação. TCP mostra o tempo de abertura da conexão utilizada pelo monitor. Uptime e processos dependem da versão atual do coletor opcional. Toque em CPU, GPU ou RAM para escolher os cinco processos em destaque. A média de uso de CPU, GPU, memória ou disco a partir de 90% aparece em laranja.

Em **Modelos**, compare a média e o pico de tok/s por máquina e serviço. O app soma os tokens de conclusões identificadas no log compatível do Ollama e os incrementos válidos do vLLM. O oMLX usa uma estimativa (≈) pela taxa e o tempo observado. Os tempos de geração e ociosidade dependem de amostras consecutivas com estado conhecido. A energia estimada em Wh representa o consumo observado da GPU durante a geração exclusiva de um modelo identificado. O app omite o valor quando não consegue separar as gerações ou faltam medições. Um traço indica informação indisponível.

## Alertas

Os avisos começam desligados em cada máquina. A coleta em primeiro plano precisa estar ativa. Não há notificações do sistema, som ou consulta em segundo plano.

| Regra | Abertura | Recuperação |
|---|---|---|
| Inacessível | 3 falhas de conexão seguidas | Próxima leitura de hardware válida |
| Temperatura da CPU ou GPU | 2 leituras no limite ou acima | 2 leituras pelo menos 3 °C abaixo do limite |
| Memória ou disco | 2 leituras no limite ou acima | 2 leituras pelo menos 2 pontos percentuais abaixo do limite |

Os limites iniciais são 90 °C para CPU, 85 °C para GPU e 90% para memória e disco. São valores de monitoramento ajustáveis, sem ação automática no computador. A memória é a proporção entre uso e capacidade. Sensores ausentes interrompem a contagem. Alertas em aberto conservam a última medição até haver novos dados. Pausar ou sair do app interrompe as sequências. A sessão mantém os 80 eventos mais recentes em memória.

## English

**Upgrading** · Install over the existing app using the same signing team, bundle ID and Keychain access. Keep your existing machine profiles. The 1.0.0 upgrade does not require pairing again. The full ZIP includes the native desktop library. The source ZIP requires building it separately. The setup ZIP is for monitored computers. [Data handling](privacidade.md#english).

**App** — Connect your unlocked iPad or iPhone over USB. On a Mac with Python 3.9+ and a compatible Xcode signed in to your Apple account, open **Install-GrumpyLab.command**. Select the device if prompted. For upgrades keep the same Apple Team ID and Bundle ID. Confirm the build and installation. Xcode handles signing. Use --check for a tools-only check. iOS 15 and 16 require a compatible Xcode and a local pymobiledevice3 executable for USB transfer. Newer devices use devicectl. The installer leaves renewal schedules unchanged.

**Optional collector** — Keep collector.py and the launchers together. Under the SSH monitoring account, open **Install-Collector.command** on macOS, run **sh Install-Collector.command** on Linux or open **Install-Collector.cmd** on Windows. Use Python 3.9+ and the py launcher on Windows. Confirm with **y** and turn on **Local collector** in the machine editor. The installer preserves ports.json and existing permissions. Restricted SSH configurations must already allow the collector command.

**Alerts** — Open **Settings → Connections → Manage machines**, edit a machine, turn on **Local alerts**, adjust thresholds and save. Tap the overview alert strip to see active alerts and recoveries in **Events**. Connection alerts require three consecutive failures. Temperature and usage alerts require two consecutive high readings and two readings below the recovery boundary. Missing sensor readings never indicate recovery. Alerts run silently while monitoring in the foreground.

**Local history** — Choose Off, 1 h, 6 h or 24 h in Settings and tap Save. The default chart window is five minutes. Each device keeps up to 24 hours of five-minute summaries, limited to a 4 MB cache. Only foreground monitoring produces samples. Expired records are removed during use and on the next launch. Off deletes the file and keeps up to an hour of live charts in memory. Updating the optional collector enables uptime and sortable process readings. The app does not save process names. Model totals marked ≈ are estimates. GPU energy is estimated only for exclusive generation with power readings.
