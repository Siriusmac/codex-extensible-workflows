import SwiftUI

enum AccessState: String, Decodable {
    case ok, unknown, login, upgrade, missing, key, checking, model, limited
    var blocked: Bool {
        switch self {
        case .ok, .unknown: false
        default: true
        }
    }
    var color: Color {
        switch self {
        case .ok: .green
        case .unknown, .checking, .limited: .orange
        default: .red
        }
    }
    var symbol: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .unknown, .checking: "questionmark.circle.fill"
        default: "exclamationmark.triangle.fill"
        }
    }
    func label(_ engine:Engine) -> String {
        switch self {
        case .ok: return engine.api ? "Accesso API verificato" : "Accesso verificato"
        case .unknown: return engine.api ? "Chiave da verificare" : "Accesso non verificato"
        case .login: return "Accesso richiesto"
        case .upgrade: return "Serve Claude Code 2.1.248 o successivo"
        case .missing: return "CLI non trovata"
        case .key: return "Chiave assente o non valida"
        case .checking: return "Verifica in corso…"
        case .model: return "Scegli un modello"
        case .limited: return "Limite API raggiunto"
        }
    }
}

extension Engine {
    var provider: Provider { Provider.all.first { $0.cli == self || $0.api == self }! }
}

extension Session {
    func status(_ engine:Engine) -> AccessState {
        if !engine.installed { return .missing }
        if checkingAccess.contains(engine) { return .checking }
        if engine.api && profiles[engine]?.hasSuffix("File non disponibile") == true { return .key }
        return accessStates[engine] ?? .unknown
    }
    func permits(_ steps:[Agent]) -> Bool {
        !configuring && steps.allSatisfy { $0.valid && !status($0.engine).blocked }
    }
    func verifyCLI(_ engine:Engine) async {
        guard let cli = engine.executable, !busy, checkingAccess.insert(engine).inserted else { return }
        defer { checkingAccess.remove(engine) }
        let path = Bundle.main.resourceURL!.appendingPathComponent("plugin-manager.mjs").path
        let (node,prefix) = nodeCommand()
        let provider = engine.provider.id
        struct Result:Decodable { let access:AccessState }
        let state = await Task.detached {
            LocalCheck.output(node,prefix + [path,provider,cli,"access"]).flatMap {
                try? JSONDecoder().decode(Result.self,from:$0).access
            }
        }.value
        accessStates[engine] = state ?? .unknown
        accessHint[engine] = state == .ok ? nil : accessHint[engine]
    }
    func preflight(_ steps:[Agent]) async {
        // Deduplicate providers. Neither Claude auth nor API probes run implicitly.
        let engines = Set(steps.map(\.engine))
        for engine in engines where engine.api {
            let current = profile(engine)
            if profiles[engine] != current { accessStates[engine] = nil }
            profiles[engine] = current
        }
        if engines.contains(.codex) { await verifyCLI(.codex) }
    }
    func noteAccess(_ engine:Engine, event:Event) {
        if event.state == "completed" {
            accessStates[engine] = .ok
            accessHint[engine] = nil
        } else if event.state == "failed" {
            let text = event.text ?? ""
            if engine == .codex && text.lowercased().contains("not logged in") { accessStates[engine] = .login }
            if engine == .claude && text.contains("Accesso a Claude Code mancante") { accessStates[engine] = .login }
            if engine == .claude && text.contains("Aggiorna Claude Code") { accessStates[engine] = .upgrade }
            if engine.api && (text.contains("HTTP 401") || text.contains("Configure the ")) { accessStates[engine] = .key }
        }
    }
    func login(_ engine:Engine) {
        guard !busy, let binary = engine.executable, binary.hasPrefix("/") else { return }
        // Terminal owns the interactive login. No passwords, tokens or CLI output enter the app.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Accesso-\(UUID().uuidString).command")
        let path = "'" + binary.replacingOccurrences(of:"'",with:"'\\''") + "'"
        let command = engine == .claude ? "auth login" : "login"
        let script = """
        #!/bin/zsh -f
        /bin/rm -f -- "$0"
        cd "$HOME" || exit 1
        unset CLAUDECODE ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN OPENAI_API_KEY CODEX_API_KEY
        exec \(path) \(command)
        """
        do {
            try Data(script.utf8).write(to:file,options:.withoutOverwriting)
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:file.path)
            guard NSWorkspace.shared.open(file) else { throw CocoaError(.fileReadUnknown) }
            accessStates[engine] = .unknown
            accessHint[engine] = "Dopo l’accesso in Terminale, scegli Verifica."
        } catch {
            try? FileManager.default.removeItem(at:file)
            accessHint[engine] = "Apri Terminale ed esegui " + path + " " + command
        }
    }
}

struct AccessIndicator: View {
    @ObservedObject var s: Session
    let engine: Engine
    var missingModel = false
    var body: some View {
        let state = s.status(engine)
        let provider = engine.provider
        let display:AccessState = missingModel && !state.blocked ? .model : state
        HStack(spacing:8) {
            Image(systemName:display.symbol).foregroundStyle(display.color).accessibilityHidden(true)
            Text(display.label(engine)).foregroundStyle(.secondary)
            if state == .missing || state == .upgrade {
                Link(state == .missing ? "Installa CLI…" : "Aggiorna CLI…",destination:URL(string:provider.instructions)!)
            } else if engine.api {
                Button("Configura…") { s.configure(engine) }
            } else if state != .ok && state != .checking {
                Button("Accedi…") { s.login(engine) }
            }
            if state == .missing {
                Button("Rileva di nuovo") { s.objectWillChange.send() }
            } else {
                Button("Verifica") {
                    s.accessHint[engine] = nil
                    if engine.api { s.verifyAPI(provider) }
                    else { Task { await s.verifyCLI(engine) } }
                }.help(engine.api ? "Controlla l’elenco modelli. Una chiave nel Portachiavi può richiedere la password." :
                    engine == .claude ? "Controllo manuale di Claude Code. macOS potrebbe chiedere la password del Portachiavi." : "Controlla l’accesso di Codex")
            }
            if !engine.api, engine.installed, let plugin = s.checks[provider.id], plugin.installed == nil, s.phase.isEmpty {
                Button("Installa plugin…") { s.install(provider) }.disabled(s.scanning)
                    .help("Facoltativo per l’avvio dal client. L’app usa direttamente la CLI.")
            }
            if let hint = s.accessHint[engine] { Text(hint).foregroundStyle(.secondary).textSelection(.enabled) }
        }.font(.caption).buttonStyle(.link)
        .disabled(s.busy || s.configuring || state == .checking)
        .accessibilityElement(children:.contain)
        .accessibilityLabel(engine.title)
    }
}
