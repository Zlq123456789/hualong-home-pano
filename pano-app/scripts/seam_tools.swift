import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct RGBImage {
    let width: Int
    let height: Int
    var pixels: [Double] // width * height * 3, range 0...255

    init(width: Int, height: Int, fill: Double = 0.0) {
        self.width = width
        self.height = height
        self.pixels = [Double](repeating: fill, count: width * height * 3)
    }

    @inline(__always)
    func get(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let cx = max(0, min(width - 1, x))
        let cy = max(0, min(height - 1, y))
        let i = (cy * width + cx) * 3
        return (pixels[i], pixels[i + 1], pixels[i + 2])
    }

    @inline(__always)
    mutating func set(_ x: Int, _ y: Int, _ r: Double, _ g: Double, _ b: Double) {
        if x < 0 || x >= width || y < 0 || y >= height { return }
        let i = (y * width + x) * 3
        pixels[i] = max(0.0, min(255.0, r))
        pixels[i + 1] = max(0.0, min(255.0, g))
        pixels[i + 2] = max(0.0, min(255.0, b))
    }

    func sampleBilinear(_ fx: Double, _ fy: Double) -> (Double, Double, Double) {
        let x = max(0.0, min(Double(width - 1), fx))
        let y = max(0.0, min(Double(height - 1), fy))
        let x0 = Int(floor(x))
        let y0 = Int(floor(y))
        let x1 = min(width - 1, x0 + 1)
        let y1 = min(height - 1, y0 + 1)
        let dx = x - Double(x0)
        let dy = y - Double(y0)
        let p00 = get(x0, y0)
        let p10 = get(x1, y0)
        let p01 = get(x0, y1)
        let p11 = get(x1, y1)
        let w00 = (1.0 - dx) * (1.0 - dy)
        let w10 = dx * (1.0 - dy)
        let w01 = (1.0 - dx) * dy
        let w11 = dx * dy
        let r = p00.0 * w00 + p10.0 * w10 + p01.0 * w01 + p11.0 * w11
        let g = p00.1 * w00 + p10.1 * w10 + p01.1 * w01 + p11.1 * w11
        let b = p00.2 * w00 + p10.2 * w10 + p01.2 * w01 + p11.2 * w11
        return (r, g, b)
    }
}

func loadImage(_ path: String) -> RGBImage {
    let url = URL(fileURLWithPath: path)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let cgImg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fputs("ERROR: Failed to load image \(path)\n", stderr)
        exit(1)
    }
    let w = cgImg.width
    let h = cgImg.height
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info) else {
        fputs("ERROR: Failed to create CGContext for \(path)\n", stderr)
        exit(1)
    }
    ctx.draw(cgImg, in: CGRect(x: 0, y: 0, width: w, height: h))
    var out = RGBImage(width: w, height: h)
    let n = w * h
    for i in 0..<n {
        out.pixels[i * 3] = Double(rgba[i * 4])
        out.pixels[i * 3 + 1] = Double(rgba[i * 4 + 1])
        out.pixels[i * 3 + 2] = Double(rgba[i * 4 + 2])
    }
    return out
}

func saveImage(_ img: RGBImage, _ path: String, quality: Double = 0.92) {
    let w = img.width
    let h = img.height
    var rgba = [UInt8](repeating: 255, count: w * h * 4)
    let n = w * h
    for i in 0..<n {
        let r = max(0.0, min(255.0, img.pixels[i * 3]))
        let g = max(0.0, min(255.0, img.pixels[i * 3 + 1]))
        let b = max(0.0, min(255.0, img.pixels[i * 3 + 2]))
        rgba[i * 4] = UInt8(r.rounded())
        rgba[i * 4 + 1] = UInt8(g.rounded())
        rgba[i * 4 + 2] = UInt8(b.rounded())
        rgba[i * 4 + 3] = 255
    }
    let cs = CGColorSpaceCreateDeviceRGB()
    let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info),
          let cgImg = ctx.makeImage() else {
        fputs("ERROR: Failed to create output CGImage for \(path)\n", stderr)
        exit(1)
    }
    let lower = path.lowercased()
    let uti: String
    if lower.hasSuffix(".png") {
        uti = UTType.png.identifier
    } else {
        uti = UTType.jpeg.identifier
    }
    let url = URL(fileURLWithPath: path)
    guard let dst = CGImageDestinationCreateWithURL(url as CFURL, uti as CFString, 1, nil) else {
        fputs("ERROR: Failed to create image destination for \(path)\n", stderr)
        exit(1)
    }
    let props: [CFString: Any]
    if lower.hasSuffix(".png") {
        props = [:]
    } else {
        props = [kCGImageDestinationLossyCompressionQuality: quality]
    }
    CGImageDestinationAddImage(dst, cgImg, props as CFDictionary)
    if !CGImageDestinationFinalize(dst) {
        fputs("ERROR: Failed to finalize image \(path)\n", stderr)
        exit(1)
    }
}

let FACE_KEYS = ["r", "l", "u", "d", "f", "b"]

func loadCubemap(_ dir: String) -> [String: RGBImage] {
    var cube: [String: RGBImage] = [:]
    for k in FACE_KEYS {
        cube[k] = loadImage("\(dir)/\(k).jpg")
    }
    return cube
}

func saveCubemap(_ cube: [String: RGBImage], _ dir: String, quality: Double = 0.92) {
    for k in FACE_KEYS {
        if let img = cube[k] {
            saveImage(img, "\(dir)/\(k).jpg", quality: quality)
        }
    }
}

// Exact OpenGL cubemap sampling matching pano-app/app.js (UNPACK_FLIP_Y_WEBGL = false)
func sampleCubemap(_ cube: [String: RGBImage], _ dx: Double, _ dy: Double, _ dz: Double) -> (Double, Double, Double) {
    let ax = abs(dx)
    let ay = abs(dy)
    let az = abs(dz)
    let face: String
    let sc: Double
    let tc: Double
    let ma: Double
    if ax >= ay && ax >= az {
        ma = ax
        if dx > 0 {
            face = "r"; sc = -dz; tc = -dy
        } else {
            face = "l"; sc = dz; tc = -dy
        }
    } else if ay >= ax && ay >= az {
        ma = ay
        if dy > 0 {
            face = "u"; sc = dx; tc = dz
        } else {
            face = "d"; sc = dx; tc = -dz
        }
    } else {
        ma = az
        if dz > 0 {
            face = "f"; sc = dx; tc = -dy
        } else {
            face = "b"; sc = -dx; tc = -dy
        }
    }
    let img = cube[face]!
    let u = 0.5 * (sc / ma + 1.0)
    let v = 0.5 * (tc / ma + 1.0)
    return img.sampleBilinear(u * Double(img.width - 1), v * Double(img.height - 1))
}

func facePixelDir(_ face: String, _ tx: Int, _ ty: Int, _ size: Int) -> (Double, Double, Double) {
    let denom = Double(size - 1)
    let sc = (Double(tx) / denom) * 2.0 - 1.0
    let tc = (Double(ty) / denom) * 2.0 - 1.0
    let rx: Double
    let ry: Double
    let rz: Double
    switch face {
    case "r": rx = 1.0;  ry = -tc; rz = -sc
    case "l": rx = -1.0; ry = -tc; rz = sc
    case "u": rx = sc;   ry = 1.0; rz = tc
    case "d": rx = sc;   ry = -1.0; rz = -tc
    case "f": rx = sc;   ry = -tc; rz = 1.0
    case "b": rx = -sc;  ry = -tc; rz = -1.0
    default:  rx = 0.0;  ry = 0.0; rz = 1.0
    }
    let len = sqrt(rx * rx + ry * ry + rz * rz)
    return (rx / len, ry / len, rz / len)
}

// Exact shader math from pano-app/app.js
func extractView(_ cube: [String: RGBImage], yawDeg: Double, pitchDeg: Double, fovDeg: Double, width: Int, height: Int) -> RGBImage {
    var out = RGBImage(width: width, height: height)
    let yaw = yawDeg * Double.pi / 180.0
    let pitch = pitchDeg * Double.pi / 180.0
    let tanHalfFov = tan((fovDeg * Double.pi / 180.0) * 0.5)
    let aspect = Double(width) / Double(height)
    let cp = cos(pitch)
    let sp = sin(pitch)
    let cy = cos(yaw)
    let sy = sin(yaw)

    for py in 0..<height {
        let vUvY = 1.0 - (Double(py) + 0.5) / Double(height) * 2.0
        for px in 0..<width {
            let vUvX = (Double(px) + 0.5) / Double(width) * 2.0 - 1.0
            let rx = vUvX * tanHalfFov * aspect
            let ry = vUvY * tanHalfFov
            let rz = 1.0
            let rlen = sqrt(rx * rx + ry * ry + rz * rz)
            let nx = rx / rlen
            let ny = ry / rlen
            let nz = rz / rlen
            let r1x = nx
            let r1y = ny * cp + nz * sp
            let r1z = -ny * sp + nz * cp
            let dx = r1x * cy + r1z * sy
            let dy = r1y
            let dz = -r1x * sy + r1z * cy
            let col = sampleCubemap(cube, dx, dy, dz)
            out.set(px, py, col.0, col.1, col.2)
        }
    }
    return out
}

func smoothStep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    if edge1 == edge0 { return x < edge0 ? 0.0 : 1.0 }
    let t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)
}

func cosineMaskBox(_ sx: Double, _ sy: Double, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ feather: Double) -> Double {
    var d = 0.0
    if sx < x0 { let dx = x0 - sx; d = max(d, dx) }
    if sx > x1 { let dx = sx - x1; d = max(d, dx) }
    if sy < y0 { let dy = y0 - sy; d = max(d, dy) }
    if sy > y1 { let dy = sy - y1; d = max(d, dy) }
    if d <= 0.0 { return 1.0 }
    if feather <= 0.0 || d >= feather { return 0.0 }
    return 0.5 * (1.0 + cos(Double.pi * d / feather))
}

func projectEdited(cube: inout [String: RGBImage], edited: RGBImage, yawDeg: Double, pitchDeg: Double, fovDeg: Double, x0: Double, y0: Double, x1: Double, y1: Double, feather: Double, yMaxMaskFunc: ((String, Int, Int) -> Double)? = nil) {
    let yaw = yawDeg * Double.pi / 180.0
    let pitch = pitchDeg * Double.pi / 180.0
    let tanHalfFov = tan((fovDeg * Double.pi / 180.0) * 0.5)
    let aspect = Double(edited.width) / Double(edited.height)
    let cp = cos(pitch)
    let sp = sin(pitch)
    let cy = cos(yaw)
    let sy = sin(yaw)

    for k in FACE_KEYS {
        var face = cube[k]!
        let sz = face.width
        for ty in 0..<sz {
            for tx in 0..<sz {
                let d = facePixelDir(k, tx, ty, sz)
                // Inverse yaw
                let r1x = d.0 * cy - d.2 * sy
                let r1y = d.1
                let r1z = d.0 * sy + d.2 * cy
                // Inverse pitch
                let rayX = r1x
                let rayY = r1y * cp - r1z * sp
                let rayZ = r1y * sp + r1z * cp
                if rayZ <= 0.05 { continue }
                let vUvX = (rayX / rayZ) / (tanHalfFov * aspect)
                let vUvY = (rayY / rayZ) / tanHalfFov
                let sx = (vUvX + 1.0) * 0.5
                let syNorm = (1.0 - vUvY) * 0.5
                if sx < 0.0 || sx > 1.0 || syNorm < 0.0 || syNorm > 1.0 { continue }
                var alpha = cosineMaskBox(sx, syNorm, x0, y0, x1, y1, feather)
                if alpha <= 0.0001 { continue }
                if let extra = yMaxMaskFunc {
                    alpha *= extra(k, tx, ty)
                }
                if alpha <= 0.0001 { continue }
                let src = edited.sampleBilinear(sx * Double(edited.width - 1), syNorm * Double(edited.height - 1))
                let dst = face.get(tx, ty)
                let r = dst.0 * (1.0 - alpha) + src.0 * alpha
                let g = dst.1 * (1.0 - alpha) + src.1 * alpha
                let b = dst.2 * (1.0 - alpha) + src.2 * alpha
                face.set(tx, ty, r, g, b)
            }
        }
        cube[k] = face
    }
}

struct EdgeSpec {
    let name: String
    let a: String
    let b: String
    let getA: (Int, Int) -> (Int, Int)
    let getB: (Int, Int) -> (Int, Int)
    let stepA: (Int, Int, Int) -> (Int, Int)
    let stepB: (Int, Int, Int) -> (Int, Int)
}

