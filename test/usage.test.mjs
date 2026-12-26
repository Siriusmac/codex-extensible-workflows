import test from "node:test";
import assert from "node:assert/strict";
import { measure } from "../usage.mjs";
import { claudeCode } from "../claude-code.mjs";
import { mkdtemp, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

test("OpenAI input includes hits and output includes reasoning", () => {
  const usage = {input_tokens:100,output_tokens:10,input_tokens_details:{cached_tokens:60},output_tokens_details:{reasoning_tokens:5}};
  assert.deepEqual(measure("openai","gpt-6.2-sol",{usage}),{input:100,output:10,cached:60,usd:186/1e6});
  assert.equal(measure("codex","unknown",{usage}).usd,null);
  assert.equal(measure("codex","gpt-6.2-sol",{}),null);
  assert.equal(measure("codex","gpt-6.2-sol",{usage:{...usage,cached_input_tokens:101}}),null);
  assert.equal(measure("openai","gpt-6.2-sol",{usage:{input_tokens:272001,output_tokens:2}}).usd,(272001*4+30)/1e6);
});

test("Anthropic cache reads and both write durations are additional input", () => {
  const usage = {input_tokens:10,output_tokens:5,cache_read_input_tokens:80,
    cache_creation_input_tokens:10,cache_creation:{ephemeral_1h_input_tokens:4}};
  assert.deepEqual(measure("anthropic","claude-opus-5-5",{usage}),{input:100,output:5,cached:80,usd:218/1e6});
  assert.equal(measure("claude","opus",{usage,total_cost_usd:0.123}).usd,0.123);
  assert.equal(measure("anthropic","claude-haiku-5-5",{usage:{input_tokens:100001,output_tokens:1}}).usd,50003/1e6);
});

test("Claude login failure is actionable and excludes raw diagnostics",async t=>{
  const cwd = await mkdtemp(join(tmpdir(),"claude-login-"));
  const old = process.env.CLAUDE_BIN;
  t.after(async()=>{
    if(old===undefined) delete process.env.CLAUDE_BIN; else process.env.CLAUDE_BIN=old;
    await rm(cwd,{recursive:true,force:true});
  });
  const cli = join(cwd,"claude");
  await writeFile(cli,`#!${process.execPath}
console.error("private-example");
console.log(JSON.stringify({subtype:"success",is_error:true,result:"Not logged in · Please run /login",usage:{input_tokens:0,output_tokens:0},total_cost_usd:0}));
process.exitCode=1;`,{mode:0o755});
  process.env.CLAUDE_BIN=cli;
  let observed;
  await assert.rejects(claudeCode("ok",{cwd,sandbox:"read-only",signal:new AbortController().signal,env:{},
    onResponse:data=>observed=measure("claude","opus",data)}),err=>/auth login/.test(err.message)&&!err.message.includes("private-example"));
  assert.equal(observed.usd,0);
});
