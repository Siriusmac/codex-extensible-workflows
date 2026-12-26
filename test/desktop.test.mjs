import test from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";

async function simulate(t, stop) {
  const cwd = await mkdtemp(join(tmpdir(), "workflow-ui-"));
  t.after(() => rm(cwd, { force: true, recursive: true }));
  const mock = join(cwd, "codex.mjs");
  await writeFile(mock, `#!${process.execPath}
import { writeFile } from "node:fs/promises";
const args = process.argv.slice(2);
await new Promise(r=>setTimeout(r,${stop ? 5000 : 30}));
console.log(JSON.stringify({type:"turn.completed",usage:{input_tokens:123,cached_input_tokens:55,output_tokens:7}}));
await writeFile(args[args.indexOf("-o")+1],args[args.indexOf("-s")+1]+":"+args[args.indexOf("-m")+1]);
`, {mode:0o755});
  const child = spawn(process.execPath,[fileURLToPath(new URL("../desktop/bridge.mjs",import.meta.url))], {
    cwd, env:{ ...process.env, CODEX_BIN:mock },
  });
  t.after(() => { if (child.exitCode === null) child.kill(); });
  const a = {label:"Same", prompt:"Check",model:"model-a"};
  const events = [];
  const stream = createInterface({input:child.stdout});
  child.stdin.write(JSON.stringify({
    name:"Smoke", goal:"Test", tasks:[a,{...a,model:"model-b"}], summary:a,
    concurrency:1, write:true, report:!stop,
  })+"\n");
  for await (const line of stream) {
    const event = JSON.parse(line);
    events.push(event);
    if (stop && event.index === 0 && event.state === "running") child.stdin.write("stop\n");
  }
  const state = JSON.parse(await readFile(join(events[0].directory,"state.json"),"utf8"));
  assert.equal(state.progressUpdates,!stop);
  assert.equal(state.state,events.at(-1).state);
  return events;
}
test("desktop tracks actual execution, FIFO, role-specific models and read-only synthesis", {timeout:10000}, async t=>{
  const events = await simulate(t,false);
  assert.equal(events.at(-1).state,"completed");
  assert.deepEqual(events.filter(e=>e.usage).map(e=>[e.index,e.usage.input,e.usage.output,e.usage.cached,e.usage.priced]),
    [[0,123,7,55,0],[1,123,7,55,0],[2,123,7,55,0]]);
  assert.deepEqual(events.slice(1,-1).filter(e=>e.state!=="usage").map(e=>[e.index,e.state,e.text]),[
    [0,"running",undefined],[0,"completed","read-only:model-a"],
    [1,"running",undefined],[1,"completed","read-only:model-b"],
    [2,"running",undefined],[2,"completed","read-only:model-a"],
  ]);
});
test("desktop cancellation never starts a queued agent", {timeout:10000}, async t=>{
  const events = await simulate(t,true);
  assert.equal(events.at(-1).state,"stopped");
  assert.deepEqual(events.filter(e=>e.state==="running" && e.index!=null).map(e=>e.index),[0]);
});
