"""Builds the download: dist/Retinue-<version>.zip, release.json and SHA256SUMS.txt.

release.json is the format the BigWigs packager uses. Addon managers such as Satchel read it
to see which versions of the game a zip is for.
"""
import hashlib
import json
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).parent
ADDON = ROOT / "Retinue"
TOC = (ADDON / "Retinue.toc").read_text(encoding="utf-8")
VERSION = re.search(r"^## Version: (\S+)", TOC, re.M).group(1)
INTERFACES = [int(n) for n in re.search(r"^## Interface: (.+)", TOC, re.M).group(1).split(",")]


def flavor(interface):
    if interface >= 100000:
        return "mainline"
    return {160: "forever", 115: "classic", 205: "bcc", 380: "wrath", 505: "mists"}[interface // 100]


def main():
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    for old in dist.iterdir():
        old.unlink()
    target = dist / f"Retinue-{VERSION}.zip"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
        for path in sorted(ADDON.iterdir()):
            z.write(path, f"Retinue/{path.name}")
        z.write(ROOT / "LICENSE", "Retinue/LICENSE.txt")
    metadata = [{"flavor": flavor(i), "interface": i} for i in INTERFACES]
    metadata += [{"flavor": "titan", "interface": i} for i in INTERFACES if i // 1000 == 38]   # Satchel's name for it
    release = {"releases": [{"name": "Retinue", "version": VERSION, "filename": target.name, "nolib": False, "metadata": metadata}]}
    (dist / "release.json").write_text(json.dumps(release, indent=2) + "\n")
    (dist / "SHA256SUMS.txt").write_text(f"{hashlib.sha256(target.read_bytes()).hexdigest()}  {target.name}\n")
    print(target)


if __name__ == "__main__":
    main()
