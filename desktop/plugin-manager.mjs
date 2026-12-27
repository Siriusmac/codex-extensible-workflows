import {execFile} from "node:child_process";
import {promisify} from "node:util";
import {cp, mkdir, mkdtemp, readFile, realpath, readdir, rename, rm} from "node:fs/promises";
import {join, dirname} from "node:path";
import {fileURLToPath} from "node:url";
import {homedir} from "node:os";

const exec = promisify(execFile);
const json = async file => JSON.parse(await readFile(file,"utf8"));
const home = homedir();
const source = dirname(fileURLToPath(import.meta.url));
const release = /^([0-9]{1,6})\.([0-9]{1,6})\.([0-9]{1,6})$/;
export function compare(a,b) {
  if (!release.test(a) || !release.test(b)) return null;
  const right = b.split(".").map(Number);
  for (const [i,v] of a.split(".").entries()) if (+v !== right[i]) return Math.sign(+v-right[i]);
  return 0;
}
export function inventory(data, id) {
  const list = Array.isArray(data) ? data : data.installed;
  if (!Array.isArray(list)) throw Error("list");
  const rows = list.map(p=>({id:p.pluginId ?? p.id,version:p.version,active:p.enabled===true,
    path:p.installPath,scope:p.scope ?? "user",market:p.marketplaceSource?.source}));
  const current = rows.find(p=>p.id===id && p.scope==="user");
  const others = rows.filter(p=>p!==current && [id.split("@")[0],"codex-extensible-workflows"].includes(p.id?.split("@")[0]));
  return {current,others};
}
async function checkTree(root) {
  for (const entry of await readdir(root,{withFileTypes:true})) {
    if (entry.isDirectory()) await checkTree(join(root,entry.name));
    else if (!entry.isFile()) throw Error("unexpected file");
  }
}

