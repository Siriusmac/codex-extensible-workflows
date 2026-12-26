import SwiftUI

extension Session {
    var selected: Project? { projects.first { $0.path == project.path } }
    var availableWriters: [Engine] { Provider.all.map(\.preferred).filter { !$0.api } }
    func openProject(_ path:String?) {
        guard phase.isEmpty,let path, path != project.path else { return }
        if project != home { drafts[project.path] = (form,summary,executor,verifier) }
        project = URL(fileURLWithPath:path,isDirectory:true)
        UserDefaults.standard.set(path,forKey:"selectedProject")
        if let draft = drafts[path] {
            (form,summary,executor,verifier) = draft
        } else {
            form = FormData()
            summary = Session.newSummary()
            executor = Session.newExecutor()
            verifier = Session.newVerifier()
        }
        executor.enabled = false
        for provider in Provider.all { applyAccess(provider) }
    }
    func addProject() {
        guard phase.isEmpty else { return }
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Continua"
        p.message = "Scegli la cartella locale del progetto"
        guard p.runModal() == .OK, let url = p.url?.resolvingSymlinksInPath(), url != home else { return }
        edit = projects.first(where:{$0.path == url.path}) ?? Project(path:url.path,github:Project.origin(url))
    }
    func updateReview(_ review:Project.Review, for path:String) {
        guard let i = projects.firstIndex(where:{$0.path == path}), review.preferred(over:projects[i].review) else { return }
        projects[i].review = review
    }
    func saveProject(_ item:Project) {
        if let i = projects.firstIndex(where:{$0.id == item.id}) { projects[i].github = item.github }
        else { projects.append(item) }
        openProject(item.path)
    }
    func forget(_ item:Project) {
        projects.removeAll { $0.id == item.id }
        if project.path == item.id { openProject(projects.first?.id ?? home.path) }
        drafts[item.id] = nil
    }
}

struct ProjectEditor: View {
    @ObservedObject var s: Session
    let item: Project
    var normalized: String? { Project.repository(s.edit?.github ?? item.github) }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Label(item.name,systemImage:"folder").font(.title2.bold())
            Text(item.path).foregroundStyle(.secondary).textSelection(.enabled)
            Text("Repository GitHub (facoltativo)").font(.headline)
            TextField("https://github.com/utente/progetto",text:Binding(get:{s.edit?.github ?? ""},set:{s.edit?.github = $0}))
            if normalized == nil {
                Text("Inserisci un indirizzo GitHub senza credenziali oppure proprietario/repository.").foregroundStyle(.red)
            } else {
                Text("Il collegamento si salva solo nell’app. Il remote Git resta invariato.").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Annulla") { s.edit = nil }.keyboardShortcut(.cancelAction)
                Button(s.projects.contains(where:{$0.id == item.id}) ? "Salva" : "Aggiungi progetto") {
                    guard let normalized else { return }
                    s.saveProject(Project(path:item.path,github:normalized))
                    s.edit = nil
                }.keyboardShortcut(.defaultAction).disabled(normalized == nil)
            }
        }.padding(24).frame(width:490)
    }
}

struct Sidebar: View {
    @ObservedObject var s: Session
    var body: some View {
        List(selection:Binding<String?>(get:{s.selected?.id},set:{s.openProject($0)})) {
            Section("Progetti") {
                ForEach(s.projects) { item in
                    HStack(spacing:6) {
                        Label(item.name,systemImage:item.available ? "folder" : "folder.badge.questionmark")
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength:0)
                        if let review = item.review {
                            HStack(spacing:3) {
                                if review.state != "completed" {
                                    Image(systemName:review.state == "stopped" ? "stop.circle" : "exclamationmark.triangle")
                                }
                                Text(review.date,format:.dateTime.day().month(.twoDigits).year(.twoDigits))
                            }
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                            .accessibilityElement(children:.ignore)
                            .accessibilityLabel(review.title + " " + review.date.formatted())
                            .help(review.title + " · " + review.date.formatted())
                        } else {
                            Text("—").foregroundStyle(.secondary).help("Nessuna revisione")
                        }
                    }
                    .task(id:item.path) {
                        let found = await Task.detached(priority:.utility) { item.history() }.value
                        if !Task.isCancelled, let found { s.updateReview(found,for:item.path) }
                    }
                    .help(item.path).tag(item.path)
                        .contextMenu {
                            Button("Modifica collegamento GitHub…") { s.edit = item }
                            Button("Mostra nel Finder") { NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:item.path) }.disabled(!item.available)
                            Divider()
                            Button("Rimuovi dall’elenco") { s.forget(item) }
                        }
                }
            }
        }.listStyle(.sidebar).disabled(!s.phase.isEmpty)
         .navigationSplitViewColumnWidth(min:220,ideal:270,max:400)
         .toolbar {
            ToolbarItem(placement:.primaryAction) {
                Button("Aggiungi progetto",systemImage:"plus") { s.addProject() }
                    .help("Aggiungi progetto (⌘O)").disabled(!s.phase.isEmpty)
            }
         }
    }
}

extension View {
    @ViewBuilder func actionSurface() -> some View {
        if #available(macOS 26, *) { self.glassEffect(.regular,in:.rect(cornerRadius:24)) }
        else { self.background(.regularMaterial,in:RoundedRectangle(cornerRadius:18)) }
    }
}
