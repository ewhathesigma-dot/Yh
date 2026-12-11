import SceneKit
import UIKit
import simd

enum GraphicsQuality: String, CaseIterable {
    case high = "HIGH"
    case low = "LOW"
}

final class GameScene: SCNScene {
    private(set) var model: VehicleModel
    private(set) var physics: VehiclePhysics
    private let body = SCNNode()
    private let bodyMesh = SCNNode()
    private let debugRoot = SCNNode()
    private var nodeMarkers: [SCNNode] = []
    private var beamLines: [SCNNode] = []
    private var wheelNodes: [SCNNode] = []
    private var rimNodes: [SCNNode] = []
    private var suspensionNodes: [SCNNode] = []
    private var bumperNodes: [PartGroup: SCNNode] = [:]
    private var doorPanels: [PartGroup: SCNNode] = [:]
    private var bodyPanels: [PartGroup: SCNNode] = [:]
    private let wheelGroups: [PartGroup] = [.wheelFL, .wheelFR, .wheelRL, .wheelRR]
    private var lastTime: TimeInterval = 0
    private var meshRefreshAccumulator: TimeInterval = 0
    private var lastImpactTime: TimeInterval = 0
    private var lastHapticTime: TimeInterval = 0
    private var shakeStrength: Float = 0
    private var shakeClock: Float = 0
    private var sparkGeneration = 0
    private var dustGeneration = 0
    private let sparkEmitter = SCNNode()
    private let dustEmitter = SCNNode()
    private let wheelDustEmitter = SCNNode()
    private let sparkParticles = SCNParticleSystem()
    private let dustParticles = SCNParticleSystem()
    private let wheelDustParticles = SCNParticleSystem()
    private let haptic = UIImpactFeedbackGenerator(style: .heavy)
    private let cameraNode = SCNNode()
    private var cameraBasePosition = SCNVector3(5, 4.2, 7)
    private var sunLight: SCNLight?
    private var ambientLight: SCNLight?
    private(set) var graphicsQuality: GraphicsQuality = .high
    var showNodes = false
    var throttle: Float = 0
    var steering: Float = 0
    var brake: Float = 0
    var alternateCamera = false
    lazy var ticker = SceneTicker(scene: self)

