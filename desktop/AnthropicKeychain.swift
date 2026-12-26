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
var query = parameters(active)
func readKey() -> Data? {
  var q = query
  q[kSecReturnData as String] = true
  var item: CFTypeRef?
  guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else {return nil}
  return item as? Data
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
func send(_ body: Data) -> Never {
  guard let payload = try? JSONSerialization.jsonObject(with: body) as? [String:Any],
        let model = payload["model"] as? String, !model.isEmpty, (openAI ? payload["input"] is [Any] : model.hasPrefix("claude-") && payload["messages"] is [Any]) else {exit(2)}
  guard let data = readKey(), let key = String(data:data,encoding:.utf8), !key.isEmpty else {exit(3)}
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
  session.dataTask(with:request) { data,response,error in
    guard error == nil, let http = response as? HTTPURLResponse else {exit(4)}
    FileHandle.standardOutput.write(Data("\(http.statusCode)\n".utf8))
    if http.statusCode == 200, let data { FileHandle.standardOutput.write(data) }
    exit(0)
  }.resume()
  dispatchMain()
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
  case "--messages", "--responses": send(FileHandle.standardInput.readDataToEndOfFile())
  case "--profile", "--openai-profile":
    var metadata = query
    metadata[kSecReturnAttributes as String] = true
    let found = SecItemCopyMatching(metadata as CFDictionary,nil) == errSecSuccess
    print(profiles[active] + (found ? " · Chiave presente" : " · Chiave non disponibile"))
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
let help = "Scegli un profilo per tutti i progetti. Lascia vuoto il campo per usare una chiave già salvata. Una nuova chiave sostituisce quella del profilo scelto."
dialog.informativeText = help
let box = NSView(frame:NSRect(x:0,y:0,width:350,height:68))
let picker = NSPopUpButton(frame:NSRect(x:0,y:36,width:350,height:28))
picker.addItems(withTitles:profiles)
picker.selectItem(at:active)
let field = NSSecureTextField(frame:NSRect(x:0,y:0,width:350,height:26))
field.placeholderString = "Chiave API " + provider
box.addSubview(picker)
box.addSubview(field)
dialog.accessoryView = box
dialog.addButton(withTitle:"Salva e attiva")
dialog.addButton(withTitle:"Annulla")
dialog.window.initialFirstResponder = field
func activate() -> Never {
  preferences.set(picker.indexOfSelectedItem, forKey:profileKey)
  exit(preferences.synchronize() ? 0 : 5)
}
while true {
  guard dialog.runModal() == .alertFirstButtonReturn else {exit(1)}
  query = parameters(picker.indexOfSelectedItem)
  let key = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
  field.stringValue = ""
  if key.isEmpty {
    if readKey()?.isEmpty == false { activate() }
    dialog.informativeText = "Nessuna chiave accessibile per questo profilo. Inserisci una chiave o scegli un altro profilo."
    continue
  }
  guard key.hasPrefix("sk-"), key.hasPrefix("sk-ant-") != openAI, key.count > 25, !key.contains(where:{$0.isWhitespace}) else {
    dialog.informativeText = "Formato inatteso per " + provider + "."
    continue
  }
  let data = Data(key.utf8)
  let value = [kSecValueData as String:data]
  var status = SecItemAdd(query.merging(value){_,v in v} as CFDictionary,nil)
  if status == errSecDuplicateItem {status = SecItemUpdate(query as CFDictionary,value as CFDictionary)}
  guard status == errSecSuccess, readKey() == data else {
    dialog.informativeText = "Salvataggio o verifica non riusciti (\(status)). Controlla che il Portachiavi sia sbloccato."
    continue
  }
  activate()
}
