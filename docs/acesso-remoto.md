# Acesso remoto

## Terminal SSH

O terminal está disponível no menu **Terminal** e no detalhe em **Máquinas**. O monitor continua fazendo apenas as consultas de leitura. Cada terminal requer configuração própria. Em **Demonstração**, a senha funciona localmente e a tela permite conhecer as opções sem criar chaves SSH, carregar perfis ou abrir conexões.

### Senha local

1. Abra **Configurar → Senha do terminal** ou selecione uma máquina em **Terminal**. No Duo, **Configurar** fica no menu de mais opções (•••).
2. Crie e confirme uma senha de 8 a 128 caracteres. A senha protege os terminais e as telas remotas deste aparelho. Nenhuma senha vem definida. Guarde-a com cuidado, pois esta versão não oferece recuperação.
3. Ao abrir um terminal, digite a senha ou use a biometria que você ativou no app. Para trocá-la em **Configurar**, informe a senha atual.
4. Após cinco falhas, aguarde 30 segundos. O intervalo aumenta em novas falhas até 15 minutos. O formulário de conexão expira em três minutos. Voltar ao painel ou enviar o app ao segundo plano encerra o acesso.

A verificação é local. O Keychain mantém um verificador PBKDF2-HMAC-SHA256 com 600 mil iterações, salt aleatório de 16 bytes e controle das tentativas. Os itens ficam acessíveis apenas com o aparelho desbloqueado e vinculados a ele. A senha do app nunca é enviada pelo SSH. O sistema pede confirmação do proprietário para gerenciar chaves e salvar perfis.

### Touch ID e Face ID

