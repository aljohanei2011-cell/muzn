import Foundation
import MapKit
import UIKit

// Map imagery, adapted from Shaqran: RainViewer radar tiles stitched per frame, and EUMETSAT
// satellite products (IR clouds made transparent, dust RGB, MTG lightning coloured by age).

struct SatFrame { let time: Date; let image: CGImage }

/// Satellite products: IR clouds (made transparent), dust RGB and fog RGB (shown as images).
enum SatProduct: String { case clouds, dust, fog, lightning, rain, rdt
    var layer: String {
        switch self {
        case .clouds: return "msg_iodc:ir108"
        case .dust: return "msg_iodc:rgb_dust"
        case .fog: return "msg_iodc:rgb_fog"
        case .lightning: return "mtg_fd:li_afa"     // MTG Lightning Imager, accumulated flash area (5-minute steps)
        case .rain: return "msg_iodc:h63"          // H SAF precipitation rate from Meteosat IODC
        case .rdt: return "msg_fes:rdt"            // NWC SAF rapidly developing thunderstorms
        }
    }
    /// Time between frames and how long the newest frame takes to appear.
    var step: TimeInterval { self == .lightning ? 10 * 60 : 15 * 60 }
    var latency: TimeInterval { self == .lightning ? 20 * 60 : self == .rain ? 45 * 60 : 35 * 60 }
}

struct SatLayer {
    var product: SatProduct = .clouds
    let rect: MKMapRect
    let frames: [SatFrame]
    let loadedAt: Date

    func covers(_ r: MKCoordinateRegion) -> Bool {
        let a = MKMapPoint(CLLocationCoordinate2D(latitude: r.center.latitude + r.span.latitudeDelta / 2,
                                                  longitude: r.center.longitude - r.span.longitudeDelta / 2))
        let b = MKMapPoint(CLLocationCoordinate2D(latitude: r.center.latitude - r.span.latitudeDelta / 2,
                                                  longitude: r.center.longitude + r.span.longitudeDelta / 2))
        let view = MKMapRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        return rect.contains(view) && rect.width < view.width * 3.5 && Date().timeIntervalSince(loadedAt) < 15 * 60
    }
}

enum SatelliteService {
    static let base = "https://view.eumetsat.int/geoserver/ows"
    static let layer = "msg_iodc:ir108"
    private static let earth = 2 * Double.pi * 6_378_137.0

