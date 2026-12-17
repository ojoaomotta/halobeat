import SwiftUI
import AppKit

/// Reliable macOS SF Symbol renderer backed by AppKit's NSImage(systemSymbolName:)
/// so symbols always render razor-sharp in SwiftPM-built macOS apps.
struct SymbolIcon: View {
    let name: String
    var size: CGFloat = 13
    var weight: NSFont.Weight = .semibold
    var color: Color = .white

    private var symbolImage: NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    var body: some View {
        if let img = symbolImage {
            Image(nsImage: img)
                .renderingMode(.template)
                .foregroundColor(color)
        } else {
            Image(systemName: name)
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(color)
        }
    }
}
