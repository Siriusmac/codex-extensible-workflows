import test from "node:test";
import assert from "node:assert/strict";
import {mkdtempSync, realpathSync, rmSync, writeFileSync, mkdirSync, readFileSync} from "node:fs";
import {join} from "node:path";
import {tmpdir} from "node:os";
import {git,repository} from "../desktop/repository.mjs";

const origin = "https://github.com/Test/repo";
function fixture(t) {
  const parent = realpathSync(mkdtempSync(join(tmpdir(),"review git ")));
  t.after(()=>rmSync(parent,{recursive:true,force:true}));
  const root = join(parent,"local"), remote = join(parent,"remote.git");
  git(parent,["init","--bare","-b","main",remote]);
  git(parent,["init","-b","main",root]);
  const local = (...args)=>git(root,args).trim();
  local("config","user.name","Test");
  local("config","user.email","test@example.org");
  local("config","commit.gpgSign","false");
  local("config","core.hooksPath","/dev/null");
  local("remote","add","origin",remote);
  local("commit","--allow-empty","-m","base");
  local("push","origin","main");
  const base = local("rev-parse","HEAD");
  const flags = {};
  // Only the URL lookup is simulated. All fetches and pushes go to the local bare repo.
  function run(cwd,args,index) {
    if (args[0]==="remote") return (flags.wrong && args.includes("--push") ? origin+"-other" : origin+".git")+"\n";
    if (args.includes("push") && flags.reject) throw Error("offline");
    return git(cwd,args,index);
  }
  const repo = repository(root,origin,run);
  return {repo,flags,root,base,parent,remote,local};
}

for (const isolated of [false,true]) test("publish just the reviewed changes and update the local branch, worktree="+isolated,t=>{
  const {root,repo,local,remote,base}=fixture(t);
  const runs=join(root,".codex","workflow-runs","sample");
  mkdirSync(runs,{recursive:true});
  writeFileSync(join(runs,"state.json"),"private");
  const target=isolated ? join(runs,"worktree") : root;
  if (isolated) local("worktree","add","--detach",target,"HEAD");
  const start=repo.start(target);
  const file="file [a] con spazi.txt";
  writeFileSync(join(target,file),"ok");
  const plan=repo.preview(start);
  assert.deepEqual(plan.files,[file]);
  assert.equal(local("diff","--cached","--name-only"),"");
  assert.match(repo.publish(plan,"Review"),/Pubblicato/);
  assert.equal(local("rev-parse","HEAD^"),base);
  assert.equal(local("rev-parse","HEAD"),git(remote,["rev-parse","HEAD"]).trim());
  assert.equal(local("ls-tree","--name-only","HEAD"),file);
  assert.equal(readFileSync(join(root,file),"utf8"),"ok");
});

test("no publication on dirty baseline, changed files, staged work, secrets or switched push URL",t=>{
  const {repo,root,flags,local,base}=fixture(t);
  assert.throws(()=>repository(root,origin).start(root),/Origin/);
  const start=repo.start(root);
  assert.throws(()=>repo.preview(start),/Nessuna/);
  writeFileSync(join(root,".env.local"),"test");
  assert.throws(()=>repo.preview(start),/riservati/);
  rmSync(join(root,".env.local"));
  writeFileSync(join(root,"a"),"before");
  assert.throws(()=>repo.start(root),/altre modifiche/);
  const plan=repo.preview(start);
  flags.wrong=true;
  assert.throws(()=>repo.publish(plan,"test"),/Origin/);
  flags.wrong=false;
  writeFileSync(join(root,"a"),"after");
  assert.throws(()=>repo.publish(plan,"test"),/cambiati/);
  local("add","a");
  assert.throws(()=>repo.publish(plan,"test"),/staging/);
  assert.equal(local("rev-parse","HEAD"),base);
  assert.equal(local("diff","--cached","--name-only"),"a");
});

test("retry push uses the same commit",t=>{
  const {repo,root,flags,local}=fixture(t);
  const start=repo.start(root);
  writeFileSync(join(root,"a"),"test");
  const plan=repo.preview(start);
  flags.reject=true;
  assert.throws(()=>repo.publish(plan,"test"),/offline/);
  const saved=local("rev-parse","HEAD");
  assert.equal(plan.commit,saved);
  flags.reject=false;
  repo.publish(plan,"retry");
  assert.equal(local("rev-parse","HEAD"),saved);
  assert.equal(local("rev-parse","origin/main"),saved);
});

test("remote changes block publication and a clean local copy can fast-forward",t=>{
  const {repo,root,local,base,remote,parent}=fixture(t);
  const start=repo.start(root);
  writeFileSync(join(root,"local"),"test");
  const plan=repo.preview(start);
  const other=join(parent,"other");
  git(parent,["clone",remote,other]);
  git(other,["-c","user.name=Other","-c","user.email=test@example.com","-c","commit.gpgSign=false","commit","--allow-empty","-m","remote"]);
  git(other,["push","origin","main"]);
  assert.throws(()=>repo.publish(plan,"test"),/non allineati/);
  assert.equal(local("rev-parse","HEAD"),base);
  assert.throws(()=>repo.sync(),/altre modifiche/);
  rmSync(join(root,"local"));
  assert.match(repo.sync(),/aggiornata/);
  assert.equal(local("rev-parse","HEAD"),git(remote,["rev-parse","HEAD"]).trim());
});

test("the private desktop bridge offers publication only for completed, approved edits", {timeout:20000},async t=>{
  const {root,local,parent,base}=fixture(t);
  local("remote","set-url","origin",origin);
  const cli=join(parent,"agent.mjs");
  writeFileSync(cli,`#!${process.execPath}
import {writeFileSync} from "node:fs";
const args=process.argv;
if(args.includes("workspace-write")) writeFileSync("fix.txt","fix");
writeFileSync(args[args.indexOf("-o")+1],"done");
console.log(JSON.stringify({type:"turn.completed",usage:{input_tokens:1,output_tokens:1}}));
`,{mode:0o755});
  const agent={label:"Review",engine:"codex",prompt:"check"};
  const {spawn}=await import("node:child_process");
  const {createInterface}=await import("node:readline");
  const {fileURLToPath}=await import("node:url");
  const child=spawn(process.execPath,[fileURLToPath(new URL("../desktop/bridge.mjs",import.meta.url))],
    {cwd:root,env:{...process.env,CODEX_BIN:cli}});
  t.after(()=>child.kill());
  const send=o=>child.stdin.write(JSON.stringify(o)+"\n");
  send({allowFollowUp:true,goal:"Test",name:"Test",tasks:[agent],publishOrigin:origin});
  let steps=0;
  for await (const line of createInterface({input:child.stdout})) {
    const e=JSON.parse(line);
    if (e.index!=null) continue;
    if (e.state==="approval") child.stdin.write("approve\n");
    if (e.state==="failed") assert.fail(e.text);
    if (e.state==="completed" && ++steps===1) {
      assert.equal(e.publication,undefined);
      send({action:"continue",executor:agent,verifier:agent});
    } else if (e.state==="completed") {
      assert.deepEqual(e.publication,{branch:"main",files:["fix.txt"]},e.gitNotice);
      assert.equal(local("rev-parse","HEAD"),base);
      local("remote","set-url","--push","origin","https://github.com/Test/other");
      send({action:"publish",message:"test"});
    } else if (e.state==="publishFailed") {
      assert.match(e.text,/Origin/);
      steps++;
      child.stdin.end();
    }
  }
  assert.equal(steps,3);
  assert.equal(local("rev-parse","HEAD"),base);
});