func makeEdges(_ n: Int) -> [EdgeSpec] {
    let m = n - 1
    return [
        EdgeSpec(name: "f.R-r.L", a: "f", b: "r", getA: { t, _ in (m, t) },     getB: { t, _ in (0, t) },     stepA: { x, y, d in (x - d, y) }, stepB: { x, y, d in (x + d, y) }),
        EdgeSpec(name: "r.R-b.L", a: "r", b: "b", getA: { t, _ in (m, t) },     getB: { t, _ in (0, t) },     stepA: { x, y, d in (x - d, y) }, stepB: { x, y, d in (x + d, y) }),
        EdgeSpec(name: "b.R-l.L", a: "b", b: "l", getA: { t, _ in (m, t) },     getB: { t, _ in (0, t) },     stepA: { x, y, d in (x - d, y) }, stepB: { x, y, d in (x + d, y) }),
        EdgeSpec(name: "l.R-f.L", a: "l", b: "f", getA: { t, _ in (m, t) },     getB: { t, _ in (0, t) },     stepA: { x, y, d in (x - d, y) }, stepB: { x, y, d in (x + d, y) }),
        EdgeSpec(name: "u.B-f.T", a: "u", b: "f", getA: { t, _ in (t, m) },     getB: { t, _ in (t, 0) },     stepA: { x, y, d in (x, y - d) }, stepB: { x, y, d in (x, y + d) }),
        EdgeSpec(name: "u.T-b.T", a: "u", b: "b", getA: { t, _ in (t, 0) },     getB: { t, _ in (m - t, 0) }, stepA: { x, y, d in (x, y + d) }, stepB: { x, y, d in (x, y + d) }),
        EdgeSpec(name: "u.R-r.T", a: "u", b: "r", getA: { t, _ in (m, t) },     getB: { t, _ in (m - t, 0) }, stepA: { x, y, d in (x - d, y) }, stepB: { x, y, d in (x, y + d) }),
        EdgeSpec(name: "u.L-l.T", a: "u", b: "l", getA: { t, _ in (0, t) },     getB: { t, _ in (t, 0) },     stepA: { x, y, d in (x + d, y) }, stepB: { x, y, d in (x, y + d) }),
        EdgeSpec(name: "d.T-f.B", a: "d", b: "f", getA: { t, _ in (t, 0) },     getB: { t, _ in (t, m) },     stepA: { x, y, d in (x, y + d) }, stepB: { x, y, d in (x, y - d) }),
        EdgeSpec(name: "d.B-b.B", a: "d", b: "b", getA: { t, _ in (t, m) },     getB: { t, _ in (m - t, m) }, stepA: { x, y, d in (x, y - d) }, stepB: { x, y, d in (x, y - d) }),
        EdgeSpec(name: "d.R-r.B", a: "d", b: "r", getA: { t, _ in (m, t) },     getB: { t, _ in (t, m) },     stepA: { x, y, d in (x - d, y) }, stepB: { x, y, d in (x, y - d) }),
        EdgeSpec(name: "d.L-l.B", a: "d", b: "l", getA: { t, _ in (0, t) },     getB: { t, _ in (m - t, m) }, stepA: { x, y, d in (x + d, y) }, stepB: { x, y, d in (x, y - d) }),
    ]
}

func printAudit(_ cube: [String: RGBImage], label: String) {
    let n = cube["f"]!.width
    let edges = makeEdges(n)
    print("=== Seam Audit: \(label) ===")
    var total = 0.0
    for e in edges {
        let ia = cube[e.a]!
        let ib = cube[e.b]!
        var sum = 0.0
        for t in 0..<n {
            let pa = e.getA(t, n)
            let pb = e.getB(t, n)
            let ca = ia.get(pa.0, pa.1)
            let cb = ib.get(pb.0, pb.1)
            sum += (abs(ca.0 - cb.0) + abs(ca.1 - cb.1) + abs(ca.2 - cb.2)) / 3.0
        }
        let mae = sum / Double(n)
        total += mae
        print(String(format: "  %-8s : %6.2f", (e.name as NSString).utf8String!, mae))
    }
    print(String(format: "  AVERAGE  : %6.2f", total / Double(edges.count)))
}

func harmonizeCube(_ cube: inout [String: RGBImage], bandPx: Int, passes: Int = 2) {
    let n = cube["f"]!.width
    let edges = makeEdges(n)
    let blurR = 12
    for _ in 0..<passes {
        for e in edges {
            var ia = cube[e.a]!
            var ib = cube[e.b]!
            var dr = [Double](repeating: 0.0, count: n)
            var dg = [Double](repeating: 0.0, count: n)
            var db = [Double](repeating: 0.0, count: n)
            for t in 0..<n {
                let pa = e.getA(t, n)
                let pb = e.getB(t, n)
                let ca = ia.get(pa.0, pa.1)
                let cb = ib.get(pb.0, pb.1)
                dr[t] = (cb.0 - ca.0) * 0.5
                dg[t] = (cb.1 - ca.1) * 0.5
                db[t] = (cb.2 - ca.2) * 0.5
            }
            var sr = [Double](repeating: 0.0, count: n)
            var sg = [Double](repeating: 0.0, count: n)
            var sb = [Double](repeating: 0.0, count: n)
            for t in 0..<n {
                let lo = max(0, t - blurR)
                let hi = min(n - 1, t + blurR)
                var sumR = 0.0, sumG = 0.0, sumB = 0.0
                for j in lo...hi {
                    sumR += dr[j]; sumG += dg[j]; sumB += db[j]
                }
                let cnt = Double(hi - lo + 1)
                sr[t] = sumR / cnt
                sg[t] = sumG / cnt
                sb[t] = sumB / cnt
            }
            for t in 0..<n {
                let pa0 = e.getA(t, n)
                let pb0 = e.getB(t, n)
                for d in 0..<bandPx {
                    let w = 0.5 * (1.0 + cos(Double.pi * Double(d) / Double(bandPx)))
                    let pa = e.stepA(pa0.0, pa0.1, d)
                    let ca = ia.get(pa.0, pa.1)
                    ia.set(pa.0, pa.1, ca.0 + sr[t] * w, ca.1 + sg[t] * w, ca.2 + sb[t] * w)
                    let pb = e.stepB(pb0.0, pb0.1, d)
                    let cb = ib.get(pb.0, pb.1)
                    ib.set(pb.0, pb.1, cb.0 - sr[t] * w, cb.1 - sg[t] * w, cb.2 - sb[t] * w)
                }
            }
            cube[e.a] = ia
            cube[e.b] = ib
        }
    }
}

func blendFace(base: RGBImage, overlay: RGBImage, alphaFn: (Int, Int) -> Double) -> RGBImage {
    let w = base.width
    let h = base.height
    var out = base
    for y in 0..<h {
        for x in 0..<w {
            let a = max(0.0, min(1.0, alphaFn(x, y)))
            if a <= 0.0001 { continue }
            let p0 = base.get(x, y)
            let p1 = overlay.get(x, y)
            out.set(x, y, p0.0 * (1.0 - a) + p1.0 * a, p0.1 * (1.0 - a) + p1.1 * a, p0.2 * (1.0 - a) + p1.2 * a)
        }
    }
    return out
}

func restoreShell(origDir: String, modDir: String, scene: String) {
    let orig = loadCubemap(origDir)
    var mod = loadCubemap(modDir)

    if scene == "living_room" {
        // u.jpg: keep orig/u.jpg completely, paste ONLY cleaned left-edge chandelier patch from mod/u.jpg
        let ou = orig["u"]!
        let mu = mod["u"]!
        // Measure RGB offset along patch border (x=250..270, y=410..850) & (x=20..250, y=400..420 / 840..860)
        var dr = 0.0, dg = 0.0, db = 0.0, cnt = 0.0
        for y in 380..<870 {
            for x in [255, 260, 265, 270] {
                let po = ou.get(x, y)
                let pm = mu.get(x, y)
                dr += po.0 - pm.0; dg += po.1 - pm.1; db += po.2 - pm.2; cnt += 1.0
            }
        }
        dr /= cnt; dg /= cnt; db /= cnt
        var shiftedMu = mu
        for y in 0..<mu.height {
            for x in 0..<mu.width {
                let p = mu.get(x, y)
                shiftedMu.set(x, y, p.0 + dr, p.1 + dg, p.2 + db)
            }
        }
        // Check where old chandelier lives in orig/u.jpg by sampling difference on left side
        mod["u"] = blendFace(base: ou, overlay: shiftedMu) { x, y in
            let mx = 1.0 - smoothStep(220.0, 300.0, Double(x))
            let myTop = smoothStep(400.0, 460.0, Double(y))
            let myBot = 1.0 - smoothStep(800.0, 880.0, Double(y))
            return mx * myTop * myBot
        }
        // r.jpg: restore flat white ceiling soffit (y: 0..173)
        mod["r"] = blendFace(base: mod["r"]!, overlay: orig["r"]!) { _, y in
            1.0 - smoothStep(167.0, 178.0, Double(y))
        }
        // b.jpg: restore ceiling + AC vent + molding (y: 0..146)
        mod["b"] = blendFace(base: mod["b"]!, overlay: orig["b"]!) { _, y in
            1.0 - smoothStep(140.0, 152.0, Double(y))
        }
        // l.jpg: keep mod/l.jpg's 6-globe chandelier + erased old chandelier zone (x: 420..830, y: 0..340)
        // color-shifted to match orig/l.jpg's exact ceiling RGB so u.L-l.T is invisible!
        let ol = orig["l"]!
        let ml = mod["l"]!
        var ldr = 0.0, ldg = 0.0, ldb = 0.0, lcnt = 0.0
        for y in 4..<40 {
            for x in 420..<840 {
                let po = ol.get(x, y)
                let pm = ml.get(x, y)
                ldr += po.0 - pm.0; ldg += po.1 - pm.1; ldb += po.2 - pm.2; lcnt += 1.0
            }
        }
        ldr /= lcnt; ldg /= lcnt; ldb /= lcnt
        var shiftedMl = ml
        for y in 0..<350 {
            let fade = 1.0 - smoothStep(260.0, 350.0, Double(y))
            for x in 360..<900 {
                let fx = smoothStep(360.0, 420.0, Double(x)) * (1.0 - smoothStep(830.0, 890.0, Double(x)))
                let w = fade * fx
                let p = ml.get(x, y)
                shiftedMl.set(x, y, p.0 + ldr * w, p.1 + ldg * w, p.2 + ldb * w)
            }
        }
        mod["l"] = blendFace(base: shiftedMl, overlay: ol) { x, y in
            // Do NOT touch x: 410..845, y: 0..345 (where old 3-ring chandelier was & new 6-globe lives)
            let inLeftSafe = 1.0 - smoothStep(380.0, 425.0, Double(x))
            let inRightSafe = smoothStep(820.0, 865.0, Double(x))
            let ceilA = (1.0 - smoothStep(155.0, 172.0, Double(y))) * max(inLeftSafe, inRightSafe)
            // Restore untouched far dining room & right corridor slats/tree
            let farDining = smoothStep(290.0, 310.0, Double(x)) * smoothStep(230.0, 250.0, Double(y)) * (1.0 - smoothStep(860.0, 885.0, Double(y)))
            let rightUpper = smoothStep(820.0, 855.0, Double(x)) * (1.0 - smoothStep(245.0, 265.0, Double(y)))
            return max(ceilA, max(farDining, rightUpper))
        }
        // d.jpg: restore top glossy floor tile strip (y: 0..116)
        mod["d"] = blendFace(base: mod["d"]!, overlay: orig["d"]!) { _, y in
            1.0 - smoothStep(110.0, 124.0, Double(y))
        }
    } else if scene == "dining_hall" {
        // r.jpg: restore outer ceiling & molding above exact original curve (excluding center 6-globe chandelier),
        // exact left TV wall (x: 0..375), and exact front glossy floor tiles (y: 725..999).
        func ceilingLimitR(_ x: Double) -> Double {
            if x < 350.0 {
                return 115.0 + (x / 350.0) * 140.0
            } else if x <= 680.0 {
                return 255.0
            } else {
                // Match exact orig dining_hall/r.jpg molding line ending at y=241 at x=999
                return 255.0 - ((x - 680.0) / 319.0) * 14.0
            }
        }
        mod["r"] = blendFace(base: mod["r"]!, overlay: orig["r"]!) { x, y in
            let dx = (Double(x) - 535.0) / 140.0
            let dy = (Double(y) - 245.0) / 115.0
            let notChandelier = smoothStep(0.92, 1.18, sqrt(dx * dx + dy * dy))
            let ceilLim = ceilingLimitR(Double(x))
            let ceilA = (1.0 - smoothStep(ceilLim - 10.0, ceilLim + 2.0, Double(y))) * notChandelier
            // Also ensure far-right ceiling molding matches dining_hall/b.jpg molding down to y=241
            let rightMolding = smoothStep(900.0, 950.0, Double(x)) * (1.0 - smoothStep(235.0, 243.0, Double(y)))
            // Exact left TV wall (corridor slats + potted tree + 3-piece walnut TV cabinet)
            let tvWall = 1.0 - smoothStep(362.0, 378.0, Double(x))
            // Exact front glossy floor tiles (stay safely below rug edge ~715)
            let floorA = smoothStep(718.0, 742.0, Double(y))
            return max(max(ceilA, rightMolding), max(tvWall, floorA))
        }
        // b.jpg: restore ceiling above walnut slats (y: 0..236), entry door + right sideboard (x: 428..999),
        // and glossy floor below credenza brass feet (y: 745..999)
        mod["b"] = blendFace(base: mod["b"]!, overlay: orig["b"]!) { x, y in
            let ceilA = 1.0 - smoothStep(228.0, 240.0, Double(y))
            let rightHalf = smoothStep(423.0, 431.0, Double(x))
            let floorA = smoothStep(745.0, 765.0, Double(y))
            return max(ceilA, max(rightHalf, floorA))
        }
    }

    saveCubemap(mod, modDir, quality: 0.94)
    print("Restored shell for \(scene)")
}

