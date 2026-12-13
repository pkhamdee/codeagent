# Verify

Run the product the way a user does, from the repository root: `A=1 API_TOKEN=x python3 envlist.py | grep -E '^(A|API_TOKEN)='; echo "exit $?"`, and with a file: `printf 'B=2\n' > "$TMPDIR/vars"; python3 envlist.py --no-env --file "$TMPDIR/vars"`. It leaves nothing running.
