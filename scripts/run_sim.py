"""Generate a runtime layer sequence and simulate it in one conv_top instance."""

import argparse
from pathlib import Path
import subprocess

from generate_golden import generate


ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build" / "runtime"

# H, W, CIN, COUT, pattern. Include 7, 8 and 9 positions and channels,
# both skinny image orientations, and a small layer after the maximum.
LAYERS = (
    (8, 8, 4, 8, "random"),
    (3, 3, 1, 1, "random"),
    (5, 7, 3, 5, "random"),
    (3, 9, 7, 7, "one"),
    (3, 10, 1, 8, "random"),
    (5, 5, 3, 9, "random"),
    (4, 6, 4, 16, "random"),
    (5, 8, 7, 17, "zero"),
    (3, 32, 16, 31, "extreme"),
    (32, 3, 1, 32, "random"),
    (6, 6, 16, 9, "alternating"),
    (7, 4, 7, 17, "random"),
    (32, 32, 16, 32, "random"),
    (4, 4, 1, 1, "random"),
)


def vectors(directory):
    directory.mkdir(parents=True, exist_ok=True)
    comparisons = 0
    with (directory / "layers.txt").open("w", encoding="ascii", newline="\n") as manifest:
        for i, (h, w, cin, cout, pattern) in enumerate(LAYERS):
            generate(h, w, cin, cout, 3, 1, 0, 12345 + i, directory / f"layer_{i}", pattern)
            print(h, w, cin, cout, file=manifest)
            comparisons += (h - 2) * (w - 2) * cout
    return f"PASS runs={len(LAYERS)} comparisons={comparisons}"


def simulate(bench, expected=None, *, build=BUILD, suffix=".v", plusargs=()):
    rtl = sorted(path.relative_to(ROOT).as_posix() for path in (ROOT / "rtl").glob("*.v"))
    binary = f"{bench}.vvp"
    subprocess.run(["iverilog", "-g2012", "-u", "-Wall", "-s", bench, "-o",
                    (build / binary).relative_to(ROOT).as_posix(), "tb/sram_512x32.v",
                    *rtl, f"tb/{bench}{suffix}"],
                   cwd=str(ROOT), check=True)
    log = build / f"{bench}.log"
    with log.open("w", encoding="utf-8") as stream:
        run = subprocess.run(["vvp", binary, *plusargs], cwd=str(build), stdout=stream,
                             stderr=subprocess.STDOUT, timeout=300)
    report = log.read_text(encoding="utf-8")
    print(report, end="", flush=True)
    passes = [line for line in report.splitlines() if line.startswith("PASS")]
    if (run.returncode or any(word in report for word in ("FAIL", "ERROR", "FATAL"))
            or not passes or (expected and passes != [expected])):
        raise RuntimeError(f"{bench} failed. See {log}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vectors", type=Path, metavar="DIR",
                        help="only generate vectors and print the expected testbench summary")
    args = parser.parse_args()
    if args.vectors is not None:
        print(vectors(args.vectors))
    else:
        summary = vectors(BUILD)
        simulate("tb_setup")
        simulate("tb_conv_top", summary)
