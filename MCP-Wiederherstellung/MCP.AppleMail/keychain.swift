import Foundation
import Security
struct Entry: Decodable { let service: String; let account: String; let password: String }
do {
 let entries = try JSONDecoder().decode([Entry].self, from: FileHandle.standardInput.readDataToEndOfFile())
 for e in entries {
  let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: e.service, kSecAttrAccount as String: e.account]
  let existing = SecItemCopyMatching(query as CFDictionary, nil)
  if existing == errSecSuccess { continue }
  guard existing == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(existing)) }
  var item = query
  item[kSecValueData as String] = Data(e.password.utf8)
  let result = SecItemAdd(item as CFDictionary, nil)
  guard result == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(result)) }
 }
 print("Schlüsselbund: vorhandene Einträge erhalten, fehlende ergänzt.")
} catch { fputs("Schlüsselbund-Wiederherstellung fehlgeschlagen. Bestehende Einträge wurden nicht überschrieben.\n", stderr); exit(1) }
