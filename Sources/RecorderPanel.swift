import SwiftUI

struct RecorderPanelView: View {
    @ObservedObject var recorder: Recorder
    @ObservedObject var presentation: LiquidPresentation
    @ObservedObject var appearance: WaveAppearance

    let onStart: () -> Void
    let onStop: () -> Void
    let onDismiss: () -> Void
    let openSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @State private var pointer = PointerMotion()
    @State private var response = WaveResponse()
    @State private var savedAt: Date?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { _ in
            let now = Date.now
            let shape = presentation.frame(at: now, reduced: reduceMotion)
            let look = appearance.look(at: now, reduced: reduceMotion)
            let cursor = reduceMotion ? (point: nil, strength: 0.0) : pointer.sample(now)
            let time = appearance.motionTime(at: now, reduced: reduceMotion)
            let energy = response.energy(at: now, reduced: reduceMotion)
            let voiceStrength = response.strength(at: now, reduced: reduceMotion)
            let contour = LiquidContour(
                frame: shape, pointer: cursor.point, attraction: cursor.strength,
                voice: reduceMotion ? 0 : energy.level * voiceStrength * shape.content, time: time
            )
            ZStack(alignment: .topLeading) {
                if shape.neck > 0.001 {
                    LiquidFilament(frame: shape, anchorX: presentation.anchorX)
                }

                LiquidSurface(
                    frame: shape, contour: contour, cursor: cursor.point,
                    cursorStrength: cursor.strength, time: time, energy: energy,
                    look: look,
                    solid: reduceTransparency,
                    glowIntensity: lerp(look.idleGlow, 1, voiceStrength)
                )

                if recorder.phase == .saved, let savedAt, !reduceMotion {
                    let wave = max(0, now.timeIntervalSince(savedAt))
                    if wave < 0.58 { confirmationWave(contour, age: wave) }
                }

                readyButton(frame: shape, look: look)
                controls(frame: shape, look: look, voiceStrength: voiceStrength, energy: energy)

                if recorder.phase == .failure, let message = recorder.errorText {
                    errorMessage(message, frame: shape)
                        .opacity(shape.content * interval(shape.expansion, from: 0.45, to: 0.88))
                }
            }
            .opacity(shape.alpha)
        }
        .frame(width: LiquidPresentation.size.width, height: LiquidPresentation.size.height)
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let point): pointer.move(to: point)
            case .ended: pointer.move(to: nil)
            }
        }
        .onReceive(recorder.$meter) { meter in
            if recorder.phase == .recording {
                response.receive(WaveEnergy(level: meter.level, peak: meter.peak), at: .now)
            }
        }
        .onChange(of: recorder.phase, initial: true) { _, phase in
            response.setRecording(phase == .recording, at: .now)
            if phase == .saved { savedAt = .now }
        }
        .scaleEffect(LiquidPresentation.scale, anchor: .topLeading)
        .frame(width: LiquidPresentation.panelSize.width, height: LiquidPresentation.panelSize.height, alignment: .topLeading)
        .preferredColorScheme(.dark)
    }

    private func confirmationWave(_ contour: LiquidContour, age: Double) -> some View {
        let t = age / 0.58
        let center = contour.frame.center
        let anchor = UnitPoint(x: center.x / LiquidPresentation.size.width, y: center.y / LiquidPresentation.size.height)
        return contour.stroke(Color(red: 0.46, green: 0.99, blue: 0.86).opacity(0.26 * (1 - t)), lineWidth: 1.5)
            .scaleEffect(x: 1 + t * 0.08, y: 1 + t * 0.18, anchor: anchor)
            .blur(radius: 0.6 + 2 * t)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func readyButton(frame: LiquidFrame, look: WaveLook) -> some View {
        let opacity = frame.content * (1 - interval(frame.expansion, from: 0, to: 0.44))
        let enabled = recorder.phase == .idle && opacity > 0.62 && presentation.returnAt == nil
        return Group {
            if recorder.phase == .idle {
                Button(action: onStart) { ReadyMicFace(look: look) }
                    .buttonStyle(BubblePress())
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Начать запись")
                    .help("Начать запись")
            } else {
                ReadyMicFace(look: look)
                    .accessibilityHidden(true)
            }
        }
        .position(frame.center)
        .opacity(opacity)
        .allowsHitTesting(enabled)
        .accessibilityHidden(!enabled)
    }

    private func controls(frame: LiquidFrame, look: WaveLook, voiceStrength: Double, energy: WaveEnergy) -> some View {
        let reveal = frame.content * interval(frame.expansion, from: 0.28, to: 0.87)
        let buttonReveal = interval(frame.expansion, from: 0.48, to: 0.98)
        let enabled = reveal > 0.68 && recorder.phase != .idle && presentation.returnAt == nil
        let dissolve: AnyTransition = reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.90))
        let animation = Animation.easeInOut(duration: 0.18)
        return ZStack(alignment: .topLeading) {
            mic(look: look, strength: voiceStrength, energy: energy)
                .position(x: frame.rect.minX + 37, y: frame.center.y)
                .accessibilityHidden(true)

            readout
                .animation(animation, value: recorder.phase)
                .position(x: frame.center.x - 10, y: frame.center.y + (1 - reveal) * 6)

            ZStack {
                action.id(recorder.phase).transition(dissolve)
            }
                .frame(width: 45, height: 45)
                .animation(animation, value: recorder.phase)
                .saturation(look.saturation)
                .scaleEffect(reduceMotion ? 1 : lerp(0.55, 1, buttonReveal))
                .opacity(buttonReveal)
                .position(x: frame.rect.maxX - 39, y: frame.center.y)
        }
        .opacity(reveal)
        .allowsHitTesting(enabled)
        .accessibilityHidden(!enabled)
    }

    private func mic(look: WaveLook, strength: Double, energy: WaveEnergy) -> some View {
        let signal = look.signal.color
        let flare = lerp(0.15 + 0.23 * energy.peak, 0.26 + 0.41 * energy.peak, look.saturation)
        return ZStack {
            Circle()
                .fill(.radialGradient(colors: [signal.opacity(flare * strength), .clear],
                                      center: .center, startRadius: 2, endRadius: 21))
                .frame(width: 43, height: 43)
            Image(systemName: recorder.phase == .failure ? "mic.slash" : "mic")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.62), radius: 3, y: 1)
            Capsule()
                .fill(signal)
                .frame(width: 3.2, height: 3.5 + 6 * energy.level)
                .offset(y: -5.2 + 3 * (1 - energy.level))
                .opacity(strength)
        }
    }

    @ViewBuilder private var readout: some View {
        switch recorder.phase {
        case .recording, .saving, .saved:
            VStack(spacing: 2) {
                Text(clockText(recorder.meter.elapsed))
                    .font(.system(size: 32, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .tracking(-0.9)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: false))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.20), value: Int(recorder.meter.elapsed))
                    .accessibilityLabel("Длительность \(clockText(recorder.meter.elapsed))")
                if recorder.phase == .saved {
                    Text("Сохранено")
                        .font(.system(size: 13, weight: .semibold))
                        .transition(.opacity)
                } else if recorder.phase == .saving {
                    Text("Сохраняю…")
                        .font(.system(size: 13, weight: .semibold))
                } else if differentiateWithoutColor {
                    Text("Запись")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.74), radius: 4, y: 1)

        case .preparing:
            Text("Доступ к микрофону")
                .font(.system(size: 15, weight: .semibold))
                .shadow(color: .black.opacity(0.75), radius: 4, y: 1)
        case .failure:
            Text(recorder.needsMicSettings ? "Микрофон недоступен" : "Запись не сохранена")
                .font(.system(size: 15, weight: .semibold))
                .shadow(color: .black.opacity(0.75), radius: 4, y: 1)
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder private var action: some View {
        switch recorder.phase {
        case .recording:
            bubbleButton("Остановить и сохранить", symbol: "stop.fill", run: onStop)
                .keyboardShortcut(.defaultAction)
        case .preparing:
            bubbleButton("Отменить", symbol: "xmark", run: onDismiss)
        case .failure:
            if recorder.needsMicSettings {
                bubbleButton("Открыть настройки микрофона", symbol: "gearshape", run: openSettings)
            } else {
                bubbleButton("Закрыть", symbol: "xmark", run: onDismiss)
            }
        case .saved:
            BubbleFace(symbol: "checkmark", saved: true)
                .accessibilityHidden(true)
        case .saving:
            ProgressView().controlSize(.small)
                .frame(width: 45, height: 45)
                .accessibilityLabel("Сохранение")
        case .idle:
            EmptyView()
        }
    }

    private func bubbleButton(_ label: String, symbol: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { BubbleFace(symbol: symbol) }
            .buttonStyle(BubblePress())
            .accessibilityLabel(label)
            .help(label)
    }

    private func errorMessage(_ message: String, frame: LiquidFrame) -> some View {
        Text(message)
            .font(.system(size: 11 / LiquidPresentation.scale, weight: .medium))
            .foregroundStyle(.white)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .background(.black.opacity(0.82), in: Capsule())
            .frame(width: 340)
            .position(x: frame.center.x, y: frame.rect.maxY + 22)
    }
}

