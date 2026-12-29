import XCTest
@testable import StitchMagical

final class MatchingTests: XCTestCase {
    private let width = 96
    private let height = 208

    // Render a continuous, deterministic timeline with alternating left/right
    // bubbles under fixed navigation chrome and above a fixed composer.
    private func chat(_ offset: Int, fraction: Int = 0) -> Scan {
        func tone(_ x: Int, _ y: Int) -> Int {
            let entry = y / 24
            let row = y % 24
            let left = entry.isMultiple(of: 2) ? 4 : 28
            let span = 41 + (entry * 19) % 23
            guard x >= left, x < left + span, row < 20 else { return 255 }
            // Vary glyph positions within each entry so long conversations
            // don't repeat the same text pattern every few screens.
            let seed = x * 37 + entry * (x + row * 53 + 31) + row * 7
            let glyph = seed % 1009 % 31
            if x > left + 3, x < left + span - 3, row % 9 > 2, glyph < 10 {
                return entry.isMultiple(of: 2) ? 40 : 245
            }
            return entry.isMultiple(of: 2) ? 220 : 91
        }
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                if y < 31 || y > 185 {
                    pixels.append(UInt8((x + y * 9) % 256))
                } else {
                    let first = tone(x, offset + y)
                    let next = tone(x, offset + y + 1)
                    pixels.append(UInt8((first * (10 - fraction) + next * fraction) / 10))
                }
            }
        }
        return Scan(width: width, height: height, pixels: pixels, lines: [])
    }

    private func plain(_ lines: [String] = [], tone: UInt8 = 255) -> Scan {
        Scan(width: width, height: height, pixels: Array(repeating: tone, count: width * height), lines: lines)
    }

    func testUnorderedScreenshotsAlignUnderStationaryChrome() {
        let result = Matcher.plan([chat(151), chat(0), chat(232), chat(74)])
        XCTAssertEqual(result.map(\.index), [1, 3, 0, 2])
        XCTAssertFalse(result.contains(where: { $0.uncertain }))
        XCTAssertEqual(result.first?.top, 0)
        XCTAssertEqual(result.last?.bottom, 1)
        for (i, shift) in [74, 77, 81].enumerated() {
            let delta = result[i].bottom - result[i + 1].top
            XCTAssertEqual(delta * Double(height), Double(shift), accuracy: 0.01)
            XCTAssertGreaterThan(result[i].bottom, result[i].top)
        }
    }

    func testFractionalScroll() {
        let result = Matcher.plan([chat(87, fraction: 3), chat(0)])
        XCTAssertEqual(result.map(\.index), [1, 0])
        XCTAssertFalse(result[1].uncertain)
        let shift = (result[0].bottom - result[1].top) * Double(height)
        XCTAssertEqual(shift, 87.3, accuracy: 0.51)
    }

    func testDenseCapturesKeepIntermediateFractionalFrame() {
        // The two outer screens match exactly, but jumping directly between
        // them would leave the middle capture as a duplicate at the end.
        let pieces = Matcher.plan([chat(21), chat(10, fraction: 4), chat(0)])
        XCTAssertEqual(pieces.map(\.index), [2, 1, 0])
        XCTAssertTrue(pieces.allSatisfy { !$0.uncertain && $0.top < $0.bottom })
        for i in 1..<pieces.count {
            let shift = (pieces[i - 1].bottom - pieces[i].top) * Double(height)
            XCTAssertEqual(shift, i == 1 ? 10.4 : 10.6, accuracy: 0.5)
        }
    }

    func testThirtyShuffledScreenshotsRecoverEveryJoin() {
        let count = 30
        let offsets: [Int] = (0..<count).map { i in i * 83 + (i * 7) % 13 }
        // 13 and 30 are coprime, giving a fixed permutation of all 30 frames.
        let shuffled = offsets.indices.map { offsets[($0 * 13 + 5) % count] }
        let result = Matcher.plan(shuffled.map { chat($0) })
        let expected = shuffled.indices.sorted { shuffled[$0] < shuffled[$1] }
        XCTAssertEqual(result.map(\.index), expected)
        XCTAssertEqual(result.first?.top, 0)
        XCTAssertEqual(result.last?.bottom, 1)
        XCTAssertTrue(result.allSatisfy { $0.top < $0.bottom })
        guard result.count == count else { return }
        for i in 1..<count {
            XCTAssertFalse(result[i].uncertain, "Unresolved join \(i)")
            let step = offsets[i] - offsets[i - 1]
            let shift = (result[i - 1].bottom - result[i].top) * Double(height)
            XCTAssertEqual(shift, Double(step), accuracy: 0.01, "Incorrect join \(i)")
        }
    }

    func testRepeatedAndBlankImagesAreNotCropped() {
        for scan in [chat(0), plain()] {
            let result = Matcher.plan([scan, scan])
            XCTAssertEqual(result.map(\.index), [0, 1])
            XCTAssertEqual(result.map(\.uncertain), [false, true])
            XCTAssertTrue(result.allSatisfy { $0.top == 0 && $0.bottom == 1 })
        }
    }

    func testShortOverlapRejectsDifferentTextInsideMatchingBubble() {
        func bubble(_ offset: Int, changed: Bool = false) -> Scan {
            var pixels = plain().pixels
            for y in 164..<180 {
                let row = (y - offset) * width
                for x in 44..<90 { pixels[row + x] = 122 }
                if (169..<173).contains(y) {
                    for x in stride(from: 49, to: 66, by: 3) { pixels[row + x] = 231 }
                    if changed {
                        for x in 69..<72 { pixels[row + x] = 210 }
                    }
                }
            }
            return Scan(width: width, height: height, pixels: pixels, lines: [])
        }
        let matched = Matcher.plan([bubble(0), bubble(128)])
        XCTAssertFalse(matched[1].uncertain)
        let different = Matcher.plan([bubble(0), bubble(128, changed: true)])
        XCTAssertTrue(different[1].uncertain)
        XCTAssertEqual(different[0].bottom, 1)
        XCTAssertEqual(different[1].top, 0)
    }

    func testMultiplePlausibleDisplacementsNeedReview() {
        let timeline = chat(0).pixels
        func pattern(_ shift: Int) -> Scan {
            var pixels: [UInt8] = []
            for row in 0..<height {
                let start = (48 + (row + shift) % 24) * width
                pixels.append(contentsOf: timeline[start..<(start + width)])
            }
            return Scan(width: width, height: height, pixels: pixels, lines: [])
        }
        let result = Matcher.plan([pattern(0), pattern(11)])
        XCTAssertTrue(result[1].uncertain)
        XCTAssertEqual(result[0].bottom, 1)
        XCTAssertEqual(result[1].top, 0)
    }

    func testTextSuggestsOrderWithoutTrimmingPixels() {
        let a = plain(["Starting here", "Meet me outside at the station?"])
        let b = plain(["meet me outside at the station", "On my way."], tone: 42)
        let result = Matcher.plan([b, a])
        XCTAssertEqual(result.map(\.index), [1, 0])
        XCTAssertTrue(result[1].uncertain)
        XCTAssertEqual(result[0].bottom, 1)
        XCTAssertEqual(result[1].top, 0)
    }

    func testModelMayReorderButCannotSplitOrDeleteStrips() {
        let scans = [chat(0), chat(90), plain()]
        let pieces = Matcher.plan(scans)
        let rearranged = Matcher.refine(pieces, suggestion: [2, 1, 0], scans: scans)
        XCTAssertEqual(rearranged.map(\.index), [2, 0, 1])
        XCTAssertEqual(rearranged.map(\.uncertain), [false, true, false])
        XCTAssertEqual(rearranged[1].bottom, pieces[0].bottom)
        for invalid in [[0], [2, 2, 0], [0, 1, 99]] {
            let result = Matcher.refine(pieces, suggestion: invalid, scans: scans)
            XCTAssertEqual(result.map(\.index), pieces.map(\.index))
        }
    }

    func testExplicitOrderAndEmptyInput() {
        XCTAssertTrue(Matcher.plan([]).isEmpty)
        let result = Matcher.plan([chat(0), chat(81), chat(161)], order: [1, 0])
        XCTAssertEqual(result.map(\.index), [1, 0])
        XCTAssertTrue(result[1].uncertain)
        XCTAssertTrue(result.allSatisfy { $0.top == 0 && $0.bottom == 1 })
    }
}
