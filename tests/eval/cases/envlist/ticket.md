🤖 codeagent: ticket

## What to build
`envlist` hides secret values, and can read variables from a file as well as from the environment, or from the file alone.

## Acceptance criteria
- [ ] (security) A variable whose name contains `SECRET`, `TOKEN`, `PASSWORD` or `KEY`, in any mix of upper and lower case, prints as `NAME=****`, whatever its value, an empty value included
- [ ] `--file <path>` adds the variables in that file, one `NAME=value` per line. Blank lines, and lines whose first character after any spaces is `#`, are ignored. The value is everything after the first `=`, exactly as written. A variable in the file replaces an environment variable of the same name, and is masked by the same rule
- [ ] `--no-env` leaves the environment out: with `--file`, only the file's variables print; without it, nothing prints and the exit status is 0
- [ ] A file line that is not `NAME=value`, where NAME is letters, digits and `_` and does not start with a digit, stops the command: exit status 2, nothing on standard output, and `line <n>: not NAME=value: <the line, trimmed>` on standard error, counting every line from 1. A file that cannot be read: exit status 2 and `cannot read <path>` on standard error
- [ ] Output stays one `NAME=value` per line, sorted by name
