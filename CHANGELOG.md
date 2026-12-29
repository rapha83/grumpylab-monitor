# GrumpyLab 1.0.0 · build 23

## Atualização

Mantenha o app instalado. Use o mesmo Bundle ID, a mesma equipe de assinatura e o acesso original ao Keychain. O iPad e o iPhone guardam seus próprios cadastros. Não é necessário gerar novas chaves, refazer o pareamento ou atualizar o coletor apenas para manter os acessos existentes.

## Mudanças desde a 0.11.0

- Salvar preferências sem editar uma conexão preserva o registro original dessa máquina. A estrutura do catálogo e os identificadores de acesso continuam os mesmos.
- O instalador guiado verifica também a data de validade do perfil de desenvolvimento e a versão do pacote antes de iniciar a transferência por USB.
- Se a leitura inicial ou o início do serviço falhar durante um reparo, o assistente tenta restaurar os arquivos da instalação anterior e reativar o serviço registrado. O reparo mantém a identidade e as autorizações.
- Um inventário muito grande deixa de impedir a leitura básica da máquina. Após uma pausa longa, o vLLM aguarda uma nova amostra para calcular a taxa. As séries antigas ficam limitadas a 96 por máquina nesse serviço.
- A leitura do cache descarta contadores inconsistentes antes de combiná-los. O histórico em memória descarta blocos expirados de uma só vez ao retomar uma sessão.
- A distribuição agora inclui pacotes separados para o projeto completo, o código-fonte e o assistente, além de uma lista de hashes SHA-256.

## Limites desta versão

O painel e a navegação são os da 0.11.0. A coleta continua em primeiro plano. O QR e a tela remota usam destinos privados. O terminal SSH pode usar o endereço público configurado manualmente. Sensores e identificação de GPU dependem do driver. Não há alteração na renovação de assinatura.

[Instalação](docs/instalacao.md) · [Atualização e testes](docs/lancamento.md) · [Privacidade](docs/privacidade.md)
