import AVFoundation

/// An audio file re-encoded the way WhatsApp's microphone button records: mono Opus in an Ogg file.
/// From the owner's Forwarder app.
struct VoiceNote {
    enum Problem: Error { case unreadable, empty, failed }

    let file: URL
    let seconds: Double
    /// Loudness of each 1/64th of the recording, 0–100.
    let waveform: [Int]

    /// Reads in pieces, so long files don't fill memory. The original is only read.
    init(encoding url: URL, into folder: URL) throws {
        guard let source = try? AVAudioFile(forReading: url) else { throw Problem.unreadable }
        guard source.length > 0 else { throw Problem.empty }
        var description = AudioStreamBasicDescription(
            mSampleRate: 48000, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: 960, mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        guard let opus = AVAudioFormat(streamDescription: &description),
              let encoder = AVAudioConverter(from: source.processingFormat, to: opus),
              let chunk = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 8192) else { throw Problem.failed }
        encoder.bitRate = 32000
        encoder.downmix = true

        let total = source.length
        var bars = [Float](repeating: 0, count: 64)
        var read: AVAudioFramePosition = 0
        var finished = false, broken = false
        var ogg = OggOpusWriter(preSkip: UInt16(encoder.primeInfo.leadingFrames))
        while true {
            let out = AVAudioCompressedBuffer(format: opus, packetCapacity: 64, maximumPacketSize: max(encoder.maximumOutputPacketSize, 1500))
            let status = encoder.convert(to: out, error: nil) { _, input in
                if !finished {
                    do { try source.read(into: chunk, frameCount: 8192) } catch { broken = source.framePosition < total; chunk.frameLength = 0 }
                    finished = chunk.frameLength == 0
                }
                guard !finished else { input.pointee = .endOfStream; return nil }
                for c in 0..<Int(chunk.format.channelCount) {
                    guard let samples = chunk.floatChannelData?[c] else { continue }
                    for i in 0..<Int(chunk.frameLength) {
                        let bar = min(63, Int((read + AVAudioFramePosition(i)) * 64 / total))
                        bars[bar] = max(bars[bar], abs(samples[i]))
                    }
                }
                read += AVAudioFramePosition(chunk.frameLength)
                input.pointee = .haveData
                return chunk
            }
            guard status != .error, !broken else { throw Problem.failed }
            for p in 0..<Int(out.packetCount) {
                let packet = out.packetDescriptions![p]
                ogg.add(packet: Data(bytes: out.data + Int(packet.mStartOffset), count: Int(packet.mDataByteSize)))
            }
            if status == .endOfStream || (finished && out.packetCount == 0) { break }
        }
        let samples = Int64((Double(read) / source.processingFormat.sampleRate * 48000).rounded())
        file = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("ogg")
        try ogg.finish(samples: samples).write(to: file)
        seconds = Double(samples) / 48000
        let peak = bars.max() ?? 0
        waveform = bars.map { peak > 0 ? Int(($0 / peak * 100).rounded()) : 0 }
    }
}

/// Minimal Ogg container for one mono Opus stream (RFC 3533 pages, RFC 7845 headers).
struct OggOpusWriter {
    private var data = Data()
    private var pending: [Data] = []
    private var packets: Int64 = 0
    private var sequence: UInt32 = 0
    private let serial = UInt32.random(in: 1...UInt32.max)
    private let preSkip: UInt16

    init(preSkip: UInt16) {
        self.preSkip = preSkip
        var head = Data("OpusHead".utf8) + [1, 1]                     // version, mono
        head += Self.le(preSkip) + Self.le(UInt32(48000)) + Self.le(UInt16(0)) + [0] // input rate, gain, mapping
        writePage([head], granule: 0, flags: 2)                       // first page
        let vendor = Data("Hush".utf8)
        writePage([Data("OpusTags".utf8) + Self.le(UInt32(vendor.count)) + vendor + Self.le(UInt32(0))], granule: 0, flags: 0)
    }

    mutating func add(packet: Data) {
        // Write a full page only once another packet follows, so the last page is never empty.
        if pending.count == 50 { writePage(pending, granule: packets * 960, flags: 0); pending = [] }
        pending.append(packet)
        packets += 1
    }

    /// The last page's position tells players the exact length, so the encoder's padding isn't played.
    mutating func finish(samples: Int64) -> Data {
        writePage(pending, granule: min(packets * 960, Int64(preSkip) + samples), flags: 4)
        pending = []
        return data
    }

    private mutating func writePage(_ packets: [Data], granule: Int64, flags: UInt8) {
        let lacing = packets.flatMap { [UInt8](repeating: 255, count: $0.count / 255) + [UInt8($0.count % 255)] }
        var page = Data("OggS".utf8) + [0, flags]
        page += Self.le(granule) + Self.le(serial) + Self.le(sequence) + Self.le(UInt32(0)) + [UInt8(lacing.count)] + lacing
        packets.forEach { page += $0 }
        page.replaceSubrange(22..<26, with: Self.le(Self.crc(page)))
        data += page
        sequence += 1
    }

    private static let table: [UInt32] = (0..<256).map { i in
        (0..<8).reduce(UInt32(i) << 24) { r, _ in r & 0x8000_0000 != 0 ? (r << 1) ^ 0x04C1_1DB7 : r << 1 }
    }
    static func crc(_ data: Data) -> UInt32 {
        data.reduce(UInt32(0)) { ($0 << 8) ^ table[Int(($0 >> 24) ^ UInt32($1))] }
    }
    private static func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
}
