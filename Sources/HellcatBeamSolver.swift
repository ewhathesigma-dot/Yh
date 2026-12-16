import Foundation
import simd

// MARK: - Surface & Break Group Types

enum NodeMaterialKind: UInt8 {
    case metal = 0
    case rubber = 1
    case glass = 2
}

enum BeamKind: UInt8 {
    case structural = 0
    case crumple = 1
    case suspension = 2
    case shear = 3
}

// MARK: - Core Physics Structs

struct SimNode {
    var position: SIMD3<Float>
    var prevPosition: SIMD3<Float>
    var restPosition: SIMD3<Float>
    var velocity: SIMD3<Float>
    var force: SIMD3<Float>
    var invMass: Float
    var radius: Float
    var material: NodeMaterialKind
    var isWheel: Bool
    var wheelIndex: Int8
}

struct SimBeam {
    var nodeA: Int32
    var nodeB: Int32
    var restLength: Float
    var originalRestLength: Float
    var stiffness: Float
    var damping: Float
    var yieldStrain: Float
    var deformRate: Float
    var maxPlasticRatio: Float
    var breakStrain: Float
    var breakGroup: String?
    var kind: BeamKind
    var isBroken: Bool = false
    var currentStrain: Float = 0
}

struct CrashTelemetry {
    var maxBentCm: Float = 0
    var brokenCount: Int = 0
    var peakImpactSpeed: Float = 0
}

// MARK: - High-Density Hellcat Soft-Body Solver

/// Standalone Challenger SRT Hellcat node-and-beam solver.
/// This is kept separate from VehiclePhysics until the SceneKit renderer and
/// vehicle-selection code are migrated to its node/beam data model.
final class HellcatBeamSolver {
    private(set) var nodes: [SimNode] = []
    private(set) var beams: [SimBeam] = []
    private(set) var telemetry = CrashTelemetry()
    /// Highest contact speed during the current rendered frame; separate from lifetime peak telemetry.
    private(set) var impactPulse: Float = 0

    // Flat SIMD scratch buffers reserved for future optimized solver passes.
    private var scratchPos: [SIMD3<Float>] = []
    private var scratchVel: [SIMD3<Float>] = []
    private var scratchForce: [SIMD3<Float>] = []

    private struct StaticCollisionBox {
        var center: SIMD3<Float>
        var halfExtents: SIMD3<Float>
    }
    private var staticCollisionBoxes: [StaticCollisionBox] = []

    /// Replaces the static level collision set. Coordinates are world-space AABBs.
    func setStaticCollisionBoxes(_ boxes: [(center: SIMD3<Float>, halfExtents: SIMD3<Float>)]) {
        staticCollisionBoxes = boxes.map {
            StaticCollisionBox(center: $0.center, halfExtents: simd_max($0.halfExtents, SIMD3<Float>(repeating: 0.01)))
        }
    }

    // Hellcat proportions in meters (Z forward = +Z, X right = +X, Y up = +Y).
    var gravity: SIMD3<Float> = SIMD3<Float>(0, -9.81, 0)
    var groundY: Float = 0
    var subSteps: Int = 20

    init() {
        buildHellcat(at: SIMD3<Float>(0, 0.38, 0))
    }

    func reset(at spawnOrigin: SIMD3<Float> = SIMD3<Float>(0, 0.38, 0), headingYaw: Float = 0) {
        buildHellcat(at: spawnOrigin, headingYaw: headingYaw)
        telemetry = CrashTelemetry()
        impactPulse = 0
    }

