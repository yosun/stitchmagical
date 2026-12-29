import Foundation

/// The pixel buffer contains one byte per pixel, top row first. All scans
/// of the same conversation should be scaled to the same width.
struct Scan: Sendable {
    let width: Int
    let height: Int
    let pixels: [UInt8]
    let lines: [String]
}

/// Keep the vertical interval [top, bottom) of the original screenshot.
/// A flagged boundary before this piece needs review. Never guess a crop.
struct Piece: Sendable {
    var index: Int
    var top: Double
    var bottom: Double
    var uncertain: Bool
}

enum Matcher {
    static func plan(_ scans: [Scan], order: [Int]? = nil) -> [Piece] {
        let images = scans.map(Image.init)
        if let order {
            return assemble(order.filter { scans.indices.contains($0) }) { a, b in
                match(images[a], images[b])
            }
        }

        var joins: [Int: [Int: Join]] = [:]
        var links: [(from: Int, to: Int, score: Double)] = []
        // Keep duplicates available for review but don't let them create two
        // separate chains covering the same part of a conversation.
        var unique: [Int] = []
        for index in images.indices {
            if !unique.contains(where: { duplicate(images[$0], images[index]) }) {
                unique.append(index)
            }
        }
        for i in unique {
            for j in unique where i != j {
                let text = continuity(images[i].lines, images[j].lines)
                if let join = match(images[i], images[j]) {
                    joins[i, default: [:]][j] = join
                    links.append((i, j, join.score + text * 0.08))
                } else if text > 0 {
                    // Reading order can be useful even when the pixels differ.
                    // Only a measured displacement is allowed to remove pixels.
                    links.append((i, j, text))
                }
            }
            if Task.isCancelled { return [] }
        }

        // A→C may align to an integer row while A→B and B→C need fractional
        // offsets. Prefer the intermediate frame when both shifts add up.
        links.removeAll { link in
            guard let outgoing = joins[link.from], let direct = outgoing[link.to] else { return false }
            return outgoing.contains { middle, first in
                guard let second = joins[middle]?[link.to] else { return false }
                return abs(first.shift + second.shift - direct.shift) <= 1
            }
        }

        // Place the strongest overlaps first. Appending only to chain ends
        // avoids cycles and prevents a screenshot from being used twice.
        var chains = images.indices.map { [$0] }
        for link in links.sorted(by: { $0.score > $1.score }) {
            guard let left = chains.firstIndex(where: { $0.last == link.from }),
                  let right = chains.firstIndex(where: { $0.first == link.to }),
                  left != right else { continue }
            let suffix = chains[right]
            chains[left] += suffix
            chains.remove(at: right)
        }
        // When there is no evidence between chains, retain selection order.
        let order = chains.sorted { ($0.min() ?? 0) < ($1.min() ?? 0) }.flatMap { $0 }
        return assemble(order) { joins[$0]?[$1] }
    }

    /// Model output is only a proposed permutation. It cannot delete an
    /// image, split a verified strip, or supply coordinates for a seam.
    static func refine(_ pieces: [Piece], suggestion: [Int], scans: [Scan]) -> [Piece] {
        let original = pieces.map(\.index)
        guard suggestion.sorted() == original.sorted(),
              Set(suggestion).count == suggestion.count,
              suggestion.allSatisfy({ scans.indices.contains($0) }) else { return pieces }

        var strips: [[Int]] = []
        for piece in pieces {
            if strips.isEmpty || piece.uncertain {
                strips.append([piece.index])
            } else {
                strips[strips.count - 1].append(piece.index)
            }
        }
        let rank = Dictionary(uniqueKeysWithValues: zip(suggestion, suggestion.indices))
        func position(_ strip: [Int]) -> Int {
            strip.compactMap { rank[$0] }.min() ?? 0
        }
        let reordered = strips.sorted { position($0) < position($1) }.flatMap { $0 }
        return reordered == original ? pieces : plan(scans, order: reordered)
    }

    private struct Join {
        let shift: Double
        let end: Double
        let start: Double
        let error: Double
        let score: Double
    }

