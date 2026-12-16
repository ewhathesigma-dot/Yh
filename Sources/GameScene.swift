import SceneKit
import UIKit
import simd

enum HellcatGraphicsQuality {
    case high, low
}

/// SceneKit presentation layer for HellcatBeamSolver. The solver remains unchanged:
/// this class only reads its nodes, beams and telemetry and forwards control input.
final class GameScene: SCNScene {
    let solver = HellcatBeamSolver()
    private let vehicleRoot = SCNNode()
    private let bodyNode = SCNNode()
    private let debugRoot = SCNNode()
    private let cameraNode = SCNNode()
    private let sun = SCNLight()
    private let ambient = SCNLight()
    private var bodyMaterial = SCNMaterial()
    private var tireNodes: [SCNNode] = []
    private var wheelHubNodes: [SCNNode] = []
    private var cameraBaseOffset = SIMD3<Float>(5.8, 3.25, -7.2)
    private var wheelNodeIndices = [82, 92, 102, 112]
    private var nodeMarkers: [SCNNode] = []
    private var beamNodes: [SCNNode] = []
    private let dustEmitter = SCNNode()
    private let dust = SCNParticleSystem()
    private let sparksEmitter = SCNNode()
    private let sparks = SCNParticleSystem()
    private let haptics = UIImpactFeedbackGenerator(style: .heavy)
    private var previousTime: TimeInterval = 0
    private var previousPeakImpact: Float = 0
    private var lastFXTime: TimeInterval = 0
    private var shake: Float = 0
    private var shakePhase: Float = 0
    private var cameraMode = 0
    private var quality: HellcatGraphicsQuality = .high
    private var lastSkinUpdate: TimeInterval = 0
    private var interiorHandles = HellcatInteriorHandles()
    private var interiorVisuals: HellcatInteriorVisuals?

    var throttle: Float = 0
    var brake: Float = 0
    var steering: Float = 0
    private var targetThrottle: Float = 0
    private var targetBrake: Float = 0
    private var targetSteering: Float = 0

    func setDrivingTargets(steering: Float, throttle: Float, brake: Float) {
        targetSteering = min(max(steering, -1), 1)
        targetThrottle = min(max(throttle, -1), 1)
        targetBrake = min(max(brake, 0), 1)
    }

    private func smoothControls(_ dt: Float) {
        let blend = 1 - exp(-10 * dt)
        steering += (targetSteering - steering) * blend
        throttle += (targetThrottle - throttle) * blend
        brake += (targetBrake - brake) * blend
    }
    var showNodes = false
    lazy var ticker = HellcatSceneTicker(scene: self)

