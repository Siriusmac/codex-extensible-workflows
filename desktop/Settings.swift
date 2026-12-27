import SwiftUI

struct Provider: Identifiable {
    let id: String
    let name: String
    let cli: Engine
    let api: Engine
    let download: String
    let downloadTitle: String
    let instructions: String
    let marketplace: String
    let pluginID: String
    var key: String { "access." + id }
    var preferred: Engine { UserDefaults.standard.bool(forKey:key) ? api : cli }
    static let all = [
        Provider(id:"openai",name:"OpenAI",cli:.codex,api:.openai,download:"https://chatgpt.com/download/",
                 downloadTitle:"Scarica ChatGPT con Codex",instructions:"https://developers.openai.com/codex/cli/",
                 marketplace:"marketplace",pluginID:"codex-extensible-workflows@workflow-desktop"),
        Provider(id:"anthropic",name:"Anthropic",cli:.claude,api:.anthropic,download:"https://claude.com/download",
                 downloadTitle:"Scarica Claude per Mac",instructions:"https://code.claude.com/docs/en/setup",
                 marketplace:"claude-marketplace",pluginID:"workflow@workflow-desktop")
    ]
}

extension Session {
    func changeAccess(_ provider:Provider, api:Bool) {
        guard phase.isEmpty else { return }
        UserDefaults.standard.set(api,forKey:provider.key)
        applyAccess(provider)
        if provider.cli == .claude {
            checks[provider.id] = nil
            installStatus[provider.id] = nil
            if !api { Task { await inspect(provider,action:"passive") } }
        }
    }
    func applyAccess(_ provider:Provider) {
        func update(_ agent:inout Agent) {
            guard agent.engine == provider.cli || agent.engine == provider.api else { return }
            agent.select(provider.preferred)
        }
        for i in form.tasks.indices { update(&form.tasks[i]) }
        update(&summary)
        update(&verifier)
        if !availableWriters.contains(executor.engine) {
            executor.enabled = false
            executor.select(availableWriters.first ?? .codex)
        }
    }

}

struct ProviderSettings: View {
    @ObservedObject var s: Session
    let provider: Provider
    @AppStorage private var api: Bool
    init(s: Session, provider:Provider) {
        self.s = s
        self.provider = provider
        _api = AppStorage(wrappedValue:false,provider.key)
    }
    var body: some View {
        Section(provider.name) {
            Picker("Accesso",selection:Binding(get:{api},set:{s.changeAccess(provider,api:$0)})) {
                Text("Plugin · " + provider.cli.title).tag(false)
                Text("API").tag(true)
            }.pickerStyle(.segmented)
            if api {
                HStack {
                    Text("Chiave API")
                    Spacer()
                    Text(s.profiles[provider.api] ?? "").foregroundStyle(.secondary)
                    Button("Configura…") { s.configure(provider.api) }
                }
                Text("API a consumo per analisi, sintesi e verifica. Le modifiche richiedono un ambiente CLI.").font(.callout).foregroundStyle(.secondary)
            } else {
                LabeledContent(provider.cli.installed ? "CLI rilevata" : "CLI non trovata") {
                    Button("Installa o aggiorna plugin") { s.install(provider) }.disabled(!provider.cli.installed || s.scanning)
                }
                if let check = s.checks[provider.id] {
                    Text("Plugin " + (check.installed ?? "—") + " · " + check.summary + (check.duplicates.isEmpty ? "" : " · Altre copie rilevate")).foregroundStyle(.secondary)
                }
                if let status = s.installStatus[provider.id] { Text(status).font(.callout) }
                Link(provider.downloadTitle,destination:URL(string:provider.download)!)
                Link("Guida alla CLI " + provider.cli.title,destination:URL(string:provider.instructions)!)
                if provider.cli == .claude {
                    Text("L’accesso si verifica solo su richiesta. Claude Code può chiedere il Portachiavi durante l’accesso o il lavoro.").font(.callout).foregroundStyle(.secondary)
                    Text("Claude Desktop può richiedere l’installazione separata di Claude Code 2.1.248 o successivo.").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(!s.phase.isEmpty || s.configuring)
    }
}

struct AppSettings: View {
    @ObservedObject var s: Session
    var body: some View {
        TabView(selection:$s.settingsTab) {
        Form {
            if !s.phase.isEmpty { Text("Torna alla configurazione del workflow per modificare l’accesso.") }
            ForEach(Provider.all) { provider in ProviderSettings(s:s,provider:provider) }
            Text("La scelta vale per tutti i progetti. Il plugin permette anche l’avvio dal client. Passare alle API lascia installati i plugin esistenti.").font(.callout).foregroundStyle(.secondary)
        }.formStyle(.grouped).tabItem { Label("Modelli",systemImage:NSImage(systemSymbolName:"apple.intelligence",accessibilityDescription:nil) == nil ? "camera.macro" : "apple.intelligence") }.tag(0)
            Diagnostics(s:s).tabItem { Label("Aggiornamento",systemImage:"arrow.triangle.2.circlepath") }.tag(1)
        }.frame(width:610,height:570)
         .navigationTitle("Impostazioni").onAppear { s.refreshProfile() }
    }
}
