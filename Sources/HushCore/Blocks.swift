import Foundation

// Each function replaces one of WhatsApp's, or changes nothing and says so if WhatsApp's no longer has the expected shape.

private func replace(_ hook: Hook, shape: String, with block: (IMP, Selector) -> Any) -> Bool {
    let selector = NSSelectorFromString(hook.selector)
    guard hook.shape == shape, hook.matches,
          let method = class_getInstanceMethod(NSClassFromString(hook.className), selector) else { return false }
    method_setImplementation(method, imp_implementationWithBlock(block(method_getImplementation(method), selector)))
    return true
}

/// Holds back read ticks. Returns a way to send them on purpose, or nil if nothing was replaced.
func blockTicks(_ hook: Hook, while on: @escaping () -> Bool) -> ((_ connection: AnyObject, _ messages: NSArray) -> Void)? {
    typealias Run = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?) -> Void
    var send: ((AnyObject, NSArray) -> Void)?
    let done = replace(hook, shape: "v32@0:8@16@24") { original, selector in
        let run = unsafeBitCast(original, to: Run.self)
        send = { run($0, selector, $1, nil) }
        let block: @convention(block) (AnyObject, AnyObject?, AnyObject?) -> Void = { if !on() { run($0, selector, $1, $2) } }
        return block
    }
    return done ? send : nil
}

/// Holds back "played" or "viewed" marks, except for items that `allow` accepts.
func blockViews(_ hook: Hook, allow: @escaping (AnyObject) -> Bool, while on: @escaping () -> Bool) -> Bool {
    typealias Run = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
    return replace(hook, shape: "v24@0:8@16") { original, selector in
        let run = unsafeBitCast(original, to: Run.self)
        let block: @convention(block) (AnyObject, AnyObject?) -> Void = { connection, messages in
            guard on() else { return run(connection, selector, messages) }
            let allowed = (messages as? [AnyObject] ?? []).filter(allow)
            if !allowed.isEmpty { run(connection, selector, allowed as NSArray) }
        }
        return block
    }
}

/// WhatsApp sends no read tick for a voice note once it's played, only a "played" mark, which Hush holds back.
/// Puts those back to "read tick waiting" and returns how many there were.
func readyForReadTick(_ messages: [NSObject]) -> Int {
    let playedUnsent = 4, readUnsent = 6
    let held = messages.filter { $0.value(forKey: "messageStatus") as? Int == playedUnsent }
    held.forEach { $0.setValue(readUnsent, forKey: "messageStatus") }
    return held.count
}

func blockTyping(_ hook: Hook, while on: @escaping () -> Bool) -> Bool {
    typealias Run = @convention(c) (AnyObject, Selector, UInt, AnyObject?, Bool, Bool, AnyObject?) -> Void
    return replace(hook, shape: "v48@0:8Q16@24B32B36@40") { original, selector in
        let run = unsafeBitCast(original, to: Run.self)
        let block: @convention(block) (AnyObject, UInt, AnyObject?, Bool, Bool, AnyObject?) -> Void = {
            if !on() { run($0, selector, $1, $2, $3, $4, $5) }
        }
        return block
    }
}

/// Skips a deletion when `keep` says so. It gets the message, and whether the deletion arrived before the message did.
func blockDeletion(_ hook: Hook, keep: @escaping (AnyObject, Bool) -> Bool) -> Bool {
    typealias Run = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?, AnyObject?, Bool, AnyObject?, AnyObject?) -> Void
    return replace(hook, shape: "v60@0:8@16@24@32B40@44@?52") { original, selector in
        let run = unsafeBitCast(original, to: Run.self)
        let block: @convention(block) (AnyObject, AnyObject?, AnyObject?, AnyObject?, Bool, AnyObject?, AnyObject?) -> Void = {
            if let message = $1, keep(message, $4) { return }
            run($0, selector, $1, $2, $3, $4, $5, $6)
        }
        return block
    }
}
