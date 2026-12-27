import AppKit
import Security

// Preserve the original Keychain account for the default profile.
let preferences = UserDefaults(suiteName:"local.codex.extensible-workflows.credentials")!
let profiles = ["Principale", "Lavoro", "Personale"]
let flag = CommandLine.arguments.dropFirst().first ?? ""
let openAI = ["--responses","--openai-profile","--openai","--probe-openai"].contains(flag)
let provider = openAI ? "OpenAI" : "Anthropic"
let profileKey = openAI ? "openAIProfile" : "activeProfile"
let index = preferences.integer(forKey:profileKey)
let active = profiles.indices.contains(index) ? index : 0
func parameters(_ profile:Int) -> [String:Any] {
  return [
  kSecClass as String:kSecClassGenericPassword,
  kSecAttrService as String:"Codex Extensible Workflows – " + provider,
  kSecAttrAccount as String:!openAI && profile == 0 ? "claude-opus-5-5" : "profile-\(profile)",
  kSecAttrSynchronizable as String:false
]
}
let storageKey = profileKey + ".local"
var local = preferences.bool(forKey:storageKey)
var file = LocalKey(openAI:openAI,profile:active)
var query = parameters(active)
func readKey() -> Data? {
  local ? file.read() : keychainData()
}
func keychainData() -> Data? {
  var q = query
  q[kSecReturnData as String] = true
  var item: CFTypeRef?
  guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else {return nil}
  return item as? Data
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
// Keep a credential inside this short-lived process for one agent only.
var sessionKey: String?
func send(_ body: Data, stream: Bool = false) {
  guard let payload = try? JSONSerialization.jsonObject(with: body) as? [String:Any],
        let model = payload["model"] as? String, !model.isEmpty, (openAI ? payload["input"] is [Any] : model.hasPrefix("claude-") && payload["messages"] is [Any]) else {exit(2)}
  if sessionKey == nil { sessionKey = readKey().flatMap { String(data:$0,encoding:.utf8) } }
  guard let key = sessionKey, !key.isEmpty else {exit(3)}
  var request = URLRequest(url:URL(string:openAI ? "https://api.openai.com/v1/responses" : "https://api.anthropic.com/v1/messages")!)
  request.httpMethod = "POST"
  request.httpBody = body
  if openAI { request.setValue("Bearer " + key,forHTTPHeaderField:"Authorization") }
  else {
    request.setValue(key,forHTTPHeaderField:"x-api-key")
    request.setValue("2023-06-01",forHTTPHeaderField:"anthropic-version")
  }
  request.setValue("application/json",forHTTPHeaderField:"Content-Type")
  let config = URLSessionConfiguration.ephemeral
  config.timeoutIntervalForRequest = 300
  let session = URLSession(configuration:config, delegate:NoRedirect(), delegateQueue:nil)
  let done = DispatchSemaphore(value:0)
  session.dataTask(with:request) { data,response,error in
    guard error == nil, let http = response as? HTTPURLResponse else {exit(4)}
    let body = http.statusCode == 200 ? (data ?? Data()) : Data()
    guard body.count <= 8 * 1024 * 1024 else {exit(2)}
    if stream {
      FileHandle.standardOutput.write(Data("\(http.statusCode) \(body.base64EncodedString())\n".utf8))
    } else {
      FileHandle.standardOutput.write(Data("\(http.statusCode)\n".utf8) + body)
    }
    done.signal()
  }.resume()
  done.wait()
  session.finishTasksAndInvalidate()
}
func probe() -> Never {
  let variable = openAI ? "OPENAI_API_KEY" : "ANTHROPIC_API_KEY"
  let env = ProcessInfo.processInfo.environment[variable]?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
  let key = env.isEmpty ? readKey().flatMap {String(data:$0,encoding:.utf8)} : env
  guard let key, !key.isEmpty else { print("0"); exit(0) }
  var request = URLRequest(url:URL(string:openAI ? "https://api.openai.com/v1/models" : "https://api.anthropic.com/v1/models?limit=1")!)
  request.timeoutInterval = 15
  if openAI { request.setValue("Bearer " + key,forHTTPHeaderField:"Authorization") }
  else {
    request.setValue(key,forHTTPHeaderField:"x-api-key")
    request.setValue("2023-06-01",forHTTPHeaderField:"anthropic-version")
  }
  let session = URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
  session.dataTask(with:request) { _,response,_ in
    print((response as? HTTPURLResponse)?.statusCode ?? -1)
    exit(0)
  }.resume()
  dispatchMain()
}
if CommandLine.arguments.count == 2 {
  switch CommandLine.arguments[1] {
  case "--probe-openai", "--probe-anthropic": probe()
  case "--openai": break
  case "--messages-session":
    while let line = readLine() { send(Data(line.utf8),stream:true) }
    exit(0)
  case "--messages", "--responses":
    send(FileHandle.standardInput.readDataToEndOfFile())
    exit(0)
  case "--profile", "--openai-profile":
    // Never query Keychain just to open Settings.
    print(profiles[active] + (local ? (file.read() == nil ? " · File non disponibile" : " · File locale") : " · Portachiavi"))
    exit(0)
  case "--check": exit(readKey()?.isEmpty == false ? 0 : 3)
  default: exit(2)
  }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps:true)
let menu = NSMenu()
let edit = NSMenuItem()
menu.addItem(edit)
let submenu = NSMenu(title:"Modifica")
submenu.addItem(withTitle:"Incolla",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
submenu.addItem(withTitle:"Seleziona tutto",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
edit.submenu = submenu
app.mainMenu = menu
let dialog = NSAlert()
dialog.messageText = "Impostazioni " + provider
let help = "Il file locale è in chiaro e può essere letto da altre app del tuo utente. Per trasferire una chiave già salvata scegli Copia dal Portachiavi e lascia vuoto il campo. Per una nuova chiave scegli File locale e incollala."
dialog.informativeText = help
let box = NSView(frame:NSRect(x:0,y:0,width:400,height:108))
let picker = NSPopUpButton(frame:NSRect(x:0,y:78,width:400,height:28))
picker.addItems(withTitles:profiles)
picker.selectItem(at:active)
let storage = NSPopUpButton(frame:NSRect(x:0,y:40,width:400,height:28))
storage.addItems(withTitles:["Portachiavi di macOS","File locale · senza Portachiavi","Copia dal Portachiavi al file locale…","Elimina il file locale del profilo…"])
storage.selectItem(at:local ? 1 : 0)
box.addSubview(storage)
let field = NSSecureTextField(frame:NSRect(x:0,y:0,width:400,height:26))
field.placeholderString = "Chiave API " + provider
box.addSubview(picker)
box.addSubview(field)
dialog.accessoryView = box
dialog.addButton(withTitle:"Continua")
dialog.addButton(withTitle:"Annulla")
dialog.window.initialFirstResponder = field
func activate() -> Never {
  preferences.set(local, forKey:storageKey)
  preferences.set(picker.indexOfSelectedItem, forKey:profileKey)
  exit(preferences.synchronize() ? 0 : 5)
}
while true {
  guard dialog.runModal() == .alertFirstButtonReturn else {exit(1)}
  let selected = picker.indexOfSelectedItem
  query = parameters(selected)
  file = LocalKey(openAI:openAI,profile:selected)
  local = storage.indexOfSelectedItem == 1
  let emptyLocal = local && field.stringValue.isEmpty && file.read() == nil
  if storage.indexOfSelectedItem == 2 || emptyLocal {
    guard field.stringValue.isEmpty else {
      dialog.informativeText = "Per copiare dal Portachiavi svuota il campo. Per salvare il testo inserito scegli File locale."
      continue
    }
    let confirm = NSAlert()
    confirm.messageText = "Copiare la chiave " + provider + " · " + profiles[selected] + " in un file locale?"
    confirm.informativeText = "La chiave resterà nel Portachiavi. Il file in chiaro sostituirà l’eventuale copia locale e sarà leggibile dalle app del tuo utente. macOS può chiedere di autorizzare la lettura."
    confirm.addButton(withTitle:"Annulla")
    confirm.addButton(withTitle:"Copia e attiva")
    guard confirm.runModal() == .alertSecondButtonReturn else { continue }
    do {
      try file.copyFromKeychain(keychainData)
      local = true
      activate()
    } catch let error as KeyInputError {
      dialog.informativeText = error.localizedDescription
    } catch {
      dialog.informativeText = "Copia non riuscita. Verifica i permessi di Application Support."
    }
    continue
  }
  if storage.indexOfSelectedItem == 3 {
    let confirm = NSAlert()
    confirm.messageText = "Eliminare la chiave locale " + provider + " · " + profiles[selected] + "?"
    confirm.informativeText = "La copia nel Portachiavi resta invariata. Se il file è attivo dovrai riconfigurare la chiave."
    confirm.addButton(withTitle:"Annulla")
    confirm.addButton(withTitle:"Elimina")
    guard confirm.runModal() == .alertSecondButtonReturn else { continue }
    do { try file.remove(); exit(0) }
    catch { dialog.informativeText = "File locale assente o non eliminabile."; continue }
  }
  let key = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
  field.stringValue = ""
  if key.isEmpty {
    if readKey()?.isEmpty == false { activate() }
    dialog.informativeText = local
      ? "Nessuna chiave locale disponibile. Scegli Copia dal Portachiavi oppure incolla la chiave completa."
      : "Nessuna chiave accessibile nel Portachiavi. Inserisci una chiave o scegli un altro profilo."
    continue
  }
  let data:Data
  do { data = try APIKeyInput.parse(key,openAI:openAI) }
  catch {
    dialog.informativeText = error.localizedDescription + " " + (openAI ? "OpenAI richiede sk-." : "Anthropic richiede sk-ant-.")
    continue
  }
  if local {
    do {
      try file.saveVerified(data)
      activate()
    } catch {
      dialog.informativeText = "Impossibile salvare il file privato. Verifica i permessi di Application Support."
      continue
    }
  }
  let value = [kSecValueData as String:data]
  var status = SecItemAdd(query.merging(value){_,v in v} as CFDictionary,nil)
  if status == errSecDuplicateItem {status = SecItemUpdate(query as CFDictionary,value as CFDictionary)}
  guard status == errSecSuccess, readKey() == data else {
    dialog.informativeText = "Salvataggio o verifica non riusciti (\(status)). Controlla che il Portachiavi sia sbloccato."
    continue
  }
  activate()
}
