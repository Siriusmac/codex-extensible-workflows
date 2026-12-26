import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { compare, inventory } from "../desktop/plugin-manager.mjs";

test("plugin versions are numeric and malformed versions cannot trigger upgrades",()=>{
  assert.equal(compare("0.10.0","0.9.0"),1);
  assert.equal(compare("0.9.0","1.0.0"),-1);
  assert.equal(compare("0.9.0","0.9.0"),0);
  for(const v of ["unknown","0.9.0-beta","../x",undefined]) assert.equal(compare("0.9.0",v),null);
});
test("Codex and Claude inventories distinguish enabled duplicates and scope",()=>{
  const id="codex-extensible-workflows@workflow-desktop";
  const list=inventory({installed:[
    {pluginId:id,version:"0.8.0",enabled:true},
    {pluginId:"codex-extensible-workflows@local",enabled:true},
    {pluginId:"unrelated@local",enabled:true},
  ]},id);
  assert.equal(list.current.version,"0.8.0");
  assert.equal(list.others.length,1);
  const c="workflow@workflow-desktop";
  const claude=inventory([{id:c,scope:"project",enabled:true},{id:c,scope:"user",enabled:false}],c);
  assert.equal(claude.current.active,false);
  assert.equal(claude.others[0].scope,"project");
});

test("macOS release validation requires immutable assets, trusted URL and matching digest",{skip:process.platform!=="darwin"},async t=>{
  const cwd=await mkdtemp(join(tmpdir(),"release-"));
  t.after(()=>rm(cwd,{recursive:true,force:true}));
  const bin=join(cwd,"release-test");
  execFileSync("swiftc",["-parse-as-library","desktop/Updates.swift","test/ReleaseTests.swift","-o",bin]);
  execFileSync(bin);
});

test("Claude user plugin backup, update, rollback and duplicate protection with an isolated CLI",async t=>{
  const home=await mkdtemp(join(tmpdir(),"plugin-"));
  t.after(()=>rm(home,{recursive:true,force:true}));
  const config=join(home,".claude");
  const source=join(home,"claude-marketplace");
  const plugin=join(source,"plugins/workflow");
  const manifest=".claude-plugin/plugin.json";
  const write=async(path,value)=>{
    await mkdir(join(path,".."),{recursive:true});
    await writeFile(path,JSON.stringify(value));
  };
  await write(join(source,".claude-plugin/marketplace.json"),{name:"workflow-desktop"});
  await write(join(plugin,manifest),{name:"workflow",version:"0.9.0"});
  await write(join(config,"plugins/cache/workflow-desktop/workflow/0.8.0",manifest),{name:"workflow",version:"0.8.0"});
  const managed=join(home,"Library/Application Support/Extensible Workflows/ClaudeMarketplace");
  await mkdir(managed,{recursive:true});
  await write(join(config,"plugins/known_marketplaces.json"),{"workflow-desktop":{installLocation:managed}});
  const cli=join(home,"claude.mjs");
  await writeFile(cli,`#!${process.execPath}
import {readFileSync,writeFileSync} from "node:fs";
const args=process.argv.slice(2);
if(args[0]==="--version")console.log("2.1.300");
else if(args[1]==="list"){
 const version=readFileSync("version","utf8");
 const row={id:"workflow@workflow-desktop",version,scope:"user",enabled:true};
 console.log(JSON.stringify(process.env.DUP?[row,{...row,id:"workflow@legacy"}]:[row]));
} else if(args[1]==="update"){
 const version=JSON.parse(readFileSync(${JSON.stringify(join(managed,"plugins/workflow",manifest))})).version;
 writeFileSync("version",version);
 if(process.env.FAIL && version==="0.9.0")process.exit(1);
} else process.exit(1);
`,{mode:0o755});
  const run=async extra=>{
    await writeFile(join(home,"version"),"0.8.0");
    const program='import {manage} from "./desktop/plugin-manager.mjs";console.log(JSON.stringify(await manage("anthropic",process.argv[1],"auto",process.env.HOME)))';
    return JSON.parse(execFileSync(process.execPath,["--input-type=module","-e",program,cli],{env:{HOME:home,CLAUDE_CONFIG_DIR:config,...extra}}));
  };
  assert.equal((await run({DUP:"1"})).installed,"0.8.0");
  assert.match((await run({FAIL:"1"})).message,/Ripristinata/);
  assert.equal((await run({})).installed,"0.9.0");
});
