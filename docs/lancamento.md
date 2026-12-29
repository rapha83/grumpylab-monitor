# Distribuição da versão 1.0.0

Os arquivos abaixo são gerados localmente pelo projeto. O ZIP automático do GitHub contém apenas os fontes.

## Escolher o pacote

| Arquivo | Conteúdo e uso |
| --- | --- |
| GrumpyLab-1.0.0.zip | Projeto Xcode com biblioteca nativa de tela remota para arm64. Descompacte no Mac e leia o [guia de instalação](instalacao.md). |
| GrumpyLab-Setup-1.0.0.zip | Assistente dos computadores e coletor opcional. Preserve as subpastas. [Pareamento](pareamento.md) |
| GrumpyLab-Source-1.0.0.zip | Código e documentação para revisão. Para compilar, gere a biblioteca descrita em [Desenvolvimento](desenvolvimento.md). |
| GrumpyLab-1.0.0-SHA256.txt | Resumo de integridade de cada ZIP. |

Os arquivos não incluem uma instalação assinada. Para verificar os três arquivos juntos, abra o Terminal na pasta com os ZIPs e o arquivo de hashes e execute `shasum -a 256 -c GrumpyLab-1.0.0-SHA256.txt`.

## Atualizar um aparelho

1. Mantenha a instalação anterior e a equipe de assinatura. Antes de instalar, confirme o Bundle ID usado nesse aparelho. Não apague o app para resolver uma falha de assinatura.
2. Atualize por cima da instalação anterior. A atualização do app não modifica as regras de rede nem os serviços nos computadores. Um agendamento que recompila a partir de outra pasta continuará usando aquela cópia do projeto.
3. Confira os nomes, a ordem das máquinas e a retenção. Abra o monitoramento, verifique os modelos e mude o período. Confira a autorização do terminal e o perfil da tela remota. Repita separadamente no outro aparelho.
4. Se aparecer apenas a demonstração, confira a fonte em Ajustes. Se os cadastros estiverem ausentes, confirme a identidade da instalação antes de salvar, esquecer acessos ou cadastrar novamente. O histórico é um cache e pode não sobreviver a uma limpeza do sistema.

## Preparar uma distribuição local

Use uma pasta limpa. Mantenha as dependências Swift nas revisões registradas. Prepare as dependências do [assistente](pareamento.md) em um ambiente de teste fora da árvore de fontes. Em um clone, gere a biblioteca nativa antes da validação completa. O exemplo pressupõe que o ambiente Python já está ativo e que o Xcode está configurado para compilar as dependências.

```sh
python3 -m pip install -r scripts/pairing/requirements.txt
RELEASE_CHECK=1 ./scripts/validate.sh
python3 -I -B scripts/release.py
cd dist
shasum -a 256 -c GrumpyLab-1.0.0-SHA256.txt
```

A opção `--source-only` gera os ZIPs de fonte e assistente sem a pasta Vendor. O processo considera apenas os caminhos revisados em `scripts/release-files.txt`. Revise essa lista quando adicionar ou remover arquivos. Um teste local não verifica as permissões ou o histórico de um repositório remoto.

## Antes de publicar

- Confira a origem e os avisos de licença dos recursos distribuídos. Inclua o arquivo LICENSE em todos os pacotes. Os avisos das bibliotecas de desktop estão em `App/DesktopLicenses.txt`.
- Revise o conteúdo dos pacotes e, se for abrir um repositório existente, também o histórico, as branches, as tags e os anexos. Use apenas capturas e amostras fictícias.
- Teste a atualização em dispositivos físicos com a assinatura correta. Valide a suspensão, a retomada, as duas orientações do iPad, a dobra do Duo e as sessões remotas em uma rede de teste.
- Confira o instalador nativo em cada sistema que será anunciado. Testes com serviços simulados não validam o início no login, o firewall ou os drivers de uma máquina real.
- Publique apenas os artefatos revisados. Os scripts de validação e empacotamento não alteram a visibilidade do repositório.
