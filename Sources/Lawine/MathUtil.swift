import simd
import Foundation

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>
typealias M4 = simd_float4x4
typealias Quat = simd_quatf

let UP = V3(0, 1, 0)

func clamp(_ x: Float, _ a: Float, _ b: Float) -> Float { min(max(x, a), b) }
func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
}
func damp(_ rate: Float, _ dt: Float) -> Float { 1 - exp(-rate * dt) }
func wrapAngle(_ a: Float) -> Float { atan2(sin(a), cos(a)) }
func safeNorm(_ v: V3, _ fallback: V3) -> V3 {
    let l = simd_length(v); return l > 1e-5 ? v / l : fallback
}
/// Gier-Winkel: 0 = talwärts (-z), positiv = nach rechts (+x)
func yawDir(_ y: Float) -> V3 { V3(sin(y), 0, -cos(y)) }
func yawOf(_ v: V3) -> Float { atan2(v.x, -v.z) }

func translation(_ t: V3) -> M4 { var m = matrix_identity_float4x4; m.columns.3 = V4(t, 1); return m }
func scaling(_ s: V3) -> M4 { M4(diagonal: V4(s, 1)) }
func trs(_ t: V3, _ q: Quat, _ s: V3) -> M4 { translation(t) * M4(q) * scaling(s) }

/// Orientierung mit lokal -z = vorwärts, +y = oben
func basisQuat(forward: V3, up: V3) -> Quat {
    let u = safeNorm(up, UP)
    let r = safeNorm(simd_cross(forward, u), V3(1, 0, 0))
    let f = simd_cross(u, r)
    return simd_normalize(Quat(simd_float3x3(columns: (r, u, -f))))
}
func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> M4 {
    let y = 1 / tan(fovY / 2), z = far / (near - far)
    return M4(columns: (V4(y / aspect, 0, 0, 0), V4(0, y, 0, 0), V4(0, 0, z, -1), V4(0, 0, z * near, 0)))
}
func ortho(_ r: Float, near: Float, far: Float) -> M4 {
    M4(columns: (V4(1 / r, 0, 0, 0), V4(0, 1 / r, 0, 0), V4(0, 0, 1 / (near - far), 0), V4(0, 0, near / (near - far), 1)))
}
func lookAt(eye: V3, target: V3, up: V3) -> M4 {
    let f = simd_normalize(target - eye), r = simd_normalize(simd_cross(f, up)), u = simd_cross(r, f)
    return M4(columns: (V4(r.x, u.x, -f.x, 0), V4(r.y, u.y, -f.y, 0), V4(r.z, u.z, -f.z, 0),
                        V4(-simd_dot(r, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)))
}

struct RNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed }
    mutating func next() -> Float {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Float((s >> 40) & 0xFFFFFF) / Float(0x1000000)
    }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * next() }
    mutating func dir() -> V3 { V3(range(-1, 1), range(-1, 1), range(-1, 1)) }
}
@inline(__always) private func hash2(_ x: Int32, _ y: Int32) -> Float {
    var h = UInt32(bitPattern: x) &* 374761393 &+ UInt32(bitPattern: y) &* 668265263
    h = (h ^ (h >> 13)) &* 1274126177
    return Float((h ^ (h >> 16)) & 0xFFFF) / 65535
}
/// Value-Noise 0...1
func noise(_ x: Float, _ y: Float) -> Float {
    let fx = floor(x), fy = floor(y), ix = Int32(fx), iy = Int32(fy)
    var u = x - fx, v = y - fy
    u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v)
    return lerp(lerp(hash2(ix, iy), hash2(ix + 1, iy), u), lerp(hash2(ix, iy + 1), hash2(ix + 1, iy + 1), u), v)
}
