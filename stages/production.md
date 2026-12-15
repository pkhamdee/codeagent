A conductor step: no worker is started. Follow `skills/factory/SKILL.md`, section 11:
open the production pull request in the fleet repo (`promote.sh <clone> prod vX.Y.Z-rc.N --open --body <file>`), wait for the human,
and after the merge run `release.sh <clone> final` and `promote.sh <clone> prod vX.Y.Z --after-merge`.
