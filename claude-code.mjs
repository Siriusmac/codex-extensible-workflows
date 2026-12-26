import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

export function claudeBinary() {
  return process.env.CLAUDE_BIN?.trim() || [
    join(homedir(), ".local/bin/claude"), "/opt/homebrew/bin/claude",
    "/usr/local/bin/claude", join(homedir(), ".claude/local/claude"),
  ].find(existsSync) || "claude";
}

export function claudeCode(prompt, {model, sandbox, outputSchema, signal, cwd, env}) {
  if (!["read-only", "workspace-write"].includes(sandbox)) throw new Error("Unsupported Claude Code permissions");
  const tools = sandbox === "workspace-write" ? "Read,Glob,Grep,Edit,Write" : "Read,Glob,Grep";
  const args = ["-p", "--restricted", "--no-session-persistence", "--output-format", "json",
    "--permission-mode", "dontAsk", "--strict-mcp-config", "--disallowedTools", "mcp__*",
    "--tools", tools, "--allowedTools", tools];
  if (model) args.push("--model", model);
  if (outputSchema) args.push("--json-schema", JSON.stringify(outputSchema));
  delete env.CLAUDECODE;
  return new Promise((resolve, reject) => {
    const child = execFile(claudeBinary(), args, {cwd, signal, env, maxBuffer: 8 * 1024 * 1024}, (error, stdout) => {
      if (signal.aborted) return reject(signal.reason);
      if (error?.code === "ENOENT") return reject(new Error("Claude Code CLI non trovata. Installa la CLI ufficiale e accedi con claude auth login."));
      let data;
      try { data = JSON.parse(stdout); } catch { /* Do not persist stderr or environment details. */ }
      if (error || data?.is_error || data?.subtype !== "success") {
        return reject(new Error("Claude Code non ha completato l’incarico. Verifica accesso, modello e supporto di --restricted (2.1.248+)."));
      }
      const result = outputSchema ? data.structured_output : data.result?.trim();
      if (result == null || result === "") return reject(new Error("Claude Code ha restituito una risposta vuota."));
      resolve(result);
    });
    child.stdin?.on("error", () => {});
    child.stdin?.end(prompt);
  });
}
