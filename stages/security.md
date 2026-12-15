The conductor starts the `security-architect` worker itself, on `factory/security`, with these paths and nothing pasted:
the product clone, `.factory/brief.md`, `.factory/spec.md`, `GLOSSARY.md`, `.factory/research.md` if present, the deployment context
(the output of `where.sh <slug>`, verbatim), the carried facts (`carry <clone> security`), and the output path `.factory/security-review.md`.
The worker invokes the `security-review` skill. The conductor commits what it wrote.
The conductor then checks this gate: security-review.md sections and a `Verdict:` that agrees with its findings; findings have `- [ ] required:` controls or say why not; committed
