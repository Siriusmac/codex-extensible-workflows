import SwiftUI
import AppKit

let plugin = Bundle.main.resourceURL!.appendingPathComponent("marketplace/plugins/workflow")
let desktop = plugin.appendingPathComponent("desktop")
let helper = plugin.appendingPathComponent("bin/AnthropicKeychain")
struct ClaudeModel: Decodable, Identifiable { let id: String; let name: String }
let claudeModels = (try? JSONDecoder().decode([ClaudeModel].self, from:Data(contentsOf:plugin.appendingPathComponent("anthropic-models.json")))) ?? []
enum Engine: String, Encodable, CaseIterable {
    case codex, claude, openai, anthropic
    var title: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .openai: "OpenAI API"
        case .anthropic: "Anthropic API"
        }
    }
    var api: Bool { self == .openai || self == .anthropic }
    var installed: Bool { api || executable != nil }
    var executable: String? {
        if api { return nil }
        let env = ProcessInfo.processInfo.environment
        let paths = self == .codex
            ? [env["CODEX_BIN"], "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex", "/Applications/ChatGPT.app/Contents/Resources/codex", "/Applications/Codex.app/Contents/Resources/codex"]
            : [env["CLAUDE_BIN"],home.path + "/.local/bin/claude",home.path + "/.claude/local/claude"]
        let search = ("/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "")).split(separator:":").map { String($0) + "/" + rawValue }
        return (paths.compactMap{$0} + search).first { FileManager.default.isExecutableFile(atPath:$0) }
    }
}
let home = FileManager.default.homeDirectoryForCurrentUser
func nodeCommand() -> (URL,[String]) {
        let env = ProcessInfo.processInfo.environment
        let paths = [env["CODEX_WORKFLOWS_NODE"] ?? "", "/opt/homebrew/bin/node", "/usr/local/bin/node",
                     home.appendingPathComponent(".cache/codex-runtimes/codex-primary-runtime/dependencies/node/bin/node").path]
        let node = paths.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath:$0) }
        return (URL(fileURLWithPath:node ?? "/usr/bin/env"),node == nil ? ["node"] : [])
}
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
    var engine = Provider.all[0].preferred
    mutating func select(_ value:Engine) {
        guard value != engine else { return }
        engine = value
        model = value == .anthropic ? (claudeModels.first?.id ?? "") : ""
    }
    var model = ""
    var enabled = true
    var valid: Bool { !label.trim.isEmpty && !prompt.trim.isEmpty && (!engine.api || !model.trim.isEmpty) && engine.installed }
}
extension String { var trim: String { trimmingCharacters(in: .whitespacesAndNewlines) } }
struct FollowUp: Encodable {
    let action = "continue"
    let executor: Agent?
    let verifier: Agent?
}
struct Restore: Encodable {
    let id: String
    let owner: String?
    let reports: [String]
}
struct FormData: Encodable {
    var publishOrigin: String?
    var restore: Restore?
    let allowFollowUp = true
    var name = "Analisi del progetto"
    var goal = ""
    var tasks = [
        Agent(label: "Analista", prompt: "Esamina la struttura e individua i punti da modificare."),
        Agent(label: "Revisore", prompt: "Verifica i rischi di regressione e indica i test necessari.")
    ]
    var summary: Agent?
    var report = false
    var concurrency = 2
    var executor: Agent?
    var verifier: Agent?
    var worktree = false
}
struct Consumption: Decodable {
    var input = 0, output = 0, cached = 0, reported = 0, priced = 0
    var usd = 0.0
    var partial = false, hint = false

