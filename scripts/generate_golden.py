"""Generate signed hex vectors for valid 3x3 HWC cross-correlation."""

import argparse
from itertools import cycle
from pathlib import Path
import random


PATTERNS = ("random", "zero", "one", "extreme", "alternating")


def write_hex(path, values, bits):
    mask = (1 << bits) - 1
    with path.open("w", encoding="ascii", newline="\n") as stream:
        for value in values:
            stream.write(f"{value & mask:0{bits // 4}x}\n")


def generate(input_height, input_width, cin, cout, kernel_size, stride, padding,
             seed, output_dir, pattern="random"):
    if not (3 <= input_height <= 32 and 3 <= input_width <= 32):
        raise ValueError("Input height and width must be in 3..32")
    if not (1 <= cin <= 16 and 1 <= cout <= 32):
        raise ValueError("CIN must be in 1..16 and COUT in 1..32")
    if (kernel_size, stride, padding) != (3, 1, 0):
        raise ValueError("Only kernel size 3, stride 1 and padding 0 are supported")
    if pattern not in PATTERNS:
        raise ValueError(f"Unknown pattern {pattern}")

    rng = random.Random(seed)
    alternating = cycle((-128, 127))

    def sample():
        if pattern == "one":
            return 1
        if pattern == "alternating":
            return next(alternating)
        if pattern == "extreme":
            return rng.choice((-128, 127))
        return rng.randint(-128, 127)

    pixels = [[[0 if pattern == "zero" else sample() for _ in range(cin)]
               for _ in range(input_width)] for _ in range(input_height)]
    weights = [[[[sample() for _ in range(cout)] for _ in range(cin)]
                for _ in range(3)] for _ in range(3)]

    # Compute directly in HWC order, independent of the RTL tile traversal.
    results = []
    for top in range(input_height - 2):
        for left in range(input_width - 2):
            sums = [0] * cout
            for kh, row in enumerate(weights):
                for kw, tap in enumerate(row):
                    for pixel, channels in zip(pixels[top + kh][left + kw], tap):
                        for oc, weight in enumerate(channels):
                            sums[oc] += pixel * weight
            results.extend(sums)

    directory = Path(output_dir)
    directory.mkdir(parents=True, exist_ok=True)
    write_hex(directory / "input.hex", (x for row in pixels for p in row for x in p), 8)
    write_hex(directory / "weight.hex",
              (w for row in weights for tap in row for channels in tap for w in channels), 8)
    write_hex(directory / "expected_output.hex", results, 32)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name, default in (("input_height", 8), ("input_width", 8), ("cin", 4),
                          ("cout", 8), ("kernel_size", 3), ("stride", 1),
                          ("padding", 0), ("seed", 12345)):
        parser.add_argument("--" + name.replace("_", "-"), "--" + name.upper(),
                            dest=name, type=int, default=default)
    parser.add_argument("--output-dir", "--OUTPUT_DIR", default="build")
    parser.add_argument("--pattern", choices=PATTERNS, default="random")
    try:
        generate(**vars(parser.parse_args()))
    except ValueError as error:
        parser.error(str(error))
