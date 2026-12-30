import CryptoKit
import Foundation
import Security
import os

let log = Logger(subsystem: "local.hush.native", category: "hush")
let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/Hush")
private let store = openStore()

@_cdecl("hush_start") func hushStart() {
    do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    catch { stop("Hush can't create its storage folder.") }
    // Held until exit. Two copies running at once would overwrite each other's login keys.
    let lock = open(folder.appendingPathComponent("running").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { stop("Hush is already open.") }
    useOwnSharedFolders()
    log.notice("started with \(store.count) saved keys")
    PrivacyController.shared.start()
    CoverController.shared.start()
    LabelController.shared.start()
}

/// The app asks for WhatsApp's shared folders. Give it folders of its own instead.
private func useOwnSharedFolders() {
    let selector = #selector(FileManager.containerURL(forSecurityApplicationGroupIdentifier:))
    guard let method = class_getInstanceMethod(FileManager.self, selector) else { stop("Hush can't set up its folders.") }
    let replacement: @convention(block) (FileManager, NSString) -> NSURL? = { files, group in
        let url = folder.appendingPathComponent("Groups/\(group.lastPathComponent)")
        try? files.createDirectory(at: url, withIntermediateDirectories: true)
        return url as NSURL
    }
    method_setImplementation(method, imp_implementationWithBlock(replacement))
}

// MARK: Login keys

private func openStore() -> KeyStore {
    let file = folder.appendingPathComponent("keys")
    do {
        return try KeyStore(file: file, key: masterKey(mayCreate: !FileManager.default.fileExists(atPath: file.path)))
    } catch {
        stop("Hush can't open its saved login. Nothing was changed. If macOS asked for your password, reopen Hush and choose Always Allow.")
    }
}

/// These older calls are hidden from this kind of app, but are the only ones that work without a developer certificate.
private func masterKey(mayCreate: Bool) throws -> SymmetricKey {
    typealias Find = @convention(c) (CFTypeRef?, UInt32, UnsafePointer<CChar>, UInt32, UnsafePointer<CChar>,
                                     UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UnsafeMutableRawPointer?>,
                                     UnsafeMutableRawPointer?) -> OSStatus
    typealias Add = @convention(c) (CFTypeRef?, UInt32, UnsafePointer<CChar>, UInt32, UnsafePointer<CChar>,
                                    UInt32, UnsafeRawPointer, UnsafeMutableRawPointer?) -> OSStatus
    typealias Free = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> OSStatus
    let any = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
    guard let find = dlsym(any, "SecKeychainFindGenericPassword"), let add = dlsym(any, "SecKeychainAddGenericPassword"),
          let free = dlsym(any, "SecKeychainItemFreeContent") else { throw CocoaError(.featureUnsupported) }
    let service = "Hush login key", account = "local.hush.native"
    var length: UInt32 = 0, bytes: UnsafeMutableRawPointer?
    let status = unsafeBitCast(find, to: Find.self)(nil, UInt32(service.utf8.count), service, UInt32(account.utf8.count),
                                                    account, &length, &bytes, nil)
    if status == errSecSuccess, let bytes {
        defer { _ = unsafeBitCast(free, to: Free.self)(nil, bytes) }
        guard length == 32 else { throw CocoaError(.fileReadCorruptFile) }
        return SymmetricKey(data: Data(bytes: bytes, count: 32))
    }
    log.error("master key lookup: \(status)")
    guard status == errSecItemNotFound, mayCreate else { throw CocoaError(.fileReadNoPermission) }
    let key = SymmetricKey(size: .bits256)
    let added = key.withUnsafeBytes {
        unsafeBitCast(add, to: Add.self)(nil, UInt32(service.utf8.count), service, UInt32(account.utf8.count), account,
                                         32, $0.baseAddress!, nil)
    }
    guard added == errSecSuccess else { log.error("master key save: \(added)"); throw CocoaError(.fileWriteNoPermission) }
    return key
}

/// Shows why, then quits. Used before the app has any screen of its own.
private func stop(_ reason: String) -> Never {
    log.error("stopped: \(reason, privacy: .public)")
    typealias Alert = @convention(c) (CFTimeInterval, CFOptionFlags, CFURL?, CFURL?, CFURL?, CFString, CFString?, CFString?,
                                      CFString?, CFString?, UnsafeMutablePointer<CFOptionFlags>) -> Int32
    if let alert = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CFUserNotificationDisplayAlert") {
        var answer: CFOptionFlags = 0
        _ = unsafeBitCast(alert, to: Alert.self)(0, 0, nil, nil, nil, "Hush" as CFString, reason as CFString, "Quit" as CFString,
                                                 nil, nil, &answer)
    }
    exit(1)
}

private func answer(_ result: (OSStatus, Any?), _ out: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    out?.initialize(to: result.1 as CFTypeRef?)
    return checked(result.0)
}
/// Carrying on with keys that weren't saved could unlink the account at the next launch.
private func checked(_ status: OSStatus) -> OSStatus {
    if status == errSecIO { stop("Hush couldn't save its login keys. Check that this Mac has free space, then open Hush again.") }
    if status == errSecUnimplemented { log.error("unsupported key type") }
    return status
}
private func dictionary(_ d: CFDictionary) -> [String: Any] { d as? [String: Any] ?? [:] }

@_cdecl("hush_add") func hushAdd(_ q: CFDictionary, _ out: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    answer(store.add(dictionary(q)), out)
}
@_cdecl("hush_copy") func hushCopy(_ q: CFDictionary, _ out: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    answer(store.copy(dictionary(q)), out)
}
@_cdecl("hush_update") func hushUpdate(_ q: CFDictionary, _ changes: CFDictionary) -> OSStatus {
    checked(store.update(dictionary(q), dictionary(changes)))
}
@_cdecl("hush_delete") func hushDelete(_ q: CFDictionary) -> OSStatus { checked(store.delete(dictionary(q))) }