func resizeImage(_ src: RGBImage, width: Int, height: Int) -> RGBImage {
    var out = RGBImage(width: width, height: height)
    let sxScale = width > 1 ? Double(src.width - 1) / Double(width - 1) : 0.0
    let syScale = height > 1 ? Double(src.height - 1) / Double(height - 1) : 0.0
    for y in 0..<height {
        let fy = Double(y) * syScale
        for x in 0..<width {
            let fx = Double(x) * sxScale
            let p = src.sampleBilinear(fx, fy)
            out.set(x, y, p.0, p.1, p.2)
        }
    }
    return out
}

func polishVanityB(_ path: String) {
    var img = loadImage(path)
    // Smoothly interpolate the faint 2px vertical seam at x=8..11 from x=7 and x=12
    for y in 0..<img.height {
        let pL = img.get(7, y)
        let pR = img.get(12, y)
        for x in 8...11 {
            let t = Double(x - 7) / 5.0
            let r = pL.0 * (1.0 - t) + pR.0 * t
            let g = pL.1 * (1.0 - t) + pR.1 * t
            let b = pL.2 * (1.0 - t) + pR.2 * t
            img.set(x, y, r, g, b)
        }
    }
    saveImage(img, path, quality: 0.94)
    print("Polished faint left-edge vertical seam in \(path)")
}

func polishDining(backupDir: String, modDir: String) {
    let fImg = loadImage("\(modDir)/f.jpg")
    // Sample warm cream ceiling color from dining_hall/modified/f.jpg top-left (x=30..150, y=0..12)
    var cr = 0.0, cg = 0.0, cb = 0.0, ccnt = 0.0
    for y in 0..<12 {
        for x in 30..<150 {
            let p = fImg.get(x, y)
            cr += p.0; cg += p.1; cb += p.2; ccnt += 1.0
        }
    }
    cr /= ccnt; cg /= ccnt; cb /= ccnt

    // 1. dining_hall/modified/d.jpg (start fresh from backup for idempotency)
    var dImg = loadImage("\(backupDir)/d.jpg")
    let origD = dImg
    for y in 0..<dImg.height {
        for x in 0..<dImg.width {
            let p = origD.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            // Black dining-wall corner baseboard (bbox: x=0..148, y=226..319)
            if x <= 155 && y >= 220 && y <= 325 && p.0 < 82 && p.1 < 82 && p.2 < 82 {
                let darkFactor = 1.0 - smoothStep(52.0, 82.0, max(p.0, max(p.1, p.2)))
                let shade = max(0.55, min(1.25, luma / 38.0))
                let tr = 76.0 * shade
                let tg = 45.0 * shade
                let tb = 29.0 * shade
                dImg.set(x, y,
                         p.0 * (1.0 - darkFactor) + tr * darkFactor,
                         p.1 * (1.0 - darkFactor) + tg * darkFactor,
                         p.2 * (1.0 - darkFactor) + tb * darkFactor)
                continue
            }
            // Cool-gray/beige lower chair leg tips (leg1 y=408..438, leg2 y=616..656)
            // Floor around legs is ~156-184 luma; actual leg strokes are ~81-139 luma.
            let inLeg1 = (x <= 116 && y >= 408 && y <= 438)
            let inLeg2 = (x <= 118 && y >= 616 && y <= 658)
            if (inLeg1 || inLeg2) && luma < 150.0 {
                let legMask = 1.0 - smoothStep(134.0, 150.0, luma)
                if legMask > 0.01 {
                    let shade = max(0.55, min(1.12, luma / 112.0))
                    let tr = 70.0 * shade
                    let tg = 42.0 * shade
                    let tb = 27.0 * shade
                    dImg.set(x, y,
                             p.0 * (1.0 - legMask) + tr * legMask,
                             p.1 * (1.0 - legMask) + tg * legMask,
                             p.2 * (1.0 - legMask) + tb * legMask)
                }
            }
        }
    }
    saveImage(dImg, "\(modDir)/d.jpg", quality: 0.94)

    // 2. dining_hall/modified/u.jpg (start fresh from backup for idempotency)
    var uImg = loadImage("\(backupDir)/u.jpg")
    let origU = uImg
    // Find exact beam diagonal edge: white soffit ends around y = 868 - (x / 175) * 118
    // Keep x <= 200 (vanity ceiling zone stops right before the hallway ceiling molding)
    for y in 740..<uImg.height {
        for x in 0..<215 {
            let beamY = 866.0 - (Double(x) / 175.0) * 118.0
            let belowBeam = smoothStep(beamY - 5.0, beamY + 3.0, Double(y))
            let rightFade = 1.0 - smoothStep(192.0, 212.0, Double(x))
            let alpha = belowBeam * rightFade
            if alpha <= 0.001 { continue }
            // Preserve subtle spatial gradient matching the warm ceiling tone
            let gx = Double(x) / 210.0
            let gy = Double(y - 750) / 250.0
            let targetR = cr + (gx - 0.5) * 6.0 - (gy - 0.5) * 4.0
            let targetG = cg + (gx - 0.5) * 5.0 - (gy - 0.5) * 4.0
            let targetB = cb + (gx - 0.5) * 4.0 - (gy - 0.5) * 3.0
            let p = origU.get(x, y)
            uImg.set(x, y,
                     p.0 * (1.0 - alpha) + targetR * alpha,
                     p.1 * (1.0 - alpha) + targetG * alpha,
                     p.2 * (1.0 - alpha) + targetB * alpha)
        }
    }
    saveImage(uImg, "\(modDir)/u.jpg", quality: 0.94)
    print(String(format: "Polished dining_hall d.jpg & u.jpg (ceiling target RGB=%.1f,%.1f,%.1f)", cr, cg, cb))
}

func synthBathBD(origDir: String, modDir: String, limestoneRefPath: String) {
    let ref = loadImage(limestoneRefPath)
    let ob = loadImage("\(origDir)/b.jpg")
    let od = loadImage("\(origDir)/d.jpg")
    let mf = loadImage("\(modDir)/f.jpg")
    let ml = loadImage("\(modDir)/l.jpg")
    let mr = loadImage("\(modDir)/r.jpg")
    let mu = loadImage("\(modDir)/u.jpg")

    // Measure average RGB of interior limestone patch from ref (strictly grout-free: x=40..520, y=150..430)
    var refR = 0.0, refG = 0.0, refB = 0.0, refC = 0.0
    for y in 150..<430 {
        for x in 40..<520 {
            let p = ref.get(x, y)
            refR += p.0; refG += p.1; refB += p.2; refC += 1.0
        }
    }
    refR /= refC; refG /= refC; refB /= refC

    // Sample seamless grout-free interior limestone tile region (x: 40..520, y: 150..430) with mirror tiling
    func sampleLimestone(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let tw = 480, th = 280
        var mx = x % (tw * 2); if mx < 0 { mx += tw * 2 }
        if mx >= tw { mx = tw * 2 - 1 - mx }
        var my = y % (th * 2); if my < 0 { my += th * 2 }
        if my >= th { my = th * 2 - 1 - my }
        return ref.get(40 + mx, 150 + my)
    }

    // 1. Synthesize bathroom_public/modified/b.jpg
    let w = ob.width, h = ob.height
    var mb = RGBImage(width: w, height: h)
    // Smooth edge profiles from neighboring modified faces (r.R touches b.L, l.L touches b.R, u.T touches b.T)
    func rowProfile(_ img: RGBImage, colStart: Int, colEnd: Int) -> [(Double, Double, Double)] {
        var raw = [(Double, Double, Double)](repeating: (0, 0, 0), count: h)
        for y in 0..<h {
            var sr = 0.0, sg = 0.0, sb = 0.0, c = 0.0
            for x in colStart...colEnd {
                let p = img.get(x, y)
                sr += p.0; sg += p.1; sb += p.2; c += 1.0
            }
            raw[y] = (sr / c, sg / c, sb / c)
        }
        var out = raw
        let r = 24
        for y in 0..<h {
            let lo = max(0, y - r), hi = min(h - 1, y + r)
            var sr = 0.0, sg = 0.0, sb = 0.0
            for j in lo...hi { sr += raw[j].0; sg += raw[j].1; sb += raw[j].2 }
            let n = Double(hi - lo + 1)
            out[y] = (sr / n, sg / n, sb / n)
        }
        return out
    }
    func colProfile(_ img: RGBImage, rowStart: Int, rowEnd: Int) -> [(Double, Double, Double)] {
        var raw = [(Double, Double, Double)](repeating: (0, 0, 0), count: w)
        for x in 0..<w {
            var sr = 0.0, sg = 0.0, sb = 0.0, c = 0.0
            for y in rowStart...rowEnd {
                let p = img.get(x, y)
                sr += p.0; sg += p.1; sb += p.2; c += 1.0
            }
            raw[x] = (sr / c, sg / c, sb / c)
        }
        var out = raw
        let r = 24
        for x in 0..<w {
            let lo = max(0, x - r), hi = min(w - 1, x + r)
            var sr = 0.0, sg = 0.0, sb = 0.0
            for j in lo...hi { sr += raw[j].0; sg += raw[j].1; sb += raw[j].2 }
            let n = Double(hi - lo + 1)
            out[x] = (sr / n, sg / n, sb / n)
        }
        return out
    }
    let leftProf = rowProfile(mr, colStart: w - 16, colEnd: w - 1)   // r.R -> b.L
    let rightProf = rowProfile(ml, colStart: 0, colEnd: 15)          // l.L -> b.R
    let topProf = colProfile(mu, rowStart: 0, rowEnd: 15)            // u.T -> b.T (reversed horizontally!)

    // Detect original grout darkness map from ob (difference from local ±7px average)
    var obRowAvg = [Double](repeating: 0.0, count: h)
    for y in 0..<h {
        var s = 0.0
        for x in stride(from: 40, to: w - 40, by: 8) {
            let p = ob.get(x, y)
            s += (p.0 + p.1 + p.2) / 3.0
        }
        obRowAvg[y] = s / Double((w - 80) / 8)
    }
    var obColAvg = [Double](repeating: 0.0, count: w)
    for x in 0..<w {
        var s = 0.0
        for y in stride(from: 40, to: h - 40, by: 8) {
            let p = ob.get(x, y)
            s += (p.0 + p.1 + p.2) / 3.0
        }
        obColAvg[x] = s / Double((h - 80) / 8)
    }

    for y in 0..<h {
        let vy = Double(y) / Double(h - 1)
        let topWeight = (1.0 - smoothStep(0.0, 0.25, vy))
        // Local horizontal grout dip
        let rLo = max(0, y - 6), rHi = min(h - 1, y + 6)
        var rNb = 0.0
        for j in rLo...rHi { if abs(j - y) > 2 { rNb += obRowAvg[j] } }
        let rNbCnt = Double(max(1, (rHi - rLo + 1) - min(5, rHi - rLo + 1)))
        let hDip = max(0.0, (rNb / rNbCnt) - obRowAvg[y])

        for x in 0..<w {
            let ux = Double(x) / Double(w - 1)
            let pL = leftProf[y]
            let pR = rightProf[y]
            let pT = topProf[w - 1 - x]
            let baseR = pL.0 * (1.0 - ux) + pR.0 * ux
            let baseG = pL.1 * (1.0 - ux) + pR.1 * ux
            let baseB = pL.2 * (1.0 - ux) + pR.2 * ux
            let tR = baseR * (1.0 - topWeight) + pT.0 * topWeight
            let tG = baseG * (1.0 - topWeight) + pT.1 * topWeight
            let tB = baseB * (1.0 - topWeight) + pT.2 * topWeight

            let tex = sampleLimestone(x + 120, y + 90)
            // Keep matte limestone subtle organic variation (±10 RGB max)
            let dr = (tex.0 - refR) * 0.72
            let dg = (tex.1 - refG) * 0.72
            let db = (tex.2 - refB) * 0.72

            // Local vertical grout dip
            let cLo = max(0, x - 6), cHi = min(w - 1, x + 6)
            var cNb = 0.0
            for j in cLo...cHi { if abs(j - x) > 2 { cNb += obColAvg[j] } }
            let cNbCnt = Double(max(1, (cHi - cLo + 1) - min(5, cHi - cLo + 1)))
            let vDip = max(0.0, (cNb / cNbCnt) - obColAvg[x])

            let hOk = (y > 8 && y < h - 8 && hDip > 8.5) ? hDip : 0.0
            let vOk = (x > 8 && x < w - 8 && vDip > 8.5) ? vDip : 0.0
            let dip = max(hOk, vOk)
            let groutDark = min(34.0, dip * 1.1)
            mb.set(x, y, tR + dr - groutDark, tG + dg - groutDark * 1.03, tB + db - groutDark * 1.06)
        }
    }
    saveImage(mb, "\(modDir)/b.jpg", quality: 0.94)

    // 2. Synthesize bathroom_public/modified/d.jpg
    var md = RGBImage(width: w, height: h)
    // Measure average target warmth from mod/{f,l,r}.B bottom strips
    func avgStrip(_ img: RGBImage, x0: Int, x1: Int, y0: Int, y1: Int) -> (Double, Double, Double) {
        var sr = 0.0, sg = 0.0, sb = 0.0, c = 0.0
        for y in y0...y1 {
            for x in x0...x1 {
                let p = img.get(x, y)
                sr += p.0; sg += p.1; sb += p.2; c += 1.0
            }
        }
        return (sr / c, sg / c, sb / c)
    }
    let fb = avgStrip(mf, x0: 100, x1: 700, y0: h - 30, y1: h - 5)
    let lb = avgStrip(ml, x0: 100, x1: 900, y0: h - 30, y1: h - 5)
    let rb = avgStrip(mr, x0: 100, x1: 350, y0: h - 30, y1: h - 5)
    // Target floor tone: slightly brighter than lower wall shadow so floor stays airy & light!
    let tgtR = (fb.0 + lb.0 + rb.0) / 3.0 + 18.0
    let tgtG = (fb.1 + lb.1 + rb.1) / 3.0 + 18.0
    let tgtB = (fb.2 + lb.2 + rb.2) / 3.0 + 18.0
    let oc = avgStrip(od, x0: 200, x1: 600, y0: 400, y1: 800)
    let gainR = tgtR / max(1.0, oc.0)
    let gainG = tgtG / max(1.0, oc.1)
    let gainB = tgtB / max(1.0, oc.2)

    for y in 0..<h {
        for x in 0..<w {
            let p = od.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0

            // Far-right black bottom door frame/threshold (bbox: x=955..999, y=348..756)
            if x >= 952 && y >= 344 && y <= 760 && p.0 < 78 && p.1 < 78 && p.2 < 78 {
                let m = 1.0 - smoothStep(48.0, 78.0, max(p.0, max(p.1, p.2)))
                let shade = max(0.60, min(1.25, luma / 36.0))
                md.set(x, y,
                       p.0 * (1.0 - m) + (78.0 * shade) * m,
                       p.1 * (1.0 - m) + (47.0 * shade) * m,
                       p.2 * (1.0 - m) + (30.0 * shade) * m)
                continue
            }
            // Top black bidet sprayer hose (bbox: x=578..662, y=0..92)
            if x >= 578 && x <= 662 && y <= 94 && luma < 115.0 {
                let m = 1.0 - smoothStep(75.0, 115.0, luma)
                let shade = max(0.60, min(1.30, luma / 52.0))
                md.set(x, y,
                       p.0 * (1.0 - m) + (166.0 * shade) * m,
                       p.1 * (1.0 - m) + (142.0 * shade) * m,
                       p.2 * (1.0 - m) + (98.0 * shade) * m)
                continue
            }
            // White wall-hung toilet porcelain bowl (upper-right x>=705, y<=278, crisp bright porcelain)
            var toiletKeep = 0.0
            if x >= 705 && y <= 278 && luma > 165.0 {
                let fx = smoothStep(705.0, 740.0, Double(x))
                let fy = 1.0 - smoothStep(220.0, 278.0, Double(y))
                toiletKeep = fx * fy * smoothStep(165.0, 186.0, luma)
            }
            // Convert cool marble to bright warm creamy off-white limestone
            let warmR = p.0 * gainR
            let warmG = p.1 * gainG
            let warmB = p.2 * gainB
            // Blend 30% matte limestone grain (keeps grout lines razor-crisp since dark lines stay dark)
            let tex = sampleLimestone(x, y)
            let texR = tex.0 * (tgtR / max(1.0, refR))
            let texG = tex.1 * (tgtG / max(1.0, refG))
            let texB = tex.2 * (tgtB / max(1.0, refB))
            let notGrout = smoothStep(140.0, 175.0, luma)
            let tb = 0.26 * notGrout * (1.0 - toiletKeep)
            var outR = warmR * (1.0 - tb) + texR * tb
            var outG = warmG * (1.0 - tb) + texG * tb
            var outB = warmB * (1.0 - tb) + texB * tb
            // Keep porcelain bowl clean bright warm-white
            if toiletKeep > 0.01 {
                let pR = min(244.0, p.0 * 1.12 + 4.0)
                let pG = min(240.0, p.1 * 1.10 + 3.0)
                let pB = min(234.0, p.2 * 1.07 + 2.0)
                outR = outR * (1.0 - toiletKeep) + pR * toiletKeep
                outG = outG * (1.0 - toiletKeep) + pG * toiletKeep
                outB = outB * (1.0 - toiletKeep) + pB * toiletKeep
            }
            md.set(x, y, outR, outG, outB)
        }
    }
    saveImage(md, "\(modDir)/d.jpg", quality: 0.94)
    print(String(format: "Synthesized bathroom_public/modified/b.jpg & d.jpg (floor target RGB=%.1f,%.1f,%.1f, gain=%.3f,%.3f,%.3f)", tgtR, tgtG, tgtB, gainR, gainG, gainB))
}