    /// Builds a cross-braced Hellcat lattice with 8-node perimeter stations,
    /// internal core nodes, crumple zones, a powertrain mass, and four wheels.
    func buildHellcat(at origin: SIMD3<Float>, headingYaw: Float = 0) {
        nodes.removeAll(keepingCapacity: true)
        beams.removeAll(keepingCapacity: true)

        let cosY = cos(headingYaw)
        let sinY = sin(headingYaw)

        func toWorld(_ local: SIMD3<Float>) -> SIMD3<Float> {
            let rx = local.x * cosY + local.z * sinY
            let rz = -local.x * sinY + local.z * cosY
            return origin + SIMD3<Float>(rx, local.y, rz)
        }

        @discardableResult
        func addNode(
            _ localPos: SIMD3<Float>,
            mass: Float,
            radius: Float = 0.06,
            material: NodeMaterialKind = .metal,
            isWheel: Bool = false,
            wheelIndex: Int8 = -1
        ) -> Int32 {
            let wp = toWorld(localPos)
            let invM: Float = mass > 0.0001 ? (1 / mass) : 0
            let node = SimNode(
                position: wp,
                prevPosition: wp,
                restPosition: wp,
                velocity: .zero,
                force: .zero,
                invMass: invM,
                radius: radius,
                material: material,
                isWheel: isWheel,
                wheelIndex: wheelIndex
            )
            nodes.append(node)
            return Int32(nodes.count - 1)
        }

        func addBeam(
            _ a: Int32,
            _ b: Int32,
            stiffness: Float = 42_000,
            damping: Float = 240,
            yieldStrain: Float = 0.045,
            deformRate: Float = 0.22,
            maxPlasticRatio: Float = 0.45,
            breakStrain: Float = 0.24,
            breakGroup: String? = nil,
            kind: BeamKind = .structural
        ) {
            guard a != b, a >= 0, b >= 0, Int(a) < nodes.count, Int(b) < nodes.count else { return }
            let len = simd_distance(nodes[Int(a)].position, nodes[Int(b)].position)
            guard len > 0.0001 else { return }
            beams.append(SimBeam(
                nodeA: a,
                nodeB: b,
                restLength: len,
                originalRestLength: len,
                stiffness: stiffness,
                damping: damping,
                yieldStrain: yieldStrain,
                deformRate: deformRate,
                maxPlasticRatio: maxPlasticRatio,
                breakStrain: breakStrain,
                breakGroup: breakGroup,
                kind: kind
            ))
        }

        func linkLoop(_ ring: [Int32], stiffness: Float, kind: BeamKind, breakGroup: String? = nil) {
            guard ring.count > 1 else { return }
            for i in 0..<ring.count {
                addBeam(ring[i], ring[(i + 1) % ring.count], stiffness: stiffness, breakGroup: breakGroup, kind: kind)
            }
        }

        func bridgeRings(
            _ r0: [Int32],
            _ r1: [Int32],
            stiffness: Float,
            diagonalStiffness: Float,
            yieldStrain: Float = 0.045,
            breakStrain: Float = 0.25,
            breakGroup: String? = nil,
            kind: BeamKind = .structural
        ) {
            let count = min(r0.count, r1.count)
            guard count > 1 else { return }
            for i in 0..<count {
                let next = (i + 1) % count
                addBeam(r0[i], r1[i], stiffness: stiffness, yieldStrain: yieldStrain, breakStrain: breakStrain, breakGroup: breakGroup, kind: kind)
                addBeam(r0[i], r1[next], stiffness: diagonalStiffness, yieldStrain: yieldStrain, breakStrain: breakStrain, breakGroup: breakGroup, kind: .shear)
                addBeam(r0[next], r1[i], stiffness: diagonalStiffness, yieldStrain: yieldStrain, breakStrain: breakStrain, breakGroup: breakGroup, kind: .shear)
            }
        }

        struct StationSpec {
            let z: Float
            let halfW: Float
            let yLow: Float
            let yMid: Float
            let yShoulder: Float
            let yTop: Float
            let topHalfW: Float
            let massPerNode: Float
            let breakGroup: String?
            let isCrumple: Bool
        }

        let stations: [StationSpec] = [
            StationSpec(z: -2.48, halfW: 0.90, yLow: 0.24, yMid: 0.56, yShoulder: 0.86, yTop: 0.92, topHalfW: 0.78, massPerNode: 5.5, breakGroup: "bumper_rear", isCrumple: true),
            StationSpec(z: -1.95, halfW: 0.95, yLow: 0.22, yMid: 0.58, yShoulder: 0.90, yTop: 0.96, topHalfW: 0.82, massPerNode: 9, breakGroup: nil, isCrumple: false),
            StationSpec(z: -1.35, halfW: 0.97, yLow: 0.20, yMid: 0.58, yShoulder: 0.92, yTop: 1.38, topHalfW: 0.64, massPerNode: 13, breakGroup: nil, isCrumple: false),
            StationSpec(z: -0.55, halfW: 0.97, yLow: 0.20, yMid: 0.58, yShoulder: 0.92, yTop: 1.44, topHalfW: 0.66, massPerNode: 14, breakGroup: nil, isCrumple: false),
            StationSpec(z: 0.35, halfW: 0.97, yLow: 0.20, yMid: 0.58, yShoulder: 0.92, yTop: 1.42, topHalfW: 0.66, massPerNode: 14, breakGroup: nil, isCrumple: false),
            StationSpec(z: 1.05, halfW: 0.96, yLow: 0.21, yMid: 0.58, yShoulder: 0.90, yTop: 1.02, topHalfW: 0.82, massPerNode: 15, breakGroup: nil, isCrumple: false),
            StationSpec(z: 1.78, halfW: 0.94, yLow: 0.23, yMid: 0.56, yShoulder: 0.86, yTop: 0.96, topHalfW: 0.78, massPerNode: 11, breakGroup: nil, isCrumple: true),
            StationSpec(z: 2.25, halfW: 0.91, yLow: 0.24, yMid: 0.54, yShoulder: 0.80, yTop: 0.86, topHalfW: 0.72, massPerNode: 6.5, breakGroup: "bumper_front", isCrumple: true),
            StationSpec(z: 2.52, halfW: 0.84, yLow: 0.22, yMid: 0.48, yShoulder: 0.70, yTop: 0.75, topHalfW: 0.64, massPerNode: 4.5, breakGroup: "bumper_front", isCrumple: true)
        ]

        var rings: [[Int32]] = []
        var innerCenters: [Int32] = []

        for station in stations {
            let ring: [Int32] = [
                addNode(SIMD3<Float>(-station.halfW, station.yLow, station.z), mass: station.massPerNode),
                addNode(SIMD3<Float>(-station.halfW, station.yMid, station.z), mass: station.massPerNode),
                addNode(SIMD3<Float>(-station.halfW * 0.96, station.yShoulder, station.z), mass: station.massPerNode),
                addNode(SIMD3<Float>(-station.topHalfW, station.yTop, station.z), mass: station.massPerNode * 0.85),
                addNode(SIMD3<Float>(station.topHalfW, station.yTop, station.z), mass: station.massPerNode * 0.85),
                addNode(SIMD3<Float>(station.halfW * 0.96, station.yShoulder, station.z), mass: station.massPerNode),
                addNode(SIMD3<Float>(station.halfW, station.yMid, station.z), mass: station.massPerNode),
                addNode(SIMD3<Float>(station.halfW, station.yLow, station.z), mass: station.massPerNode)
            ]
            rings.append(ring)

            let coreY = (station.yLow + station.yTop) * 0.5
            let core = addNode(SIMD3<Float>(0, coreY, station.z), mass: station.massPerNode * 1.4)
            innerCenters.append(core)

            let stiffness: Float = station.isCrumple ? 28_000 : 48_000
            let yieldLimit: Float = station.isCrumple ? 0.025 : 0.055
            let breakLimit: Float = station.isCrumple ? 0.18 : 0.30
            linkLoop(ring, stiffness: stiffness, kind: station.isCrumple ? .crumple : .structural, breakGroup: station.breakGroup)

            for i in 0..<ring.count {
                addBeam(core, ring[i], stiffness: stiffness * 0.85, yieldStrain: yieldLimit, breakStrain: breakLimit, breakGroup: station.breakGroup, kind: .shear)
                addBeam(ring[i], ring[(i + 1) % ring.count], stiffness: stiffness * 0.7, yieldStrain: yieldLimit, breakStrain: breakLimit, breakGroup: station.breakGroup, kind: .shear)
            }
        }

        for index in 0..<(rings.count - 1) {
            let a = stations[index]
            let b = stations[index + 1]
            let crumple = a.isCrumple || b.isCrumple
            let group = b.breakGroup ?? a.breakGroup
            bridgeRings(
                rings[index], rings[index + 1],
                stiffness: crumple ? 26_000 : 46_000,
                diagonalStiffness: crumple ? 19_000 : 34_000,
                yieldStrain: crumple ? 0.024 : 0.055,
                breakStrain: crumple ? 0.18 : 0.30,
                breakGroup: group,
                kind: crumple ? .crumple : .structural
            )
            addBeam(innerCenters[index], innerCenters[index + 1],
                    stiffness: crumple ? 30_000 : 52_000,
                    yieldStrain: crumple ? 0.03 : 0.06,
                    breakStrain: 0.32, breakGroup: group,
                    kind: crumple ? .crumple : .structural)
        }

        let hemiCore = addNode(SIMD3<Float>(0, 0.55, 1.45), mass: 165, radius: 0.25)
        for index in [4, 5, 6, 7] {
            for node in rings[index] {
                addBeam(hemiCore, node, stiffness: 55_000, yieldStrain: 0.06, breakStrain: 0.32)
            }
        }

        struct WheelSpec {
            let name: String
            let index: Int8
            let hubLocal: SIMD3<Float>
            let anchorStationIdx: Int
            let sideSign: Float
        }

        let wheelSpecs: [WheelSpec] = [
            WheelSpec(name: "wheel_FL", index: 0, hubLocal: SIMD3<Float>(-0.82, 0, 1.48), anchorStationIdx: 5, sideSign: -1),
            WheelSpec(name: "wheel_FR", index: 1, hubLocal: SIMD3<Float>(0.82, 0, 1.48), anchorStationIdx: 5, sideSign: 1),
            WheelSpec(name: "wheel_RL", index: 2, hubLocal: SIMD3<Float>(-0.82, 0, -1.47), anchorStationIdx: 2, sideSign: -1),
            WheelSpec(name: "wheel_RR", index: 3, hubLocal: SIMD3<Float>(0.82, 0, -1.47), anchorStationIdx: 2, sideSign: 1)
        ]

        let tireRadius: Float = 0.38
        let tireHalfWidth: Float = 0.14

        for wheel in wheelSpecs {
            let center = addNode(wheel.hubLocal, mass: 22, radius: tireRadius * 0.75, material: .rubber, isWheel: true, wheelIndex: wheel.index)
            var tireRing: [Int32] = []
            for k in 0..<8 {
                let angle = Float(k) / 8 * Float.pi * 2
                let point = wheel.hubLocal + SIMD3<Float>(0, sin(angle) * tireRadius, cos(angle) * tireRadius)
                let tireNode = addNode(point, mass: 3.2, radius: 0.07, material: .rubber, isWheel: true, wheelIndex: wheel.index)
                tireRing.append(tireNode)
                addBeam(center, tireNode, stiffness: 36_000, damping: 220, yieldStrain: 0.08, breakStrain: 0.35, breakGroup: wheel.name, kind: .suspension)
            }
            linkLoop(tireRing, stiffness: 40_000, kind: .suspension, breakGroup: wheel.name)

            let outerOffset = SIMD3<Float>(wheel.sideSign * tireHalfWidth, 0, 0)
            let outerHub = addNode(wheel.hubLocal + outerOffset, mass: 8, radius: 0.18, material: .metal, isWheel: true, wheelIndex: wheel.index)
            addBeam(center, outerHub, stiffness: 48_000, yieldStrain: 0.06, breakStrain: 0.28, breakGroup: wheel.name, kind: .suspension)
            for tireNode in tireRing {
                addBeam(outerHub, tireNode, stiffness: 30_000, yieldStrain: 0.08, breakStrain: 0.32, breakGroup: wheel.name, kind: .suspension)
            }

            let stationRing = rings[wheel.anchorStationIdx]
            let low = wheel.sideSign < 0 ? stationRing[0] : stationRing[7]
            let mid = wheel.sideSign < 0 ? stationRing[1] : stationRing[6]
            let top = wheel.sideSign < 0 ? stationRing[2] : stationRing[5]
            let core = innerCenters[wheel.anchorStationIdx]
            addBeam(center, low, stiffness: 34_000, damping: 420, yieldStrain: 0.05, breakStrain: 0.22, breakGroup: wheel.name, kind: .suspension)
            addBeam(center, mid, stiffness: 32_000, damping: 380, yieldStrain: 0.05, breakStrain: 0.22, breakGroup: wheel.name, kind: .suspension)
            addBeam(center, top, stiffness: 30_000, damping: 450, yieldStrain: 0.05, breakStrain: 0.20, breakGroup: wheel.name, kind: .suspension)
            addBeam(center, core, stiffness: 26_000, damping: 300, yieldStrain: 0.06, breakStrain: 0.22, breakGroup: wheel.name, kind: .shear)
        }

        let count = nodes.count
        scratchPos = Array(repeating: .zero, count: count)
        scratchVel = Array(repeating: .zero, count: count)
        scratchForce = Array(repeating: .zero, count: count)
    }

