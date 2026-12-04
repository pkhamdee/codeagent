#!/usr/bin/env python3
"""tally: add up the durations on standard input, one per line, and print the total."""
import sys


def main(lines, out):
    total = 0
    for line in lines:
        total += int(line.strip().removesuffix("m"))
    print(f"{total}m", file=out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.stdin, sys.stdout))
