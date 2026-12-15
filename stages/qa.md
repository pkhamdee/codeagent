A conductor step: no worker is started. Follow `skills/factory/SKILL.md`, section 10, steps 2 to 4:
`release.sh <clone> candidate <X.Y.Z>` cuts `vX.Y.Z-rc.N`, then `promote.sh <clone> qa vX.Y.Z-rc.N` prints `LIVE qa` or `FAILED qa`.
On `FAILED qa`, triage it first (`skills/factory/references/modes.md`, "When QA fails").
