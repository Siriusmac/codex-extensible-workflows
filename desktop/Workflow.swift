import SwiftUI
import AppKit

let plugin = Bundle.main.resourceURL!.appendingPathComponent("marketplace/plugins/workflow")
let desktop = plugin.appendingPathComponent("desktop")
let helper = plugin.appendingPathComponent("bin/AnthropicKeychain")
struct ClaudeModel: Decodable, Identifiable { let id: String; let name: String }
let claudeModels = (try? JSONDecoder().decode([ClaudeModel].self, from:Data(contentsOf:plugin.appendingPathComponent("anthropic-models.json")))) ?? []
func isClaude(_ id:String) -> Bool { claudeModels.contains { $0.id == id } }
let home = FileManager.default.homeDirectoryForCurrentUser
let models: [String] = {
    let dir = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
    for name in ["models_cache.codex_work_desktop.json", "models_cache.json"] {
        if let data = try? Data(contentsOf: dir.appendingPathComponent(name)),
           let cache = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
           let rows = cache["models"] as? [[String:Any]] {
            return rows.filter { $0["visibility"] as? String == "list" }.compactMap { $0["slug"] as? String }
        }
    }
    return []
}()
struct Agent: Identifiable, Encodable {
    var id = UUID()
    var label: String
    var prompt: String
    var model = ""
    var enabled = true
    var valid: Bool { !label.trim.isEmpty && !prompt.trim.isEmpty }
}
extension String { var trim: String { trimmingCharacters(in: .whitespacesAndNewlines) } }
struct FormData: Encodable {
    var name = "Analisi del progetto"
    var goal = ""
    var tasks = [
        Agent(label: "Analista", prompt: "Esamina la struttura e individua i punti da modificare."),
        Agent(label: "Revisore", prompt: "Verifica i rischi di regressione e indica i test necessari.")
    ]
    var summary: Agent?
    var report = false
    var concurrency = 2
    var write = false
    var worktree = false
}
struct Event: Decodable {
    var state: String
    var index: Int?
    var text: String?
    var directory: String?
    var worktree: String?
}
let titles = ["running":"In corso", "failed":"Errore", "completed":"Completato", "stopped":"Interrotto", "waiting":"In attesa", "stopping":"Arresto in corso"]
@MainActor final class Session: ObservableObject {
    @Published var project = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("/") }).map { URL(fileURLWithPath:$0) } ?? home
    @Published var form = FormData()
    @Published var summary = Agent(label:"Sintesi finale", prompt:"Riassumi i risultati in italiano, indicando priorità e prossimi passi.")
    @Published var profile = "Profilo Anthropic"
    @Published var configuring = false
    func refreshProfile() {
        if let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !key.trim.isEmpty {
            profile = "Anthropic · Chiave da ambiente (prioritaria)"
            return
        }
        let proc = Process(), output = Pipe()
        proc.executableURL = helper
        proc.arguments = ["--profile"]
        proc.standardOutput = output
        do {
            try proc.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            profile = String(data:data,encoding:.utf8)?.trim ?? "Profilo non disponibile"
        } catch { profile = "Impossibile aprire il Portachiavi" }
    }
    func configure() {
        guard !busy && !configuring else { return }
        let proc = Process()
        proc.executableURL = helper
        proc.terminationHandler = { _ in
            Task { @MainActor in
                self.configuring = false
                self.refreshProfile()
                NSApp.activate(ignoringOtherApps:true)
            }
        }
        configuring = true
        do { try proc.run() }
        catch { configuring = false; profile = error.localizedDescription }
    }
    @Published var confirm = false
    @Published var showAction = false
    var action: String {
        let path = Bundle.main.executableURL!.path
        return "'" + path.replacingOccurrences(of:"'",with:"'\\''") + "' \"$PWD\""
    }
    @Published var phase = ""
    @Published var rows: [Event] = []
    @Published var log: [String] = []
    @Published var error = ""
    @Published var directory = ""
    @Published var worktree = ""
    private var input: Pipe?
    var agents: [Agent] { form.tasks.filter(\.enabled) }
    var plan: [Agent] { agents + (summary.enabled ? [summary] : []) }
    var busy: Bool { phase == "running" || phase == "stopping" }
    var ready: Bool { project != home && !form.name.trim.isEmpty && !form.goal.trim.isEmpty && !agents.isEmpty && plan.allSatisfy(\.valid) }
    var confirmation: String {
        var message = "\(plan.count) incarichi. "
        message += form.write ? "Il primo agente potrà modificare file. " : "Solo lettura. "
        if form.worktree { message += "Worktree separato. " }
        if agents.contains(where: { isClaude($0.model) }) {
            message += "Invio ad Anthropic di prompt, stato Git e possibili estratti di codice."
        }
        return message
    }
    func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.directoryURL = project
        if p.runModal() == .OK, let url = p.url { project = url; form.write = false }
    }
    func stop() {
        phase = "stopping"
        try? input?.fileHandleForWriting.write(contentsOf: Data("stop\n".utf8))
    }
    func start() {
        guard ready, !busy else { return }
        var config = form
        config.tasks = agents
        config.summary = summary.enabled ? summary : nil
        rows = plan.map { _ in Event(state:"waiting") }
        error = ""; log = []; directory = ""; worktree = ""
        phase = "running"
        let process = Process(), pipe = Pipe(), out = Pipe()
        input = pipe
        process.currentDirectoryURL = project
        process.standardInput = pipe
        process.standardOutput = out
        let env = ProcessInfo.processInfo.environment
        let paths = [env["CODEX_WORKFLOWS_NODE"] ?? "", "/opt/homebrew/bin/node", "/usr/local/bin/node",
                     home.appendingPathComponent(".cache/codex-runtimes/codex-primary-runtime/dependencies/node/bin/node").path]
        let node = paths.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath:$0) }
        process.executableURL = URL(fileURLWithPath:node ?? "/usr/bin/env")
        process.arguments = (node == nil ? ["node"] : []) + [desktop.appendingPathComponent("bridge.mjs").path]
        do {
            let data = try JSONEncoder().encode(config) + Data([10])
            try process.run()
            Task {
                do {
                    for try await line in out.fileHandleForReading.bytes.lines {
                        let event = try JSONDecoder().decode(Event.self, from:Data(line.utf8))
                        if let i = event.index, rows.indices.contains(i) {
                            rows[i] = event
                            if config.report { log.append(Date().formatted(date:.omitted,time:.standard) + "   " + plan[i].label + " · " + (titles[event.state] ?? event.state)) }
                        } else {
                            directory = event.directory ?? directory
                            worktree = event.worktree ?? worktree
                            if event.state != "running" {
                                error = event.text ?? ""
                                phase = event.state
                                return
                            }
                        }
                    }
                    error = "Il motore si è chiuso senza risultato. Verifica Node.js 22.19 o successivo."
                } catch let failure { error = failure.localizedDescription }
                phase = "failed"
            }
            try pipe.fileHandleForWriting.write(contentsOf:data)
        } catch let failure { phase = "failed"; error = failure.localizedDescription }
    }
}

