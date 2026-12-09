import AppKit
import AVFoundation
import Combine

@MainActor
final class Recorder: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    enum Phase: Equatable {
        case idle, preparing, recording, saving, saved, failure
    }

    struct Meter {
        var elapsed: TimeInterval = 0
        var level: Double = 0
        var peak: Double = 0
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var meter = Meter()
    @Published private(set) var notes: [VoiceNote] = []
    @Published private(set) var playing: URL?
    @Published private(set) var playbackProgress: Double = 0
    @Published private(set) var errorText: String?
    @Published private(set) var libraryError: String?
    @Published private(set) var needsMicSettings = false

    let store: NoteStore
    var didFinalize: (() -> Void)?

    private var recorder: AVAudioRecorder?
    private var draft: NoteStore.Draft?
    private var player: AVAudioPlayer?
    private var meterTimer: Timer?
    private var playerTimer: Timer?
    private var attempt: UUID?

    init(store: NoteStore = NoteStore()) {
        self.store = store
        super.init()
        store.recoverDrafts()
        reloadNotes()
    }

    func start() {
        guard phase != .preparing, phase != .recording, phase != .saving else { return }
        stopPlayback()
        meter = Meter()
        errorText = nil
        needsMicSettings = false
        phase = .preparing

        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            beginCapture()
        case .notDetermined:
            let identifier = UUID()
            attempt = identifier
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
                Task { @MainActor in
                    guard let self, self.attempt == identifier else { return }
                    self.attempt = nil
                    if allowed {
                        self.beginCapture()
                    } else {
                        self.microphoneDenied()
                    }
                }
            }
        case .denied, .restricted:
            microphoneDenied()
        @unknown default:
            microphoneDenied()
        }
    }

    func cancelPreparation() {
        guard phase == .preparing else { return }
        attempt = nil
        phase = .idle
    }

    private func microphoneDenied() {
        needsMicSettings = true
        fail("Разрешите Droplet использовать микрофон в настройках macOS.")
    }

    private func beginCapture() {
        do {
            let draft = try store.newDraft()
            self.draft = draft
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            let capture = try AVAudioRecorder(url: draft.url, settings: settings)
            capture.delegate = self
            capture.isMeteringEnabled = true
            guard capture.prepareToRecord(), capture.record() else {
                throw CocoaError(.fileWriteUnknown)
            }
            recorder = capture
            phase = .recording
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateMeter() }
            }
            meterTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        } catch {
            if let draft { store.discardEmptyDraft(draft) }
            draft = nil
            fail("Не удалось начать запись. Проверьте микрофон и свободное место.")
        }
    }

    private func updateMeter() {
        guard let recorder, phase == .recording else { return }
        recorder.updateMeters()

        func normalized(_ db: Float) -> Double {
            pow(min(1, max(0, (Double(db) + 52) / 52)), 1.45)
        }

        let target = normalized(recorder.averagePower(forChannel: 0))
        let peak = normalized(recorder.peakPower(forChannel: 0))
        let rate = target > meter.level ? 0.58 : 0.16
        meter = Meter(
            elapsed: recorder.currentTime,
            level: meter.level + (target - meter.level) * rate,
            peak: max(peak, meter.peak * 0.82)
        )
    }

    func stop() {
        guard let recorder, phase == .recording else { return }
        updateMeter()
        meterTimer?.invalidate()
        meterTimer = nil
        phase = .saving
        recorder.stop()
        let url = recorder.url
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.phase == .saving else { return }
            self.finish(url: url)
        }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        Task { @MainActor [weak self] in self?.finish(url: url) }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let url = recorder.url
        Task { @MainActor [weak self] in
            guard let self, self.recorder?.url == url else { return }
            self.stop()
        }
    }

    private func finish(url: URL) {
        guard recorder?.url == url, let draft else { return }
        meterTimer?.invalidate()
        meterTimer = nil
        recorder = nil
        self.draft = nil
        defer { didFinalize?() }

        do {
            guard let note = try store.commit(draft) else {
                fail("Запись слишком короткая. Попробуйте ещё раз.")
                return
            }
            meter = Meter(elapsed: note.duration)
            reloadNotes()
            phase = .saved
        } catch {
            fail("Не удалось сохранить аудио. Проверьте свободное место и попробуйте ещё раз.")
        }
    }

    func reset() {
        guard phase == .saved || phase == .failure else { return }
        phase = .idle
    }

    func reloadNotes() {
        do {
            notes = try store.notes()
            libraryError = nil
        } catch {
            libraryError = "Не удалось открыть папку записей."
        }
    }

    func togglePlayback(_ note: VoiceNote) {
        guard phase != .recording, phase != .preparing, phase != .saving else { return }
        if playing == note.url {
            stopPlayback()
            return
        }

        stopPlayback()
        do {
            let audio = try AVAudioPlayer(contentsOf: note.url)
            audio.delegate = self
            guard audio.play() else { throw CocoaError(.fileReadUnknown) }
            player = audio
            playing = note.url
            libraryError = nil
            let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let player = self.player, player.duration > 0 else { return }
                    self.playbackProgress = player.currentTime / player.duration
                }
            }
            playerTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        } catch {
            libraryError = "Не удалось воспроизвести эту запись."
            reloadNotesIfMissing(note)
        }
    }

    private func reloadNotesIfMissing(_ note: VoiceNote) {
        if !FileManager.default.fileExists(atPath: note.url.path) {
            notes.removeAll { $0.id == note.id }
        }
    }

    func stopPlayback() {
        playerTimer?.invalidate()
        playerTimer = nil
        player?.stop()
        player = nil
        if playing != nil { playing = nil }
        if playbackProgress != 0 { playbackProgress = 0 }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let url = player.url
        Task { @MainActor [weak self] in
            guard let self, self.player?.url == url, self.player?.isPlaying == false else { return }
            self.stopPlayback()
        }
    }

    private func fail(_ message: String) {
        meter = Meter()
        errorText = message
        phase = .failure
    }

    #if DEBUG
    func preview(level: Double = 0.5) {
        phase = .recording
        meter = Meter(elapsed: 7, level: level, peak: level + 0.13)
    }

    func finishPreview() {
        meter = Meter(elapsed: meter.elapsed)
        phase = .saved
    }
    #endif
}
