/// The raw value is WhatsApp's forwarding score. 127 is what it uses for "Forwarded many times".
enum ForwardLabel: UInt32, CaseIterable { case none = 0, forwarded = 1, many = 127 }

/// The label for the next message only.
struct NextLabel {
    private(set) var label: ForwardLabel?
    private var chat: String?

    mutating func choose(_ label: ForwardLabel, chat: String) {
        self.label = label
        self.chat = chat
    }

    /// The label for a message being sent, if one applies. Any send uses it up.
    mutating func take(for chat: String?) -> ForwardLabel? {
        defer { cancel() }
        // A real forward goes to another chat, so "no label" follows it. A visible label never does.
        return label == ForwardLabel.none || chat == self.chat ? label : nil
    }

    mutating func opened(_ chat: String?) { if chat != self.chat { cancel() } }

    mutating func cancel() { label = nil; chat = nil }
}
