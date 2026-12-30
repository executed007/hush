import Foundation

/// Reports each call to a function, then runs it unchanged. Reports only how many messages, or which typing state.
func count(_ hook: Hook, report: @escaping (Int) -> Void) -> Bool {
    // Raw pointers, so the originals see exactly what WhatsApp passed.
    typealias P = UnsafeRawPointer
    guard hook.matches, let cls = NSClassFromString(hook.className) else { return false }
    let selector = NSSelectorFromString(hook.selector)
    guard let method = class_getInstanceMethod(cls, selector) else { return false }
    let original = method_getImplementation(method)
    func size(_ p: P?) -> Int {
        guard let p else { return 0 }
        let object = Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
        return (object as? NSArray)?.count ?? (object as? NSSet)?.count ?? (object as? NSOrderedSet)?.count ?? 1
    }
    let block: Any
    switch hook.shape {
    case "v24@0:8@16":
        let run = unsafeBitCast(original, to: (@convention(c) (P, Selector, P?) -> Void).self)
        let b: @convention(block) (P, P?) -> Void = { report(size($1)); run($0, selector, $1) }
        block = b
    case "v32@0:8@16@24":
        let run = unsafeBitCast(original, to: (@convention(c) (P, Selector, P?, P?) -> Void).self)
        let b: @convention(block) (P, P?, P?) -> Void = { report(size($1)); run($0, selector, $1, $2) }
        block = b
    case "v48@0:8Q16@24B32B36@40":
        let run = unsafeBitCast(original, to: (@convention(c) (P, Selector, UInt, P?, Bool, Bool, P?) -> Void).self)
        let b: @convention(block) (P, UInt, P?, Bool, Bool, P?) -> Void = {
            report(Int(truncatingIfNeeded: $1)); run($0, selector, $1, $2, $3, $4, $5)
        }
        block = b
    case "v60@0:8@16@24@32B40@44@?52":
        let run = unsafeBitCast(original, to: (@convention(c) (P, Selector, P?, P?, P?, Bool, P?, P?) -> Void).self)
        let b: @convention(block) (P, P?, P?, P?, Bool, P?, P?) -> Void = {
            report(size($1)); run($0, selector, $1, $2, $3, $4, $5, $6)
        }
        block = b
    default: return false
    }
    method_setImplementation(method, imp_implementationWithBlock(block))
    return true
}
