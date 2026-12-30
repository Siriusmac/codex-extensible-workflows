# Extensible Workflows for macOS

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Upstream: pi-extensible-workflows](https://img.shields.io/badge/upstream-pi--extensible--workflows-blue)](https://github.com/vekexasia/pi-extensible-workflows)

**Extensible Workflows coordinates Codex, Claude Code, OpenAI Responses and Anthropic Messages.**
Use the native SwiftUI app independently or start a guided workflow from
either CLI plugin. One installer includes the app and both local marketplaces.
The app launches the same engine as the plugins over private pipes.

This is an independent MIT-licensed adaptation of Andrea "vekexasia" Baccega’s
[pi-extensible-workflows](https://github.com/vekexasia/pi-extensible-workflows).
The [upstream comparison](#upstream-relationship) and [NOTICE](NOTICE.md)
describe which concepts came from Pi and how the Codex runtime differs.

## Download 0.9.9

[Upgrade from 0.9.8.1](#upgrade-to-099) or install the macOS package below.
Version 0.9.9 adds [per-project GitHub code access](#github-code-access).
Update a local checkout before review, then inspect the corrected files
and choose whether to commit and push. Existing projects start with code
access off.

[Download the Apple silicon installer](https://github.com/Siriusmac/codex-extensible-workflows/releases/download/v0.9.9/Extensible-Workflows-0.9.9-arm64.zip)
or read the [release notes](https://github.com/Siriusmac/codex-extensible-workflows/releases/tag/v0.9.9).
Choose the installer ZIP in **Assets**. GitHub’s source archives contain the code
and build scripts. The app is ad-hoc signed and has not been notarized by Apple.

## From issue to verified changes

| Choose a project and resume a review | Track progress and token usage |
| --- | --- |
| [![Atlas project with Codex access verified and Claude Code awaiting an optional check](docs/screenshots/setup.png)](docs/screenshots/setup.png) | [![One review complete, one in progress and synthesis waiting](docs/screenshots/progress.png)](docs/screenshots/progress.png) |

**Issue GitHub** brings the selected issue into the workflow. Review the
assignment before starting. Closing an issue remains a separate action.

[![Reading a GitHub issue and preparing a fix with verification](docs/screenshots/issues.png)](docs/screenshots/issues.png)

The setup preview shows 0.9.7 with simulated access states. The other views
show 0.9.6. All three use sample data in the Italian interface.
Select an image for full size.

## Install the app and select providers

Version 0.9.9 targets macOS 15 or later on Apple silicon.
Install Git and Node.js 22.19+. Sign in to the official CLIs you want to use.
The installer also checks for the Node runtime bundled with ChatGPT.

1. Extract the entire `Extensible-Workflows-0.9.9-arm64.zip` archive. If you have the
   source checkout, [build the ZIP locally](#development-and-validation).
2. Quit Workflow and open `Installa.command` alongside `Extensible Workflows.app`.
   It backs up the old app and preserves legacy launcher paths on upgrade.
3. Open **Extensible Workflows → Impostazioni…** (Command-comma). Choose
   Plugin or API separately for each provider. Under Plugin, install or
   update the bundled plugin for the selected client, then start a fresh task.
   The plugin IDs are `codex-extensible-workflows@workflow-desktop` and
   `workflow@workflow-desktop`. Claude Code supports `/workflow:start`.
   The settings include [ChatGPT with Codex](https://chatgpt.com/download/),
   [Claude Desktop](https://claude.com/download) and CLI setup links.
   [Claude Code](https://code.claude.com/docs/en/setup) needs `--restricted`
   (2.1.248+). Switching to API preserves existing plugin installations.
4. Add a trusted local project with **+** or Command-O. The sidebar remembers
   projects and the last selection. Drafts stay in memory until you quit.
   A GitHub link is optional. The suggested origin and manual URLs are
   normalized to HTTPS. Editing the link never changes Git configuration.
   Removing a project from the sidebar keeps its folder and runs.

## Pending reviews and GitHub permissions

- The sidebar counts completed desktop reviews with no completed editor.
  Choose **Riprendi** to read an existing review and add corrections without
  rerunning analysis. **Archivia** hides it while preserving the run files.
  Compatible 0.9.5 reviews are included. Keep the original folder, run files
  and any separate worktree. Check for changes since the review. Reopened
  sessions meter only new work. The badge indicates workflow stage, not
  whether findings remain valid.
- Install [GitHub CLI](https://cli.github.com/) and sign in with
  `gh auth login`. In the project link editor, allow reading issues or
  reading, creating and closing them. Access starts disabled and resets on
  repository changes. These are local app preferences. The active CLI
  account determines actual GitHub access. The app stores no GitHub tokens.
- **Issue GitHub** lists up to 100 open issues. Read the selected title
  and body before preparing a workflow. This replaces the draft name and
  goal. An installed CLI writer enables editing followed by verification.
  With API-only access use review mode. Check the target folder and the
  planned agents before starting. Close an issue explicitly after confirming
  the fix is available. Closing an issue never publishes code.
- For trusted projects matching Git origin, optionally authorize local edits
  at launch. This skips the separate editor prompt only for the matching
  folder and repository. Separate worktrees still require confirmation.
  Disable this option in the project editor to restore the extra prompt.

## GitHub code access

Open **Repository GitHub → Codice su GitHub** for the selected project.
Access defaults to off and is independent of issue access and local edit
approval. Choose read access for **Aggiorna copia locale**, or read/write
for **Commit e push…** as well. Changing the linked repository clears the
saved choice. The app uses existing Git credentials and cannot grant new
GitHub permissions. No token is stored in the project.

1. Choose **Aggiorna copia locale** before reviewing to fast-forward a
   clean checkout to the same branch on origin. Resolve divergence manually.
2. Run corrections on a clean project or a separate workflow worktree.
   Avoid concurrent edits while the writer runs. Review-only workflows
   can add corrections later. Wait for all selected steps to complete.
3. Choose **Commit e push…**, check the destination, file list and local
   diff, and edit the message before confirming. The app publishes only
   to the existing branch of the linked repository. A push may trigger CI.
4. A separate worktree commit advances the original checked-out branch
   before pushing. If GitHub rejects the push, use **Riprova push…** in
   the same session. The commit remains local. Other clones are untouched.

The app checks both origin URLs, the starting commit and the captured file
tree. It stops for staged changes, unexpected edits or a remote mismatch.
Run data is excluded. Sensitive filenames and changes over 500 files
require manual review. Always inspect the contents for secrets.

## Preflight checks

Each enabled assignment shows its access status below the model. Green
indicates a successful access check or agent run during this session.
Orange indicates an unverified login or temporary limit. Red indicates a
missing requirement. Unknown access alone does not prevent launch. A
successful login does not guarantee access to a specific model.

- **Accedi…** opens the official login in Terminal. Choose **Verifica** after
  signing in. **Installa CLI…** opens the official installation guide.
  A client plugin is optional when launching directly from the app.
- Codex checks local login status. Claude Code checks authentication only
  on explicit request. Routine scans use local plugin metadata. Installing
  or updating a plugin, running Claude Code or explicitly verifying access
  can still prompt for its own Keychain entry.
- **Configura…** opens the API profile. Explicit API verification requests
  the model list. Preflight skips Keychain queries for API profiles.
  The bundled Anthropic helper reads the credential once per agent attempt
  across tool rounds, then exits. Parallel agents and retries are separate.

## Updates and diagnostics

Open **Extensible Workflows → Verifica aggiornamenti…** or **Impostazioni →
Aggiornamento**. Startup scans read the CLI inventories for
the current user. Codex checks the bundled marketplace and other configured
Workflow sources. In 0.9.9, use the manual Claude plugin check for a live CLI inventory.
The panel compares installed and bundled versions and flags duplicate copies.
Manual API checks request only the provider model list. They do not run inference.

GitHub checks on launch and automatic plugin updates are separate opt-ins.
The updater skips inactive, missing, newer, unrecognized and API-mode plugins
and pauses on active duplicates. Before an upgrade it copies the previous
plugin to `~/Library/Application Support/Extensible Workflows/Backups`.
On failure it attempts recovery and verifies the active version. A failed
verification shows the backup location. Start a new client session after changes.

App updates require confirmation. Publish a stable **immutable** GitHub release
in this repository using a tag like `v0.9.9` and the unmodified package named
`Extensible-Workflows-0.9.9-arm64.zip` with the matching version. The updater
requires the GitHub SHA-256 digest, expected path, bundle identifier, arm64
executable and valid signature. It trusts the public GitHub repository and
HTTPS. Ad-hoc signing does not verify publisher identity. A private or missing
release cannot be installed automatically. The app preserves a local backup
before replacing the copy in the user's Applications folder.

### Upgrade to 0.9.9

Save drafts and finish active work. In 0.9.8.1, open **Impostazioni →
Aggiornamento → Verifica ora** and choose **Aggiorna e riavvia…**.
The app backs up the previous version before replacement. Confirm 0.9.9
in **Informazioni su Extensible Workflows**. Both bundled plugins also
use 0.9.9.

After restart, open **Impostazioni → Aggiornamento** to check the app and active plugins.
Provider settings are now under **Modelli**.
If automatic plugin updates are off, choose **Aggiorna plugin** and open
a fresh client session.

## Profiles and project history

The sidebar shows the last completed guided review for each project. When
there is no completed review, an icon marks the latest failed or interrupted
attempt. Hover over the date to see its meaning and time.

In **Impostazioni → Modelli → API → Configura…**, choose Keychain (default)
or **File locale** for each provider. To reuse a saved key, choose **Copia dal Portachiavi al file locale…**
with the field empty. **Copia e attiva** reads the selected profile once,
replaces its local file and verifies the copy before activating it. The
original Keychain entry remains. Choosing **File locale** with an empty
field uses an existing local key or offers the same confirmation if missing.
To avoid Keychain access altogether, paste the complete key into **File locale**.
Use the delete option to remove a local file. If the selected file is missing, the helper will not fall
back to Keychain. Environment variables still take precedence.

Local files are **plaintext** under
`~/Library/Application Support/Extensible Workflows/Private` (directory
0700, files 0600). Processes running as your user and backups can access
them. Avoid this option on shared accounts. API mode skips background
Claude CLI checks. Claude Code uses its own login in plugin mode.

**Verifica API** checks access to the model list. A successful check does
not guarantee a completed review. If Anthropic ends a turn without text,
the app requests a final written review once more with tools disabled.
This additional request can incur charges and counts toward session usage.
If it also returns no text, narrow the review goal before retrying.

### Review usage

The review window totals reported input, output and estimated USD per agent
and across the current session. Cache hits are included in input. The meter
includes tool rounds and new attempts, never replayed results. It appears at
approval or completion, or during execution with progress reporting enabled.
A new review resets the meter. Missing usage or rates yield partial totals.

Claude Code uses its reported USD estimate when available. Other estimates
use standard text token rates from [Anthropic](https://platform.claude.com/docs/en/about-claude/pricing)
and [OpenAI](https://developers.openai.com/api/docs/pricing/) dated 2026-12-26.
For default Codex, the top-level model in the local config is only a hint.
Long contexts are priced per response where supported. Aggregated CLI turns,
cache writes, custom tiers, plan allowances, tools and taxes may differ from
actual billing. A subscription may cover CLI use.

If Claude Code reports a missing login, run `claude auth login` in Terminal
(use `~/.local/bin/claude auth login` for the native installer if needed).
Choose **Verifica** beside Claude Code and retry. A saved API key is separate.

## Engines and access

| Engine | Access | Roles |
| --- | --- | --- |
| `codex` | Codex CLI, optional CODEX_BIN | All |
| `claude` | Claude Code CLI, optional CLAUDE_BIN | All, file tools only |
| `openai` | OpenAI Responses API, exact model ID | Read-only |
| `anthropic` | Anthropic Messages API, catalog model | Read-only |

Select an engine per task, synthesis or verification. CLI authentication
and usage limits belong to the respective client. Workflow does not extract
session credentials or switch to a paid API if a CLI fails. Under **Impostazioni → Modelli → API**, configure separate global credential profiles. OPENAI_API_KEY
and ANTHROPIC_API_KEY override the respective profiles for API requests.
Direct API calls can incur charges. Code, assignments and earlier reports
may cross provider boundaries. Review the selected project before starting.

> [!NOTE]
> The app is ad-hoc signed. Apple has not notarized it and Gatekeeper
> may block downloaded copies. The repository contains source and packaging
> scripts. The generated app and ZIP are excluded from Git.

## Run from the native app

For a first run, give one agent a code review and a second agent a test plan.
Leave **Esecutore** off and use **Avvia workflow** to confirm the plan.
Enable **Resoconto in diretta** for interim results and a timestamped log.
The progress bar counts settled tasks, including failures. Final synthesis
starts after the parallel tasks succeed.

- Configure 1–16 agents. Toggle individual assignments or the final synthesis.
  Codex model choices come from the local cache.
- Parallel reviews and synthesis are read-only. Enable **Esecutore** to
  allow one CLI agent to edit. The app asks again unless the project has a matching local edit authorization.
  Enable **Collaudatore** for a final read-only assessment. Claude Code uses
  Read, Glob and Grep, plus Edit and Write only for the executor. It has no shell.
  A separate Git worktree starts from HEAD and excludes uncommitted edits.
- In 0.9.9, choose **Correzioni e verifica…** on the completed results screen
  to add editing, verification or both. If the editor already ran, choose
  **Verifica…**. Select the models and limit the assignment to the findings
  you want addressed. Confirm the target folder before any writes.
  The original agents and synthesis are reused in the same project or worktree.
  Only new calls add to usage. You can verify again after a later edit.
  After closing the window, use **Riprendi** for completed reviews without edits.
- **Riprova incarichi falliti** reuses completed operations in the current
  window. Inspect partial edits before retrying an interrupted writer.
- With MCP, pass an explicit `engine` per task. Optional `executor` and
  `verifier` take a prompt, engine, optional label and model. The MCP client
  must obtain permission before submitting an executor. The native confirmation
  dialog applies only to desktop runs. Legacy model-only calls retain old routing.
- Keep the window open until the run finishes. **Interrompi** cancels the run.
  Results stay in the window and under `.codex/workflow-runs/` in the project.
  Exclude this directory from version control.
- To launch from the project toolbar, choose **Azione Codex → Copia comando**.
  Add a **Workflow** action in the project's [local environment](https://developers.openai.com/codex/app/local-environments/)
  and paste the command. Keep the machine-specific command local.

The app talks to a private Node process over pipes. The plugin exposes the
same workflow engine through a local stdio MCP server. Each Codex agent runs
in a separate `codex exec --json` process. Desktop results stay out of chat.

## Run from Codex

After installing the plugin, ask Codex:

> Start the workflow wizard for this project.

The wizard asks only for missing information:

1. What should the workflow accomplish?
2. Should Codex narrate intermediate progress? The recommended default is no,
   because progress updates consume additional conversation tokens.
3. Should agents use the configured Codex default model, one shared model, or
   a different model for each subagent?

Codex then proposes two to four focused subagents and an optional synthesis
agent, shows the complete model assignment for confirmation, and launches the
workflow in the background.

## Guided workflows without JavaScript

`workflow_run_guided` accepts a declarative configuration. Every subagent and
the synthesis agent may use a different model:

```json
{
  "name": "review-release",
  "goal": "Verify this project before release",
  "tasks": [
    {
      "id": "correctness",
      "label": "Correctness review",
      "prompt": "Review correctness and regression risks",
      "model": "gpt-model-a",
      "sandbox": "read-only"
    },
    {
      "id": "tests",
      "label": "Test review",
      "prompt": "Review test coverage and identify missing cases",
      "model": "gpt-model-b",
      "sandbox": "read-only"
    }
  ],
  "synthesis": {
    "prompt": "Prioritize the findings and recommend next steps",
    "model": "gpt-model-c",
    "sandbox": "read-only"
  },
  "background": true,
  "progressUpdates": false
}
```

Model IDs are passed unchanged to the Codex CLI. Omitting `model` uses
`defaultModel`, when provided, or the user's configured Codex default.

## Scripted workflow DSL

Advanced users can keep the authoring style introduced by the original Pi
project:

```js
const reviews = await parallel("review", {
  correctness: () => agent("Review correctness."),
  security: () => agent("Review security."),
  tests: () => agent("Review test coverage."),
});

return agent(prompt("Prioritize:\n{reviews}", { reviews }));
```

Supported workflow globals include `agent`, `parallel`, `pipeline`, `prompt`,
`log`, and `reviewLoop`. Per-agent options include `model`, `sandbox`, `approvalPolicy`,
`reasoningEffort`, `outputSchema`, `retries`, `timeoutMs`, and `label`.

When one specialist should retain its Codex transcript across several turns,
create a named persistent handle:

```js
const reviewer = agent.create({ name: "reviewer", model: "gpt-model-a" });
const findings = await reviewer.send("Review the implementation.");
return reviewer.send(prompt("Verify these fixes:\n{findings}", { findings }));
```

Handle turns use stable operation keys and resume the previous Codex thread.
Completed turns are replayed from persisted state without contacting the model.

### Review loops

```js
return reviewLoop({ task: args.task, maxIterations: 3, sharedReviewer: true });
```

The same developer handles every iteration. The read-only reviewer starts a
fresh session on each round by default. Set `sharedReviewer: true` to keep its
transcript across rounds. The loop returns `{ pass, iterations, devResult, review }`
when the review passes or the iteration limit is reached (five by default).

#### Claude reviewers

Available API IDs: `claude-opus-5-6`, `claude-sonnet-5-6`, `claude-haiku-5-5`, `claude-fable-5-2`, `claude-opus-5-5`. Availability and billing depend on the account.
Open **Impostazioni → Modelli → Anthropic → API** in Extensible Workflows to save or switch the global
credential profile. An empty field activates an existing profile. The default
uses the legacy account for Opus 5.5. macOS may request Keychain access
when the helper changes. An explicit `ANTHROPIC_API_KEY` overrides either store
for that process. Use this environment variable for non-macOS hosts.
Keys never belong in the repository or workflow inputs.

```js
return reviewLoop({ task: args.task, reviewerModel: "claude-sonnet-5-6", maxIterations: 3 });
```

For guided workflows, select a model on an individual review task.
Use `agent("Review the pending changes", { model: "claude-opus-5-6" })`
for a standalone scripted review.

In reviewLoop the developer still runs in Codex. The plugin sends the review prompt, Git
status and requested diffs or file excerpts to Anthropic's Messages API using
the configured key. Claude can inspect the checkout through read-only tools.
Running tests and editing files are developer-agent tasks. With
`sharedReviewer: true`, the plugin supplies Claude with earlier review results
alongside the current checkout context. Completed reviews replay from workflow
state during resume or retry.

### Git worktrees

Set `worktree: true` on either launch tool to run all agents in one dedicated
Git worktree checked out at the launch repository's committed `HEAD`. Use the
original `cwd` for status, wait, resume, and retry. Status and wait report the
worktree path as `worktreeDirectory`. Resume and retry reuse the same worktree
and completed agent results.

The optional `worktreeSetup` array runs trusted shell commands in order inside
the new worktree before any agent starts. It requires the Codex CLI workspace
sandbox with managed permissions and `/bin/sh` on macOS or Linux. Commands
receive `CODEX_WORKFLOWS_WORKTREE_PATH` and `CODEX_WORKFLOWS_SOURCE_ROOT`, with
a ten-minute timeout per command. A failed setup removes the incomplete checkout
and records `WORKTREE_FAILED`. The plugin keeps ready worktrees for inspection
and recovery, including when terminal-run retention is enabled. After preserving
the changes you need, remove the worktree with `git worktree remove <path>`.

## MCP tools

The plugin exposes eight local MCP tools:

- `workflow_run`: run a trusted inline script or reviewed `scriptPath`.
- `workflow_run_guided`: run a declarative workflow with per-agent models.
- `workflow_status`: inspect persisted state and the agent summary.
- `workflow_events`: read explicitly enabled progress events from a cursor.
- `workflow_wait`: wait compactly for terminal state without progress output.
- `workflow_resume`: resume an interrupted run and reuse completed calls.
- `workflow_retry`: create a child run from a failed run while preserving
  lineage and reusing completed calls.
- `workflow_stop`: stop a run active in the current MCP server and terminate
  its running Codex child processes.

Codex agents launch non-interactive sessions, and named handle turns resume
their prior session. Legacy Claude reviews use the Anthropic API. Runs are stored in
`<cwd>/.codex/workflow-runs/<runId>/`.

## Quiet execution and progress

Background execution defaults to true. Use `workflow_wait` with a wait below
the MCP host timeout; the bundled skills use 50-second waits and do not narrate
unchanged heartbeats.

Progress narration is deliberately opt-in. `background: true` does not imply
permission to consume tokens with periodic updates. `workflow_events` is
available only when the run was explicitly started or resumed with
`progressUpdates: true`.

Events report operational state and outcomes, not hidden model reasoning.

## Upstream relationship

The comparison below is based on upstream `v6.4.0` at commit
`a8c3e7384031316e14fa38a633d78a607023e9b5`, reviewed on 2026-12-13. Consult
the [upstream repository](https://github.com/vekexasia/pi-extensible-workflows)
and its [changelog](https://github.com/vekexasia/pi-extensible-workflows/blob/main/CHANGELOG.md)
for later changes.

### Concepts adapted from the original project

- Deterministic named `parallel` and `pipeline` composition.
- Agent orchestration with structured outputs.
- Stable persisted operation keys and reusable completed results.
- Durable run state, background execution, status inspection, and recovery.
- Retry concepts, bounded concurrency, agent timeouts, and terminal-run
  retention.
- Persistent named agent handles whose turns retain one transcript.
- Call-order admission under bounded concurrency and cancellation of running
  agent work when a workflow is stopped or fails.
- Trusted workflow scripts and JSON-compatible final results.
- Review loops with persistent developers and optional persistent reviewers.
- One Git worktree per run lineage with one-time setup.

### Pi-specific capabilities not implemented in this Codex adaptation

These features depend on Pi extension APIs, Pi session ownership, Pi's model and
resource registries, or Pi's TUI. They have not been simulated with incomplete
substitutes:

- Pi's `/workflow` command, startup recovery picker, navigator, inline workflow
  widget, confirmation dialogs, and interactive checkpoints.
- Trajectory's browser UI, Gantt timeline, transcript and tool inspection,
  steering controls, and Pi session publisher lifecycle.
- Herdr panes and live Pi-session handoff.
- Pi role files, model aliases, extension and skill selectors, tool resource
  policies, setup hooks, and `contextFiles` resolution.
- Registered workflow functions such as `defineWorkflowFunction` and nested
  catalog invocation.
- Pi-owned named worktrees and worktree cleanup actions.
- Aggregate token and cost budgets, accounting summaries, budget-exhaustion
  dialogs, and provider-specific recovery state.
- Durable standalone `subagents_*` tools, including live steer, stop, retry,
  session handoff, and the `/subagents` TUI.
- The `piewf` CLI, `piewf doctor`, Pi package discovery, and Pi release UI.

Some of these capabilities may be added later only if Codex exposes an
equivalent stable interface with compatible safety and persistence semantics.

### Codex-specific additions beyond the original project

- Installable Codex plugin packaging with `.codex-plugin/plugin.json` and a
  local stdio MCP server.
- Separate `codex exec --json` child sessions instead of Pi's in-process agent
  runtime.
- `workflow_run_guided`, a declarative launcher that requires no JavaScript.
- `codex-workflow-wizard`, a conversational setup flow for goals, progress
  visibility, agent roles, and model selection per subagent and synthesis.
- Explicit `progressUpdates` consent and compact `workflow_wait` calls designed
  to control conversation-token usage and remain below the MCP host timeout.
- Codex CLI sandbox, approval-policy, reasoning-effort, and output-schema
  mapping for every agent.
- Codex bundled-Node `PATH` propagation so child agents can run project package
  managers even when the system shell has no global Node.js installation.
- `CODEX_BIN` and `CODEX_WORKFLOWS_NODE` overrides for desktop and local setups.

## Runtime requirements

- Codex CLI available as `codex`, or its path supplied through `CODEX_BIN`.
- Node.js 22.19 or newer.
- A writable project directory for persisted workflow runs.

## Development and validation

Use Node.js 22.19+ for the engine tests. The macOS build also requires Xcode
with Swift and the macOS SDK. From the repository root, run the commands
for the steps you need.

```sh
npm test
./Workflow.command --build-only
./Workflow.command "$PWD"
./scripts/package-mac.sh
```

The build produces `desktop/Extensible Workflows.app`. Packaging writes
`dist/Extensible-Workflows-0.9.9-arm64.zip`. Rebuild after changing embedded engine files.
The npm package is private to prevent accidental npm publication.

See [HANDOFF.md](HANDOFF.md) for the current checkpoint, validation and
distribution limits, and [CHANGELOG.md](CHANGELOG.md) for version history.

## License and attribution

This project is distributed under the MIT License, matching the license
declared by the original Pi project. See [LICENSE](LICENSE).

The original project is maintained by Andrea "vekexasia" Baccega:
[github.com/vekexasia/pi-extensible-workflows](https://github.com/vekexasia/pi-extensible-workflows).
See [NOTICE.md](NOTICE.md) for the full attribution statement.
