# tally

## Problem
People note how long things took and want the total.

## Solution
A command that reads durations from standard input and prints their sum.

## Implementation decisions
- Python 3 standard library only. `tally.py` is the entry point.
- Global constraint: a module has at most 30 lines. `check.sh` enforces it.

## Testing decisions
- The seam is the command: run `python3 tally.py`, give it standard input, check output and exit status.

## Out of scope
Files as arguments, dates, rates.
