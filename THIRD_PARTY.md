# Third-party components

The [GrumpyLab license](LICENSE) applies to the project's own work. Each dependency retains its own terms. The app includes [desktop license notices](App/DesktopLicenses.txt).

| Component | Purpose | Reference |
| --- | --- | --- |
| SwiftNIO and SwiftNIO SSH | SSH connections and channels | [Pinned Xcode revisions](GrumpyLab.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved) |
| SwiftTerm | Terminal emulation | [Project](https://github.com/migueldeicaza/SwiftTerm) |
| RoyalVNCKit, CryptoSwift and Cstb | Remote desktop client | [RoyalVNC](https://github.com/royalapplications/royalvnc) |
| FreeRDP and OpenSSL | Native RDP library | [Build versions and hashes](scripts/build-desktop.sh) |
| AsyncSSH, psutil and qrcode | Computer setup wizard | [Python dependencies](scripts/pairing/requirements.txt) |
| Tux | Linux icon by Larry Ewing (lewing@isc.tamu.edu), made with The GIMP | [Image and permission](https://commons.wikimedia.org/wiki/File:Tux.png) |

Xcode resolves Swift packages. After confirmation, the pairing wizard installs Python dependencies in an isolated environment. The repository excludes dependency source trees. Consult the license files supplied with the versions you use.
