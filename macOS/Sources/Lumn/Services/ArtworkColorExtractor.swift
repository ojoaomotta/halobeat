import AppKit

/// Extracts a vibrant Primary (60%) + Secondary (40%) color pair from album artwork,
/// tuned for luminous screen-edge ambient lighting.
enum ArtworkColorExtractor {
    static func extractColors(from image: NSImage) -> (primary: HSVColor, secondary: HSVColor) {
        let size = 48
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: size * 4,
            bitsPerPixel: 32
        ) else {
            return (
                HSVColor(hue: 0.92, saturation: 0.85, brightness: 0.96),
                HSVColor(hue: 0.58, saturation: 0.85, brightness: 0.96)
            )
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()

        guard let data = bitmap.bitmapData else {
            return (
                HSVColor(hue: 0.92, saturation: 0.85, brightness: 0.96),
                HSVColor(hue: 0.58, saturation: 0.85, brightness: 0.96)
            )
        }

        struct Bucket {
            var weight: Double = 0
            var hueSin: Double = 0
            var hueCos: Double = 0
            var satSum: Double = 0
            var briSum: Double = 0
        }

        let bucketCount = 36
        var buckets = Array(repeating: Bucket(), count: bucketCount)
        var fallbackR: Double = 0, fallbackG: Double = 0, fallbackB: Double = 0, fallbackCount: Double = 0

        for y in 0..<size {
            for x in 0..<size {
                let offset = (y * size + x) * 4
                let r = Double(data[offset]) / 255.0
                let g = Double(data[offset + 1]) / 255.0
                let b = Double(data[offset + 2]) / 255.0
                let a = Double(data[offset + 3]) / 255.0
                guard a > 0.5 else { continue }

                fallbackR += r; fallbackG += g; fallbackB += b; fallbackCount += 1

                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let delta = maxC - minC

                let bri = maxC
                let sat = maxC > 0.001 ? delta / maxC : 0.0

                // Skip near-black, near-white, or completely desaturated grays
                if bri < 0.14 || sat < 0.15 { continue }

                var hue: Double = 0
                if delta > 0.0001 {
                    if maxC == r {
                        hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
                    } else if maxC == g {
                        hue = ((b - r) / delta) + 2.0
                    } else {
                        hue = ((r - g) / delta) + 4.0
                    }
                    hue /= 6.0
                    if hue < 0 { hue += 1.0 }
                }

                // Favor vivid, mid-to-bright colors so edge light glows richly
                let w = pow(sat, 1.45) * (0.35 + 0.65 * bri)
                let idx = min(bucketCount - 1, Int(hue * Double(bucketCount)))
                let rad = hue * 2.0 * .pi
                buckets[idx].weight += w
                buckets[idx].hueSin += sin(rad) * w
                buckets[idx].hueCos += cos(rad) * w
                buckets[idx].satSum += sat * w
                buckets[idx].briSum += bri * w
            }
        }

        let sortedIndices = buckets.indices.sorted { buckets[$0].weight > buckets[$1].weight }

        func colorFromBucket(_ idx: Int) -> HSVColor {
            let b = buckets[idx]
            guard b.weight > 0 else {
                return HSVColor(hue: 0.78, saturation: 0.8, brightness: 0.95)
            }
            var avgHue = atan2(b.hueSin, b.hueCos) / (2.0 * .pi)
            if avgHue < 0 { avgHue += 1.0 }
            let avgSat = min(1.0, max(0.55, (b.satSum / b.weight) * 1.15))
            let avgBri = min(1.0, max(0.75, (b.briSum / b.weight) * 1.15))
            return HSVColor(hue: avgHue, saturation: avgSat, brightness: avgBri)
        }

        guard let topIdx = sortedIndices.first, buckets[topIdx].weight > 0.01 else {
            // Monochrome cover fallback -> cool luminous cyan/indigo glow
            if fallbackCount > 0 {
                let c = NSColor(
                    red: fallbackR / fallbackCount,
                    green: fallbackG / fallbackCount,
                    blue: fallbackB / fallbackCount,
                    alpha: 1
                )
                var base = HSVColor.from(nsColor: c)
                base.saturation = max(0.35, base.saturation)
                base.brightness = max(0.75, base.brightness)
                let sec = HSVColor(
                    hue: (base.hue + 0.12).truncatingRemainder(dividingBy: 1.0),
                    saturation: min(1.0, base.saturation + 0.2),
                    brightness: base.brightness
                )
                return (base, sec)
            }
            return (
                HSVColor(hue: 0.78, saturation: 0.82, brightness: 0.95),
                HSVColor(hue: 0.56, saturation: 0.85, brightness: 0.95)
            )
        }

        let primary = colorFromBucket(topIdx)

        // Pick secondary from a visually distinct hue bucket (at least 4 buckets = ~40 deg away)
        var secondary: HSVColor?
        for idx in sortedIndices.dropFirst() {
            guard buckets[idx].weight > buckets[topIdx].weight * 0.08 else { break }
            let dist = min(abs(idx - topIdx), bucketCount - abs(idx - topIdx))
            if dist >= 4 {
                secondary = colorFromBucket(idx)
                break
            }
        }

        let resolvedSecondary = secondary ?? HSVColor(
            hue: (primary.hue + 0.14).truncatingRemainder(dividingBy: 1.0),
            saturation: min(1.0, primary.saturation * 0.95),
            brightness: min(1.0, primary.brightness * 0.95)
        )

        return (primary, resolvedSecondary)
    }
}
