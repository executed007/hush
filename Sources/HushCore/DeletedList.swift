import Foundation

/// Remembers which messages others deleted, by message ID only. Safe to use from any thread.
final class DeletedList {
    private let file: URL
    private let guarding = NSLock()
    private var ids: Set<String> = []
    /// The file couldn't be read, so it was set aside and a new list started.
    private(set) var damaged = false

    init(file: URL) {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do { ids = try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: file)) }
        catch {
            damaged = true
            try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("damaged"))
        }
    }

    func contains(_ id: String) -> Bool { guarding.withLock { ids.contains(id) } }

    func add(_ id: String) throws {
        try guarding.withLock {
            guard ids.insert(id).inserted else { return }
            try JSONEncoder().encode(ids).write(to: file, options: .atomic)
        }
    }
}

/// Swaps the word in one of WhatsApp's small labels, keeping its style and spacing.
func relabel(_ text: NSAttributedString, as word: String) -> NSAttributedString {
    let new = NSMutableAttributedString(attributedString: text), string = text.string as NSString
    let ink = CharacterSet.whitespacesAndNewlines.inverted
    let first = string.rangeOfCharacter(from: ink), last = string.rangeOfCharacter(from: ink, options: .backwards)
    guard first.location != NSNotFound else { return text }
    new.replaceCharacters(in: NSRange(location: first.location, length: NSMaxRange(last) - first.location), with: word)
    return new
}
