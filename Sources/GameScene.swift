import SceneKit
import UIKit
import simd

final class GameScene: SCNScene {
    private(set) var model: VehicleModel
    private(set) var physics: VehiclePhysics
    private let body = SCNNode()
    private let bodyMesh = SCNNode()
    private let debugRoot = SCNNode()
    private var nodeMarkers: [SCNNode] = []
    private var beamLines: [SCNNode] = []
    private var wheelNodes: [SCNNode] = []
    private var lastTime: TimeInterval = 0
    var showNodes = false
    var throttle: Float = 0
    var steering: Float = 0
    var alternateCamera = false
    private let cameraNode = SCNNode()
    lazy var ticker = SceneTicker(scene: self)

    override init() {
        model = .bmwM3
        physics = VehicleBuilder.make(.bmwM3)
        super.init()
        setupWorld()
        setupVehicle()
        setupDebug()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupWorld() {
        background.contents = UIColor(red: 0.48, green: 0.67, blue: 0.82, alpha: 1)
        let ground = SCNFloor()
        ground.reflectivity = 0
        let road = SCNNode(geometry: ground)
        road.geometry?.firstMaterial = material(UIColor(white: 0.16, alpha: 1), roughness: 0.92)
        rootNode.addChildNode(road)

        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 1250
        let light = SCNNode()
        light.light = sun
        light.eulerAngles = SCNVector3(-0.8, 0.4, 0)
        rootNode.addChildNode(light)

        let camera = SCNCamera()
        camera.fieldOfView = 58
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(5, 4.2, 7)
        cameraNode.look(at: SCNVector3(0, 0.8, 0))
        rootNode.addChildNode(cameraNode)

        let ramp = SCNBox(width: 3, height: 0.22, length: 2.4, chamferRadius: 0.04)
        ramp.firstMaterial = material(.darkGray, roughness: 0.85)
        let rampNode = SCNNode(geometry: ramp)
        rampNode.position = SCNVector3(0, 0.12, -5)
        rampNode.eulerAngles.x = -0.12
        rootNode.addChildNode(rampNode)

        let barrier = SCNBox(width: 4.2, height: 1.55, length: 0.4, chamferRadius: 0.06)
        barrier.firstMaterial = material(UIColor(white: 0.72, alpha: 1), roughness: 0.7)
        let barrierNode = SCNNode(geometry: barrier)
        barrierNode.position = SCNVector3(0, 0.78, 4.25)
        rootNode.addChildNode(barrierNode)
    }

    private func setupVehicle() {
        let paintColor = model == .bmwM3
            ? UIColor(red: 0.035, green: 0.16, blue: 0.42, alpha: 1)
            : UIColor(red: 0.08, green: 0.32, blue: 0.82, alpha: 1)
        let paint = material(paintColor, roughness: 0.22, metallic: 0.78)
        let glass = material(UIColor(red: 0.04, green: 0.08, blue: 0.12, alpha: 1), roughness: 0.12, metallic: 0.25)

        bodyMesh.geometry = makeFlexbodyGeometry()
        bodyMesh.geometry?.firstMaterial = paint
        body.addChildNode(bodyMesh)

        let cabin = SCNBox(width: 1.45, height: 0.62, length: 1.7, chamferRadius: 0.15)
        cabin.firstMaterial = glass
        let cabinNode = SCNNode(geometry: cabin)
        cabinNode.position = SCNVector3(0, 1.62, 0.15)
        body.addChildNode(cabinNode)

        // BMW-inspired twin kidney grille and paired headlamps (no logo/trademark badge).
        if model == .bmwM3 {
            for x: Float in [-0.19, 0.19] {
                let grille = SCNBox(width: 0.24, height: 0.34, length: 0.055, chamferRadius: 0.035)
                grille.firstMaterial = material(.black, roughness: 0.3, metallic: 0.35)
                let grilleNode = SCNNode(geometry: grille)
                grilleNode.position = SCNVector3(x, 0.78, -1.62)
                body.addChildNode(grilleNode)
            }
            for x: Float in [-0.58, 0.58] {
                let lamp = SCNBox(width: 0.38, height: 0.13, length: 0.06, chamferRadius: 0.05)
                lamp.firstMaterial = material(.white, roughness: 0.18, metallic: 0.2)
                let lampNode = SCNNode(geometry: lamp)
                lampNode.position = SCNVector3(x, 1.05, -1.61)
                body.addChildNode(lampNode)
            }
        }

        for (group, nodeIndex, z) in [(PartGroup.bumperFront, 66, -1.92), (.bumperRear, 69, 1.92)] {
            let bumper = SCNBox(width: 1.82, height: 0.22, length: 0.22, chamferRadius: 0.06)
            bumper.firstMaterial = paint
            let bumperNode = SCNNode(geometry: bumper)
            bumperNode.position = SCNVector3(physics.nodes[nodeIndex].position.x, physics.nodes[nodeIndex].position.y, z)
            body.addChildNode(bumperNode)
            bumperNodes[group] = bumperNode
        }

        for x: Float in [-0.93, 0.93] {
            for z: Float in [-1.18, 1.18] {
                let tire = SCNTorus(ringRadius: 0.31, pipeRadius: 0.12)
                tire.firstMaterial = material(.black, roughness: 0.96)
                let wheel = SCNNode(geometry: tire)
                wheel.position = SCNVector3(x, 0.31, z)
                wheel.eulerAngles.y = .pi / 2
                body.addChildNode(wheel)
                wheelNodes.append(wheel)
            }
        }
        rootNode.addChildNode(body)
    }

    private func makeFlexbodyGeometry() -> SCNGeometry {
        let vertices = physics.nodes.prefix(60).map { SCNVector3($0.position.x, $0.position.y, $0.position.z) }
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
        let source = SCNGeometrySource(vertices: vertices)
        let data = Data(bytes: indices, count: indices.count * MemoryLayout<Int32>.size)
        let element = SCNGeometryElement(data: data, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: MemoryLayout<Int32>.size)
        return SCNGeometry(sources: [source], elements: [element])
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

    func update(deltaTime: TimeInterval) {
        let dt = lastTime == 0 ? 1.0 / 60.0 : Float(min(max(deltaTime - lastTime, 0), 1.0 / 20.0))
        lastTime = deltaTime
        physics.step(frameDelta: dt, throttle: throttle, steering: steering)
        // Flexbody vertices are already in world-aligned vehicle coordinates; keep the parent at origin.
        bodyMesh.geometry = makeFlexbodyGeometry()
        for (group, node) in bumperNodes {
            let centerIndex = group == .bumperFront ? 66 : 69
            if centerIndex < physics.nodes.count {
                let p = physics.nodes[centerIndex].position
                node.position = SCNVector3(p.x, p.y, p.z)
            }
            node.isHidden = physics.detachedGroups.contains(group)
        }
        for (i, wheel) in wheelNodes.enumerated() where 60 + i < physics.nodes.count {
            let p = physics.nodes[60 + i].position
            wheel.position = SCNVector3(p.x, p.y, p.z)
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
        cameraNode.position = alternateCamera ? SCNVector3(0, 7, 0.2) : SCNVector3(5, 4.2, 7)
        cameraNode.look(at: SCNVector3(0, 0.8, 0))
    }

    func cycleVehicle() {
        model = model == .bmwM3 ? .sportSedan : .bmwM3
        physics = VehicleBuilder.make(model)
        body.removeFromParentNode()
        body.childNodes.forEach { $0.removeFromParentNode() }
        wheelNodes.removeAll()
        bumperNodes.removeAll()
        nodeMarkers.forEach { $0.removeFromParentNode() }
        beamLines.forEach { $0.removeFromParentNode() }
        nodeMarkers.removeAll()
        beamLines.removeAll()
        setupVehicle()
        setupDebug()
        lastTime = 0
    }

    func reset() {
        physics.reset()
        throttle = 0
        steering = 0
        lastTime = 0
        body.position = .zero
        bodyMesh.geometry = makeFlexbodyGeometry()
        for (group, node) in bumperNodes {
            let centerIndex = group == .bumperFront ? 66 : 69
            let p = physics.nodes[centerIndex].position
            node.position = SCNVector3(p.x,p.y,p.z)
            node.isHidden = false
        }
        for (i, wheel) in wheelNodes.enumerated() where 60 + i < physics.nodes.count {
            let p = physics.nodes[60 + i].position
            wheel.position = SCNVector3(p.x,p.y,p.z)
        }
        for (i, marker) in nodeMarkers.enumerated() where i < physics.nodes.count {
            let p = physics.nodes[i].position
            marker.position = SCNVector3(p.x,p.y,p.z)
        }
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