func bilateralSmooth(_ src: RGBImage, x0: Int, x1: Int, y0: Int, y1: Int, radius: Int, sigmaColor: Double, maskFn: (Int, Int) -> Bool) -> RGBImage {
    var out = src
    let sc2 = 2.0 * sigmaColor * sigmaColor
    let ss2 = 2.0 * Double(radius * radius) * 0.5
    let cx0 = max(0, x0), cx1 = min(src.width - 1, x1)
    let cy0 = max(0, y0), cy1 = min(src.height - 1, y1)
    for y in cy0...cy1 {
        for x in cx0...cx1 {
            if !maskFn(x, y) { continue }
            let cp = src.get(x, y)
            var sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0
            for dy in -radius...radius {
                let ny = y + dy
                if ny < 0 || ny >= src.height { continue }
                for dx in -radius...radius {
                    let nx = x + dx
                    if nx < 0 || nx >= src.width { continue }
                    if !maskFn(nx, ny) { continue }
                    let np = src.get(nx, ny)
                    let dr = np.0 - cp.0, dg = np.1 - cp.1, db = np.2 - cp.2
                    let dc2 = (dr * dr + dg * dg + db * db) / 3.0
                    let ds2 = Double(dx * dx + dy * dy)
                    let w = exp(-dc2 / sc2 - ds2 / ss2)
                    sr += np.0 * w; sg += np.1 * w; sb += np.2 * w; sw += w
                }
            }
            if sw > 0.001 {
                out.set(x, y, sr / sw, sg / sw, sb / sw)
            }
        }
    }
    return out
}

func inArch(_ x: Double, _ y: Double, x0: Double, x1: Double, yTop: Double, yBot: Double) -> Bool {
    if x < x0 || x > x1 || y < yTop || y > yBot { return false }
    let r = (x1 - x0) * 0.5
    let cx = (x0 + x1) * 0.5
    if y >= yTop + r { return true }
    let dx = x - cx
    let dy = y - (yTop + r)
    return (dx * dx + dy * dy) <= (r * r)
}

func mapWalnutToCream(_ p: (Double, Double, Double), brightnessBoost: Double = 0.0) -> (Double, Double, Double) {
    // Convert dark reddish-walnut grain into luminous low-saturation matte creamy off-white
    // matching the lower shaker doors (~RGB 218, 206, 189) while preserving soft molding/shadow depth.
    let luma = 0.299 * p.0 + 0.587 * p.1 + 0.114 * p.2
    let norm = max(0.0, min(1.0, (luma - 22.0) / 145.0))
    let cream = 158.0 + pow(norm, 0.65) * 62.0 + brightnessBoost
    return (
        min(238.0, cream * 1.032),
        min(230.0, cream * 0.985),
        min(216.0, cream * 0.910)
    )
}

func isWalnutWood(_ p: (Double, Double, Double)) -> Bool {
    let luma = (p.0 + p.1 + p.2) / 3.0
    return luma > 16.0 && luma < 185.0 && (p.0 - p.2) > 22.0 && p.0 >= p.1 * 1.06 && p.1 >= p.2 * 1.06
}

