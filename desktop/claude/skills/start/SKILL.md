---
name: start
description: Configure and run a Workflow review in the current Git project from Claude Code.
disable-model-invocation: true
---

Use the workflow MCP server and the absolute project directory as cwd.
Identify the goal, propose independent read-only tasks with id, label, prompt
and engine, and confirm the plan. Default to claude (Claude Code) and set
engine explicitly on each task and synthesis. Use codex for Codex CLI.
Only use anthropic or openai for explicitly approved billed API access with
an exact model ID. Never ask for a secret in chat. Explain any transfer of
code and reports between providers. Use sandbox read-only, synthesis false
or a configured synthesis, and background true in workflow_run_guided.
Keep progressUpdates false unless the user opts in. Use workflow_wait with
waitMs 30000 and repeat until terminal. Report failed agents accurately.
Use workflow_retry on request. Only include a CLI executor after explicit
write approval. A verifier is read-only. Never invoke Workflow recursively.
