# StitchMagical

A SwiftUI utility for turning 2–30 overlapping screenshots of one chat into one PNG. Works on iPhone and iPad with iOS or iPadOS 18 and later. All image processing, OCR and language model inference run on the device.

## Run

1. Open `StitchMagical.xcodeproj` in Xcode 26 or later on macOS. Select the shared **StitchMagical** scheme and an iPhone simulator. No packages, service credentials or backend are needed.
2. Run with **⌘R**. Choose **Try a sample → Quick chat** for 3 shuffled screenshots (2 joins, about 768 × 3136 pixels) or **Long chat** for 12 (11 joins, about 768 × 10336 pixels). Use the eye button to hide the join markers. Markers are never exported.
3. For your own device, choose a signing team under **Signing & Capabilities** and a unique bundle identifier if necessary. For the most reliable matches, keep the keyboard closed, keep font size and orientation fixed, and leave a few messages in common when scrolling. Select images in approximate reading order when possible.
4. Check any flagged joins and tap individual screenshots to adjust their top and bottom edges. **Order** can rearrange or remove pictures and recalculate crops. **Export** can save to Photos or share the PNG, including to Files.

The Xcode canvas preview lives in `StitchMagicalApp.swift`. Run tests with **⌘U**. The shared scheme includes matching, image decoding, orientation, crop, export and sample integration tests. The sample test verifies the order, joins and exported PNG for 3 screenshots before processing 12. A separate matcher test checks all 29 joins in a shuffled batch of 30 synthetic screenshots. The GitHub Actions workflow in `.github/workflows/ios.yml` runs simulator tests on pushes to main, pull requests and manual dispatch.

## On-device sorting

- Vision reads text. The matcher looks for consistent vertical translations between screenshot pairs, ignores common header and composer areas during matching, and prefers joins in gaps between messages. It uses OCR continuity as secondary ordering evidence.
- When some joins are uncertain, the app can send short OCR excerpts to the **on-device** system language model in Apple's Foundation Models framework. This requires iOS 26 or later, eligible hardware, Apple Intelligence enabled and a ready model. Settings shows availability and lets you turn off this step.
- A valid generated order must contain every source ID exactly once. Verified strips stay together. Only image alignment or the user's trims can remove pixels. With insufficient text, unavailable intelligence or a failed request, the app keeps the local matcher's result.
- To exercise model sorting on a supported device, select two out-of-order screenshots with clear conversational context but no visual overlap. Check the status beneath the preview and inspect the order. Model output can vary. Unmatched boundaries remain flagged even when ordering succeeds.

## Limits and privacy

The app handles one conversation per stitch. Mixed threads, changing backgrounds, different zoom levels, missing messages and repeated content can cause incorrect matches. Review the result before sharing. The app cannot recover missing text. It keeps unmatched images for manual inspection.

PNG output uses an sRGB canvas capped at 2048 pixels wide, 32,760 pixels high and 24 megapixels. Large batches scale down to stay within that budget. Split very long conversations into smaller batches to retain more detail.

The Photos picker grants access to the selected items. Saving asks only for permission to add photos. Input copies and PNGs live in a temporary per-session directory removed when the session is released. The app clears leftover session directories at the next launch. It does not store a chat history or upload screenshots. The exported image may still contain private details such as names, notifications and timestamps.
