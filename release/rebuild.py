"""Reproduce the v2.11.0 arm64 IPA with Python 3, curl, zstd and Info-ZIP zip 3.0."""
import hashlib
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import zipfile

REPO = "itzzzryze/chess-assistant"
BASE = "ChessAssistant_v2.10.1_Chess4.10.22_arm64.ipa"
OUTPUT = Path("ChessAssistant_v2.11.0_Chess4.10.22_arm64.ipa")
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
            f.write(struct.pack("<HH", 0x5233, 0x5D8F))  # DOS time and date
            if offset == central:
                f.seek(offset + 38)
                f.write(struct.pack("<I", 0o100700 << 16))
            f.seek(offset + fixed + len(LIB))
            if f.read(2) != b"UT":
                raise SystemExit("Expected Info-ZIP timestamp metadata")
            stamps = [1797326258] * (2 if offset == local else 1)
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
            download(f"https://raw.githubusercontent.com/{REPO}/release/premove-c482cf6/release/{delta.name}", delta)
        verify(delta, "77682f84e1664ad5930cb8823ef42ed52df7ce2376519de11804849025398064")
        ipa = work / OUTPUT
        if Path(BASE).is_file():
            shutil.copyfile(BASE, ipa)
        else:
            download(f"https://github.com/{REPO}/releases/download/v2.10.1/{BASE}", ipa)
        verify(ipa, "ed1415d6a57673297d80390448b7d04fa8298eb6dfa3f24b0d273de110e6ab62")
        before, after = work / "base", work / LIB
        after.parent.mkdir(parents=True)
        with zipfile.ZipFile(ipa) as z, z.open(LIB) as src, before.open("wb") as dest:
            shutil.copyfileobj(src, dest)
        subprocess.run(["zstd", "-d", "--long=31", f"--patch-from={before}", str(delta), "-o", str(after)], check=True)
        verify(after, "d8b7dd89a7431f6734f18c3a3b0689ec7efec7e463980d9e4ef6810dc615c7ed")
        after.chmod(0o700)
        subprocess.run(["zip", "-q", str(ipa), LIB], cwd=work, check=True)
        normalize(ipa)
        verify(ipa, "82b4b8a90101b67343a0972d9737652ae078fabe54f0d41309418573ffcd5271")
        ipa.rename(OUTPUT)
    print("Ready to sign:", OUTPUT)


if __name__ == "__main__":
    main()
