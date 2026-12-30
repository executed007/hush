#if COUNTING
import Foundation

/// For one test only: notes which settings WhatsApp uses for a recorded voice note. Never the audio, chat or path.
func probeVoiceNotes() {
    typealias P = UnsafeRawPointer
    func note(_ way: String, _ path: P?, _ wave: P?, _ origin: Int32, _ seconds: Double) {
        let file = path.map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() as? NSString }??.pathExtension ?? "none"
        let kind = wave.map { String(describing: type(of: Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue())) } ?? "none"
        log.notice("VOICE \(way, privacy: .public): type \(file, privacy: .public), waveform \(kind, privacy: .public), origin \(origin), has length \(seconds > 0)")
    }
    let base = "outgoingWaveform:draftMetrics:attachments:"
    let status = "statusContentOriginInfo:statusDistributionInfo:"
    func hook(_ selector: String, _ shape: String) -> (Method, Selector, IMP)? {
        let h = Hook(feature: "voice", className: "WAMessageSender", selector: selector, shape: shape)
        log.notice("voice function found: \(h.matches)")
        guard h.matches, let m = class_getInstanceMethod(NSClassFromString(h.className), NSSelectorFromString(selector)) else { return nil }
        return (m, NSSelectorFromString(selector), method_getImplementation(m))
    }
    if let (m, s, o) = hook("sendMessageWithAudioFilePath:\(base)toChatSessions:mediaOrigin:\(status)statusCreativeToolsUsageInfo:duration:isViewOnce:backgroundColor:openedFromURL:statusMentionsJIDs:statusMentionsChatSessions:isPremiumMessage:completion:",
                            "v136@0:8@16@24@32@40@48i56@60@68@76d84B92@96B104@108@116B124@?128") {
        let run = unsafeBitCast(o, to: (@convention(c) (P, Selector, P?, P?, P?, P?, P?, Int32, P?, P?, P?, Double, Bool, P?, Bool, P?, P?, Bool, P?) -> Void).self)
        let b: @convention(block) (P, P?, P?, P?, P?, P?, Int32, P?, P?, P?, Double, Bool, P?, Bool, P?, P?, Bool, P?) -> Void = {
            note("file", $1, $2, $6, $10)
            run($0, s, $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17)
        }
        method_setImplementation(m, imp_implementationWithBlock(b))
    }
    if let (m, s, o) = hook("sendMessageWithInProgressStreamingAudioFilePath:\(base)toChatSession:mediaOrigin:creationEntryPoint:\(status)statusResharePolicy:statusCreativeToolsUsageInfo:duration:streamingHash:streamingMediaKey:isViewOnce:backgroundColor:statusMentionsJIDs:statusMentionsChatSessions:error:",
                            "@160@0:8@16@24@32@40@48i56q60@68@76@84@92d100@108@116B124@128@136@144o^@152") {
        let run = unsafeBitCast(o, to: (@convention(c) (P, Selector, P?, P?, P?, P?, P?, Int32, Int, P?, P?, P?, P?, Double, P?, P?, Bool, P?, P?, P?, P?) -> P?).self)
        let b: @convention(block) (P, P?, P?, P?, P?, P?, Int32, Int, P?, P?, P?, P?, Double, P?, P?, Bool, P?, P?, P?, P?) -> P? = {
            note("streaming", $1, $2, $6, $12)
            return run($0, s, $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19)
        }
        method_setImplementation(m, imp_implementationWithBlock(b))
    }
}
#endif
