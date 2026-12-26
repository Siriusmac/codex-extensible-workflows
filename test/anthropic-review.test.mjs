import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtemp, mkdir, rm, symlink, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { runGuidedWorkflow, runWorkflow } from "../server.mjs";

test("guided code review and reviewLoop use Anthropic with read-only Git tools and replay", async (t) => {
  const root = await mkdtemp(join(tmpdir(), "codex-opus-review-"));
  t.after(() => rm(root, { force: true, recursive: true }));
  const cwd = join(root, "repo");
  await mkdir(cwd);
  const git = (...args) => execFileSync("git", args, { cwd, stdio: "pipe" });
  git("init");
  await writeFile(join(cwd, "app.js"), "export const total = 3;\n");
  await writeFile(join(cwd, "notes.txt"), "Untracked review context");
  await writeFile(join(root, "private.txt"), "outside the repository");
  await symlink(join(root, "private.txt"), join(cwd, "link.txt"));
  git("add", "app.js", "link.txt");
  const mock = join(root, "codex.mjs");
  await writeFile(mock, `#!${process.execPath}
import { writeFile } from "node:fs/promises";
if (process.env.ANTHROPIC_API_KEY) process.exit(20);
const args = process.argv.slice(2);
await writeFile(args[args.indexOf("-o") + 1], "Developer report");
console.log(JSON.stringify({ type: "thread.started", thread_id: "developer" }));
`, { mode: 0o755 });

  const restore = { CODEX_BIN: process.env.CODEX_BIN, ANTHROPIC_API_KEY: process.env.ANTHROPIC_API_KEY };
  process.env.CODEX_BIN = mock;
  process.env.ANTHROPIC_API_KEY = "test-key";
  t.after(() => {
    for (const [name, value] of Object.entries(restore)) {
      if (value === undefined) delete process.env[name];
      else process.env[name] = value;
    }
  });

  const model = "claude-opus-5-5";
  let reviewRound = 0;
  const api = t.mock.method(globalThis, "fetch", async (url, request) => {
    assert.equal(url, "https://api.anthropic.com/v1/messages");
    assert.equal(request.headers["x-api-key"], "test-key");
    assert.equal(request.redirect, "error");
    const body = JSON.parse(request.body);
    assert.equal(body.model, model);
    const last = body.messages.at(-1).content;
    if (body.output_config) {
      assert.equal(body.output_config.format.type, "json_schema");
      assert.match(last, /Developer report/);
      reviewRound += 1;
      if (reviewRound === 2) assert.match(last, /Earlier review results/);
      const findings = reviewRound === 1 ? ["Check the calculation"] : [];
      return Response.json({
        stop_reason: "end_turn", content: [{ type: "text", text: JSON.stringify({ pass: reviewRound === 2, findings }) }],
      });
    }
    if (typeof last === "string") {
      assert.match(last, /app\.js/);
      assert.doesNotMatch(last, /workflow-runs/);
      return Response.json({
        stop_reason: "tool_use",
        content: [
          { type: "tool_use", id: "diff", name: "git_diff", input: { path: "app.js" } },
          { type: "tool_use", id: "notes", name: "read_file", input: { path: "notes.txt" } },
          { type: "tool_use", id: "outside", name: "read_file", input: { path: "../private.txt" } },
          { type: "tool_use", id: "link", name: "read_file", input: { path: "link.txt" } },
          { type: "tool_use", id: "list", name: "list_files", input: {} },
        ],
      });
    }
    assert.match(last[0].content, /\+export const total = 3;/);
    assert.equal(last[1].content, "Untracked review context");
    assert.equal(last[2].is_error, true);
    assert.equal(last[3].is_error, true);
    assert.match(last[4].content, /notes\.txt/);
    assert.doesNotMatch(last[4].content, /workflow-runs/);
    return Response.json({ stop_reason: "end_turn", content: [{ type: "text", text: "Review complete" }] });
  });
  const guided = await runGuidedWorkflow({
    cwd, name: "guided", goal: "Review the changes", synthesis: false,
    tasks: [{ id: "code", prompt: "Review app.js", model, sandbox: "read-only" }],
  }, false);
  assert.deepEqual(guided.result, { code: "Review complete" });
  const scripted = await runWorkflow({
    cwd, name: "loop", runId: "loop",
    script: `return reviewLoop({ task: "Check the calculation", reviewerModel: "${model}", sharedReviewer: true });`,
  });
  assert.equal(scripted.result.pass, true);
  assert.equal(scripted.result.iterations, 2);
  const calls = api.mock.callCount();
  const resumed = await runWorkflow({ cwd, runId: "loop" }, true);
  assert.deepEqual(resumed.result, scripted.result);
  assert.equal(api.mock.callCount(), calls);
});

