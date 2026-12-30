# Extensible Workflows handoff

## Release 0.9.9 · 2026-12-31

Build 21 targets Apple silicon on macOS 15+. Both plugin manifests use
0.9.9. The three-part bundle version no longer needs EWHotfix. Use the
stable, immutable tag v0.9.9 and the installer ZIP listed below.
From 0.9.8.1, use **Impostazioni → Aggiornamento → Verifica ora →
Aggiorna e riavvia…**. Leave the installed copy in place for the live test.

- The project editor persists code access separately from issue access and
  editor approval. Existing projects default to off. The URL must match origin.
- The private desktop bridge holds the publication plan in memory. It captures
  a clean baseline on approval and a temporary-index tree when the writer
  finishes. No Git publishing commands are exposed to agents or restored runs.
  New corrections after reopening an analysis can create a fresh plan.
- `desktop/repository.mjs` handles explicit fast-forward sync, commit,
  local worktree integration, push and retry. Keep it beside the bundled bridge.
  Test with `npm test`. Git integration tests use temporary bare remotes.
  Live GitHub credentials and branch protection have not been tested.
- The build refreshes the bundle timestamp and loads the bundled icon on launch.

### Packaging notes

- Export the default 1024 px appearance of `desktop/Workflow.icon` with Icon
  Composer to `desktop/Workflow.png` before rebuilding the static ICNS.
  Check the app menu’s About window for the current version, project link,
  upstream attribution and direct link to Andrea Baccega’s original repository.
- `desktop/Preflight.swift` shares provider status across active assignments,
  follow-ups and retries. Unknown access is advisory. Explicit failures block
  launch until the user signs in, reconfigures or checks again.
- Codex checks local login status. Keep Claude auth and API probes explicit.
  Passive Claude inventory reads local plugin metadata. An opted-in pending
  upgrade may invoke the CLI. Claude Code manages its own Keychain access.
- The bundled Anthropic helper reads the selected credential once per agent
  attempt. Keep the key inside the helper and close the pipe after the review.
  Concurrent agents and retries use independent helpers.
- `test/preflight.test.mjs` uses simulated CLIs and a native helper compiled
  with synthetic credentials and a mock URL protocol. No real login or
  live API request was used for these tests.

### Previous builds

Version 0.9.6 introduced GitHub issue actions, origin-bound edit approval
and pending reviews. Only import text reports when reopening a review.
Keep worktrees in existing-only mode. Test live issue creation and closure
in a disposable repository. Use sample data for screenshots.

[v0.9.5](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.5)
includes the changes from the local 0.9.4 build. The previous public
release was v0.9.3. Both bundled plugins use version 0.9.5.

The 0.9.5 desktop bridge retains a successful guided snapshot in memory
until the results screen closes. Follow-up runs link to the previous run,
reuse completed operation keys and retain the worktree. A prior verifier
keeps its position as precheck if editing is added later. Never accept
a snapshot, script or write approval from project files. Test the sheet
with two reviewers and approve or decline edits in an isolated checkout.

The 0.9.4 helper supports explicit, confirmed Keychain-to-file copying.
Tests use a synthetic key source. Verify the macOS authorization prompt
with a disposable profile during live testing.

Version 0.9.1 successfully upgraded an installed 0.9.0, preserved a backup, restarted
and synchronized the active Codex plugin. The intermediate 0.9.2 build
introduced metering and Claude Code diagnostics. The app is ad-hoc signed
and has no Apple notarization.

### Changes and validation

- The desktop bridge accumulates usage within a review, including retries.
  Cached results do not increment the counters. Preserve operation keys and
  keep progress reporting opt-in. Update the rates and date in `usage.mjs`
  and README together. CLI estimates may differ from actual charges.
- API mode skips background Claude CLI checks. Keychain remains the default.
  Each provider can use a separate plaintext file per profile. No automatic
  credential migration or fallback occurs. Test switching and deletion with
  disposable profiles only.