export async function manage(provider, binary, action, resources=source) {
  const codex = provider==="openai";
  if (!codex && provider!=="anthropic") throw Error("provider");
  const name = codex ? "codex-extensible-workflows" : "workflow";
  const market = "workflow-desktop";
  const id = name + "@" + market;
  const root = join(resources,codex?"marketplace":"claude-marketplace");
  const manifest = codex?".codex-plugin/plugin.json":".claude-plugin/plugin.json";
  const location = codex?".agents/plugins/marketplace.json":".claude-plugin/marketplace.json";
  const config = codex ? process.env.CODEX_HOME || join(home,".codex") : process.env.CLAUDE_CONFIG_DIR || join(home,".claude");
  const packaged = await json(join(root,"plugins/workflow",manifest));
  const available = packaged.version;
  if (packaged.name!==name || !release.test(available)) throw Error("manifest");
  const env = {...process.env};
  for (const key of ["OPENAI_API_KEY","ANTHROPIC_API_KEY","CODEX_API_KEY","ANTHROPIC_AUTH_TOKEN"]) delete env[key];
  const run = async (...args) => {
    const child = exec(binary,args,{cwd:home,env,timeout:args.includes("login") || args.includes("list") || args.includes("--version") ? 5000 : 30000,killSignal:"SIGKILL",maxBuffer:8*1024*1024});
    child.child.stdin.end();
    return (await child).stdout;
  };
  delete env.CLAUDECODE;
  if (action==="access") {
    if (codex) {
      try { await run("login","status"); return {access:"ok"}; }
      catch (error) {
        const denied = /not logged in|please (?:run .{0,10})?log in|not authenticated/i.test([error.stdout,error.stderr].join(" "));
        return {access:denied ? "login" : "unknown"};
      }
    }
    const version = (await run("--version")).match(/\d+\.\d+\.\d+/)?.[0];
    if (compare(version,"2.1.248")===-1) return {access:"upgrade"};
    const raw = await run("auth","status","--json").catch(error=>error.stdout);
    try {
      const {loggedIn} = JSON.parse(raw);
      return {access:loggedIn===true ? "ok" : loggedIn===false ? "login" : "unknown"};
    } catch { return {access:"unknown"}; }
  }
  // At launch never start Claude merely to discover plugins or login state.
  // Only an opted-in, pending upgrade needs the authoritative CLI inventory.
  if (!codex && ["passive","passive-auto"].includes(action)) {
    const readOptional = async file => json(file).catch(error=>{
      if (error.code==="ENOENT") return {};
      throw error;
    });
    const data = await readOptional(join(config,"plugins","installed_plugins.json"));
    const settings = await readOptional(join(config,"settings.json"));
    const rows = Object.entries(data.plugins ?? {}).flatMap(([key,entries])=>
      (Array.isArray(entries)?entries:[entries]).map(row=>({...row,id:key,enabled:settings.enabledPlugins?.[key]===true})));
    const local = inventory(rows,id);
    if (action==="passive" || !local.current?.active || compare(available,local.current.version)!==1) {
      return {cli:"rilevata",available,installed:local.current?.version ?? null,active:local.current?.active ?? false,
        outdated:compare(available,local.current?.version)===1,duplicates:local.others.map(row=>row.id+" · "+row.scope)};
    }
    action="auto";
  }
  const cli = (await run("--version")).trim().match(/\d+\.\d+\.\d+/)?.[0] ?? "rilevata";
  // Limit Codex to marketplaces that actually contain Workflow. A global list
  // can wait for remote catalogues unrelated to this application.
  const markets = new Set([market]);
  if (codex) {
    const settings = await readFile(join(config,"config.toml"),"utf8").catch(e=>{if(e.code==="ENOENT")return "";throw e;});
    for (const match of settings.matchAll(/^\s*\[plugins\.["']codex-extensible-workflows@([\w.-]+)["']\]/gm)) markets.add(match[1]);
  }
  async function read() {
    if (!codex) return inventory(JSON.parse(await run("plugin","list","--json")),id);
    const results = await Promise.all([...markets].map(async m => {
      const result = JSON.parse(await run("plugin","list","--marketplace",m,"--json"));
      if (!Array.isArray(result.installed)) throw Error("list");
      return result.installed;
    }));
    return inventory(results.flat(),id);
  }
  const old = await read();
  const prior = old.current;
  const diff = compare(available,prior?.version);
  function report({current,others},message) {
    return {cli,available,installed:current?.version ?? null,active:current?.active ?? false,
      outdated:compare(available,current?.version)===1,
      duplicates:others.map(p=>p.id+" · "+p.version+" · "+p.scope+(p.active?" · attivo":" · disattivato")),
      message};
  }
  if (action==="scan") return report(old);
  if (!["auto","install"].includes(action)) throw Error("action");
  if (prior && (diff===-1 || diff===null)) return report(old,"Versione più recente o non confrontabile. Nessuna modifica.");
  if (action==="auto" && (diff!==1 || !prior?.active || old.others.some(p=>p.active)))
    return report(old,old.others.some(p=>p.active)?"Aggiornamento automatico sospeso per possibili duplicati.":undefined);
  if (prior && !prior.active) return report(old,"Plugin disattivato. Riattivalo dal client per aggiornarlo.");
  const cache = join(config,"plugins/cache",market,name);
  const sameMarket = async target=>{
    try {
      const known = (await json(join(config,"plugins/known_marketplaces.json")))[market];
      return await realpath(known.installLocation) === await realpath(target);
    } catch { return false; }
  };
  const support = join(home,"Library/Application Support/Extensible Workflows");
  const managed = join(support,"ClaudeMarketplace");
  const samePath = async (a,b) => !!a && await realpath(a).catch(()=>null)===await realpath(b);
  const ownMarket = codex ? await samePath(prior?.market,root) : await sameMarket(managed) || await sameMarket(root);
  if (prior && !ownMarket)
    return report(old,"Origine diversa. Controlla il marketplace nel client prima di procedere.");
  // Keep the Claude marketplace stable across app upgrades and use only the CLI
  // to change the installed plugin. Never edit the user's settings or cache.
  const stageClaude = !codex && !(await sameMarket(root));
  async function stage(target) {
    await mkdir(support,{recursive:true,mode:0o700});
    const tmp = await mkdtemp(join(support,"Staging-"));
    await cp(target,join(tmp,"new"),{recursive:true});
    const previous = join(tmp,"old");
    try { await rename(managed,previous); } catch(e) { if (e.code!=="ENOENT") throw e; }
    try { await rename(join(tmp,"new"),managed); }
    catch (e) { await rename(previous,managed).catch(()=>{}); throw e; }
    await rm(tmp,{recursive:true,force:true});
  }
  let backup;
  if (prior) {
    try {
      const path = join(cache,prior.version);
      if (await realpath(path)!==join(await realpath(config),"plugins/cache",market,name,prior.version)) throw Error("path");
      if (prior.path && await realpath(prior.path)!==await realpath(path)) throw Error("cache");
      const original = await json(join(path,manifest));
      if (original.version!==prior.version || original.name!==name) throw Error("identity");
      await checkTree(path);
      const base = join(home,"Library/Application Support/Extensible Workflows/Backups",provider);
      await mkdir(base,{recursive:true,mode:0o700});
      backup = await mkdtemp(join(base,prior.version+"-"));
      await mkdir(dirname(join(backup,location)),{recursive:true});
      await cp(join(root,location),join(backup,location));
      await cp(path,join(backup,"plugins/workflow"),{recursive:true});
    } catch { return report(old,"Backup non riuscito. Il plugin esistente è rimasto invariato."); }
  }
  async function apply(target,version) {
    if (codex) {
      await run("plugin","marketplace","add",target,"--json");
      await run("plugin","add",id,"--json");
    } else {
      if (stageClaude) { await stage(target); target=managed; }
      if (!(await sameMarket(target))) await run("plugin","marketplace","add",target);
      await run("plugin",prior?"update":"install",id,"--scope","user","--yes");
    }
    const result = await read();
    if (!result.current?.active || result.current.version!==version) throw Error("verification");
    return result;
  }
  async function restore() {
    const now = await read();
    if (now.current?.active && now.current.version===prior.version && compare(available,prior.version)!==0) {
      if (stageClaude) await stage(backup);
      return now;
    }
    if (!codex) return apply(backup,prior.version);
    if (!await samePath(now.current?.market,root)) throw Error("changed source");
    await run("plugin","marketplace","remove",market,"--json");
    try {
      await run("plugin","marketplace","add",backup,"--json");
      try { await run("plugin","add",id,"--json"); }
      finally { await run("plugin","marketplace","remove",market,"--json"); }
    } finally { await run("plugin","marketplace","add",root,"--json"); }
    const result = await read();
    if (!result.current?.active || result.current.version!==prior.version) throw Error("restore");
    return result;
  }
  try {
    const after = await apply(root,available);
    return report(after,"Plugin verificato. Apri una nuova sessione in " + (codex?"Codex.":"Claude Code."));
  } catch {
    if (backup) {
      try {
        const restored = await restore();
        return report(restored,"Aggiornamento non riuscito. Ripristinata la versione "+prior.version+". Apri una nuova sessione.");
      } catch {
        return {...report({others:old.others},"Ripristino non verificato. Controlla il client e il backup."),backup};
      }
    }
    return report(await read(),"Installazione non verificata. Controlla il client.");
  }
}

if (process.argv[1] && await realpath(process.argv[1]).catch(()=>null)===fileURLToPath(import.meta.url)) {
  try { console.log(JSON.stringify(await manage(...process.argv.slice(2,5)))); }
  catch { process.exitCode=1; }
}
