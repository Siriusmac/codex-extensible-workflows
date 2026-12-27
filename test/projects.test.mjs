import test from "node:test";
import { execFileSync } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

test("macOS projects validate GitHub links, read origin and restore the sidebar", {skip:process.platform !== "darwin"}, async t => {
  const cwd = await mkdtemp(join(tmpdir(),"workflow project "));
  t.after(() => rm(cwd,{force:true,recursive:true}));
  execFileSync("git",["init","-q"],{cwd});
  execFileSync("git",["remote","add","origin","git@github.com:Test/repo.git"],{cwd});
  const binary = join(cwd,"test-projects");
  execFileSync("swiftc",["-parse-as-library","desktop/Projects.swift","desktop/GitHub.swift","test/ProjectTests.swift","-o",binary]);
  execFileSync(binary,[cwd]);
});

test("local key files are private, isolated and never follow a key symlink", {skip:process.platform !== "darwin"}, async t => {
  const cwd = await mkdtemp(join(tmpdir(),"workflow-key-"));
  t.after(() => rm(cwd,{force:true,recursive:true}));
  const binary = join(cwd,"test-local-key");
  execFileSync("swiftc",["-parse-as-library","desktop/LocalKey.swift","test/LocalKeyTests.swift","-o",binary]);
  execFileSync(binary,[cwd]);
});
