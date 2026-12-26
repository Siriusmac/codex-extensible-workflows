import { createInterface } from "node:readline";
import { runGuidedWorkflow, retryWorkflow } from "../server.mjs";

// A private pipe per window. Never accept scripts or retry paths from the project.
const controller = new AbortController();
const input = createInterface({ input: process.stdin });
const send = data => process.stdout.write(JSON.stringify(data) + "\n");
const stop = () => controller.abort(new Error("Interrotto dalla finestra del workflow"));
process.on("SIGTERM", stop);
process.on("SIGINT", stop);
process.stdout.on("error", stop);
input.on("close", stop);
let form, approve, failed, busy = false;

async function execute(snapshot) {
  busy = true;
  failed = null;
  try {
    const task = ({label, prompt, model, engine}, i) => ({
      id: "a" + i, label, prompt, model, engine, sandbox:"read-only",
    });
    const tasks = form.tasks.map(task);
    const synthesis = form.summary ? task(form.summary, -1) : false;
    const executor = form.executor && task(form.executor, -2);
    const verifier = form.verifier && task(form.verifier, -3);
    const lifecycle = {
      signal: controller.signal,
      failedSnapshot: snapshot,
      onFailure(state) { failed = state; },
      onStarted: info => send({ state:"running", directory:info.runDirectory }),
      beforeWrite(key, cwd) {
        if (!executor) throw new Error("Nessun esecutore autorizzato");
        send({ state:"approval", text:cwd });
        return new Promise((resolve, reject) => {
          const abort = () => reject(controller.signal.reason);
          controller.signal.addEventListener("abort", abort, {once:true});
          approve = () => {
            controller.signal.removeEventListener("abort", abort);
            approve = null;
            resolve();
          };
        });
      },
      onAgent(key, state, value) {
        const index = key.startsWith("agent/") ? tasks.length + Number(key.slice(6)) - 1
          : tasks.findIndex(t => key === "parallel/guided/" + t.id + "/agent/1");
        if (index >= 0) send({ index, state, text: value === undefined ? undefined : String(value) });
      },
    };
    const run = snapshot ? await retryWorkflow({cwd:process.cwd(),runId:snapshot.id}, lifecycle)
      : await runGuidedWorkflow({
          cwd:process.cwd(), name:form.name, goal:form.goal, tasks, synthesis, executor, verifier,
          progressUpdates:form.report === true, concurrency:form.concurrency,
          sandbox:"read-only", approvalPolicy:"never", worktree:form.worktree === true,
        }, false, lifecycle);
    send({ state:run.state, directory:run.runDirectory, worktree:run.worktreeDirectory });
  } catch (error) {
    send({state:controller.signal.aborted ? "stopped" : "failed", text:error.message,
      directory:error.runDirectory, worktree:failed?.worktreeDirectory, retryable:!!failed});
  } finally {
    busy = false;
    if (!failed || controller.signal.aborted) {
      input.close();
      process.stdin.destroy();
    }
  }
}
input.on("line", line => {
  if (!form) {
    try { form = JSON.parse(line); } catch { send({state:"failed",text:"Configurazione non valida"}); input.close(); return; }
    void execute();
  } else if (line === "stop") stop();
  else if (line === "approve") approve?.();
  else if (line === "retry" && !busy && failed) void execute(failed);
});
