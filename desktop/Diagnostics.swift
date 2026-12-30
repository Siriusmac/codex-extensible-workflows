import SwiftUI

enum LocalCheck {
    static func output(_ binary:URL,_ args:[String]) -> Data? {
        let proc = Process(), pipe = Pipe()
        proc.executableURL = binary
        proc.currentDirectoryURL = home
        proc.arguments = args
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return proc.terminationStatus == 0 ? data : nil
    }
    static func plugin(_ provider:Provider,_ action:String) -> PluginStatus? {
        guard let cli = provider.cli.executable else { return nil }
        let path = Bundle.main.resourceURL!.appendingPathComponent("plugin-manager.mjs").path
        let (node,prefix) = nodeCommand()
        guard let data = output(node,prefix + [path,provider.id,cli,action]) else { return nil }
        return try? JSONDecoder().decode(PluginStatus.self,from:data)
    }
}

extension Session {
    func inspect(_ provider:Provider, action:String = "scan") async {
        let status = await Task.detached { LocalCheck.plugin(provider,action) }.value
        checks[provider.id] = status
        installStatus[provider.id] = status?.message ?? (status == nil && provider.cli.installed ? "Verifica non riuscita. Controlla la CLI e Node.js." : nil)
    }
    func install(_ provider:Provider) {
        guard !scanning,!configuring,phase.isEmpty,provider.cli.installed else { return }
        configuring = true
        installStatus[provider.id] = "Installazione in corso…"
        Task {
            await inspect(provider,action:"install")
            configuring = false
        }
    }
    func verifyAPI(_ provider:Provider) {
        guard !configuring,!busy else { return }
        configuring = true
        apiStatus[provider.id] = "Verifica in corso…"
        Task {
            let code = await Task.detached {
                LocalCheck.output(helper,["--probe-"+provider.id]).flatMap{ Int(String(decoding:$0,as:UTF8.self).trim) }
            }.value
            profiles[provider.api] = profile(provider.api)
            switch code {
            case 200: accessStates[provider.api] = .ok
            case 0,401,403: accessStates[provider.api] = .key
            case 429: accessStates[provider.api] = .limited
            default: accessStates[provider.api] = .unknown
            }
            switch code {
            case 200: apiStatus[provider.id] = "Accesso all’elenco dei modelli verificato"
            case 401,403: apiStatus[provider.id] = "Accesso negato. Verifica chiave e permessi."
            case 429: apiStatus[provider.id] = "Limite di richieste raggiunto"
            case 0: apiStatus[provider.id] = "Chiave non disponibile"
            default: apiStatus[provider.id] = "Connessione non verificata"
            }
            configuring = false
        }
    }
    func checkAll(atLaunch:Bool = false) {
        guard !scanning,!configuring,phase.isEmpty else { return }
        let automatic = atLaunch && UserDefaults.standard.bool(forKey:"autoPlugins")
        let network = !atLaunch || UserDefaults.standard.bool(forKey:"checkReleases")
        scanning = true
        if automatic { configuring = true }
        Task {
            for p in Provider.all {
                // Claude CLI commands can prompt for their own login keychain.
                if p.cli == .claude && p.preferred.api { continue }
                let update = atLaunch && automatic && !p.preferred.api
                let action = p.cli == .claude ? (update ? "passive-auto" : "passive") : (update ? "auto" : "scan")
                await inspect(p,action:action)
            }
            if automatic {
                configuring = false
                if !installStatus.isEmpty {
                    startupNotice = Provider.all.compactMap { p in installStatus[p.id].map { p.name + " · " + $0 } }.joined(separator:"  ")
                }
            }
            scanning = false
            if network && !checkingGitHub {
                checkingGitHub = true
                defer { checkingGitHub = false }
                releaseStatus = "Controllo GitHub…"
                release = nil
                do {
                    if let latest = try await Release.latest() {
                        if latest.newer(than:Release.current) {
                            release = latest
                            if atLaunch {
                                startupNotice = [startupNotice,"Extensible Workflows " + latest.version + " disponibile."].compactMap{$0}.joined(separator:"  ")
                            }
                            releaseStatus = "Disponibile " + latest.version + (latest.package == nil ? " · Download manuale" : "")
                        } else if latest.version == Release.current && !latest.draft && !latest.prerelease {
                            releaseStatus = "App aggiornata · " + Release.current
                        } else { releaseStatus = "Nessuna versione più recente" }
                    } else { releaseStatus = "Nessuna release pubblica accessibile" }
                } catch { releaseStatus = "GitHub non raggiungibile o risposta non valida" }
            }
        }
    }
    func upgradeApp() {
        let fm = FileManager.default
        let app = Bundle.main.bundleURL
        guard phase.isEmpty,!gitBusy,!configuring,let latest = release,latest.package != nil else { return }
        guard app.path == home.appendingPathComponent("Applications/Extensible Workflows.app").path,
              app.resolvingSymlinksInPath().path == app.path else {
            releaseStatus = "Aggiorna dalla copia installata in ~/Applications."
            return
        }
        let staging = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let backup = app.deletingLastPathComponent().appendingPathComponent("Workflow-backup."+UUID().uuidString)
        let original = backup.appendingPathComponent(app.lastPathComponent)
        configuring = true
        releaseStatus = "Download e verifica…"
        Task {
            defer { configuring = false; try? fm.removeItem(at:staging) }
            do {
                try fm.createDirectory(at:staging,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                let next = try await latest.prepare(in:staging)
                try fm.createDirectory(at:backup,withIntermediateDirectories:false)
                try fm.moveItem(at:app,to:original)
                do {
                    try fm.moveItem(at:next,to:app)
                    let config = NSWorkspace.OpenConfiguration()
                    config.createsNewApplicationInstance = true
                    _ = try await NSWorkspace.shared.openApplication(at:app,configuration:config)
                    NSApp.terminate(nil)
                } catch {
                    if fm.fileExists(atPath:app.path) { try fm.moveItem(at:app,to:backup.appendingPathComponent("Incompleta.app")) }
                    try fm.moveItem(at:original,to:app)
                    releaseStatus = "Aggiornamento annullato. Versione precedente ripristinata."
                }
            } catch {
                releaseStatus = fm.fileExists(atPath:original.path) ? "Ripristino manuale da " + backup.path : "Aggiornamento non riuscito. App invariata."
            }
        }
    }
}

struct Diagnostics: View {
    @ObservedObject var s: Session
    @AppStorage("checkReleases") private var startup = false
    @AppStorage("autoPlugins") private var automatic = false
    var body: some View {
        Form {
            Section("Extensible Workflows · " + Release.current) {
                Toggle("Controlla GitHub all’avvio",isOn:$startup)
                Toggle("Aggiorna automaticamente i plugin attivi all’avvio",isOn:$automatic)
                HStack {
                    Text(s.scanning ? "Controllo dei plugin…" : s.releaseStatus ?? "Controllo locale dei plugin all’avvio").foregroundStyle(.secondary)
                    Spacer()
                    Button("Verifica ora") { s.checkAll() }.disabled(s.scanning || s.checkingGitHub)
                }
                if !s.scanning && s.release?.package != nil {
                    Button("Aggiorna e riavvia…") { s.approveUpgrade = true }
                }
                Link("Release su GitHub",destination:Release.page)
            }
            ForEach(Provider.all) { provider in
                Section(provider.name) {
                    let state = s.checks[provider.id]
                    LabeledContent(provider.cli.title, value:state.map{"CLI "+$0.cli} ?? (provider.cli.installed ? "CLI rilevata" : "CLI non trovata"))
                    if !provider.preferred.api {
                        AccessIndicator(s:s,engine:provider.cli)
                        if provider.cli == .claude && provider.cli.installed {
                            Button("Controlla plugin con Claude Code…") {
                                s.scanning = true
                                Task { await s.inspect(provider); s.scanning = false }
                            }.disabled(s.scanning).help("Avvia la CLI. macOS potrebbe richiedere il Portachiavi.")
                        }
                    }
                    if let state {
                        LabeledContent("Plugin · " + state.summary,value:(state.installed ?? "—")+"  /  inclusa "+state.available)
                        ForEach(state.duplicates,id:\.self) { item in
                            Label("Altra copia · " + item,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                        }
                        if let path = state.backup { Button("Mostra backup") { NSWorkspace.shared.open(URL(fileURLWithPath:path)) } }
                        if !provider.preferred.api && (state.installed == nil || state.outdated && state.active) {
                            Button(state.installed == nil ? "Installa plugin" : "Aggiorna plugin") { s.install(provider) }
                        }
                    }
                    if let msg = s.installStatus[provider.id] { Text(msg).textSelection(.enabled) }
                    HStack {
                        Text(s.apiStatus[provider.id] ?? s.profiles[provider.api] ?? "API").foregroundStyle(.secondary)
                        Spacer()
                        Button("Verifica API") { s.verifyAPI(provider) }.help("Richiede solo l’elenco dei modelli, senza codice o prompt.")
                    }
                }
            }
        }.formStyle(.grouped).disabled(s.configuring || !s.phase.isEmpty)
        .alert("Installare la nuova versione?",isPresented:$s.approveUpgrade) {
            Button("Annulla",role:.cancel) {}
            Button("Installa e riavvia") { s.upgradeApp() }
        } message: { Text("L’app verrà riavviata. Le bozze in memoria andranno perse. La versione precedente sarà conservata in ~/Applications.") }
    }
}
