# Dados e privacidade no GrumpyLab 1.0.0

O painel de demonstração usa dados fictícios. Ele não inicia a coleta das máquinas cadastradas. Ao selecionar **Conexões**, o app consulta os destinos configurados enquanto estiver ativo. O projeto não contém um serviço central de telemetria.

## Onde ficam os dados

| Local | Conteúdo | Controle |
| --- | --- | --- |
| Keychain de cada aparelho | Catálogo, endereços, contas, chaves SSH, chave opcional de API, verificador da senha do terminal e aprovações RDP | Atualize o app por cima da versão anterior com a mesma identidade de assinatura. Cada aparelho é independente. |
| Preferências do app | Fonte, retenção e opção de manter a tela ligada | Ajustes do GrumpyLab |
| Cache do aparelho | Resumos de métricas, identificadores internos, nomes de modelos e eventos | Até 4 MB por aparelho e 24 horas. Escolha Desligado para remover o arquivo. A sessão mantém leituras em memória. |
| Computador monitorado | Identidade do serviço de leitura, chaves públicas autorizadas, arquivos de configuração e coletor | O assistente do computador permite revogar um aparelho ou remover o serviço. |
| Mac de compilação | Identificador do app e da equipe usados pelo instalador guiado | Arquivo de assinatura local, fora da pasta do projeto |

O limite de 4 MB vale para o arquivo de histórico. Ele não inclui o aplicativo, as bibliotecas nem a memória usada para desenhar uma tela remota. Com o app encerrado, a limpeza por idade ocorre na próxima abertura. O sistema pode descartar o cache.

## O que passa pela rede

- O monitor recebe métricas por SSH e pode consultar serviços de IA locais, processos e contêineres, conforme o cadastro. A lista de processos fica em memória. O monitor não redireciona solicitações de geração de texto.
- Endereços por nome usam o resolvedor do sistema. Cadastre apenas máquinas conhecidas e confira a chave do servidor por uma via independente.
- O QR inclui o endereço, a porta, o nome da máquina e uma autorização temporária. Não o compartilhe. O pareamento libera apenas a leitura.
- O terminal e a tela remota são sessões separadas. A senha da tela é solicitada em cada sessão. O app restringe a tela remota a destinos privados. Use rede confiável ou VPN. Confira os [limites de cada protocolo](acesso-remoto.md).
- A instalação inicial pode baixar bibliotecas de terceiros. O Xcode usa sua conta Apple para assinatura. O app não precisa de credenciais da conta Apple para monitorar computadores.

## Remover acesso

**Remover do painel** arquiva a máquina e preserva os acessos para restauração. Para impedir novas conexões de um aparelho, revogue sua autorização no serviço de leitura e, se aplicável, no SSH interativo e no serviço de tela. Apagar um perfil local não revoga permissões no servidor.

Ao relatar um problema, use dados fictícios. Não publique capturas das suas máquinas, códigos QR, arquivos de configuração, logs completos, chaves, endereços, certificados pessoais, perfis de assinatura ou identificadores de dispositivos.

## English

Connection profiles and keys stay in each device's Keychain. The optional history file stores summaries, model names and incidents for up to 24 hours within 4 MB. Turning history off removes the file. Monitoring runs in the foreground. The app connects directly to configured computers. QR pairing grants monitoring only. Terminal and desktop access remain separate. Archiving does not revoke server access. Report issues with synthetic data only.
