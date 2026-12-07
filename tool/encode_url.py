#!/usr/bin/env python3
"""
Repack the theme-manifest reference used by lib/config/app_config.dart.

Usage:
    python3 tool/encode_url.py "<direct_download_url>"

Paste the printed base64 blob into Constants._manifestBlob.
"""
import base64
import sys

# Must match Constants._palette in lib/config/app_config.dart.
_PALETTE = [
    98, 67, 139, 79, 24, 201, 235, 102, 64, 247,
    48, 19, 199, 145, 116, 64, 244, 71, 20, 223,
]


def _stream(length: int) -> bytes:
    n = len(_PALETTE)
    return bytes(
        (_PALETTE[i % n] ^ (((i % n) * 73 + 41) & 0xFF)) & 0xFF
        for i in range(length)
    )


def encode(url: str) -> str:
    data = url.encode('utf-8')
    k = _stream(len(data))
    return base64.b64encode(bytes(a ^ b for a, b in zip(data, k))).decode('ascii')


def decode(encoded: str) -> str:
    blob = base64.b64decode(encoded)
    k = _stream(len(blob))
    return bytes(a ^ b for a, b in zip(blob, k)).decode('utf-8')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        print(f'Usage: python3 {sys.argv[0]} "<url>"', file=sys.stderr)
        sys.exit(1)

    url = sys.argv[1]
    encoded = encode(url)
    assert decode(encoded) == url, 'round-trip mismatch'
    print(encoded)
