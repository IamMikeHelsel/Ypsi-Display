// Render the link preview from Ypsi's own artwork. Run from the repository root.
import AppKit
import SwiftUI

struct ShareCard: View {
    let landscape: NSImage
    let icon: NSImage

    var body: some View {
        ZStack(alignment: .leading) {
            Image(nsImage: landscape)
                .resizable()
                .scaledToFill()
                .scaleEffect(1.16, anchor: .leading)
                .frame(width: 1200, height: 630)
                .clipped()
            LinearGradient(
                stops: [
                    .init(
                        color: Color(red: 0.03, green: 0.04, blue: 0.14).opacity(0.83), location: 0),
                    .init(
                        color: Color(red: 0.04, green: 0.04, blue: 0.14).opacity(0.58),
                        location: 0.4),
                    .init(color: .clear, location: 0.73),
                ],
                startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 94, height: 94)
                    Text("Ypsi")
                        .font(.system(size: 60, weight: .semibold))
                        .tracking(-2)
                }
                .padding(.leading, -10)
                .padding(.bottom, 44)
                Text("One menu.")
                    .font(.system(size: 100, weight: .semibold))
                    .tracking(-4)
                Text("Every display.")
                    .font(.custom("Georgia-Italic", size: 103))
                    .tracking(-4)
                    .foregroundStyle(Color(red: 1, green: 0.87, blue: 0.75))
                Text("Free display controls for Mac")
                    .font(.system(size: 35, weight: .medium))
                    .tracking(-0.5)
                    .padding(.top, 35)
            }
            .foregroundStyle(.white)
            .padding(.leading, 80)
        }
        .frame(width: 1200, height: 630)
        .clipped()
    }
}

@MainActor
func render() throws {
    guard let landscape = NSImage(contentsOfFile: "Ypsi/Ypsi/Twilight.jpg"),
        let icon = NSImage(contentsOfFile: "site/ypsi.png")
    else { throw CocoaError(.fileReadNoSuchFile) }
    let renderer = ImageRenderer(content: ShareCard(landscape: landscape, icon: icon))
    guard let image = renderer.cgImage,
        let data = NSBitmapImageRep(cgImage: image).representation(
            using: .jpeg, properties: [.compressionFactor: 0.92])
    else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: URL(fileURLWithPath: "site/share.jpg"), options: .atomic)
}
try await render()