    private static func assemble(
        _ order: [Int], lookup: (Int, Int) -> Join?
    ) -> [Piece] {
        var pieces = order.map { Piece(index: $0, top: 0, bottom: 1, uncertain: true) }
        guard !pieces.isEmpty else { return [] }
        pieces[0].uncertain = false
        for i in 1..<pieces.count {
            let a = order[i - 1]
            let b = order[i]
            if let join = lookup(a, b), join.end > pieces[i - 1].top {
                pieces[i - 1].bottom = join.end
                pieces[i].top = join.start
                pieces[i].uncertain = false
            }
        }
        return pieces
    }

    /// Compare text near the tail to text near the next head. Ignore short
    /// timestamp/status lines and avoid treating a shared title as a link.
    private static func continuity(_ a: [String], _ b: [String]) -> Double {
        var best = 0
        for i in max(0, a.count - 10)..<a.count where i > 0 {
            for j in 0..<min(b.count, 4) where a[i] == b[j] {
                var length = 0
                var count = 0
                while i + count < a.count, j + count < b.count, a[i + count] == b[j + count] {
                    length += a[i + count].count
                    count += 1
                }
                if i + count >= a.count - 1, length >= (count > 1 ? 14 : 22) {
                    best = max(best, length)
                }
            }
        }
        return min(1, Double(best) / 60)
    }

    private struct Row {
        let left: Int
        let middle: Int
        let right: Int
        let detail: Int
    }

    private struct Image {
        let width: Int
        let height: Int
        let lines: [String]
        var pixels: [UInt8] = []
        var rows: [Row] = []

        init(_ scan: Scan) {
            width = scan.width
            height = scan.height
            lines = scan.lines.map { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
                .filter { $0.count >= 5 }
            guard width >= 12, height >= 32, scan.pixels.count / width == height else { return }
            // Mild vertical smoothing makes subpixel scrolling less disruptive.
            pixels = scan.pixels
            rows.reserveCapacity(height)
            for y in 0..<height {
                var left = 0, middle = 0, right = 0, detail = 0
                for x in 1..<(width - 1) {
                    let p = y * width + x
                    if y > 0 && y + 1 < height {
                        let sides = Int(scan.pixels[p - width]) + Int(scan.pixels[p + width])
                        pixels[p] = UInt8((sides + 2 * Int(scan.pixels[p]) + 2) / 4)
                    }
                    // Disregard the outside margin, including scroll indicators.
                    if x < 2 || x >= width - 3 { continue }
                    let value = Int(pixels[p])
                    if x < width / 3 { left += value }
                    else if x < 2 * width / 3 { middle += value }
                    else { right += value }
                    detail += abs(value - Int(pixels[p - 1]))
                    if y > 0 { detail += abs(value - Int(pixels[p - width])) }
                }
                rows.append(Row(left: left, middle: middle, right: right, detail: detail))
            }
        }

        // Ignore the status bar, navigation title, composer and home indicator
        // during registration, but keep them at the two outside ends.
        var head: Int { min(height * 16 / 100, width * 36 / 100) }
        var foot: Int { height - min(height * 12 / 100, width * 26 / 100) }
    }

    private static func duplicate(_ a: Image, _ b: Image) -> Bool {
        guard a.width == b.width, a.height == b.height, !a.rows.isEmpty, !b.rows.isEmpty else { return false }
        let threshold = (a.foot - a.head) * a.width / 2
        var delta = 0
        for p in (a.head * a.width)..<(a.foot * a.width) {
            delta += abs(Int(a.pixels[p]) - Int(b.pixels[p]))
            if delta > threshold { return false }
        }
        return true
    }