    override init() {
        model = .bmwM3
        physics = VehicleBuilder.make(.bmwM3)
        super.init()
        setupWorld()
        setupVehicle()
        setupDebug()
        setupEffects()
        configureGraphics(.high)
        haptic.prepare()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupWorld() {
        let sky = makeDaylightGradient()
        background.contents = sky
        lightingEnvironment.contents = sky
        lightingEnvironment.intensity = 0.72
        fogColor = UIColor(red: 0.66, green: 0.76, blue: 0.83, alpha: 1)
        fogStartDistance = 24
        fogEndDistance = 95
        fogDensityExponent = 1.15

        let ground = SCNFloor()
        ground.reflectivity = 0.06
        ground.firstMaterial = material(UIColor(white: 0.15, alpha: 1), roughness: 0.96, metallic: 0.02)
        rootNode.addChildNode(SCNNode(geometry: ground))

        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 1150
        sun.castsShadow = true
        sun.shadowColor = UIColor.black.withAlphaComponent(0.32)
        sun.shadowRadius = 5
        sun.shadowBias = 1.5
        sunLight = sun
        let light = SCNNode()
        light.light = sun
        light.eulerAngles = SCNVector3(-0.8, 0.4, 0)
        rootNode.addChildNode(light)

        let fill = SCNLight()
        fill.type = .ambient
        fill.intensity = 260
        fill.color = UIColor(red: 0.70, green: 0.78, blue: 1, alpha: 1)
        ambientLight = fill
        let fillNode = SCNNode()
        fillNode.light = fill
        rootNode.addChildNode(fillNode)

        let camera = SCNCamera()
        camera.fieldOfView = 58
        camera.wantsHDR = true
        cameraNode.camera = camera
        cameraNode.position = cameraBasePosition
        cameraNode.look(at: SCNVector3(0, 0.8, 0))
        rootNode.addChildNode(cameraNode)

        let ramp = SCNBox(width: 3, height: 0.22, length: 2.4, chamferRadius: 0.04)
        ramp.firstMaterial = material(.darkGray, roughness: 0.88)
        let rampNode = SCNNode(geometry: ramp)
        rampNode.position = SCNVector3(0, 0.12, -5)
        rampNode.eulerAngles.x = -0.12
        rampNode.castsShadow = true
        rootNode.addChildNode(rampNode)

        let barrier = SCNBox(width: 4.2, height: 1.55, length: 0.4, chamferRadius: 0.06)
        barrier.firstMaterial = material(UIColor(white: 0.72, alpha: 1), roughness: 0.78, metallic: 0.18)
        let barrierNode = SCNNode(geometry: barrier)
        barrierNode.position = SCNVector3(0, 0.78, 4.25)
        barrierNode.castsShadow = true
        rootNode.addChildNode(barrierNode)
    }

    private func makeDaylightGradient() -> UIImage {
        let size = CGSize(width: 512, height: 256)
        return UIGraphicsImageRenderer(size: size).image { context in
            let colors = [
                UIColor(red: 0.12, green: 0.34, blue: 0.62, alpha: 1).cgColor,
                UIColor(red: 0.43, green: 0.68, blue: 0.86, alpha: 1).cgColor,
                UIColor(red: 0.84, green: 0.88, blue: 0.86, alpha: 1).cgColor
            ] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.62, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    private func setupVehicle() {
        let paintColor = model == .bmwM3
            ? UIColor(red: 0.035, green: 0.16, blue: 0.42, alpha: 1)
            : UIColor(red: 0.08, green: 0.32, blue: 0.82, alpha: 1)
        let paint = material(paintColor, roughness: 0.2, metallic: 0.82)
        let trim = material(UIColor(white: 0.055, alpha: 1), roughness: 0.78, metallic: 0.12)
        let glass = material(UIColor(red: 0.10, green: 0.19, blue: 0.26, alpha: 0.86), roughness: 0.08, metallic: 0.32)
        glass.transparency = 0.78
        glass.isDoubleSided = true
        let rubber = material(.black, roughness: 0.98, metallic: 0.0)
        let rimMaterial = material(UIColor(white: 0.62, alpha: 1), roughness: 0.24, metallic: 0.94)
        let suspensionMaterial = material(UIColor(white: 0.48, alpha: 1), roughness: 0.34, metallic: 0.92)

        bodyMesh.geometry = makeFlexbodyGeometry()
        bodyMesh.geometry?.firstMaterial = paint
        body.addChildNode(bodyMesh)

        let cabin = SCNBox(width: 1.45, height: 0.62, length: 1.7, chamferRadius: 0.15)
        cabin.firstMaterial = glass
        let cabinNode = SCNNode(geometry: cabin)
        cabinNode.position = SCNVector3(0, 1.62, 0.15)
        cabinNode.castsShadow = true
        body.addChildNode(cabinNode)

        let hoodGeometry = SCNBox(width: 1.68, height: 0.07, length: 0.86, chamferRadius: 0.055)
        hoodGeometry.firstMaterial = paint
        let hoodNode = SCNNode(geometry: hoodGeometry)
        hoodNode.position = SCNVector3(0, 1.47, -1.08)
        body.addChildNode(hoodNode)
        bodyPanels[.hood] = hoodNode

        let roofGeometry = SCNBox(width: 1.48, height: 0.07, length: 1.15, chamferRadius: 0.07)
        roofGeometry.firstMaterial = paint
        let roofNode = SCNNode(geometry: roofGeometry)
        roofNode.position = SCNVector3(0, 1.96, 0.18)
        body.addChildNode(roofNode)
        bodyPanels[.roof] = roofNode

        if model == .bmwM3 {
            for x: Float in [-0.19, 0.19] {
                let grille = SCNBox(width: 0.24, height: 0.34, length: 0.055, chamferRadius: 0.035)
                grille.firstMaterial = trim
                let grilleNode = SCNNode(geometry: grille)
                grilleNode.position = SCNVector3(x, 0.78, -1.62)
                body.addChildNode(grilleNode)
            }
            for x: Float in [-0.58, 0.58] {
                let lamp = SCNBox(width: 0.38, height: 0.13, length: 0.06, chamferRadius: 0.05)
                lamp.firstMaterial = material(.white, roughness: 0.16, metallic: 0.1)
                let lampNode = SCNNode(geometry: lamp)
                lampNode.position = SCNVector3(x, 1.05, -1.61)
                body.addChildNode(lampNode)
            }
        }

        for (group, nodeIndex, z) in [(PartGroup.bumperFront, 66, -1.92), (.bumperRear, 69, 1.92)] {
            let bumper = SCNBox(width: 1.82, height: 0.22, length: 0.22, chamferRadius: 0.06)
            bumper.firstMaterial = trim
            let bumperNode = SCNNode(geometry: bumper)
            bumperNode.position = SCNVector3(physics.nodes[nodeIndex].position.x, physics.nodes[nodeIndex].position.y, z)
            body.addChildNode(bumperNode)
            bumperNodes[group] = bumperNode
        }

        for (group, side) in [(PartGroup.doorLeft, -1.0 as Float), (.doorRight, 1.0)] {
            let panel = SCNBox(width: 0.075, height: 0.46, length: 0.88, chamferRadius: 0.035)
            panel.firstMaterial = paint
            let panelNode = SCNNode(geometry: panel)
            panelNode.position = SCNVector3(side * 0.94, 0.88, 0.1)
            body.addChildNode(panelNode)
            doorPanels[group] = panelNode
        }

        for x: Float in [-0.93, 0.93] {
            for z: Float in [-1.18, 1.18] {
                let tire = SCNTorus(ringRadius: 0.31, pipeRadius: 0.12)
                tire.firstMaterial = rubber
                let wheel = SCNNode(geometry: tire)
                wheel.position = SCNVector3(x, 0.31, z)
                wheel.eulerAngles.y = .pi / 2
                body.addChildNode(wheel)
                wheelNodes.append(wheel)

                let rim = SCNCylinder(radius: 0.205, height: 0.095)
                rim.firstMaterial = rimMaterial
                let rimNode = SCNNode(geometry: rim)
                rimNode.position = wheel.position
                rimNode.eulerAngles.z = .pi / 2
                body.addChildNode(rimNode)
                rimNodes.append(rimNode)

                let strut = SCNCylinder(radius: 0.038, height: 0.48)
                strut.firstMaterial = suspensionMaterial
                let strutNode = SCNNode(geometry: strut)
                strutNode.position = SCNVector3(x * 0.78, 0.68, z)
                strutNode.eulerAngles.z = x < 0 ? -0.16 : 0.16
                body.addChildNode(strutNode)
                suspensionNodes.append(strutNode)
            }
        }
        rootNode.addChildNode(body)
    }

    private func makeFlexbodyGeometry() -> SCNGeometry {
        let simdVertices = physics.nodes.prefix(60).map(\.position)
        let vertices = simdVertices.map { SCNVector3($0.x, $0.y, $0.z) }
        var indices: [Int32] = []
        func grid(_ x: Int, _ y: Int, _ z: Int) -> Int32 { Int32((z * 3 + y) * 5 + x) }
        func quad(_ a: Int32, _ b: Int32, _ c: Int32, _ d: Int32) {
            indices += [a,b,c, a,c,d]
        }
        for z in 0..<3 { for x in 0..<4 {
            quad(grid(x,2,z), grid(x+1,2,z), grid(x+1,2,z+1), grid(x,2,z+1))
            quad(grid(x,0,z), grid(x,0,z+1), grid(x+1,0,z+1), grid(x+1,0,z))
        }}
        for z in 0..<3 { for y in 0..<2 {
            quad(grid(0,y,z), grid(0,y+1,z), grid(0,y+1,z+1), grid(0,y,z+1))
            quad(grid(4,y,z), grid(4,y,z+1), grid(4,y+1,z+1), grid(4,y+1,z))
        }}
        for y in 0..<2 { for x in 0..<4 {
            quad(grid(x,y,0), grid(x+1,y,0), grid(x+1,y+1,0), grid(x,y+1,0))
            quad(grid(x,y,3), grid(x,y+1,3), grid(x+1,y+1,3), grid(x+1,y,3))
        }}

        var normalSums = Array(repeating: SIMD3<Float>.zero, count: simdVertices.count)
        for offset in stride(from: 0, to: indices.count, by: 3) {
            let ia = Int(indices[offset]), ib = Int(indices[offset + 1]), ic = Int(indices[offset + 2])
            let face = simd_cross(simdVertices[ib] - simdVertices[ia], simdVertices[ic] - simdVertices[ia])
            normalSums[ia] += face
            normalSums[ib] += face
            normalSums[ic] += face
        }
        let normals = normalSums.map { value -> SCNVector3 in
            let n = simd_length_squared(value) > 0.000001 ? simd_normalize(value) : SIMD3<Float>(0, 1, 0)
            return SCNVector3(n.x, n.y, n.z)
        }
        let data = Data(bytes: indices, count: indices.count * MemoryLayout<Int32>.size)
        let element = SCNGeometryElement(data: data, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: MemoryLayout<Int32>.size)
        return SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)], elements: [element])
    }

