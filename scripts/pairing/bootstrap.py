"""The original collector and its launchers stay dependency-free."""
import os
from pathlib import Path
import subprocess
import sys
import venv


def main():
    if sys.version_info < (3, 10):
        sys.exit("Python 3.10+ required / Requer Python 3.10+.")
    os.umask(0o077)
    here = Path(__file__).resolve().parent
    root = Path.home() / ".grumpylab" / "pair-v1"
    env = root / "env"
    binary = env / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    for path in (root.parent, root, env):
        if path.is_symlink():
            sys.exit("Unsafe directory / Diretório inválido")
    for name in ("monitor.py", "wizard.py", "../collector.py"):
        compile((here / name).read_bytes(), name, "exec")
    if sys.argv[1:] == ["--check"]:
        print("Python OK · No changes / Sem alterações")
        return 0
    requirements = (here / "requirements.txt").read_bytes()
    stamp = env / "requirements.installed"
    if not binary.exists() or not stamp.exists() or stamp.read_bytes() != requirements:
        print("GrumpyLab · Python, AsyncSSH, psutil, QR Code")
        print("Instalar dependências em ambiente isolado deste usuário?")
        if input("Install in an isolated environment for this user? [s/y/N] ").strip().lower() not in ("s", "y"):
            return 0
        root.mkdir(mode=0o700, parents=True, exist_ok=True)
        venv.create(env, with_pip=True)
        subprocess.run([str(binary), "-I", "-m", "pip", "install", "--only-binary=:all:",
                        "-r", str(here / "requirements.txt")], check=True)
        stamp.write_bytes(requirements)
    return subprocess.call([str(binary), "-I", "-B", str(here / "wizard.py"), *sys.argv[1:]])


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (EOFError, KeyboardInterrupt, OSError, subprocess.SubprocessError):
        sys.exit("Setup interrupted / Instalação interrompida")
