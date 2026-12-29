#if os(iOS)
import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import StitchMagical

final class PipelineTests: XCTestCase {
    @MainActor
    func testThreeThenTwelveShuffledScreenshotsThroughPNGExport() async throws {
        // A failing baseline stops the test before processing the longer chat.
        let cases: [(SampleChat, [Int], Int)] = [
            (.short, [1, 2, 0], 3136),
            (.long, [4, 8, 1, 6, 11, 3, 9, 5, 0, 10, 7, 2], 10336)
        ]
        for (sample, order, height) in cases {
            let directory = try temporaryDirectory()
            let urls = try await sample.write(to: directory)
            let pipeline = Pipeline()
            let result = try await pipeline.analyze(urls, useAI: true) { _ in }
            let pieces = result.pieces
            guard pieces.map(\.index) == order else {
                return XCTFail("\(sample) expected \(order), got \(pieces.map(\.index))")
            }
            guard result.intelligence == "Matched by overlap",
                  pieces.first?.top == 0, pieces.last?.bottom == 1,
                  pieces.allSatisfy({ !$0.uncertain && $0.top < $0.bottom }) else {
                return XCTFail("\(sample) left a gap or an unverified crop: \(pieces)")
            }
            let sourceHeight = 1536.0
            for i in 1..<pieces.count {
                // Match registration happens on a grayscale thumbnail. Allow one
                // thumbnail row when converting the shift back to source pixels.
                let thumbnailHeight = result.scans[pieces[i].index].height
                let shift = (pieces[i - 1].bottom - pieces[i].top) * sourceHeight
                let tolerance = sourceHeight / Double(thumbnailHeight)
                guard abs(shift - 800) <= tolerance else {
                    return XCTFail("\(sample) join \(i) shifted \(shift) pixels, expected 800 ± \(tolerance)")
                }
            }
            let destination = directory.appendingPathComponent("sample.png")
            try await pipeline.render(urls, pieces: pieces, to: destination)
            let image = try XCTUnwrap(UIImage(contentsOfFile: destination.path)?.cgImage)
            let croppedHeight = pieces.reduce(0) { rows, piece in
                rows + Int(((piece.bottom - piece.top) * sourceHeight).rounded())
            }
            XCTAssertEqual(image.width, 768)
            XCTAssertEqual(image.height, croppedHeight)
            // Join estimates can accumulate up to one thumbnail row per join.
            let heightTolerance = 8 * (pieces.count - 1) + pieces.count
            guard abs(image.height - height) <= heightTolerance else {
                return XCTFail("\(sample) exported \(image.height) rows, expected \(height) ± \(heightTolerance)")
            }
        }
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    /// A dark top half and bright bottom half make either axis flip observable.
    private func bands() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bounds = CGRect(x: 0, y: 0, width: 96, height: 192)
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { renderer in
            renderer.cgContext.setFillColor(gray: 0, alpha: 1)
            renderer.fill(bounds)
            renderer.cgContext.setFillColor(gray: 1, alpha: 1)
            renderer.fill(CGRect(x: 0, y: 96, width: 96, height: 96))
        }
    }

    private func intensity(_ image: CGImage, x: Int, y: Int) throws -> UInt8 {
        let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return try XCTUnwrap(context.data).load(as: UInt8.self)
    }

    func testAnalysisWithoutAIKeepsTopRowFirst() async throws {
        let url = try temporaryDirectory().appendingPathComponent("bands.png")
        try XCTUnwrap(bands().pngData()).write(to: url)
        let result = try await Pipeline().analyze([url], useAI: false) { _ in }
        let scan = try XCTUnwrap(result.scans.first)
        XCTAssertEqual(result.pieces.map(\.index), [0])
        XCTAssertEqual(scan.width, 96)
        XCTAssertEqual(scan.height, 192)
        XCTAssertEqual(scan.pixels.count, 96 * 192)
        XCTAssertEqual(scan.pixels.first, 0)
        XCTAssertEqual(scan.pixels.last, 255)
        XCTAssertEqual(result.intelligence, "Apple Intelligence off")
    }

    func testExportUsesCroppedStripsInOrderAndLeavesOldFileOnError() async throws {
        let directory = try temporaryDirectory()
        let source = directory.appendingPathComponent("bands.png")
        let destination = directory.appendingPathComponent("stitched.png")
        let data = try XCTUnwrap(bands().pngData())
        try data.write(to: source)
        try data.write(to: destination)
        let pipeline = Pipeline()
        let strips = [
            Piece(index: 0, top: 0.5, bottom: 1, uncertain: false),
            Piece(index: 0, top: 0, bottom: 0.25, uncertain: true)
        ]
        try await pipeline.render([source], pieces: strips, to: destination)
        let export = try Data(contentsOf: destination)
        XCTAssertEqual(Array(export.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        let image = try XCTUnwrap(UIImage(data: export)?.cgImage)
        XCTAssertEqual(image.width, 96)
        XCTAssertEqual(image.height, 144)
        XCTAssertEqual(try intensity(image, x: 30, y: 95), 255)
        XCTAssertEqual(try intensity(image, x: 30, y: 96), 0)

        do {
            let bad = Piece(index: 0, top: 0.6, bottom: 0.3, uncertain: false)
            try await pipeline.render([source], pieces: [bad], to: destination)
            XCTFail("Expected an invalid crop to throw")
        } catch {
            XCTAssertEqual(try Data(contentsOf: destination), export)
        }
    }

    func testExifRotationAffectsThumbnailAndExport() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("rotated.jpg")
        let destination = directory.appendingPathComponent("stitched.png")
        let writer = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ))
        let properties = [kCGImagePropertyOrientation: 6] as CFDictionary
        CGImageDestinationAddImage(writer, try XCTUnwrap(bands().cgImage), properties)
        XCTAssertTrue(CGImageDestinationFinalize(writer))

        let pipeline = Pipeline()
        let thumbnail = try await pipeline.thumbnail(url, maxSize: 96)
        XCTAssertEqual(thumbnail.size, CGSize(width: 96, height: 48))
        let full = Piece(index: 0, top: 0, bottom: 1, uncertain: false)
        try await pipeline.render([url], pieces: [full], to: destination)
        let image = try XCTUnwrap(UIImage(contentsOfFile: destination.path)?.cgImage)
        XCTAssertEqual(image.width, 192)
        XCTAssertEqual(image.height, 96)
        XCTAssertGreaterThan(try intensity(image, x: 30, y: 40), 240)
        XCTAssertLessThan(try intensity(image, x: 160, y: 40), 15)
    }
}
#endif
