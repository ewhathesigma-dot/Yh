import SwiftUI
import SceneKit

struct ContentView: View {
    @State private var scene = GameScene()
    @State private var showNodes = false
    @State private var throttle: Float = 0
    @State private var steering: Float = 0
    @State private var brake: Float = 0
    @State private var graphicsHigh = true
    @State private var vehicleTitle = "BMW M3-INSPIRED"

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                SceneView(scene: scene, options: [.rendersContinuously, .autoenablesDefaultLighting], delegate: scene.ticker)
                    .ignoresSafeArea()
                    .onAppear { scene.isPaused = false }
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("YH CRASH LAB").font(.system(size: 18, weight: .black, design: .rounded))
                            Text("\(vehicleTitle) • SIMD SOFT-BODY").font(.system(size: 10, weight: .bold, design: .monospaced))
                            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                                Text("BENT \(Int(scene.physics.bentCentimeters)) cm   BROKEN \(scene.physics.brokenCount)   IMPACT \(Int(scene.physics.impactEnergy))")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                            }
                        }
                        Spacer(minLength: 8)
                        Button("CAR") {
                            scene.cycleVehicle()
                            vehicleTitle = scene.model.title
                        }.buttonStyle(.borderedProminent)
                        Button(showNodes ? "NODES ON" : "NODES") {
                            showNodes.toggle()
                            scene.showNodes = showNodes
                        }.buttonStyle(.bordered)
                        Button("CAM") { scene.cycleCamera() }.buttonStyle(.bordered)
                        Button(graphicsHigh ? "GFX HIGH" : "GFX LOW") {
                            graphicsHigh.toggle()
                            scene.configureGraphics(graphicsHigh ? .high : .low)
                        }.buttonStyle(.bordered)
                        Button("RESET") {
                            scene.reset()
                            throttle = 0
                            steering = 0
                            brake = 0
                        }.buttonStyle(.bordered)
                    }
                    Spacer()
                    HStack(alignment: .bottom, spacing: 18) {
                        VStack(spacing: 5) {
                            Text("STEERING").font(.caption2.bold())
                            Slider(value: Binding(get: { Double(steering) }, set: { steering = Float($0); scene.steering = steering }), in: -1...1)
                                .frame(width: min(geometry.size.width * 0.24, 190))
                            Text("BRAKE").font(.caption2.bold())
                            Slider(value: Binding(get: { Double(brake) }, set: { brake = Float($0); scene.brake = brake }), in: 0...1)
                                .frame(width: min(geometry.size.width * 0.24, 190))
                        }
                        Spacer()
                        VStack(spacing: 5) {
                            Text("THROTTLE / REVERSE").font(.caption2.bold())
                            Slider(value: Binding(get: { Double(throttle) }, set: { throttle = Float($0); scene.throttle = throttle }), in: -1...1)
                                .frame(width: min(geometry.size.width * 0.24, 190))
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .foregroundStyle(.white)
                .background {
                    LinearGradient(colors: [.black.opacity(0.58), .clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
        }
    }
}
