import SwiftUI

struct WaveSettings: View {
    private static let cardWidth: CGFloat = 334
    static let panelWidth = cardWidth + 38
    private static let top = LiquidPresentation.capsuleRect.minY * LiquidPresentation.scale
    static let resizeDuration = 0.32

    private struct Resize {
        let from: CGFloat
        let to: CGFloat
        let startedAt: Date

        func height(at date: Date) -> CGFloat {
            lerp(from, to, interval(date.timeIntervalSince(startedAt), from: 0, to: WaveSettings.resizeDuration))
        }
    }

    private let colorLabels = ["Левый край", "Слева от центра", "Справа от центра", "Правый край"]

    @ObservedObject var appearance: WaveAppearance
    @ObservedObject var presentation: LiquidPresentation
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Namespace private var paletteSelection
    @State private var selected = 0
    @State private var settled = false
    @State private var resize: Resize?

    private var interfaceAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.14) : .spring(response: 0.33, dampingFraction: 0.80)
    }

    private var revealTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6))
    }

    static func panelSize(for palette: WavePalette) -> CGSize {
        CGSize(width: panelWidth, height: top + cardHeight(for: palette) + 16)
    }

    private static func cardHeight(for palette: WavePalette) -> CGFloat {
        palette == .custom ? 301 : 198
    }

    static func destination(cardHeight: CGFloat) -> CGRect {
        let scale = LiquidPresentation.scale
        return CGRect(x: (panelWidth - cardWidth) / 2 / scale, y: top / scale,
                      width: cardWidth / scale, height: cardHeight / scale)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: settled && resize == nil)) { _ in
            let now = Date.now
            let scale = LiquidPresentation.scale
            let targetHeight = Self.cardHeight(for: appearance.palette)
            let activeHeight = resize?.height(at: now) ?? targetHeight
            let destination = Self.destination(cardHeight: activeHeight)
            let date = settled && presentation.returnAt == nil
                ? presentation.presentedAt.addingTimeInterval(2)
                : now
            let frame = presentation.frame(at: date, reduced: reduceMotion, destination: destination).scaled(by: scale)
            let reveal = interval(frame.expansion, from: 0.43, to: 0.97)
            let radius = lerp(min(frame.width, frame.height) / 2, 24, reveal)
            let shell = LiquidContour(frame: frame, cornerRadius: radius)
            let interactive = reveal > 0.85 && frame.alpha > 0.8 && presentation.returnAt == nil

            ZStack(alignment: .topLeading) {
                if frame.neck > 0.001 {
                    LiquidFilament(frame: frame, anchorX: presentation.anchorX * scale, scale: scale)
                }
                shell.fill(.black.opacity(0.35)).blur(radius: 9).offset(y: 5)
                if !reduceTransparency {
                    Color.clear.glassEffect(.clear, in: shell)
                }
                shell
                    .fill(.linearGradient(colors: [
                        Color(red: 0.15, green: 0.20, blue: 0.29),
                        Color(red: 0.075, green: 0.10, blue: 0.16),
                        Color(red: 0.11, green: 0.14, blue: 0.22)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .opacity(reduceTransparency ? 1 : 0.93)
                shell.stroke(.linearGradient(colors: [.white.opacity(0.52), .white.opacity(0.10), .white.opacity(0.24)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85)

                content
                    .frame(width: Self.cardWidth, height: targetHeight, alignment: .top)
                    .position(x: frame.center.x, y: frame.rect.minY + targetHeight / 2 + (1 - reveal) * 6)
                    .clipShape(shell)
                    .opacity(reveal)
                    .allowsHitTesting(interactive)
                    .accessibilityHidden(!interactive)
            }
            .opacity(frame.alpha)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
        .task(id: presentation.presentedAt) {
            settled = false
            let duration = reduceMotion ? 0.15 : 0.96
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled, presentation.returnAt == nil { settled = true }
        }
        .task(id: resize?.startedAt) {
            guard let resize else { return }
            try? await Task.sleep(for: .seconds(Self.resizeDuration))
            if !Task.isCancelled, self.resize?.startedAt == resize.startedAt { self.resize = nil }
        }
        .onChange(of: presentation.returnAt) { _, _ in settled = false }
    }

    private var content: some View {
        VStack(spacing: 9) {
            HStack {
                Text("Цвет волны")
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.08), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(WaveControlPress())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Закрыть")
                .help("Закрыть")
            }

            paletteControl

            WavePreview(appearance: appearance)
            swatches

            if appearance.palette == .custom {
                let index = selected
                WaveColorEditor(title: colorLabels[index], color: appearance.customColors[index]) { color in
                    appearance.setColor(color, at: index)
                }
                .id(index)
                .transition(revealTransition)
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 12)
    }

    private var paletteControl: some View {
        HStack(spacing: 2) {
            ForEach(WavePalette.allCases) { palette in
                let active = palette == appearance.palette
                Button {
                    selectPalette(palette)
                } label: {
                    Text(palette.title)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(active ? .primary : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 25)
                        .contentShape(Capsule())
                        .background {
                            if active {
                                let fill = Capsule().fill(.white.opacity(0.17))
                                if reduceMotion {
                                    fill.transition(.opacity)
                                } else {
                                    fill.matchedGeometryEffect(id: "palette", in: paletteSelection)
                                }
                            }
                        }
                }
                .buttonStyle(WaveControlPress())
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.white.opacity(0.075), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Палитра")
    }

    private func selectPalette(_ palette: WavePalette) {
        guard palette != appearance.palette else { return }
        let now = Date.now
        let height = resize?.height(at: now) ?? Self.cardHeight(for: appearance.palette)
        let target = Self.cardHeight(for: palette)
        if !reduceMotion && abs(height - target) > 0.1 {
            resize = Resize(from: height, to: target, startedAt: now)
        }
        withAnimation(interfaceAnimation) { appearance.palette = palette }
    }

    private var swatches: some View {
        HStack(spacing: 12) {
            if appearance.palette == .custom {
                ForEach(colorLabels.indices, id: \.self) { index in
                    let color = appearance.customColors[index]
                    Button {
                        withAnimation(interfaceAnimation) { selected = index }
                    } label: {
                        Capsule()
                            .fill(color.color.gradient)
                            .overlay { Capsule().strokeBorder(.white.opacity(0.38), lineWidth: 0.8) }
                            .frame(width: 40, height: 19)
                            .padding(3)
                            .background(.white.opacity(selected == index ? 0.26 : 0.08), in: Capsule())
                            .contentShape(Capsule())
                            .animation(interfaceAnimation, value: color)
                    }
                    .buttonStyle(WaveControlPress())
                    .accessibilityLabel(colorLabels[index])
                    .accessibilityValue(color.hex)
                    .accessibilityAddTraits(selected == index ? .isSelected : [])
                    .help(colorLabels[index])
                    .frame(maxWidth: .infinity)
                    .transition(revealTransition)
                }
            } else {
                ForEach(appearance.bandColors.indices, id: \.self) { index in
                    Circle()
                        .fill(appearance.bandColors[index].gradient)
                        .overlay { Circle().strokeBorder(.white.opacity(0.30), lineWidth: 0.75) }
                        .frame(width: 19, height: 19)
                        .frame(maxWidth: .infinity)
                        .transition(revealTransition)
                }
                .accessibilityHidden(true)
            }
        }
        .frame(height: 27)
    }
}

private struct WaveControlPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .brightness(configuration.isPressed ? 0.12 : hovering ? 0.055 : 0)
            .onHover { active in
                withAnimation(.easeOut(duration: 0.16)) { hovering = active }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.68),
                       value: configuration.isPressed)
    }
}

private struct WaveColorEditor: View {
    private struct Mix {
        var hue: Double
        var saturation: Double
        var brightness: Double

        init(_ color: WaveColor) {
            (hue, saturation, brightness) = color.hueComponents()
        }

        var color: WaveColor {
            WaveColor.mixed(hue: hue, saturation: saturation, brightness: brightness)
        }
    }

    let title: String
    let update: (WaveColor) -> Void
    @State private var mix: Mix
    @State private var selectedColor: WaveColor
    @State private var hex: String
    @State private var invalidHex = false
    @FocusState private var editingHex: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String, color: WaveColor, update: @escaping (WaveColor) -> Void) {
        self.title = title
        self.update = update
        _mix = State(initialValue: Mix(color))
        _selectedColor = State(initialValue: color)
        _hex = State(initialValue: color.hex)
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("HEX")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                TextField("#RRGGBB", text: Binding(get: { hex }, set: editHex))
                    .font(.system(size: 11, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 78)
                    .focused($editingHex)
                    .onSubmit { acceptHex() }
                    .onChange(of: editingHex) { _, focused in
                        if !focused {
                            hex = selectedColor.hex
                            setInvalidHex(false)
                        }
                    }
                    .accessibilityLabel("Код цвета HEX")
            }

            slider("Тон", keyPath: \.hue, tint: Color(hue: mix.hue, saturation: 0.88, brightness: 1))
            slider("Насыщенность", keyPath: \.saturation, tint: Color(hue: mix.hue, saturation: mix.saturation, brightness: 1))
            slider("Яркость", keyPath: \.brightness, tint: .white)

            if invalidHex {
                Text("Введите шесть шестнадцатеричных цифр.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 3)))
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.black.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
    }

    private func slider(_ label: String, keyPath: WritableKeyPath<Mix, Double>, tint: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
                .accessibilityHidden(true)
            WaveAdjustment(label: label, value: mix[keyPath: keyPath], tint: tint, showsSpectrum: keyPath == \.hue) { value in
                if keyPath == \.hue, value != mix.hue {
                    if mix.saturation < 0.04 { mix.saturation = 0.70 }
                    if mix.brightness < 0.05 { mix.brightness = 0.62 }
                }
                mix[keyPath: keyPath] = value
                let color = mix.color
                commit(color)
                hex = color.hex
            }
        }
    }

    private func editHex(_ value: String) {
        hex = value
        setInvalidHex(false)
        if let color = WaveColor(hex: value) { applyHex(color) }
    }

    private func acceptHex() {
        guard let color = WaveColor(hex: hex) else {
            setInvalidHex(true)
            return
        }
        applyHex(color)
        hex = color.hex
        editingHex = false
    }

    private func applyHex(_ color: WaveColor) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.20)) { mix = Mix(color) }
        commit(color)
    }

    private func commit(_ color: WaveColor) {
        guard color != selectedColor else { return }
        selectedColor = color
        update(color)
    }

    private func setInvalidHex(_ invalid: Bool) {
        guard invalidHex != invalid else { return }
        withAnimation(.easeInOut(duration: 0.17)) { invalidHex = invalid }
    }
}

