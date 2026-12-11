import SwiftUI
import SceneKit

struct ContentView: View {
    @State private var scene = GameScene()
    @State private var showNodes = false
    @State private var throttle: Float = 0
    @State private var steering: Float = 0

    var body: some View {
        ZStack {
            SceneView(scene: scene, options: [.rendersContinuously, .autoenablesDefaultLighting], delegate: scene.ticker)
                .ignoresSafeArea()
                .onAppear { scene.isPaused = false }
            VStack {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("YH CRASH LAB").font(.system(size: 18, weight: .black, design: .rounded))
                        Text("\(scene.model.title) • SIMD SOFT-BODY").font(.system(size: 10, weight: .bold, design: .monospaced))
                        Text("BENT \(Int(scene.physics.bentCentimeters)) cm   BROKEN \(scene.physics.brokenCount)   IMPACT \(Int(scene.physics.impactEnergy))")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                    }
                    Spacer()
                    Button("CAR") { scene.cycleVehicle() }.buttonStyle(.borderedProminent)
                    Button(showNodes ? "NODES ON" : "NODES") {
                        showNodes.toggle()
                        scene.showNodes = showNodes
                    }.buttonStyle(.bordered)
                    Button("CAM") { scene.cycleCamera() }.buttonStyle(.bordered)
                    Button("RESET") {
                        scene.reset()
                        throttle = 0
                        steering = 0
                    }.buttonStyle(.bordered)
                }
                Spacer()
                HStack(alignment: .bottom) {
                    VStack(spacing: 12) {
                        Text("STEER").font(.caption2.bold())
                        Slider(value: Binding(get: { Double(steering) }, set: { steering = Float($0); scene.steering = steering }), in: -1...1)
                            .frame(width: 180)
                    }
                    Spacer()
                    VStack(spacing: 12) {
                        Text("THROTTLE / REVERSE").font(.caption2.bold())
                        Slider(value: Binding(get: { Double(throttle) }, set: { throttle = Float($0); scene.throttle = throttle }), in: -1...1)
                            .frame(width: 180)
                    }
                }
            }
            .padding(18)
            .foregroundStyle(.white)
            .background {
                LinearGradient(colors: [.black.opacity(0.55), .clear, .black.opacity(0.48)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }
}
