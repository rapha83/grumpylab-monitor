# Coletor opcional e instalação manual

Para novas máquinas, o [assistente com QR Code](pareamento.md) instala um serviço de leitura separado. O cadastro manual continua disponível.

O [instalador guiado](instalacao.md) é a opção mais simples. Os comandos abaixo continuam disponíveis para instalações manuais.

## Adicionar Linux

Em **Ajustes → Conexões → Gerenciar máquinas**, toque em **+**, selecione Linux, informe o nome e salve. Em Ajustes, configure o SSH e confira a chave pública do host no próprio computador. A descoberta de recursos acontece apenas nas máquinas cadastradas.

A leitura básica em Ubuntu e Debian usa uma consulta fixa de shell com ferramentas padrão. O monitor lê CPU, memória disponível, ocupação da raiz e tráfego da interface da rota IPv4 padrão. A CPU é medida em uma janela de 250 ms. A temperatura depende dos sensores do kernel. Sem o inventário do coletor atualizado, a leitura básica tenta a primeira NVIDIA por `nvidia-smi` e, na ausência de resposta, a primeira AMD com [sensores amdgpu](https://docs.kernel.org/gpu/amdgpu/thermal.html). O driver pode expor apenas algumas leituras. No Mac, a coleta Apple Silicon continua usando macmon quando disponível. No Windows, a leitura básica de GPU usa NVIDIA. Consulte a [cobertura do inventário e as instruções de atualização](hardware.md).

**Terminal** usa o perfil e a chave exclusivos da máquina. Escolha a shell de login, Bash ou Zsh. As duas últimas precisam estar instaladas. **Tela** usa o serviço que já estiver disponível no Linux. Escolha VNC ou RDP ao editar a máquina. VNC clássico usa senha própria de até oito bytes e não cifra a imagem ou as teclas. Use somente uma rede confiável ou VPN. Para RDP, confira a impressão digital do certificado antes de aprovar. A troca de protocolo não converte a senha nem a conta da sessão anterior.

## Coletor opcional

O coletor fica desligado por padrão. Ele roda sob demanda na conta SSH, sem serviço residente, sem abrir portas e sem mudar permissões, clientes de IA ou regras de SSH. Requer Python 3.9 ou posterior. Execute no computador monitorado, como o usuário da coleta, na raiz do projeto.

### macOS e Linux

```sh
python3 -I scripts/collector.py --install
```

### Windows

```powershell
py -3 -I scripts/collector.py --install
```

O instalador grava somente `~/.grumpylab/collector.py` e preserva o arquivo local de portas. A opção **Coletor local** no cadastro autoriza o app a pedir essa consulta por SSH. A sessão do coletor é separada da leitura de hardware. O executável deve estar disponível na sessão não interativa. Se houver restrição de comandos, o administrador precisa permitir a chamada fixa definida em `CollectorSample.command` para que a coleta adicional funcione. Mantenha as restrições originais e a chave do terminal separada. Desative a opção para voltar à coleta anterior.

- Em **Máquinas**, Docker mostra nome, CPU e memória em uso dos primeiros 256 contêineres em execução. **0 ativos** indica uma consulta válida vazia. **Indisponível** indica falha de leitura. [Docker stats](https://docs.docker.com/reference/cli/docker/container/stats/) consulta apenas o daemon local se o cliente Docker já tiver permissão. CPU pode passar de 100% com vários núcleos. O coletor não solicita argumentos de processos, logs nem variáveis dos contêineres.
- Em **Modelos**, [LM Studio](https://lmstudio.ai/docs/developer/rest/list) informa as instâncias carregadas e o limite de contexto disponível. O coletor não estima tok/s para esse serviço.
- O [vLLM](https://docs.vllm.ai/en/latest/examples/observability/dashboards/) precisa fornecer métricas Prometheus identificáveis e a lista de modelos. O app calcula a média de geração por intervalo usando a diferença de `vllm:generation_tokens_total` por modelo. A primeira coleta, reinícios, contadores ausentes e intervalos acima de 30 segundos não produzem taxa. Modelos com nome diferente do rótulo do contador não recebem taxa por aproximação.
- O coletor lê o inventário do Ollama e os contadores de atividade do oMLX quando disponíveis. Os coletores anteriores e o acesso autenticado já configurado continuam disponíveis. A versão genérica não recebe chaves de API nem lê logs de prompts. Se as APIs locais exigirem autenticação, a consulta genérica sem credenciais poderá ficar sem dados.
- O app consulta apenas o computador cadastrado. O script faz requisições de leitura no loopback desse computador. Não segue redirecionamentos. Nomes de modelos e contêineres aparecem no aparelho. Não publique saídas do script.

### Processos e tempo ligado

Se estiver usando um coletor anterior à versão 0.8.0, atualize-o para habilitar esses campos. As versões anteriores continuam aceitas. O app exibe os cinco maiores valores da coluna selecionada. A resposta reúne no máximo 15 processos, com nome curto, CPU, memória residente e GPU quando disponível. O app realça nomes associados a inferência. O destaque é indicativo. Não há gravação da lista no histórico do aparelho.

O Linux consulta /proc e, quando disponível, a coluna SM de [nvidia-smi pmon](https://docs.nvidia.com/deploy/nvidia-smi/index.html) nas GPUs que informam esse contador. O app identifica os índices reportados e mostra o maior percentual por processo. O Windows consulta contadores CIM e usa o maior percentual de um motor de GPU atribuído ao processo. O macOS usa ps e sysctl. No macOS a GPU por processo fica indisponível. A utilização global de GPU continua independente. A CPU de um processo pode passar de 100% em vários núcleos.

### Portas opcionais

O arquivo `~/.grumpylab/ports.json` aceita apenas os nomes de serviço abaixo para a escolha de portas. Cada valor zero desativa a consulta correspondente. Se oMLX e vLLM estiverem no mesmo computador, indique portas distintas de acordo com a instalação. O exemplo mostra os valores padrão.

```json
{"ollama":11434,"omlx":8000,"lmStudio":1234,"vllm":8000}
```

No macOS e no Linux, desligar **Monitorar modelos** mantém Docker, processos e tempo ligado na consulta adicional. No Windows, ajuste as portas locais para desativar consultas individuais. O arquivo deve ficar fora do repositório.
