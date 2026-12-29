# Componentes de terceiros

A [licença do GrumpyLab](LICENSE) se aplica ao material próprio. Cada componente abaixo mantém seus termos. Os avisos que acompanham o app estão em [DesktopLicenses.txt](App/DesktopLicenses.txt).

| Componente | Finalidade | Referência |
| --- | --- | --- |
| SwiftNIO e SwiftNIO SSH | Conexões e canais SSH | [Versões fixadas no Xcode](GrumpyLab.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved) |
| SwiftTerm | Emulação do terminal | [Projeto](https://github.com/migueldeicaza/SwiftTerm) |
| RoyalVNCKit, CryptoSwift e Cstb | Cliente de tela remota | [RoyalVNC](https://github.com/royalapplications/royalvnc) |
| FreeRDP e OpenSSL | Biblioteca nativa RDP | [Versões e hashes de compilação](scripts/build-desktop.sh) |
| AsyncSSH, psutil e qrcode | Assistente instalado no computador | [Dependências instaladas separadamente](scripts/pairing/requirements.txt) |
| Tux | Ícone do Linux feito por Larry Ewing (lewing@isc.tamu.edu) com The GIMP | [Imagem e permissão de uso](https://commons.wikimedia.org/wiki/File:Tux.png) |

O gerenciador de pacotes do Xcode resolve as dependências Swift. O assistente de pareamento instala os pacotes Python em um ambiente isolado após confirmação. Os códigos-fonte desses pacotes não fazem parte do repositório. Consulte também os arquivos de licença distribuídos pelos fornecedores das versões que você utilizar.
