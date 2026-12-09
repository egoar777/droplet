import AppKit
import SwiftUI

struct NoteLibrary: View {
    @ObservedObject var recorder: Recorder
    let revealFolder: () -> Void
    let close: () -> Void

    private var isBusy: Bool {
        [.recording, .preparing, .saving].contains(recorder.phase)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Голосовые заметки")
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: revealFolder) {
                    Image(systemName: "folder")
                }
                .help("Открыть папку записей")
                .accessibilityLabel("Открыть папку записей")
                Button(action: close) {
                    Image(systemName: "xmark")
                }
                .help("Закрыть")
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Закрыть список")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 17)
            .frame(height: 53)

            Divider()
            if let error = recorder.libraryError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if recorder.notes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Пока нет записей")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Нажмите микрофон в строке меню.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 133)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(recorder.notes) { note in
                            row(note)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 9)
                }
                .frame(height: min(CGFloat(recorder.notes.count) * 55 + 13, 328))
            }
        }
        .frame(width: 336)
    }

    private func row(_ note: VoiceNote) -> some View {
        let active = recorder.playing == note.url
        let date = note.date.formatted(.dateTime
            .day().month(.wide).year().hour().minute().locale(Locale(identifier: "ru_RU")))
        return HStack(spacing: 10) {
            Button { recorder.togglePlayback(note) } label: {
                Image(systemName: active ? "stop.fill" : "play.fill")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 33, height: 33)
                    .background(.quaternary, in: Circle())
            }
            .buttonStyle(.borderless)
            .disabled(isBusy)
            .accessibilityLabel(active ? "Остановить воспроизведение" : "Воспроизвести запись от \(date)")

            VStack(alignment: .leading, spacing: 4) {
                Text(date)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                if active {
                    ProgressView(value: recorder.playbackProgress)
                        .controlSize(.mini)
                        .accessibilityLabel("Ход воспроизведения")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(note.duration < 1 ? "< 1 с" : clockText(note.duration))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([note.url])
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 13))
            }
            .buttonStyle(.borderless)
            .help("Показать в Finder")
            .accessibilityLabel("Показать запись от \(date) в Finder")
        }
        .padding(.horizontal, 8)
        .frame(height: 49)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }
}
