#!/usr/bin/env python3
"""Prints the CLOUDORA_OBF blob for TG_ID / TG_HASH (see rust/core/src/creds.rs).

Usage (CI):  CLOUDORA_OBF=$(python3 scripts/ci/obfuscate_creds.py)
Env: TG_ID, TG_HASH; optional CLOUDORA_SALT (32 hex chars, tests only).
"""
import hashlib
import os
import sys

PEPPER = b"cloudora/creds/v1"


def keystream(salt: bytes, n: int) -> bytes:
    out = b""
    i = 0
    while len(out) < n:
        out += hashlib.sha256(salt + PEPPER + i.to_bytes(4, "big")).digest()
        i += 1
    return out[:n]


def encode(salt: bytes, api_id: int, api_hash: str) -> str:
    payload = f"{api_id}:{api_hash}".encode()
    body = payload + hashlib.sha256(payload).digest()[:4]
    ks = keystream(salt, len(body))
    return (salt + bytes(b ^ k for b, k in zip(body, ks))).hex()


def main() -> int:
    api_id = os.environ.get("TG_ID", "").strip()
    api_hash = os.environ.get("TG_HASH", "").strip()
    if not api_id.isdigit() or not api_hash:
        print("TG_ID / TG_HASH missing or invalid", file=sys.stderr)
        return 1
    salt_hex = os.environ.get("CLOUDORA_SALT", "")
    salt = bytes.fromhex(salt_hex) if salt_hex else os.urandom(16)
    if len(salt) != 16:
        print("salt must be 16 bytes", file=sys.stderr)
        return 1
    print(encode(salt, int(api_id), api_hash))
    return 0


if __name__ == "__main__":
    sys.exit(main())