    mutating func add(_ other: Consumption) {
        input += other.input
        output += other.output
        cached += other.cached
        reported += other.reported
        priced += other.priced
        usd += other.usd
        partial = partial || other.partial
        hint = hint || other.hint
    }
    var summary: String {
        guard reported > 0 else { return "Consumi non comunicati" }
        var result = (input + output).formatted() + " token" + (partial ? " rilevati · dati parziali" : "")
        if priced == 0 { return result + " · costo non disponibile" }
        let amount = usd > 0 && usd < 0.0001 ? "< 0,0001" : usd.formatted(.number.precision(.fractionLength(2...4)))
        result += " · " + (priced < reported || partial ? "stima parziale" : "stima API") + " ≈ " + amount + " USD"
        return result + (hint ? " (modello da configurazione)" : "")
    }
}
struct Publication: Decodable {
    let branch: String
    let files: [String]
    let commit: String?
}
struct Event: Decodable {
    var publication: Publication?
    var gitNotice: String?
    var usage: Consumption?
    var state: String
    var retryable: Bool?
    var followUp: Bool?
    var index: Int?
    var text: String?
    var directory: String?
    var worktree: String?
}
let titles = ["approval":"In attesa di conferma","running":"In corso", "failed":"Errore", "completed":"Completato", "stopped":"Interrotto", "waiting":"In attesa", "stopping":"Arresto in corso"]
@MainActor final class Session: ObservableObject {
    @Published var project = home
    @Published var projects = Project.load() {
        didSet { if let data = try? JSONEncoder().encode(projects) { UserDefaults.standard.set(data,forKey:"projects") } }
    }
    @Published var edit: Project?
    @Published var pending: [String:[PendingReview]] = [:]
    @Published var issuesProject: Project?
    func refreshPending(_ item:Project) async {
        let found = await Task.detached(priority:.utility) { item.pending() }.value
        guard !Task.isCancelled, let current = projects.first(where:{$0.id == item.id}) else { return }
        let hidden = Set(current.archived ?? [])
        pending[item.path] = found.filter { !hidden.contains($0.id) }
    }
    private var beforeRestore: (FormData,Agent,Agent,Agent)?
    func archive(_ id: String) {
        guard let i = projects.firstIndex(where:{$0.path == project.path}) else { return }
        projects[i].archived = (projects[i].archived ?? []) + [id]
        pending[project.path]?.removeAll { $0.id == id }
    }
    func reopen(_ review: PendingReview) {
        guard phase.isEmpty, !configuring else { return }
        func agent(_ step:PendingReview.Step) -> Agent {
            Agent(label:step.options.label,prompt:step.prompt,engine:Engine(rawValue:step.options.engine) ?? .codex,model:step.options.model ?? "")
        }
        beforeRestore = (form,summary,executor,verifier)
        form = FormData()
        form.name = review.name
        form.goal = review.goal
        form.tasks = review.tasks.map(agent)
        form.restore = Restore(id:review.id,owner:review.owner,reports:review.reports)
        form.worktree = review.owner != nil
        summary = review.summary.map(agent) ?? Session.newSummary()
        summary.enabled = review.summary != nil
        executor = Session.newExecutor()
        verifier = review.verifier.map(agent) ?? Session.newVerifier()
        start()
    }
    @Published var installStatus: [String:String] = [:]
    var drafts: [String:(FormData,Agent,Agent,Agent)] = [:]
    init() {
        if let path = CommandLine.arguments.dropFirst().first(where:{ $0.hasPrefix("/") }) {
            let folder = URL(fileURLWithPath:path).resolvingSymlinksInPath()
            if folder.path != home.path {
                saveProject(projects.first(where:{$0.path == folder.path}) ?? Project(path:folder.path,github:Project.origin(folder)))
            }
        } else {
            let last = UserDefaults.standard.string(forKey:"selectedProject")
            openProject(projects.first(where:{$0.path == last})?.path ?? projects.first?.path)
        }
    }
    @Published var form = FormData()
    @Published var summary = Session.newSummary()
    static func newSummary() -> Agent { Agent(label:"Sintesi finale", prompt:"Riassumi i risultati in italiano, indicando priorità e prossimi passi.") }
    @Published var executor = Session.newExecutor()
    static func newExecutor() -> Agent { Agent(label:"Esecutore", prompt:"Applica le correzioni motivate dalle analisi, limitandoti all’obiettivo. Descrivi i file modificati.", enabled:false) }
    @Published var verifier = Session.newVerifier()
    static func newVerifier() -> Agent { Agent(label:"Collaudatore", prompt:"Controlla il diff e le regressioni. Distingui i controlli effettuati dai test ancora necessari.", enabled:false) }
    @Published var retryable = false
    @Published var target = ""
    @Published var accessStates: [Engine:AccessState] = [:]
    @Published var checkingAccess: Set<Engine> = []
    @Published var accessHint: [Engine:String] = [:]
    @Published var profiles: [Engine:String] = [:]
    @Published var configuring = false
    @Published var checks: [String:PluginStatus] = [:]
    @Published var apiStatus: [String:String] = [:]
    @Published var settingsTab = 0
    @Published var startupNotice: String?
    @Published var scanning = false
    @Published var checkingGitHub = false
    @Published var releaseStatus: String?
    @Published var release: Release?
    @Published var approveUpgrade = false
    var started = false
    func refreshProfile() {
        for engine in [Engine.anthropic,.openai] { profiles[engine] = profile(engine) }
    }
    func profile(_ engine:Engine) -> String {
        if let key = ProcessInfo.processInfo.environment[engine.rawValue.uppercased() + "_API_KEY"], !key.trim.isEmpty {
            return "Chiave da ambiente (prioritaria)"
        }
        let proc = Process(), output = Pipe()
        proc.executableURL = helper
        proc.arguments = [engine == .openai ? "--openai-profile" : "--profile"]
        proc.standardOutput = output
        do {
            try proc.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            return String(data:data,encoding:.utf8)?.trim ?? "Profilo non disponibile"
        } catch { return "Profilo API non disponibile" }
    }
    func configure(_ engine:Engine) {
        guard !busy && !configuring else { return }
        let proc = Process()
        proc.executableURL = helper
        if engine == .openai { proc.arguments = ["--openai"] }
        proc.terminationHandler = { _ in
            Task { @MainActor in
                self.configuring = false
                self.apiStatus[engine.rawValue] = nil
                self.accessStates[engine] = nil
                self.refreshProfile()
                NSApp.activate(ignoringOtherApps:true)
            }
        }
        configuring = true
        do { try proc.run() }
        catch { configuring = false; profiles[engine] = error.localizedDescription }
    }
    @Published var publication: Publication?
    @Published var showPublication = false
    @Published var commitMessage = ""
    @Published var gitNotice = ""
    @Published var gitBusy = false
    func publish() {
        guard phase == "completed", !gitBusy, publication != nil, let input,
              selected?.repositoryAccess == "write", !commitMessage.trim.isEmpty else { return }
        do {
            let data = try JSONEncoder().encode(["action":"publish","message":commitMessage.trim])
            try input.fileHandleForWriting.write(contentsOf:data + Data([10]))
            gitBusy = true
            gitNotice = "Aggiornamento del branch locale e pubblicazione su GitHub…"
        } catch { gitNotice = "Sessione chiusa. Controlla il repository locale." }
        showPublication = false
    }
    func syncRepository() {
        guard let item = selected, item.repositoryAccess != "off", phase.isEmpty, !gitBusy, !configuring else { return }
        gitBusy = true
        gitNotice = "Controllo del branch su GitHub…"
        let (node,prefix) = nodeCommand()
        let args = prefix + [desktop.appendingPathComponent("repository.mjs").path,item.github]
        Task {
            let result = await Task.detached {
                let proc = Process(), pipe = Pipe()
                proc.executableURL = node
                proc.arguments = args
                proc.currentDirectoryURL = item.folder
                proc.standardInput = FileHandle.nullDevice
                proc.standardOutput = pipe
                proc.standardError = FileHandle.nullDevice
                do { try proc.run() } catch { return "Impossibile avviare Node.js." }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                return String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
            }.value
            gitBusy = false
            gitNotice = result.isEmpty ? "Aggiornamento non confermato. Controlla Git." : result
        }
    }
    @Published var followUpAvailable = false
    @Published var showFollowUp = false
    @Published var nextEditor = Session.newExecutor()
    @Published var nextCheck = Session.newVerifier()
    func prepareFollowUp() {
        nextEditor = executor
        if let writer = availableWriters.first, !availableWriters.contains(nextEditor.engine) { nextEditor.select(writer) }
        nextEditor.enabled = canEdit
        nextCheck = form.restore == nil ? verifier : Session.newVerifier()
        nextCheck.id = UUID()
        nextCheck.enabled = canVerify
        showFollowUp = true
    }
    @Published var additions: [Agent] = []
    private var addedWriter: Agent?
    var writer: Agent? { executor.enabled ? executor : addedWriter }
    var canEdit: Bool { writer == nil && !availableWriters.isEmpty }
    var canVerify: Bool {
        if additions.isEmpty { return !verifier.enabled }
        return additions.last?.id == addedWriter?.id
    }
    func continueReview(_ request:FollowUp) {
        guard phase == "completed", followUpAvailable, let input else { return }
        let steps = [request.executor, request.verifier].compactMap { $0 }
        guard !steps.isEmpty, permits(steps) else { return }
        do {
            try input.fileHandleForWriting.write(contentsOf:JSONEncoder().encode(request) + Data([10]))
            if let editor = request.executor { addedWriter = editor }
            additions += steps
            rows += steps.map { _ in Event(state:"waiting") }
            followUpAvailable = false
            phase = "running"
            error = ""
        } catch { self.error = "Sessione non disponibile. I risultati restano consultabili." }
    }
    @Published var confirm = false
    @Published var showAction = false
    var action: String {
        let path = Bundle.main.executableURL!.path
        return "'" + path.replacingOccurrences(of:"'",with:"'\\''") + "' \"$PWD\""
    }
    @Published var consumption: [Int:Consumption] = [:]
    @Published var phase = ""
    @Published var rows: [Event] = []
    @Published var log: [String] = []
    @Published var error = ""
    @Published var directory = ""
    @Published var worktree = ""
    private var input: Pipe?
    var agents: [Agent] { form.tasks.filter(\.enabled) }
    var plan: [Agent] { agents + [summary,executor,verifier].filter(\.enabled) + additions }
    var busy: Bool { gitBusy || phase == "approval" || phase == "running" || phase == "stopping" }
    var ready: Bool { selected?.available == true && (!executor.enabled || availableWriters.contains(executor.engine)) && !form.name.trim.isEmpty && !form.goal.trim.isEmpty && !agents.isEmpty && permits(plan) }
    var preauthorized: Bool { !form.worktree && selected?.trustedOrigin == selected?.github && selected?.trustedOrigin != nil }
    var confirmation: String {
        var message = "\(plan.count) incarichi. "
        message += executor.enabled ? (preauthorized ? "L’avvio autorizza le modifiche locali. " : "Chiederò conferma prima delle modifiche. ") : "Solo lettura. "
        if form.worktree { message += "Worktree separato da HEAD, senza modifiche locali. " }
        let choices = Engine.allCases.filter { engine in plan.contains { $0.engine == engine } }
        message += "Obiettivo, codice e risultati possono essere condivisi con " + choices.map(\.title).joined(separator:", ") + "."
        if choices.contains(where: \.api) { message += " Le API sono a consumo." }
        return message
    }
    func command(_ value:String) {
        do {
            try input?.fileHandleForWriting.write(contentsOf:Data((value+"\n").utf8))
            phase = "running"
            if value == "retry" {
                retryable = false
                error = ""
                rows = rows.map { $0.state == "completed" ? $0 : Event(state:"waiting") }
            }
        } catch let failure { phase = "failed"; error = failure.localizedDescription }
    }
    func reset() {
        guard !gitBusy else { return }
        publication = nil
        gitNotice = ""
        try? input?.fileHandleForWriting.close()
        input = nil
        if let saved = beforeRestore {
            (form,summary,executor,verifier) = saved
            beforeRestore = nil
        }
        followUpAvailable = false
        additions = []
        addedWriter = nil
        rows = []
        phase = ""
        retryable = false
    }
    func stop() {
        phase = "stopping"
        try? input?.fileHandleForWriting.write(contentsOf: Data("stop\n".utf8))
    }
    func start() {
        guard ready || form.restore != nil, !busy, !configuring else { return }
        var config = form
        config.publishOrigin = selected?.repositoryAccess == "write" ? selected?.github : nil
        gitNotice = ""
        publication = nil
        commitMessage = String(("Correzioni · " + form.name.trim).prefix(500))
        config.tasks = agents
        config.summary = summary.enabled ? summary : nil
        config.executor = executor.enabled ? executor : nil
        config.verifier = verifier.enabled ? verifier : nil
        consumption = [:]
        rows = config.restore?.reports.map { Event(state:"completed",text:$0) } ?? plan.map { _ in Event(state:"waiting") }
        error = ""; log = []; directory = ""; worktree = ""
        phase = "running"
        let process = Process(), pipe = Pipe(), out = Pipe()
        input = pipe
        process.currentDirectoryURL = project
        var environment = ProcessInfo.processInfo.environment
        environment["CODEX_BIN"] = Engine.codex.executable
        environment["CLAUDE_BIN"] = Engine.claude.executable
        process.environment = environment
        process.standardInput = pipe
        process.standardOutput = out
        let (node,prefix) = nodeCommand()
        process.executableURL = node
        process.arguments = prefix + [desktop.appendingPathComponent("bridge.mjs").path]
        do {
            let data = try JSONEncoder().encode(config) + Data([10])
            try process.run()
            Task {
                do {
                    for try await line in out.fileHandleForReading.bytes.lines {
                        guard input === pipe else { return }
                        let event = try JSONDecoder().decode(Event.self, from:Data(line.utf8))
                        if let i = event.index, rows.indices.contains(i) {
                            if let usage = event.usage {
                                consumption[i] = usage
                                continue
                            }
                            if rows[i].state == "completed" && event.state == "completed" { continue }
                            if rows[i].state == "running" { noteAccess(plan[i].engine,event:event) }
                            rows[i] = event
                            if config.report { log.append(Date().formatted(date:.omitted,time:.standard) + "   " + plan[i].label + " · " + (titles[event.state] ?? event.state)) }
                        } else {
                            if event.state == "published" || event.state == "publishFailed" {
                                gitBusy = false
                                gitNotice = event.text ?? ""
                                publication = event.publication
                                if event.state == "published" || publication?.commit != nil { followUpAvailable = false }
                                if event.state == "published" { return }
                                continue
                            }
                            directory = event.directory ?? directory
                            worktree = event.worktree ?? worktree
                            if event.state == "approval" {
                                target = event.text ?? ""
                                if phase == "running", writer != nil, preauthorized, selected?.permitsLocalEdits(at:target) == true {
                                    command("approve")
                                    continue
                                }
                                phase = "approval"
                                continue
                            }
                            if event.state != "running" {
                                error = event.text ?? ""
                                if ["completed","failed","stopped"].contains(event.state), !directory.isEmpty {
                                    if config.restore?.id != URL(fileURLWithPath:directory).lastPathComponent {
                                        updateReview(Project.Review(date:Date(),state:event.state),for:project.path)
                                    }
                                }
                                phase = event.state
                                retryable = event.retryable == true
                                followUpAvailable = event.followUp == true
                                publication = phase == "completed" ? event.publication : nil
                                gitNotice = event.gitNotice ?? ""
                                if retryable || followUpAvailable || publication != nil { continue }
                                return
                            }
                        }
                    }
                    guard input === pipe else { return }
                    error = "Il motore si è chiuso senza risultato. Verifica Node.js 22.19 o successivo."
                } catch let failure { guard input === pipe else { return }; error = failure.localizedDescription }
                gitBusy = false
                phase = "failed"
            }
            Task {
                do { try await Task.detached { try pipe.fileHandleForWriting.write(contentsOf:data) }.value }
                catch let failure {
                    guard input === pipe else { return }
                    error = failure.localizedDescription
                    phase = "failed"
                }
            }
        } catch let failure { phase = "failed"; error = failure.localizedDescription }
    }
}

