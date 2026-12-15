# vendor

Unmodified copies of the three skill collections this factory is blended from. Images are left out. Each folder keeps its upstream MIT license.

- `pstack/` from https://github.com/cursor/plugins/tree/main/pstack (Lauren Tan)
- `superpowers/` from https://github.com/obra/superpowers (Jesse Vincent)
- `mattpocock/` from https://github.com/mattpocock/skills (Matt Pocock)
- `open-factory-spec/` from https://github.com/warpdotdev/open-factory-spec (Warp): not skills, but the format this factory's own layout follows (`factory.yaml`, `stages/`, `workers/`, `skills/`, `scorers/`, `benchmarks/`). `tests/spec_test.py` validates the tree against its schemas.

Read these, never edit them. The skills the factory runs are in `skills/`. To adopt another one from here, use the `forge-skill` skill. `VERSIONS.md` pins the commits: `bin/sync-upstream` restores them, `bin/sync-upstream check` shows what moved upstream, and `bin/sync-upstream pin <source> <sha>` moves a pin to a commit you have read.
