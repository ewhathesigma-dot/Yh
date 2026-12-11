import SceneKit
import UIKit
import simd

final class GameScene: SCNScene {
    let physics = VehicleBuilder.makeSedan()
    lazy var ticker = SceneTicker(scene: self)
    private let body = SCNNode()
    private let debugRoot = SCNNode()
    private var nodeMarkers: [SCNNode] = []
    private var lastTime: TimeInterval = 0
    var showNodes = false
    var throttle: Float = 0
    var steering: Float = 0
    var alternateCamera = false
    private let cameraNode = SCNNode()

    override init() {
        super.init()
        setupWorld()
        setupVehicle()
        setupDebug()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupWorld() {
        background.contents = UIColor(red: 0.48, green: 0.67, blue: 0.82, alpha: 1)
        let floor = SCNFloor()
        floor.reflectivity = 0
        floor.firstMaterial = material(UIColor(white: 0.16, alpha: 1), roughness: 0.92)
        rootNode.addChildNode(SCNNode(geometry: floor))

        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 1250
        let light = SCNNode()
        light.light = sun
        light.eulerAngles = SCNVector3(-0.8, 0.4, 0)
        rootNode.addChildNode(light)

        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 58
        cameraNode.position = SCNVector3(5, 4.2, 7)
        cameraNode.look(at: SCNVector3(0, 0.8, 0))
        rootNode.addChildNode(cameraNode)

        let ramp = SCNBox(width: 3, height: 0.22, length: 2.4, chamferRadius: 0.04)
        ramp.firstMaterial = material(.darkGray, roughness: 0.85)
        let rampNode = SCNNode(geometry: ramp)
        rampNode.position = SCNVector3(0, 0.12, -5)
        rampNode.eulerAngles.x = -0.12
        rootNode.addChildNode(rampNode)
    }

    private func setupVehicle() {
        let paint = material(UIColor(red: 0.08, green: 0.32, blue: 0.82, alpha: 1), roughness: 0.24, metallic: 0.72)
        let glass = material(UIColor(red: 0.08, green: 0.12, blue: 0.16, alpha: 1), roughness: 0.12, metallic: 0.3)
        let shell = SCNBox(width: 1.75, height: 0.82, length: 3.45, chamferRadius: 0.16)
        shell.firstMaterial = paint
        let shellNode = SCNNode(geometry: shell)
        shellNode.position = SCNVector3(0, 0.94, 0)
        body.addChildNode(shellNode)

        let cabin = SCNBox(width: 1.48, height: 0.68, length: 1.72, chamferRadius: 0.18)
        cabin.firstMaterial = glass
        let cabinNode = SCNNode(geometry: cabin)
        cabinNode.position = SCNVector3(0, 1.62, 0.18)
        body.addChildNode(cabinNode)

        for x: Float in [-0.91, 0.91] {
            for z: Float in [-1.18, 1.18] {
                let tire = SCNTorus(ringRadius: 0.31, pipeRadius: 0.12)
                tire.firstMaterial = material(.black, roughness: 0.96)
                let wheel = SCNNode(geometry: tire)
                wheel.position = SCNVector3(x, 0.31, z)
                wheel.eulerAngles.y = .pi / 2
                body.addChildNode(wheel)
            }
        }
        rootNode.addChildNode(body)
    }

    private func setupDebug() {
        rootNode.addChildNode(debugRoot)
        nodeMarkers = physics.nodes.map { node in
            let sphere = SCNSphere(radius: 0.045)
            sphere.firstMaterial = material(.systemGreen, roughness: 0.5)
            let marker = SCNNode(geometry: sphere)
            marker.position = SCNVector3(node.position.x, node.position.y, node.position.z)
            debugRoot.addChildNode(marker)
            return marker
        }
        debugRoot.isHidden = true
    }

    func update(deltaTime: TimeInterval) {
        let dt = lastTime == 0 ? 1.0 / 60.0 : Float(min(max(deltaTime - lastTime, 0), 1.0 / 20.0))
        lastTime = deltaTime
        physics.step(frameDelta: dt, throttle: throttle, steering: steering)
        if let center = physics.nodes.first(where: { $0.group == .chassis }) {
            body.position = SCNVector3(center.position.x, 0, center.position.z)
        }
        for (i, marker) in nodeMarkers.enumerated() where i < physics.nodes.count {
            let p = physics.nodes[i].position
            marker.position = SCNVector3(p.x, p.y, p.z)
        }
        debugRoot.isHidden = !showNodes
    }

    func reset() {
        physics.reset()
        lastTime = 0
        throttle = 0
        steering = 0
        body.position = .zero
        for (i, marker) in nodeMarkers.enumerated() where i < physics.nodes.count {
            let p = physics.nodes[i].position
            marker.position = SCNVector3(p.x, p.y, p.z)
        }
    }

    func cycleCamera() {
        alternateCamera.toggle()
        cameraNode.position = alternateCamera ? SCNVector3(0, 7, 0.2) : SCNVector3(5, 4.2, 7)
        cameraNode.look(at: SCNVector3(0, 0.8, 0))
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