    // MARK: - Fixed Sub-Stepped Physics Tick

    func step(deltaTime dt: TimeInterval, throttle: Float = 0, brake: Float = 0, steering: Float = 0) {
        impactPulse = 0
        let clampedDt = Float(min(max(dt, 0), 1.0 / 20.0))
        guard clampedDt > 0, !nodes.isEmpty else { return }

        // Keep the solver in its intended stable 16–24 substep range.
        let steps = min(24, max(16, subSteps))
        let subDt = clampedDt / Float(steps)
        var frameMaxBentCm: Float = 0

        for _ in 0..<steps {
            clearForces()
            applyGravityAndDriveForces(throttle: throttle, brake: brake, steering: steering)
            solveBeams(subDt: subDt, frameMaxBentCm: &frameMaxBentCm)
            integrateNodes(subDt: subDt)
            solveGroundContacts(subDt: subDt)
            solveStaticBoxContacts(subDt: subDt)
        }

        telemetry.maxBentCm = max(telemetry.maxBentCm, frameMaxBentCm)
        telemetry.brokenCount = beams.reduce(into: 0) { if $1.isBroken { $0 += 1 } }
    }

    private func clearForces() {
        for index in nodes.indices { nodes[index].force = .zero }
    }

    private func applyGravityAndDriveForces(throttle: Float, brake: Float, steering: Float) {
        for index in nodes.indices {
            let inverseMass = nodes[index].invMass
            if inverseMass > 0 {
                nodes[index].force += gravity / inverseMass
            }
        }

        let driveAcceleration: Float = 14
        let brakeDeceleration: Float = 18
        for index in nodes.indices where nodes[index].isWheel && nodes[index].invMass > 0 {
            let mass = 1 / nodes[index].invMass
            let rear = nodes[index].wheelIndex == 2 || nodes[index].wheelIndex == 3
            if rear && abs(throttle) > 0.01 {
                nodes[index].force.z += throttle * driveAcceleration * mass
            }
            if brake > 0.01 {
                nodes[index].force.x -= nodes[index].velocity.x * brakeDeceleration * brake * mass * 0.25
                nodes[index].force.z -= nodes[index].velocity.z * brakeDeceleration * brake * mass * 0.25
            }
            if abs(steering) > 0.01 && !rear {
                nodes[index].force.x += steering * 5 * mass
            }
        }
    }

