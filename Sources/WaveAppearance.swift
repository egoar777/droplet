import AppKit
import SwiftUI

enum WavePalette: String, CaseIterable, Identifiable {
    case original, rainbow, monochrome, custom

    var id: Self { self }

    var title: String {
        switch self {
        case .original: "По умолчанию"
        case .rainbow: "Радуга"
        case .monochrome: "Чёрно-белая"
        case .custom: "Свои цвета"
        }
    }
}

struct WaveColor: Codable, Equatable {
    let red: Double
    let green: Double
    let blue: Double

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    func mixed(with next: WaveColor, progress: Double) -> WaveColor {
        WaveColor(red: lerp(red, next.red, progress),
                  green: lerp(green, next.green, progress),
                  blue: lerp(blue, next.blue, progress))
    }

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.utf8.count == 6, digits.allSatisfy(\.isHexDigit),
              let value = UInt32(digits, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 255) / 255,
                  green: Double((value >> 8) & 255) / 255,
                  blue: Double(value & 255) / 255)
    }

    var hex: String {
        func channel(_ value: Double) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channel(red), channel(green), channel(blue))
    }

    func hueComponents() -> (hue: Double, saturation: Double, brightness: Double) {
        let rgb = NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        return (rgb.hueComponent, rgb.saturationComponent, rgb.brightnessComponent)
    }

    static func mixed(hue: Double, saturation: Double, brightness: Double) -> WaveColor {
        func channel(_ offset: Double) -> Double {
            let position = (offset + 6 * hue).truncatingRemainder(dividingBy: 6)
            return brightness * (1 - saturation * max(0, min(position, 4 - position, 1)))
        }
        return WaveColor(red: channel(5), green: channel(3), blue: channel(1))
    }

    static let rainbow = [
        WaveColor(red: 1.00, green: 0.52, blue: 0.22),
        WaveColor(red: 1.00, green: 0.27, blue: 0.57),
        WaveColor(red: 0.63, green: 0.37, blue: 1.00),
        WaveColor(red: 0.25, green: 0.76, blue: 1.00)
    ]

    static let monochrome = [
        WaveColor(red: 0, green: 0, blue: 0),
        WaveColor(red: 1, green: 1, blue: 1),
        WaveColor(red: 0, green: 0, blue: 0),
        WaveColor(red: 1, green: 1, blue: 1)
    ]
}

struct WaveLook {
    let bands: [WaveColor]
    let highlight: WaveColor
    let signal: WaveColor
    let saturation: Double
    let idleGlow: Double
}

struct WaveEnergy {
    let level: Double
    let peak: Double

    static let resting = WaveEnergy(level: 0.27, peak: 0.32)

    func mixed(with next: WaveEnergy, progress: Double) -> WaveEnergy {
        WaveEnergy(level: lerp(level, next.level, progress), peak: lerp(peak, next.peak, progress))
    }
}

struct WaveResponse {
    private var liveFrom = WaveEnergy.resting
    private var liveTo = WaveEnergy.resting
    private var sampledAt = Date.distantPast
    private var from: Double = 0
    private var to: Double = 0
    private var changedAt = Date.distantPast

    mutating func receive(_ energy: WaveEnergy, at date: Date) {
        liveFrom = liveEnergy(at: date)
        liveTo = energy
        sampledAt = date
    }

    mutating func setRecording(_ recording: Bool, at date: Date) {
        let target = recording ? 1.0 : 0.0
        guard target != to else { return }
        from = strength(at: date, reduced: false)
        to = target
        changedAt = date
    }

    func strength(at date: Date, reduced: Bool) -> Double {
        guard !reduced else { return to }
        return lerp(from, to, interval(date.timeIntervalSince(changedAt), from: 0, to: 0.23))
    }

    func energy(at date: Date, reduced: Bool) -> WaveEnergy {
        WaveEnergy.resting.mixed(with: reduced ? liveTo : liveEnergy(at: date),
                                progress: strength(at: date, reduced: reduced))
    }

    private func liveEnergy(at date: Date) -> WaveEnergy {
        let fraction = min(1, max(0, date.timeIntervalSince(sampledAt) / 0.038))
        return liveFrom.mixed(with: liveTo, progress: fraction)
    }
}

@MainActor
final class WaveAppearance: ObservableObject {
    private static let paletteKey = "voiceWavePalette"
    private static let colorsKey = "voiceWaveCustomColors"
    private let preferences: UserDefaults
    private let motionOrigin = Date.now
    private var previousLook: WaveLook?
    private var changedAt = Date.distantPast
    private var transitionDuration: TimeInterval = 0.24

    @Published var palette: WavePalette {
        willSet {
            if newValue != palette { beginColorTransition(duration: 0.24) }
        }
        didSet { preferences.set(palette.rawValue, forKey: Self.paletteKey) }
    }
    @Published private(set) var customColors: [WaveColor]

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        palette = preferences.string(forKey: Self.paletteKey).flatMap(WavePalette.init(rawValue:)) ?? .original
        if let data = preferences.data(forKey: Self.colorsKey),
           let saved = try? JSONDecoder().decode([WaveColor].self, from: data),
           saved.count == WaveColor.rainbow.count {
            customColors = saved
        } else {
            customColors = WaveColor.rainbow
        }
    }

    private var bands: [WaveColor] {
        switch palette {
        case .original, .rainbow: WaveColor.rainbow
        case .monochrome: WaveColor.monochrome
        case .custom: customColors
        }
    }

    var bandColors: [Color] { bands.map(\.color) }

    func motionTime(at date: Date, reduced: Bool) -> Double {
        reduced ? 0 : max(0, date.timeIntervalSince(motionOrigin))
    }

    func look(at date: Date, reduced: Bool) -> WaveLook {
        let monochrome = palette == .monochrome
        let bands = self.bands
        let target = WaveLook(
            bands: bands,
            highlight: palette == .original || palette == .rainbow
                ? WaveColor(red: 1, green: 0.73, blue: 0.93) : bands[1],
            signal: monochrome ? WaveColor(red: 1, green: 1, blue: 1) : WaveColor(red: 1, green: 0.33, blue: 0.36),
            saturation: monochrome ? 0 : 1,
            idleGlow: palette == .original ? 0 : 1
        )
        guard !reduced, let previousLook else { return target }
        let fraction = min(1, max(0, date.timeIntervalSince(changedAt) / transitionDuration))
        guard fraction < 1 else { return target }
        let progress = 1 - (1 - fraction) * (1 - fraction)
        return WaveLook(
            bands: zip(previousLook.bands, target.bands).map { pair in
                pair.0.mixed(with: pair.1, progress: progress)
            },
            highlight: previousLook.highlight.mixed(with: target.highlight, progress: progress),
            signal: previousLook.signal.mixed(with: target.signal, progress: progress),
            saturation: lerp(previousLook.saturation, target.saturation, progress),
            idleGlow: lerp(previousLook.idleGlow, target.idleGlow, progress)
        )
    }

    func setColor(_ value: WaveColor, at index: Int) {
        guard customColors.indices.contains(index) else { return }
        guard customColors[index] != value else { return }
        if palette == .custom { beginColorTransition(duration: 0.10) }
        customColors[index] = value
        if let data = try? JSONEncoder().encode(customColors) {
            preferences.set(data, forKey: Self.colorsKey)
        }
    }

    private func beginColorTransition(duration: TimeInterval) {
        let now = Date.now
        previousLook = look(at: now, reduced: false)
        changedAt = now
        transitionDuration = duration
    }
}
