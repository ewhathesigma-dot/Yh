import Foundation
import simd

enum VehicleModel: CaseIterable {
    case sportSedan
    case bmwM3

    var title: String {
        switch self {
        case .sportSedan: return "SPORT SEDAN"
        case .bmwM3: return "BMW M3-INSPIRED"
        }
    }

    var halfWidth: Float { self == .bmwM3 ? 0.91 : 0.86 }
    var lengthScale: Float { self == .bmwM3 ? 1.0 : 0.96 }
}

enum VehicleBuilder {
    static func make(_ model: VehicleModel) -> VehiclePhysics {
        var nodes: [PhysicsNode] = []
        var beams: [PhysicsBeam] = []
        var grid = Array(repeating: 0, count: 5 * 3 * 4)
        let halfWidth = model.halfWidth
        let lengthScale = model.lengthScale

        func gridIndex(_ x: Int, _ y: Int, _ z: Int) -> Int { (z * 3 + y) * 5 + x }
        func addNode(_ p: SIMD3<Float>, group: PartGroup = .chassis, wheel: Bool = false) -> Int {
            let i = nodes.count
            nodes.append(PhysicsNode(position: p, inverseMass: 1.0 / 18.0, surface: wheel ? .rubber : .steel, group: group, isWheelContact: wheel))
            return i
        }
        func addBeam(_ a: Int, _ b: Int, _ group: PartGroup? = nil, stiffness: Float = 42000) {
            let length = simd_length(nodes[b].position - nodes[a].position)
            let inferredGroup = nodes[a].group == nodes[b].group ? nodes[a].group : .chassis
            beams.append(PhysicsBeam(a: a, b: b, restLength: length, stiffness: stiffness, damping: 190, yieldStrain: 0.075, breakStrain: 0.30, group: group ?? inferredGroup))
        }

        // A cross-braced 5 x 3 x 4 body lattice. First 60 nodes form the flexbody surface.
        for z in 0..<4 {
            for y in 0..<3 {
                for x in 0..<5 {
                    let px = Float(x - 2) * (halfWidth / 2)
                    let py = 0.48 + Float(y) * 0.48
                    let pz = (Float(z) * 1.05 - 1.58) * lengthScale
                    let group: PartGroup = y == 2 ? .roof : (z == 0 ? .hood : .chassis)
                    grid[gridIndex(x,y,z)] = addNode(SIMD3(px, py, pz), group: group)
                }
            }
        }

        for z in 0..<4 {
            for y in 0..<3 {
                for x in 0..<5 {
                    let a = grid[gridIndex(x,y,z)]
                    if x < 4 { addBeam(a, grid[gridIndex(x+1,y,z)]) }
                    if y < 2 { addBeam(a, grid[gridIndex(x,y+1,z)]) }
                    if z < 3 { addBeam(a, grid[gridIndex(x,y,z+1)]) }
                    if x < 4 && y < 2 { addBeam(a, grid[gridIndex(x+1,y+1,z)]) }
                    if x < 4 && z < 3 { addBeam(a, grid[gridIndex(x+1,y,z+1)]) }
                    if y < 2 && z < 3 { addBeam(a, grid[gridIndex(x,y+1,z+1)]) }
                }
            }
        }

        let wheelZ = 1.18 * lengthScale
        let wheelX = halfWidth + 0.02
        let wheelPositions: [(SIMD3<Float>, PartGroup)] = [
            (SIMD3(-wheelX,0.28,-wheelZ), .wheelFL), (SIMD3(wheelX,0.28,-wheelZ), .wheelFR),
            (SIMD3(-wheelX,0.28,wheelZ), .wheelRL), (SIMD3(wheelX,0.28,wheelZ), .wheelRR)
        ]
        for (position, group) in wheelPositions {
            let hub = addNode(position, group: group, wheel: true)
            let nearest = nodes.indices.filter { nodes[$0].group == .chassis }.min {
                simd_distance(nodes[$0].position, position) < simd_distance(nodes[$1].position, position)
            }
            if let nearest { addBeam(nearest, hub, group, stiffness: 14500) }
        }

        for z in [0, 3] {
            let group: PartGroup = z == 0 ? .bumperFront : .bumperRear
            let pz: Float = (z == 0 ? -1.92 : 1.92) * lengthScale
            let left = addNode(SIMD3(-halfWidth,0.55,pz), group: group)
            let right = addNode(SIMD3(halfWidth,0.55,pz), group: group)
            let center = addNode(SIMD3(0,0.62,pz), group: group)
            for x in 0..<5 { addBeam(grid[gridIndex(x,0,z)], center, group, stiffness: 22000) }
            addBeam(left, center, group, stiffness: 22000)
            addBeam(center, right, group, stiffness: 22000)
        }

        // Separate door substructures: their own nodes and attachment beams let them break away.
        for (group, side) in [(PartGroup.doorLeft, -1.0 as Float), (.doorRight, 1.0)] {
            let x = side * (halfWidth + 0.035)
            let doorPoints = [
                SIMD3<Float>(x, 0.62, -0.38 * lengthScale),
                SIMD3<Float>(x, 1.18, -0.38 * lengthScale),
                SIMD3<Float>(x, 0.62, 0.58 * lengthScale),
                SIMD3<Float>(x, 1.18, 0.58 * lengthScale)
            ]
            let ids = doorPoints.map { addNode($0, group: group) }
            addBeam(ids[0], ids[1], group, stiffness: 18000)
            addBeam(ids[1], ids[3], group, stiffness: 18000)
            addBeam(ids[3], ids[2], group, stiffness: 18000)
            addBeam(ids[2], ids[0], group, stiffness: 18000)
            addBeam(ids[0], ids[3], group, stiffness: 15000)
            for (id, point) in zip(ids, doorPoints) {
                if let anchor = nodes.indices.filter({ nodes[$0].group == .chassis }).min(by: {
                    simd_distance(nodes[$0].position, point) < simd_distance(nodes[$1].position, point)
                }) {
                    addBeam(id, anchor, group, stiffness: 18500)
                }
            }
        }
        return VehiclePhysics(nodes: nodes, beams: beams)
    }
}