    override init() {
        super.init()
        setupWorld()
        setupVehicle()
        setupDebug()
        setupParticles()
        configureGraphics(.high)
        haptics.prepare()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func material(_ color: UIColor, roughness: CGFloat, metalness: CGFloat = 0) -> SCNMaterial {
        let result = SCNMaterial()
        result.lightingModel = .physicallyBased
        result.diffuse.contents = color
        result.roughness.contents = roughness
        result.metalness.contents = metalness
        return result
    }

    private func setupWorld() {
        let sky = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 256)).image { ctx in
            let colors = [UIColor(red: 0.10, green: 0.25, blue: 0.48, alpha: 1).cgColor,
                          UIColor(red: 0.48, green: 0.69, blue: 0.82, alpha: 1).cgColor,
                          UIColor(red: 0.82, green: 0.84, blue: 0.80, alpha: 1).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                      locations: [0, 0.62, 1])!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero,
                                             end: CGPoint(x: 0, y: 256), options: [])
        }
        background.contents = sky
        lightingEnvironment.contents = sky
        lightingEnvironment.intensity = 0.8
        fogColor = UIColor(red: 0.62, green: 0.72, blue: 0.78, alpha: 1)
        fogStartDistance = 24
        fogEndDistance = 100
        fogDensityExponent = 1.1

        let floor = SCNFloor()
        floor.reflectivity = 0.08
        floor.firstMaterial = gridTextureMaterial("Grass-01-D", fallback: UIColor(red: 0.20, green: 0.28, blue: 0.16, alpha: 1), roughness: 0.96)
        floor.firstMaterial?.diffuse.wrapS = .repeat
        floor.firstMaterial?.diffuse.wrapT = .repeat
        floor.firstMaterial?.diffuse.contentsTransform = SCNMatrix4MakeScale(18, 18, 1)
        rootNode.addChildNode(SCNNode(geometry: floor))

        sun.type = .directional
        sun.intensity = 1250
        sun.castsShadow = true
        sun.shadowColor = UIColor.black.withAlphaComponent(0.35)
        sun.shadowRadius = 4
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-0.82, 0.42, 0)
        rootNode.addChildNode(sunNode)

        ambient.type = .ambient
        ambient.intensity = 260
        ambient.color = UIColor(red: 0.72, green: 0.80, blue: 1, alpha: 1)
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        rootNode.addChildNode(ambientNode)

        let camera = SCNCamera()
        camera.fieldOfView = 58
        camera.wantsHDR = true
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(5.8, 4.1, -7.2)
        cameraNode.look(at: SCNVector3(0, 0.85, 0))
        rootNode.addChildNode(cameraNode)

        let lane = SCNBox(width: 8, height: 0.025, length: 100, chamferRadius: 0)
        lane.firstMaterial = gridTextureMaterial("road_asphalt_2lane_d", fallback: UIColor(white: 0.13, alpha: 1), roughness: 0.92)
        lane.firstMaterial?.diffuse.wrapS = .repeat
        lane.firstMaterial?.diffuse.wrapT = .repeat
        lane.firstMaterial?.diffuse.contentsTransform = SCNMatrix4MakeScale(1, 12, 1)
        let laneNode = SCNNode(geometry: lane)
        laneNode.position = SCNVector3(0, 0.005, 0)
        rootNode.addChildNode(laneNode)

        setupGridMapCrashProps()
        solver.setStaticCollisionBoxes(gridMapCollisionBoxes)

        for x: Float in [-3, 3] {
            let stripe = SCNBox(width: 0.035, height: 0.03, length: 100, chamferRadius: 0)
            stripe.firstMaterial = material(.white, roughness: 0.8)
            let stripeNode = SCNNode(geometry: stripe)
            stripeNode.position = SCNVector3(x, 0.025, 0)
            rootNode.addChildNode(stripeNode)
        }
    }


    /// Converted GridMap JPGs are optional. Missing/undecodable assets use a PBR fallback.
    private func gridTextureMaterial(_ name: String, fallback: UIColor, roughness: CGFloat) -> SCNMaterial {
        let result = material(fallback, roughness: roughness)
        if let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "GridMap"),
           let image = UIImage(contentsOfFile: url.path) {
            result.diffuse.contents = image
        }
        result.diffuse.mipFilter = .linear
        result.diffuse.minificationFilter = .linear
        result.diffuse.magnificationFilter = .linear
        return result
    }

    /// Static AABBs paired with the visible GridMap props. Ramp collision is an
    /// axis-aligned approximation; the visible ramp remains inclined.
    private var gridMapCollisionBoxes: [(center: SIMD3<Float>, halfExtents: SIMD3<Float>)] {
        var boxes: [(SIMD3<Float>, SIMD3<Float>)] = []
        for z: Float in stride(from: -28, through: 28, by: 14) {
            for side: Float in [-1, 1] {
                boxes.append((SIMD3<Float>(side * 5.0, 0.41, z), SIMD3<Float>(0.21, 0.41, 2.6)))
            }
        }
        for z: Float in [-17, 17] {
            boxes.append((SIMD3<Float>(z < 0 ? -2.5 : 2.5, 0.6, z), SIMD3<Float>(0.9, 0.6, 0.9)))
        }
        for (x, z): (Float, Float) in [(-1.9, -8), (1.9, 10)] {
            boxes.append((SIMD3<Float>(x, 0.22, z), SIMD3<Float>(1.2, 0.25, 1.8)))
        }
        return boxes.map { (center: $0.0, halfExtents: $0.1) }
    }

    /// GridMap visual props; their matching static boxes are registered with the solver.
    private func setupGridMapCrashProps() {
        let barrierMaterial = gridTextureMaterial("concrete_barrier-01_d",
            fallback: UIColor(white: 0.48, alpha: 1), roughness: 0.88)
        let concrete = material(UIColor(white: 0.56, alpha: 1), roughness: 0.9)

        for z: Float in stride(from: -28, through: 28, by: 14) {
            for side: Float in [-1, 1] {
                let geometry = SCNBox(width: 0.42, height: 0.82, length: 5.2, chamferRadius: 0.06)
                geometry.firstMaterial = barrierMaterial
                let node = SCNNode(geometry: geometry)
                node.position = SCNVector3(side * 5.0, 0.41, z)
                rootNode.addChildNode(node)
            }
        }
        for z: Float in [-17, 17] {
            let geometry = SCNBox(width: 1.8, height: 1.2, length: 1.8, chamferRadius: 0.04)
            geometry.firstMaterial = concrete
            let node = SCNNode(geometry: geometry)
            node.position = SCNVector3(z < 0 ? -2.5 : 2.5, 0.6, z)
            rootNode.addChildNode(node)
        }
        for (x, z, angle): (Float, Float, Float) in [(-1.9, -8, 0.12), (1.9, 10, -0.12)] {
            let geometry = SCNBox(width: 2.4, height: 0.34, length: 3.6, chamferRadius: 0.03)
            geometry.firstMaterial = concrete
            let node = SCNNode(geometry: geometry)
            node.position = SCNVector3(x, 0.22, z)
            node.eulerAngles.x = angle
            rootNode.addChildNode(node)
        }
    }

    private func setupVehicle() {
        bodyMaterial = material(UIColor(red: 0.035, green: 0.12, blue: 0.42, alpha: 1),
                                roughness: 0.19, metalness: 0.88)
        bodyNode.geometry = makeFlexbody()
        bodyNode.geometry?.firstMaterial = bodyMaterial
        bodyNode.geometry?.firstMaterial?.isDoubleSided = true
        vehicleRoot.addChildNode(bodyNode)

        let glass = material(UIColor(red: 0.08, green: 0.16, blue: 0.22, alpha: 0.78),
                             roughness: 0.09, metalness: 0.35)
        glass.transparency = 0.78
        let cabin = SCNBox(width: 1.36, height: 0.48, length: 1.58, chamferRadius: 0.12)
        cabin.firstMaterial = glass
        let cabinNode = SCNNode(geometry: cabin)
        cabinNode.position = SCNVector3(0, 1.53, -0.02)
        vehicleRoot.addChildNode(cabinNode)

        let trim = material(UIColor(white: 0.035, alpha: 1), roughness: 0.82, metalness: 0.08)
        for z: Float in [-2.43, 2.43] {
            let bumper = SCNBox(width: 1.78, height: 0.20, length: 0.18, chamferRadius: 0.04)
            bumper.firstMaterial = trim
            let node = SCNNode(geometry: bumper)
            node.position = SCNVector3(0, 0.48, z)
            vehicleRoot.addChildNode(node)
        }

        let rubber = material(UIColor(white: 0.025, alpha: 1), roughness: 0.98)
        let rim = material(UIColor(white: 0.65, alpha: 1), roughness: 0.22, metalness: 0.96)
        for index in 0..<4 {
            let tire = SCNTorus(ringRadius: 0.285, pipeRadius: 0.105)
            tire.firstMaterial = rubber
            let wheel = SCNNode(geometry: tire)
            wheel.eulerAngles.z = .pi / 2
            let p = solver.nodes[wheelNodeIndices[index]].position
            wheel.position = SCNVector3(p.x, p.y, p.z)
            vehicleRoot.addChildNode(wheel)
            tireNodes.append(wheel)

            let hub = SCNCylinder(radius: 0.17, height: 0.10)
            hub.firstMaterial = rim
            let hubNode = SCNNode(geometry: hub)
            hubNode.eulerAngles.z = .pi / 2
            hubNode.position = wheel.position
            vehicleRoot.addChildNode(hubNode)
            wheelHubNodes.append(hubNode)
        }
        rootNode.addChildNode(vehicleRoot)
        interiorHandles = solver.attachHellcatInterior(at: .zero)
        let interior = HellcatInteriorVisuals()
        vehicleRoot.addChildNode(interior.rootNode)
        interiorVisuals = interior
    }

    /// The outer eight nodes of each of the nine solver stations are the flexbody skin.
    /// Faces are rebuilt from current node positions and normals are recalculated per refresh.
    private func makeFlexbody() -> SCNGeometry {
        let verticesSIMD = (0..<9).flatMap { station in
            (0..<8).map { solver.nodes[station * 9 + $0].position }
        }
        var indices: [Int32] = []
        for station in 0..<8 {
            for ringIndex in 0..<8 {
                let next = (ringIndex + 1) % 8
                let a = Int32(station * 8 + ringIndex)
                let b = Int32(station * 8 + next)
                let c = Int32((station + 1) * 8 + next)
                let d = Int32((station + 1) * 8 + ringIndex)
                indices += [a, b, c, a, c, d]
            }
        }
        for i in 1..<7 {
            indices += [0, Int32(i + 1), Int32(i)]
            let end = Int32(64)
            indices += [end, end + Int32(i), end + Int32(i + 1)]
        }

        var normalSums = Array(repeating: SIMD3<Float>.zero, count: verticesSIMD.count)
        for offset in stride(from: 0, to: indices.count, by: 3) {
            let a = Int(indices[offset]), b = Int(indices[offset + 1]), c = Int(indices[offset + 2])
            let face = simd_cross(verticesSIMD[b] - verticesSIMD[a], verticesSIMD[c] - verticesSIMD[a])
            normalSums[a] += face
            normalSums[b] += face
            normalSums[c] += face
        }
        let vertices = verticesSIMD.map { SCNVector3($0.x, $0.y, $0.z) }
        let normals = normalSums.map { value -> SCNVector3 in
            let n = simd_length_squared(value) > 1e-8 ? simd_normalize(value) : SIMD3<Float>(0, 1, 0)
            return SCNVector3(n.x, n.y, n.z)
        }
        let vertexSource = SCNGeometrySource(vertices: vertices)
        let normalSource = SCNGeometrySource(normals: normals)
        let data = Data(bytes: indices, count: indices.count * MemoryLayout<Int32>.size)
        let element = SCNGeometryElement(data: data, primitiveType: .triangles,
                                         primitiveCount: indices.count / 3,
                                         bytesPerIndex: MemoryLayout<Int32>.size)
        return SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
    }

    private func setupDebug() {
        rootNode.addChildNode(debugRoot)
        nodeMarkers = solver.nodes.map { node in
            let sphere = SCNSphere(radius: 0.026)
            sphere.firstMaterial = material(.systemGreen, roughness: 0.6)
            let marker = SCNNode(geometry: sphere)
            marker.position = SCNVector3(node.position.x, node.position.y, node.position.z)
            debugRoot.addChildNode(marker)
            return marker
        }
        beamNodes = solver.beams.map { _ in
            let line = SCNNode()
            debugRoot.addChildNode(line)
            return line
        }
        debugRoot.isHidden = true
    }

    private func setupParticles() {
        dust.particleLifeSpan = 1.1
        dust.particleLifeSpanVariation = 0.35
        dust.particleSize = 0.18
        dust.particleSizeVariation = 0.12
        dust.particleVelocity = 1.1
        dust.particleVelocityVariation = 0.8
        dust.particleColor = UIColor(white: 0.48, alpha: 0.42)
        dust.isAffectedByGravity = false
        dustEmitter.addParticleSystem(dust)
        rootNode.addChildNode(dustEmitter)

        sparks.particleLifeSpan = 0.38
        sparks.particleSize = 0.035
        sparks.particleSizeVariation = 0.025
        sparks.particleVelocity = 4.5
        sparks.particleVelocityVariation = 2.5
        sparks.particleColor = UIColor(red: 1, green: 0.58, blue: 0.12, alpha: 1)
        sparks.blendMode = .additive
        sparks.isAffectedByGravity = true
        sparksEmitter.addParticleSystem(sparks)
        rootNode.addChildNode(sparksEmitter)
    }

    func configureGraphics(_ value: HellcatGraphicsQuality) {
        quality = value
        let high = value == .high
        sun.castsShadow = high
        sun.shadowMapSize = high ? CGSize(width: 2048, height: 2048) : CGSize(width: 512, height: 512)
        sun.shadowSampleCount = high ? 12 : 1
        sun.shadowRadius = high ? 4 : 1
        ambient.intensity = high ? 260 : 340
        lightingEnvironment.intensity = high ? 0.8 : 0.48
        fogEndDistance = high ? 100 : 58
    }

    func update(at time: TimeInterval) {
        let dt = previousTime == 0 ? 1.0 / 60.0 : min(max(time - previousTime, 0), 1.0 / 20.0)
        previousTime = time
        smoothControls(Float(dt))
        solver.step(deltaTime: dt, throttle: throttle, brake: brake, steering: steering)
        interiorVisuals?.sync(with: solver, handles: interiorHandles, steeringInput: steering)

        let skinRate = quality == .high ? 1.0 / 60.0 : 1.0 / 30.0
        if time - lastSkinUpdate >= skinRate {
            bodyNode.geometry = makeFlexbody()
            bodyNode.geometry?.firstMaterial = bodyMaterial
            lastSkinUpdate = time
        }

        syncWheelVisuals()

        if showNodes {
            for i in nodeMarkers.indices {
                let p = solver.nodes[i].position
                nodeMarkers[i].position = SCNVector3(p.x, p.y, p.z)
            }
            for i in beamNodes.indices {
                let beam = solver.beams[i]
                if beam.isBroken {
                    beamNodes[i].geometry = nil
                } else {
                    let a = solver.nodes[Int(beam.nodeA)].position
                    let b = solver.nodes[Int(beam.nodeB)].position
                    let stress = CGFloat(min(max(beam.currentStrain / max(beam.breakStrain, 0.001), 0), 1))
                    beamNodes[i].geometry = lineGeometry(a, b,
                        UIColor(red: stress, green: 1 - stress, blue: 0.06, alpha: 1))
                }
            }
        }
        debugRoot.isHidden = !showNodes

        let peak = solver.telemetry.peakImpactSpeed
        if peak > previousPeakImpact + 0.7 && time - lastFXTime > 0.18 {
            previousPeakImpact = peak
            lastFXTime = time
            let p = solver.nodes.reduce(SIMD3<Float>.zero) { $0 + $1.position } / Float(max(1, solver.nodes.count))
            dustEmitter.position = SCNVector3(p.x, p.y, p.z)
            dust.birthRate = quality == .high ? 80 : 28
            sparksEmitter.position = SCNVector3(p.x, p.y, p.z)
            sparks.birthRate = quality == .high ? 75 : 24
            shake = min(1, peak / 12)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                self?.dust.birthRate = 0
                self?.sparks.birthRate = 0
            }
            haptics.impactOccurred(intensity: CGFloat(min(max(peak / 15, 0.15), 1)))
            haptics.prepare()
        }

        let target = vehicleFocusPoint()
        if shake > 0.01 {
            shakePhase += Float(dt) * 52
            shake *= max(0, 1 - Float(dt) * 5)
        }
        let shakeOffset = SIMD3<Float>(sin(shakePhase) * shake * 0.025,
                                       cos(shakePhase * 1.3) * shake * 0.018, 0)
        cameraNode.simdPosition = target + cameraBaseOffset + shakeOffset
        cameraNode.look(at: SCNVector3(target.x, target.y + 0.55, target.z))
    }

    private func vehicleFocusPoint() -> SIMD3<Float> {
        let count = min(81, solver.nodes.count)
        guard count > 0 else { return SIMD3<Float>(0, 0.85, 0) }
        var center = SIMD3<Float>.zero
        for index in 0..<count { center += solver.nodes[index].position }
        return center / Float(count)
    }

    private func syncWheelVisuals() {
        for index in 0..<min(tireNodes.count, wheelNodeIndices.count) {
            let p = solver.nodes[wheelNodeIndices[index]].position
            let position = SCNVector3(p.x, p.y, p.z)
            tireNodes[index].position = position
            if index < wheelHubNodes.count { wheelHubNodes[index].position = position }
        }
    }

    private func lineGeometry(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ color: UIColor) -> SCNGeometry {
        let source = SCNGeometrySource(vertices: [
            SCNVector3(a.x, a.y, a.z), SCNVector3(b.x, b.y, b.z)
        ])
        let element = SCNGeometryElement(indices: [0, 1], primitiveType: .line)
        let geometry = SCNGeometry(sources: [source], elements: [element])
        geometry.firstMaterial = material(color, roughness: 0.8)
        return geometry
    }

    func resetVehicle() {
        solver.reset()
        interiorVisuals?.rootNode.removeFromParentNode()
        interiorHandles = solver.attachHellcatInterior(at: .zero)
        let interior = HellcatInteriorVisuals()
        vehicleRoot.addChildNode(interior.rootNode)
        interiorVisuals = interior
        targetThrottle = 0
        targetBrake = 0
        targetSteering = 0
        throttle = 0
        brake = 0
        steering = 0
        previousPeakImpact = 0
        shake = 0
        previousTime = 0
        bodyNode.geometry = makeFlexbody()
        bodyNode.geometry?.firstMaterial = bodyMaterial
        dust.birthRate = 0
        sparks.birthRate = 0
        syncWheelVisuals()
        for (i, marker) in nodeMarkers.enumerated() {
            let p = solver.nodes[i].position
            marker.position = SCNVector3(p.x, p.y, p.z)
        }
        for line in beamNodes { line.geometry = nil }
    }

    func cycleCamera() {
        cameraMode = (cameraMode + 1) % 2
        if cameraMode == 0 {
            cameraBaseOffset = SIMD3<Float>(5.8, 3.25, -7.2)
        } else {
            cameraBaseOffset = SIMD3<Float>(0, 7.65, -0.1)
        }
    }
}

final class HellcatSceneTicker: NSObject, SCNSceneRendererDelegate {
    private weak var scene: GameScene?
    init(scene: GameScene) { self.scene = scene }
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        scene?.update(at: time)
    }
}
