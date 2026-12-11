import SwiftUI
import SceneKit

struct ContentView: View {
    @State private var scene = GameScene()
    @State private var throttle: Float = 0
    @State private var steering: Float = 0
    @State private var brake: Float = 0
    @State private var nodesVisible = false
    @State private var highGraphics = true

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
                                Text("BENT \(Int(scene.solver.telemetry.maxBentCm)) cm   BROKEN \(scene.solver.telemetry.brokenCount)   PEAK \(scene.solver.telemetry.peakImpactSpeed, specifier: "%.1f") m/s")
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
                        Button("RESET") {
                            scene.resetVehicle()
                            throttle = 0
                            steering = 0
                            brake = 0
                        }.buttonStyle(.borderedProminent)
                    }

                    Spacer()

                    HStack(alignment: .bottom, spacing: 24) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("STEERING").font(.system(size: 10, weight: .bold, design: .monospaced))
                            Slider(value: Binding(
                                get: { Double(steering) },
                                set: { steering = Float($0); scene.steering = steering }
                            ), in: -1...1)
                            .frame(width: min(geometry.size.width * 0.28, 230))

                            Text("BRAKE").font(.system(size: 10, weight: .bold, design: .monospaced))
                            Slider(value: Binding(
                                get: { Double(brake) },
                                set: { brake = Float($0); scene.brake = brake }
                            ), in: 0...1)
                            .frame(width: min(geometry.size.width * 0.28, 230))
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 8) {
                            Text(throttle < -0.02 ? "REVERSE" : "THROTTLE")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                            Slider(value: Binding(
                                get: { Double(throttle) },
                                set: { throttle = Float($0); scene.throttle = throttle }
                            ), in: -1...1)
                            .frame(width: min(geometry.size.width * 0.30, 250))
                            Text("−1 REVERSE     0 COAST     +1 DRIVE")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.8))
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