    private func setupDebug() {
        rootNode.addChildNode(debugRoot)
        nodeMarkers = physics.nodes.map { node in
            let sphere = SCNSphere(radius: 0.035)
            sphere.firstMaterial = material(.systemGreen, roughness: 0.5)
            let marker = SCNNode(geometry: sphere)
            marker.position = SCNVector3(node.position.x, node.position.y, node.position.z)
            debugRoot.addChildNode(marker)
            return marker
        }
        beamLines = physics.beams.map { _ in
            let line = SCNNode()
            debugRoot.addChildNode(line)
            return line
        }
        debugRoot.isHidden = true
    }

    private func setupEffects() {
        sparkParticles.birthRate = 0
        sparkParticles.particleLifeSpan = 0.42
        sparkParticles.particleLifeSpanVariation = 0.2
        sparkParticles.particleSize = 0.045
        sparkParticles.particleSizeVariation = 0.035
        sparkParticles.particleVelocity = 5.5
        sparkParticles.particleVelocityVariation = 3
        sparkParticles.particleColor = UIColor(red: 1, green: 0.62, blue: 0.16, alpha: 1)
        sparkParticles.particleColorVariation = SCNVector4(0.1, 0.22, 0.12, 0)
        sparkParticles.emitterShape = SCNSphere(radius: 0.12)
        sparkParticles.isAffectedByGravity = true
        sparkParticles.blendMode = .additive
        sparkEmitter.addParticleSystem(sparkParticles)
        rootNode.addChildNode(sparkEmitter)

        dustParticles.birthRate = 0
        dustParticles.particleLifeSpan = 1.25
        dustParticles.particleLifeSpanVariation = 0.5
        dustParticles.particleSize = 0.22
        dustParticles.particleSizeVariation = 0.18
        dustParticles.particleVelocity = 1.1
        dustParticles.particleVelocityVariation = 0.8
        dustParticles.particleColor = UIColor(white: 0.52, alpha: 0.42)
        dustParticles.emitterShape = SCNSphere(radius: 0.2)
        dustParticles.isAffectedByGravity = false
        dustEmitter.addParticleSystem(dustParticles)
        rootNode.addChildNode(dustEmitter)

        wheelDustParticles.birthRate = 0
        wheelDustParticles.particleLifeSpan = 0.7
        wheelDustParticles.particleLifeSpanVariation = 0.25
        wheelDustParticles.particleSize = 0.12
        wheelDustParticles.particleSizeVariation = 0.1
        wheelDustParticles.particleVelocity = 0.65
        wheelDustParticles.particleVelocityVariation = 0.35
        wheelDustParticles.particleColor = UIColor(white: 0.45, alpha: 0.28)
        wheelDustParticles.emitterShape = SCNSphere(radius: 0.14)
        wheelDustParticles.isAffectedByGravity = false
        wheelDustEmitter.addParticleSystem(wheelDustParticles)
        rootNode.addChildNode(wheelDustEmitter)
    }

