# Yh Crash Lab — native iOS vehicle deformation prototype

SwiftUI + SceneKit renderer with a custom SIMD node-and-beam vehicle solver.

## Run
1. On a Mac with Xcode installed, install XcodeGen: `brew install xcodegen`.
2. From this folder run `xcodegen generate`.
3. Open `Yh.xcodeproj`, choose an iPhone simulator/device, and run.

Target: iOS 17+, Swift 5.9, landscape orientation.

## Current features
- Existing 20-substep SIMD node/beam solver with plastic beam rest-length changes and break thresholds.
- Breakable bumper, door, hood, roof and wheel groups; simple visual panels hide when a group detaches.
- Deformed flexbody vertices with recomputed vertex normals.
- PBR paint, matte trim, glass, rubber, metallic rims, asphalt and obstacle materials.
- Daylight gradient, image-based lighting environment, directional shadow light, ambient fill and distance fog.
- High/Low graphics presets for shadows, lighting and particle detail.
- Barrier impact signals, throttled sparks for steel impacts, dust puffs, wheel-spin/braking dust, camera shake and UIKit impact haptics.
- Landscape controls for steering, throttle/reverse, brake, reset, camera, graphics quality and node/beam stress debug.
- BMW M3-inspired selectable vehicle and a generic sport sedan.

## Prototype limits
This is not yet a BeamNG-equivalent simulator. Collision is still a simple static barrier AABB, not a general vehicle-to-vehicle or mesh collision solver. Suspension and tire forces are simplified; glass breakage, detailed independent panel mesh deformation, full smoke/spark art direction, and broadphase collision are future work. The renderer rebuilds the small flexbody geometry each frame, so profile on a real iPhone before increasing lattice density. This update has not been built in Xcode or tested on an iPhone.
