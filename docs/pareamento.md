# Parear uma máquina · GrumpyLab 1.0.0

Para servidores em nuvem, veja o [guia de conexões](conexoes.md). Para máquinas já cadastradas, veja como [atualizar o inventário de hardware mantendo os acessos](hardware.md).

O QR cadastra **uma máquina nova para monitoramento**. Cada aparelho autoriza sua própria chave de leitura no computador. Para as máquinas já cadastradas, continue usando as configurações atuais. Não remova a versão anterior do app nem troque a equipe de assinatura, o Bundle ID ou o grupo de acesso do Keychain.

## No computador

Use uma conta comum e uma rede privada confiável. É necessário Python 3.10 ou posterior, com venv e pip. Mantenha a estrutura do pacote. O assistente lê os arquivos de coleta de hardware em `Sources/MonitorCore`.

| Sistema | Como abrir |
| --- | --- |
| macOS | Abra `scripts/Setup-GrumpyLab.command` em uma sessão gráfica. |
| Windows | Abra `scripts/Setup-GrumpyLab.cmd` com o Python Launcher instalado. |
| Linux | Na pasta do pacote, execute `sh scripts/Setup-GrumpyLab.command` com systemd de usuário disponível. |

1. Se solicitado, confirme a instalação das dependências do assistente no ambiente Python isolado do usuário. Apenas essa etapa precisa baixar pacotes. Para verificar os arquivos sem instalar, passe `--check`. Para escolher o idioma, use `--lang pt` ou `--lang en`.
2. Selecione **Instalar ou reparar**. Escolha um nome exclusivo, o endereço privado IPv4 ou IPv6 da interface que o aparelho alcança e uma porta TCP dedicada disponível. Use um endereço estável. A porta sugerida é 22940.
3. Escolha se deseja incluir modelos, processos e contêineres disponíveis para a conta. Essa opção usa as consultas do [coletor](coletor.md). Serviços de IA, drivers, macmon e Docker precisam estar disponíveis. O assistente não baixa drivers, altera grupos do Docker ou importa tokens de API.
4. Confira o resumo. A confirmação instala o monitor do usuário e configura sua inicialização no login. No Mac, usa um LaunchAgent. No Linux, usa uma unidade de usuário. No Windows, usa a inicialização da conta atual.
5. Gere o QR. Ele aparece em uma página local temporária ou no terminal em Linux sem interface gráfica. Mantenha o terminal aberto. O QR é de uso único e dura três minutos. Feche a aba ao terminar. Trate o QR como privado e não publique fotos dele.

O serviço fica disponível enquanto a sessão do computador estiver ativa e só consulta métricas sob demanda. O app ainda coleta em primeiro plano, com retenção local de até 24 h. A configuração do SSH do sistema, o terminal interativo, a tela remota e o firewall ficam intactos. O sistema pode pedir permissão para conexões de entrada. Se a rede bloquear a comunicação, restrinja a regra necessária à porta escolhida e à origem privada autorizada. O assistente não modifica o roteador. Não redirecione a porta para a internet.

## No iPhone ou iPad

1. Abra **Ajustes → Conexões → Gerenciar máquinas → + → Escanear QR Code**. Se preferir manter o SSH existente, escolha **Configurar manualmente**.
2. Autorize a câmera e a rede local quando solicitado. Leia o código diretamente da tela do computador. Confira nome, sistema, endereço e escopo.
3. Toque em **Solicitar pareamento**. Compare os oito caracteres no computador e no app. Se coincidirem, confirme no terminal e identifique o aparelho. Em caso de divergência, recuse o pedido.
4. O app valida a chave pública do servidor, testa o hardware e, quando habilitado, o coletor. Só depois grava o destino e acrescenta uma máquina ao catálogo. Se estava em Demonstração, volte aos Ajustes e salve o modo Conexões.
5. Para outro aparelho, selecione **Parear aparelho** no assistente e gere outro QR.

A chave privada de cada aparelho permanece no Keychain. O QR leva a chave **pública** do serviço e um convite temporário. O monitor aceita apenas as consultas predefinidas. O pedido de pareamento usa autenticação por chave pública do SSH e depende de confirmação no computador. Não envie QR, chaves, arquivos de estado ou capturas de tela para o Git.

## Recuperação e manutenção

O reparo preserva as chaves autorizadas. Se uma falha interromper a validação da primeira leitura ou a inicialização, o assistente tenta restaurar os arquivos e o serviço anteriores. Se a falha persistir, confira se a interface antiga continua disponível e se a conta está conectada. Evite usar a remoção como tentativa de reparo.

- **Código expirado ou recusado** — confira o relógio dos dois dispositivos e gere outro QR. Saia do leitor e abra-o novamente para repetir.
- **Nome ou máquina já existente** — confira as máquinas arquivadas. Restaure o registro se já existir. A substituição automática de credenciais está bloqueada.
- **Leitura falhou depois de autorizar** — o aplicativo não salva a máquina. A aprovação pode já estar registrada no computador. Revogue-a no assistente se não concluir o cadastro.
- **Sem resposta** — confira se o usuário está logado, o serviço está ativo e o aparelho tem rota para a interface escolhida. Após mudança de endereço, repare a instalação e ajuste o endereço no cadastro existente.
- **Instalar ou reparar** mantém a identidade do monitor e os aparelhos autorizados. **Revogar aparelho** bloqueia novas consultas daquela chave, inclusive em uma conexão aberta. Arquivar no app não revoga a chave no servidor.
- **Remover serviço** encerra o monitor e remove a inicialização e os dados do pareamento desse usuário. O ambiente Python isolado é mantido. Os perfis do SSH convencional e o arquivo de portas do coletor antigo não são alterados.

## English

Run `scripts/Setup-GrumpyLab.command` on macOS, `sh scripts/Setup-GrumpyLab.command` on Linux with user systemd or `scripts/Setup-GrumpyLab.cmd` on Windows. Use a regular account with Python 3.10+, venv and pip. Keep the package together. Choose **Install or repair**, select a reachable private IPv4 or IPv6 address and an available port, review optional metrics, then confirm startup at login. The wizard leaves system SSH and firewall settings unchanged.

On the device, open **Settings → Connections → Manage machines → + → Scan QR Code**. Check the details and request pairing. Compare the device code on both screens before approving in the terminal. Each QR expires after three minutes. Repeat for each device. The monitor only serves fixed read-only queries. Terminal and remote desktop remain separate. Use **Revoke device** to remove access. If the first reading fails after approval, revoke the authorization on the computer before abandoning setup.
