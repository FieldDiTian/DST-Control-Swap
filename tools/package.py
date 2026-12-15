"""Build and verify the manual ZIP and a separate Steam Workshop payload."""
import hashlib
import json
from pathlib import Path
import re
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "permanent_player_swap"  # existing worlds use this local folder ID
DIST = ROOT / "dist"


def build():
    version = re.search(r'^version\s*=\s*"([0-9.]+)"', (MOD / "modinfo.lua").read_text(), re.M)[1]
    assert 0 < (ROOT / "release/workshop-preview.jpg").stat().st_size < 1024**2
    assert 0 < (ROOT / "release/workshop-description.txt").stat().st_size < 8000
    files = [MOD / name for name in ("LICENSE", "README.md", "modinfo.lua", "modmain.lua")]
    files += sorted((MOD / "scripts").rglob("*.lua"))
    assert all(not p.is_symlink() and p.resolve().is_relative_to(MOD) for p in files)
    payload = {p.relative_to(MOD).as_posix():p.read_bytes() for p in files}
    DIST.mkdir(exist_ok=True)
    target = DIST / f"DST-Control-Swap-{version}.zip"
    folder = DIST / "workshop"
    if folder.exists():
        extras = [p for p in folder.rglob("*") if p.is_symlink() or
                  (p.is_file() and p.relative_to(folder).as_posix() not in payload)]
        if extras:
            raise RuntimeError(f"Unexpected files in Workshop output: {extras}")
    with tempfile.TemporaryDirectory(dir=DIST) as tmp:
        archive = Path(tmp) / target.name
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as out:
            for name, data in payload.items():
                info = zipfile.ZipInfo(f"{MOD.name}/{name}")
                info.external_attr = 0o100644 << 16
                out.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED)
        with zipfile.ZipFile(archive) as check:
            assert check.testzip() is None and len(check.namelist()) == len(payload)
            for name, data in payload.items():
                dest = folder / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(data)
                assert dest.read_bytes() == check.read(f"{MOD.name}/{name}") == data
        archive.replace(target)
    hashes = {name:hashlib.sha256(data).hexdigest() for name,data in payload.items()}
    (DIST / "hashes.json").write_text(json.dumps(hashes, sort_keys=True, indent=2) + "\n")
    print(f"{target.name} verified against {len(payload)} Workshop files")


if __name__ == "__main__":
    build()
