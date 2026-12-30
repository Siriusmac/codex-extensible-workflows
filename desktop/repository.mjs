import {spawnSync} from "node:child_process";
import {existsSync, mkdtempSync, realpathSync, rmSync} from "node:fs";
import {tmpdir} from "node:os";
import {join, resolve} from "node:path";
import {fileURLToPath} from "node:url";

const fail = message => { throw new Error(message); };
const changed = "Branch, file o commit sono cambiati. Controlla la copia locale prima di pubblicare.";
const dirty = "La copia locale contiene altre modifiche. Salvale o spostale prima di avviare le correzioni.";
const access = "Verifica connessione, accesso Git, permessi GitHub e protezioni del branch.";
const paths = ["--",".",":(exclude).codex/workflow-runs"];
const split = text => text.split("\0").filter(Boolean);
const single = text => text.replace(/\n$/,"");

export function git(cwd,args,index) {
  const env = {};
  for (const key of ["HOME","USER","LOGNAME","SSH_AUTH_SOCK","TMPDIR","LANG","LC_ALL","XDG_CONFIG_HOME"]) {
    if (process.env[key]) env[key] = process.env[key];
  }
  Object.assign(env,{GIT_TERMINAL_PROMPT:"0", GIT_SSH_COMMAND:"ssh -o BatchMode=yes",
    PATH:"/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"});
  if (index) env.GIT_INDEX_FILE = index;
  const result = spawnSync("/usr/bin/git",["-c","http.followRedirects=false",...args],
    {cwd,env,encoding:"utf8",timeout:60000,killSignal:"SIGKILL",maxBuffer:4*1024*1024,stdio:["ignore","pipe","ignore"]});
  if (result.status !== 0) fail("Operazione Git non riuscita. " + access);
  return result.stdout;
}