- Para ativar, abra **Terminal**, selecione uma máquina, preencha a senha atual e toque em **Ativar Touch ID** ou **Ativar Face ID**. Confirme no próprio aparelho. Qualquer digital cadastrada no sistema pode autorizar o acesso. Ative apenas se todas forem de confiança.
- Nas próximas aberturas, toque em **Usar Touch ID** ou **Usar Face ID**. A senha local continua disponível. Para conectar ao perfil salvo, a autenticação biométrica vale por até 45 segundos e para uma única conexão. Se o perfil mudar ou o prazo acabar, confirme de novo pelo sistema. Com a senha local, o sistema também solicita confirmação ao conectar.
- Em **Configurar → Senha do terminal**, preencha só a senha atual e toque em **Desativar** na opção de biometria. Trocar a senha também desativa esse recurso. O Keychain invalida o item vinculado à biometria se as digitais forem alteradas ou o Face ID for recadastrado. Use a senha para ativá-lo novamente. [Proteção do conjunto biométrico atual](https://developer.apple.com/documentation/security/secaccesscontrolcreateflags/biometrycurrentset)

### Ativação individual

- Em **Conexões**, abra o terminal da máquina, informe o endereço IP ou DNS, a porta, o usuário e a chave pública Ed25519 do servidor em formato OpenSSH. Confira a chave no próprio servidor por um canal confiável. A conexão falha se a chave apresentada for diferente.
- **Copiar chave pública do terminal** cria uma identidade dedicada à máquina no primeiro uso. Apenas a chave pública vai para a área de transferência local, por três minutos. Autorize-a separadamente numa conta que possa abrir um terminal. Mantenha o coletor e a chave de métricas restritos. A sessão interativa permite executar comandos com as permissões dessa conta.
- **Salvar perfil** guarda a configuração neste aparelho. O app não conecta ao salvar. No macOS, a sessão usa o shell da conta. No Linux, selecione o shell padrão, Bash ou Zsh. No Windows, escolha **PowerShell** ou **WSL** e informe a distribuição para este último. O WSL usa a conexão SSH com o Windows e o usuário padrão da distribuição.
- Toque em **Conectar**. O terminal usa um pseudoterminal (PTY), acompanha mudanças de tamanho e apresenta a máquina e o ambiente. O botão **Desconectar** fecha o canal. O app não grava a saída no histórico de métricas.
- **Esquecer acesso** apaga o perfil e a chave privada local dessa máquina. Para revogar a autorização no servidor, remova também a chave pública correspondente. A coleta é independente.

Os testes isolados usam um servidor no loopback com chaves temporárias e respostas simuladas. Eles exercitam a abertura de canais, a negociação de PTY, o envio de texto UTF-8, o redimensionamento, o encerramento e as recusas de identidade e de sessão. A compatibilidade com shells reais requer autorização e validação separadas em cada ambiente.

### Teclado do terminal

Use o botão de teclado no canto superior direito para mostrar ou recolher o teclado. O botão no fim da fileira de atalhos também recolhe os dois. A fileira acompanha o teclado na tela e deixa a última linha do terminal visível. Deslize a fileira para os lados para acessar mais teclas, incluindo Home, End e as teclas de função. O botão de recolher permanece à direita.

A grade de caracteres se ajusta à área livre e informa a nova largura e altura à sessão SSH. A visualização acompanha a última linha quando você está no fim do histórico. Se estiver lendo linhas antigas, a mudança de tamanho não força uma volta ao fim.

## Tela remota

Em **Conexões**, abra o ícone de monitor no topo ou entre em **Máquinas → Tela**. Escolha a máquina e desbloqueie com a senha local ou a biometria habilitada no GrumpyLab. O modo Demonstração não abre conexões. O formulário expira em três minutos.

- **macOS** usa [Compartilhamento de Tela](https://support.apple.com/pt-br/guide/mac-help/mh11848/mac) na porta 5900. Informe o nome curto e a senha de uma conta do macOS autorizada no Mac. A implementação usa VNC com autenticação Apple Remote Desktop. A tela e as teclas trafegam sem criptografia de ponta a ponta. Use apenas numa rede privada de confiança. A sessão é compartilhada com a tela física. O aplicativo não habilita serviços no Mac.
- **Windows** usa [Área de Trabalho Remota](https://learn.microsoft.com/pt-br/windows-server/remote/remote-desktop-services/remotepc/remote-desktop-allow-access) na porta 3389 com autenticação de rede. Selecione **Verificar certificado**. Compare o SHA-256 com o do certificado ativo do Windows por um canal confiável. Quando existe uma referência transferida por USB, o app também compara essa referência antes de pedir sua aprovação. Uma divergência impede a conexão. Após uma troca legítima de certificado, confira o novo valor no Windows antes de remover a aprovação antiga. Use a senha da conta do Windows em vez do PIN. A sessão RDP pode bloquear o console local mesmo em visualização.
- **Linux** permite escolher VNC ou RDP no editor da máquina. O VNC clássico aceita uma senha de até oito bytes. A imagem e as teclas não são cifradas. Use rede privada confiável ou VPN e confira o certificado se optar por RDP.
- **Toque direto** — Use a pinça para ampliar e arraste um dedo para percorrer a imagem. Toque em **Só visualizar → Ativar controle** para enviar cliques e teclas. Toque em **Controlando** para suspender o controle.
- **Mouse virtual** — Toque em **Mouse** no topo e confirme o controle se solicitado. Deslize um dedo para posicionar a seta e toque em qualquer lugar da imagem para clicar no ponto indicado. Dois toques fazem um clique duplo, um toque longo aciona o botão direito e dois dedos rolam a página. Toque em **Mouse ✓** para voltar ao toque direto.
- **Arrastar** — Posicione a seta na barra de título de uma janela ou no início do texto. Toque duas vezes, mantendo o dedo na tela no segundo toque até o ponteiro ficar destacado. Deslize e solte para concluir. Um toque longo isolado continua sendo o clique direito.
- **Tela cheia** — As setas diagonais na barra inferior ocultam os controles. O botão flutuante no canto superior direito restaura as barras. A seta circular reajusta o zoom e o X desconecta. O botão **?** mostra a ajuda e, em sessões do Mac, as métricas dos últimos cinco segundos.
- **Privacidade**. O app prioriza o perfil da tela já salvo. No primeiro uso, pode aproveitar o usuário e o endereço privado ou DNS do monitor. O cliente recebe apenas o endereço privado validado para a conexão. Depois de receber a primeira imagem, guarda endereço, porta e usuário da tela no Keychain local. O certificado RDP fica vinculado ao endereço e à porta. Os clientes não reutilizam chaves SSH, não salvam a senha do computador e não redirecionam arquivos nem a área de transferência. Quando o app perde o foco, a imagem é ocultada e o controle é suspenso. Ir para o segundo plano encerra a sessão.
