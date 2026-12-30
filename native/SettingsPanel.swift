import SwiftUI

/// One switch per feature. Changes apply at once.
struct SettingsPanel: View {
    let status: [String: String]
    let close: () -> Void
    @State private var on = PrivacyController.shared.switches.on

    private static let rows: [(Feature, String, String)] = [
        (.ticks, "Hide blue ticks", "Also hides that you played a voice note or viewed a status. View-once messages still show as opened. Your phone may keep showing these chats as unread. To send ticks for one chat, choose Privacy > Mark as Read. If you switch this off, a chat you open also sends its held-back ticks."),
        (.typing, "Hide typing and recording", "Others don't see when you type or record."),
        (.deleted, "Keep deleted messages", "Messages others delete stay, marked “Deleted”. Ones deleted before they reach Hush can't be kept."),
        (.lock, "Lock with Touch ID", "Locks at launch, after 5 minutes away and after sleep. Your Mac password also works."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Hush Settings").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ForEach(Self.rows, id: \.0) { feature, title, detail in
                Toggle(isOn: binding(feature)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.headline)
                        Text(detail).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                        if status[feature.rawValue] == "working" {
                            Label("Working", systemImage: "checkmark.circle").font(.callout).foregroundColor(.secondary)
                        } else {
                            Label("Not working in this version of WhatsApp", systemImage: "exclamationmark.triangle.fill")
                                .font(.callout).foregroundColor(.red)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
            }
            Text("These apply in Hush only. Reading or typing on your phone still shows.").font(.callout).foregroundColor(.secondary)
            HStack { Spacer(); Button("Done", action: close).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent) }
        }
        .padding(24)
        .frame(width: 460)
    }

    private func binding(_ feature: Feature) -> Binding<Bool> {
        Binding(get: { on.contains(feature.rawValue) }, set: { new in
            PrivacyController.shared.switches.set(feature, new)
            on = PrivacyController.shared.switches.on
            CoverController.shared.settingsChanged()
        })
    }
}