    private func solveBeams(subDt: Float, frameMaxBentCm: inout Float) {
        var groupsToSnap = Set<String>()

        for index in beams.indices {
            if beams[index].isBroken { continue }
            let a = Int(beams[index].nodeA)
            let b = Int(beams[index].nodeB)
            let delta = nodes[b].position - nodes[a].position
            let distance = simd_length(delta)
            guard distance > 0.00001 else { continue }

            let direction = delta / distance
            let restLength = max(0.01, beams[index].restLength)
            let stretch = distance - restLength
            let strain = abs(stretch) / restLength
            beams[index].currentStrain = strain

            let bentCm = abs(beams[index].restLength - beams[index].originalRestLength) * 100
            frameMaxBentCm = max(frameMaxBentCm, bentCm)

            if strain >= beams[index].breakStrain {
                beams[index].isBroken = true
                if let group = beams[index].breakGroup { groupsToSnap.insert(group) }
                continue
            }

            if strain >= beams[index].yieldStrain {
                let minimum = beams[index].originalRestLength * (1 - beams[index].maxPlasticRatio)
                let maximum = beams[index].originalRestLength * (1 + beams[index].maxPlasticRatio)
                // Plastic creep is time-based, not "per solver iteration".
                // This makes deformation behave consistently at 30/60/120 FPS
                // and prevents 20 substeps from applying the full creep 20 times.
                let creep = 1 - exp(-beams[index].deformRate * 60 * subDt)
                let updated = beams[index].restLength + stretch * creep
                beams[index].restLength = min(maximum, max(minimum, updated))
            }

            let relativeVelocity = simd_dot(nodes[b].velocity - nodes[a].velocity, direction)
            let spring = beams[index].stiffness * stretch
            let damper = beams[index].damping * relativeVelocity
            let force = direction * (spring + damper)

            if nodes[a].invMass > 0 { nodes[a].force += force }
            if nodes[b].invMass > 0 { nodes[b].force -= force }
        }

        if !groupsToSnap.isEmpty {
            for index in beams.indices {
                if !beams[index].isBroken,
                   let group = beams[index].breakGroup,
                   groupsToSnap.contains(group) {
                    beams[index].isBroken = true
                }
            }
        }
    }