test("every advertised Claude model reaches Anthropic and rejects write access", async t => {
  const {default: models} = await import("../anthropic-models.json", {with:{type:"json"}});
  const cwd = await mkdtemp(join(tmpdir(),"workflow-models-"));
  const old = process.env.ANTHROPIC_API_KEY;
  t.after(async () => {
    if (old === undefined) delete process.env.ANTHROPIC_API_KEY;
    else process.env.ANTHROPIC_API_KEY = old;
    await rm(cwd,{recursive:true,force:true});
  });
  execFileSync("git",["init","-q"],{cwd});
  process.env.ANTHROPIC_API_KEY = "fixture-only";
  const seen = [];
  t.mock.method(globalThis,"fetch",async (_,request)=>{
    seen.push(JSON.parse(request.body).model);
    return Response.json({stop_reason:"end_turn",content:[{type:"text",text:"OK"}]});
  });
  for (const {id:model} of models) {
    const run = sandbox => runGuidedWorkflow({cwd,name:"catalog",goal:"Test",synthesis:false,
      tasks:[{id:"check",model,prompt:"Check",sandbox}]},false);
    assert.deepEqual((await run("read-only")).result,{check:"OK"});
    await assert.rejects(run("workspace-write"),/read-only/);
  }
  assert.deepEqual(seen,models.map(m=>m.id));
});

test("empty Claude end_turn after 12 tools gets one metered text-only recovery",async t=>{
  const cwd = await mkdtemp(join(tmpdir(),"empty-review-"));
  const old = process.env.ANTHROPIC_API_KEY;
  t.after(async()=>{
    if(old===undefined) delete process.env.ANTHROPIC_API_KEY; else process.env.ANTHROPIC_API_KEY=old;
    await rm(cwd,{recursive:true,force:true});
  });
  execFileSync("git",["init","-q"],{cwd});
  process.env.ANTHROPIC_API_KEY="fixture";
  let calls=0, measured=0, recover=true;
  const usage={input_tokens:10,output_tokens:2};
  t.mock.method(globalThis,"fetch",async (_,request)=>{
    const body=JSON.parse(request.body);
    if(++calls<=12) return Response.json({usage,stop_reason:"tool_use",content:[{type:"tool_use",name:"list_files",id:"tool-"+calls,input:{}}]});
    assert.equal(body.tool_choice.type,"none");
    if(calls===14 && recover){
      assert.match(body.messages.at(-1).content,/final review/);
      return Response.json({usage,stop_reason:"end_turn",content:[{type:"text",text:"Summary"}]});
    }
    return Response.json({usage,stop_reason:"end_turn",content:[]});
  });
  const run=()=>runGuidedWorkflow({cwd,name:"empty",goal:"Test",synthesis:false,
    tasks:[{id:"check",model:"claude-opus-5-5",prompt:"check"}]},false,{onUsage:(_,delta)=>measured+=delta.input});
  assert.equal((await run()).result.check,"Summary");
  assert.equal(measured,140);
  calls=0; recover=false;
  await assert.rejects(run(),/senza testo/);
  assert.equal(calls,14);
});
