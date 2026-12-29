# Hardware e múltiplas GPUs

## Atualizar sem perder acessos

1. Instale o app por cima da versão anterior, mantendo a equipe de assinatura, o identificador do app e o acesso ao Keychain de cada aparelho. [Instruções de instalação](instalacao.md).
2. Atualize apenas o coletor correspondente à forma de cadastro de cada computador.
   - **Pareamento por QR Code**. Abra o [assistente da 1.0.0](pareamento.md) com a mesma conta do sistema e selecione **Instalar ou reparar**. Mantenha o endereço, a porta e as opções que já usa. O serviço preserva a identidade e as autorizações existentes. O inventário acompanha a leitura de hardware mesmo com os serviços opcionais desligados.
   - **SSH manual**. Atualize o [coletor local](coletor.md#coletor-opcional) usando o usuário de coleta e ative **Coletor local** no cadastro existente. Se a chave aceitar apenas comandos específicos, verifique a permissão para a consulta fixa do coletor. A instalação manual preserva o arquivo de portas.
3. Volte à aba **Máquinas** e confira o processador e as placas detectadas. Servidores anteriores continuam respondendo com as métricas básicas. Sem o novo inventário, o painel pode mostrar apenas a primeira GPU.

A atualização do coletor independe do terminal e da tela remota. Não é preciso remover a máquina nem gerar novas chaves.

## Ler o painel

Uma placa mantém o cartão simples. Com duas ou três, toque em **Todas** ou no número da GPU. Com quatro ou mais, use o menu. O gráfico compara o uso de cada placa ou isola a selecionada. A escolha afeta só o cartão. Os resumos e alertas da máquina continuam considerando o conjunto.

- **Uso médio** é a média aritmética das porcentagens de utilização. Cada placa tem o mesmo peso.
- **Potência e VRAM** somam as medições correspondentes. Cada soma e a média só aparecem quando há dados de todas as placas. Um traço indica falta de leitura.
- **Temperatura** exibe o maior valor disponível. A porcentagem de ventoinha segue a mesma regra. Em uma placa com refrigeração passiva, a ausência de leitura de ventoinha é esperada.
- **Processos** mostra os índices das placas quando o coletor consegue atribuí-los ao processo. Se o mesmo processo aparece em várias, a coluna GPU mostra o maior percentual medido.
- **Histórico** inclui o uso por placa a partir da primeira leitura compatível. Os dados anteriores continuam disponíveis no resumo da máquina. O limite total continua em 4 MB por aparelho e até 24 horas. Com mais séries, os dados mais antigos podem sair antes do prazo.

## Cobertura

O inventário identifica o processador e a quantidade de núcleos lógicos informada pelo sistema. O limite é de 32 placas por máquina. Acima dele, o painel avisa que o inventário está incompleto e omite as somas e a média.

| Ambiente | Dados que o coletor procura |
| --- | --- |
| NVIDIA no Linux e Windows | Modelo, uso, VRAM, temperatura, potência e ventoinha via [nvidia-smi](https://docs.nvidia.com/deploy/nvidia-smi/index.html). No Linux, a consulta pmon associa processos a placas quando informa uso de SM. |
| Linux com AMD ou Intel | Identificação via DRM e leituras disponíveis em sysfs e hwmon, incluindo [sensores AMD](https://docs.kernel.org/gpu/amdgpu/thermal.html). Na falta de nome comercial, pode aparecer o fabricante com o código PCI. |
| Windows com AMD ou Intel | Identificação via CIM. O modelo pode aparecer sem telemetria individual. O percentual de processo vem dos contadores do Windows. |
| Mac com Apple Silicon | Identificação do chip e leituras do macOS ou macmon, quando disponível. A GPU integrada mantém o painel do Mac. |

O coletor enxerga as placas que o sistema e os drivers expõem à conta de leitura. Não separa instâncias MIG. A lista de placas não permite deduzir qual modelo de IA está usando cada uma.

## Potência e ventilação

No macOS, a leitura básica de ocupação da GPU depende dos dados do driver. Com [macmon](https://github.com/vladkens/macmon) disponível em um caminho compatível, a consulta pode acrescentar temperaturas, potência e rotação das ventoinhas. O assistente não instala esse utilitário.

O app apresenta potência em watts e temperatura em graus Celsius. No Mac, o cartão resume a maior rotação disponível e o detalhe exibe as ventoinhas individualmente. O percentual de ventilação informado por alguns drivers não equivale a RPM.

## English

Update the app in place with the same signing team, bundle ID and Keychain access. For QR-paired machines, run **Install or repair** from the new setup package under the same account and keep the existing address and port. For manual SSH, update the optional collector and enable it in the existing machine settings. Older collectors still provide basic readings.

Choose **All** or an individual GPU. Above three GPUs, use the menu. Overall utilization is the simple mean. Power and VRAM are sums. Incomplete data hides the affected mean or sum. Temperature uses the hottest reported sensor. Driver support varies. The app tracks up to 32 GPUs per host and keeps at most 24 hours within the shared 4 MB history limit.