    private func integrateNodes(subDt: Float) {
        let damping = exp(-0.35 * subDt)
        for index in nodes.indices where nodes[index].invMass > 0 {
            nodes[index].prevPosition = nodes[index].position
            let acceleration = nodes[index].force * nodes[index].invMass
            nodes[index].velocity = (nodes[index].velocity + acceleration * subDt) * damping
            nodes[index].position += nodes[index].velocity * subDt
        }
    }

    private func solveGroundContacts(subDt: Float) {
        for index in nodes.indices {
            let bottom = nodes[index].position.y - nodes[index].radius
            if bottom < groundY {
                nodes[index].position.y += groundY - bottom
                let restitution: Float
                let friction: Float
                switch nodes[index].material {
                case .rubber:
                    restitution = 0.25
                    friction = nodes[index].isWheel ? 0.85 : 0.65
                case .metal:
                    restitution = 0.08
                    friction = 0.45
                case .glass:
                    restitution = 0.12
                    friction = 0.30
                }

                if nodes[index].velocity.y < 0 {
                    let impactSpeed = -nodes[index].velocity.y
                    telemetry.peakImpactSpeed = max(telemetry.peakImpactSpeed, impactSpeed)
                    impactPulse = max(impactPulse, impactSpeed)
                    nodes[index].velocity.y = impactSpeed * restitution
                }

                // Apply rolling/sliding friction throughout contact, even while resting.
                let tangentialDecay = exp(-friction * 60 * subDt)
                nodes[index].velocity.x *= tangentialDecay
                nodes[index].velocity.z *= tangentialDecay
            }
        }
    }



