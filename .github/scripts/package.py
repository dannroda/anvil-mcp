"""Arma anvil-mcp-vX.Y.Z.zip: lo que está en git de este repo (que es addons/anvil_mcp/) dentro de
addons/anvil_mcp/, sin lo que es solo del repo (.github, docs, .gitignore). Los links relativos de los
READMEs a docs/ pasan a URLs de GitHub fijadas al tag, porque docs/ no viaja en el zip.

Uso: python3 .github/scripts/package.py <versión> <zip de salida>
"""

import io
import re
import subprocess
import sys
import tarfile
import zipfile

REPO = "dannroda/anvil-mcp"
PREFIX = "addons/anvil_mcp/"
SKIP = (".github/", "docs/", ".gitignore", ".gitattributes")
LINK = re.compile(r"\]\((docs/[^)]+)\)")


def main() -> None:
    version, out = sys.argv[1], sys.argv[2]
    archive = subprocess.run(["git", "archive", "--format=tar", "HEAD"], check=True, capture_output=True).stdout
    files = {}
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        for member in tar.getmembers():
            if member.isfile() and not member.name.startswith(SKIP):
                files[member.name] = tar.extractfile(member).read()
    for name in ("README.md", "README.es.md"):
        text = files[name].decode("utf-8")
        files[name] = LINK.sub(lambda m: f"](https://github.com/{REPO}/blob/v{version}/{m.group(1)})", text).encode("utf-8")
    cfg = files["plugin.cfg"].decode("utf-8")
    if f'version="{version}"' not in cfg or f'version="{version}"' not in files["common/version.cfg"].decode("utf-8"):
        sys.exit(f"plugin.cfg y common/version.cfg tienen que decir {version}")
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zipped:
        for name in sorted(files):
            zipped.writestr(PREFIX + name, files[name])
    print(f"{out}: {len(files)} archivos, en {PREFIX}")


if __name__ == "__main__":
    main()
