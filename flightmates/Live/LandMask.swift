import Foundation

/// Land/sea lookup for the dotted globe. `landmask.bin` is a 720×360 bit grid (0.5° cells),
/// rows from 90°N southward, columns from 180°W eastward, most significant bit first.
/// Generated from Natural Earth 1:50m land (public domain).
enum LandMask {
    static let columns = 720
    static let rows = 360

    private static let bits: [UInt8] = {
        guard let url = Bundle.main.url(forResource: "landmask", withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return [] }
        return [UInt8](data)
    }()

    static func isLand(lat: Double, lon: Double) -> Bool {
        guard bits.count == columns * rows / 8 else { return false }
        let row = min(rows - 1, max(0, Int((90 - lat) / 0.5)))
        var l = lon.truncatingRemainder(dividingBy: 360)
        if l >= 180 { l -= 360 } else if l < -180 { l += 360 }
        let col = min(columns - 1, max(0, Int((l + 180) / 0.5)))
        let i = row * columns + col
        return bits[i >> 3] & (0x80 >> UInt8(i & 7)) != 0
    }
}
