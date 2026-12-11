import Foundation
import UIKit
import SceneKit
import simd

struct HellcatInteriorHandles {
    var dashLeftNode:Int32 = -1, dashCenterNode:Int32 = -1, dashRightNode:Int32 = -1
    var steeringWheelNode:Int32 = -1, consoleFrontNode:Int32 = -1, consoleRearNode:Int32 = -1
    var driverSeatBaseNode:Int32 = -1, driverSeatHeadNode:Int32 = -1
    var passengerSeatBaseNode:Int32 = -1, passengerSeatHeadNode:Int32 = -1
}

extension HellcatBeamSolver {
    func attachHellcatInterior(at origin:SIMD3<Float>, headingYaw:Float = 0)->HellcatInteriorHandles {
        guard nodes.count >= 81 else { return HellcatInteriorHandles() }
        let c=cos(headingYaw), s=sin(headingYaw)
        func world(_ p:SIMD3<Float>)->SIMD3<Float> { origin + SIMD3(p.x*c+p.z*s,p.y,-p.x*s+p.z*c) }
        func ring(_ station:Int,_ slot:Int)->Int32 { Int32(station*9+slot) }
        func core(_ station:Int)->Int32 { Int32(station*9+8) }
        func add(_ p:SIMD3<Float>,_ mass:Float)->Int32 {
            let w=world(p)
            return appendNodeDirect(SimNode(position:w,prevPosition:w,restPosition:w,velocity:.zero,force:.zero,
                invMass:1/max(0.5,mass),radius:0.05,material:.metal,isWheel:false,wheelIndex:-1))
        }
        func link(_ a:Int32,_ b:Int32,_ k:Float=26000,_ y:Float=0.04,_ br:Float=0.26) {
            appendBeamDirect(a,b,stiffness:k,damping:190,yieldStrain:y,breakStrain:br)
        }
        let dl=add(SIMD3(-0.62,0.84,0.72),4.5), dc=add(SIMD3(0,0.84,0.74),5)
        let dr=add(SIMD3(0.62,0.84,0.72),4.5), sw=add(SIMD3(-0.42,0.82,0.46),3)
        link(dl,dc,32000); link(dc,dr,32000)
        link(dl,ring(4,2),28000); link(dl,ring(5,2),30000)
        link(dr,ring(4,5),28000); link(dr,ring(5,5),30000)
        link(dc,core(5),30000); link(dc,core(4),26000)
        link(sw,dl); link(sw,dc); link(sw,ring(5,1),24000)
        let cf=add(SIMD3(0,0.54,0.48),4), cr=add(SIMD3(0,0.56,-0.42),4)
        link(cf,cr,30000); link(cf,dc); link(cf,ring(4,0),24000); link(cf,ring(4,7),24000)
        link(cr,ring(3,0),24000); link(cr,ring(3,7),24000)
        let db=add(SIMD3(-0.44,0.42,-0.10),8.5), dh=add(SIMD3(-0.44,1.06,-0.34),4.5)
        let pb=add(SIMD3(0.44,0.42,-0.10),8.5), ph=add(SIMD3(0.44,1.06,-0.34),4.5)
        for (base,head,side) in [(db,dh,-1),(pb,ph,1)] {
            link(base,head,28000,0.045); link(base,ring(3,side < 0 ? 0:7),28000,0.05)
            link(base,ring(4,side < 0 ? 0:7),28000,0.05); link(base,cr,24000,0.05)
            link(head,ring(3,side < 0 ? 2:5),18000); link(head,cr,18000)
        }
        return HellcatInteriorHandles(dashLeftNode:dl,dashCenterNode:dc,dashRightNode:dr,
            steeringWheelNode:sw,consoleFrontNode:cf,consoleRearNode:cr,
            driverSeatBaseNode:db,driverSeatHeadNode:dh,passengerSeatBaseNode:pb,passengerSeatHeadNode:ph)
    }
}

