/// The WhatsApp functions Hush replaces, as found in 26.49.75.
let hooks = [
    Hook(feature: "ticks", className: "XMPPConnectionMain",
         selector: "sendReadReceiptsForMessagesIfNeeded:peripheralDeviceOrigin:", shape: "v32@0:8@16@24"),
    Hook(feature: "typing", className: "XMPPPresenceControllerMain",
         selector: "reportChatState:forJID:needsChatStateUpdate:isMetaAIMentioned:mentionedAgentJID:",
         shape: "v48@0:8Q16@24B32B36@40"),
    Hook(feature: "deleted", className: "WAChatStorage",
         selector: "revokeIncomingMessage:triggeredByMessageWithID:onDate:outOfOrder:revokedByAdminUserJID:deferAction:",
         shape: "v60@0:8@16@24@32B40@44@?52"),
]
/// Features whose blocks are in place. Empty until the blocks are written, so Hush warns instead of pretending.
let blocked: Set<String> = []

#if COUNTING
/// Related functions, counted to spot a tick, typing or deletion that takes another path.
private let nearby = [
    Hook(feature: "played", className: "XMPPConnectionMain", selector: "sendPlayedReceiptsForMessages:", shape: "v24@0:8@16"),
    Hook(feature: "ticks from own devices", className: "XMPPConnectionMain",
         selector: "scheduleReadReceiptsForMessagesReadSelfByPeerWatermark:", shape: "v24@0:8@16"),
    Hook(feature: "read sync", className: "XMPPConnectionMain",
         selector: "sendReadSelfWatermarkReadReceiptsForMessages:", shape: "v24@0:8@16"),
    Hook(feature: "typing asked", className: "WAChatManager",
         selector: "changeOutgoingChatState:forChatJID:needsChatStateUpdate:isMetaAIMentioned:mentionedAgentJID:",
         shape: "v48@0:8Q16@24B32B36@40"),
    Hook(feature: "deleted notice", className: "WAChatStorage", selector: "cancelNotificationsForRevokedMessage:",
         shape: "v24@0:8@16"),
]
/// For the helper test only. Logs a number per call, never contents.
func startCounting() {
    for hook in hooks + nearby {
        let ready = count(hook) { log.notice("COUNT \(hook.feature, privacy: .public): \($0)") }
        log.notice("counting \(hook.feature, privacy: .public): \(ready)")
    }
}
#endif