func lightenSideboard(backupRoot: String) {
    // 1. dining_hall/modified/b.jpg (always start fresh from backup)
    let dbOrig = loadImage("\(backupRoot)/dining_hall/b.jpg")
    var db = dbOrig
    let w = db.width, h = db.height

    // Build boolean mask of cream-painted upper cabinet & backsplash pixels so bilateral smooth preserves edges
    var paintMask = [Bool](repeating: false, count: w * h)

    for y in 196...567 {
        for x in 594...967 {
            let p = dbOrig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0

            // Keep outer right black fridge strip untouched (fridge starts at x=967..969)
            if x >= 967 && luma < 50.0 { continue }

            // Slim walnut countertop (y: 556..567): keep as restrained unified walnut focal accent, gently lifted
            if y >= 556 && y <= 567 {
                if (p.0 - p.2) > 15.0 && luma < 165.0 {
                    // Gently brighten & reduce harsh orange saturation to match sunlit dining table
                    let nr = min(220.0, p.0 * 1.05 + 8.0)
                    let ng = min(200.0, p.1 * 1.14 + 12.0)
                    let nb = min(180.0, p.2 * 1.24 + 14.0)
                    db.set(x, y, nr, ng, nb)
                }
                continue
            }

            // Preserve 2 natural arched rattan door inserts (gently brighten & de-orange slightly)
            let inLeftArch = inArch(Double(x), Double(y), x0: 787.0, x1: 856.0, yTop: 219.0, yBot: 412.0)
            let inRightArch = inArch(Double(x), Double(y), x0: 870.0, x1: 922.0, yTop: 219.0, yBot: 413.0)
            if inLeftArch || inRightArch {
                // Keep bright woven rattan crisp, gently lighten & cool slight orange cast
                let nr = min(244.0, p.0 * 1.03 + 6.0)
                let ng = min(236.0, p.1 * 1.08 + 10.0)
                let nb = min(220.0, p.2 * 1.18 + 14.0)
                db.set(x, y, nr, ng, nb)
                continue
            }

            // Preserve tiny brass knobs (bright round dots near y=335..345 x=680..705, y=408..422 x=845..880)
            let isBrassKnob = luma > 135.0 && (p.0 - p.2) > 45.0 && (
                (y >= 332 && y <= 350 && x >= 675 && x <= 715) ||
                (y >= 402 && y <= 426 && x >= 838 && x <= 888)
            )
            if isBrassKnob { continue }

            // Open niche (x: 598..782, y: 353..433): lighten walnut walls/back to luminous cream, keep mugs/frame/LED strip
            if x >= 598 && x <= 782 && y >= 353 && y <= 433 {
                // LED strip glow right beneath top shelf (y: 365..373) stays bright warm-white
                if y >= 364 && y <= 374 && luma > 165.0 { continue }
                // Protect white/cream mugs (x: 604..706, y: 386..430) & picture frame (x: 716..765, y: 375..430)
                let inMugs = (x >= 604 && x <= 708 && y >= 384 && y <= 431)
                let inPic = (x >= 714 && x <= 768 && y >= 373 && y <= 431)
                if inMugs && luma > 135.0 { continue }
                if inPic && !(p.0 > p.2 + 52.0 && luma < 155.0) { continue }
                // Lighten orange/dark walnut niche back & side walls
                if isWalnutWood(p) || (luma < 185.0 && (p.0 - p.2) > 18.0) {
                    let c = mapWalnutToCream(p, brightnessBoost: 14.0)
                    db.set(x, y, c.0, c.1, c.2)
                    paintMask[y * w + x] = true
                }
                continue
            }

            // Backsplash zone (y: 435..555): convert ALL orange-brown walnut backsplash to bright luminous cream
            if y >= 435 && y <= 555 {
                let chroma = p.0 - p.2
                // Black rail socket bar & switches: strictly dark neutral metal inside x: 684..828, y: 478..503
                if x >= 684 && x <= 828 && y >= 478 && y <= 503 && luma < 68.0 { continue }
                // Pink flowers + green leaves + white ceramic vase (x: 604..684, y: 448..556)
                if x >= 604 && x <= 684 && y >= 448 && y <= 556 {
                    let isPink = p.0 > 145.0 && (p.0 - p.1) > 16.0 && p.2 > p.1 * 0.72
                    let isGreenLeaf = p.1 >= p.0 * 0.88 && p.1 > p.2 + 3.0 && luma < 155.0
                    let isVase = y >= 496 && x >= 622 && x <= 672 && chroma < 38.0
                    let isBrightFlower = y < 502 && luma > 150.0 && chroma < 54.0
                    if isPink || isGreenLeaf || isVase || isBrightFlower { continue }
                }
                // Cream electric kettle (x: 778..836, y: 506..556)
                if x >= 778 && x <= 836 && y >= 506 && y <= 556 && (chroma < 32.0 || luma < 50.0) { continue }
                // Coffee machine (x: 840..932, y: 476..556): keep neutral metal/cream/black, NOT brown wood behind it
                if x >= 840 && x <= 932 && y >= 476 && y <= 556 && (chroma < 22.0 || (luma < 45.0 && chroma < 18.0)) { continue }
                // Convert ALL remaining brown/orange wood backsplash pixels -> luminous warm matte cream
                if chroma > 20.0 && p.0 > p.1 * 1.04 {
                    let underLightBoost = (1.0 - smoothStep(435.0, 515.0, Double(y))) * 14.0
                    let c = mapWalnutToCream(p, brightnessBoost: 12.0 + underLightBoost)
                    db.set(x, y, c.0, c.1, c.2)
                    paintMask[y * w + x] = true
                }
                continue
            }

            // Upper solid cabinet doors, arched surrounds, side panels & top trim (y: 196..434)
            if y >= 196 && y <= 434 {
                if isWalnutWood(p) || (luma < 155.0 && (p.0 - p.2) > 12.0) || (x >= 936 && x <= 966 && y <= 232 && luma < 165.0) {
                    let c = mapWalnutToCream(p, brightnessBoost: 4.0)
                    let seamFade = smoothStep(18.0, 38.0, luma)
                    db.set(x, y, c.0 * (0.88 + 0.12 * seamFade), c.1 * (0.88 + 0.12 * seamFade), c.2 * (0.88 + 0.12 * seamFade))
                    paintMask[y * w + x] = true
                }
            }
        }
    }

    // Apply edge-preserving bilateral smooth on painted cabinet doors & backsplash to eliminate wood streaks
    db = bilateralSmooth(db, x0: 594, x1: 967, y0: 196, y1: 556, radius: 3, sigmaColor: 16.0) { x, y in
        paintMask[y * w + x]
    }
    saveImage(db, "pano-app/assets/scenes/dining_hall/modified/b.jpg", quality: 0.94)

    // 2. kitchen/modified/l.jpg right-side sideboard (x: 700..855, y: 170..580)
    let klOrig = loadImage("\(backupRoot)/kitchen/l.jpg")
    var kl = klOrig
    var klMask = [Bool](repeating: false, count: w * h)
    for y in 165...575 {
        for x in 695...854 {
            let p = klOrig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            // Skip right black fridge frame edge
            if x >= 842 && luma < 75.0 { continue }
            // Skip cream lower cabinet doors (already light)
            if y >= 555 && luma > 160.0 { continue }
            // Protect arched rattan inserts approx (perspective-foreshortened x: 750..826, y: 205..405)
            let inRattan = (x >= 752 && x <= 824 && y >= 205 && y <= 398 && luma > 130.0 && (p.0 - p.2) > 48.0)
            if inRattan {
                kl.set(x, y, min(242.0, p.0 * 1.03 + 5.0), min(234.0, p.1 * 1.08 + 9.0), min(218.0, p.2 * 1.18 + 13.0))
                continue
            }
            // Protect flowers/vase/kettle/coffee machine in lower backsplash (y: 465..555) via tight chroma check
            if y >= 465 && y <= 555 {
                let chroma = p.0 - p.2
                let isPink = p.0 > 152.0 && (p.0 - p.1) > 18.0 && p.2 > p.1 * 0.72
                let isGreen = p.1 >= p.0 * 0.88 && p.1 > p.2 + 3.0 && luma < 150.0
                let isNeutralAppliance = (chroma < 28.0) || (luma < 64.0 && chroma < 28.0)
                if isPink || isGreen || isNeutralAppliance { continue }
            }
            // Protect countertop slab edge (thin band around y=552..565) gently lifted
            if y >= 552 && y <= 566 && isWalnutWood(p) {
                kl.set(x, y, min(220.0, p.0 * 1.05 + 8.0), min(200.0, p.1 * 1.14 + 12.0), min(180.0, p.2 * 1.24 + 14.0))
                continue
            }
            // Protect dining table chairs if any overlap left edge
            if x < 725 && y > 475 { continue }
            if isWalnutWood(p) || (y < 465 && luma < 145.0 && (p.0 - p.2) > 18.0) {
                let c = mapWalnutToCream(p, brightnessBoost: 2.0)
                kl.set(x, y, c.0, c.1, c.2)
                klMask[y * w + x] = true
            }
        }
    }
    kl = bilateralSmooth(kl, x0: 695, x1: 854, y0: 165, y1: 556, radius: 2, sigmaColor: 16.0) { x, y in
        klMask[y * w + x]
    }
    saveImage(kl, "pano-app/assets/scenes/kitchen/modified/l.jpg", quality: 0.94)

    // 3. kitchen/modified/b.jpg right dining wall strip (x: 855..999) + black baseboard -> slim walnut
    let kbOrig = loadImage("\(backupRoot)/kitchen/b.jpg")
    var kb = kbOrig
    for y in 0..<h {
        for x in 855..<w {
            let p = kbOrig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            let fx = smoothStep(855.0, 862.0, Double(x))
            // Black baseboard (y: 896..925) -> slim walnut
            if y >= 895 && y <= 926 && luma < 72.0 {
                let m = fx * (1.0 - smoothStep(48.0, 72.0, luma))
                let shade = max(0.65, min(1.20, luma / 32.0))
                kb.set(x, y, p.0 * (1.0 - m) + (82.0 * shade) * m, p.1 * (1.0 - m) + (50.0 * shade) * m, p.2 * (1.0 - m) + (33.0 * shade) * m)
            } else if luma > 150.0 && y < 900 {
                // Warm cold white wall gently to match bright creamy off-white dining wall
                let nr = min(244.0, p.0 * 1.01 + 2.0)
                let ng = min(238.0, p.1 * 0.985)
                let nb = min(226.0, p.2 * 0.93)
                kb.set(x, y, p.0 * (1.0 - fx) + nr * fx, p.1 * (1.0 - fx) + ng * fx, p.2 * (1.0 - fx) + nb * fx)
            }
        }
    }
    saveImage(kb, "pano-app/assets/scenes/kitchen/modified/b.jpg", quality: 0.94)
    print("Lightened sideboard in dining_hall/b.jpg, kitchen/l.jpg, and updated kitchen/b.jpg right wall strip")
}

