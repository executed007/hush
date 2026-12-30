/// The WhatsApp functions Hush replaces or uses, as found in 26.49.75.
enum Hooks {
    static let ticks = Hook(feature: "ticks", className: "XMPPConnectionMain",
                            selector: "sendReadReceiptsForMessagesIfNeeded:peripheralDeviceOrigin:", shape: "v32@0:8@16@24")
    static let played = Hook(feature: "ticks", className: "XMPPConnectionMain",
                             selector: "sendPlayedReceiptsForMessages:", shape: "v24@0:8@16")
    static let statuses = Hook(feature: "ticks", className: "WAStatusXMPPService",
                               selector: "sendReadReceiptsForStatuses:", shape: "v24@0:8@16")
    static let typing = Hook(feature: "typing", className: "XMPPPresenceControllerMain",
                             selector: "reportChatState:forJID:needsChatStateUpdate:isMetaAIMentioned:mentionedAgentJID:",
                             shape: "v48@0:8Q16@24B32B36@40")
    static let deletion = Hook(feature: "deleted", className: "WAChatStorage",
                               selector: "revokeIncomingMessage:triggeredByMessageWithID:onDate:outOfOrder:revokedByAdminUserJID:deferAction:",
                               shape: "v60@0:8@16@24@32B40@44@?52")

    // The small "Edited" marker beside a message's time.
    private static let snapshot = "WAMessageSliceViewsStatus.StatusComponentMessageSnapshot"
    static let editedInMessage = Hook(feature: "deleted", className: "WAMessage", selector: "resolvedShouldShowEditedIndicator",
                                      shape: "B16@0:8")
    static let editedInSnapshot = Hook(feature: "deleted", className: snapshot, selector: "resolvedShouldShowEditedIndicator",
                                       shape: "B16@0:8")
    static let editedInSlice = Hook(feature: "deleted", className: "WAMessageStatusSlice",
                                    selector: "shouldShowEditedIndicatorForSliceModel:", shape: "B24@0:8@16")
    static let footer = Hook(feature: "deleted", className: "WAMessageStatusSlice", selector: "attributedStringForMessage:",
                             shape: "@24@0:8@16")
    static let editedWord = Hook(feature: "deleted", className: "WAMessageStatusSlice", selector: "attributedStringForEdited",
                                 shape: "@16@0:8")
    static let marker = [editedInMessage, editedInSnapshot, editedInSlice, footer, editedWord]

    // Used, not replaced.
    static let recent = Hook(feature: "ticks", className: "WAChatStorage",
                             selector: "fetchMessagesForChatSession:predicate:limit:ascending:", shape: "@44@0:8@16@24q32B40")
    static let redraw = Hook(feature: "deleted", className: "WAChatMessagesVCStrict.WAChatMessagesViewController",
                             selector: "invalidateAndReloadMessagesMatching:", shape: "v24@0:8@?16")

    /// Everything the features depend on.
    static let all = [ticks, played, statuses, typing, deletion, recent, redraw] + marker
}

#if COUNTING
/// Related functions, counted to spot a tick, typing or deletion that takes another path.
private let nearby = [
    Hook(feature: "ticks from own devices", className: "XMPPConnectionMain",
         selector: "scheduleReadReceiptsForMessagesReadSelfByPeerWatermark:", shape: "v24@0:8@16"),
    Hook(feature: "read sync", className: "XMPPConnectionMain",
         selector: "sendReadSelfWatermarkReadReceiptsForMessages:", shape: "v24@0:8@16"),
    Hook(feature: "status views", className: "WAStatusXMPPService", selector: "sendReadReceiptsForStatuses:", shape: "v24@0:8@16"),
]
/// For the helper test only. Logs a number per attempt, blocked or not, and never contents.
func startCounting() {
    for hook in [Hooks.ticks, Hooks.typing, Hooks.deletion] + nearby {
        let ready = count(hook) { log.notice("COUNT \(hook.feature, privacy: .public): \($0)") }
        log.notice("counting \(hook.feature, privacy: .public): \(ready)")
    }
}
#endif
