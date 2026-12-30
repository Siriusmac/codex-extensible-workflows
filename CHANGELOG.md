# Changelog

This changelog covers the independent Codex adaptation. The original project
has its own release history at
https://github.com/vekexasia/pi-extensible-workflows/blob/main/CHANGELOG.md.

## [0.9.9](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.9) - 2026-12-31

- Added per-project Git permissions, explicit local sync and a confirmed commit and push action after successful corrections.
- Updated the main checkout from isolated review worktrees and added push retry without duplicating commits.
- Refresh the bundled macOS icon when rebuilding and launching the app.

## [0.9.8.1](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.8.1) - 2026-12-28

- Adjusted the icon spacing and made both repository addresses in About open in the default browser. The credit now points directly to Andrea Baccega’s original project.
- Added support for four-part app versions. Install this hotfix manually from 0.9.8. The plugins remain at 0.9.8.

## [0.9.8](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.8) - 2026-12-27

- Updated the macOS icon and included its editable Icon Composer source.
- Added links to this repository, Andrea Baccega’s original project and his GitHub profile in the About window.

## [0.9.7](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.7) - 2026-12-27

- Show access status and sign-in, installation or configuration actions beside active models.
- Check Codex login locally and keep Claude authentication and API probes manual.
- Use passive Claude plugin discovery during routine checks.
- Read the Anthropic API credential once per agent attempt across tool rounds.

## [0.9.6](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.6) - 2026-12-27

- Reopen or archive completed desktop reviews awaiting edits.
- Configure issue access and optional local editing approval per project.
- Read, create and close GitHub issues and prepare a review from a selected issue.
- Rename the settings tabs to Modelli and Aggiornamento.

## [0.9.5](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.5) - 2026-12-27

- Offer missing editing and verification steps after a successful desktop review.
- Keep prior results, worktree and usage totals. Require approval before the editor starts.
- Retry a failed verification without repeating completed edits. Closing the results screen ends the follow-up session.

### Included from the 0.9.4 local build

- Copy the selected Keychain profile to local storage with confirmation and verify it before activation.
- Accept quoted keys, environment assignments and common API headers. Explain incomplete or mismatched keys.

## [0.9.3](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.3) - 2026-12-26

- Offer local API key files independently for Anthropic and OpenAI and skip background Claude CLI checks in API mode.
- Request one additional metered summary with tools disabled after an empty Anthropic end turn.
- Show the latest review date in the sidebar with a separate indicator for unsuccessful attempts.

### Included from the 0.9.2 local build

- Show per-agent and per-review token consumption and estimated USD in the Mac app.
- Check Claude Code login separately from API access and classify CLI errors locally.

## [0.9.1](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.1) - 2026-12-26

- Show the installed version in Diagnostics when it matches the latest stable GitHub release.
- Bundle both plugins at 0.9.1 for startup synchronization.

## [0.9.0](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.0) - 2026-12-26

- Added plugin inventory, duplicate warnings, optional startup upgrades and recovery.
- Added manual API checks and a GitHub release checker with user confirmation before installation.
- Replaced the app icon with the supplied vector artwork.
- Bundled the project sidebar, per-provider access settings and staged workflow
  execution introduced in the 0.7 and 0.8 local previews.
- Install 0.9.0 manually to start using the updater. This Apple silicon build
  uses a local signature and requires macOS 15 or later.

## 0.8.0 - 2026-12-26 (local preview)

- Renamed the macOS app to Extensible Workflows and switched to arm64 builds.
- Added a persistent project sidebar, optional GitHub links and a native toolbar.
- Added macOS Settings with per-provider access, optional plugin installation,
  Keychain configuration and desktop download links.

## 0.7.0 - 2026-12-26 (local preview)

- Added Claude Code CLI and OpenAI Responses alongside Codex and Anthropic Messages.
- Added separate global Keychain profiles, CLI detection and two plugin marketplaces.
- Moved desktop edits behind explicit approval after analysis and optional synthesis.
- Added read-only verification and selective retry with cached successful results.

## 0.6.2 - 2026-12-26 (local preview)

- Documented the native frontend and combined app and plugin installer with setup and progress screenshots.
- Updated the macOS icon with a muted blue background and five paths sharing two endpoints.

## 0.6.1 - 2026-12-26 (local preview)

