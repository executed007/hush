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