private struct WaveAdjustment: View {
    let label: String
    let value: Double
    let tint: Color
    let showsSpectrum: Bool
    let update: (Double) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @GestureState private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            let inset: CGFloat = 7
            let travel = max(1, geometry.size.width - 2 * inset)
            let position = inset + travel * value
            ZStack(alignment: .leading) {
                if showsSpectrum {
                    Capsule()
                        .fill(.linearGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                              startPoint: .leading, endPoint: .trailing))
                        .frame(height: 4)
                } else {
                    Capsule().fill(.white.opacity(0.13)).frame(height: 4)
                    Capsule().fill(tint).frame(width: position, height: 4)
                }
                Circle()
                    .fill(.white)
                    .frame(width: 11, height: 11)
                    .overlay { Circle().strokeBorder(.black.opacity(0.24), lineWidth: 0.6) }
                    .scaleEffect(dragging && !reduceMotion ? 1.18 : 1)
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .position(x: position, y: geometry.size.height / 2)
                    .animation(.easeOut(duration: 0.15), value: dragging)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, active, _ in active = true }
                    .onChanged { gesture in
                        change(to: (gesture.location.x - inset) / travel)
                    }
            )
        }
        .frame(height: 17)
        .focusable()
        .focused($focused)
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(.white.opacity(focused ? 0.58 : 0), lineWidth: 1.1)
                .allowsHitTesting(false)
        }
        .onKeyPress(.leftArrow) { change(to: value - 0.02); return .handled }
        .onKeyPress(.rightArrow) { change(to: value + 0.02); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((value * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(to: value + 0.05)
            case .decrement: change(to: value - 0.05)
            @unknown default: break
            }
        }
    }

    private func change(to position: Double) {
        let next = min(1, max(0, position))
        if abs(next - value) > 0.0001 { update(next) }
    }
}

