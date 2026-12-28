import argparse
import hashlib
import struct
from pathlib import Path


ENQUEUE_LOCK_SHA256 = 'c2ac0920cf8ba5cf9a3168335ab0557d04cf83afc5090b40afaff207c3140339'
EXPECTED_CURED_SHA256 = '1bedac4cbd41a73d6deeb74d77fb02c79677faaeb20da02438fc97e458d32f75'
TRAMPOLINE_OFFSET = 0x3F0A0

# Four RV32 RX path fixes appended immediately after tdma_enqueue_lock (0x3F000..0x3F09F):
# 1. 0x3F0A0 (hook @ 0x04ED0): free leaked buf_id in a4 (< 3000) via 0x378a on len==0 RX drop.
# 2. 0x3F0C0 (hook @ 0x07106): free leaked buf_id at 32(sp) (< 3000) via 0x378a on BA node alloc failure.
# 3. 0x3F0E0 (hook @ 0x07600): fix RXD refill DMA base mask OR from 0x40000000 to 0x80000000 (npu-pkt@94000000).
# 4. 0x3F0F0 (hook @ 0x07796): free leaked newly-allocated buf_id in s6 (< 3000) via 0x378a on enqueue retry
#    exhaustion, and reconstruct PC-relative a7 = 0x3e903796 from original auipc a7, 0xba8fc @ 0x84007796.
TRAMPOLINE = bytes.fromhex(
    'b7120000938282bb6376570013050700'
    'ef40aced1385090083470a006f509ce1'
    '03550102b7120000938282bb63745500'
    'ef40aceb83c704006f802c8313000000'
    '1386f6ffb70600806f80ccd113000000'
    'b7120000938282bb63765b0013050b00'
    'ef40ace8b738903e938868796f80ece8'
)

HOOKS = (
    (0x04ED0, bytes.fromhex('83470a00'), TRAMPOLINE_OFFSET + 0x00),
    (0x07106, bytes.fromhex('83c70400'), TRAMPOLINE_OFFSET + 0x20),
    (0x07600, bytes.fromhex('1386f6ff'), TRAMPOLINE_OFFSET + 0x40),
    (0x07796, bytes.fromhex('97c88fba'), TRAMPOLINE_OFFSET + 0x50),
)


def jump(source, target, destination_register):
    offset = target - source
    if offset & 1 or not -(1 << 20) <= offset < (1 << 20):
        raise ValueError('RV32 jump out of range')
    encoded = ((offset >> 20 & 1) << 31 | (offset >> 1 & 0x3FF) << 21 |
               (offset >> 11 & 1) << 20 | (offset >> 12 & 0xFF) << 12 |
               destination_register << 7 | 0x6F)
    return struct.pack('<I', encoded)


def apply_rx_cure(image):
    if hashlib.sha256(image).hexdigest() != ENQUEUE_LOCK_SHA256:
        raise ValueError('expected the pinned length-guard, pipeline-order, and tdma-enqueue-lock firmware')
    if len(image) != TRAMPOLINE_OFFSET:
        raise ValueError(f'unexpected firmware length {len(image):#x} (expected {TRAMPOLINE_OFFSET:#x})')

    patched = bytearray(image)
    patched.extend(TRAMPOLINE)

    for offset, original, target in HOOKS:
        if image[offset:offset + len(original)] != original:
            raise ValueError(f'unexpected RV32 instruction at {offset:#x}')
        patched[offset:offset + len(original)] = jump(offset, target, 0)

    if len(patched) > 0x40000:
        raise ValueError('firmware exceeds the reserved instruction region')

    result = bytes(patched)
    digest = hashlib.sha256(result).hexdigest()
    if digest != EXPECTED_CURED_SHA256:
        raise ValueError(f'unexpected cured firmware SHA256: {digest}')
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('firmware', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    patched = apply_rx_cure(args.firmware.read_bytes())
    args.output.write_bytes(patched)
    print(hashlib.sha256(patched).hexdigest(), args.output)


if __name__ == '__main__':
    main()