// A saved URL never grants authority to a different push endpoint or a parent directory.
export function repository(root, origin, run = git) {
  const exec = (cwd,...args) => single(run(cwd,args));
  const head = cwd => exec(cwd,"rev-parse","--verify","HEAD");
  function branch() {
    const ref = exec(root,"symbolic-ref","HEAD");
    if (!ref.startsWith("refs/heads/")) fail("Seleziona un branch locale.");
    return ref.slice("refs/heads/".length);
  }
  function check(cwd) {
    if (!/^https:\/\/github\.com\/[a-zA-Z0-9-]+\/[\w.-]+$/.test(origin) || realpathSync(cwd)!==cwd ||
        exec(cwd,"rev-parse","--show-toplevel")!==cwd) fail("Verifica la cartella e il repository GitHub autorizzato.");
    const slug = origin.slice("https://github.com/".length);
    const urls = [origin,"git@github.com:"+slug,"ssh://git@github.com/"+slug];
    for (const flags of [[],["--push"]]) {
      const remote = exec(cwd,"remote","get-url","--all",...flags,"origin");
      if (!urls.some(url=>[url,url+".git",url+"/",url+".git/"].includes(remote)))
        fail("Origin o la destinazione del push non coincidono con il repository autorizzato.");
    }
    const dir = exec(cwd,"rev-parse","--absolute-git-dir");
    if (["MERGE_HEAD","CHERRY_PICK_HEAD","REVERT_HEAD","rebase-merge","rebase-apply","sequencer","BISECT_LOG","index.lock"]
      .some(name=>existsSync(join(dir,name)))) fail("Completa prima l’operazione Git in corso.");
    if (exec(cwd,"diff","--cached","--name-only","-z")) fail("Ci sono modifiche già in staging. Controlla l’indice Git.");
  }
  function clean(cwd) {
    if (exec(cwd,"status","--porcelain=v1","-z","--untracked-files=all","--ignore-submodules=none",...paths)) fail(dirty);
  }
  function start(target) {
    check(root);
    clean(root);
    const base = head(root), name = branch();
    if (target!==root) {
      check(target);
      clean(target);
      if (head(target)!==base || exec(target,"rev-parse","--abbrev-ref","HEAD")!=="HEAD" ||
          exec(target,"rev-parse","--path-format=absolute","--git-common-dir")!==exec(root,"rev-parse","--path-format=absolute","--git-common-dir"))
        fail("Il worktree non è allineato al branch locale.");
    }
    return {base,branch:name,target};
  }
  function validate(plan,expected) {
    check(root);
    if (branch()!==plan.branch || head(root)!==expected) fail(changed);
    if (plan.target!==root) {
      check(plan.target);
      clean(root);
      if (exec(plan.target,"rev-parse","--abbrev-ref","HEAD")!=="HEAD" || head(plan.target)!==expected) fail(changed);
    }
  }
  function preview(plan) {
    validate(plan,plan.base);
    const cwd = plan.target;
    const files = split(exec(cwd,"diff","--no-renames","--name-only","-z",...paths))
      .concat(split(exec(cwd,"ls-files","--others","--exclude-standard","-z",...paths))).sort();
    if (!files.length) fail("Nessuna modifica da pubblicare.");
    if (files.length>500 || files.some(f=>/[\u0000-\u001f\ufffd]|(^|\/)(\.env($|\.)|\.codex\/|\.ssh\/|\.DS_Store$|credentials\.json$|id_(rsa|ed25519)$)|\.(pem|key|p12|pfx)$/i.test(f)))
      fail("File potenzialmente riservati o troppe modifiche. Controlla il diff e procedi manualmente.");
    // Freeze the exact tree before verification, without staging in the user's index.
    const temp = mkdtempSync(join(tmpdir(),"workflow-index-"));
    const index = join(temp,"index");
    try {
      run(cwd,["read-tree",plan.base],index);
      run(cwd,["--literal-pathspecs","add","-A","--",...files],index);
      const tree = single(run(cwd,["write-tree"],index));
      const actual = split(run(cwd,["diff","--cached","--no-renames","--name-only","-z"],index)).sort();
      if (JSON.stringify(actual)!==JSON.stringify(files)) fail(changed);
      return {...plan,tree,files};
    } finally { rmSync(temp,{recursive:true,force:true}); }
  }
  function fetch(name) {
    const ref = "refs/heads/"+name;
    exec(root,"fetch","--no-tags","--no-recurse-submodules","origin",ref+":refs/remotes/origin/"+name);
    return exec(root,"rev-parse","--verify","refs/remotes/origin/"+name);
  }
  function sync() {
    const plan = start(root);
    const remote = fetch(plan.branch);
    validate(plan,plan.base);
    clean(root);
    if (remote!==plan.base) {
      if (exec(root,"merge-base",plan.base,remote)!==plan.base) fail("Il branch locale è avanti o divergente. Nessun merge automatico.");
      exec(root,"merge","--ff-only","--no-overwrite-ignore",remote);
    }
    if (head(root)!==remote) fail(changed);
    return "Copia locale aggiornata · "+plan.branch+" · "+remote.slice(0,8);
  }
  function publish(plan,message) {
    const cwd = plan.target;
    const expected = plan.commit ?? plan.base;
    validate(plan,expected);
    if (!plan.commit && preview(plan).tree!==plan.tree) fail(changed);
    const remote = fetch(plan.branch);
    if (remote!==plan.base && remote!==plan.commit) fail("Branch locale e GitHub non allineati. Controlla i commit prima di pubblicare.");
    if (!plan.commit) {
      if (!message?.trim() || message.length>500) fail("Inserisci un messaggio di commit da 1 a 500 caratteri.");
      if (preview(plan).tree!==plan.tree) fail(changed);
      exec(cwd,"--literal-pathspecs","add","-A","--",...plan.files);
      if (exec(cwd,"write-tree")!==plan.tree) fail(changed);
      try { exec(cwd,"commit","-m",message.trim()); }
      catch { fail("Commit non riuscito. Controlla staging, identità Git, firma e hook locali."); }
      plan.commit = head(cwd);
      if (exec(cwd,"show","-s","--format=%T %P",plan.commit)!==plan.tree+" "+plan.base) fail(changed);
      if (cwd!==root) {
        check(root);
        clean(root);
        if (head(root)!==plan.base || branch()!==plan.branch) fail(changed);
        exec(root,"merge","--ff-only","--no-overwrite-ignore",plan.commit);
      }
    }
    validate(plan,plan.commit);
    clean(cwd);
    if (exec(root,"show","-s","--format=%T %P",plan.commit)!==plan.tree+" "+plan.base) fail(changed);
    if (remote!==plan.commit) {
      exec(root,"-c","push.followTags=false","-c","remote.origin.mirror=false","push","--no-recurse-submodules","origin",plan.commit+":refs/heads/"+plan.branch);
    }
    if (fetch(plan.branch)!==plan.commit || head(root)!==plan.commit) fail(changed);
    return "Pubblicato su GitHub e salvato in locale · "+plan.branch+" · "+plan.commit.slice(0,8);
  }
  return {start,preview,publish,sync};
}

if (process.argv[1] && resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
  try { console.log(repository(process.cwd(),process.argv[2]).sync()); }
  catch (error) { console.log(error.message); process.exitCode = 1; }
}
