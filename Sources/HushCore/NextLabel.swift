import Foundation

/// The raw value is WhatsApp's forwarding score. 127 is what it uses for "Forwarded many times".
enum ForwardLabel: UInt32, CaseIterable { case none = 0, forwarded = 1, many = 127 }

/// The label for the next message only.
struct NextLabel {
    private(set) var label: ForwardLabel?
    private var chat: String?
    private var chosen = Date.distantPast

    mutating func choose(_ label: ForwardLabel, chat: String, at now: Date = Date()) {
        self.label = label
        self.chat = chat
        chosen = now
    }

    /// The label for a message being sent, if one applies. Any send uses it up.
    mutating func take(for chat: String?, written: Date? = nil) -> ForwardLabel? {
        // WhatsApp retries old messages through the same step. Allow 5 s for clock differences.
        if let written, written < chosen.addingTimeInterval(-5) { return nil }
        defer { cancel() }
        // A real forward goes to another chat, so "no label" follows it. A visible label never does.
        return label == ForwardLabel.none || chat == self.chat ? label : nil
    }

    /// Opening another chat drops a visible label. "No label" stays, because forwarding opens the chat it goes to.
    mutating func opened(_ chat: String?) { if chat != self.chat, label != ForwardLabel.none { cancel() } }

    mutating func cancel() { label = nil; chat = nil }
}