private struct WavePreview: View {
    @ObservedObject var appearance: WaveAppearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { _ in
            let now = Date.now
            let time = appearance.motionTime(at: now, reduced: reduceMotion)
            let look = appearance.look(at: now, reduced: reduceMotion)
            let level = reduceMotion ? 0.55 : 0.46 + 0.18 * sin(time * 2.4) + 0.08 * sin(time * 4.1)
            HStack(spacing: 10) {
                ReadyMicFace(look: look)
                    .scaleEffect(LiquidPresentation.scale)
                    .background {
                        Circle()
                            .fill(Color(red: 0.21, green: 0.27, blue: 0.38))
                            .overlay {
                                Circle()
                                    .fill(.linearGradient(colors: look.bands.map { $0.color.opacity(0.52) },
                                                          startPoint: .bottomLeading, endPoint: .bottomTrailing))
                                    .opacity(look.idleGlow)
                            }
                            .saturation(look.saturation)
                            .overlay { Circle().strokeBorder(.white.opacity(0.44), lineWidth: 0.65) }
                            .frame(width: 46.5, height: 46.5)
                    }
                    .frame(width: 54, height: 53)

                surface(look: look, time: time, energy: WaveEnergy(level: level, peak: level + 0.14))
                    .frame(width: 236, height: 53)
            }
        }
        .frame(width: 300, height: 53)
        .accessibilityHidden(true)
    }

    private func surface(look: WaveLook, time: Double, energy: WaveEnergy) -> some View {
        let frame = LiquidFrame(center: CGPoint(x: 118, y: 25), width: 226, height: 40,
                                alpha: 1, neck: 0, content: 1, angle: 0, expansion: 1)
        return LiquidSurface(frame: frame, contour: LiquidContour(frame: frame),
                             cursor: nil, cursorStrength: 0, time: time, energy: energy,
                             look: look, solid: reduceTransparency)
    }
}
