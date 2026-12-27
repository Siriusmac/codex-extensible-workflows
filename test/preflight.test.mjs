import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtemp, mkdir, writeFile, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

async function fixture(t) {
  const home=await mkdtemp(join(tmpdir(),"access-"));
  t.after(()=>rm(home,{recursive:true,force:true}));
  const write=async(path,value)=>{
    const file=join(home,path);
    await mkdir(join(file,".."),{recursive:true});
    await writeFile(file,JSON.stringify(value));
  };
  await write("claude-marketplace/plugins/workflow/.claude-plugin/plugin.json",{name:"workflow",version:"0.9.7"});
  await write("marketplace/plugins/workflow/.codex-plugin/plugin.json",{name:"codex-extensible-workflows",version:"0.9.7"});
  const cli=join(home,"cli");
  await writeFile(cli,`#!${process.execPath}
import {appendFileSync} from "node:fs";
const args=process.argv.slice(2).join(" ");
appendFileSync("calls",args+"\\n");
if(process.env.ANTHROPIC_API_KEY||process.env.CLAUDECODE||process.env.OPENAI_API_KEY) process.exit(2);
if(args==="--version") console.log(process.env.VERSION||"2.1.300");
else if(args==="plugin list --json") console.log("[]");
else if(args==="auth status --json"){
 console.log(process.env.BROKEN?"?":JSON.stringify({loggedIn:!process.env.OUT,email:"private@example.org"}));
 if(process.env.OUT) process.exit(1);
} else if(args==="login status"){
 if(process.env.OUT){console.error("Not logged in");process.exit(1);}
 if(process.env.BROKEN)process.exit(2);
} else process.exit(3);
`,{mode:0o755});
  const run=(provider,action,extra={})=>JSON.parse(execFileSync(process.execPath,["--input-type=module","-e",
    'import {manage} from "./desktop/plugin-manager.mjs";console.log(JSON.stringify(await manage(...process.argv.slice(1),process.env.HOME)))',provider,cli,action],
    {env:{HOME:home,CLAUDE_CONFIG_DIR:join(home,".claude"),ANTHROPIC_API_KEY:"fixture",CLAUDECODE:"1",OPENAI_API_KEY:"fixture",...extra}}));
  return {run,write,calls:()=>readFile(join(home,"calls"),"utf8")};
}

test("Claude passive inventory never launches Claude for missing, disabled or current plugins",async t=>{
  const {run,write,calls}=await fixture(t);
  const id="workflow@workflow-desktop";
  assert.equal(run("anthropic","passive-auto").installed,null);
  await write(".claude/plugins/installed_plugins.json",{plugins:{[id]:[{scope:"user",version:"0.9.6"}]}});
  assert.equal(run("anthropic","passive-auto").active,false);
  await write(".claude/settings.json",{enabledPlugins:{[id]:true}});
  assert.equal(run("anthropic","passive").outdated,true);
  await write(".claude/plugins/installed_plugins.json",{plugins:{[id]:[{scope:"user",version:"0.9.7"}]}});
  assert.equal(run("anthropic","passive-auto").active,true);
  await assert.rejects(calls(),{code:"ENOENT"});
  run("anthropic","scan");
  assert.equal(await calls(),"--version\nplugin list --json\n");
});

test("explicit Claude check separates outdated CLI, invalid login and uncertain results without account data",async t=>{
  const {run,calls}=await fixture(t);
  const check=env=>run("anthropic","access",env);
  assert.deepEqual(check({VERSION:"2.1.247"}),{access:"upgrade"});
  assert.equal(await calls(),"--version\n");
  assert.deepEqual(check({OUT:"1"}),{access:"login"});
  assert.deepEqual(check({BROKEN:"1"}),{access:"unknown"});
  assert.deepEqual(check(),{access:"ok"});
});

test("Codex checks only the local CLI login and distinguishes unrelated errors",async t=>{
  const {run,calls}=await fixture(t);
  assert.deepEqual(run("openai","access"),{access:"ok"});
  assert.deepEqual(run("openai","access",{OUT:"1"}),{access:"login"});
  assert.deepEqual(run("openai","access",{BROKEN:"1"}),{access:"unknown"});
  assert.equal(await calls(),"login status\n".repeat(3));
});

test("Anthropic uses one native credential read across multiple rounds and releases it after the agent", {skip:process.platform!=="darwin",timeout:30000},async t=>{
  const root=await mkdtemp(join(tmpdir(),"review-session-"));
  t.after(()=>rm(root,{recursive:true,force:true}));
  await mkdir(join(root,"bin"));
  execFileSync("git",["init","-q"],{cwd:root});
  for (const file of ["anthropic-review.mjs","anthropic-models.json"]) await writeFile(join(root,file),await readFile(file));
  // Compile the actual helper with synthetic credentials and a network-free URL protocol.
  const source=(await readFile("desktop/AnthropicKeychain.swift","utf8"))
    .replace("local ? file.read() : keychainData()",`guard !didRead else {exit(99)}
  didRead = true
  return Data("fixture".utf8)`)
    .replace("let config = URLSessionConfiguration.ephemeral","let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [MockAPI.self]");
  await writeFile(join(root,"main.swift"),`import Foundation
var didRead = false
class MockAPI: URLProtocol {
  override class func canInit(with request:URLRequest) -> Bool { true }
  override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
  static var count = 0
  override func stopLoading() {}
  override func startLoading() {
    guard request.value(forHTTPHeaderField:"x-api-key") == "fixture" else {exit(97)}
    MockAPI.count += 1
    let reply = MockAPI.count == 1 ? #"{"stop_reason":"end_turn","content":[]}"# : #"{"stop_reason":"end_turn","content":[{"type":"text","text":"done"}]}"#
    client!.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
    client!.urlProtocol(self,didLoad:Data(reply.utf8))
    client!.urlProtocolDidFinishLoading(self)
  }
}
`+source);
  execFileSync("swiftc",[join(root,"main.swift"),"desktop/LocalKey.swift","-o",join(root,"bin/AnthropicKeychain")]);
  const result=execFileSync(process.execPath,["--input-type=module","-e",`
    import {reviewWithClaude} from "./anthropic-review.mjs";
    for (let i=0;i<2;i++) console.log(await reviewWithClaude("review",{cwd:process.cwd(),model:"claude-opus-5-5",signal:AbortSignal.timeout(6000)}));
  `],{cwd:root,env:{HOME:root,PATH:"/usr/bin:/bin"},timeout:15000});
  assert.equal(result.toString(),"done\ndone\n");
});
