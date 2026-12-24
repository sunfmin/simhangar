// Two programs of scripts/prompt.sh, by what it compiles for: on a
// simulator, an app that asks for the contacts as it opens, so the system's
// prompt stands over it; on the Mac, one that says of a picture of the
// screen whether that prompt has dimmed the app's white (`dimmed <png>`), or
// how much of it, in percent, differs from another below the status bar
// (`differs <png> <png>`).
#if os(iOS)
import Contacts
import SwiftUI

@main
struct Asker: App {
    var body: some Scene {
        WindowGroup {
            Color.white.onAppear { CNContactStore().requestAccess(for: .contacts) { _, _ in } }
        }
    }
}
#else
import CoreGraphics
import Foundation
import ImageIO

/// The picture at `path` in grey, 100 by 200, its rows from the top.
func grey(_ path: String) -> [UInt8] {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fatalError("no picture at \(path)") }
    var pixels = [UInt8](repeating: 0, count: 100 * 200)
    let context = CGContext(
        data: &pixels, width: 100, height: 200, bitsPerComponent: 8, bytesPerRow: 100,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: 100, height: 200))
    return pixels
}

@main
struct Look {
    static func main() {
        let asked = CommandLine.arguments
        let one = grey(asked[2])
        if asked[1] == "dimmed" {
            print(one.filter { (190...225).contains($0) }.count * 2 > one.count ? "yes" : "no")
        } else {
            let pairs = Array(zip(one, grey(asked[3])).dropFirst(100 * 16))
            print(pairs.filter { abs(Int($0) - Int($1)) > 24 }.count * 100 / pairs.count)
        }
    }
}
#endif
