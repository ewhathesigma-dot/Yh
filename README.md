# Yh Crash Lab — iOS vehicle crash prototype

A native SwiftUI + SceneKit vehicle deformation sandbox with a custom SIMD node-and-beam solver.

## Open and run
1. On a Mac with Xcode installed, install XcodeGen: `brew install xcodegen`.
2. In this folder run `xcodegen generate`.
3. Open `Yh.xcodeproj`, select an iPhone simulator/device, and run.

Target: iOS 17+, Swift 5.9. Landscape layout.

## Included in this iteration
- Cross-braced SIMD node/beam body with 20 physics substeps.
- A deformable SceneKit body mesh whose vertices follow physics nodes.
- Plastic beam deformation, break thresholds, live beam stress colors, and node debugging.
- Simple ground/tire grip, rear-wheel drive input, steering response, and reverse.
- A fixed crash-barrier AABB contact model with a basic impact-energy counter.
- Reset restores the original node and beam state; front/rear bumper groups can break away when enough attachment beams fail.
- A BMW M3-inspired selectable car model with twin-kidney-style grille and paired headlights, plus a generic sport sedan. No BMW logo or official assets are included.
- Camera toggle, driving sliders, and a simple test arena.

## Important prototype limits
This is an experimental foundation, not a finished BeamNG-equivalent simulator. Collision is a simple barrier contact test, not a full broadphase/narrowphase solver. Suspension geometry, full tire-force modeling, detailed door/hood/roof detachment, glass breakage, smoke/sparks, and material calibration still need work. The flexbody is a low-resolution mesh driven by a small lattice, not a detailed production vehicle skin. It has not been built in Xcode or profiled on an iPhone in this update.
