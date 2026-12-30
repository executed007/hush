import Foundation

/// A WhatsApp function that Hush replaces.
struct Hook {
    let feature, className, selector: String
    /// The function's argument and return types, as the Objective-C runtime spells them.
    let shape: String

    /// False if WhatsApp renamed the function or changed how it is called.
    var matches: Bool {
        guard let cls = NSClassFromString(className),
              let method = class_getInstanceMethod(cls, NSSelectorFromString(selector)),
              let found = method_getTypeEncoding(method) else { return false }
        return String(cString: found) == shape
    }
}

/// A feature works only if all its functions match and its block is in place.
func status(of hooks: [Hook], blocked: Set<String>) -> [String: String] {
    Dictionary(grouping: hooks, by: \.feature).mapValues { group in
        group.allSatisfy { $0.matches && blocked.contains($0.feature) } ? "working" : "broken"
    }
}
