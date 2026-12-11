# Yh — BeamNG-inspired iOS vehicle deformation prototype

A native SwiftUI + SceneKit starter for an interactive vehicle crash/deformation sandbox. The project uses a custom SIMD node-and-beam solver; SceneKit is presentation-only.

## Open and run
1. Install XcodeGen (for example, with Homebrew: `brew install xcodegen`).
2. From this directory run `xcodegen generate`.
3. Open `Yh.xcodeproj`, select an iPhone simulator/device, and run.

Target: iOS 17+, Swift 5.9. The initial scene is landscape-oriented and tuned for an iPhone-class device.

## Included
- Flat Swift arrays of `SIMD3<Float>` positions/velocities and beam data.
- 20 fixed physics substeps per rendered update, spring/damper beams, ground contact, plastic rest-length change, and breakable component groups.
- A cross-braced body lattice with cabin, front/rear rails, wheel/suspension nodes and detachable bumper/hood/door/roof groups.
- SceneKit debug nodes and beam stress coloring, driving controls, reset, camera toggle, and a simple test arena.

## Prototype limitations
This is a runnable foundation, not a validated vehicle dynamics package or production BeamNG equivalent. The initial flexbody is a lightweight set of SceneKit panels driven by physics node groups; it is not a high-resolution vertex skin. Tire friction, steering geometry, collision broadphase, energy accounting, and calibrated material/beam data need iterative tuning and device profiling. No claim of a verified 60 FPS budget is made until profiled on hardware.
