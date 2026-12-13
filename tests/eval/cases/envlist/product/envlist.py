#!/usr/bin/env python3
"""envlist: print the environment's variables, one NAME=value per line, sorted by name."""
import os
import sys


def main(env, out):
    for name in sorted(env):
        print(f"{name}={env[name]}", file=out)
    return 0


if __name__ == "__main__":
    sys.exit(main(dict(os.environ), sys.stdout))