struct AgentEditor: View {
    @ObservedObject var s: Session
    @Binding var agent: Agent
    var remove: (() -> Void)?
    var choices: [Engine] = Provider.all.map(\.preferred)
    var body: some View {
        VStack(spacing:8) {
            HStack {
                Toggle("Attivo", isOn:$agent.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                TextField("Ruolo", text:$agent.label).font(.headline).textFieldStyle(.plain)
                Spacer()
                Picker("Ambiente",selection:Binding(get:{agent.engine},set:{agent.select($0)})) {
                    ForEach(choices,id:\.self) { engine in
                        Text(engine.title).tag(engine)
                    }
                }.labelsHidden().frame(width:145).disabled(!agent.enabled)
                Group {
                    if agent.engine == .openai {
                        TextField("ID modello API",text:$agent.model)
                    } else {
                        Picker("Modello",selection:$agent.model) {
                            if !agent.engine.api { Text("Predefinito").tag("") }
                            if agent.engine == .codex {
                                ForEach(models,id:\.self) { Text($0).tag($0) }
                            } else {
                                if agent.engine == .claude {
                                    ForEach(["opus","sonnet","haiku"],id:\.self) { Text($0.capitalized).tag($0) }
                                }
                                ForEach(claudeModels) { model in Text(model.name).tag(model.id) }
                            }
                        }.labelsHidden()
                    }
                }.frame(width:178).disabled(!agent.enabled)
                if let remove {
                    Button(action:remove) { Image(systemName:"trash") }.buttonStyle(.borderless).help("Rimuovi agente")
                } else { Color.clear.frame(width:15,height:1).accessibilityHidden(true) }
            }
            if agent.enabled {
                AccessIndicator(s:s,engine:agent.engine,missingModel:agent.engine.api && agent.model.trim.isEmpty)
                    .frame(maxWidth:.infinity,alignment:.trailing)
                TextField("Scrivi la mansione",text:$agent.prompt,axis:.vertical).lineLimit(1...5)
            }
        }.padding(10).background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:12))
    }
}