- Introduced five color-coded workflow paths in the macOS icon.

## 0.6.0 - 2026-12-26 (local preview)

- Added the Anthropic model catalog and three shared macOS Keychain profiles.
- Bundled the desktop app and plugin in a user-level macOS installer archive.

- Added a macOS guided workflow window with project selection, per-agent
  models, optional synthesis and live reports, progress and cancellation.
- Added a project action command and a private desktop bridge. Agent activity
  reflects semaphore admission without changing persisted operation keys.

## 0.5.0 - 2026-12-13

- Adapted the workflow review loop and worktree setup behavior from upstream
  `v6.4.0` at commit `a8c3e7384031316e14fa38a633d78a607023e9b5`.
- Added `reviewLoop` with a persistent developer, an optional shared read-only
  reviewer, and replayable results.
- Added opt-in Git worktrees to both launch tools. Resume and retry reuse the
  prepared worktree. Setup commands run in the Codex workspace sandbox, and
  retention preserves owned worktrees.
- Updated desktop Codex CLI discovery and applied the selected sandbox to
  resumed agent turns.
- Added an opt-in Claude Opus 5.5 code reviewer using the Anthropic Messages
  API, with read-only Git inspection, structured review results, and replay.

## 0.4.0 - 2026-09-16

- Compared the Codex adaptation with upstream `v5.14.0` at commit
  `0292536c0c106feb006ba622168cf0fb44c686f2`.
- Added persistent named agents through `agent.create({ name, ... }).send(...)`;
  later turns resume the same Codex thread and completed turns remain replayable.
- Reserved concurrency permits in JavaScript call order so bounded workflows
  start agents deterministically even when persistence operations finish out of
  order.
- Added `workflow_stop` and process cancellation for runs active in the current
  MCP server, with durable `stopped` agent and workflow events.
- Cancelled and awaited outstanding Codex child work before recording a failed
  workflow, matching upstream's bridge-work ownership direction.
- Kept Pi-only extension settings, roles, portable `piewf` bundles, Trajectory,
  Herdr, TUI pause/checkpoint flows, and Pi worktree lifecycle out of the Codex
  compatibility boundary.

## 0.3.0 - 2026-08-23

- Added `workflow_run_guided`, a declarative workflow launcher that does not
  require users or skills to generate JavaScript.
- Added per-subagent and synthesis-agent model selection with an optional shared
  default model.
- Added the `codex-workflow-wizard` skill for choosing progress narration,
  planning subagent roles, assigning models, confirming, and launching.
- Kept progress narration disabled by default and preserved quiet terminal
  waiting for token-efficient runs.

## 0.2.0 - 2026-08-23

- Synced the Codex-compatible runtime concepts from upstream 5.1 through 5.7.
- Added `workflow_retry` with a new run ID, parent/lineage metadata, and reuse
  of completed operations from failed runs.
- Added optional `expectedState` guards to resume and retry requests.
- Added per-agent bounded `retries` and `timeoutMs` controls with persisted
  attempt counts and retry events.
- Made parallel phases settle every sibling before recording workflow failure,
  so completed sibling results are safely reusable by retry.
- Added opt-in best-effort terminal-run retention by age and/or maximum count.
- Recognized `stopped` as a terminal persisted state for forward compatibility.
- Raised the documented Node.js requirement to 22.19 or newer.
- Aligned the approval-policy schema with the current Codex CLI values.
- Kept Pi TUI, Trajectory, role/resource selection, worktrees, and standalone
  subagent controls outside the Codex compatibility boundary.

## 0.1.0 - 2026-08-03

- Added an installable Codex plugin and local MCP server.
- Added the `agent`, `parallel`, `pipeline`, `prompt`, and `log` workflow APIs.
- Added persisted state, deterministic operation keys, and resumable runs.
- Added bounded agent concurrency and structured output schemas.
- Added background execution and compact `workflow_wait` terminal waiting.
- Made intermediate progress reporting explicitly opt-in.
- Added incremental event cursors for requested live progress.
- Propagated Codex's bundled Node runtime through the child-agent `PATH`.
- Corrected Codex CLI global approval-option placement.
- Added regression coverage for resume, background progress, quiet waits,
  disabled progress, Node runtime propagation, and prompt validation.
