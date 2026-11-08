#!/usr/bin/env python3
"""
Encode a Google Drive direct-download URL for Kioku / Rosome.

XOR-obfuscates the URL with the application key and prints the base64 result.
Paste that value into _encConfig in lib/config/app_config.dart.

Usage:
    python3 tool/encode_url.py "https://drive.google.com/uc?export=download&id=YOUR_FILE_ID"

This is obfuscation, NOT encryption. The key is embedded in the binary and can
be recovered by a determined reverse engineer. Its purpose is only to prevent
casual string scanning of the compiled application.
"""
import base64
import sys

# Application-specific key — 5 fragments assembled at runtime.
# Must match _keyParts in lib/config/app_config.dart exactly.
_KEY_PARTS = ['K10K', 'U_4N', '1M3_', 'ROS0', 'ME_K']


def _make_key(length: int) -> bytes:
    key_str = ''.join(_KEY_PARTS)
    key_bytes = key_str.encode('utf-8')
    return bytes(key_bytes[i % len(key_bytes)] for i in range(length))


def encode(url: str) -> str:
    url_bytes = url.encode('utf-8')
    key = _make_key(len(url_bytes))
    xored = bytes(a ^ b for a, b in zip(url_bytes, key))
    return base64.b64encode(xored).decode('ascii')


def decode(encoded: str) -> str:
    xored = base64.b64decode(encoded)
    key = _make_key(len(xored))
    return bytes(a ^ b for a, b in zip(xored, key)).decode('utf-8')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        print(f'Usage: python3 {sys.argv[0]} "<google_drive_url>"', file=sys.stderr)
        sys.exit(1)

    url = sys.argv[1]
    encoded = encode(url)

    # Verify round-trip before printing.
    decoded = decode(encoded)
    assert decoded == url, f'Round-trip failed:\n  got: {decoded!r}\n  want: {url!r}'

    print(encoded)