struct FollowUpSheet: View {
    @ObservedObject var s: Session
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let verifying = s.nextCheck.enabled && (s.canVerify || s.nextEditor.enabled)
        let steps = [s.nextEditor.enabled ? s.nextEditor : nil, verifying ? s.nextCheck : nil].compactMap { $0 }
        VStack(alignment:.leading,spacing:14) {
            Text("Prosegui dai risultati").font(.title2.bold())
            Text("Gli agenti useranno l’analisi già conclusa. Puoi indicare quali criticità affrontare nella mansione.")
            if s.canEdit {
                Text("Correzioni").font(.headline)
                AgentEditor(s:s,agent:$s.nextEditor,choices:s.availableWriters)
            }
            if s.canVerify || s.nextEditor.enabled {
                Text(s.nextEditor.enabled || s.writer != nil ? "Verifica delle correzioni" : "Verifica in sola lettura").font(.headline)
                AgentEditor(s:s,agent:$s.nextCheck)
            }
            if s.nextEditor.enabled {
                Label(s.preauthorized ? "Continuando autorizzi le modifiche locali." : "Prima di modificare i file ti chiederò conferma.", systemImage:"pencil")
                Text(s.worktree.isEmpty ? s.project.path : s.worktree).font(.caption).textSelection(.enabled)
            }
            if !steps.isEmpty {
                Text("Obiettivo, risultati e codice possono essere condivisi con " +
                     Engine.allCases.filter { e in steps.contains { $0.engine == e } }.map(\.title).joined(separator:", ") + ".")
                    .foregroundStyle(.secondary)
                if steps.contains(where: { $0.engine.api }) { Text("Le API sono a consumo.").foregroundStyle(.orange) }
            }
            HStack {
                Spacer()
                Button("Annulla") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(s.nextEditor.enabled ? "Continua" : "Avvia verifica") {
                    s.continueReview(FollowUp(executor:s.nextEditor.enabled ? s.nextEditor : nil, verifier:verifying ? s.nextCheck : nil))
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(steps.isEmpty || !s.permits(steps))
            }
        }.padding(24).frame(width:670)
        .task(id:Set(steps.map(\.engine))) { await s.preflight(steps) }
    }
}

