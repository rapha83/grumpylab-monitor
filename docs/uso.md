# Usar o painel

[Instalação](instalacao.md) · [Conexões](conexoes.md) · [Terminal e tela remota](acesso-remoto.md)

## Organizar as máquinas

Em **Ajustes → Conexões → Gerenciar máquinas**, toque em uma máquina para editar o nome, o ícone, o grupo ou o favorito. Arraste pela alça para mudar a ordem. O sistema operacional fica fixo após o cadastro. O ícone padrão do Linux é o Tux.

A partir de quatro máquinas, o seletor vira um menu. Com sete ou mais, os filtros por grupo e favoritos restringem os cartões, a lista de modelos e a soma de tok/s. As máquinas ocultas continuam em monitoramento e podem gerar eventos.

**Remover do painel** interrompe a coleta e mantém os acessos. Para recuperar a máquina, selecione-a em **Removidas**. Mantenha pelo menos uma máquina no painel. Para impedir novas conexões, [revogue o acesso no computador](privacidade.md#remover-acesso).

## Interpretar as leituras

- **Visão geral** compara as máquinas. Troque o período para consultar os dados disponíveis. Um traço significa que o sensor ou o serviço não forneceu a leitura.
- **Máquinas** mostra a disponibilidade e os [sensores de hardware](hardware.md). Com o [coletor](coletor.md), toque em CPU, GPU ou RAM para ordenar processos.
- **Modelos** separa as séries por modelo, serviço e máquina. A soma em tok/s considera taxas simultâneas disponíveis. Uma média final do Ollama não entra na soma ao vivo. O sinal ≈ indica uma estimativa.
- **Eventos** reúne interrupções, [alertas locais](instalacao.md#alertas) e recuperações. Ative e ajuste limites no editor de cada máquina. A coleta para quando o app vai para segundo plano.

O inventário do Ollama informa os modelos carregados. Para exibir tok/s, o GrumpyLab precisa receber contadores de uma integração de log compatível. O coletor genérico não lê esse log. Consulte [taxas de geração](arquitetura.md#taxas-de-geração).

## Usar como painel fixo

Em Ajustes, **Manter tela ligada** vale enquanto o app está ativo. Quando ele perde o foco, o sistema retoma o controle. No Modo Mesa do iPhone Duo, o gráfico de geração ocupa a parte superior. Use a base para selecionar uma máquina, mudar o período ou abrir uma sessão remota.

## Resolver problemas

| Sintoma | O que conferir |
| --- | --- |
| Só aparecem exemplos | Salve **Conexões** como fonte e confira a permissão de rede local. |
| Todas as máquinas ficaram inacessíveis | Confira Wi-Fi, rota da VPN e regras de endereço de origem. Uma reserva DHCP da rede sem fio não determina o endereço da VPN. |
| Chave do servidor divergente | Interrompa a conexão e confira a nova chave diretamente no servidor antes de alterar o cadastro. |
| QR expirou | Confira o relógio dos dois lados e gere outro convite no assistente. |
| Modelo carregado sem taxa | Confira se há uma geração em andamento e se o serviço fornece os contadores necessários. |
| O app deixou de abrir após alguns dias | Verifique a validade da assinatura no Xcode. [Atualize no lugar](lancamento.md#atualizar-um-aparelho) com a mesma identidade. |
