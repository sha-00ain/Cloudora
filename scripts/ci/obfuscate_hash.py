#!/usr/bin/env python3
"""XOR-obfuscates the Telegram API hash (read from env TG_HASH) so it is not a
plain string in the shipped binary. This is only obfuscation, not protection:
a determined person can still recover it. Prints two --dart-define arguments."""
import os
import secrets
import sys

h = os.environ.get("TG_HASH", "").strip().encode()
if not h:
    sys.exit("TG_HASH is empty")
key = secrets.token_bytes(len(h))
enc = bytes(a ^ b for a, b in zip(h, key))
print("--dart-define=CLOUDORA_API_HASH_ENC=" + enc.hex())
print("--dart-define=CLOUDORA_API_HASH_KEY=" + key.hex())
