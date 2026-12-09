#if DEBUG
import AVFoundation
import Foundation

@MainActor
func verifyStorage(at folder: URL) throws {
    func expect(_ passed: @autoclosure () -> Bool, _ message: String) throws {
        if !passed() { throw NSError(domain: "DropletSmokeTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    let store = NoteStore(directory: folder)
    let draft = try store.newDraft()
    let audioSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1
    ]
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 18_000)!
    buffer.frameLength = buffer.frameCapacity
    let samples = buffer.floatChannelData![0]
    for i in 0..<Int(buffer.frameLength) { samples[i] = 0.06 * sin(Float(i) * 0.063) }

    func write(_ url: URL) throws {
        let file = try AVAudioFile(forWriting: url, settings: audioSettings)
        try file.write(from: buffer)
    }

    try write(draft.url)
    guard let note = try store.commit(draft) else { throw CocoaError(.fileReadCorruptFile) }
    try expect(note.duration > 0.3 && note.duration < 1, "AAC duration is outside bounds")
    let audio = try AVAudioPlayer(contentsOf: note.url)
    try expect(audio.prepareToPlay(), "Saved note is not playable")
    try expect(!FileManager.default.fileExists(atPath: draft.url.path), "Draft was not moved into the library")
    let saved = try store.notes()
    try expect(saved.map(\.url) == [note.url], "Saved note was not reloaded")

    let pending = try store.newDraft()
    try write(pending.url)
    store.recoverDrafts()
    store.recoverDrafts()
    let recovered = try store.notes()
    try expect(recovered.count == 2, "Interrupted recording was not recovered exactly once")
    print("AAC save, playback preparation, library reload and draft recovery passed")
}
#endif