struct ReadyMicFace: View {
    let look: WaveLook

    var body: some View {
        BubbleFace(symbol: "mic", glyphSize: 21, tints: look.bands, tintStrength: look.idleGlow)
            .saturation(look.saturation)
            .frame(width: 62, height: 62)
            .contentShape(Circle())
    }
}

private struct BubbleFace: View {
    let symbol: String
    var saved = false
    var glyphSize: CGFloat?
    var tints: [WaveColor] = []
    var tintStrength: Double = 1

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    .linearGradient(colors: [Color(red: 0.22, green: 0.29, blue: 0.38).opacity(0.72),
                                             Color(red: 0.06, green: 0.10, blue: 0.20).opacity(0.76),
                                             Color(red: 0.45, green: 0.62, blue: 0.80).opacity(0.56)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            if !tints.isEmpty {
                Circle()
                    .fill(.linearGradient(colors: tints.map { $0.color.opacity(0.57) },
                                          startPoint: .bottomLeading, endPoint: .bottomTrailing))
                    .mask {
                        Rectangle()
                            .fill(.linearGradient(colors: [.clear, .white],
                                                  startPoint: .top, endPoint: .bottom))
                    }
                    .opacity(tintStrength)
            }
            Circle()
                .strokeBorder(.linearGradient(colors: [.white.opacity(0.76), .white.opacity(0.10), .cyan.opacity(0.45), .white.opacity(0.55)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.95)
            Circle()
                .inset(by: 2)
                .strokeBorder(.linearGradient(colors: [.white.opacity(0.22), .clear, .white.opacity(0.15)],
                                               startPoint: .bottomLeading, endPoint: .topTrailing), lineWidth: 0.75)
            Circle()
                .fill(.radialGradient(colors: [Color.white.opacity(0.35), .clear],
                                      center: UnitPoint(x: 0.73, y: 0.25), startRadius: 0, endRadius: 9))
            Image(systemName: symbol)
                .font(.system(size: glyphSize ?? (symbol == "stop.fill" ? 17 : 15), weight: .semibold))
                .foregroundStyle(saved ? Color(red: 0.70, green: 1, blue: 0.89) : .white)
                .shadow(color: .black.opacity(0.37), radius: 3, y: 1)
        }
        .frame(width: 45, height: 45)
        .contentShape(Circle())
    }
}

private struct BubblePress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.88 : 1)
            .brightness(configuration.isPressed ? 0.15 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.52),
                       value: configuration.isPressed)
    }
}
