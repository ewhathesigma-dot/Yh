import Foundation
import simd

enum VehicleBuilder {
    static func makeSedan() -> VehiclePhysics {
        var nodes: [PhysicsNode] = []
        var beams: [PhysicsBeam] = []
        var grid = Array(repeating: 0, count: 5 * 3 * 4)

        func gridIndex(_ x: Int, _ y: Int, _ z: Int) -> Int { (z * 3 + y) * 5 + x }
        func addNode(_ p: SIMD3<Float>, group: PartGroup = .chassis, wheel: Bool = false) -> Int {
            let i = nodes.count
            nodes.append(PhysicsNode(position: p, inverseMass: 1.0 / 18.0, surface: wheel ? .rubber : .steel, group: group, isWheelContact: wheel))
            return i
        }
        func addBeam(_ a: Int, _ b: Int, _ group: PartGroup = .chassis, stiffness: Float = 42000) {
            let length = simd_length(nodes[b].position - nodes[a].position)
            beams.append(PhysicsBeam(a: a, b: b, restLength: length, stiffness: stiffness, damping: 190, yieldStrain: 0.075, breakStrain: 0.32, group: group))
        }

        // Five longitudinal stations, three height bands, five points across the body.
        for z in 0..<4 {
            for y in 0..<3 {
                for x in 0..<5 {
                    let px = Float(x - 2) * 0.43
                    let py = 0.48 + Float(y) * 0.48
                    let pz = Float(z) * 1.05 - 1.58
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

        // Four wheel hubs and compliant suspension links.
        let wheelPositions: [(SIMD3<Float>, PartGroup)] = [
            (SIMD3(-0.88,0.28,-1.18), .wheelFL), (SIMD3(0.88,0.28,-1.18), .wheelFR),
            (SIMD3(-0.88,0.28,1.18), .wheelRL), (SIMD3(0.88,0.28,1.18), .wheelRR)
        ]
        for (position, group) in wheelPositions {
            let hub = addNode(position, group: group, wheel: true)
            let nearest = nodes.indices.filter { nodes[$0].group == .chassis }.min {
                simd_distance(nodes[$0].position, position) < simd_distance(nodes[$1].position, position)
            }
            if let nearest { addBeam(nearest, hub, group, stiffness: 14500) }
        }

        // Bumper attachment beams form independent break groups.
        for z in [0, 3] {
            let group: PartGroup = z == 0 ? .bumperFront : .bumperRear
            let pz: Float = z == 0 ? -1.92 : 1.92
            let left = addNode(SIMD3(-0.9,0.55,pz), group: group)
            let right = addNode(SIMD3(0.9,0.55,pz), group: group)
            let center = addNode(SIMD3(0,0.62,pz), group: group)
            for x in 0..<5 { addBeam(grid[gridIndex(x,0,z)], center, group, stiffness: 22000) }
            addBeam(left, center, group, stiffness: 22000)
            addBeam(center, right, group, stiffness: 22000)
        }

        return VehiclePhysics(nodes: nodes, beams: beams)
    }
}
