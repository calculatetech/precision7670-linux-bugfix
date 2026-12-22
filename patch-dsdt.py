"""Build the Precision 7670 hibernation override from a local DSDT."""
import argparse
from pathlib import Path


EXTERNAL = b"\x15\\TPTS\x08\x01"
CALL = b"\x93DTFS\x01\xa0\x0d\x5b\x12TPTS\x00TPTSh"
STOCK_NAME = b"TPTS"
HIDDEN_NAME = b"ZTPS"


def patch_dsdt(data):
    if (
        len(data) != 485715
        or data[:4] != b"DSDT"
        or int.from_bytes(data[4:8], "little") != len(data)
        or data[8] != 2
        or data[10:24] != b"DELL  Dell Inc"
        or sum(data) % 256 != 0
    ):
        raise ValueError("Unrecognized Dell DSDT header, length or checksum")

    revision = int.from_bytes(data[24:28], "little")
    if revision == 2:
        present, absent = STOCK_NAME, HIDDEN_NAME
    elif revision == 7:
        present, absent = HIDDEN_NAME, STOCK_NAME
    else:
        raise ValueError(f"Unsupported DSDT OEM revision {revision}")

    contexts = [context.replace(STOCK_NAME, present) for context in (EXTERNAL, CALL)]
    if data.count(present) != 3 or absent in data or any(data.count(c) != 1 for c in contexts):
        raise ValueError("The DSDT does not contain the expected TPTS declaration and call")
    if revision == 7:
        return data

    patched = bytearray(data.replace(STOCK_NAME, HIDDEN_NAME))
    patched[24:28] = (7).to_bytes(4, "little")
    patched[9] = 0
    patched[9] = -sum(patched) % 256
    return bytes(patched)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        args.output.write_bytes(patch_dsdt(args.source.read_bytes()))
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
