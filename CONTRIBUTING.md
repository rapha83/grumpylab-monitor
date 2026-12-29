# Contribuir com o GrumpyLab

Leia a [licença](LICENSE) e a [arquitetura](docs/arquitetura.md) antes de começar. Para uma mudança ampla, descreva o problema e a proposta em uma issue. Para assuntos confidenciais, siga a [política de segurança](SECURITY.md).

## Preparar uma mudança

1. Crie uma branch a partir de `main`. Mantenha a alteração focada em um problema.
2. Use a demonstração ou dados sintéticos. Use domínios como `node.example.org` e endereços reservados para documentação. Não anexe logs brutos, QR, arquivos de assinatura, capturas reais ou detalhes de infraestrutura.
3. Acrescente um teste que reproduza o comportamento. Preserve os identificadores do Keychain e a compatibilidade com os cadastros existentes. Para textos da interface, atualize português do Brasil e inglês.
4. Execute os [testes relevantes](docs/desenvolvimento.md#testes). Se adicionar ou remover um arquivo distribuído, ajuste `scripts/release-files.txt` e valide o pacote gerado.
5. Revise `git status --short`, `git diff --cached --check` e o conteúdo preparado antes de enviar.

## Abrir um pull request

Explique o problema, a mudança, os testes executados e o que não foi possível verificar. Inclua instruções de migração quando houver impacto nos dados. Para mudanças de interface, use imagens da demonstração. Não inclua alterações de equipe de assinatura, perfis locais ou bibliotecas compiladas.

Ao enviar uma contribuição, confirme que tem direito de disponibilizá-la nos termos do projeto. Preserve autoria e avisos de terceiros.