    func configureGraphics(_ quality: GraphicsQuality) {
        graphicsQuality = quality
        let high = quality == .high
        sunLight?.castsShadow = high
        sunLight?.shadowRadius = high ? 5 : 1
        sunLight?.shadowMapSize = high ? CGSize(width: 2048, height: 2048) : CGSize(width: 512, height: 512)
        sunLight?.shadowSampleCount = high ? 16 : 1
        ambientLight?.intensity = high ? 260 : 340
        lightingEnvironment.intensity = high ? 0.72 : 0.48
        fogEndDistance = high ? 95 : 58
        sparkParticles.particleSize = high ? 0.045 : 0.03
        dustParticles.particleSize = high ? 0.22 : 0.15
        wheelDustParticles.particleSize = high ? 0.12 : 0.08
    }

    func update(deltaTime: TimeInterval) {
        let dt = lastTime == 0 ? 1.0 / 60.0 : Float(min(max(deltaTime - lastTime, 0), 1.0 / 20.0))
        lastTime = deltaTime
        physics.step(frameDelta: dt, throttle: throttle, steering: steering, brake: brake)

        meshRefreshAccumulator += TimeInterval(dt)
        let meshInterval: TimeInterval = graphicsQuality == .high ? 1.0 / 60.0 : 1.0 / 30.0
        if meshRefreshAccumulator >= meshInterval {
            bodyMesh.geometry = makeFlexbodyGeometry()
            meshRefreshAccumulator = 0
        }
        for (group, node) in bumperNodes {
            let centerIndex = group == .bumperFront ? 66 : 69
            let p = physics.nodes[centerIndex].position
            node.position = SCNVector3(p.x, p.y, p.z)
            node.isHidden = physics.detachedGroups.contains(group)
        }
        for (group, panel) in bodyPanels {
            let indices: [Int] = group == .hood ? Array(0...9) : [10,11,12,13,14,25,26,27,28,29,40,41,42,43,44,55,56,57,58,59]
            let points = indices.map { physics.nodes[$0].position }
            let center = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
            panel.position = SCNVector3(center.x, group == .roof ? center.y + 0.50 : 1.48, center.z)
            panel.isHidden = physics.detachedGroups.contains(group)
        }
        for (group, panel) in doorPanels {
            let indices = group == .doorLeft ? Array(70...73) : Array(74...77)
            let points = indices.map { physics.nodes[$0].position }
            let center = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
            panel.position = SCNVector3(center.x, center.y, center.z)
            panel.isHidden = physics.detachedGroups.contains(group)
        }
        for (i, wheel) in wheelNodes.enumerated() where 60 + i < physics.nodes.count {
            let p = physics.nodes[60 + i].position
            wheel.position = SCNVector3(p.x, p.y, p.z)
            let detached = i < wheelGroups.count && physics.detachedGroups.contains(wheelGroups[i])
            wheel.isHidden = detached
            if i < rimNodes.count {
                rimNodes[i].position = wheel.position
                rimNodes[i].isHidden = detached
            }
            if i < suspensionNodes.count { suspensionNodes[i].isHidden = detached }
        }
        for (i, marker) in nodeMarkers.enumerated() where i < physics.nodes.count {
            let p = physics.nodes[i].position
            marker.position = SCNVector3(p.x, p.y, p.z)
        }
        if showNodes {
            for (i, line) in beamLines.enumerated() where i < physics.beams.count {
                let beam = physics.beams[i]
                line.geometry = beam.broken ? nil : lineGeometry(from: physics.nodes[beam.a].position, to: physics.nodes[beam.b].position,
                    color: UIColor(red: CGFloat(beam.stress), green: CGFloat(1 - beam.stress), blue: 0.08, alpha: 1))
            }
        }
        debugRoot.isHidden = !showNodes

        if physics.impactPulse > 0.18 {
            triggerCrashEffects(strength: physics.impactPulse, at: physics.impactPosition,
                                surface: physics.impactSurface, time: deltaTime)
        }
        let rearWheel = physics.nodes.count > 62 ? physics.nodes[62].position : SIMD3<Float>.zero
        wheelDustEmitter.position = SCNVector3(rearWheel.x, rearWheel.y, rearWheel.z)
        wheelDustParticles.birthRate = (abs(throttle) > 0.72 || brake > 0.72)
            ? (graphicsQuality == .high ? 22 : 8) : 0

        if shakeStrength > 0.005 {
            shakeClock += dt * 55
            let decay = max(0, 1 - dt * 5.5)
            shakeStrength *= decay
            cameraNode.position = SCNVector3(
                cameraBasePosition.x + sin(shakeClock) * shakeStrength * 0.12,
                cameraBasePosition.y + cos(shakeClock * 1.31) * shakeStrength * 0.08,
                cameraBasePosition.z + sin(shakeClock * 0.77) * shakeStrength * 0.1
            )
        } else {
            cameraNode.position = cameraBasePosition
        }
    }

