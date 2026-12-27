import SwiftUI

struct IssuesPanel: View {
    @ObservedObject var s: Session
    let item: Project
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ui = IssueState()
    private class IssueState: ObservableObject {
        @Published var issues: [Issue] = []
        @Published var active: Int?
        @Published var creating = false
        @Published var closing = false
        @Published var title = ""
        @Published var bodyText = ""
        @Published var message = ""
        @Published var loading = false
    }
    private var writable: Bool { item.issueAccess == "write" }
    private var enabled: Bool { writable || item.issueAccess == "read" }
    private var selected: Issue? { ui.issues.first { $0.number == ui.active } }

    func run(_ action:IssueAction) {
        guard !ui.loading, item.id == s.selected?.id, item.github == s.selected?.github,
              item.issueAccess == s.selected?.issueAccess else { return }
        ui.loading = true
        ui.message = ""
        Task {
            defer { ui.loading = false }
            do {
                let output = try await Task.detached { try action.run(item) }.value
                switch action {
                case .list: break
                case .create:
                    ui.creating = false
                    ui.title = ""; ui.bodyText = ""
                    ui.message = "Issue creata. " + (String(data:output,encoding:.utf8)?.trim ?? "")
                case .close(let number):
                    ui.issues.removeAll { $0.id == number }
                    ui.active = nil
                    ui.message = "Issue #\(number) chiusa."
                }
                let data:Data
                if case .list = action { data = output }
                else { data = try await Task.detached { try IssueAction.list.run(item) }.value }
                ui.issues = try JSONDecoder().decode([Issue].self,from:data)
                if selected == nil { ui.active = ui.issues.first?.id }
            } catch { ui.message += " " + error.localizedDescription }
        }
    }

    func prepare(_ issue: Issue) {
        guard s.phase.isEmpty, item.id == s.selected?.id else { return }
        s.form.name = "Issue #\(issue.number) · " + issue.title
        s.form.goal = issue.goal
        if let writer = s.availableWriters.first(where: { $0.installed }) {
            if !s.availableWriters.contains(s.executor.engine) || !s.executor.engine.installed { s.executor.select(writer) }
            s.executor.enabled = true
        } else { s.executor.enabled = false }
        s.verifier.enabled = true
        dismiss()
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("Issue GitHub",systemImage:"circle.dotted").font(.title2.bold())
                Spacer()
                if ui.loading { ProgressView().controlSize(.small) }
                if enabled && !ui.creating {
                    Button("Aggiorna",systemImage:"arrow.clockwise") { run(.list) }
                    if writable { Button("Nuova issue",systemImage:"plus") { ui.creating = true } }
                }
                Button("Chiudi finestra") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(item.github).foregroundStyle(.secondary).textSelection(.enabled)
            if !enabled {
                ContentUnavailableView("Accesso disattivato",systemImage:"lock",description:Text("Apri il collegamento GitHub dalla barra del progetto e scegli i permessi per le issue."))
            } else if ui.creating {
                TextField("Titolo",text:$ui.title)
                Text("Descrizione").font(.headline)
                TextEditor(text:$ui.bodyText).font(.body)
                HStack {
                    Button("Annulla") { ui.creating = false }
                    Spacer()
                    Button("Pubblica su GitHub") { run(.create(ui.title,ui.bodyText)) }.disabled(ui.title.trim.isEmpty).buttonStyle(.borderedProminent)
                }
            } else {
                HStack(spacing:16) {
                    List(ui.issues,selection:$ui.active) { issue in
                        Text("#\(issue.number)  \(issue.title)").lineLimit(3).tag(issue.id)
                    }.frame(width:235)
                    if let issue = selected {
                        VStack(alignment:.leading,spacing:12) {
                            Text("#\(issue.number)  \(issue.title)").font(.headline).lineLimit(3)
                            ScrollView { Text(issue.body).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                            if let url = URL(string:item.github + "/issues/\(issue.number)") { Link("Apri su GitHub",destination:url) }
                            if s.phase.isEmpty {
                                Text("Sostituisce nome e obiettivo nella configurazione. Controlla il testo esterno prima di avviare.").font(.caption).foregroundStyle(.secondary)
                                Button(s.availableWriters.contains(where:{$0.installed}) ? "Prepara correzione e verifica" : "Prepara analisi in sola lettura") { prepare(issue) }.buttonStyle(.borderedProminent)
                            }
                            if writable { Button("Segna come risolta…") { ui.closing = true } }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    } else if !ui.loading {
                        ContentUnavailableView(ui.message.isEmpty ? "Nessuna issue aperta" : "Nessuna issue selezionata",systemImage:"tray")
                    }
                }
                Text("Fino a 100 issue aperte · " + (writable ? "Lettura e scrittura" : "Sola lettura su GitHub")).font(.caption).foregroundStyle(.secondary)
            }
            if !ui.message.isEmpty { Text(ui.message).textSelection(.enabled) }
        }.padding(22).frame(width:740,height:510).disabled(ui.loading).interactiveDismissDisabled(ui.loading)
        .onAppear { if enabled { run(.list) } }
        .alert("Chiudere la issue #\(ui.active ?? 0) su GitHub?",isPresented:$ui.closing) {
            Button("Annulla",role:.cancel) {}
            Button("Chiudi come risolta") { if let active = ui.active { run(.close(active)) } }
        } message: { Text("Verifica che la soluzione sia disponibile su \(item.github). Questa azione non pubblica le modifiche locali.") }
    }
}