    /// Sphere-vs-static-AABB contacts for every soft-body node. Static props never
    /// enter the beam graph, so chassis deformation and the existing substep solver remain intact.
    private func solveStaticBoxContacts(subDt: Float) {
        for box in staticCollisionBoxes {
            let minimum = box.center - box.halfExtents
            let maximum = box.center + box.halfExtents

            for index in nodes.indices where nodes[index].invMass > 0 {
                let position = nodes[index].position
                let closest = simd_min(simd_max(position, minimum), maximum)
                var separation = position - closest
                var distance = simd_length(separation)
                var normal: SIMD3<Float>

                if distance > 0.00001 {
                    guard distance < nodes[index].radius else { continue }
                    normal = separation / distance
                } else {
                    // Center is inside the box: eject through the nearest face.
                    let toFace = [
                        position.x - minimum.x, maximum.x - position.x,
                        position.y - minimum.y, maximum.y - position.y,
                        position.z - minimum.z, maximum.z - position.z
                    ]
                    guard let face = toFace.indices.min(by: { toFace[$0] < toFace[$1] }) else { continue }
                    switch face {
                    case 0: normal = SIMD3<Float>(-1, 0, 0)
                    case 1: normal = SIMD3<Float>(1, 0, 0)
                    case 2: normal = SIMD3<Float>(0, -1, 0)
                    case 3: normal = SIMD3<Float>(0, 1, 0)
                    case 4: normal = SIMD3<Float>(0, 0, -1)
                    default: normal = SIMD3<Float>(0, 0, 1)
                    }
                    distance = -toFace[face]
                }

                let penetration = nodes[index].radius - distance
                guard penetration > 0 else { continue }
                nodes[index].position += normal * penetration

                let normalSpeed = simd_dot(nodes[index].velocity, normal)
                if normalSpeed < 0 {
                    let impactSpeed = -normalSpeed
                    telemetry.peakImpactSpeed = max(telemetry.peakImpactSpeed, impactSpeed)
                    impactPulse = max(impactPulse, impactSpeed)
                    let restitution: Float = nodes[index].material == .rubber ? 0.18 : 0.06
                    nodes[index].velocity -= normal * ((1 + restitution) * normalSpeed)
                    let tangent = nodes[index].velocity - normal * simd_dot(nodes[index].velocity, normal)
                    nodes[index].velocity -= tangent * min(0.16, 2.4 * subDt)
                }
            }
        }
    }

    // Internal append operations used by the optional cabin attachment.
    // Existing chassis nodes and beams are left untouched.
    func appendNodeDirect(_ node: SimNode) -> Int32 {
        nodes.append(node)
        scratchPos.append(.zero)
        scratchVel.append(.zero)
        scratchForce.append(.zero)
        return Int32(nodes.count - 1)
    }

    func appendBeamDirect(
        _ a: Int32, _ b: Int32,
        stiffness: Float, damping: Float,
        yieldStrain: Float, breakStrain: Float
    ) {
        guard a >= 0, b >= 0, a != b,
              Int(a) < nodes.count, Int(b) < nodes.count else { return }
        let length = simd_distance(nodes[Int(a)].position, nodes[Int(b)].position)
        guard length > 0.0001 else { return }
        beams.append(SimBeam(
            nodeA: a, nodeB: b,
            restLength: length, originalRestLength: length,
            stiffness: stiffness, damping: damping,
            yieldStrain: yieldStrain, deformRate: 0.22,
            maxPlasticRatio: 0.45, breakStrain: breakStrain,
            breakGroup: "interior", kind: .structural
        ))
    }
