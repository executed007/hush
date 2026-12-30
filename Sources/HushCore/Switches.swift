import Foundation

enum Feature: String, CaseIterable { case ticks, typing, deleted, lock }

/// The owner's settings. Everything is on until switched off.
struct Switches {
    let defaults: UserDefaults

    func isOn(_ feature: Feature) -> Bool { defaults.object(forKey: "hush.\(feature.rawValue)") as? Bool ?? true }
    func set(_ feature: Feature, _ on: Bool) { defaults.set(on, forKey: "hush.\(feature.rawValue)") }
    var on: Set<String> { Set(Feature.allCases.filter(isOn).map(\.rawValue)) }
}
