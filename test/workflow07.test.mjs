import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { mkdtemp, writeFile, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import { runGuidedWorkflow } from "../server.mjs";

async function fixture(t) {
  const cwd = await mkdtemp(join(tmpdir(),"workflow07-"));
  t.after(() => rm(cwd,{recursive:true,force:true}));
  execFileSync("git",["init","-q"],{cwd});
  return cwd;
}

test("OpenAI API uses Responses, with read-only tools and no provider fallback", async t => {
  const cwd = await fixture(t);
  const old = process.env.OPENAI_API_KEY;
  t.after(()=>{ if (old === undefined) delete process.env.OPENAI_API_KEY; else process.env.OPENAI_API_KEY=old; });
  process.env.OPENAI_API_KEY="fixture";
  await writeFile(join(cwd,"example.txt"),"abc");
  const api = t.mock.method(globalThis,"fetch", async (url,r) => {
    assert.equal(url,"https://api.openai.com/v1/responses");
    assert.equal(r.headers.authorization,"Bearer fixture");
    assert.equal(r.redirect,"error");
    const body = JSON.parse(r.body);
    assert.equal(body.store,false);
    assert.equal(body.model,"gpt-test");
    if (body.input.length === 1) return Response.json({status:"completed",usage:{input_tokens:10,output_tokens:1},output:[
      {type:"function_call",name:"read_file",call_id:"a",arguments:'{"path":"example.txt"}'},
      {type:"function_call",name:"read_file",call_id:"b",arguments:'{"path":"../outside"}'},
    ]});
    assert.equal(body.input.at(-2).output,"abc");
    assert.match(body.input.at(-1).output,/Cannot read/);
    return Response.json({status:"completed",usage:{input_tokens:15,output_tokens:2},output:[{type:"message",content:[{type:"output_text",text:"Done"}]}]});
  });
  const task = {id:"open",prompt:"check",engine:"openai",model:"gpt-test"};
  const cfg = {name:"Check",cwd,goal:"test",tasks:[task],synthesis:false};
  const counts=[];
  const run = await runGuidedWorkflow(cfg,false,{onUsage:(key,u)=>counts.push(u.input+u.output)});
  assert.deepEqual(counts,[11,17]);
  assert.deepEqual(run.result,{open:"Done"});
  await assert.rejects(runGuidedWorkflow({...cfg,executor:task},false),/Only CLI/);
  await assert.rejects(runGuidedWorkflow({...cfg,tasks:[{...task,engine:"bad"}]},false),/Unknown engine/);
  assert.equal(api.mock.callCount(),2);
});

for (const approve of [true,false]) test("Desktop retry and " + (approve ? "approve" : "cancel") + " Claude Code edits",{timeout:10000},async t=>{
  const cwd = await fixture(t);
  const mock = join(cwd,"cli.mjs");
  await writeFile(mock,`#!${process.execPath}
import { appendFileSync, writeFileSync, existsSync } from "node:fs";
const args=process.argv.slice(2);
if (process.env.OPENAI_API_KEY || process.env.ANTHROPIC_API_KEY) process.exit(3);
if (args.includes("-p")) {
  let text="";
  for await (const chunk of process.stdin) text+=chunk;
  if (!args.includes("--restricted") || !args.includes("--strict-mcp-config") || !args.includes("dontAsk")) process.exit(4);
  const writer=args.includes("Read,Glob,Grep,Edit,Write");
  if (writer && !text.includes("SUMMARY")) process.exit(5);
  appendFileSync("calls",writer?"W":"R");
  console.log(JSON.stringify({subtype:"success",usage:{input_tokens:20,output_tokens:2},total_cost_usd:0.01,result:writer?"CHANGES":"REVIEW"}));
} else {
  const model=args[args.indexOf("-m")+1];
  if (!args.includes("read-only")) process.exit(6);
  appendFileSync("calls",model[0]);
  console.log(JSON.stringify({type:"turn.completed",usage:{input_tokens:5,output_tokens:1}}));
  if(model==="broken" && !existsSync("once")) {writeFileSync("once","1");process.exit(1);}
  if(model==="verify" && !args.at(-1).includes("CHANGES")) process.exit(7);
  writeFileSync(args[args.indexOf("-o")+1],model==="summary"?"SUMMARY":"OK");
}
`,{mode:0o755});
  const child=spawn(process.execPath,[fileURLToPath(new URL("../desktop/bridge.mjs",import.meta.url))],{
    cwd,env:{...process.env,CODEX_BIN:mock,CLAUDE_BIN:mock,OPENAI_API_KEY:"fixture",ANTHROPIC_API_KEY:"fixture"},
  });
  t.after(()=>child.kill());
  const a={label:"agent",prompt:"check",model:"opus",engine:"claude"};
  const codex=model=>({...a,engine:"codex",model});
  child.stdin.write(JSON.stringify({name:"Test",goal:"Test",tasks:[a,codex("broken")],summary:codex("summary"),
    executor:a,verifier:codex("verify"),concurrency:1})+"\n");
  let terminal, retried=false;
  const meters = new Map();
  for await (const line of createInterface({input:child.stdout})) {
    const e=JSON.parse(line);
    if(e.usage) meters.set(e.index,e.usage);
    if(e.index!=null) continue;
    if(e.state==="failed") {
      assert.equal(retried,false,e.text);
      assert.equal(e.retryable,true);
      assert.equal(await readFile(join(cwd,"calls"),"utf8"),"Rb");
      retried=true;
      child.stdin.write("retry\n");
    }
    if(e.state==="approval") {
      assert.equal(await readFile(join(cwd,"calls"),"utf8"),"Rbbs");
      child.stdin.write(approve?"approve\n":"stop\n");
    }
    terminal=e;
  }
  assert.equal(meters.get(0).reported,1);
  assert.equal(meters.get(0).usd,0.01);
  assert.equal(meters.get(1).input,10);
  assert.equal(terminal.state,approve?"completed":"stopped");
  assert.equal(await readFile(join(cwd,"calls"),"utf8"),approve?"RbbsWv":"Rbbs");
});
