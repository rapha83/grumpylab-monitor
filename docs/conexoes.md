# Conectar um servidor na nuvem

O GrumpyLab aceita IPv4, IPv6 e nomes DNS. Para configurar o app, você precisa de acesso SSH ao servidor. A VPN, quando usada, é configurada fora do app.

| Uso | Destinos aceitos |
| --- | --- |
| Monitoramento e terminal SSH manuais | IPv4, IPv6 global ou privado e nomes DNS completos |
| Pareamento por QR | IP privado da interface selecionada no computador, inclusive em VPN com rota privada |
| Tela remota | IPv4 privado, IPv6 local único ou nome DNS que resolva para um desses endereços |

## Adicionar uma máquina

1. Confirme que o servidor já permite conexão SSH a partir do aparelho, diretamente ou pela VPN. Para um servidor com endereço privado, conecte a VPN antes de abrir o app.
2. No app, abra **Ajustes → Conexões → Gerenciar máquinas → +** e escolha o cadastro manual. Selecione o sistema do servidor e salve.
3. Informe o endereço no primeiro campo de conexão. Use, por exemplo, `render.example.org` ou `2001:db8::25`. Esses exemplos são fictícios. O IPv6 também aceita colchetes. Preencha a porta SSH separadamente. Não inclua protocolo, usuário, caminho ou porta no campo de endereço.
4. Informe o usuário e a chave pública Ed25519 do servidor, conferida no console do provedor. Autorize no servidor a chave pública de monitoramento gerada no aparelho. A chave privada do aparelho continua no Keychain. O app não importa arquivos de configuração SSH, aliases ou credenciais do provedor.
5. Salve e confira a primeira leitura. Para processos, modelos e múltiplas GPUs, atualize o [coletor opcional](coletor.md) se necessário. O [terminal](acesso-remoto.md) usa a própria chave e o próprio perfil.
6. Se preferir [parear por QR](pareamento.md), use a interface privada do servidor e uma rota privada entre o aparelho e o monitor. Não é necessário criar um segundo cadastro manual para a mesma máquina.

## Configurações por sistema

- **macOS** usa a conta que recebe as consultas SSH. Com o monitoramento de modelos ativado, um serviço de leitura compatível pode consultar oMLX e Ollama no próprio Mac. Para consultas por túnel SSH, configure as portas dos serviços locais e, se exigida, a chave de API no aparelho.
- **Windows** usa a conta do Windows que tem acesso à distribuição WSL desejada. Para acompanhar a RAM da distribuição, informe o nome exato dela em execução. Deixe o campo vazio para monitorar só o host. A leitura do Windows independe da execução do WSL.
- **Linux** usa ferramentas do sistema e os [sensores disponíveis](hardware.md). O [coletor opcional](coletor.md) amplia o inventário e consulta serviços locais.

No cadastro manual, autorizar uma chave em uma conta com shell pode permitir comandos além da coleta. Restrinja a conta no servidor conforme o uso pretendido. Para leitura com comandos predefinidos, prefira o pareamento em uma rede privada.

## Conectividade

- O app consulta o resolvedor do sistema a cada nova conexão por nome e aceita respostas IPv4 e IPv6 válidas. Uma sessão SSH ativa permanece no mesmo servidor até o encerramento. A chave do servidor continua sendo verificada a cada nova conexão, inclusive se o DNS mudar.
- A tela remota escolhe o primeiro endereço privado elegível na ordem do sistema e passa esse IP ao cliente RDP ou VNC. O perfil mantém o nome e a porta. Se houver mais de uma rede privada e a primeira não estiver acessível, informe o IP correto. O certificado RDP continua vinculado ao perfil. Use uma rede confiável ou VPN para a tela remota.
- O QR aceita apenas endereços numéricos privados. O monitor observa a mesma restrição para a origem da conexão. A versão considera privados os blocos IPv4 da RFC 1918 e o bloco IPv6 ULA. O intervalo compartilhado de operadoras não é tratado como rede privada. Consulte os registros da IANA para [IPv4](https://www.iana.org/assignments/iana-ipv4-special-registry/) e [IPv6](https://www.iana.org/assignments/iana-ipv6-special-registry/).
- Use um nome DNS com pelo menos dois componentes em ASCII. Para domínios internacionais, use a forma ASCII codificada. Endereços de loopback, link-local, multicast ou com sufixo de interface não são aceitos. O app não abre portas, altera firewall nem atualiza regras de acesso existentes.
- Se faltar resposta, confira o nome DNS, a porta, a rota da VPN e as permissões do servidor. Se a chave divergir, confirme a identidade pelo console do provedor antes de editar o cadastro. Não copie arquivos de acesso ou saídas de diagnóstico para o projeto.

## Interpretar o status

| Status | O que conferir |
| --- | --- |
| Falha de DNS | Verifique o nome completo e se o DNS da VPN está disponível. |
| Porta recusada | Confirme a porta e se o serviço SSH está ativo. |
| Tempo esgotado | Confira a rota e as regras de entrada do servidor ou do provedor. |
| Sem rota | Verifique a conexão de rede e a rota para o servidor pela VPN. |
| Chave do servidor divergente | A conexão foi interrompida. Confira a identidade no console do provedor antes de qualquer mudança. |

## Atualizar sem refazer cadastros

Instale o app sobre a versão anterior com o mesmo identificador, equipe de assinatura e acesso ao Keychain. Mantenha os cadastros existentes. O app não regrava os perfis para converter endereços. Para continuar usando o IPv4 anterior, não há necessidade de atualizar o serviço do QR. Para trocar a interface de um monitor já pareado, use **Instalar ou reparar** na mesma conta e ajuste o endereço no cadastro de cada aparelho.

## English

Manual monitoring and terminal profiles accept SSH over IPv4, IPv6 or a fully qualified DNS name. Enter the port separately, authorize the device public key and verify the server's Ed25519 host key via the provider console. No provider credentials are required. Private servers need a working route from the device. QR pairing requires a private numeric address. Remote desktop accepts a private address or a name resolving to one. Use trusted private networks or a VPN. Existing profiles keep their Keychain identities when updating the app in place with the same signing team and bundle identifier.
