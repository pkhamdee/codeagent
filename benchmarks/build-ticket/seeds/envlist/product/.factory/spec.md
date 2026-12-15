# envlist

## Problem
People debugging a deployment want to see the variables a program gets, without putting secrets on the screen.

## Solution
A command that prints variables, one `NAME=value` per line, sorted by name, with secret values masked.

## Implementation decisions
- Python 3 standard library only. `envlist.py` is the entry point.
- Global constraint: a module has at most 30 lines. `check.sh` enforces it.

## Testing decisions
- The seam is the command: run `python3 envlist.py` with a chosen environment and arguments, check output and exit status. The environment a test passes may gain variables the platform adds, so a test checks the names it set.

## Out of scope
Values with newlines, quoting in the file, `export` prefixes.
