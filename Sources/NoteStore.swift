import AppKit
import AudioToolbox
import Foundation

struct VoiceNote: Identifiable {
    let url: URL
    let date: Date
    let duration: TimeInterval

    var id: URL { url }
}

struct NoteStore {
    struct Draft {
        let url: URL
        let date: Date
        let id: UUID
    }

    let directory: URL
    private var staging: URL { directory.appendingPathComponent(".incoming", isDirectory: true) }
    private let files = FileManager.default

    init(directory: URL? = nil) {
        let destination = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Droplet/Recordings", isDirectory: true)
        self.directory = destination.resolvingSymlinksInPath()
    }

    func newDraft() throws -> Draft {
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        let id = UUID()
        return Draft(url: staging.appendingPathComponent(id.uuidString + ".m4a"), date: .now, id: id)
    }

    func commit(_ draft: Draft) throws -> VoiceNote? {
        guard let duration = playableDuration(of: draft.url) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard duration >= 0.1 else {
            try? files.removeItem(at: draft.url)
            return nil
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stamp = formatter.string(from: draft.date)
        let name = "Заметка \(stamp) — \(draft.id.uuidString.prefix(8)).m4a"
        let destination = directory.appendingPathComponent(name)
        try files.moveItem(at: draft.url, to: destination)
        return VoiceNote(url: destination, date: draft.date, duration: duration)
    }

    func recoverDrafts() {
        guard let urls = try? files.contentsOfDirectory(
            at: staging, includingPropertiesForKeys: [.creationDateKey]
        ) else { return }
        for url in urls where url.pathExtension == "m4a" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
            let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
            _ = try? commit(Draft(url: url, date: date, id: id))
        }
    }

    func discardEmptyDraft(_ draft: Draft) {
        if (playableDuration(of: draft.url) ?? 0) < 0.1 {
            try? files.removeItem(at: draft.url)
        }
    }

    func notes() throws -> [VoiceNote] {
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        return try files.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ).compactMap { url in
            guard url.pathExtension.lowercased() == "m4a",
                  let attributes = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .isRegularFileKey]),
                  attributes.isRegularFile == true,
                  let duration = playableDuration(of: url), duration > 0 else { return nil }
            let date = attributes.creationDate ?? attributes.contentModificationDate ?? .distantPast
            return VoiceNote(url: url.resolvingSymlinksInPath(), date: date, duration: duration)
        }.sorted { $0.date > $1.date }
    }

    private func playableDuration(of url: URL) -> TimeInterval? {
        var file: AudioFileID?
        guard AudioFileOpenURL(url as CFURL, .readPermission, 0, &file) == noErr,
              let file else { return nil }
        defer { AudioFileClose(file) }

        var duration: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        let result = AudioFileGetProperty(file, kAudioFilePropertyEstimatedDuration, &size, &duration)
        return result == noErr && duration.isFinite ? duration : nil
    }
}

func clockText(_ duration: TimeInterval) -> String {
    let seconds = Int(max(0, duration.rounded(.down)))
    let minutes = seconds / 60
    if minutes >= 60 {
        return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds % 60)
    }
    return String(format: "%02d:%02d", minutes, seconds % 60)
}