final class HellcatInteriorVisuals {
    let rootNode=SCNNode()
    private let dash=SCNNode(), wheel=SCNNode(), console=SCNNode(), driver=SCNNode(), passenger=SCNNode()
    init() {
        func mat(_ color:UIColor,_ metal:CGFloat=0.05,_ rough:CGFloat=0.6)->SCNMaterial {
            let m=SCNMaterial(); m.lightingModel = .physicallyBased
            m.diffuse.contents=color; m.metalness.contents=metal; m.roughness.contents=rough; return m
        }
        let leather=mat(UIColor(white:0.08,alpha:1)), carbon=mat(UIColor(white:0.16,alpha:1),0.82,0.24)
        let d=SCNBox(width:1.54,height:0.22,length:0.36,chamferRadius:0.04); d.firstMaterial=leather; dash.geometry=d
        let rim=SCNTorus(ringRadius:0.175,pipeRadius:0.021); rim.firstMaterial=leather
        let r=SCNNode(geometry:rim); r.eulerAngles.x = .pi*0.42; wheel.addChildNode(r)
        let co=SCNBox(width:0.28,height:0.24,length:0.96,chamferRadius:0.03); co.firstMaterial=carbon; console.geometry=co
        for seat in [driver,passenger] {
            let cushion=SCNBox(width:0.46,height:0.12,length:0.48,chamferRadius:0.04); cushion.firstMaterial=leather
            seat.addChildNode(SCNNode(geometry:cushion))
            let back=SCNBox(width:0.44,height:0.58,length:0.13,chamferRadius:0.04); back.firstMaterial=leather
            let b=SCNNode(geometry:back); b.position=SCNVector3(0,0.30,-0.20); b.eulerAngles.x = -0.22; seat.addChildNode(b)
        }
        [dash,wheel,console,driver,passenger].forEach{rootNode.addChildNode($0)}
    }
    func sync(with solver:HellcatBeamSolver,handles:HellcatInteriorHandles,steeringInput:Float) {
        let n=solver.nodes
        let ids=[handles.dashLeftNode,handles.dashCenterNode,handles.dashRightNode,handles.steeringWheelNode,
                 handles.consoleFrontNode,handles.consoleRearNode,handles.driverSeatBaseNode,handles.driverSeatHeadNode,
                 handles.passengerSeatBaseNode,handles.passengerSeatHeadNode]
        guard ids.allSatisfy({$0 >= 0 && Int($0)<n.count}) else{return}
        let l=n[Int(handles.dashLeftNode)].position, c=n[Int(handles.dashCenterNode)].position
        let rr=n[Int(handles.dashRightNode)].position
        dash.simdPosition=c
        let span=rr-l
        if simd_length(span)>0.01 { dash.simdOrientation=simd_quatf(from:SIMD3<Float>(1,0,0),to:simd_normalize(span)) }
        wheel.simdPosition=n[Int(handles.steeringWheelNode)].position; wheel.eulerAngles.z = -steeringInput*1.4
        let f=n[Int(handles.consoleFrontNode)].position, b=n[Int(handles.consoleRearNode)].position
        console.simdPosition=(f+b)*0.5
        let axis=f-b
        if simd_length(axis)>0.01 { console.simdOrientation=simd_quatf(from:SIMD3<Float>(0,0,1),to:simd_normalize(axis)) }
        seat(driver,n[Int(handles.driverSeatBaseNode)].position,n[Int(handles.driverSeatHeadNode)].position)
        seat(passenger,n[Int(handles.passengerSeatBaseNode)].position,n[Int(handles.passengerSeatHeadNode)].position)
    }
    private func seat(_ node:SCNNode,_ base:SIMD3<Float>,_ head:SIMD3<Float>) {
        node.simdPosition=base; let up=head-base
        if simd_length(up)>0.05 { node.simdOrientation=simd_quatf(from:SIMD3<Float>(0,1,0),to:simd_normalize(up)) }
    }
}
