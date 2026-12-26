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

export function claudeCode(prompt, {model, sandbox, outputSchema, signal, cwd, env, onResponse}) {
  if (!["read-only", "workspace-write"].includes(sandbox)) throw new Error("Unsupported Claude Code permissions");
  const tools = sandbox === "workspace-write" ? "Read,Glob,Grep,Edit,Write" : "Read,Glob,Grep";
  const args = ["-p", "--restricted", "--no-session-persistence", "--output-format", "json",
    "--permission-mode", "dontAsk", "--strict-mcp-config", "--disallowedTools", "mcp__*",
    "--tools", tools, "--allowedTools", tools];
  if (model) args.push("--model", model);
  if (outputSchema) args.push("--json-schema", JSON.stringify(outputSchema));
  delete env.CLAUDECODE;
  return new Promise((resolve, reject) => {
    const child = execFile(claudeBinary(), args, {cwd, signal, env, maxBuffer: 8 * 1024 * 1024}, (error, stdout, stderr) => {
      if (signal.aborted) return reject(signal.reason);
      if (error?.code === "ENOENT") return reject(new Error("Claude Code CLI non trovata. Installa la CLI ufficiale e accedi con claude auth login."));
      let data;
      try { data = JSON.parse(stdout); } catch { /* Do not persist stderr or environment details. */ }
      onResponse?.(data);
      if (error || data?.is_error || data?.subtype !== "success") {
        // Match locally. Never persist raw CLI diagnostics, prompts or account details.
        const detail = [data?.result, data?.error, stderr, data ? "" : stdout].join(" ");
        const message = /not logged in|please run \/login|authentication_error|invalid oauth|token expired|unauthorized/i.test(detail)
          ? "Accesso a Claude Code mancante o scaduto. In Terminale esegui " + (claudeBinary() === join(homedir(), ".local/bin/claude") ? "~/.local/bin/claude" : "claude") + " auth login, poi riprova. La chiave API è separata."
          : /unknown option.*restricted|unrecognized.*restricted/i.test(detail)
          ? "Aggiorna Claude Code alla versione 2.1.248 o successiva per usare --restricted."
          : /rate.limit|usage limit|hit your limit|quota/i.test(detail)
          ? "Limite di utilizzo di Claude Code raggiunto. Controlla il piano e riprova più tardi."
          : /model.*(not found|unavailable|access|exist|invalid)|invalid model|issue with the selected model/i.test(detail)
          ? "Modello non disponibile per Claude Code. Prova il modello predefinito o verifica il piano."
          : "Claude Code non ha completato l’incarico. Verifica la connessione e l’accesso dalla CLI.";
        return reject(new Error(message));
      }
      const result = outputSchema ? data.structured_output : data.result?.trim();
      if (result == null || result === "") return reject(new Error("Claude Code ha restituito una risposta vuota."));
      resolve(result);
    });
    child.stdin?.on("error", () => {});
    child.stdin?.end(prompt);
  });
}
