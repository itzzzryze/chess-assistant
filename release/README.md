# Chess Assistant v2.17.0 for iPhone

This folder reproduces the tested arm64 IPA for [source commit 28a7a04](https://github.com/itzzzryze/chess-assistant/commit/28a7a0401b2117b29861b9616a44c742290271ac). It contains a compressed patch for the assistant library. The other 4,531 archive entries come from the v2.5.5 base IPA.

Run on Linux with Python 3, curl, Zstandard and Info-ZIP zip 3.0. In a checkout of this branch run the following command in an empty working directory, using the path to the script.

```sh
python3 /path/to/checkout/release/rebuild.py
```

The script also works by itself. It downloads missing inputs from this repository and verifies the hashes of both inputs, the library and the resulting IPA. If you have the original `ChessAssistant_v2.5.5_Chess4.10.22_arm64.ipa`, put it in your working directory to reuse it. The script refuses to replace an existing output.

Compare the finished IPA to [SHA256SUMS.txt](SHA256SUMS.txt) before signing it for your device. Signing changes the hash. Use the assistant only where engine help is permitted.
