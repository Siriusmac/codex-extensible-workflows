import { isAnthropic } from "../anthropic-review.mjs";
import { createInterface } from "node:readline";
import { runGuidedWorkflow } from "../server.mjs";

// A private pipe per window. Accept only the declarative form, never scripts.
const controller = new AbortController();
const input = createInterface({ input: process.stdin });
const send = data => process.stdout.write(JSON.stringify(data) + "\n");
const stop = () => controller.abort(new Error("Interrotto dalla finestra del workflow"));
process.on("SIGTERM", stop);
process.on("SIGINT", stop);
process.stdout.on("error", stop);
input.on("close", stop);
let started = false;
input.on("line", async line => {
  if (started) {
    if (line === "stop") stop();
    return;
  }
  started = true;
  try {
    const form = JSON.parse(line);
    const task = ({label, prompt, model}, i) => ({ id: "a" + i, label, prompt, model,
      sandbox: form.write === true && i === 0 && !isAnthropic(model) ? "workspace-write" : "read-only" });
    const tasks = form.tasks.map(task);
    const synthesis = form.summary ? task(form.summary, -1) : false;
    const run = await runGuidedWorkflow({
      cwd: process.cwd(), name: form.name, goal: form.goal, tasks, synthesis,
      progressUpdates: form.report === true, concurrency: form.concurrency,
      sandbox: "read-only", approvalPolicy: "never", worktree: form.worktree === true,
    }, false, {
      signal: controller.signal,
      onStarted: info => send({ state: "running", directory: info.runDirectory }),
      onAgent(key, state, value) {
        const index = key === "agent/1" ? tasks.length : tasks.findIndex(t => key === "parallel/guided/" + t.id + "/agent/1");
        if (index >= 0) send({ index, state, text: value === undefined ? undefined : String(value) });
      },
    });
    send({ state: run.state, directory: run.runDirectory, worktree: run.worktreeDirectory });
  } catch (error) {
    send({ state: controller.signal.aborted ? "stopped" : "failed", text: error.message, directory: error.runDirectory });
  } finally {
    input.close();
    process.stdin.destroy();
  }
});
