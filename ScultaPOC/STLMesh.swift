import SceneKit
import simd

/// Minimal binary-STL reader → flat-shaded SceneKit geometry.
/// (Sculta's `exportBytes("stl")` emits binary STL; verified against the 0.4.x WASM build.)
struct STLMesh {
    let positions: [SIMD3<Float>]   // 3 per triangle
    let normals: [SIMD3<Float>]     // recomputed from winding, 3 per triangle
    let boundsMin: SIMD3<Float>
    let boundsMax: SIMD3<Float>

    var triangleCount: Int { positions.count / 3 }

    enum ParseError: LocalizedError {
        case tooShort, truncated, empty
        var errorDescription: String? {
            switch self {
            case .tooShort:  return "STL data too short."
            case .truncated: return "STL data is truncated (expected binary STL)."
            case .empty:     return "STL contains no triangles."
            }
        }
    }

    init(binarySTL input: Data) throws {
        let data = Data(input)                       // normalise indices to start at 0
        guard data.count >= 84 else { throw ParseError.tooShort }

        var pos: [SIMD3<Float>] = []
        var nor: [SIMD3<Float>] = []
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var triCount = 0

        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Void in
            triCount = Int(raw.loadUnaligned(fromByteOffset: 80, as: UInt32.self))
            guard data.count >= 84 + triCount * 50 else { throw ParseError.truncated }
            pos.reserveCapacity(triCount * 3)
            nor.reserveCapacity(triCount * 3)

            func vertex(_ offset: Int) -> SIMD3<Float> {
                SIMD3(raw.loadUnaligned(fromByteOffset: offset, as: Float.self),
                      raw.loadUnaligned(fromByteOffset: offset + 4, as: Float.self),
                      raw.loadUnaligned(fromByteOffset: offset + 8, as: Float.self))
            }

            for i in 0..<triCount {
                let base = 84 + i * 50 + 12          // skip the 12-byte stored normal
                let a = vertex(base), b = vertex(base + 12), c = vertex(base + 24)

                var n = simd_cross(b - a, c - a)
                let len = simd_length(n)
                n = len > 1e-12 ? n / len : SIMD3<Float>(0, 0, 1)

                pos.append(contentsOf: [a, b, c])
                nor.append(contentsOf: [n, n, n])
                lo = simd_min(lo, simd_min(a, simd_min(b, c)))
                hi = simd_max(hi, simd_max(a, simd_max(b, c)))
            }
        }

        guard triCount > 0 else { throw ParseError.empty }
        positions = pos; normals = nor; boundsMin = lo; boundsMax = hi
    }

    func makeGeometry() -> SCNGeometry {
        let vertexSource = SCNGeometrySource(vertices: positions.map { SCNVector3($0.x, $0.y, $0.z) })
        let normalSource = SCNGeometrySource(normals: normals.map { SCNVector3($0.x, $0.y, $0.z) })
        let indices = Array(0..<UInt32(positions.count))
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)

        let geometry = SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.diffuse.contents = UIColor(red: 0.55, green: 0.68, blue: 0.85, alpha: 1)
        material.specular.contents = UIColor(white: 0.85, alpha: 1)
        material.isDoubleSided = true
        geometry.materials = [material]
        return geometry
    }
}
