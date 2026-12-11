import Foundation
import simd

enum SurfaceTag: UInt8 { case steel, rubber, glass }
enum PartGroup: Int, CaseIterable {
    case chassis, bumperFront, bumperRear, hood, doorLeft, doorRight, roof
    case wheelFL, wheelFR, wheelRL, wheelRR
}

struct PhysicsNode {
    var position: SIMD3<Float>
    var velocity: SIMD3<Float> = .zero
    var inverseMass: Float
    var surface: SurfaceTag
    var group: PartGroup
    var isWheelContact = false
}

struct PhysicsBeam {
    let a: Int
    let b: Int
    var restLength: Float
    let stiffness: Float
    let damping: Float
    let yieldStrain: Float
    let breakStrain: Float
    let group: PartGroup
    var broken = false
    var stress: Float = 0
}

final class VehiclePhysics {
    private(set) var nodes: [PhysicsNode]
    private(set) var beams: [PhysicsBeam]
    private let initialNodes: [PhysicsNode]
    private let initialBeams: [PhysicsBeam]
    private(set) var bentCentimeters: Float = 0
    private(set) var brokenCount = 0
    private(set) var impactEnergy: Float = 0
    private(set) var impactPulse: Float = 0
    private(set) var impactPosition = SIMD3<Float>.zero
    private(set) var impactSurface: SurfaceTag = .steel
    private(set) var detachedGroups: Set<PartGroup> = []
    var gravity = SIMD3<Float>(0, -9.81, 0)
    var groundHeight: Float = 0
    var substeps = 20
    private var forces: [SIMD3<Float>]
    private let fixedStep: Float = 1.0 / 60.0
    private let barrierMin = SIMD3<Float>(-2.1, 0, 4.05)
    private let barrierMax = SIMD3<Float>(2.1, 1.55, 4.45)

    init(nodes: [PhysicsNode], beams: [PhysicsBeam]) {
        self.nodes = nodes
        self.beams = beams
        self.initialNodes = nodes
        self.initialBeams = beams
        self.forces = Array(repeating: .zero, count: nodes.count)
    }

    func step(frameDelta: Float, throttle: Float, steering: Float, brake: Float = 0) {
        impactPulse = 0
        let frame = min(max(frameDelta, 0), 1.0 / 20.0)
        let count = max(1, min(substeps, 24))
        let dt = min(frame, fixedStep) / Float(count)
        guard dt > 0 else { return }

        for _ in 0..<count {
            forces = Array(repeating: .zero, count: nodes.count)
            for i in nodes.indices where nodes[i].inverseMass > 0 {
                forces[i] = gravity / nodes[i].inverseMass
            }

            // Rear-wheel drive, front steering response and mild aerodynamic drag.
            let drive = throttle * 1750
            for i in nodes.indices {
                let group = nodes[i].group
                if group == .wheelRL || group == .wheelRR {
                    forces[i].z += drive * 0.5
                }
                if group == .wheelFL || group == .wheelFR {
                    forces[i].x += steering * (group == .wheelFL ? -1 : 1) * 420
                }
                forces[i] -= nodes[i].velocity * 5.5
            }
            for i in nodes.indices where nodes[i].group == .chassis {
                forces[i].x += steering * 115
                let speed = simd_length(nodes[i].velocity)
                if speed > 0.01 && brake > 0 {
                    forces[i] -= nodes[i].velocity / speed * (min(max(brake, 0), 1) * 900)
                }
            }

            for index in beams.indices {
                if beams[index].broken { continue }
                let beam = beams[index]
                if detachedGroups.contains(beam.group) { continue }
                let delta = nodes[beam.b].position - nodes[beam.a].position
                let length = simd_length(delta)
                guard length > 0.0001 else { continue }
                let direction = delta / length
                let relativeSpeed = simd_dot(nodes[beam.b].velocity - nodes[beam.a].velocity, direction)
                let beamExtension = length - beam.restLength
                let force = direction * (beam.stiffness * beamExtension + beam.damping * relativeSpeed)
                forces[beam.a] += force
                forces[beam.b] -= force
                let strain = abs(beamExtension) / max(beam.restLength, 0.001)
                beams[index].stress = min(1, strain / max(beam.breakStrain, 0.001))
                if strain > beam.breakStrain {
                    beams[index].broken = true
                    brokenCount += 1
                    let groupTotal = beams.filter { $0.group == beam.group }.count
                    let groupBroken = beams.filter { $0.group == beam.group && $0.broken }.count
                    if groupTotal > 0 && groupBroken * 2 >= groupTotal {
                        detachedGroups.insert(beam.group)
                    }
                } else if strain > beam.yieldStrain {
                    let plasticStep = beamExtension * 0.012
                    beams[index].restLength += plasticStep
                    bentCentimeters += abs(plasticStep) * 100
                }
            }

            for i in nodes.indices where nodes[i].inverseMass > 0 {
                var node = nodes[i]
                node.velocity += forces[i] * node.inverseMass * dt
                node.velocity *= 0.999
                node.position += node.velocity * dt

                // Ground contact and tire grip.
                if node.position.y < groundHeight + (node.isWheelContact ? 0.12 : 0.035) {
                    node.position.y = groundHeight + (node.isWheelContact ? 0.12 : 0.035)
                    if node.velocity.y < 0 { node.velocity.y = 0 }
                    let grip: Float = node.isWheelContact ? 0.88 : 0.72
                    node.velocity.x *= grip
                    node.velocity.z *= grip
                }

                // Simple static AABB crash barrier contact with impact-energy estimate.
                if node.position.x > barrierMin.x && node.position.x < barrierMax.x &&
                   node.position.y > barrierMin.y && node.position.y < barrierMax.y &&
                   node.position.z > barrierMin.z && node.position.z < barrierMax.z {
                    let speed = simd_length(node.velocity)
                    impactEnergy += 0.5 * speed * speed / Float(max(1, nodes.count))
                    if speed > 1.5 {
                        impactPulse = max(impactPulse, min(speed / 18.0, 1.0))
                        impactPosition = node.position
                        impactSurface = node.surface
                    }
                    let frontPenetration = barrierMax.z - node.position.z
                    let backPenetration = node.position.z - barrierMin.z
                    if frontPenetration < backPenetration {
                        node.position.z = barrierMax.z
                    } else {
                        node.position.z = barrierMin.z
                    }
                    node.velocity.z *= -0.12
                    node.velocity.x *= 0.68
                    if speed > 2.0 { bentCentimeters += min(speed * 0.015, 0.4) }
                }
                nodes[i] = node
            }
        }
    }

    func detach(_ group: PartGroup) {
        guard group != .chassis else { return }
        detachedGroups.insert(group)
        for i in beams.indices where beams[i].group == group && !beams[i].broken {
            beams[i].broken = true
            brokenCount += 1
        }
    }

    func reset() {
        nodes = initialNodes
        beams = initialBeams
        forces = Array(repeating: .zero, count: nodes.count)
        bentCentimeters = 0
        brokenCount = 0
        impactEnergy = 0
        impactPulse = 0
        impactPosition = .zero
        impactSurface = .steel
        detachedGroups.removeAll()
    }
}
