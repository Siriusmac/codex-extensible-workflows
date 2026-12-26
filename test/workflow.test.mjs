import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { access, chmod, mkdtemp, mkdir, readFile, realpath, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { retryWorkflow, runGuidedWorkflow, runWorkflow, startWorkflow, workflowEvents, workflowStatus, workflowStop, workflowWait } from "../server.mjs";

test("reviewLoop replays its turns and only resumes the reviewer when requested", async (t) => {
  const cwd = await mkdtemp(join(tmpdir(), "codex-review-loop-"));
  t.after(() => rm(cwd, { force: true, recursive: true }));
  const mock = join(cwd, "codex.mjs");
  const calls = join(cwd, "calls.jsonl");
  await writeFile(mock, `#!${process.execPath}
import { appendFile, readFile, writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const path = ${JSON.stringify(calls)};
const lines = await readFile(path, "utf8").catch(() => "");
const reviewer = args.includes("--output-schema");
const resumed = args.includes("resume");
const thread = resumed ? args.at(-2) : "thread-" + lines.split("\\n").length;
const pass = lines.includes('"reviewer":true');
await appendFile(path, JSON.stringify({ reviewer, resumed, thread, readOnly: args.includes("read-only") }) + "\\n");
await writeFile(args[args.indexOf("-o") + 1], reviewer ? JSON.stringify({ pass, findings: pass ? [] : ["Add validation"] }) : "Developer summary");
console.log(JSON.stringify({ type: "thread.started", thread_id: thread }));
`, { mode: 0o755 });
  const previous = process.env.CODEX_BIN;
  process.env.CODEX_BIN = mock;
  t.after(() => {
    if (previous === undefined) delete process.env.CODEX_BIN;
    else process.env.CODEX_BIN = previous;
  });
  for (const sharedReviewer of [false, true]) {
    await writeFile(calls, "");
    const runId = sharedReviewer ? "shared" : "fresh";
    const result = await runWorkflow({
      cwd, runId, name: runId, args: { sharedReviewer },
      script: 'return reviewLoop({ task: "Implement validation", ...args });',
    });
    assert.equal(result.result.pass, true);
    assert.equal(result.result.iterations, 2);
    const before = await readFile(calls, "utf8");
    const [developer, reviewer, secondDeveloper, secondReviewer] = before.trim().split("\n").map(JSON.parse);
    assert.equal(secondDeveloper.thread, developer.thread);
    assert.equal(secondDeveloper.resumed, true);
    assert.equal(reviewer.readOnly, true);
    assert.equal(secondReviewer.readOnly, true);
    assert.equal(secondReviewer.resumed, sharedReviewer);
    assert.equal(secondReviewer.thread === reviewer.thread, sharedReviewer);
    const resumed = await runWorkflow({ cwd, runId }, true);
    assert.deepEqual(resumed.result, result.result);
    assert.equal(await readFile(calls, "utf8"), before);
  }
});

test("worktree setup runs in order, survives retry, and cleans up on setup failure", async (t) => {
  const directory = await mkdtemp(join(tmpdir(), "codex-worktree-"));
  t.after(() => rm(directory, { force: true, recursive: true }));
  const cwd = await realpath(directory);
  const git = (...args) => execFileSync("git", args, { cwd, stdio: ["ignore", "pipe", "pipe"] }).toString();
  git("init");
  await writeFile(join(cwd, "input.txt"), "committed");
  git("add", "input.txt");
  git("-c", "user.name=Workflow Test", "-c", "user.email=workflow@example.invalid",
    "-c", "core.hooksPath=/dev/null", "commit", "-m", "Fixture");
  await writeFile(join(cwd, "input.txt"), "local change");

  const mock = join(cwd, "codex.mjs");
  await writeFile(mock, `#!${process.execPath}
import { spawnSync } from "node:child_process";
import { appendFile, readFile, writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
if (args[0] === "sandbox") {
  if (!args.includes(":workspace") || !args.includes("--include-managed-config")) process.exit(2);
  if (process.cwd() !== process.env.CODEX_WORKFLOWS_WORKTREE_PATH) process.exit(3);
  const [command, ...shellArgs] = args.slice(args.indexOf("--") + 1);
  process.exit(spawnSync(command, shellArgs, { stdio: "inherit" }).status ?? 4);
}
const task = args.at(-1);
if (task === "write") {
  if (await readFile("input.txt", "utf8") !== "committed") process.exit(5);
  await appendFile("setup.txt", "-agent");
}
if (task === "verify") {
  const first = await writeFile("attempted", "", { flag: "wx" }).then(() => true, () => false);
  if (first) process.exit(6);
}
await writeFile(args[args.indexOf("-o") + 1], await readFile("setup.txt", "utf8"));
`, { mode: 0o755 });
  const previous = process.env.CODEX_BIN;
  process.env.CODEX_BIN = mock;
  t.after(() => {
    if (previous === undefined) delete process.env.CODEX_BIN;
    else process.env.CODEX_BIN = previous;
  });

  const source = { cwd, name: "worktree", runId: "root", worktree: true };
  await assert.rejects(runWorkflow({
    ...source,
    worktreeSetup: ["printf first >> setup.txt", "printf -- '-second' >> setup.txt"],
    script: 'await agent("write"); return agent("verify");',
  }), /failed \(6:/);
  const retried = await retryWorkflow({ cwd, runId: "root", newRunId: "retry" });
  assert.equal(retried.result, "first-second-agent");
  assert.equal(retried.worktreeDirectory, join(cwd, ".codex", "workflow-runs", "root", "worktree"));
  const resumed = await runWorkflow({ cwd, runId: "retry" }, true);
  assert.equal(resumed.result, retried.result);
  assert.equal(await readFile(join(cwd, "input.txt"), "utf8"), "local change");
  await assert.rejects(access(join(cwd, "setup.txt")), { code: "ENOENT" });

  await assert.rejects(runWorkflow({
    ...source, runId: "failed-setup", worktreeSetup: ["touch incomplete", "exit 7"], script: "return true;",
  }), /WORKTREE_FAILED: Setup exited with code 7/);
  const failed = await workflowStatus({ cwd, runId: "failed-setup" });
  await assert.rejects(access(failed.worktreeDirectory), { code: "ENOENT" });
  assert.doesNotMatch(git("worktree", "list", "--porcelain"), /failed-setup/);

  await startWorkflow({
    ...source, runId: "stop-setup", worktreeSetup: ["touch setup-running; sleep 40"], script: "return true;",
  });
  const stopping = await workflowStatus({ cwd, runId: "stop-setup" });
  const marker = join(stopping.worktreeDirectory, "setup-running");
  const deadline = Date.now() + 3000;
  while (Date.now() < deadline && !(await access(marker).then(() => true, () => false))) {
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
  await access(marker);
  await assert.rejects(runWorkflow({ cwd, runId: "stop-setup" }, true), /worktree is already in use/);
  assert.equal((await workflowStop({ cwd, runId: "stop-setup" })).state, "stopped");
  await assert.rejects(access(stopping.worktreeDirectory), { code: "ENOENT" });

  const guided = await runGuidedWorkflow({
    ...source, runId: "guided", goal: "Inspect the checkout", synthesis: false,
    tasks: [{ id: "inspect", prompt: "Read the setup file" }],
    worktreeSetup: ["printf guided > setup.txt"],
  });
  const completed = await workflowWait({ cwd, runId: guided.runId, waitMs: 2000 });
  assert.deepEqual(completed.result, { inspect: "guided" });
  assert.equal(await readFile(join(completed.worktreeDirectory, "setup.txt"), "utf8"), "guided");

  await runWorkflow({ cwd, name: "retention", script: "return true;", retention: { maxTerminalRuns: 0 } });
  await access(retried.worktreeDirectory);
  assert.equal((await workflowStatus({ cwd, runId: "root" })).state, "failed");
});

test("runs parallel agents and resumes from completed results", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  const calls = join(root, "calls.log");
  await writeFile(mock, `#!${process.execPath}
import { appendFile, writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const execIndex = args.indexOf("exec");
const approvalIndex = args.indexOf("-a");
if (execIndex < 0 || approvalIndex < 0 || approvalIndex > execIndex) {
  console.error("approval policy must be a global option before exec");
  process.exit(2);
}
const output = args[args.indexOf("-o") + 1];
const prompt = args.at(-1);
if (prompt === "slow") await new Promise((resolve) => setTimeout(resolve, 250));
await appendFile(${JSON.stringify(calls)}, prompt + "\\n");
await writeFile(output, "answer:" + prompt);
console.log(JSON.stringify({ type: "thread.started", thread_id: "thread-" + prompt }));
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  const script = `
const findings = await parallel("review", {
  one: () => agent("one"),
  two: () => agent("two"),
});
return prompt("{findings}", { findings });
`;
  const first = await runWorkflow({ name: "test", cwd: root, runId: "stable", script, concurrency: 2 });
  assert.equal(first.state, "completed");
  assert.match(first.result, /answer:one/);
  assert.match(first.result, /answer:two/);

  const resumed = await runWorkflow({ cwd: root, runId: "stable" }, true);
  assert.deepEqual(resumed.result, first.result);
  const callLines = (await readFile(calls, "utf8")).trim().split("\n");
  assert.deepEqual(callLines.sort(), ["one", "two"]);

  const status = await workflowStatus({ cwd: root, runId: "stable" });
  assert.equal(status.state, "completed");
  assert.equal(Object.keys(status.operations).length, 2);
});

test("runs in background and exposes incremental progress events", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-background-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  await writeFile(mock, `#!${process.execPath}
import { writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const output = args[args.indexOf("-o") + 1];
const prompt = args.at(-1);
await new Promise((resolve) => setTimeout(resolve, 250));
await writeFile(output, "answer:" + prompt);
console.log(JSON.stringify({ type: "thread.started", thread_id: "thread-" + prompt }));
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  const startedAt = Date.now();
  const started = await startWorkflow({
    name: "background-test",
    cwd: root,
    runId: "background",
    progressUpdates: true,
    script: `return agent("slow", { label: "Controllo privacy" });`,
  });
  assert.equal(started.state, "running");
  assert.equal(started.background, true);
  assert.ok(Date.now() - startedAt < 200);

  const initial = await workflowEvents({ cwd: root, runId: "background", cursor: 0 });
  assert.ok(initial.events.some((event) => event.type === "workflow.started"));

  let cursor = initial.nextCursor;
  let finalEvents = initial;
  const allEvents = [...initial.events];
  while (finalEvents.state === "running") {
    finalEvents = await workflowEvents({ cwd: root, runId: "background", cursor, waitMs: 1000 });
    cursor = finalEvents.nextCursor;
    allEvents.push(...finalEvents.events);
  }
  assert.equal(finalEvents.state, "completed");
  assert.ok(allEvents.some((event) => event.type === "agent.started" && event.label === "Controllo privacy"));
  assert.ok(allEvents.some((event) => event.type === "workflow.completed"));

  const status = await workflowStatus({ cwd: root, runId: "background" });
  assert.equal(status.progress.agents.completed, 1);
  assert.equal(status.operations["agent/1"].label, "Controllo privacy");
});

test("keeps progress events disabled unless explicitly enabled", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-quiet-test-"));
  const result = await runWorkflow({
    name: "quiet-test",
    cwd: root,
    runId: "quiet",
    script: `await log("internal event"); return "done";`,
  });
  assert.equal(result.state, "completed");

  const status = await workflowStatus({ cwd: root, runId: "quiet" });
  assert.equal(status.progressUpdates, false);
  await assert.rejects(
    workflowEvents({ cwd: root, runId: "quiet", cursor: 0 }),
    /Progress updates are disabled/,
  );
});

test("waits for a quiet background run without returning progress events", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-wait-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  await writeFile(mock, `#!${process.execPath}
import { writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const output = args[args.indexOf("-o") + 1];
await new Promise((resolve) => setTimeout(resolve, 250));
await writeFile(output, "quiet result");
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  const started = await startWorkflow({
    name: "quiet-wait-test",
    cwd: root,
    runId: "quiet-wait",
    progressUpdates: false,
    script: `return agent("quiet agent");`,
  });
  assert.equal(started.state, "running");

  const heartbeat = await workflowWait({ cwd: root, runId: "quiet-wait", waitMs: 1 });
  assert.equal(heartbeat.terminal, false);
  assert.equal("progress" in heartbeat, false);
  assert.equal("events" in heartbeat, false);

  const terminal = await workflowWait({ cwd: root, runId: "quiet-wait", waitMs: 1000 });
  assert.equal(terminal.state, "completed");
  assert.equal(terminal.terminal, true);
  assert.equal(terminal.result, "quiet result");
});

test("adds the workflow Node runtime to the child agent PATH", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-path-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  await writeFile(mock, `#!${process.execPath}
import { spawnSync } from "node:child_process";
import { writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const nodeCheck = spawnSync("node", ["--version"], { encoding: "utf8" });
if (nodeCheck.status !== 0) {
  console.error(nodeCheck.error?.message ?? nodeCheck.stderr ?? "node unavailable");
  process.exit(3);
}
const output = args[args.indexOf("-o") + 1];
await writeFile(output, nodeCheck.stdout.trim());
`, "utf8");
  await chmod(mock, 0o755);

  const previousCodexBin = process.env.CODEX_BIN;
  const previousPath = process.env.PATH;
  process.env.CODEX_BIN = mock;
  process.env.PATH = "/usr/bin:/bin";
  try {
    const result = await runWorkflow({
      name: "path-test",
      cwd: root,
      script: `return agent("validate runtime");`,
    });
    assert.equal(result.state, "completed");
    assert.match(result.result, /^v\d+\./);
  } finally {
    if (previousCodexBin === undefined) delete process.env.CODEX_BIN;
    else process.env.CODEX_BIN = previousCodexBin;
    if (previousPath === undefined) delete process.env.PATH;
    else process.env.PATH = previousPath;
  }
});

test("validates prompt placeholders", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-test-"));
  await assert.rejects(
    runWorkflow({
      name: "bad-prompt",
      cwd: root,
      script: `return prompt("{present}", { present: "yes", unused: "no" });`,
    }),
    /Unused prompt value/,
  );
});

test("retries a failed agent up to its configured limit", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-agent-retry-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  const marker = join(root, "attempt.marker");
  await writeFile(mock, `#!${process.execPath}
import { access, writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const output = args[args.indexOf("-o") + 1];
try { await access(${JSON.stringify(marker)}); }
catch { await writeFile(${JSON.stringify(marker)}, "failed once"); process.exit(7); }
await writeFile(output, "recovered");
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  const result = await runWorkflow({
    name: "agent-retry",
    cwd: root,
    script: `return agent("flaky", { retries: 1 });`,
  });
  assert.equal(result.result, "recovered");
  const status = await workflowStatus({ cwd: root, runId: result.runId });
  assert.equal(status.operations["agent/1"].attempts, 2);
});

test("retries a failed workflow as a new lineage run and reuses completed operations", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-lineage-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  const calls = join(root, "calls.log");
  const failedOnce = join(root, "failed-once.marker");
  await writeFile(mock, `#!${process.execPath}
import { access, appendFile, writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const output = args[args.indexOf("-o") + 1];
const prompt = args.at(-1);
await appendFile(${JSON.stringify(calls)}, prompt + "\\n");
if (prompt === "bad") {
  try { await access(${JSON.stringify(failedOnce)}); }
  catch { await writeFile(${JSON.stringify(failedOnce)}, "failed once"); process.exit(8); }
}
await writeFile(output, "answer:" + prompt);
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  const script = `
const values = await parallel("work", {
  good: () => agent("good"),
  bad: () => agent("bad"),
});
return values;
`;
  await assert.rejects(runWorkflow({ name: "lineage", cwd: root, runId: "source", script }));
  const retried = await retryWorkflow({ cwd: root, runId: "source", newRunId: "child", expectedState: "failed" });
  assert.equal(retried.state, "completed");
  const child = await workflowStatus({ cwd: root, runId: "child" });
  assert.equal(child.parentRunId, "source");
  assert.equal(child.retry.lineageRootRunId, "source");
  const callLines = (await readFile(calls, "utf8")).trim().split("\n").sort();
  assert.deepEqual(callLines, ["bad", "bad", "good"]);
});

test("applies opt-in retention only to terminal workflow runs", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-retention-test-"));
  for (const runId of ["one", "two"]) {
    await runWorkflow({ name: runId, cwd: root, runId, script: `return ${JSON.stringify(runId)};` });
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
  await runWorkflow({
    name: "three",
    cwd: root,
    runId: "three",
    script: `return "three";`,
    retention: { maxTerminalRuns: 1 },
  });
  await assert.rejects(workflowStatus({ cwd: root, runId: "one" }), /ENOENT/);
  assert.equal((await workflowStatus({ cwd: root, runId: "two" })).state, "completed");
  assert.equal((await workflowStatus({ cwd: root, runId: "three" })).state, "completed");
});

test("enforces agent timeouts and expected-state recovery guards", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-guards-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  await writeFile(mock, `#!${process.execPath}
import { writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const output = args[args.indexOf("-o") + 1];
await new Promise((resolve) => setTimeout(resolve, 250));
await writeFile(output, "late");
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  await assert.rejects(
    runWorkflow({ name: "timeout", cwd: root, runId: "timeout", script: `return agent("slow", { timeoutMs: 10 });` }),
    /timed out after 10ms/,
  );
  const completed = await runWorkflow({ name: "completed", cwd: root, runId: "completed", script: `return "done";` });
  await assert.rejects(
    runWorkflow({ cwd: root, runId: completed.runId, expectedState: "failed" }, true),
    /is completed, expected failed/,
  );
  assert.equal((await workflowStatus({ cwd: root, runId: completed.runId })).state, "completed");
});

test("runs a declarative guided workflow with a different model per agent", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-guided-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  const calls = join(root, "guided-calls.log");
  await writeFile(mock, `#!${process.execPath}
import { appendFile, writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const output = args[args.indexOf("-o") + 1];
const prompt = args.at(-1);
const modelIndex = args.indexOf("-m");
const model = modelIndex < 0 ? null : args[modelIndex + 1];
await appendFile(${JSON.stringify(calls)}, JSON.stringify({ model, prompt }) + "\\n");
await writeFile(output, "answer:" + model);
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  const result = await runGuidedWorkflow({
    name: "guided",
    goal: "Review the project",
    cwd: root,
    tasks: [
      { id: "code", label: "Code", prompt: "Review the code", model: "gpt-code" },
      { id: "tests", label: "Tests", prompt: "Review the tests", model: "gpt-tests" },
    ],
    synthesis: { prompt: "Summarize", model: "gpt-summary" },
  }, false);
  assert.equal(result.state, "completed");
  assert.equal(result.result, "answer:gpt-summary");
  const entries = (await readFile(calls, "utf8")).trim().split("\n").map(JSON.parse);
  assert.deepEqual(entries.map(({ model }) => model).sort(), ["gpt-code", "gpt-summary", "gpt-tests"]);
  assert.ok(entries.some(({ prompt }) => prompt.includes("Workflow goal:\nReview the project")));
  assert.ok(entries.some(({ prompt }) => prompt.includes("Subagent results:")));
});

test("keeps a named agent transcript across deterministic handle turns", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-handle-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  const calls = join(root, "handle-calls.log");
  await writeFile(mock, `#!${process.execPath}
import { appendFile, writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const output = args[args.indexOf("-o") + 1];
const prompt = args.at(-1);
const resumeIndex = args.indexOf("resume");
const resumed = resumeIndex >= 0;
const threadId = resumed ? args.at(-2) : null;
await appendFile(${JSON.stringify(calls)}, JSON.stringify({ prompt, resumed, threadId }) + "\\n");
await writeFile(output, resumed ? "continued:" + prompt : "started:" + prompt);
console.log(JSON.stringify({ type: "thread.started", thread_id: "stable-thread" }));
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  const script = `
const reviewer = agent.create({ name: "reviewer", model: "gpt-review" });
const first = await reviewer.send("inspect");
return reviewer.send("refine " + first);
`;
  const first = await runWorkflow({ name: "handle", cwd: root, runId: "handle", script });
  assert.equal(first.result, "continued:refine started:inspect");
  const resumed = await runWorkflow({ cwd: root, runId: "handle" }, true);
  assert.equal(resumed.result, first.result);

  const entries = (await readFile(calls, "utf8")).trim().split("\n").map(JSON.parse);
  assert.deepEqual(entries, [
    { prompt: "inspect", resumed: false, threadId: null },
    { prompt: "refine started:inspect", resumed: true, threadId: "stable-thread" },
  ]);
  const status = await workflowStatus({ cwd: root, runId: "handle" });
  assert.equal(status.operations["agent/handle/reviewer/turn:1"].threadId, "stable-thread");
  assert.equal(status.operations["agent/handle/reviewer/turn:2"].threadId, "stable-thread");
});

test("admits concurrent agents in call order when concurrency is bounded", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-order-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  const calls = join(root, "order-calls.log");
  await writeFile(mock, `#!${process.execPath}
import { appendFile, writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
const output = args[args.indexOf("-o") + 1];
const prompt = args.at(-1);
await appendFile(${JSON.stringify(calls)}, prompt + "\\n");
await new Promise((resolve) => setTimeout(resolve, 20));
await writeFile(output, prompt);
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  await runWorkflow({
    name: "ordered",
    cwd: root,
    concurrency: 1,
    script: `return parallel("ordered", {
      first: () => agent("first"),
      second: () => agent("second"),
      third: () => agent("third"),
    });`,
  });
  assert.deepEqual((await readFile(calls, "utf8")).trim().split("\n"), ["first", "second", "third"]);
});

test("stops an active workflow and terminates its running agent", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-stop-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  const startedMarker = join(root, "started.marker");
  const stoppedMarker = join(root, "stopped.marker");
  await writeFile(mock, `#!${process.execPath}
import { writeFile } from "node:fs/promises";
process.on("SIGTERM", async () => {
  await writeFile(${JSON.stringify(stoppedMarker)}, "stopped");
  process.exit(0);
});
await writeFile(${JSON.stringify(startedMarker)}, "started");
await new Promise((resolve) => setTimeout(resolve, 10_000));
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  await startWorkflow({
    name: "stop",
    cwd: root,
    runId: "stop",
    script: `return agent("long running");`,
  });
  for (let attempt = 0; attempt < 100; attempt += 1) {
    try { await access(startedMarker); break; }
    catch { await new Promise((resolve) => setTimeout(resolve, 10)); }
  }
  await access(startedMarker);
  const stopped = await workflowStop({ cwd: root, runId: "stop", expectedState: "running" });
  assert.equal(stopped.state, "stopped");
  assert.equal(stopped.terminal, true);
  const terminal = await workflowWait({ cwd: root, runId: "stop", waitMs: 0 });
  assert.equal(terminal.state, "stopped");
  assert.equal(terminal.terminal, true);
  await access(stoppedMarker);
});

test("cancels outstanding agent work before persisting workflow failure", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-workflow-failure-cancel-test-"));
  await mkdir(join(root, ".git"));
  const mock = join(root, "mock-codex.mjs");
  await writeFile(mock, `#!${process.execPath}
await new Promise((resolve) => setTimeout(resolve, 10_000));
`, "utf8");
  await chmod(mock, 0o755);
  process.env.CODEX_BIN = mock;

  await assert.rejects(runWorkflow({
    name: "failure-cancel",
    cwd: root,
    runId: "failure-cancel",
    script: `void agent("dangling"); throw new Error("workflow boom");`,
  }), /workflow boom/);
  const status = await workflowStatus({ cwd: root, runId: "failure-cancel" });
  assert.equal(status.state, "failed");
  assert.equal(status.operations["agent/1"].state, "stopped");
});
