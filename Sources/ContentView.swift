import SwiftUI
import SceneKit

struct ContentView: View {
    @State private var scene = GameScene()
    @State private var nodesVisible = false
    @State private var highGraphics = true
    @State private var leftHeld = false
    @State private var rightHeld = false
    @State private var gasHeld = false
    @State private var brakeHeld = false
    @State private var reverseMode = false
    @State private var parked = false

    private func updateDrivingControls() {
        let steering = (rightHeld ? 1.0 : 0.0) - (leftHeld ? 1.0 : 0.0)
        let throttle: Float = parked || !gasHeld ? 0 : (reverseMode ? -1 : 1)
        scene.setDrivingTargets(
            steering: Float(steering),
            throttle: throttle,
            brake: (parked || brakeHeld) ? 1 : 0
        )
    }

    private func resetControls() {
        leftHeld = false
        rightHeld = false
        gasHeld = false
        brakeHeld = false
        parked = false
        reverseMode = false
        updateDrivingControls()
        scene.resetVehicle()
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                SceneView(scene: scene, options: [.rendersContinuously], delegate: scene.ticker)
                    .ignoresSafeArea()
                    .onAppear { scene.isPaused = false }

                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("HELLCAT CRASH LAB")
                                .font(.system(size: 17, weight: .black, design: .rounded))
                            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                                Text("BENT \\(Int(scene.solver.telemetry.maxBentCm)) cm   BROKEN \\(scene.solver.telemetry.brokenCount)   PEAK \\(scene.solver.telemetry.peakImpactSpeed, specifier: "%.1f") m/s")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                            }
                        }
                        Spacer(minLength: 4)
                        Button(nodesVisible ? "NODES ON" : "NODES") {
                            nodesVisible.toggle()
                            scene.showNodes = nodesVisible
                        }.buttonStyle(.bordered)
                        Button("CAM") { scene.cycleCamera() }.buttonStyle(.bordered)
                        Button(highGraphics ? "GFX HIGH" : "GFX LOW") {
                            highGraphics.toggle()
                            scene.configureGraphics(highGraphics ? .high : .low)
                        }.buttonStyle(.bordered)
                        Button("RESET", action: resetControls)
                            .buttonStyle(.borderedProminent)
                    }

                    Spacer(minLength: 8)

                    HStack(alignment: .bottom) {
                        HStack(spacing: 12) {
                            HoldControl(title: "LEFT", symbol: "arrow.left",
                                        size: min(geometry.size.height * 0.16, 76)) { held in
                                leftHeld = held
                                updateDrivingControls()
                            }
                            HoldControl(title: "RIGHT", symbol: "arrow.right",
                                        size: min(geometry.size.height * 0.16, 76)) { held in
                                rightHeld = held
                                updateDrivingControls()
                            }
                        }

                        Spacer(minLength: 12)

                        HStack(alignment: .bottom, spacing: 12) {
                            HoldControl(title: "BRAKE", symbol: "pause.fill",
                                        size: min(geometry.size.height * 0.18, 84)) { held in
                                brakeHeld = held
                                updateDrivingControls()
                            }

                            HoldControl(title: reverseMode ? "REVERSE" : "GAS",
                                        symbol: "arrow.up", size: min(geometry.size.height * 0.21, 98)) { held in
                                gasHeld = held
                                updateDrivingControls()
                            }

                            VStack(spacing: 12) {
                                Button {
                                    parked.toggle()
                                    updateDrivingControls()
                                } label: {
                                    Image(systemName: "parkingsign.circle.fill")
                                        .font(.system(size: 29, weight: .semibold))
                                        .frame(width: 42, height: 42)
                                }
                                .accessibilityLabel(parked ? "Release parking brake" : "Parking brake")

                                Button {
                                    reverseMode.toggle()
                                    updateDrivingControls()
                                } label: {
                                    Image(systemName: "arrow.uturn.backward.circle.fill")
                                        .font(.system(size: 27, weight: .semibold))
                                        .frame(width: 42, height: 42)
                                }
                                .accessibilityLabel("Toggle reverse")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .foregroundStyle(.white)
                .background {
                    LinearGradient(
                        colors: [.black.opacity(0.62), .clear, .black.opacity(0.55)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
            }
            .background(.black)
        }
    }
}

private struct HoldControl: View {
    let title: String
    let symbol: String
    let size: CGFloat
    let pressed: (Bool) -> Void

    @State private var isPressed = false

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.34, weight: .bold))
            Text(title)
                .font(.system(size: max(9, size * 0.12), weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(
            Circle().fill(isPressed ? Color.blue.opacity(0.9) : Color.black.opacity(0.48))
        )
        .overlay {
            Circle().stroke(.white.opacity(0.38), lineWidth: 1)
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressed else { return }
                    isPressed = true
                    pressed(true)
                }
                .onEnded { _ in
                    isPressed = false
                    pressed(false)
                }
        )
        .accessibilityElement()
        .accessibilityLabel(title)
    }
}
