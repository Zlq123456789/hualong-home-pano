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

func usage() -> Never {
    fputs("""
    Usage:
      seam_tools extract <scene_dir> <yaw_deg> <pitch_deg> <fov_deg> <size> <out.png>
      seam_tools project <scene_dir> <edited_img> <yaw_deg> <pitch_deg> <fov_deg> <x0> <y0> <x1> <y1> <feather>
      seam_tools restore-shell <orig_dir> <mod_dir> <scene>
      seam_tools harmonize <scene_dir> <band_px>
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

case "audit":
    if args.count < 4 { usage() }
    let cube = loadCubemap(args[2])
    let label = args[3]
    printAudit(cube, label: label)
    if args.count >= 5 {
        let prefix = args[4]
        if label.contains("living_room") {
            let views: [(String, Double, Double, Double)] = [
                ("ss1_rb_154_15", 154, 15, 95),
                ("ss2_ceil_345_33", 345, 33, 95),
                ("corner_fr", 45, -6, 88),
                ("corner_rb", 135, -8, 88),
                ("corner_bl", 225, -8, 88),
                ("seam_bd", 180, -45, 92),
            ]
            for (tag, y, p, f) in views {
                saveImage(extractView(cube, yawDeg: y, pitchDeg: p, fovDeg: f, width: 800, height: 800), "\(prefix)_\(tag).jpg", quality: 0.9)
            }
            print("Saved living_room audit views with prefix \(prefix)")
        } else if label.contains("dining_hall") {
            let views: [(String, Double, Double, Double)] = [
                ("ss3_150_14", 150, 14, 74),
                ("corner_rb", 135, -2, 85),
            ]
            for (tag, y, p, f) in views {
                saveImage(extractView(cube, yawDeg: y, pitchDeg: p, fovDeg: f, width: 800, height: 800), "\(prefix)_\(tag).jpg", quality: 0.9)
            }
            print("Saved dining_hall audit views with prefix \(prefix)")
        }
    }

default:
    usage()
}
