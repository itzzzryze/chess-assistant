"""Extract the two font arrays from MenuMotion-Source.zip for a local IPA."""
import hashlib
from pathlib import Path
import re
import sys
import zipfile

FONTS = {
    "tahoma": "b91435bd18a3104a2d4f2ca30159592ac577759d9170cee398b6526ab9a47883",
    "tahomabd": "1acbc38a9d5bf05ae519f6405f0d3634938b992250b605d15976f15f774d5eb3",
}


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 scripts/menu-fonts.py MenuMotion-Source.zip")
    output = Path(__file__).resolve().parents[1] / "Menu" / "local-fonts"
    data = {}
    with zipfile.ZipFile(sys.argv[1]) as archive:
        for name, digest in FONTS.items():
            entry = archive.getinfo(f"MenuMotion/ext/fonts/{name}.h")
            if entry.file_size > 5_000_000:
                raise SystemExit(f"Unexpected size for {entry.filename}")
            raw = archive.read(entry)
            font = bytes(int(b, 16) for b in re.findall(rb"0x([0-9A-Fa-f]{2})", raw))
            if hashlib.sha256(font).hexdigest() != digest:
                raise SystemExit(f"Unexpected font in {entry.filename}")
            data[output / (name + ".ttf")] = font
    output.mkdir(exist_ok=True)
    for path, font in data.items():
        if path.exists() and path.read_bytes() != font:
            raise SystemExit(f"Refusing to overwrite a different font at {path}")
        if not path.exists():
            path.write_bytes(font)
    print("Ready for a clean build with MENU_FONT_DIR=Menu/local-fonts")


if __name__ == "__main__":
    main()
