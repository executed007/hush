import CryptoKit
import Foundation
import Security

/// Stands in for the system keychain, which refuses a re-signed app. Results match the SecItem calls.
public final class KeyStore {
    private typealias Item = [String: Any]
    private let file: URL
    private let key: SymmetricKey
    private let lock = NSLock()
    private var items: [Item] = []

    private static let value = kSecValueData as String
    private static let group = kSecAttrAccessGroup as String
    /// The attributes that make an item unique.
    private static let identity = [kSecClass, kSecAttrAccount, kSecAttrService, kSecAttrApplicationTag,
                                   kSecAttrApplicationLabel].map { $0 as String }
    /// Protection and sync options that don't apply to a local file.
    private static let ignored = Set([kSecAttrAccessible, kSecAttrAccessControl, kSecAttrSynchronizable,
                                      kSecUseDataProtectionKeychain].map { $0 as String })

    /// Throws, leaving the file alone, if it exists but can't be opened with this key.
    public init(file: URL, key: SymmetricKey) throws {
        self.file = file
        self.key = key
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let plain = try AES.GCM.open(.init(combined: Data(contentsOf: file)), using: key)
        guard let saved = try PropertyListSerialization.propertyList(from: plain, format: nil) as? [Item] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        items = saved
    }

    public var count: Int { lock.withLock { items.count } }

    public func add(_ query: [String: Any]) -> (OSStatus, Any?) {
        lock.withLock {
            let item = Self.stored(query)
            guard Self.canSave(item) else { return (errSecUnimplemented, nil) }
            let same = items.contains { old in
                (Self.identity + [Self.group]).allSatisfy { Self.equal(old[$0], item[$0]) }
            }
            if same { return (errSecDuplicateItem, nil) }
            let status = save(items + [item])
            return (status, status == errSecSuccess ? Self.shape(item, query) : nil)
        }
    }

    public func copy(_ query: [String: Any]) -> (OSStatus, Any?) {
        lock.withLock {
            let found = matches(query).map { items[$0] }
            guard let first = found.first else { return (errSecItemNotFound, nil) }
            let all = query[kSecMatchLimit as String] as? String == kSecMatchLimitAll as String
            return (errSecSuccess, all ? found.compactMap { Self.shape($0, query) } : Self.shape(first, query))
        }
    }

    public func update(_ query: [String: Any], _ changes: [String: Any]) -> OSStatus {
        lock.withLock {
            let found = matches(query), changes = Self.stored(changes)
            guard !found.isEmpty else { return errSecItemNotFound }
            guard Self.canSave(changes) else { return errSecUnimplemented }
            var next = items
            for i in found { next[i].merge(changes) { $1 } }
            return save(next)
        }
    }

    public func delete(_ query: [String: Any]) -> OSStatus {
        lock.withLock {
            let found = Set(matches(query))
            guard !found.isEmpty else { return errSecItemNotFound }
            return save(items.indices.filter { !found.contains($0) }.map { items[$0] })
        }
    }

    /// Keeps the change only once it is safely on disk.
    private func save(_ next: [Item]) -> OSStatus {
        do {
            let plain = try PropertyListSerialization.data(fromPropertyList: next, format: .binary, options: 0)
            let sealed = try AES.GCM.seal(plain, using: key).combined!
            let temporary = file.appendingPathExtension("new")
            try? FileManager.default.removeItem(at: temporary)
            guard FileManager.default.createFile(atPath: temporary.path, contents: sealed,
                                                 attributes: [.posixPermissions: 0o600]) else { return errSecIO }
            // On disk before it replaces the old file, or a power cut could leave neither.
            let written = try FileHandle(forWritingTo: temporary)
            try written.synchronize()
            try written.close()
            guard rename(temporary.path, file.path) == 0 else { return errSecIO }
        } catch { return errSecIO }
        items = next
        return errSecSuccess
    }

    private func matches(_ query: Item) -> [Int] {
        let wanted = Self.stored(query).filter { $0.key != Self.value }
        return items.indices.filter { i in
            wanted.allSatisfy { k, v in
                // An item saved without a group matches any, as the system's default group would.
                Self.equal(items[i][k], v) || (k == Self.group && items[i][k] == nil)
            }
        }
    }

    private static func equal(_ a: Any?, _ b: Any?) -> Bool { (a as? NSObject) == (b as? NSObject) }

    /// Drops the parts of a query that say how to search or what to return.
    private static func stored(_ query: Item) -> Item {
        query.filter { k, _ in !["r_", "m_", "u_"].contains(where: k.hasPrefix) && !ignored.contains(k) }
    }

    private static func canSave(_ item: Item) -> Bool {
        PropertyListSerialization.propertyList(item, isValidFor: .binary)
    }

    private static func shape(_ item: Item, _ query: Item) -> Any? {
        let wants = { (k: CFString) in query[k as String] as? Bool ?? false }
        if wants(kSecReturnAttributes) { return wants(kSecReturnData) ? item : item.filter { $0.key != value } }
        return wants(kSecReturnData) ? item[value] : nil
    }
}