func syncLivingL(backupRoot: String, diningLPath: String) {
    let orig = loadImage("\(backupRoot)/living_room/l.jpg")
    let dl = loadImage(diningLPath)
    var out = orig
    let w = orig.width, h = orig.height
    var mask = [Bool](repeating: false, count: w * h)

    // 1. Guest bathroom dry vanity entrance & dining pillar (x: 580..838, y: 352..620)
    // 1a. Warm cold stark-white dining pillar & vanity walls gently to bright low-saturation creamy off-white
    for y in 352...618 {
        let fy = smoothStep(352.0, 360.0, Double(y)) * (1.0 - smoothStep(614.0, 620.0, Double(y)))
        for x in 580...838 {
            let fx = smoothStep(580.0, 592.0, Double(x)) * (1.0 - smoothStep(828.0, 838.0, Double(x)))
            let p = orig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            let sat = max(p.0, max(p.1, p.2)) - min(p.0, min(p.1, p.2))
            // Only shift cool bright whites/grays (skip dark frames, brown vanity cabinet, green plant)
            if luma > 150.0 && sat < 26.0 {
                let a = fx * fy
                let nr = min(244.0, p.0 * 1.015 + 3.0)
                let ng = min(238.0, p.1 * 0.985 + 1.0)
                let nb = min(225.0, p.2 * 0.918)
                out.set(x, y, p.0 * (1.0 - a) + nr * a, p.1 * (1.0 - a) + ng * a, p.2 * (1.0 - a) + nb * a)
            }
        }
    }

    // 1b. Replace cold gray aluminum ceiling grid & square panel (x: 632..727, y: 354..413) with bright seamless warm-white flat ceiling
    for y in 354...412 {
        let gy = (Double(y) - 354.0) / 58.0
        for x in 632...727 {
            let gx = (Double(x) - 632.0) / 95.0
            // Soft edge feather so soffit beam boundary looks crisp and natural
            let edge = smoothStep(632.0, 637.0, Double(x)) * (1.0 - smoothStep(721.0, 727.0, Double(x)))
                * smoothStep(354.0, 360.0, Double(y)) * (1.0 - smoothStep(405.0, 412.0, Double(y)))
            if edge <= 0.01 { continue }
            let baseR = 224.0 - gy * 10.0 + (gx - 0.5) * 4.0
            let baseG = 216.0 - gy * 10.0 + (gx - 0.5) * 4.0
            let baseB = 200.0 - gy * 9.0 + (gx - 0.5) * 3.0
            // Tiny centered soft warm-white recessed round downlight at (683, 376)
            let dx = (Double(x) - 683.0) / 6.5
            let dy = (Double(y) - 376.0) / 4.2
            let d2 = dx * dx + dy * dy
            let glow = exp(-d2 * 0.14) * 14.0
            let disc = 1.0 - smoothStep(0.75, 1.25, sqrt(d2))
            let tr = min(255.0, baseR + glow + disc * 38.0)
            let tg = min(255.0, baseG + glow * 0.92 + disc * 34.0)
            let tb = min(255.0, baseB + glow * 0.72 + disc * 24.0)
            let cur = out.get(x, y)
            out.set(x, y, cur.0 * (1.0 - edge) + tr * edge, cur.1 * (1.0 - edge) + tg * edge, cur.2 * (1.0 - edge) + tb * edge)
        }
    }

    // 1c. Recolor black bathroom door frame (633..682, 415..592) & handle -> slim American walnut & champagne brass
    for y in 415...593 {
        for x in 633...682 {
            let p = orig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            // Black door handle around (x: 660..677, y: 505..520)
            if x >= 659 && x <= 677 && y >= 505 && y <= 520 && luma < 85.0 {
                let m = 1.0 - smoothStep(52.0, 85.0, luma)
                out.set(x, y, p.0 * (1.0 - m) + 178.0 * m, p.1 * (1.0 - m) + 150.0 * m, p.2 * (1.0 - m) + 104.0 * m)
                continue
            }
            if luma < 105.0 {
                let m = 1.0 - smoothStep(68.0, 105.0, luma)
                let shade = max(0.75, min(1.25, luma / 42.0))
                out.set(x, y, p.0 * (1.0 - m) + (88.0 * shade) * m, p.1 * (1.0 - m) + (55.0 * shade) * m, p.2 * (1.0 - m) + (36.0 * shade) * m)
            } else if x >= 638 && x <= 676 && y >= 421 && y <= 588 {
                // Warm cool gray fluted glass gently to match bright creamy glass
                out.set(x, y, min(242.0, p.0 * 1.04 + 6.0), min(236.0, p.1 * 1.01 + 4.0), min(222.0, p.2 * 0.94))
            }
        }
    }

    // 1d. Recolor black fluted-glass partition frame (719..798, 361..517) -> slim American walnut
    for y in 361...517 {
        for x in 719...798 {
            let p = orig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            if luma < 105.0 {
                let m = 1.0 - smoothStep(68.0, 105.0, luma)
                let shade = max(0.75, min(1.25, luma / 42.0))
                out.set(x, y, p.0 * (1.0 - m) + (88.0 * shade) * m, p.1 * (1.0 - m) + (55.0 * shade) * m, p.2 * (1.0 - m) + (36.0 * shade) * m)
            } else if x >= 725 && x <= 792 && y >= 367 && y <= 510 {
                out.set(x, y, min(244.0, p.0 * 1.03 + 4.0), min(238.0, p.1 * 1.00 + 2.0), min(224.0, p.2 * 0.93))
            }
        }
    }

    // 1e. Recolor harsh black baseboards (dining pillar & vanity wall) -> slim American walnut
    for y in 588...619 {
        for x in 593...837 {
            let inPillar = (x >= 593 && x <= 641 && y >= 588 && y <= 618)
            let inVanity = (x >= 724 && x <= 837 && y >= 598 && y <= 618)
            if !inPillar && !inVanity { continue }
            let p = orig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            if luma < 95.0 {
                let m = 1.0 - smoothStep(58.0, 95.0, luma)
                let shade = max(0.72, min(1.22, luma / 38.0))
                out.set(x, y, p.0 * (1.0 - m) + (86.0 * shade) * m, p.1 * (1.0 - m) + (53.0 * shade) * m, p.2 * (1.0 - m) + (35.0 * shade) * m)
            }
        }
    }

    // 2. Distant dining room (x: 440..610, y: 425..618)
    // 2a. Cleanly erase dark linear dining pendant bar (x: 468..576, y: 430..441) via vertical background interpolation
    for x in 466...578 {
        let pTop = out.get(x, 428)
        let pBot = out.get(x, 443)
        for y in 429...442 {
            let t = Double(y - 428) / 15.0
            let bgR = pTop.0 * (1.0 - t) + pBot.0 * t
            let bgG = pTop.1 * (1.0 - t) + pBot.1 * t
            let bgB = pTop.2 * (1.0 - t) + pBot.2 * t
            let edgeX = smoothStep(466.0, 470.0, Double(x)) * (1.0 - smoothStep(574.0, 578.0, Double(x)))
            let cur = out.get(x, y)
            out.set(x, y, cur.0 * (1.0 - edgeX) + bgR * edgeX, cur.1 * (1.0 - edgeX) + bgG * edgeX, cur.2 * (1.0 - edgeX) + bgB * edgeX)
        }
    }
    // 2b. Composite crisp scaled 3-globe champagne-brass pendant over the dining table (centered at x=520, y=432)
    // Sample directly from dining_hall/modified/l.jpg (globes live at x: 225..500, y: 265..345)
    let dstW = 104, dstH = 30
    let dstX0 = 468, dstY0 = 418
    for dy in 0..<dstH {
        for dx in 0..<dstW {
            let fx = 222.0 + Double(dx) / Double(dstW - 1) * 282.0
            let fy = 264.0 + Double(dy) / Double(dstH - 1) * 80.0
            let sp = dl.sampleBilinear(fx, fy)
            // Keep bright milk-white globes + slim champagne-brass horizontal rod, skip bright cream background wall
            let isGlobe = sp.0 > 240.0 && sp.1 > 235.0 && sp.2 > 220.0
            let isBrassRod = fy >= 266.0 && fy <= 284.0 && (sp.0 - sp.2) > 22.0 && sp.0 < 230.0
            if !isGlobe && !isBrassRod { continue }
            let tx = dstX0 + dx, ty = dstY0 + dy
            let cur = out.get(tx, ty)
            let a = isGlobe ? 0.92 : 0.78
            out.set(tx, ty, cur.0 * (1.0 - a) + sp.0 * a, cur.1 * (1.0 - a) + sp.1 * a, cur.2 * (1.0 - a) + sp.2 * a)
        }
    }
    // Draw clean slim champagne-brass rod & 2 hairline vertical suspension wires connecting to ceiling
    for x in 482...558 {
        let cur = out.get(x, 426)
        out.set(x, 426, cur.0 * 0.25 + 178.0 * 0.75, cur.1 * 0.25 + 150.0 * 0.75, cur.2 * 0.25 + 104.0 * 0.75)
    }
    for y in 360...426 {
        for wx in [487, 553] {
            let cur = out.get(wx, y)
            out.set(wx, y, cur.0 * 0.55 + 172.0 * 0.45, cur.1 * 0.55 + 146.0 * 0.45, cur.2 * 0.55 + 104.0 * 0.45)
        }
    }

    // 2c. Recolor distant white marble dining table top (x: 454..582, y: 525..538) -> slim American walnut
    // (Trimmed at x=582 so it never spills onto the white dining pillar!)
    for y in 524...538 {
        for x in 454...582 {
            let p = orig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            let sat = max(p.0, max(p.1, p.2)) - min(p.0, min(p.1, p.2))
            if luma > 130.0 && luma < 245.0 && sat < 35.0 {
                let shade = max(0.75, min(1.18, luma / 195.0))
                out.set(x, y, 108.0 * shade, 70.0 * shade, 46.0 * shade)
            }
        }
    }

    // 2d. Distant chairs: left chair (x: 472..528, y: 536..584) -> muted olive-green; right chair (x: 538..582, y: 536..584) -> warm cream-white
    for y in 536...585 {
        for x in 472...528 {
            let p = orig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            if luma > 40.0 && luma < 148.0 && (p.0 - p.2) > 16.0 {
                let shade = max(0.68, min(1.25, luma / 96.0))
                out.set(x, y, 102.0 * shade, 108.0 * shade, 70.0 * shade)
            }
        }
        for x in 538...582 {
            let p = orig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            let sat = max(p.0, max(p.1, p.2)) - min(p.0, min(p.1, p.2))
            if luma > 105.0 && luma < 185.0 && sat < 28.0 {
                out.set(x, y, min(232.0, p.0 * 1.12 + 24.0), min(224.0, p.1 * 1.10 + 22.0), min(208.0, p.2 * 1.06 + 18.0))
            }
        }
    }
    // Smooth the tiny horizontal smudge on the cream chair back (x: 544..574, y: 556..568)
    for y in 555...569 {
        let pTop = out.get(558, 551)
        for x in 544...574 {
            let cur = out.get(x, y)
            let l = (cur.0 + cur.1 + cur.2) / 3.0
            if l < 175.0 && l > 70.0 {
                out.set(x, y, pTop.0 * 0.96, pTop.1 * 0.96, pTop.2 * 0.96)
            }
        }
    }

    // 3. Mid-ground left sideboard (x: 288..390, y: 350..532) -> match warm cream dining_hall/modified/b.jpg
    for y in 350...532 {
        for x in 288...390 {
            let p = orig.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0
            let chroma = p.0 - p.2
            // Protect arched rattan glimmer around (x: 342..365, y: 372..442)
            if x >= 338 && x <= 368 && y >= 372 && y <= 442 && luma > 125.0 && chroma > 36.0 {
                out.set(x, y, min(238.0, p.0 * 1.03 + 5.0), min(228.0, p.1 * 1.08 + 9.0), min(210.0, p.2 * 1.18 + 13.0))
                continue
            }
            // Protect flowers/kettle/coffee machine in lower backsplash (y: 468..524) via tight color check
            if y >= 468 && y <= 524 {
                let isPink = p.0 > 148.0 && (p.0 - p.1) > 16.0 && p.2 > p.1 * 0.72
                let isGreen = p.1 >= p.0 * 0.88 && p.1 > p.2 + 3.0 && luma < 150.0
                if chroma < 16.0 || isPink || isGreen { continue }
            }
            // Slim walnut countertop (y: 522..532) gently lifted
            if y >= 522 && y <= 532 && isWalnutWood(p) {
                out.set(x, y, min(215.0, p.0 * 1.06 + 8.0), min(195.0, p.1 * 1.14 + 12.0), min(176.0, p.2 * 1.24 + 14.0))
                continue
            }
            // Skip bright white ceiling right above sideboard top edge
            if y < 362 && luma > 165.0 { continue }
            // Heavy dark walnut upper doors + side panel + backsplash -> warm matte cream matching lower cabinet
            if isWalnutWood(p) || (chroma > 18.0 && p.0 > p.1 * 1.04 && x >= 292 && x <= 386 && y >= 358 && y <= 521) {
                let boost = (y >= 458 && y <= 521) ? 14.0 : 4.0
                let c = mapWalnutToCream(p, brightnessBoost: boost)
                out.set(x, y, c.0, c.1, c.2)
                mask[y * w + x] = true
            }
        }
    }
    out = bilateralSmooth(out, x0: 288, x1: 390, y0: 350, y1: 524, radius: 2, sigmaColor: 16.0) { x, y in
        mask[y * w + x]
    }

    saveImage(out, "pano-app/assets/scenes/living_room/modified/l.jpg", quality: 0.94)
    print("Synced living_room/modified/l.jpg (vanity entrance, dining room, and lightened sideboard)")
}

private func smooth1DRGB(_ raw: [(Double, Double, Double)], radius: Int) -> [(Double, Double, Double)] {
    let n = raw.count
    var out = raw
    for i in 0..<n {
        let lo = max(0, i - radius)
        let hi = min(n - 1, i + radius)
        var sr = 0.0, sg = 0.0, sb = 0.0
        for j in lo...hi {
            sr += raw[j].0; sg += raw[j].1; sb += raw[j].2
        }
        let c = Double(hi - lo + 1)
        out[i] = (sr / c, sg / c, sb / c)
    }
    return out
}

private func sampleTopEdgeProfile(_ img: RGBImage, reverse: Bool, rowStart: Int = 2, rowEnd: Int = 12, minLuma: Double = 155.0, smoothRadius: Int = 20) -> [(Double, Double, Double)] {
    let w = img.width
    var raw = [(Double, Double, Double)?](repeating: nil, count: w)
    for i in 0..<w {
        let sx = reverse ? (w - 1 - i) : i
        var sr = 0.0, sg = 0.0, sb = 0.0, c = 0.0
        for y in rowStart...min(rowEnd, img.height - 1) {
            let p = img.get(sx, y)
            if (p.0 + p.1 + p.2) / 3.0 >= minLuma {
                sr += p.0; sg += p.1; sb += p.2; c += 1.0
            }
        }
        if c > 0 {
            raw[i] = (sr / c, sg / c, sb / c)
        }
    }
    // Fill any gaps from nearest valid sample
    var filled = [(Double, Double, Double)](repeating: (205, 198, 188), count: w)
    var lastValid: (Double, Double, Double)? = nil
    for i in 0..<w {
        if let v = raw[i] {
            lastValid = v
            filled[i] = v
        } else if let lv = lastValid {
            filled[i] = lv
        }
    }
    var nextValid: (Double, Double, Double)? = nil
    for i in stride(from: w - 1, through: 0, by: -1) {
        if let v = raw[i] {
            nextValid = v
        } else if raw[i] == nil {
            if let nv = nextValid {
                if lastValid == nil {
                    filled[i] = nv
                } else {
                    filled[i] = ((filled[i].0 + nv.0) * 0.5, (filled[i].1 + nv.1) * 0.5, (filled[i].2 + nv.2) * 0.5)
                }
            }
        }
    }
    return smooth1DRGB(filled, radius: smoothRadius)
}

private func boxBlurRGB(_ src: RGBImage, radius: Int) -> RGBImage {
    let w = src.width, h = src.height
    var horiz = [Double](repeating: 0.0, count: w * h * 3)
    let d = Double(2 * radius + 1)
    for y in 0..<h {
        var sr = 0.0, sg = 0.0, sb = 0.0
        for dx in -radius...radius {
            let p = src.get(min(max(dx, 0), w - 1), y)
            sr += p.0; sg += p.1; sb += p.2
        }
        for x in 0..<w {
            let idx = (y * w + x) * 3
            horiz[idx] = sr / d
            horiz[idx + 1] = sg / d
            horiz[idx + 2] = sb / d
            let pOut = src.get(min(max(x - radius, 0), w - 1), y)
            let pIn = src.get(min(max(x + radius + 1, 0), w - 1), y)
            sr += pIn.0 - pOut.0
            sg += pIn.1 - pOut.1
            sb += pIn.2 - pOut.2
        }
    }
    var out = RGBImage(width: w, height: h)
    for x in 0..<w {
        var sr = 0.0, sg = 0.0, sb = 0.0
        for dy in -radius...radius {
            let idx = (min(max(dy, 0), h - 1) * w + x) * 3
            sr += horiz[idx]; sg += horiz[idx + 1]; sb += horiz[idx + 2]
        }
        for y in 0..<h {
            out.set(x, y, sr / d, sg / d, sb / d)
            let idxOut = (min(max(y - radius, 0), h - 1) * w + x) * 3
            let idxIn = (min(max(y + radius + 1, 0), h - 1) * w + x) * 3
            sr += horiz[idxIn] - horiz[idxOut]
            sg += horiz[idxIn + 1] - horiz[idxOut + 1]
            sb += horiz[idxIn + 2] - horiz[idxOut + 2]
        }
    }
    return out
}

private func evalCoons(
    u: Double,
    v: Double,
    top: (Double, Double, Double),
    bot: (Double, Double, Double),
    left: (Double, Double, Double),
    right: (Double, Double, Double),
    tl: (Double, Double, Double),
    tr: (Double, Double, Double),
    bl: (Double, Double, Double),
    br: (Double, Double, Double)
) -> (Double, Double, Double) {
    let omU = 1.0 - u, omV = 1.0 - v
    func ch(_ t: Double, _ b: Double, _ l: Double, _ r: Double, _ c00: Double, _ c10: Double, _ c01: Double, _ c11: Double) -> Double {
        let linH = omU * l + u * r
        let linV = omV * t + v * b
        let bilin = omU * omV * c00 + u * omV * c10 + omU * v * c01 + u * v * c11
        return linH + linV - bilin
    }
    return (
        ch(top.0, bot.0, left.0, right.0, tl.0, tr.0, bl.0, br.0),
        ch(top.1, bot.1, left.1, right.1, tl.1, tr.1, bl.1, br.1),
        ch(top.2, bot.2, left.2, right.2, tl.2, tr.2, bl.2, br.2)
    )
}

