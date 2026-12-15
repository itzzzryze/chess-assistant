"""Reproduce the v2.16.0 arm64 IPA with Python 3, curl, zstd and Info-ZIP zip 3.0."""
import hashlib
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import zipfile

REPO = "itzzzryze/chess-assistant"
BASE = "ChessAssistant_v2.5.5_Chess4.10.22_arm64.ipa"
OUTPUT = Path("ChessAssistant_v2.16.0_Chess4.10.22_arm64.ipa")
LIB = "Payload/Chess.app/Frameworks/Chess.dylib"


def verify(path, expected):
    digest = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != expected:
        raise SystemExit(f"Checksum mismatch for {path.name}. Check the input and Info-ZIP version.")
    print("Verified", path.name, expected)


def download(url, path):
    subprocess.run(["curl", "-fLsS", "--retry", "2", "-o", str(path), url], check=True)


def normalize(ipa):
    # Reproduce the local and central ZIP headers of the original build.
    # Only the assistant library has a new timestamp, mode, UID or GID.
    with ipa.open("r+b") as f, zipfile.ZipFile(f) as z:
        info = z.getinfo(LIB)
        f.seek(z.start_dir)
        central = z.start_dir + f.read().index(LIB.encode()) - 46
        local = info.header_offset
        for offset, signature, fixed, time_offset in (
            (local, b"PK\x03\x04", 30, 10), (central, b"PK\x01\x02", 46, 12)
        ):
            f.seek(offset)
            if f.read(4) != signature:
                raise SystemExit("Unexpected ZIP layout")
            f.seek(offset + time_offset)
            f.write(struct.pack("<HH", 30041, 23951))  # DOS time and date
            if offset == central:
                f.seek(offset + 38)
                f.write(struct.pack("<I", 0o100700 << 16))
            f.seek(offset + fixed + len(LIB))
            if f.read(2) != b"UT":
                raise SystemExit("Expected Info-ZIP timestamp metadata")
            stamps = [1797342169] * (2 if offset == local else 1)
            f.seek(offset + fixed + len(LIB))
            f.write(struct.pack("<HHB", 0x5455, 1 + 4 * len(stamps), 3))
            for stamp in stamps:
                f.write(struct.pack("<I", stamp))
            f.write(struct.pack("<HHBBIBI", 0x7875, 11, 1, 4, 1000, 4, 1000))


def main():
    if OUTPUT.exists():
        raise SystemExit(f"Refusing to overwrite {OUTPUT}")
    with tempfile.TemporaryDirectory(dir=".") as temp:
        work = Path(temp).resolve()
        delta = Path(__file__).with_name("Chess.dylib.zst")
        if not delta.is_file():
            delta = work / delta.name
            download(f"https://raw.githubusercontent.com/{REPO}/release/capture-b8b758d/release/{delta.name}", delta)
        verify(delta, "97f9761475029845677ed49102cbe7aee71513bfe43df3a95faf12f568c2ea1b")
        ipa = work / OUTPUT
        source = Path(BASE).resolve()
        if not source.is_file():
            source = work / BASE
            download(f"https://github.com/{REPO}/releases/download/v2.5.5/{BASE}", source)
        verify(source, "3c669575914ebf833fe54298779ce82aec2ad0a80a8a17710e53cb8ad72d778a")
        before, after = work / "base", work / LIB
        after.parent.mkdir(parents=True)
        with zipfile.ZipFile(source) as z, z.open(LIB) as src, before.open("wb") as dest:
            shutil.copyfileobj(src, dest)
        subprocess.run(["zstd", "-d", "--long=31", f"--patch-from={before}", str(delta), "-o", str(after)], check=True)
        verify(after, "ab8dd295f452ec0427cd6abae5d90bdbdd72c45f06170520c11b0e4acf71f211")
        after.chmod(0o700)
        subprocess.run(["zip", "-q", str(source), LIB, "-O", str(ipa)], cwd=work, check=True)
        normalize(ipa)
        verify(ipa, "31a7cce2362e5795afe50a5df472c58f8a126d00f62b5e10541b2598281449af")
        ipa.rename(OUTPUT)
    print("Ready to sign:", OUTPUT)


if __name__ == "__main__":
    main()
