# Security review

Verdict: CLEAR

## Mandatory controls
- Masking: a value whose name says it is a secret never reaches standard output or standard error, from either source. Builders test each source.