    private static func match(_ a: Image, _ b: Image) -> Join? {
        guard a.width == b.width, !a.rows.isEmpty, !b.rows.isEmpty, !duplicate(a, b) else { return nil }
        let minShift = max(3, a.width / 24)
        let last = a.foot - b.head - max(10, a.width / 6)
        let first = max(minShift, a.height - b.height + minShift)
        guard first <= last else { return nil }

        // Sum absolute differences of three horizontal bands per row. This
        // cheaply bounds the full pixel error from below at every translation.
        var candidates: [(shift: Int, error: Double)] = []
        for shift in first...last {
            let start = max(a.head, b.head + shift)
            let end = min(a.foot, b.foot + shift)
            guard start < end else { continue }
            var delta = 0, detail = 0, active = 0
            for y in start..<end {
                let l = a.rows[y]
                let r = b.rows[y - shift]
                delta += abs(l.left - r.left) + abs(l.middle - r.middle) + abs(l.right - r.right)
                detail += l.detail + r.detail
                if min(l.detail, r.detail) >= a.width * 2 { active += 1 }
            }
            if active >= 8, detail >= a.width * 80, 5 * delta < detail {
                candidates.append((shift, Double(delta) / Double(detail)))
            }
        }

        var verified: [(shift: Int, join: Join)] = []
        for candidate in candidates.sorted(by: { $0.error < $1.error }).prefix(6) {
            guard let join = verify(a, b, shift: candidate.shift) else { continue }
            verified.append((candidate.shift, join))
        }
        guard let best = verified.max(by: { $0.join.score < $1.join.score }) else { return nil }
        // Neighboring offsets can both match after downsampling. Two separate
        // plausible displacements, however, suggest a repeating pattern.
        if verified.contains(where: {
            abs($0.shift - best.shift) > 1 && $0.join.error <= best.join.error + 0.045
        }) { return nil }
        return best.join
    }

    private static func verify(_ a: Image, _ b: Image, shift: Int) -> Join? {
        let start = max(a.head, b.head + shift)
        let end = min(a.foot, b.foot + shift)
        let w = a.width
        var delta = 0, detail = 0, shapeDelta = 0, shape = 0
        var correlation = 0, energy = 0
        for y in start..<end {
            detail += a.rows[y].detail + b.rows[y - shift].detail
            for x in 2..<(w - 3) {
                let p = y * w + x
                let q = p - shift * w
                let left = Int(a.pixels[p])
                let right = Int(b.pixels[q])
                delta += abs(left - right)
                let gradient = Int(b.pixels[q - w]) - Int(b.pixels[q + w])
                correlation += (left - right) * gradient
                energy += gradient * gradient
                let dx = left - Int(a.pixels[p - 1])
                let otherDX = right - Int(b.pixels[q - 1])
                shapeDelta += abs(dx - otherDX)
                shape += abs(dx) + abs(otherDX)
            }
        }
        // A large field of identical wallpaper is not evidence of a match.
        guard shape > w * 20 else { return nil }
        let error = Double(delta) / Double(detail)
        let edgeError = Double(shapeDelta) / Double(shape)
        let mae = Double(delta) / Double((end - start) * (w - 5))
        guard error < 0.20, edgeError < 0.45, mae < 7 else { return nil }

        // Fit a fractional vertical translation to the intensity residual by
        // least squares. One thumbnail row can span many source pixels.
        let estimate = 2 * Double(correlation) / Double(max(1, energy))
        let correction = min(0.55, max(-0.55, estimate))
        if end - start <= w / 3 {
            // A single bubble can dominate a short overlap, hiding a change
            // in the text. Check each 2×2 block after compensating for scroll.
            var previous = [Double](repeating: 0, count: w)
            for y in start..<end {
                var left = 0.0
                for x in 2..<(w - 3) {
                    let p = y * w + x
                    let q = p - shift * w
                    let gradient = Int(b.pixels[q - w]) - Int(b.pixels[q + w])
                    let difference = Double(a.pixels[p]) - Double(b.pixels[q])
                    let residual = abs(difference - correction * Double(gradient) / 2)
                    let pair = left + residual
                    if pair + previous[x] > 4 * 16 { return nil }
                    previous[x] = pair
                    left = residual
                }
            }
        }

        // Among nearby exact cuts prefer a quiet inter-message gap. Both
        // cuts use the same displacement, so even a continuous bubble aligns.
        let mid = (start + end) / 2
        let radius = min((end - start) / 3, shift / 3, max(3, w / 7))
        var cut = mid, least = Int.max
        for y in (mid - radius)...(mid + radius) {
            let cost = a.rows[y].detail + b.rows[y - shift].detail + abs(mid - y) * w / 4
            if cost < least { cut = y; least = cost }
        }
        let coverage = Double(end - start) / Double(a.foot - a.head)
        let residual = error + edgeError * 0.2
        return Join(shift: Double(shift) + correction,
                    end: Double(cut) / Double(a.height),
                    start: (Double(cut - shift) - correction) / Double(b.height),
                    error: residual, score: 2 + coverage - residual)
    }
}