- Two API reviews returned an empty `end_turn` after twelve tool rounds.
  Simulated responses verified a single additional metered summary request
  and a clear failure if that also returns no text. A live recovery test
  remains pending. Claude Code uses a separate login.
- The sidebar reads existing guided run headers and preserves the latest
  successful review. When none succeeded, it marks the latest failed or
  stopped attempt. This fallback was verified in the native window.
- The local package passed isolated installation, signature and architecture
  checks. Both embedded MCP servers advertised eight tools at 0.9.9.

### Next checks

1. Verify the selected API profile using **Verifica API**. This checks model
   access only. Use a small authorized review to validate actual output,
   metering and the absence of Keychain prompts in local file mode.
2. Test Claude Code separately with a signed-in CLI supporting `--restricted`.
3. Test the upgrade from an installed 0.9.8.1. Check that the backup remains
   available and that active plugins update to 0.9.9.
   A development checkout can report a different marketplace origin.
   Retest from the installed app before changing marketplace configuration.

## Architecture and compatibility

The 0.9.0 release adds Updates.swift for immutable public GitHub releases,
Diagnostics.swift for settings and checks, and plugin-manager.mjs for inventory,
backup and recovery. The supplied Workflow.svg is the source for Workflow.png.
The Codex 0.6.2 → 0.9.0 upgrade and forced rollback were verified in isolated
homes. Claude Code tests use a mock CLI. See README for the release contract. Keep both startup network checks and automatic upgrades opt-in.

The app is now Extensible Workflows. Build arm64 only. SwiftUI uses the native
split view, Settings scene and Liquid Glass on macOS 26+ with older material
fallback. Projects.swift normalizes GitHub links, Sidebar.swift manages
local folders, and Settings.swift defines the provider registry and optional
plugin installation. Existing marketplace IDs and Keychain accounts remain
stable. On upgrade the installer preserves the old path with a symlink.

