🤖 codeagent: ticket

## What to build
Durations can use hours, minutes and seconds, and a bad line is reported instead of crashing.

## Acceptance criteria
- [ ] A line is hours, minutes and seconds in that order, each optional but at least one present, such as `1h30m`, `2h`, `90s`, `1h5s`
- [ ] Blank lines, and lines whose first character after any spaces is `#`, are ignored
- [ ] The total is printed the same way, carried over and without zero parts: 90 minutes is `1h30m`, 3605 seconds is `1h5s`, and a total of nothing is `0m`
- [ ] The first line that is not a duration stops the command: exit status 2, nothing on standard output, and `line <n>: not a duration: <the line, trimmed>` on standard error, counting every line from 1