private func addRGB(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> (Double, Double, Double) {
    (a.0 + b.0, a.1 + b.1, a.2 + b.2)
}

private func subRGB(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> (Double, Double, Double) {
    (a.0 - b.0, a.1 - b.1, a.2 - b.2)
}

private func lerpRGB(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> (Double, Double, Double) {
    (a.0 * (1.0 - t) + b.0 * t, a.1 * (1.0 - t) + b.1 * t, a.2 * (1.0 - t) + b.2 * t)
}

private func clampDelta(_ v: Double, _ limit: Double) -> Double {
    max(-limit, min(limit, v))
}

private func avgProfileSlice(_ prof: [(Double, Double, Double)], _ start: Int, _ end: Int) -> (Double, Double, Double) {
    let lo = max(0, start), hi = min(prof.count - 1, end)
    var sr = 0.0, sg = 0.0, sb = 0.0
    for i in lo...hi { sr += prof[i].0; sg += prof[i].1; sb += prof[i].2 }
    let c = Double(hi - lo + 1)
    return (sr / c, sg / c, sb / c)
}

private func avgRectRGB(_ img: RGBImage, x0: Int, x1: Int, y0: Int, y1: Int, minLuma: Double = 0.0) -> (Double, Double, Double) {
    var sr = 0.0, sg = 0.0, sb = 0.0, c = 0.0
    for y in max(0, y0)...min(img.height - 1, y1) {
        for x in max(0, x0)...min(img.width - 1, x1) {
            let p = img.get(x, y)
            if (p.0 + p.1 + p.2) / 3.0 >= minLuma {
                sr += p.0; sg += p.1; sb += p.2; c += 1.0
            }
        }
    }
    return c > 0 ? (sr / c, sg / c, sb / c) : (200, 195, 185)
}

func fixCeilU(sceneType: String, backupUPath: String, modDir: String) {
    let backupU = loadImage(backupUPath)
    let fImg = loadImage("\(modDir)/f.jpg")
    let bImg = loadImage("\(modDir)/b.jpg")
    let rImg = loadImage("\(modDir)/r.jpg")
    let lImg = loadImage("\(modDir)/l.jpg")
    let w = backupU.width
    let h = backupU.height

    let topProf = sampleTopEdgeProfile(bImg, reverse: true)   // u.T <-> b.T reversed
    let botProf = sampleTopEdgeProfile(fImg, reverse: false)  // u.B <-> f.T
    let rightProf = sampleTopEdgeProfile(rImg, reverse: true) // u.R <-> r.T reversed
    let leftProf = sampleTopEdgeProfile(lImg, reverse: false) // u.L <-> l.T

    let blurU = boxBlurRGB(backupU, radius: 20)
    var out = backupU

    if sceneType == "dining_hall" {
        // Region 1: Main living/hall ceiling (x: 334..999, y: 0..999)
        let xStart1 = 334
        let tl1 = topProf[xStart1]
        let bl1 = botProf[xStart1]
        let tr1 = lerpRGB(topProf[w - 1], rightProf[0], 0.5)
        let br1 = lerpRGB(botProf[w - 1], rightProf[h - 1], 0.5)

        var r1Top = topProf
        var r1Bot = botProf
        var r1Right = rightProf
        for x in xStart1..<w {
            let distR = Double(w - 1 - x)
            if distR < 48.0 {
                let s = 1.0 - smoothStep(0.0, 48.0, distR)
                r1Top[x] = lerpRGB(r1Top[x], tr1, s)
                r1Bot[x] = lerpRGB(r1Bot[x], br1, s)
            }
        }
        for y in 0..<h {
            let distT = Double(y)
            let distB = Double(h - 1 - y)
            if distT < 48.0 {
                let s = 1.0 - smoothStep(0.0, 48.0, distT)
                r1Right[y] = lerpRGB(r1Right[y], tr1, s)
            }
            if distB < 48.0 {
                let s = 1.0 - smoothStep(0.0, 48.0, distB)
                r1Right[y] = lerpRGB(r1Right[y], br1, s)
            }
        }

        // Region 2: Dividing soffit beam & double-line ceiling molding (x: 177..333)
        let beamTopTarget = avgProfileSlice(topProf, 205, 280)
        let beamBotTarget = avgProfileSlice(botProf, 205, 280)
        let beamTopBase = avgRectRGB(backupU, x0: 205, x1: 280, y0: 40, y1: 100, minLuma: 155.0)
        let beamBotBase = avgRectRGB(backupU, x0: 205, x1: 280, y0: 880, y1: 940, minLuma: 155.0)
        let dBeamTop = subRGB(beamTopTarget, beamTopBase)
        let dBeamBot = subRGB(beamBotTarget, beamBotBase)
        func deltaBeam(_ y: Int) -> (Double, Double, Double) {
            lerpRGB(dBeamTop, dBeamBot, Double(y) / Double(h - 1))
        }

        // Region 3: Dining ceiling tray (x: 0..176, y: 0..624)
        var rawLeftBase = [(Double, Double, Double)](repeating: (200, 195, 185), count: h)
        for y in 0..<h {
            rawLeftBase[y] = avgRectRGB(backupU, x0: 6, x1: 22, y0: max(0, y - 4), y1: min(h - 1, y + 4), minLuma: 155.0)
        }
        let smoothLeftBase = smooth1DRGB(rawLeftBase, radius: 18)
        var dLeft = [(Double, Double, Double)](repeating: (0, 0, 0), count: h)
        for y in 0..<h {
            dLeft[y] = subRGB(leftProf[y], smoothLeftBase[y])
        }
        dLeft = smooth1DRGB(dLeft, radius: 16)

        var rawTopBase = [(Double, Double, Double)](repeating: (200, 195, 185), count: w)
        for x in 0..<180 {
            rawTopBase[x] = avgRectRGB(backupU, x0: max(0, x - 4), x1: min(w - 1, x + 4), y0: 6, y1: 22, minLuma: 155.0)
        }
        let smoothTopBase = smooth1DRGB(rawTopBase, radius: 14)
        var dTop = [(Double, Double, Double)](repeating: (0, 0, 0), count: w)
        for x in 0..<180 {
            dTop[x] = subRGB(topProf[x], smoothTopBase[x])
        }
        dTop = smooth1DRGB(dTop, radius: 12)

        // Snap corner delta between dLeft[0] and dTop[0]
        let dTL = lerpRGB(dLeft[0], dTop[0], 0.5)
        let dTR = deltaBeam(0)
        let dBL = dLeft[624]
        let dBR = deltaBeam(624)
        for x in 0...176 {
            let ux = Double(x) / 176.0
            if ux < 0.2 { dTop[x] = lerpRGB(dTL, dTop[x], smoothStep(0.0, 0.2, ux)) }
            if ux > 0.8 { dTop[x] = lerpRGB(dTop[x], dTR, smoothStep(0.8, 1.0, ux)) }
        }
        for y in 0...624 {
            let vy = Double(y) / 624.0
            if vy < 0.12 { dLeft[y] = lerpRGB(dTL, dLeft[y], smoothStep(0.0, 0.12, vy)) }
        }

        // Fill all pixels cleanly
        for y in 0..<h {
            let v1 = Double(y) / Double(h - 1)
            let left1 = lerpRGB(tl1, bl1, v1)
            let dB = deltaBeam(y)
            let origRow = backupU
            for x in 0..<w {
                let pOrig = origRow.get(x, y)
                let pBlur = blurU.get(x, y)

                // Compute Region 1 Coons color if x >= 330
                var c1 = pOrig
                if x >= xStart1 - 4 {
                    let u1 = max(0.0, min(1.0, Double(x - xStart1) / Double(w - 1 - xStart1)))
                    let base1 = evalCoons(u: u1, v: v1, top: r1Top[x], bot: r1Bot[x], left: left1, right: r1Right[y], tl: tl1, tr: tr1, bl: bl1, br: br1)
                    let edgeFade = smoothStep(0.0, 24.0, Double(x - xStart1))
                        * smoothStep(0.0, 24.0, Double(w - 1 - x))
                        * smoothStep(0.0, 24.0, Double(y))
                        * smoothStep(0.0, 24.0, Double(h - 1 - y))
                    let gr = clampDelta(pOrig.0 - pBlur.0, 4.0 / 0.35) * 0.35 * edgeFade
                    let gg = clampDelta(pOrig.1 - pBlur.1, 4.0 / 0.35) * 0.35 * edgeFade
                    let gb = clampDelta(pOrig.2 - pBlur.2, 4.0 / 0.35) * 0.35 * edgeFade
                    c1 = (base1.0 + gr, base1.1 + gg, base1.2 + gb)
                }

                // Compute Region 2 soffit+molding color
                let c2 = addRGB(pOrig, dB)

                if x >= xStart1 + 2 {
                    out.set(x, y, c1.0, c1.1, c1.2)
                } else if x >= xStart1 - 3 {
                    let a = smoothStep(Double(xStart1 - 3), Double(xStart1 + 2), Double(x))
                    let c = lerpRGB(c2, c1, a)
                    out.set(x, y, c.0, c.1, c.2)
                } else if x >= 177 {
                    out.set(x, y, c2.0, c2.1, c2.2)
                } else {
                    // x: 0..176
                    let beamY = 870.0 - (Double(x) / 175.0) * 130.0
                    let ux = Double(x) / 176.0
                    var cLeft = pOrig
                    if y <= 624 {
                        let vy = Double(y) / 624.0
                        let dTray = evalCoons(u: ux, v: vy, top: dTop[x], bot: lerpRGB(dBL, dBR, ux), left: dLeft[y], right: deltaBeam(y), tl: dTL, tr: dTR, bl: dBL, br: dBR)
                        cLeft = addRGB(pOrig, dTray)
                    } else {
                        let dMid = lerpRGB(dLeft[y], dB, smoothStep(0.0, 1.0, ux))
                        cLeft = addRGB(pOrig, dMid)
                    }
                    // Below diagonal vanity beam: seamless cream vanity ceiling matching botProf & leftProf
                    if Double(y) >= beamY - 5.0 {
                        let belowA = smoothStep(beamY - 5.0, beamY + 3.0, Double(y))
                        let vanBot = botProf[x]
                        let vanLeft = leftProf[y]
                        let vanR = botProf[195]
                        let cVan = lerpRGB(vanLeft, lerpRGB(vanBot, vanR, Double(x) / 210.0), Double(x) / 195.0 * 0.6 + 0.4 * (Double(y) - 740.0) / 259.0)
                        cLeft = lerpRGB(cLeft, cVan, belowA)
                    }
                    // Softly feather right edge of tray/beam sliver into x=177
                    if x >= 174 {
                        let fx = smoothStep(174.0, 177.0, Double(x))
                        cLeft = lerpRGB(cLeft, c2, fx)
                    }
                    out.set(x, y, cLeft.0, cLeft.1, cLeft.2)
                }
            }
        }
        // Smooth vanity ceiling sliver right extension (x: 177..212 below beamY)
        for y in 720..<h {
            for x in 177..<212 {
                let beamY = 870.0 - (Double(x) / 175.0) * 130.0
                let belowA = smoothStep(beamY - 5.0, beamY + 3.0, Double(y))
                let rightFade = 1.0 - smoothStep(192.0, 212.0, Double(x))
                let alpha = belowA * rightFade
                if alpha <= 0.001 { continue }
                let pCur = out.get(x, y)
                let cVan = lerpRGB(leftProf[y], botProf[x], 0.5 + 0.5 * Double(y - 720) / Double(h - 1 - 720))
                let c = lerpRGB(pCur, cVan, alpha)
                out.set(x, y, c.0, c.1, c.2)
            }
        }
    } else if sceneType == "living_room" {
        // Flat ceiling x: 0..932, double-line molding x: 933..999
        let xEnd1 = 932
        let tl1 = lerpRGB(topProf[0], leftProf[0], 0.5)
        let bl1 = lerpRGB(botProf[0], leftProf[h - 1], 0.5)
        let tr1 = topProf[xEnd1]
        let br1 = botProf[xEnd1]

        var r1Top = topProf
        var r1Bot = botProf
        var r1Left = leftProf
        for x in 0...xEnd1 {
            if x < 48 {
                let s = 1.0 - smoothStep(0.0, 48.0, Double(x))
                r1Top[x] = lerpRGB(r1Top[x], tl1, s)
                r1Bot[x] = lerpRGB(r1Bot[x], bl1, s)
            }
        }
        for y in 0..<h {
            if y < 48 {
                let s = 1.0 - smoothStep(0.0, 48.0, Double(y))
                r1Left[y] = lerpRGB(r1Left[y], tl1, s)
            }
            if h - 1 - y < 48 {
                let s = 1.0 - smoothStep(0.0, 48.0, Double(h - 1 - y))
                r1Left[y] = lerpRGB(r1Left[y], bl1, s)
            }
        }

        // Smooth delta for right molding strip (x: 933..999) matching r.T
        var rawRightBase = [(Double, Double, Double)](repeating: (205, 200, 192), count: h)
        for y in 0..<h {
            rawRightBase[y] = avgRectRGB(backupU, x0: 980, x1: 998, y0: max(0, y - 4), y1: min(h - 1, y + 4), minLuma: 155.0)
        }
        let smoothRightBase = smooth1DRGB(rawRightBase, radius: 18)
        var dRight = [(Double, Double, Double)](repeating: (0, 0, 0), count: h)
        for y in 0..<h {
            dRight[y] = subRGB(rightProf[y], smoothRightBase[y])
        }
        dRight = smooth1DRGB(dRight, radius: 16)

        for y in 0..<h {
            let v1 = Double(y) / Double(h - 1)
            let right1 = lerpRGB(tr1, br1, v1)
            let dR = dRight[y]
            for x in 0..<w {
                let pOrig = backupU.get(x, y)
                let pBlur = blurU.get(x, y)
                let c2 = addRGB(pOrig, dR)
                if x <= xEnd1 + 3 {
                    let u1 = max(0.0, min(1.0, Double(x) / Double(xEnd1)))
                    let base1 = evalCoons(u: u1, v: v1, top: r1Top[x], bot: r1Bot[x], left: r1Left[y], right: right1, tl: tl1, tr: tr1, bl: bl1, br: br1)
                    // Pure smooth matte ceiling (omit original/u.jpg high-frequency residual so old chandelier rings never ghost)
                    let c1 = base1
                    if x >= xEnd1 - 2 {
                        let a = smoothStep(Double(xEnd1 - 2), Double(xEnd1 + 3), Double(x))
                        let c = lerpRGB(c1, c2, a)
                        out.set(x, y, c.0, c.1, c.2)
                    } else {
                        out.set(x, y, c1.0, c1.1, c1.2)
                    }
                } else {
                    out.set(x, y, c2.0, c2.1, c2.2)
                }
            }
        }
    } else {
        fputs("Unsupported scene_type for fix-ceil-u: \(sceneType)\n", stderr)
        exit(1)
    }

    saveImage(out, "\(modDir)/u.jpg", quality: 0.94)
    print("Fixed ceiling continuity for \(sceneType) -> \(modDir)/u.jpg")
}

func addTVWallWash(inPath: String, outPath: String) {
    let img = loadImage(inPath)
    var out = img
    let w = img.width, h = img.height

    func softKnee(_ v: Double) -> Double {
        if v <= 238.0 { return max(0.0, v) }
        // Gentle roll-off between 238 and 255 so highlights stay creamy rather than clipping yellow
        let t = (v - 238.0) / 38.0
        return min(255.0, 238.0 + 17.0 * (1.0 - exp(-t * 1.45)))
    }

    for y in 224..<h {
        let dy = Double(y) - 227.0
        let gCore = exp(-0.5 * pow((Double(y) - 230.0) / 4.8, 2.0))
        let gMid = exp(-max(0.0, dy) / 72.0) * smoothStep(225.0, 229.0, Double(y))
        let gTail = exp(-max(0.0, dy) / 195.0) * smoothStep(225.0, 231.0, Double(y))
        if gCore < 0.002 && gMid < 0.002 && gTail < 0.002 { continue }

        for x in 20..<916 {
            let horizMask = smoothStep(20.0, 90.0, Double(x)) * (1.0 - smoothStep(885.0, 916.0, Double(x)))
            if horizMask <= 0.001 { continue }

            let p = img.get(x, y)
            let luma = (p.0 + p.1 + p.2) / 3.0

            // Strictly exclude TV screen rectangle
            let inTV = smoothStep(316.0, 322.0, Double(x))
                * (1.0 - smoothStep(678.0, 684.0, Double(x)))
                * smoothStep(370.0, 376.0, Double(y))
                * (1.0 - smoothStep(582.0, 588.0, Double(y)))
            let tvExclude = 1.0 - inTV

            // Smoothly exclude pendulum clock round dial so dial face stays clean white/cream
            let cdx = Double(x) - 211.0
            let cdy = Double(y) - 344.0
            let clockDist = sqrt(cdx * cdx + cdy * cdy)
            let clockExclude = smoothStep(27.0, 37.0, clockDist)

            let isBright = smoothStep(162.0, 192.0, luma)
            let notGreen = smoothStep(-4.0, 4.0, p.0 - p.1)
            let warmNeutral = 1.0 - smoothStep(36.0, 54.0, max(0.0, p.0 - p.2))
            let wallMask = isBright * notGreen * warmNeutral * tvExclude * clockExclude

            let effCore = wallMask * horizMask * gCore
            let effWash = (0.12 * tvExclude * clockExclude + 0.88 * wallMask) * horizMask

            let dr = 46.0 * effCore + (30.0 * gMid + 10.0 * gTail) * effWash
            let dg = 27.0 * effCore + (15.0 * gMid + 5.0 * gTail) * effWash
            let db = 2.0 * effCore + (-8.0 * gMid - 2.0 * gTail) * effWash

            out.set(x, y, softKnee(p.0 + dr), softKnee(p.1 + dg), softKnee(p.2 + db))
        }
    }

    // Touch zero pixels outside [20..916, 224..<h] so all 4 cubemap edges remain pixel-identical
    _ = w
    saveImage(out, outPath, quality: 0.94)
    print("Added warm ceiling wall-wash LED strip -> \(outPath)")
}

func usage() -> Never {
    fputs("""
    Usage:
      seam_tools extract <scene_dir> <yaw_deg> <pitch_deg> <fov_deg> <size> <out.png>
      seam_tools project <scene_dir> <edited_img> <yaw_deg> <pitch_deg> <fov_deg> <x0> <y0> <x1> <y1> <feather>
      seam_tools restore-shell <orig_dir> <mod_dir> <scene>
      seam_tools harmonize <scene_dir> <band_px>
      seam_tools resize <in_img> <out_jpg> <size>
      seam_tools blend-rect <base_img> <overlay_img> <out_jpg> <x0> <y0> <x1> <y1> <feather> [invert]
      seam_tools polish-vanity-b <b_jpg>
      seam_tools polish-dining <backup_dir> <mod_dir>
      seam_tools synth-bath-bd <orig_dir> <mod_dir> <limestone_ref_jpg>
      seam_tools lighten-sideboard <backup_root>
      seam_tools sync-living-l <backup_root> <dining_l_jpg>
      seam_tools fix-ceil-u <scene_type> <backup_u_jpg> <mod_dir>
      seam_tools add-tv-wallwash <in_jpg> <out_jpg>
      seam_tools audit <scene_dir> <label> <out_prefix>
    """, stderr)
    exit(1)
}

let args = CommandLine.arguments
if args.count < 2 { usage() }
let cmd = args[1]

switch cmd {
case "extract":
    if args.count < 8 { usage() }
    let cube = loadCubemap(args[2])
    let yaw = Double(args[3])!
    let pitch = Double(args[4])!
    let fov = Double(args[5])!
    let sz = Int(args[6])!
    let img = extractView(cube, yawDeg: yaw, pitchDeg: pitch, fovDeg: fov, width: sz, height: sz)
    saveImage(img, args[7])
    print("Extracted \(args[7]) (\(sz)x\(sz))")

case "project":
    if args.count < 12 { usage() }
    var cube = loadCubemap(args[2])
    let edited = loadImage(args[3])
    let yaw = Double(args[4])!
    let pitch = Double(args[5])!
    let fov = Double(args[6])!
    let x0 = Double(args[7])!
    let y0 = Double(args[8])!
    let x1 = Double(args[9])!
    let y1 = Double(args[10])!
    let feather = Double(args[11])!
    projectEdited(cube: &cube, edited: edited, yawDeg: yaw, pitchDeg: pitch, fovDeg: fov, x0: x0, y0: y0, x1: x1, y1: y1, feather: feather)
    saveCubemap(cube, args[2], quality: 0.94)
    print("Projected \(args[3]) onto \(args[2])")

case "restore-shell":
    if args.count < 5 { usage() }
    restoreShell(origDir: args[2], modDir: args[3], scene: args[4])

case "harmonize":
    if args.count < 4 { usage() }
    var cube = loadCubemap(args[2])
    let band = Int(args[3])!
    harmonizeCube(&cube, bandPx: band, passes: 2)
    saveCubemap(cube, args[2], quality: 0.94)
    print("Harmonized \(args[2]) (band=\(band)px)")

case "resize":
    if args.count < 5 { usage() }
    let img = loadImage(args[2])
    let sz = Int(args[4])!
    let out = resizeImage(img, width: sz, height: sz)
    saveImage(out, args[3], quality: 0.94)
    print("Resized \(args[2]) -> \(args[3]) (\(sz)x\(sz))")

case "blend-rect":
    if args.count < 10 { usage() }
    let base = loadImage(args[2])
    var overlay = loadImage(args[3])
    if overlay.width != base.width || overlay.height != base.height {
        overlay = resizeImage(overlay, width: base.width, height: base.height)
    }
    let outPath = args[4]
    let x0 = Double(args[5])!
    let y0 = Double(args[6])!
    let x1 = Double(args[7])!
    let y1 = Double(args[8])!
    let feather = Double(args[9])!
    let invert = args.count >= 11 && (args[10] == "1" || args[10].lowercased() == "true")
    let w = Double(base.width - 1)
    let h = Double(base.height - 1)
    let result = blendFace(base: base, overlay: overlay) { x, y in
        let sx = Double(x) / w
        let sy = Double(y) / h
        let m = cosineMaskBox(sx, sy, x0, y0, x1, y1, feather)
        return invert ? (1.0 - m) : m
    }
    saveImage(result, outPath, quality: 0.94)
    print("Blended rect (\(x0),\(y0))-(\(x1),\(y1)) f=\(feather) invert=\(invert) -> \(outPath)")

case "polish-vanity-b":
    if args.count < 3 { usage() }
    polishVanityB(args[2])

case "polish-dining":
    if args.count < 4 { usage() }
    polishDining(backupDir: args[2], modDir: args[3])

case "synth-bath-bd":
    if args.count < 5 { usage() }
    synthBathBD(origDir: args[2], modDir: args[3], limestoneRefPath: args[4])

case "lighten-sideboard":
    if args.count < 3 { usage() }
    lightenSideboard(backupRoot: args[2])

case "sync-living-l":
    if args.count < 4 { usage() }
    syncLivingL(backupRoot: args[2], diningLPath: args[3])

case "fix-ceil-u":
    if args.count < 5 { usage() }
    fixCeilU(sceneType: args[2], backupUPath: args[3], modDir: args[4])

case "add-tv-wallwash":
    if args.count < 4 { usage() }
    addTVWallWash(inPath: args[2], outPath: args[3])

case "audit":
    if args.count < 4 { usage() }
    let cube = loadCubemap(args[2])
    let label = args[3]
    printAudit(cube, label: label)
    if args.count >= 5 {
        let prefix = args[4]
        var views: [(String, Double, Double, Double)] = []
        if label.contains("living_room") {
            views = [
                ("ss1_rb_154_15", 154, 15, 95),
                ("ss2_ceil_345_33", 345, 33, 95),
                ("corner_fr", 45, -6, 88),
                ("corner_rb", 135, -8, 88),
                ("corner_bl", 225, -8, 88),
                ("seam_bd", 180, -45, 92),
            ]
        } else if label.contains("dining_hall") {
            views = [
                ("corner_lf", 315, -4, 88),
                ("seam_ld", 270, -45, 90),
                ("seam_fu", 0, 42, 90),
                ("corner_fr", 45, -4, 85),
                ("corner_rb", 135, -2, 85),
            ]
        } else if label.contains("vanity_alcove") {
            views = [
                ("corner_fr", 45, -2, 88),
                ("corner_rb", 135, -2, 88),
                ("corner_bl", 225, -2, 88),
                ("corner_lf", 315, -2, 88),
                ("ceil_fu", 0, 48, 92),
                ("floor_fd", 0, -48, 92),
            ]
        } else if label.contains("bathroom_public") {
            views = [
                ("corner_fr", 45, -4, 88),
                ("corner_rb", 135, -4, 88),
                ("corner_bl", 225, -4, 88),
                ("corner_lf", 315, -4, 88),
                ("ceil_fu", 0, 45, 92),
                ("floor_fd", 25, -48, 92),
            ]
        } else if label.contains("kitchen") {
            views = [
                ("corner_bl", 225, -8, 86),
            ]
        }
        if !views.isEmpty {
            for (tag, y, p, f) in views {
                saveImage(extractView(cube, yawDeg: y, pitchDeg: p, fovDeg: f, width: 800, height: 800), "\(prefix)_\(tag).jpg", quality: 0.9)
            }
            print("Saved \(label) audit views with prefix \(prefix)")
        }
    }

default:
    usage()
}
