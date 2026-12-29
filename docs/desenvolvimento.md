# Compilar e testar

O projeto Xcode compila o aplicativo. O `Package.swift` da raiz permite testar o núcleo separadamente, sem UIKit. O alvo mínimo é iOS ou iPadOS 15. Para instalar em um aparelho, verifique também se a [versão do Xcode](https://developer.apple.com/xcode/system-requirements/) oferece suporte direto a ele.

## Bibliotecas de tela remota

O clone e o ZIP de fontes não contêm a biblioteca RDP. Use um Mac com Xcode selecionado, CMake 3.31, Ninja, Perl, Make, curl e shasum. O instalador guiado executa a compilação se necessário. Para abrir o projeto diretamente no Xcode, execute primeiro na raiz do clone:

```sh
./Install-GrumpyLab.command --check
./scripts/build-desktop.sh
open GrumpyLab.xcodeproj
```

O script verifica o SHA-256 dos arquivos do FreeRDP e do OpenSSL e gera `Vendor/GrumpyRDP.xcframework` para dispositivo e simulador arm64. Defina `DESKTOP_ARCHIVES` com o caminho absoluto dos arquivos de origem se já os tiver. Repita após modificar `Native/DesktopRDP`. O ZIP completo gerado pelo projeto inclui a biblioteca.

## Projeto e assinatura

Use o esquema **GrumpyLab**. O Swift Package Manager resolve as revisões de `Package.resolved` no workspace do projeto. Revise o plugin de compilação do SwiftTerm na revisão fixada antes de aprová-lo no Xcode. O RoyalVNCKit é incorporado como framework dinâmico.

Para simular o acesso ao Keychain, use a assinatura local padrão do Xcode. Para aparelhos físicos, siga o [guia de instalação](instalacao.md). Não salve sua equipe ou identificadores pessoais no arquivo de projeto. O script opcional `scripts/install.sh` recebe `DEVICE_UDID`, `DEVELOPMENT_TEAM` e `BUNDLE_ID` pelo ambiente e instala uma compilação Debug com devicectl. O instalador guiado usa Release e valida o perfil.

Para incluir novas fontes, atualize `project.yml` se necessário, execute `xcodegen generate` e revise o diff. O projeto já vem gerado. Use XcodeGen 2.49.1 para reproduzir a geração.

## Testes

Use Python 3.10 ou posterior para incluir o assistente de pareamento. Execute a partir da raiz do projeto.

```sh
python3 -m venv .venv
. .venv/bin/activate
python3 -m pip install -r scripts/pairing/requirements.txt
swift test
python3 -I -B -m unittest discover -s Tests/Collector
sh scripts/Setup-GrumpyLab.command --check
python3 -I -B scripts/release.py --source-only
```

Com a biblioteca RDP gerada, execute `RELEASE_CHECK=1 ./scripts/validate.sh`. O script repete os testes, compila sem assinatura e confere o alvo mínimo, as famílias de aparelhos, a arquitetura, as traduções e o framework VNC. Para validar pacotes, consulte [Distribuição](lancamento.md).

## Verificação manual

- Confira a demonstração em português e inglês, com uma e várias máquinas. Alterne abas e períodos durante uma leitura.
- No iPad, teste orientação e redimensionamento. No iPhone Duo, confira a continuidade entre telas e o Modo Mesa. Os recursos de dobra usam o SDK 27.1 ou posterior e Swift 6.4 ou posterior.
- Use apenas máquinas de teste autorizadas. Compare as métricas com as fontes locais. Verifique a retomada, a falha de um serviço, a indisponibilidade de sensores e os avisos de recuperação.
- Teste [terminal e tela remota](acesso-remoto.md) separadamente. Confira o teclado, a suspensão ao perder o foco e a desconexão em segundo plano.
