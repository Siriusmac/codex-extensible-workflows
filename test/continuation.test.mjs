import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { mkdtemp, writeFile, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";

const stage = model => ({label:model, prompt:"Check scope", engine:"codex", model});
const edit = {executor:stage("edit")};
const check = {verifier:stage("check")};
for (const [name,initial,requests,expected,worktree] of [
  ["two reviewers then edit and verify",{},[{...edit,...check}],["a","b","summary","edit","check"],true],
  ["review then edit then verify",{summary:null},[edit,check],["a","b","edit","check"]],
  ["verify before and after editing",check,[{...edit,...check}],["a","b","summary","check","edit","check"]],
  ["verify only after review",{},[check],["a","b","summary","check"]],
  ["verify after initial edit",edit,[check],["a","b","summary","edit","check"]],
  ["retry verification without repeating the writer",{},[{...edit,...check}],["a","b","summary","edit","check","check"]],
  ["decline changes",{},[edit],["a","b","summary"]],
]) test(name,{timeout:15000},async t=>{
  const cwd = await mkdtemp(join(tmpdir(),"follow-up-"));
  t.after(()=>rm(cwd,{recursive:true,force:true}));
  const git=(...args)=>execFileSync("git",args,{cwd,stdio:"ignore"});
  git("init","-q");
  git("-c","user.name=Test","-c","user.email=test@example.com","commit","--allow-empty","-m","fixture");
  const cli=join(cwd,"mock.mjs");
  await writeFile(cli,`#!${process.execPath}
import { appendFileSync,writeFileSync,existsSync } from "node:fs";
const args=process.argv.slice(2);
const model=args[args.indexOf("-m")+1];
appendFileSync(process.env.TEST_CALLS,JSON.stringify({model,cwd:process.cwd(),sandbox:args[args.indexOf("-s")+1],prompt:args.at(-1)})+"\\n");
if (model==="check" && process.env.FAIL_CHECK && !existsSync("once")) {
  writeFileSync("once","1");
  process.exit(1);
}
writeFileSync(args[args.indexOf("-o")+1],"result-"+model);
console.log(JSON.stringify({type:"turn.completed",usage:{input_tokens:10,output_tokens:1}}));
`,{mode:0o755});
  const calls=join(cwd,"calls");
  const child=spawn(process.execPath,[fileURLToPath(new URL("../desktop/bridge.mjs",import.meta.url))],{
    cwd,env:{...process.env,CODEX_BIN:cli,TEST_CALLS:calls,FAIL_CHECK:name.startsWith("retry")?"1":""}
  });
  t.after(()=>child.kill());
  const send=data=>child.stdin.write(JSON.stringify(data)+"\n");
  send({allowFollowUp:true,goal:"Fix only X",name:"Test",tasks:[stage("a"),stage("b")],summary:stage("summary"),concurrency:1,worktree,...initial});
  const usage=[], runs=[];
  let approvals=0,terminal;
  for await (const line of createInterface({input:child.stdout})) {
    const event=JSON.parse(line);
    if(event.usage) usage.push(event.index);
    if(event.index!=null) continue;
    terminal=event;
    if (event.state==="failed" && name.startsWith("retry")) {
      assert.equal(event.retryable,true);
      child.stdin.write("retry\n");
      continue;
    }
    assert.notEqual(event.state,"failed",event.text);
    if(event.state==="approval") {
      approvals++;
      assert.doesNotMatch(await readFile(calls,"utf8"),/"model":"edit"/);
      child.stdin.write(name==="decline changes"?"stop\n":"approve\n");
    }
    if(event.state==="completed") {
      runs.push(event.directory);
      if(!requests.length) { child.stdin.end(); continue; }
      assert.equal(event.followUp,true);
      // The completed report on disk must not override the private snapshot.
      await writeFile(join(event.directory,"result.json"),'"untrusted"');
      send({action:"continue",...requests.shift()});
    }
  }
  assert.equal(terminal.state,name==="decline changes"?"stopped":"completed");
  assert.equal(approvals,name==="verify only after review"?0:1);
  assert.equal(new Set(runs).size,runs.length);
  const items=(await readFile(calls,"utf8")).trim().split("\n").map(row=>JSON.parse(row));
  assert.deepEqual(items.map(i=>i.model),expected);
  if (name.startsWith("retry")) assert.deepEqual(usage,[0,1,2,3,4,4,4]);
  else assert.deepEqual(usage,expected.map((_,i)=>i));
  let edited=false;
  for(const item of items) {
    assert.equal(item.cwd,items[0].cwd);
    assert.equal(item.sandbox,item.model==="edit"?"workspace-write":"read-only");
    if(["check","edit"].includes(item.model)){
      assert.match(item.prompt,/result-a/);
      assert.match(item.prompt,/result-b/);
      assert.doesNotMatch(item.prompt,/untrusted/);
      if(edited) assert.match(item.prompt,/result-edit/);
    }
    edited ||= item.model==="edit";
  }
  if(worktree) assert.equal(items[0].cwd,terminal.worktree);
});

for (const mode of ["normal","worktree","missing report","invalid owner"]) {
  test("reopen a saved review in a new desktop process: "+mode,{timeout:15000},async t=>{
    const cwd = await mkdtemp(join(tmpdir(),"archive-"));
    t.after(()=>rm(cwd,{recursive:true,force:true}));
    const git=(...args)=>execFileSync("git",args,{cwd,stdio:"ignore"});
    git("init","-q");
    git("-c","user.name=Test","-c","user.email=test@example.com","commit","--allow-empty","-m","fixture");
    const cli=join(cwd,"mock.mjs");
    const calls=join(cwd,"calls");
    await writeFile(cli,`#!${process.execPath}
import { appendFileSync,writeFileSync } from "node:fs";
const args=process.argv.slice(2);
const model=args[args.indexOf("-m")+1];
appendFileSync(process.env.TEST_CALLS,JSON.stringify({model,cwd:process.cwd(),prompt:args.at(-1),token:process.env.GH_TOKEN})+"\\n");
writeFileSync(args[args.indexOf("-o")+1],"result-"+model);
`,{mode:0o755});
    const config={allowFollowUp:true,goal:"Local review",name:"Test",tasks:[stage("a")],summary:stage("summary"),worktree:mode==="worktree"};
    const run=async restore=>{
      const proc=spawn(process.execPath,[fileURLToPath(new URL("../desktop/bridge.mjs",import.meta.url))],{
        cwd,env:{...process.env,CODEX_BIN:cli,TEST_CALLS:calls,GH_TOKEN:"fixture"}
      });
      t.after(()=>proc.kill());
      const send=data=>proc.stdin.write(JSON.stringify(data)+"\n");
      send({...config,restore});
      let result,continued=false;
      for await (const line of createInterface({input:proc.stdout})) {
        const e=JSON.parse(line);
        if(e.index!=null) continue;
        if(e.state==="approval") {
          assert.equal((await readFile(calls,"utf8")).trim().split("\n").length,2);
          proc.stdin.write("approve\n");
        }
        if(e.state==="failed" || e.state==="completed") {
          result=e;
          if(restore && !continued && e.state==="completed") {
            continued=true;
            send({action:"continue",...edit,...check});
          } else proc.stdin.end();
        }
      }
      return result;
    };
    const first=await run();
    const file=join(first.directory,"state.json");
    const state=JSON.parse(await readFile(file,"utf8"));
    const reports=[state.operations["parallel/guided/a0/agent/1"].value,state.operations["agent/1"].value];
    await writeFile(file,JSON.stringify({...state,script:'throw new Error("untrusted script")'}));
    if(mode==="missing report") reports.pop();
    const next=await run({id:state.id,reports,owner:mode==="invalid owner"?"../other":state.worktree?.ownerRunId});
    const items=(await readFile(calls,"utf8")).trim().split("\n").map(row=>JSON.parse(row));
    assert(items.every(i=>i.token===undefined));
    if(mode==="missing report" || mode==="invalid owner"){
      assert.equal(next.state,"failed");
      assert.equal(items.length,2);
    } else {
      assert.equal(next.state,"completed",next.text);
      assert.deepEqual(items.map(i=>i.model),["a","summary","edit","check"]);
      assert(items.every(i=>i.cwd===items[0].cwd));
      assert.match(items[2].prompt,/result-summary/);
      assert.match(items[2].prompt,/result-a/);
    }
  });
}
