"""Check the serial interface, including reset, backpressure and invalid commands."""

import argparse

from generate_golden import generate
from run_sim import ROOT, simulate


BUILD = ROOT / "build" / "serial"
LAYERS = (
    ("min", 3, 3, 1, 1),
    ("A", 5, 5, 4, 8),
    ("C", 5, 5, 3, 9),
    ("full16", 4, 6, 16, 8),
    ("max", 32, 32, 16, 32),
)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--max", action="store_true", help="include the maximum-size layer")
    args = parser.parse_args()
    outputs = 0
    frames = 3  # Invalid configuration and two out-of-range weight writes.
    for name, h, w, cin, cout in LAYERS:
        if name == "max" and not args.max:
            continue
        generate(h, w, cin, cout, 3, 1, 0, 12345, BUILD / "vectors" / name)
        outputs += (h - 2) * (w - 2) * cout
        frames += h * w * cin + 9 * cin * cout + 1

    simulate("tb_serial_reset", build=BUILD, suffix=".sv")
    simulate("tb_conv_serial", f"PASS tb_conv_serial outputs={outputs} frames={frames}",
             build=BUILD, suffix=".sv", plusargs=("+MAX",) if args.max else ())