struct AgentEditor: View {
    @Binding var agent: Agent
    var remove: (() -> Void)?
    var body: some View {
        VStack(spacing:8) {
            HStack {
                Toggle("Attivo", isOn:$agent.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                TextField("Ruolo", text:$agent.label).font(.headline).textFieldStyle(.plain)
                Spacer()
                Picker("Modello",selection:$agent.model) {
                    Text("Codex predefinito").tag("")
                    ForEach(models,id:\.self) { Text($0).tag($0) }
                    if remove != nil { Divider(); ForEach(claudeModels) { model in Text(model.name).tag(model.id) } }
                }.labelsHidden().frame(width:190).disabled(!agent.enabled)
                if let remove { Button(action:remove) { Image(systemName:"trash") }.buttonStyle(.borderless).help("Rimuovi agente") }
            }
            if agent.enabled {
                TextField("Scrivi la mansione",text:$agent.prompt,axis:.vertical).lineLimit(1...5)
            }
        }.padding(12).background(.background,in:RoundedRectangle(cornerRadius:12))
    }
}

struct Panel: View {
    @StateObject var s = Session()

    var setup: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Button("Impostazioni Anthropic…",systemImage:"key") { s.configure() }
                    .keyboardShortcut(",",modifiers:.command).disabled(s.configuring)
                Text(s.profile).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            TextField("Nome del workflow",text:$s.form.name).font(.title2.bold()).textFieldStyle(.plain)
            Text("Obiettivo").font(.headline)
            TextField("Quale risultato vuoi ottenere?", text:$s.form.goal,axis:.vertical).lineLimit(3...7)
                .textFieldStyle(.plain).padding(12).background(.background,in:RoundedRectangle(cornerRadius:12))
            HStack {
                Text("Agenti").font(.headline)
                Text("\(s.agents.count) attivi").foregroundStyle(.secondary)
                Spacer()
                Button("Aggiungi agente",systemImage:"plus") { s.form.tasks.append(Agent(label:"Agente \(s.form.tasks.count+1)",prompt:"")) }.disabled(s.form.tasks.count>=16)
            }
            ForEach($s.form.tasks) { $a in
                AgentEditor(agent:$a,remove:{ [id = a.id] in s.form.tasks.removeAll { $0.id == id } })
            }
            Text("Sintesi dei risultati").font(.headline)
            AgentEditor(agent:$s.summary)
            Divider()
            HStack {
                Stepper("In parallelo  \(s.form.concurrency)",value:$s.form.concurrency,in:1...16)
                Spacer()
                Toggle("Resoconto in diretta",isOn:$s.form.report)
            }
            Toggle("Crea un worktree Git separato da HEAD",isOn:$s.form.worktree)
            if let first = s.agents.first, !isClaude(first.model) {
                Toggle("Permetti al primo agente di modificare i file (" + first.label + ")",isOn:$s.form.write)
            }
            if s.form.write { Text("Gli altri agenti lavorano in parallelo e potrebbero vedere modifiche parziali.").foregroundStyle(.orange) }
            if s.agents.contains(where:{isClaude($0.model)}) {
                Label("Claude riceverà obiettivo, incarico, stato Git ed eventuali differenze o estratti richiesti. Solo lettura.",systemImage:"arrow.up.right.circle").foregroundStyle(.orange)
            }
        }.onChange(of:s.agents.first?.id) { _,_ in s.form.write = false }
         .onChange(of:s.agents.first?.model) { _,_ in s.form.write = false }
    }
    var tracking: some View {
        let count = s.rows.filter { ["completed","failed","stopped"].contains($0.state) }.count
        return VStack(alignment:.leading,spacing:16) {
            Text(s.form.name).font(.title2.bold())
            Text(s.form.goal).foregroundStyle(.secondary).textSelection(.enabled)
            HStack { Text(titles[s.phase] ?? s.phase).font(.headline); Spacer(); Text("\(count) di \(s.rows.count) conclusi").monospacedDigit() }
            ProgressView(value:Double(count),total:Double(s.rows.count))
            ForEach(s.rows.indices,id:\.self) { i in
                let event = s.rows[i]
                let agent = s.plan[i]
                VStack(alignment:.leading, spacing:8) {
                    HStack {
                        if event.state == "running" { ProgressView().controlSize(.small) }
                        else { Image(systemName:event.state == "completed" ? "checkmark.circle.fill" : event.state == "failed" ? "exclamationmark.triangle" : "circle").foregroundStyle(event.state == "completed" ? Color.green : Color.secondary) }
                        Text(agent.label).bold()
                        Text(agent.model.isEmpty ? "Codex" : agent.model).foregroundStyle(.secondary)
                        Spacer()
                        Text(event.state == "waiting" && !s.busy ? "Non avviato" : titles[event.state] ?? event.state)
                    }
                    if let text = event.text, !s.busy || s.form.report {
                        Text(text).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }
                }.padding(14).background(.background,in:RoundedRectangle(cornerRadius:12))
            }
            if !s.error.isEmpty { Text(s.error).foregroundStyle(.red).textSelection(.enabled) }
            if !s.log.isEmpty { Text(s.log.joined(separator:"\n")).font(.callout.monospaced()).textSelection(.enabled) }
            if !s.directory.isEmpty { Button("Mostra esecuzione nel Finder") { NSWorkspace.shared.open(URL(fileURLWithPath:s.directory)) } }
            if !s.worktree.isEmpty { Button("Apri worktree") { NSWorkspace.shared.open(URL(fileURLWithPath:s.worktree)) } }
        }
    }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:38,height:38)
                VStack(alignment:.leading) {
                    Text("Workflow").font(.headline)
                    Text(s.project == home ? "Seleziona un progetto" : s.project.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(s.project.path)
                }
                Spacer()
                if s.phase.isEmpty {
                    Button("Azione Codex",systemImage:"plus.rectangle.on.folder") { s.showAction = true }
                        .popover(isPresented:$s.showAction) {
                            VStack(alignment:.leading,spacing:12) {
                                Text("Avvio dalla barra del progetto").font(.headline)
                                Text("Nelle impostazioni dell’ambiente locale di Codex aggiungi un’azione chiamata Workflow. Incolla questo comando e salva.")
                                Text(s.action).font(.body.monospaced()).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                                Button("Copia comando",systemImage:"doc.on.doc") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(s.action,forType:.string)
                                    s.showAction = false
                                }
                            }.padding(18).frame(width:380)
                        }
                    Button("Cambia progetto…") { s.choose() }
                }
            }.padding(20)
            Divider()
            ScrollView { Group { if s.phase.isEmpty { setup } else { tracking } }.padding(20).frame(maxWidth:.infinity,alignment:.leading) }.background(Color(nsColor:.controlBackgroundColor).opacity(0.35)).background(Color.primary.opacity(0.045))
            Divider()
            HStack {
                if s.phase.isEmpty {
                    Text(s.project == home ? "Scegli una cartella con Cambia progetto." : !s.ready ? "Completa nome, obiettivo e almeno un incarico attivo." : s.form.write ? "Scrittura nel progetto abilitata" : "Solo lettura").foregroundStyle(.secondary)
                    Spacer()
                    Button("Avvia workflow", systemImage:"play.fill") { s.confirm = true }.disabled(!s.ready || s.configuring).buttonStyle(.borderedProminent)
                } else if s.busy {
                    Text("Mantieni aperta la finestra durante l’esecuzione.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Interrompi",role:.destructive) { s.stop() }.disabled(s.phase == "stopping")
                } else {
                    Spacer()
                    Button("Torna alla configurazione") { s.phase = "" }
                }
            }.padding(18)
        }.frame(minWidth:600,minHeight:520).interactiveDismissDisabled(s.busy).onAppear { s.refreshProfile() }
        .alert("Avviare il workflow in \(s.project.lastPathComponent)?",isPresented:$s.confirm) {
            Button("Annulla",role:.cancel) {}
            Button("Avvia") { s.start() }
        } message: {
            Text(s.confirmation)
        }
    }
}
class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps:true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
}
@main struct Workflows: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Window("Codex Extensible Workflows",id:"workflow") { Panel() }
            .defaultSize(width:730,height:790).restorationBehavior(.disabled)
    }
}
