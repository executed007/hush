import AVFoundation
import XCTest
@testable import HushCore

final class VoiceNoteTests: XCTestCase {
    var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: dir) }

    /// 1.5 s, quiet for the first half. `right` only: the left channel stays silent.
    func tone(rate: Double = 44100, channels: AVAudioChannelCount = 1, rightOnly: Bool = false) throws -> URL {
        let url = dir.appendingPathComponent("tone.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
        let frames = AVAudioFrameCount(rate * 1.5)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for c in 0..<Int(channels) where !(rightOnly && c == 0) {
            for i in 0..<Int(frames) { buffer.floatChannelData![c][i] = sinf(Float(i) * 0.06) * (i < Int(frames) / 2 ? 0.1 : 0.8) }
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }
    /// Each page's flags, end position and packets, after checking its checksum.
    func pages(_ data: Data) -> [(flags: UInt8, granule: Int64, body: Data)] {
        var at = 0, out: [(UInt8, Int64, Data)] = []
        let b = [UInt8](data)
        while at < b.count {
            XCTAssertEqual(Array(b[at..<at + 4]), Array("OggS".utf8))
            let segments = Int(b[at + 26]), body = b[(at + 27)..<(at + 27 + segments)].reduce(0) { $0 + Int($1) }
            let end = at + 27 + segments + body
            var page = Array(b[at..<end])
            let stored = page[22..<26].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            page.replaceSubrange(22..<26, with: [0, 0, 0, 0])
            XCTAssertEqual(OggOpusWriter.crc(Data(page)), stored)
            out.append((b[at + 5], (0..<8).reversed().reduce(Int64(0)) { $0 << 8 | Int64(b[at + 6 + $1]) }, Data(b[(end - body)..<end])))
            at = end
        }
        return out
    }

    func testMakesAMonoOpusFileOfTheRightLength() throws {
        let note = try VoiceNote(encoding: try tone(), into: dir)
        XCTAssertEqual(note.seconds, 1.5, accuracy: 0.01)
        XCTAssertEqual(note.file.pathExtension, "ogg")
        let p = pages(try Data(contentsOf: note.file))
        XCTAssertEqual(p[0].flags, 2)
        XCTAssertEqual(p[0].body.prefix(10), Data("OpusHead".utf8) + [1, 1])
        XCTAssertEqual(p[1].body.prefix(8), Data("OpusTags".utf8))
        let skip = Int64(p[0].body[p[0].body.startIndex + 10]) | Int64(p[0].body[p[0].body.startIndex + 11]) << 8
        XCTAssertEqual(p.last!.flags, 4)
        XCTAssertEqual(p.last!.granule - skip, 72000)
    }
    func testWaveformFollowsTheLoudness() throws {
        let bars = try VoiceNote(encoding: try tone(), into: dir).waveform
        XCTAssertEqual(bars.count, 64)
        XCTAssertEqual(bars.max(), 100)
        XCTAssertLessThan(bars[10], 20)
        XCTAssertGreaterThan(bars[50], 90)
    }
    func testKeepsSoundThatIsOnlyOnTheRight() throws {
        let note = try VoiceNote(encoding: try tone(channels: 2, rightOnly: true), into: dir)
        XCTAssertEqual(note.waveform.max(), 100)
        let loud = try Data(contentsOf: note.file).count
        XCTAssertGreaterThan(loud, 3000, "silence would encode to almost nothing")
    }
    func testLeavesTheOriginalAlone() throws {
        let url = try tone(), before = try Data(contentsOf: url)
        let note = try VoiceNote(encoding: url, into: dir)
        XCTAssertNotEqual(note.file, url)
        XCTAssertEqual(try Data(contentsOf: url), before)
    }
    func testRefusesWhatIsNotAudio() throws {
        let url = dir.appendingPathComponent("a.mp3")
        try Data("not audio".utf8).write(to: url)
        XCTAssertThrowsError(try VoiceNote(encoding: url, into: dir)) { XCTAssertEqual($0 as? VoiceNote.Problem, .unreadable) }
    }
    func testRefusesAnEmptyRecording() throws {
        let url = dir.appendingPathComponent("empty.wav")
        _ = try AVAudioFile(forWriting: url, settings: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!.settings)
        XCTAssertThrowsError(try VoiceNote(encoding: url, into: dir))
    }
}