struct Panel: View {
    @ObservedObject var s: Session

    var setup: some View {
        VStack(alignment:.leading,spacing:10) {
            if let items = s.pending[s.project.path], !items.isEmpty {
                PendingPanel(s:s,items:items)
            }
            TextField("Nome del workflow",text:$s.form.name).font(.title2.bold()).textFieldStyle(.plain)
            Text("Obiettivo").font(.headline)
            TextField("Quale risultato vuoi ottenere?", text:$s.form.goal,axis:.vertical).lineLimit(2...7)
                .textFieldStyle(.plain).padding(12).background(.background,in:RoundedRectangle(cornerRadius:12))
            HStack {
                Text("Analisi in sola lettura").font(.headline)
                Text("\(s.agents.count) attivi").foregroundStyle(.secondary)
                Spacer()
                Button("Aggiungi agente",systemImage:"plus") { s.form.tasks.append(Agent(label:"Agente \(s.form.tasks.count+1)",prompt:"")) }.disabled(s.form.tasks.count>=16)
            }
            ForEach($s.form.tasks) { $a in
                AgentEditor(s:s,agent:$a,remove:{ [id = a.id] in s.form.tasks.removeAll { $0.id == id } })
            }
            Text("Sintesi dei risultati").font(.headline)
            AgentEditor(s:s,agent:$s.summary)
            Text("Correzioni e verifica").font(.headline)
            if s.availableWriters.isEmpty {
                Label("Per attivare l’esecutore scegli Plugin nelle Impostazioni.",systemImage:"info.circle").foregroundStyle(.secondary)
            } else { AgentEditor(s:s,agent:$s.executor,choices:s.availableWriters) }
            if s.executor.enabled {
                Label(s.preauthorized ? "L’avvio autorizza l’esecutore a modificare i file locali." : "Solo l’esecutore può modificare i file, dopo la tua conferma. Scegli Codex o Claude Code.",systemImage:"pencil").foregroundStyle(.orange)
            }
            AgentEditor(s:s,agent:$s.verifier)
            Divider()
            HStack {
                Stepper("In parallelo  \(s.form.concurrency)",value:$s.form.concurrency,in:1...16)
                Spacer()
                Toggle("Resoconto in diretta",isOn:$s.form.report)
            }
            Toggle("Crea un worktree Git separato da HEAD",isOn:$s.form.worktree)
            if let item = s.selected, item.repositoryAccess != "off" {
                HStack {
                    Button("Aggiorna copia locale",systemImage:"arrow.triangle.2.circlepath") { s.syncRepository() }
                    Text("Solo avanzamento diretto del branch corrente da GitHub.").foregroundStyle(.secondary)
                }
                if item.repositoryAccess == "write" {
                    Text("Per usare Commit e push dopo le correzioni, parti da una copia pulita e aggiornata.").font(.callout)
                }
                if !s.gitNotice.isEmpty { Text(s.gitNotice).textSelection(.enabled) }
            }
            if s.plan.contains(where:{ $0.engine.api }) {
                Text("API a consumo. Gli agenti ricevono incarico, stato Git ed estratti richiesti.").foregroundStyle(.orange)
            }
        }
    }
    var tracking: some View {
        let count = s.rows.filter { ["completed","failed","stopped"].contains($0.state) }.count
        return VStack(alignment:.leading,spacing:16) {
            if !s.gitNotice.isEmpty { Text(s.gitNotice).textSelection(.enabled) }
            if s.form.restore != nil {
                Label("Analisi recuperata. Il codice potrebbe essere cambiato. I consumi includono solo i nuovi incarichi.",systemImage:"clock.arrow.circlepath").foregroundStyle(.secondary)
            }
            Text(s.form.name).font(.title2.bold())
            Text(s.form.goal).foregroundStyle(.secondary).textSelection(.enabled)
            HStack { Text(titles[s.phase] ?? s.phase).font(.headline); Spacer(); Text("\(count) di \(s.rows.count) conclusi").monospacedDigit() }
            ProgressView(value:Double(count),total:Double(s.rows.count))
            if !s.consumption.isEmpty && (!s.busy || s.form.report || s.phase == "approval") {
                let total = s.consumption.values.reduce(into: Consumption()) { $0.add($1) }
                VStack(alignment:.leading, spacing:5) {
                    Label(total.summary, systemImage:"chart.bar").font(.headline)
                    if total.reported > 0 {
                        Text("Ingresso " + total.input.formatted() + " · di cui da cache " + total.cached.formatted() + " · Uscita " + total.output.formatted())
                        Text("Valore indicativo a tariffe API. Gli abbonamenti possono coprire i consumi CLI.")
                            .foregroundStyle(.secondary)
                    }
                }.monospacedDigit().font(.callout).textSelection(.enabled)
            }
            ForEach(s.rows.indices,id:\.self) { i in
                let event = s.rows[i]
                let agent = s.plan[i]
                VStack(alignment:.leading, spacing:8) {
                    HStack {
                        if event.state == "running" { ProgressView().controlSize(.small) }
                        else { Image(systemName:event.state == "completed" ? "checkmark.circle.fill" : event.state == "failed" ? "exclamationmark.triangle" : "circle").foregroundStyle(event.state == "completed" ? Color.green : Color.secondary) }
                        Text(agent.label).bold()
                        Text(agent.engine.title + (agent.model.isEmpty ? "" : " · " + agent.model)).foregroundStyle(.secondary)
                        Spacer()
                        Text(event.state == "waiting" && !s.busy ? "Non avviato" : titles[event.state] ?? event.state)
                    }
                    if event.state == "failed" && !s.busy {
                        AccessIndicator(s:s,engine:agent.engine)
                    }
                    if let usage = s.consumption[i], !s.busy || s.form.report || s.phase == "approval" {
                        Text(usage.summary).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    }
                    if let text = event.text, !s.busy || s.phase == "approval" || s.form.report {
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
        NavigationSplitView {
            Sidebar(s:s)
        } detail: {
            Group {
                if let item = s.selected, item.available || !s.phase.isEmpty {
                    ScrollView {
                        Group { if s.phase.isEmpty { setup } else { tracking } }
                            .frame(maxWidth:890,alignment:.leading).padding(20).frame(maxWidth:.infinity)
                    }
                    .safeAreaInset(edge:.bottom, spacing:12) { actions }
                    .task(id:s.phase.isEmpty ? item.id : "") {
                        if s.phase.isEmpty { await s.refreshPending(item) }
                    }
                    .navigationTitle(item.name)
                    .navigationSubtitle(item.path)
                    .toolbar {
                        ToolbarItemGroup {
                            if !item.github.isEmpty,let url = URL(string:item.github) {
                                Button("Issue GitHub",systemImage:"circle.dotted") { s.issuesProject = item }.help("Issue GitHub").disabled(s.busy)
                                Button("Apri su GitHub",systemImage:"arrow.up.right.square") { NSWorkspace.shared.open(url) }.help(item.github)
                            }
                            Button("Repository GitHub",systemImage:"link") { s.edit = item }
                                .disabled(!s.phase.isEmpty).help("Modifica collegamento GitHub")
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
                        }
                    }
                } else {
                    ContentUnavailableView {
                        Label(s.selected == nil ? "Aggiungi un progetto" : "Cartella non disponibile",systemImage:"folder.badge.plus")
                    } description: {
                        Text("Scegli una cartella locale. Puoi collegare il repository GitHub anche in seguito.")
                    } actions: {
                        Button("Aggiungi progetto…") { s.addProject() }.buttonStyle(.borderedProminent)
                    }.navigationTitle("Extensible Workflows")
                }
            }.frame(minWidth:660,minHeight:510)
        }
        .safeAreaInset(edge:.top) {
            if let message = s.startupNotice {
                HStack {
                    Label(message,systemImage:"info.circle").font(.callout)
                    Spacer()
                    SettingsLink { Text("Impostazioni…") }.simultaneousGesture(TapGesture().onEnded { s.settingsTab = 1 })
                    Button("Chiudi",systemImage:"xmark") { s.startupNotice = nil }.labelsHidden().buttonStyle(.borderless)
                }.padding(12).background(.regularMaterial)
            }
        }
        .task(id:s.phase.isEmpty ? Set(s.plan.map(\.engine)) : []) {
            if s.phase.isEmpty { await s.preflight(s.plan) }
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            if !s.busy { s.objectWillChange.send() }
        }
        .disabled(s.gitBusy)
        .overlay {
            if s.gitBusy { ProgressView(s.gitNotice).padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)) }
        }
        .sheet(isPresented:$s.showPublication) {
            if let plan = s.publication, let item = s.selected {
                VStack(alignment:.leading,spacing:14) {
                    Label("Commit e push su GitHub",systemImage:"arrow.up.circle").font(.title2.bold())
                    Text(item.github + " · " + plan.branch).textSelection(.enabled)
                    Text(item.path).foregroundStyle(.secondary).textSelection(.enabled)
                    if !s.worktree.isEmpty {
                        Text("Il branch nella cartella principale verrà aggiornato dal worktree prima del push.")
                    }
                    Text("File della revisione (\(plan.files.count))").bold()
                    List(plan.files,id:\.self) { path in Text(verbatim:path).font(.body.monospaced()) }.frame(height:180)
                    if let commit = plan.commit {
                        Text("Commit locale " + String(commit.prefix(8)) + " · verrà riprovato solo il push.")
                    } else {
                        TextField("Messaggio di commit",text:$s.commitMessage)
                        Text("Controlla i file prima di pubblicare. Il push può avviare le automazioni del repository.").font(.callout)
                    }
                    HStack {
                        Spacer()
                        Button("Annulla") { s.showPublication = false }.keyboardShortcut(.cancelAction)
                        Button(plan.commit == nil ? "Commit e push" : "Riprova push") { s.publish() }
                            .disabled(s.commitMessage.trim.isEmpty || s.commitMessage.count > 500).buttonStyle(.borderedProminent)
                    }
                }.padding(24).frame(width:540)
            }
        }
        .sheet(isPresented:$s.showFollowUp) { FollowUpSheet(s:s) }
        .sheet(item:$s.issuesProject) { item in IssuesPanel(s:s,item:item) }
        .sheet(item:$s.edit) { item in ProjectEditor(s:s,item:item) }
        .alert("Avviare il workflow in \(s.project.lastPathComponent)?",isPresented:$s.confirm) {
            Button("Annulla",role:.cancel) {}
            Button("Avvia") { s.start() }
        } message: { Text(s.confirmation) }
    }
    var actions: some View {
            HStack {
                if s.phase.isEmpty {
                    Text(!s.ready ? "Verifica obiettivo, incarichi e modelli." : s.executor.enabled ? (s.preauthorized ? "Correzioni locali autorizzate all’avvio" : "Conferma prima delle modifiche") : "Solo lettura").foregroundStyle(.secondary)
                    Spacer()
                    Button("Avvia workflow", systemImage:"play.fill") {
                        Task {
                            await s.preflight(s.plan)
                            if s.ready && s.phase.isEmpty { s.confirm = true }
                        }
                    }.disabled(!s.ready || s.configuring).buttonStyle(.borderedProminent)
                } else if s.phase == "approval" {
                    VStack(alignment:.leading) {
                        Text("Autorizzi le modifiche con " + (s.writer?.engine.title ?? "l’esecutore") + "?").bold()
                        Text(s.target).lineLimit(1).truncationMode(.middle).help(s.target)
                    }
                    Spacer()
                    Button("Interrompi") { s.stop() }
                    Button("Applica correzioni") { s.command("approve") }.buttonStyle(.borderedProminent)
                } else if s.busy {
                    Text("Mantieni aperta la finestra durante l’esecuzione.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Interrompi",role:.destructive) { s.stop() }.disabled(s.phase == "stopping")
                } else {
                    Spacer()
                    Button("Torna alla configurazione") { s.reset() }
                    if s.phase == "completed", let plan = s.publication, s.selected?.repositoryAccess == "write" {
                        Button(plan.commit == nil ? "Commit e push…" : "Riprova push…") { s.showPublication = true }
                    }
                    if s.phase == "completed" && s.followUpAvailable && (s.canEdit || s.canVerify) {
                        Button(s.canEdit ? "Correzioni e verifica…" : "Verifica…", systemImage:"arrow.right.circle") {
                            s.prepareFollowUp()
                        }.buttonStyle(.borderedProminent).help("Prosegui senza ripetere l’analisi")
                    }
                    if s.retryable {
                        Button("Riprova incarichi falliti") { s.command("retry") }.buttonStyle(.borderedProminent)
                            .disabled(s.configuring || s.rows.indices.contains { s.rows[$0].state != "completed" && s.status(s.plan[$0].engine).blocked })
                    }
                }
            }.padding(.horizontal,18).padding(.vertical,12).actionSurface().padding(.horizontal,18).padding(.bottom,12)
    }
}
class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Read the bundled artwork even when macOS has cached a previous release.
        if let url = Bundle.main.url(forResource: "Workflow", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps:true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
}
private struct AboutView: View {
    private let repository = URL(string:"https://github.com/" + Release.repo)!
    private let upstream = URL(string:"https://github.com/vekexasia/pi-extensible-workflows")!

    private func repositoryLink(_ url: URL) -> some View {
        Button {
            guard !NSWorkspace.shared.open(url) else { return }
            let alert = NSAlert()
            alert.messageText = "Impossibile aprire il browser"
            alert.informativeText = url.absoluteString
            alert.addButton(withTitle: "Copia indirizzo")
            alert.addButton(withTitle: "Annulla")
            if alert.runModal() == .alertFirstButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: url.absoluteString).underline()
                Image(systemName: "arrow.up.right.square").accessibilityHidden(true)
            }
            .foregroundStyle(Color(nsColor: .linkColor))
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
        .help("Apri nel browser " + url.absoluteString)
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 96, height: 96).accessibilityHidden(true)
            Text("Extensible Workflows").font(.title.bold())
            Text("Versione " + Release.current).foregroundStyle(.secondary)
            repositoryLink(repository)
            Divider().padding(.vertical, 4)
            Text("Basato sul progetto originale di Andrea Baccega")
            repositoryLink(upstream)
        }
        .multilineTextAlignment(.center)
        .frame(width: 440).padding(28)
    }
}

@main struct Workflows: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var s = Session()
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        Window("Extensible Workflows",id:"workflow") {
            Panel(s:s).onAppear {
                if !s.started { s.started = true; s.checkAll(atLaunch:true) }
            }
        }
            .defaultSize(width:1090,height:800).restorationBehavior(.disabled)
            .commands {
                CommandGroup(replacing:.newItem) {
                    Button("Aggiungi progetto…") { s.addProject() }.keyboardShortcut("o").disabled(!s.phase.isEmpty || s.edit != nil || s.gitBusy)
                }
                CommandGroup(replacing:.appInfo) {
                    Button("Informazioni su Extensible Workflows") { openWindow(id:"about") }
                }
                CommandGroup(after:.appInfo) {
                    Button("Verifica aggiornamenti…") {
                        s.settingsTab = 1
                        openSettings()
                        s.checkAll()
                    }.disabled(s.configuring || s.scanning || !s.phase.isEmpty || s.checkingGitHub)
                }
                SidebarCommands()
            }
        Window("Informazioni su Extensible Workflows", id:"about") { AboutView() }
            .windowResizability(.contentSize).restorationBehavior(.disabled)
        Settings { AppSettings(s:s) }
    }
}
