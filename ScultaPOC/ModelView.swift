import SceneKit
import simd
import SwiftUI

/// Builds a SceneKit scene around an STLMesh and frames it with a camera.
final class ModelScene {
    let scene = SCNScene()
    let camera = SCNNode()
    let triangleCount: Int
    let size: SIMD3<Float>

    init(mesh: STLMesh) {
        triangleCount = mesh.triangleCount
        size = mesh.boundsMax - mesh.boundsMin

        let center = (mesh.boundsMin + mesh.boundsMax) / 2
        let radius = max(simd_length(size) / 2, 1e-6)

        // Sculta is Z-up; SceneKit is Y-up → rotate the whole model −90° about X.
        let meshNode = SCNNode(geometry: mesh.makeGeometry())
        meshNode.position = SCNVector3(-center.x, -center.y, -center.z)
        let pivot = SCNNode()
        pivot.eulerAngles.x = -Float.pi / 2
        pivot.addChildNode(meshNode)
        scene.rootNode.addChildNode(pivot)

        let cam = SCNCamera()
        cam.fieldOfView = 45
        cam.zNear = Double(radius) * 0.01
        cam.zFar = Double(radius) * 30
        camera.camera = cam
        let dir = simd_normalize(SIMD3<Float>(1, 0.8, 1.2)) * radius * 2.8
        camera.position = SCNVector3(dir.x, dir.y, dir.z)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)

        scene.background.contents = UIColor.secondarySystemBackground
    }
}

struct ModelView: View {
    let model: ModelScene

    var body: some View {
        // SceneView is iOS 14+. Apple has put SceneKit into maintenance mode (iOS 26+);
        // fine for a POC, consider RealityKit for production.
        SceneView(
            scene: model.scene,
            pointOfView: model.camera,
            options: [.allowsCameraControl, .autoenablesDefaultLighting]
        )
    }
}
