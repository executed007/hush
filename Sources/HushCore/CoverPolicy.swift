/// Hides the chats unless every enabled privacy block is known to be safe.
public func cover(locked: Bool, offline: Bool, enabled: Set<String>, status: [String: String],
                  acknowledged: Bool) -> Cover {
    if locked { return .lock }
    if offline { return .offline }
    let blocks = ["ticks", "typing"].filter(enabled.contains)
    // Anything missing or unrecognised counts as not ready.
    let settled = ["loggedOut", "working", "broken"]
    if blocks.contains(where: { !settled.contains(status[$0] ?? "") }) { return .checking }
    let broken = blocks.filter { status[$0] == "broken" }
    return broken.isEmpty || acknowledged ? .none : .warning(broken)
}