    private func triggerCrashEffects(strength: Float, at position: SIMD3<Float>, surface: SurfaceTag, time: TimeInterval) {
        guard time - lastImpactTime > 0.12 else { return }
        lastImpactTime = time
        let p = SCNVector3(position.x, position.y, position.z)
        dustEmitter.position = p
        dustParticles.birthRate = CGFloat((graphicsQuality == .high ? 95 : 32) * strength)
        dustGeneration += 1
        let dustToken = dustGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, self.dustGeneration == dustToken else { return }
            self.dustParticles.birthRate = 0
        }

        if strength > 0.35 && surface == .steel {
            sparkEmitter.position = p
            sparkParticles.birthRate = CGFloat((graphicsQuality == .high ? 150 : 48) * strength)
            sparkGeneration += 1
            let sparkToken = sparkGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self, self.sparkGeneration == sparkToken else { return }
                self.sparkParticles.birthRate = 0
            }
        }

        shakeStrength = max(shakeStrength, strength)
        if time - lastHapticTime > 0.28 {
            lastHapticTime = time
            let intensity = CGFloat(min(max(strength, 0.15), 1))
            DispatchQueue.main.async { [weak self] in
                self?.haptic.impactOccurred(intensity: intensity)
                self?.haptic.prepare()
            }
        }
    }

    private func lineGeometry(from a: SIMD3<Float>, to b: SIMD3<Float>, color: UIColor) -> SCNGeometry {
        let source = SCNGeometrySource(vertices: [SCNVector3(a.x,a.y,a.z), SCNVector3(b.x,b.y,b.z)])
        let element = SCNGeometryElement(indices: [0,1], primitiveType: .line)
        let geometry = SCNGeometry(sources: [source], elements: [element])
        geometry.firstMaterial = material(color, roughness: 0.7)
        return geometry
    }

    func cycleCamera() {
        alternateCamera.toggle()
        cameraBasePosition = alternateCamera ? SCNVector3(0, 7, 0.2) : SCNVector3(5, 4.2, 7)
        cameraNode.position = cameraBasePosition
        cameraNode.look(at: SCNVector3(0, 0.8, 0))
    }

    func cycleVehicle() {
        model = model == .bmwM3 ? .sportSedan : .bmwM3
        physics = VehicleBuilder.make(model)
        body.removeFromParentNode()
        body.childNodes.forEach { $0.removeFromParentNode() }
        wheelNodes.removeAll()
        rimNodes.removeAll()
        suspensionNodes.removeAll()
        bumperNodes.removeAll()
        doorPanels.removeAll()
        bodyPanels.removeAll()
        nodeMarkers.forEach { $0.removeFromParentNode() }
        beamLines.forEach { $0.removeFromParentNode() }
        nodeMarkers.removeAll()
        beamLines.removeAll()
        setupVehicle()
        setupDebug()
        resetEffects()
        lastTime = 0
    }

    func reset() {
        physics.reset()
        throttle = 0
        steering = 0
        brake = 0
        lastTime = 0
        body.position = .zero
        bodyMesh.geometry = makeFlexbodyGeometry()
        meshRefreshAccumulator = 0
        for (group, panel) in bodyPanels {
            let indices: [Int] = group == .hood ? Array(0...9) : [10,11,12,13,14,25,26,27,28,29,40,41,42,43,44,55,56,57,58,59]
            let points = indices.map { physics.nodes[$0].position }
            let center = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
            panel.position = SCNVector3(center.x, group == .roof ? center.y + 0.50 : 1.48, center.z)
            panel.isHidden = false
        }
        for (group, node) in bumperNodes {
            let centerIndex = group == .bumperFront ? 66 : 69
            let p = physics.nodes[centerIndex].position
            node.position = SCNVector3(p.x,p.y,p.z)
            node.isHidden = false
        }
        for (group, panel) in doorPanels {
            let indices = group == .doorLeft ? Array(70...73) : Array(74...77)
            let points = indices.map { physics.nodes[$0].position }
            let center = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
            panel.position = SCNVector3(center.x,center.y,center.z)
            panel.isHidden = false
        }
        for (i, wheel) in wheelNodes.enumerated() where 60 + i < physics.nodes.count {
            let p = physics.nodes[60 + i].position
            wheel.position = SCNVector3(p.x,p.y,p.z)
            wheel.isHidden = false
            if i < rimNodes.count {
                rimNodes[i].position = wheel.position
                rimNodes[i].isHidden = false
            }
            if i < suspensionNodes.count { suspensionNodes[i].isHidden = false }
        }
        for (i, marker) in nodeMarkers.enumerated() where i < physics.nodes.count {
            let p = physics.nodes[i].position
            marker.position = SCNVector3(p.x,p.y,p.z)
        }
        resetEffects()
    }

    private func resetEffects() {
        sparkParticles.birthRate = 0
        dustParticles.birthRate = 0
        wheelDustParticles.birthRate = 0
        sparkGeneration += 1
        dustGeneration += 1
        shakeStrength = 0
        cameraNode.position = cameraBasePosition
    }

    private func material(_ color: UIColor, roughness: CGFloat, metallic: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = roughness
        m.metalness.contents = metallic
        return m
    }
}

final class SceneTicker: NSObject, SCNSceneRendererDelegate {
    private weak var scene: GameScene?
    init(scene: GameScene) { self.scene = scene }
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        scene?.update(deltaTime: time)
    }
}