The macOS ZIP includes the standalone SwiftUI frontend and Codex and Claude Code plugins.
The engine accepts codex, claude, openai and anthropic. The last two use
read-only API tools. The desktop bridge gates the single writer and keeps a
failed snapshot for selective retry. Keep legacy guided key ordering intact.
Claude Code requires --restricted. Live validation with a signed-in CLI remains pending. Do not treat the presence of Claude Desktop as CLI availability. The primary branch is
[main](https://github.com/Siriusmac/codex-extensible-workflows) and the
license is MIT. Keep the desktop and plugin paths working independently.

| Entry point | Responsibility |
| --- | --- |
| `desktop/Workflow.swift` | Project selection, agent settings, confirmation, progress, stop and results |
| `desktop/Projects.swift`, `desktop/Sidebar.swift` | Pending review discovery, archiving, project preferences and origin checks |
| `desktop/GitHub.swift`, `desktop/Issues.swift` | Scoped GitHub CLI commands, issue selection, creation and closure |
| `desktop/bridge.mjs` | One private pipe per window, guided runs and cancellation |
| `server.mjs` | Shared engine, MCP tools, durable state and Codex execution |
| `anthropic-models.json`, `anthropic-review.mjs` | Shared Claude catalog and read-only review tools |
| `desktop/AnthropicKeychain.swift` | Credential selection and authenticated API requests |
| `desktop/LocalKey.swift` | Private file access, replacement and deletion |
| `usage.mjs` | Provider token normalization and USD estimates |
| `scripts/build-mac.sh`, `scripts/package-mac.sh` | Apple silicon app, icon, embedded marketplace and installer archive |
| `desktop/Installa.command` | Current-user installation of the app, with plugin installation in Settings |

The desktop window launches the bundled bridge directly. A Codex chat uses
the installed MCP copy. Rebuild the app and reinstall the plugin after engine
changes. A running window and an existing chat may still use earlier code.
The status bar counts settled tasks. Detailed reports are opt-in. The
[README](README.md) includes setup and progress screenshots with sample data.

## Validation checkpoint

- All 49 tests passed on macOS with Node.js 26.15.1. Coverage includes
  local key file permissions and isolation, review history, metering,
  retry accounting, empty Anthropic turns and mocked CLI and API responses.
  The desktop bridge tests cover queue order, model selection, write scope,
  synthesis and cancellation.
- Eleven follow-up tests in `test/continuation.test.mjs` use simulated
  agents. They check the original worktree, sequential and combined stages,
  verification before and after edits, declining changes and retrying a
  failed check without invoking the writer again.
- In 0.6.2 a read-only run on an isolated project snapshot completed through both
  MCP and the native UI. The UI showed two concurrent Codex agents and one
  final synthesis. All seven targeted project tests passed. Remote storage
  and authenticated production behavior were outside the test.
- The model catalog tests mock Anthropic responses. Account access may
  vary. Never use live project data for a provider smoke test without consent.
- Use an isolated HOME and CODEX_HOME for installer and reinstall checks.
  Verify the installed MCP version and all eight tool names. Validate both
  skill manifests, the plugin manifest, the ZIP and the app signature.
- Local builds are ad-hoc signed. Developer ID signing and notarization
  remain pending for broader distribution. A Mac App Store variant would require
  separate sandbox and installation design.

## Upstream dependency and attribution

This project adapts Andrea "vekexasia" Baccega's
[pi-extensible-workflows](https://github.com/vekexasia/pi-extensible-workflows).
The comparison used for this checkpoint is upstream `v6.4.0` commit
`a8c3e7384031316e14fa38a633d78a607023e9b5`, reviewed on 2026-12-13.

The dependency is architectural and conceptual, not a runtime npm dependency.
The workflow DSL, deterministic operation structure, parallel and pipeline
composition, persisted results, resumability, background execution, and
recovery direction originate in the upstream project. Codex-specific execution
is implemented locally through MCP and `codex exec --json`.

The upstream project declares the MIT License. This repository uses the same
license type and includes explicit attribution in `README.md` and `NOTICE.md`.

## Implemented Codex surface

- Local stdio MCP server exposed through a Codex plugin manifest.
- Trusted scripted workflows with `agent`, `parallel`, `pipeline`, `prompt`,
  and `log`.
- Declarative `workflow_run_guided` workflows without JavaScript authoring.
- Conversational `codex-workflow-wizard` skill.
- Per-subagent and synthesis-agent model selection.
- Per-agent sandbox, approval policy, reasoning effort, output schema, retry,
  timeout, and progress label.
- Persistent named multi-turn agents implemented with
  `agent.create({ name, ... }).send(...)` and Codex session resume.
- Scripted `reviewLoop` with structured reviewer results and optional reviewer
  transcript reuse.
- Optional Claude reviewers through Anthropic's Messages API for
  scripted and guided workflows. The packaged helper reads the active credential profile. An explicit `ANTHROPIC_API_KEY` takes precedence.
- Opt-in workflow-wide Git worktrees for both launch tools and sandboxed
  first-use setup.
- Bounded concurrency and deterministic persisted operation keys.
- FIFO admission in JavaScript call order when concurrency is bounded.
- Background execution, compact terminal waiting, status, optional event
  cursors, resume, and lineage-preserving retry.
- Explicit `workflow_stop` for active local runs, including child-process
  termination and durable stopped state.
- Best-effort terminal-run retention.
- Codex bundled Node runtime propagation for child package-manager commands.

## Codex-specific additions beyond upstream

- Codex plugin packaging and an MCP tool interface.
- Separate non-interactive Codex child sessions instead of Pi's in-process
  transport.
- A guided declarative launcher and conversational setup wizard.
- Explicit consent for narrated progress to control conversation-token usage.
- Compact 50-second terminal waits designed around the MCP host timeout.
- Codex CLI model, sandbox, approval, reasoning, and schema mapping.
- Codex CLI session resume for persistent handle turns.
- `CODEX_BIN` and `CODEX_WORKFLOWS_NODE` runtime overrides.

## Pi-specific capabilities intentionally not implemented

The following upstream features depend on Pi host APIs or do not yet have a
stable, equivalent Codex surface. They were not replaced with partial or
misleading simulations:

- Pi TUI commands, navigator, startup picker, background widget, inline
  confirmations, pending-pause cancellation, and interactive checkpoints.
- Trajectory browser UI, Gantt, transcript inspection, publisher lifecycle,
  and live actions.
- Herdr panes and live Pi-session handoff.
- Pi roles, model aliases, resource selectors, context-file policies, setup
  hooks, extension registries, and namespaced extension settings.
- Registered workflow functions and catalog invocation.
- Pi-owned named worktrees and worktree lifecycle actions.
- Aggregate token/cost budgets and provider-specific accounting or recovery
  dialogs.
- Durable standalone subagent tools, live steering, stopping, retry controls,
  and the `/subagents` TUI.
- The `piewf` CLI, `piewf doctor`, portable workflow bundles, and Pi
  package/release integration.

## Persistence and compatibility

Runs are stored under `<cwd>/.codex/workflow-runs/<runId>/`. Completed operation
keys remain reusable across resume and retry. Existing version `0.1` persisted
runs remain readable; versions `0.2` through `0.4` add fields and new operation
key families without renaming the original operation keys. Persistent handle
turns use `agent/handle/<name>/turn:<n>` and store the Codex thread ID needed by
the next turn.

Version 0.5 adds a separate operation namespace for review loops. Worktree
retries keep the original owner run ID and reuse its prepared checkout.
Completed Anthropic reviews replay from the same operation records as Codex
agent results. With `sharedReviewer: true`, the runtime reconstructs Claude's
earlier review context from those results on resume and retry.

Progress events are persisted, but MCP progress delivery remains disabled
unless `progressUpdates: true` was explicitly selected. Background execution
alone is never treated as progress consent.

## Validation baseline

The release handoff requires all of the following to pass:

- `npm test` (runs `node --test`)
- Syntax checks for `server.mjs` and `anthropic-review.mjs`
- Skill validation for both bundled skills
- Plugin manifest validation
- MCP initialize and `tools/list` smoke test
- `git diff --check`
- tracked-file secrets and temporary-artifact review

The suite covers persistence, parallel execution,
resume, quiet and narrated background runs, Node runtime propagation, prompt
validation, agent retry, lineage retry, retention, timeouts, stale-state guards,
per-agent model selection in guided workflows, persistent handle turns, FIFO
admission, workflow stop, cancellation, review-loop replay, and Git worktree
setup, retry, failure cleanup, and retention. The Anthropic tests use a real
Git checkout and mock Messages API calls. The live API requires a configured
Anthropic key.

## Installation and pickup

Use Node.js 22.19+, Git and Xcode on macOS. Both CLIs are optional.
Run `./scripts/package-mac.sh`, extract `dist/Extensible-Workflows-0.9.9-arm64.zip`
and run `Installa.command`. The app lives in `~/Applications/Extensible Workflows.app`.
Its embedded marketplace is `workflow-desktop`. Disable any duplicate
development installation and start a fresh task. Configure the toolbar
action separately for each project using **Azione Codex**.

The default Keychain profile preserves the legacy Opus account. Review
prompts, Git status and requested excerpts go to Anthropic. Keep secrets
out of inputs, logs, screenshots and package contents. Do not commit the
built app, ZIP or local marketplace cache.

## Safe continuation

Before adding upstream features, verify the latest upstream changelog and keep
the Pi/Codex boundary explicit. Do not claim support for Trajectory, Herdr,
named or per-agent worktrees, roles, budgets, or standalone subagents until a real Codex-native
implementation and persistence migration exist.

Do not commit workflow-run directories, marketplace archives, secrets, cache
files, or machine-specific configuration.
