# Give the factory its own GitHub identity

Out of the box the factory uses your own `gh` login. That works, but it means the factory and you are the same GitHub user, so nothing on GitHub can tell your approval from the factory's own action: an agent that slipped its brakes could comment `/accept-risk` or merge a checkpoint as you. `bot.sh status` says so, and `checkpoint.sh` warns on every read.

With a bot account, a checkpoint becomes an approval GitHub enforces:

- the factory opens every pull request as the bot, so you can use GitHub's own **Approve** and **Request changes** buttons;
- `CODEOWNERS` plus the "require code owner review" rule mean a pull request that touches the brief, the spec, the security review, or a **prod pin** cannot merge without your approving review, whoever tries;
- `checkpoint.sh` counts only your merges and your slash comments (`approvers` in `factory.toml`); a merge by anyone else is reported as a `VIOLATION`.

## One-time setup (about ten minutes, all yours to do)

1. **Create a second GitHub account** for the factory, for example `pkhamdee-factory`. A free account is enough. (A GitHub App also works for the API, but a machine user is simpler: it pushes with plain git and its comments and merges are attributed to a login.)
2. **Create a token for it.** Signed in as the bot: Settings → Developer settings → Personal access tokens → Tokens (classic) → Generate, with scopes `repo` and `workflow`. Classic, because a fine-grained token cannot be granted on repositories the bot does not own.
3. **Store the token where the scripts look**, readable only by you:

   ```bash
   mkdir -p ~/.config/codeagent && chmod 700 ~/.config/codeagent
   pbpaste > ~/.config/codeagent/bot-token && chmod 600 ~/.config/codeagent/bot-token
   ```

4. **Make agents act as the bot too.** In `.claude/settings.local.json` (machine-local, never committed) add the token to `env`, beside `DOCKER_HOST`:

   ```json
   { "env": { "DOCKER_HOST": "unix:///Users/<you>/.rd/docker.sock", "GH_TOKEN": "<the bot's token>" } }
   ```

   Every `gh` call an agent makes is then the bot's. The scripts that need you (creating a repo, rulesets, deploy keys) drop `GH_TOKEN` and use your own `gh` login.
5. **Check, then bring existing repos under it:**

   ```bash
   .claude/skills/platform/scripts/bot.sh status
   .claude/skills/platform/scripts/bot.sh adopt-fleet
   .claude/skills/platform/scripts/bot.sh adopt <you>/<product>     # once per existing product
   ```

   New products are set up this way by `provision.sh` from then on.

## What changes for you

- **Approving a checkpoint**: review the pull request, click **Approve**, then **Merge**. `/revise <notes>`, `/accept-risk <reason>`, `/reject <notes>`, and closing work as before. Inline review comments on the Files tab are passed to the stage along with a `/revise`.
- **A prod rollback needs you.** The factory cannot change a prod pin alone any more, so when a release fails its prod smoke test it opens the rollback as a pull request (`ROLLBACK NEEDS APPROVAL`) and tells you. Approve and merge it to roll back. (Without a bot, the factory rolls back by itself.)
- **Your own setup pull requests still merge.** The ruleset lets a repository admin (you, never the bot) bypass the code owner review for pull requests you author, such as onboarding a product to the fleet.
- **A ticket that edits the brief, the spec, or the security review cannot merge** without your review. Builders are told not to; if one must, you will see it.

## Stronger still

- Your own token is still on this machine (in the macOS keychain), for the setup scripts. Agent-written `check.sh` and smoke tests run without access to it, but an agent's own shell could still reach it. To close that, sign yourself out (`gh auth logout`) once setup is done and sign in only to provision a new product or onboard one to Flux.
- Add required status checks to "Protect main" once a product's CI job names are stable, so GitHub itself refuses a red merge. Today `land.sh` is what waits for CI.

## Not verified yet

This path was written without a second account to test against. The parts that only a real bot can prove: the invitation being accepted through the API, "require code owner review" blocking the bot's merge of a checkpoint pull request while allowing its ticket merges, the admin bypass for your own setup pull requests, and pushes authenticating as the bot. Run `bot.sh status` and the first checkpoint with that in mind.
