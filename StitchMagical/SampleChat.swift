import UIKit

/// Overlapping views of one fictional chat, deliberately out of order.
/// Using actual images here exercises the same OCR and matching path as Photos.
enum SampleChat: Sendable {
    case short, long

    private var pages: [Int] {
        switch self {
        case .short: [2, 0, 1]
        case .long: [8, 2, 11, 5, 0, 7, 3, 10, 1, 6, 9, 4]
        }
    }

    @concurrent
    func write(to directory: URL) async throws -> [URL] {
        let messages: [(outgoing: Bool, text: String)] = [
            (false, "Did you see the forecast?"),
            (true, "Clear skies all weekend!"),
            (false, "Perfect for a sunrise hike ☀️"),
            (true, "I’m in. Which trail?"),
            (false, "What about Eagle Peak?"),
            (false, "There’s a lake at the top."),
            (true, "Oh, the one with the bridge?"),
            (false, "Yes! Near the old mill."),
            (true, "I’ll bring my camera 📷"),
            (true, "What time do we leave?"),
            (false, "Pick you up at 5:30?"),
            (true, "That early? 😅"),
            (false, "I’ll bring coffee."),
            (true, "Deal. Make mine a double."),
            (false, "And breakfast?"),
            (true, "I can grab some pastries"),
            (true, "Almond croissant for you?"),
            (false, "You know me too well 🥐"),
            (false, "Don’t forget a jacket!"),
            (true, "Already packed it."),
            (false, "See you in the morning!"),
            (true, "Can’t wait ✨"),
            (false, "Morning! I’m outside."),
            (true, "Coming down now"),
            (true, "I got the last two croissants!"),
            (false, "Hero 🥐"),
            (false, "Did we pack the map?"),
            (true, "Downloaded it last night"),
            (false, "Good call. No signal up there."),
            (true, "How far is the drive?"),
            (false, "Just under an hour."),
            (true, "Plenty of time for a playlist"),
            (false, "You’re on DJ duty 🎶"),
            (true, "First song is a surprise"),
            (true, "Hey, where did you park?"),
            (false, "Past the blue mailbox"),
            (false, "By the big oak tree"),
            (true, "I see you!"),
            (false, "That view was unreal."),
            (true, "Right? All that pink mist!"),
            (false, "Did you get the heron?"),
            (true, "Only a blur of feathers 😅"),
            (true, "But look at the lake!"),
            (false, "It looks like a mirror."),
            (true, "One for the wall?"),
            (false, "Definitely the wide shot."),
            (false, "Can you send the original?"),
            (true, "Sure, after I get home."),
            (false, "Thanks for the pastries 💛"),
            (true, "Thanks for getting me up!"),
            (true, "My legs are already sore"),
            (false, "Those last few steps..."),
            (true, "More like a hundred!"),
            (false, "Worth it though."),
            (true, "Absolutely."),
            (false, "Want to do another one?"),
            (true, "Maybe after a nap 😂"),
            (false, "How about next month?"),
            (false, "There’s a coastal walk."),
            (true, "The lighthouse loop?"),
            (false, "Yep. It starts at the pier."),
            (true, "I’ve always wanted to go"),
            (true, "Is it dog friendly?"),
            (false, "On a leash, yes!"),
            (true, "Pip will be thrilled 🐾"),
            (false, "We can stop at the beach."),
            (true, "I’ll pack his tennis ball."),
            (false, "And a towel!"),
            (true, "Two towels, knowing Pip."),
            (false, "Good point."),
            (false, "Saturday the 14th?"),
            (true, "Let me check my calendar"),
            (true, "All clear!"),
            (false, "This time we can sleep in."),
            (true, "Say 9 at the pier?"),
            (false, "Perfect. I’ll text the pin."),
            (true, "My turn to bring coffee ☕️"),
            (false, "Deal! See you there.")
        ]
        let paper = UIColor.white
        let ink = UIColor(red: 0.12, green: 0.10, blue: 0.22, alpha: 1)
        let purple = UIColor(red: 0.41, green: 0.28, blue: 0.93, alpha: 1)
        let gray = UIColor(white: 0.94, alpha: 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 384, height: 768), format: format)
        return try pages.map { page in
            try Task.checkCancellation()
            let url = directory.appendingPathComponent("sample-\(page).png")
            let png = renderer.pngData { ctx in
                func pill(_ rect: CGRect, _ color: UIColor) {
                    color.setFill()
                    UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2).fill()
                }
                func draw(_ text: String, at x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                          _ color: UIColor, bold: Bool = false) {
                    let font = UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
                    (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                        .font: font, .foregroundColor: color
                    ])
                }

                paper.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 384, height: 768))
                draw("9:41", at: 24, 8, 13, ink, bold: true)
                pill(CGRect(x: 18, y: 36, width: 40, height: 40), purple)
                draw("M", at: 30, 45, 17, paper, bold: true)
                draw("Mia", at: 70, 35, 18, ink, bold: true)
                draw("Sample conversation", at: 70, 58, 12, .darkGray)
                ctx.cgContext.saveGState()
                ctx.cgContext.clip(to: CGRect(x: 0, y: 88, width: 384, height: 616))
                for (i, message) in messages.enumerated() {
                    let y = CGFloat(98 + i * 64 - page * 400)
                    guard y < 704, y + 44 > 88 else { continue }
                    let width = (message.text as NSString).size(withAttributes: [
                        .font: UIFont.systemFont(ofSize: 17)
                    ]).width.rounded(.up) + 32
                    let x = message.outgoing ? 368 - width : 16
                    pill(CGRect(x: x, y: y, width: width, height: 44),
                         message.outgoing ? purple : gray)
                    draw(message.text, at: x + 16, y + 11, 17, message.outgoing ? paper : ink)
                }
                ctx.cgContext.restoreGState()
                pill(CGRect(x: 16, y: 710, width: 352, height: 42), gray)
                draw("Message", at: 33, 721, 16, .darkGray)
            }
            try Task.checkCancellation()
            try png.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        }
    }
}