    static func load(region: MKCoordinateRegion, product: SatProduct = .clouds, frames: Int = 9) async -> SatLayer? {
        let s = min(60, max(3, max(region.span.latitudeDelta, region.span.longitudeDelta) * 1.4))
        let c = region.center
        let a = MKMapPoint(CLLocationCoordinate2D(latitude: min(78, c.latitude + s / 2), longitude: c.longitude - s / 2))
        let b = MKMapPoint(CLLocationCoordinate2D(latitude: max(-78, c.latitude - s / 2), longitude: c.longitude + s / 2))
        let rect = MKMapRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))

        // MapKit map points → Web Mercator metres.
        let w = MKMapSize.world.width
        func mx(_ x: Double) -> Double { (x / w - 0.5) * earth }
        func my(_ y: Double) -> Double { (0.5 - y / w) * earth }
        let bbox = [mx(rect.minX), my(rect.maxY), mx(rect.maxX), my(rect.minY)].map { String(format: "%.0f", $0) }.joined(separator: ",")
        let px = 720
        let py = max(240, min(1200, Int(Double(px) * rect.height / rect.width)))

        // Newest image is usually ready ~25–35 minutes after its time stamp.
        let step = product.step
        let latest = floor(Date().addingTimeInterval(-product.latency).timeIntervalSince1970 / step) * step
        let times = (0..<frames).reversed().map { Date(timeIntervalSince1970: latest - Double($0) * step) }

        let iso = DateFormatter()
        iso.locale = Locale(identifier: "en_US_POSIX")
        iso.timeZone = TimeZone(identifier: "UTC")
        iso.dateFormat = "yyyy-MM-dd'T'HH:mm:00.000'Z'"

        let raw: [(Date, Data)] = await withTaskGroup(of: (Date, Data)?.self) { g in
            for t in times {
                let url = API.url(base, [
                    "service": "WMS", "version": "1.3.0", "request": "GetMap",
                    "layers": product.layer, "styles": "", "crs": "EPSG:3857", "bbox": bbox,
                    "width": String(px), "height": String(py), "format": "image/png", "transparent": "true",
                    "time": iso.string(from: t)
                ])
                g.addTask {
                    guard let data = try? await API.get(url, timeout: 30) else { return nil }
                    return (t, data)
                }
            }
            var out: [(Date, Data)] = []
            for await f in g { if let f { out.append(f) } }
            return out.sorted { $0.0 < $1.0 }
        }
        let got: [SatFrame]
        if product == .lightning {
            got = lightningHistory(raw)
        } else {
            got = raw.compactMap { t, data in
                (product == .clouds ? cloudify(data) : translucent(data)).map { SatFrame(time: t, image: $0) }
            }
        }
        guard !got.isEmpty else { return nil }
        return SatLayer(product: product, rect: rect, frames: got, loadedAt: Date())
    }

    /// Lightning frames → each frame shows every flash seen so far, coloured by its age
    /// (bright yellow under 10 minutes, orange to 30, faded brown to 90), so the storm's track shows.
    static func lightningHistory(_ raw: [(Date, Data)]) -> [SatFrame] {
        guard let first = raw.lazy.compactMap({ UIImage(data: $0.1)?.cgImage }).first else { return [] }
        let w = first.width, h = first.height, n = w * h
        let cs = CGColorSpaceCreateDeviceRGB()
        var times: [Double] = []
        var alphas: [[UInt8]] = []
        for (t, data) in raw {
            guard let src = UIImage(data: data)?.cgImage else { continue }
            var buf = [UInt8](repeating: 0, count: n * 4)
            let ok = buf.withUnsafeMutableBytes { b -> Bool in
                guard let ctx = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { continue }
            alphas.append((0..<n).map { buf[$0 * 4 + 3] })
            times.append(t.timeIntervalSince1970 / 60)
        }
        let frames = WxCore.lightningHistory(alphas: alphas, times: times)
        var out: [SatFrame] = []
        for (k, px) in frames.enumerated() {
            var rgba = [UInt8](repeating: 0, count: n * 4)
            for i in 0..<n where px[i] != 0 {
                let c = px[i], a = Double((c >> 24) & 0xFF) / 255
                rgba[i * 4] = UInt8(Double((c >> 16) & 0xFF) * a)
                rgba[i * 4 + 1] = UInt8(Double((c >> 8) & 0xFF) * a)
                rgba[i * 4 + 2] = UInt8(Double(c & 0xFF) * a)
                rgba[i * 4 + 3] = UInt8((c >> 24) & 0xFF)
            }
            let img: CGImage? = rgba.withUnsafeMutableBytes { b in
                CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
            }
            if let img { out.append(SatFrame(time: Date(timeIntervalSince1970: times[k] * 60), image: img)) }
        }
        return out
    }

    /// RGB products are drawn over the map at 85 % opacity.
    static func translucent(_ data: Data) -> CGImage? {
        guard let src = UIImage(data: data)?.cgImage else { return nil }
        let w = src.width, h = src.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setAlpha(0.85)
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Grey IR image → white clouds over a transparent background.
    static func cloudify(_ data: Data) -> CGImage? {
        guard let src = UIImage(data: data)?.cgImage else { return nil }
        let w = src.width, h = src.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        return px.withUnsafeMutableBytes { buf -> CGImage? in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
            let p = buf.bindMemory(to: UInt8.self)
            var i = 0
            while i < p.count {
                let v = Double(p[i])
                let a = max(0, min(1, (v - 62) / 88))       // warm ground → clear, cold tops → opaque
                let alpha = pow(a, 0.8) * 0.9
                // Very cold tops (deep convection) get a light-blue tint.
                let cold = max(0, min(1, (v - 185) / 50))
                p[i]     = UInt8(alpha * 255 * (1 - 0.3 * cold))
                p[i + 1] = UInt8(alpha * 255 * (1 - 0.1 * cold))
                p[i + 2] = UInt8(alpha * 255)
                p[i + 3] = UInt8(alpha * 255)
                i += 4
            }
            return ctx.makeImage()
        }
    }
}

enum RadarService {
    private struct Maps: Decodable {
        struct Frame: Decodable { let time: Int; let path: String }
        struct Radar: Decodable { let past: [Frame] }
        let host: String
        let radar: Radar
    }

    static func load(region: MKCoordinateRegion) async -> SatLayer? {
        guard let data = try? await API.get(URL(string: "https://api.rainviewer.com/public/weather-maps.json")!, timeout: 15),
              let maps = try? JSONDecoder().decode(Maps.self, from: data), !maps.radar.past.isEmpty else { return nil }

        // Pick a zoom where ~3×3 tiles cover the view (max 7 on the free API).
        let span = min(80, max(1, max(region.span.latitudeDelta, region.span.longitudeDelta) * 1.3))
        let z = max(3, min(7, Int(floor(log2(360 * 2.6 / span)))))
        let n = 1 << z
        let world = MKMapSize.world.width
        let tileSize = world / Double(n)
        let c = region.center
        let a = MKMapPoint(CLLocationCoordinate2D(latitude: min(80, c.latitude + span / 2), longitude: c.longitude - span / 2))
        let b = MKMapPoint(CLLocationCoordinate2D(latitude: max(-80, c.latitude - span / 2), longitude: c.longitude + span / 2))
        let x0 = max(0, Int(min(a.x, b.x) / tileSize)), x1 = min(n - 1, Int(max(a.x, b.x) / tileSize))
        let y0 = max(0, Int(min(a.y, b.y) / tileSize)), y1 = min(n - 1, Int(max(a.y, b.y) / tileSize))
        guard (x1 - x0 + 1) * (y1 - y0 + 1) <= 16 else { return nil }
        let rect = MKMapRect(x: Double(x0) * tileSize, y: Double(y0) * tileSize,
                             width: Double(x1 - x0 + 1) * tileSize, height: Double(y1 - y0 + 1) * tileSize)

        // 3.4: stay under the free limit (100 requests a minute): cached tiles are free, then as many frames as fit, newest first.
        let newest = Array(maps.radar.past.suffix(12).reversed())
        let costs = newest.map { f in tileURLs(maps.host, f.path, z, x0, x1, y0, y1).filter { !RadarTiles.shared.has($0) }.count }
        let count = MuznCore.radarFrames(costs: costs, remaining: RadarTiles.shared.remaining)
        RadarTiles.shared.spend(costs.prefix(count).reduce(0, +))
        let frames = Array(newest.prefix(count).reversed())
        let got: [SatFrame] = await withTaskGroup(of: SatFrame?.self) { g in
            for f in frames {
                g.addTask {
                    guard let img = await composite(host: maps.host, path: f.path, z: z, x0: x0, x1: x1, y0: y0, y1: y1) else { return nil }
                    return SatFrame(time: Date(timeIntervalSince1970: TimeInterval(f.time)), image: img)
                }
            }
            var out: [SatFrame] = []
            for await f in g { if let f { out.append(f) } }
            return out.sorted { $0.time < $1.time }
        }
        guard !got.isEmpty else { return nil }
        return SatLayer(rect: rect, frames: got, loadedAt: Date())
    }

    /// Colour scheme 2 (universal blue), smoothed, with snow colours.
    private static func tileURLs(_ host: String, _ path: String, _ z: Int, _ x0: Int, _ x1: Int, _ y0: Int, _ y1: Int) -> [String] {
        (x0...x1).flatMap { x in (y0...y1).map { y in "\(host)\(path)/256/\(z)/\(x)/\(y)/2/1_1.png" } }
    }

    /// Downloads the tiles of one frame and stitches them into one image.
    private static func composite(host: String, path: String, z: Int, x0: Int, x1: Int, y0: Int, y1: Int) async -> CGImage? {
        let cols = x1 - x0 + 1, rows = y1 - y0 + 1
        let tiles: [(Int, Int, CGImage)] = await withTaskGroup(of: (Int, Int, CGImage)?.self) { g in
            for x in x0...x1 {
                for y in y0...y1 {
                    let key = "\(host)\(path)/256/\(z)/\(x)/\(y)/2/1_1.png"
                    guard let url = URL(string: key) else { continue }
                    g.addTask {
                        var data = RadarTiles.shared.get(key)
                        if data == nil, let d = try? await API.get(url, timeout: 20, retry: false) { RadarTiles.shared.put(key, d); data = d }
                        guard let data, let img = UIImage(data: data)?.cgImage else { return nil }
                        return (x - x0, y - y0, img)
                    }
                }
            }
            var out: [(Int, Int, CGImage)] = []
            for await t in g { if let t { out.append(t) } }
            return out
        }
        guard !tiles.isEmpty else { return nil }
        let w = cols * 256, h = rows * 256
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for (cx, cy, img) in tiles {
            // CoreGraphics origin is bottom-left.
            ctx.draw(img, in: CGRect(x: cx * 256, y: (rows - 1 - cy) * 256, width: 256, height: 256))
        }
        return ctx.makeImage()
    }
}

/// 3.4: radar tiles already downloaded (a past frame never changes) and the requests made in the last minute.
final class RadarTiles: @unchecked Sendable {
    static let shared = RadarTiles()
    private let cache = NSCache<NSString, NSData>()
    private let lock = NSLock()
    private var used: [(at: Date, n: Int)] = []

    init() { cache.totalCostLimit = 12_000_000 }
    func has(_ k: String) -> Bool { cache.object(forKey: k as NSString) != nil }
    func get(_ k: String) -> Data? { cache.object(forKey: k as NSString) as Data? }
    func put(_ k: String, _ d: Data) { cache.setObject(d as NSData, forKey: k as NSString, cost: d.count) }

    var remaining: Int {
        lock.lock(); defer { lock.unlock() }
        let from = Date().addingTimeInterval(-60)
        used.removeAll { $0.at < from }
        return 90 - used.reduce(0) { $0 + $1.n }
    }
    func spend(_ n: Int) { lock.lock(); used.append((Date(), n)); lock.unlock() }
}
