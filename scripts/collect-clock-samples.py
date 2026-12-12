"""Fetch the fixed Lichess study slices. Pass a temporary directory with ~4 GB free."""
from hashlib import sha256
from pathlib import Path
import subprocess
import sys

source = "https://database.lichess.org"
broadcasts = {
    "2024-12": "b2ae52c6cacfc078045760e2f4fd5e8e5ae3d24accf6d02fb8692d3fb5b02e9e",
    "2025-08": "f925d1f3b494517c8eae223976a886bed77a7b8627b17ec287e50cdda766dae8",
    "2025-12": "fadbe80ee65e9f8499578e934d7600ece69d09b1cf8abc75fdd3bd840f61e63f",
}


def fetch(target, url, digest, start=None, offset=0):
    if target.exists():
        raise FileExistsError(target)
    options = ["--max-filesize", str(64 << 20)]
    if start is not None:
        size = 12 << 20
        options = ["--max-filesize", str(size), "--range", f"{start}-{start + size - 1}"]
    data = subprocess.check_output(["curl", "-fsSL", "--retry", "2", *options, url])
    if sha256(data).hexdigest() != digest:
        raise ValueError(f"{target.name} source hash changed")
    with target.open("xb") as pgn:
        result = subprocess.run(["zstd", "-dc"], input=data[offset:], stdout=pgn, stderr=subprocess.PIPE)
    # A range stops inside the last frame. Only accept that particular error
    # after checking the complete slice digest.
    if result.returncode and (start is None or b"premature" not in result.stderr):
        target.unlink()
        raise RuntimeError(result.stderr.decode())
    print(target.name, flush=True)


if __name__ == "__main__":
    root = Path(sys.argv[1])
    root.mkdir(exist_ok=True, parents=True)
    manifest = Path(__file__).resolve().parents[1] / "docs/timing/slices.txt"
    for line in manifest.read_text().splitlines():
        month, start, offset, digest = line.split()
        fetch(root / f"online-{month}.pgn", f"{source}/standard/lichess_db_standard_rated_{month}.pgn.zst",
              digest, int(start), int(offset))
    for month, digest in broadcasts.items():
        fetch(root / f"gm-{month}.pgn", f"{source}/broadcast/lichess_db_broadcast_{month}.pgn.zst", digest)
