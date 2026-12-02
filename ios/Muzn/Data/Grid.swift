import Foundation
import MapKit
import UIKit

// Forecast grid for the map (ported from Shaqran's GridService): a lat/lon grid of hourly model
// forecasts over the visible area, painted as smooth layers (rain, clouds by level, temperature,
// totals, humidity, CAPE, pressure with isobars) and used for animated wind and storm cells.
// Muzn adds a model choice (ECMWF, GFS, AIFS, ICON, or best match) and a denser grid.

/// A coarse lat/lon grid of hourly forecasts used to paint moving clouds and rain on the map.
struct WeatherGrid {
    let minLat: Double, maxLat: Double, minLon: Double, maxLon: Double
    /// Row 0 is the northern edge.
    let rows: Int, cols: Int
    let times: [Date]
    /// [hour][row * cols + col]
    let precip: [[Double]]
    let cloud: [[Double]]
    let storm: [[Int]]
    let temp: [[Double]]
    let wind: [[Double]]
    let windDir: [[Double]]
    let steerSpeed: [[Double]]
    let steerDir: [[Double]]
    let low: [[Double]]
    let mid: [[Double]]
    let high: [[Double]]
    let humidity: [[Double]]
    let pressure: [[Double]]
    let cape: [[Double]]

    var mapRect: MKMapRect {
        let a = MKMapPoint(CLLocationCoordinate2D(latitude: maxLat, longitude: minLon))
        let b = MKMapPoint(CLLocationCoordinate2D(latitude: minLat, longitude: maxLon))
        return MKMapRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    func coordinate(row: Int, col: Int) -> CLLocationCoordinate2D {
        let lat = maxLat - (maxLat - minLat) * Double(row) / Double(max(1, rows - 1))
        let lon = minLon + (maxLon - minLon) * Double(col) / Double(max(1, cols - 1))
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// Index of the forecast hour closest to `date`.
    func hourIndex(for date: Date) -> Int {
        times.indices.min { abs(times[$0].timeIntervalSince(date)) < abs(times[$1].timeIntervalSince(date)) } ?? 0
    }

    func covers(_ r: MKCoordinateRegion) -> Bool {
        let s = r.span
        let inside = r.center.latitude - s.latitudeDelta / 2 >= minLat && r.center.latitude + s.latitudeDelta / 2 <= maxLat &&
                     r.center.longitude - s.longitudeDelta / 2 >= minLon && r.center.longitude + s.longitudeDelta / 2 <= maxLon
        let notTooCoarse = (maxLat - minLat) < s.latitudeDelta * 3
        return inside && notTooCoarse
    }
}

/// Which model paints the map.
enum MapModel: String, CaseIterable, Identifiable {
    case best, ecmwf, gfs, aifs, icon
    var id: String { rawValue }
    var name: String {
        switch self {
        case .best: return "الأفضل"
        case .ecmwf: return "ECMWF"
        case .gfs: return "GFS"
        case .aifs: return "AIFS"
        case .icon: return "ICON"
        }
    }
    /// Open-Meteo model id (nil = best match for the place).
    var apiID: String? {
        switch self {
        case .best: return nil
        case .ecmwf: return "ecmwf_ifs"
        case .gfs: return "gfs_seamless"
        case .aifs: return "ecmwf_aifs025_single"
        case .icon: return "icon_seamless"
        }
    }
}

enum GridService {
    static let size = 13
    static let vars = ["precipitation", "cloud_cover", "weather_code", "cape", "precipitation_probability", "temperature_2m",
                       "wind_speed_10m", "wind_direction_10m", "wind_speed_700hPa", "wind_direction_700hPa",
                       "cloud_cover_low", "cloud_cover_mid", "cloud_cover_high", "relative_humidity_2m", "pressure_msl"]

    static func load(region: MKCoordinateRegion, model: MapModel) async throws -> WeatherGrid {
        let span = min(36, max(2, max(region.span.latitudeDelta, region.span.longitudeDelta) * 1.3))
        let c = region.center
        let minLat = max(-80, c.latitude - span / 2), maxLat = min(80, c.latitude + span / 2)
        let minLon = c.longitude - span / 2, maxLon = c.longitude + span / 2
        var lats: [String] = [], lons: [String] = []
        for r in 0..<size {
            for col in 0..<size {
                lats.append(String(format: "%.3f", maxLat - (maxLat - minLat) * Double(r) / Double(size - 1)))
                lons.append(String(format: "%.3f", minLon + (maxLon - minLon) * Double(col) / Double(size - 1)))
            }
        }
        var q: [String: String] = ["latitude": lats.joined(separator: ","), "longitude": lons.joined(separator: ","),
                                   "hourly": vars.joined(separator: ","), "forecast_hours": "73", "timezone": "GMT", "timeformat": "unixtime"]
        if let m = model.apiID { q["models"] = m }
        let d = try await API.get(API.url("https://api.open-meteo.com/v1/forecast", q), timeout: 45)
        guard let list = try JSONSerialization.jsonObject(with: d) as? [[String: Any]], list.count == size * size,
              let h0 = list[0]["hourly"] as? [String: Any] else { throw URLError(.cannotParseResponse) }
        let times = API.ints(h0["time"]).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let n = times.count
        guard n > 0 else { throw URLError(.cannotParseResponse) }
        // columns[var][point][hour]
        var cols: [String: [[Double?]]] = [:]
        for v in vars { cols[v] = list.map { API.nums(($0["hourly"] as? [String: Any])?[v]) } }
        func field(_ v: String, _ fallback: Double = 0) -> [[Double]] {
            let pts = cols[v] ?? []
            return (0..<n).map { h in pts.map { ($0[safe: h] ?? nil) ?? fallback } }
        }
        let code = field("weather_code"), cape = field("cape"), prob = field("precipitation_probability"), precip = field("precipitation")
        let storm = (0..<n).map { h in (0..<(size * size)).map { i in
            MuznCore.lightningLevel(code: Int(code[h][i]), cape: cape[h][i], prob: prob[h][i], precip: precip[h][i]) } }
        return WeatherGrid(minLat: minLat, maxLat: maxLat, minLon: minLon, maxLon: maxLon, rows: size, cols: size, times: times,
                           precip: precip, cloud: field("cloud_cover"), storm: storm, temp: field("temperature_2m"),
                           wind: field("wind_speed_10m"), windDir: field("wind_direction_10m"),
                           steerSpeed: field("wind_speed_700hPa"), steerDir: field("wind_direction_700hPa"),
                           low: field("cloud_cover_low"), mid: field("cloud_cover_mid"), high: field("cloud_cover_high"),
                           humidity: field("relative_humidity_2m"), pressure: field("pressure_msl", 1013), cape: cape)
    }
}

/// Paints one forecast hour of the grid as a smooth, semi-transparent image.
enum GridPainter {
    static func image(_ g: WeatherGrid, hour: Int, clouds: Bool, rain: Bool) -> CGImage? {
        guard g.precip.indices.contains(hour) else { return nil }
        let w = 220, h = 220
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let P = g.precip[hour], C = g.cloud[hour]
        func sample(_ a: [Double], _ x: Double, _ y: Double) -> Double {
            let gx = x * Double(g.cols - 1), gy = y * Double(g.rows - 1)
            let x0 = Int(gx), y0 = Int(gy)
            let x1 = min(g.cols - 1, x0 + 1), y1 = min(g.rows - 1, y0 + 1)
            let fx = gx - Double(x0), fy = gy - Double(y0)
            let v00 = a[y0 * g.cols + x0], v10 = a[y0 * g.cols + x1]
            let v01 = a[y1 * g.cols + x0], v11 = a[y1 * g.cols + x1]
            let top = v00 + (v10 - v00) * fx
            let bottom = v01 + (v11 - v01) * fx
            return top + (bottom - top) * fy
        }
        for y in 0..<h {
            let fy = Double(y) / Double(h - 1)
            for x in 0..<w {
                let fx = Double(x) / Double(w - 1)
                var r = 0.0, gg = 0.0, b = 0.0, a = 0.0
                if clouds {
                    let cv = sample(C, fx, fy) / 100
                    let ca = max(0, cv - 0.15) * 0.62
                    r = 235; gg = 240; b = 250; a = ca
                }
                if rain {
                    let mm = sample(P, fx, fy)
                    if mm >= 0.1 {
                        let (cr, cg, cb) = rainRGB(mm)
                        let ra = min(0.85, 0.45 + mm / 12)
                        // "over" compositing of rain on top of cloud
                        let outA = ra + a * (1 - ra)
                        r = (cr * ra + r * a * (1 - ra)) / max(outA, 0.0001)
                        gg = (cg * ra + gg * a * (1 - ra)) / max(outA, 0.0001)
                        b = (cb * ra + b * a * (1 - ra)) / max(outA, 0.0001)
                        a = outA
                    }
                }
                let o = (y * w + x) * 4
                // premultiplied RGBA
                px[o] = UInt8(min(255, r * a)); px[o + 1] = UInt8(min(255, gg * a))
                px[o + 2] = UInt8(min(255, b * a)); px[o + 3] = UInt8(min(255, a * 255))
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: cs,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    static func rainRGB(_ mm: Double) -> (Double, Double, Double) {
        switch mm {
        case ..<1: return (47, 123, 255)
        case ..<2.5: return (46, 212, 122)
        case ..<5: return (255, 194, 26)
        case ..<10: return (255, 138, 31)
        default: return (255, 59, 78)
        }
    }
}

// MARK: - Temperature and rain-total layers

extension GridPainter {
    /// Bilinear sample of a grid field at fractional position (0…1, 0…1; y = 0 is north).
    static func sample(_ g: WeatherGrid, _ a: [Double], _ x: Double, _ y: Double) -> Double {
        let gx = x * Double(g.cols - 1), gy = y * Double(g.rows - 1)
        let x0 = Int(gx), y0 = Int(gy)
        let x1 = min(g.cols - 1, x0 + 1), y1 = min(g.rows - 1, y0 + 1)
        let fx = gx - Double(x0), fy = gy - Double(y0)
        let top = a[y0 * g.cols + x0] + (a[y0 * g.cols + x1] - a[y0 * g.cols + x0]) * fx
        let bottom = a[y1 * g.cols + x0] + (a[y1 * g.cols + x1] - a[y1 * g.cols + x0]) * fx
        return top + (bottom - top) * fy
    }

    private static func paint(_ colour: (Double, Double) -> (Double, Double, Double, Double)) -> CGImage? {
        let w = 200, h = 200
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            let fy = Double(y) / Double(h - 1)
            for x in 0..<w {
                let (r, gg, b, a) = colour(Double(x) / Double(w - 1), fy)
                let o = (y * w + x) * 4
                px[o] = UInt8(min(255, r * a)); px[o + 1] = UInt8(min(255, gg * a))
                px[o + 2] = UInt8(min(255, b * a)); px[o + 3] = UInt8(min(255, a * 255))
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    static func ramp(_ v: Double, _ stops: [(Double, (Double, Double, Double))]) -> (Double, Double, Double) {
        guard let first = stops.first, let last = stops.last else { return (0, 0, 0) }
        if v <= first.0 { return first.1 }
        if v >= last.0 { return last.1 }
        for i in 1..<stops.count where v <= stops[i].0 {
            let (a, ca) = stops[i - 1], (b, cb) = stops[i]
            let t = (v - a) / (b - a)
            return (ca.0 + (cb.0 - ca.0) * t, ca.1 + (cb.1 - ca.1) * t, ca.2 + (cb.2 - ca.2) * t)
        }
        return last.1
    }

    static let tempStops: [(Double, (Double, Double, Double))] = [
        (-5, (120, 80, 220)), (0, (60, 110, 255)), (10, (40, 200, 230)), (18, (60, 210, 120)),
        (25, (250, 220, 60)), (31, (255, 150, 40)), (37, (240, 60, 50)), (44, (170, 20, 90))
    ]

    static let totalStops: [(Double, (Double, Double, Double))] = [
        (0.5, (140, 200, 255)), (2, (47, 123, 255)), (5, (46, 212, 122)), (10, (255, 214, 40)),
        (25, (255, 138, 31)), (50, (255, 59, 78)), (100, (170, 60, 220))
    ]

    static func tempImage(_ g: WeatherGrid, hour: Int) -> CGImage? {
        guard g.temp.indices.contains(hour) else { return nil }
        let T = g.temp[hour]
        return paint { x, y in
            let c = ramp(sample(g, T, x, y), tempStops)
            return (c.0, c.1, c.2, 0.55)
        }
    }

    /// Accumulated rain from now over the next `hours` hours.
    static func totals(_ g: WeatherGrid, hours: Int) -> [Double] {
        let n = min(hours, g.precip.count)
        var sum = [Double](repeating: 0, count: g.rows * g.cols)
        for h in 0..<n { for i in sum.indices { sum[i] += g.precip[h][safe: i] ?? 0 } }
        return sum
    }

    static func totalImage(_ g: WeatherGrid, hours: Int) -> CGImage? {
        let S = totals(g, hours: hours)
        return paint { x, y in
            let v = sample(g, S, x, y)
            if v < 0.5 { return (0, 0, 0, 0) }
            let c = ramp(v, totalStops)
            return (c.0, c.1, c.2, min(0.8, 0.45 + v / 60))
        }
    }
}

// MARK: - Cloud levels, humidity, pressure, thunderstorm potential, storm cells

extension GridPainter {
    /// Low clouds white, mid clouds light blue, high clouds violet.
    static func cloudLevelsImage(_ g: WeatherGrid, hour: Int) -> CGImage? {
        guard g.low.indices.contains(hour) else { return nil }
        let L = g.low[hour], M = g.mid[hour], H = g.high[hour]
        return paintPixels { x, y in
            var r = 0.0, gg = 0.0, b = 0.0, a = 0.0
            for (v, c) in [(sample(g, H, x, y), (190.0, 140.0, 255.0)), (sample(g, M, x, y), (120.0, 200.0, 255.0)), (sample(g, L, x, y), (245.0, 245.0, 245.0))] {
                let ca = max(0, v / 100 - 0.1) * 0.6
                guard ca > 0 else { continue }
                let outA = ca + a * (1 - ca)
                r = (c.0 * ca + r * a * (1 - ca)) / outA
                gg = (c.1 * ca + gg * a * (1 - ca)) / outA
                b = (c.2 * ca + b * a * (1 - ca)) / outA
                a = outA
            }
            return (r, gg, b, a)
        }
    }

    static let humidityStops: [(Double, (Double, Double, Double))] = [
        (0, (200, 130, 60)), (20, (230, 190, 110)), (40, (200, 220, 160)), (60, (90, 200, 200)), (80, (40, 120, 230)), (100, (40, 50, 170))
    ]

    static func humidityImage(_ g: WeatherGrid, hour: Int) -> CGImage? {
        guard g.humidity.indices.contains(hour) else { return nil }
        let Hm = g.humidity[hour]
        return paintPixels { x, y in
            let c = ramp(sample(g, Hm, x, y), humidityStops)
            return (c.0, c.1, c.2, 0.5)
        }
    }

    static let capeStops: [(Double, (Double, Double, Double))] = [
        (300, (255, 240, 120)), (800, (255, 200, 40)), (1500, (255, 120, 30)), (2500, (230, 40, 60)), (3500, (190, 40, 200))
    ]

    static func capeImage(_ g: WeatherGrid, hour: Int) -> CGImage? {
        guard g.cape.indices.contains(hour) else { return nil }
        let C = g.cape[hour]
        return paintPixels { x, y in
            let v = sample(g, C, x, y)
            if v < 300 { return (0, 0, 0, 0) }
            let c = ramp(v, capeStops)
            return (c.0, c.1, c.2, min(0.75, 0.3 + v / 5000))
        }
    }

    /// Soft colour by pressure plus isobars every 2 hPa.
    static func pressureImage(_ g: WeatherGrid, hour: Int) -> CGImage? {
        guard g.pressure.indices.contains(hour) else { return nil }
        let P = g.pressure[hour]
        let w = 200, h = 200
        var vals = [Double](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { vals[y * w + x] = sample(g, P, Double(x) / Double(w - 1), Double(y) / Double(h - 1)) } }
        return paintPixels { fx, fy in
            let x = min(w - 1, Int(fx * Double(w - 1))), y = min(h - 1, Int(fy * Double(h - 1)))
            let v = vals[y * w + x]
            let band = floor(v / 2)
            let edge = (x + 1 < w && floor(vals[y * w + x + 1] / 2) != band) || (y + 1 < h && floor(vals[(y + 1) * w + x] / 2) != band)
            if edge { return (255, 255, 255, 0.9) }
            let t = max(-1, min(1, (v - 1012) / 10))   // low → blue, high → orange
            return t < 0 ? (80, 130, 255, -t * 0.35) : (255, 160, 60, t * 0.35)
        }
    }

    static func paintPixels(_ colour: (Double, Double) -> (Double, Double, Double, Double)) -> CGImage? {
        let w = 200, h = 200
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            let fy = Double(y) / Double(h - 1)
            for x in 0..<w {
                let (r, gg, b, a) = colour(Double(x) / Double(w - 1), fy)
                let o = (y * w + x) * 4
                px[o] = UInt8(max(0, min(255, r * a))); px[o + 1] = UInt8(max(0, min(255, gg * a)))
                px[o + 2] = UInt8(max(0, min(255, b * a))); px[o + 3] = UInt8(max(0, min(255, a * 255)))
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// A group of neighbouring grid cells with thunderstorm risk, and where it is heading.
struct StormCell {
    let coordinate: CLLocationCoordinate2D
    let level: Int
    let cells: Int
    let speed: Double      // km/h (700 hPa wind)
    let fromDeg: Double
}

extension WeatherGrid {
    func stormCells(hour: Int) -> [StormCell] {
        guard storm.indices.contains(hour) else { return [] }
        let s = storm[hour]
        var seen = [Bool](repeating: false, count: rows * cols)
        var out: [StormCell] = []
        for start in s.indices where s[start] >= 2 && !seen[start] {
            var stack = [start], members: [Int] = []
            seen[start] = true
            while let i = stack.popLast() {
                members.append(i)
                let r = i / cols, c = i % cols
                for (dr, dc) in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)] {
                    let nr = r + dr, nc = c + dc
                    guard nr >= 0, nr < rows, nc >= 0, nc < cols else { continue }
                    let j = nr * cols + nc
                    if !seen[j] && s[j] >= 2 { seen[j] = true; stack.append(j) }
                }
            }
            var lat = 0.0, lon = 0.0, u = 0.0, v = 0.0
            var best = 0
            for i in members {
                let c = coordinate(row: i / cols, col: i % cols)
                lat += c.latitude; lon += c.longitude
                best = max(best, s[i])
                let sp = steerSpeed[safe: hour]?[safe: i] ?? 0, d = (steerDir[safe: hour]?[safe: i] ?? 0) * .pi / 180
                u += -sp * sin(d); v += -sp * cos(d)      // vector the cloud moves along
            }
            let n = Double(members.count)
            u /= n; v /= n
            let speed = (u * u + v * v).squareRoot()
            var from = atan2(-u, -v) * 180 / .pi
            if from < 0 { from += 360 }
            out.append(StormCell(coordinate: CLLocationCoordinate2D(latitude: lat / n, longitude: lon / n),
                                 level: best, cells: members.count, speed: speed, fromDeg: from))
        }
        return out
    }
}

// MARK: - Wind speed layer and point readings (Muzn)

extension GridPainter {
    static let windStops: [(Double, (Double, Double, Double))] = [
        (0, (170, 200, 255)), (10, (110, 190, 235)), (20, (80, 200, 150)), (30, (250, 215, 60)), (45, (255, 138, 31)), (60, (230, 40, 60))
    ]

    static func windImage(_ g: WeatherGrid, hour: Int) -> CGImage? {
        guard g.wind.indices.contains(hour) else { return nil }
        let W = g.wind[hour]
        return paintPixels { x, y in
            let c = ramp(sample(g, W, x, y), windStops)
            return (c.0, c.1, c.2, 0.42)
        }
    }
}

/// Forecast values at one point and hour, read from the grid.
struct GridReading {
    let time: Date
    let temp: Double, wind: Double, windDir: Double, rain: Double, cloud: Double, pressure: Double, humidity: Double, cape: Double
}

extension WeatherGrid {
    func reading(at c: CLLocationCoordinate2D, hour: Int) -> GridReading? {
        let fx = (c.longitude - minLon) / (maxLon - minLon), fy = (maxLat - c.latitude) / (maxLat - minLat)
        guard (0...1).contains(fx), (0...1).contains(fy), times.indices.contains(hour) else { return nil }
        func s(_ a: [[Double]]) -> Double { a.indices.contains(hour) ? GridPainter.sample(self, a[hour], fx, fy) : 0 }
        // Direction: average the wind vector, not the angles.
        let u = GridPainter.sample(self, zip(wind[hour], windDir[hour]).map { -$0 * sin($1 * .pi / 180) }, fx, fy)
        let v = GridPainter.sample(self, zip(wind[hour], windDir[hour]).map { -$0 * cos($1 * .pi / 180) }, fx, fy)
        var from = atan2(-u, -v) * 180 / .pi
        if from < 0 { from += 360 }
        return GridReading(time: times[hour], temp: s(temp), wind: (u * u + v * v).squareRoot(), windDir: from, rain: s(precip),
                           cloud: s(cloud), pressure: s(pressure), humidity: s(humidity), cape: s(cape))
    }
}

// MARK: - Animated wind streamlines (from Shaqran; darker on the light map)

final class WindFlowView: UIView {
    weak var map: MKMapView?
    private var link: CADisplayLink?
    private var u: [Double] = [], v: [Double] = []
    private var g: WeatherGrid?
    private var fieldKey = ""
    private struct Particle { var pts: [CGPoint]; var age: Int; var life: Int; var speed: Double }
    private var ps: [Particle] = []
    private let count = 420

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    func setField(_ grid: WeatherGrid, hour: Int) {
        let key = "\(grid.minLat)-\(grid.minLon)-\(grid.times.first?.timeIntervalSince1970 ?? 0)-\(grid.wind.first?.first ?? 0)-\(hour)"
        guard key != fieldKey, grid.wind.indices.contains(hour) else { return }
        fieldKey = key
        g = grid
        u = zip(grid.wind[hour], grid.windDir[hour]).map { -$0 * sin($1 * .pi / 180) }
        v = zip(grid.wind[hour], grid.windDir[hour]).map { -$0 * cos($1 * .pi / 180) }
    }

    func setRunning(_ on: Bool) {
        if on, link == nil {
            let l = CADisplayLink(target: self, selector: #selector(step))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            l.add(to: .main, forMode: .common)
            link = l
        } else if !on, link != nil {
            link?.invalidate()
            link = nil
            ps = []
            setNeedsDisplay()
        }
    }

    func reset() { ps = []; setNeedsDisplay() }

    private func spawn() -> Particle {
        let p = CGPoint(x: .random(in: 0...max(1, bounds.width)), y: .random(in: 0...max(1, bounds.height)))
        return Particle(pts: [p], age: 0, life: .random(in: 40...90), speed: 0)
    }

    private func wind(at p: CGPoint) -> (Double, Double)? {
        guard let map, let g else { return nil }
        let c = map.convert(p, toCoordinateFrom: self)
        let fx = (c.longitude - g.minLon) / (g.maxLon - g.minLon)
        let fy = (g.maxLat - c.latitude) / (g.maxLat - g.minLat)
        guard (0...1).contains(fx), (0...1).contains(fy) else { return nil }
        return (GridPainter.sample(g, u, fx, fy), GridPainter.sample(g, v, fx, fy))
    }

    @objc private func step() {
        guard !isHidden, g != nil, bounds.width > 0 else { return }
        while ps.count < count { ps.append(spawn()) }
        for i in ps.indices {
            guard let last = ps[i].pts.last, let w = wind(at: last) else { ps[i] = spawn(); continue }
            let sp = (w.0 * w.0 + w.1 * w.1).squareRoot()
            let next = CGPoint(x: last.x + w.0 * 0.045, y: last.y - w.1 * 0.045)
            ps[i].pts.append(next)
            if ps[i].pts.count > 9 { ps[i].pts.removeFirst() }
            ps[i].age += 1
            ps[i].speed = sp
            if ps[i].age > ps[i].life || !bounds.insetBy(dx: -10, dy: -10).contains(next) { ps[i] = spawn() }
        }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let dark = traitCollection.userInterfaceStyle == .dark
        ctx.setLineCap(.round)
        ctx.setLineWidth(1.7)
        for p in ps where p.pts.count > 1 {
            let col: UIColor = p.speed >= 45 ? UIColor(hex: 0xE5484D) : p.speed >= 30 ? UIColor(hex: 0xF08A1F)
                : p.speed >= 15 ? UIColor(hex: dark ? 0x7FE3F5 : 0x1F7FB8) : (dark ? .white : UIColor(hex: 0x2B3550))
            let fade = min(1, Double(p.age) / 8) * min(1, Double(p.life - p.age) / 10)
            ctx.setStrokeColor(col.withAlphaComponent(CGFloat(0.85 * max(0, fade))).cgColor)
            ctx.beginPath()
            ctx.addLines(between: p.pts)
            ctx.strokePath()
        }
    }
}

// MARK: - Difference between two models (Muzn 1.3)

extension GridPainter {
    /// Per-cell difference A − B: metric 0 temperature (selected hour), 1 rain over the next 24 hours, 2 wind speed (selected hour).
    static func diffField(_ a: WeatherGrid, _ b: WeatherGrid, hour: Int, metric: Int) -> [Double]? {
        guard a.rows == b.rows, a.cols == b.cols else { return nil }
        switch metric {
        case 1:
            return zip(totals(a, hours: 24), totals(b, hours: 24)).map { $0 - $1 }
        case 2:
            guard a.wind.indices.contains(hour), b.wind.indices.contains(hour) else { return nil }
            return zip(a.wind[hour], b.wind[hour]).map { $0 - $1 }
        default:
            guard a.temp.indices.contains(hour), b.temp.indices.contains(hour) else { return nil }
            return zip(a.temp[hour], b.temp[hour]).map { $0 - $1 }
        }
    }

    /// The difference (units of the metric) that paints at full strength.
    static func diffScale(_ metric: Int) -> Double { [4.0, 15.0, 15.0][max(0, min(2, metric))] }

    /// Red where A is higher than B, blue where it is lower; transparent where they agree.
    static func diffImage(_ a: WeatherGrid, _ b: WeatherGrid, hour: Int, metric: Int) -> CGImage? {
        guard let d = diffField(a, b, hour: hour, metric: metric) else { return nil }
        let scale = diffScale(metric)
        return paintPixels { x, y in
            let v = sample(a, d, x, y) / scale
            let m = min(1, abs(v))
            if m < 0.06 { return (0, 0, 0, 0) }
            let c: (Double, Double, Double) = v > 0 ? (230, 70, 60) : (50, 110, 240)
            return (c.0, c.1, c.2, 0.25 + 0.5 * m)
        }
    }

    /// Difference at one point (nil outside the grid).
    static func diffValue(_ a: WeatherGrid, _ b: WeatherGrid, at c: CLLocationCoordinate2D, hour: Int, metric: Int) -> Double? {
        let fx = (c.longitude - a.minLon) / (a.maxLon - a.minLon), fy = (a.maxLat - c.latitude) / (a.maxLat - a.minLat)
        guard (0...1).contains(fx), (0...1).contains(fy), let d = diffField(a, b, hour: hour, metric: metric) else { return nil }
        return sample(a, d, fx, fy)
    }
}
