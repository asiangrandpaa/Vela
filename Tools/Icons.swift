import AppKit
import SwiftUI

@main @MainActor struct Icons {
  static func main() throws {
    let files = FileManager.default
    let path = "Mac/Assets.xcassets"
    let folder = path + "/AppIcon.appiconset"
    try files.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let info: [String: Any] = ["version": 1, "author": "xcode"]
    try JSONSerialization.data(withJSONObject: ["info": info]).write(
      to: URL(fileURLWithPath: path + "/Contents.json"))
    var images = [[String: String]]()
    for s in [16, 32, 128, 256, 512] {
      for f in [1, 2] {
        let filename = "Vela-\(s)-\(f).png"
        let side: CGFloat = 837
        let view = ZStack {
          RoundedRectangle(cornerRadius: 192, style: .continuous)
            .fill(
              LinearGradient(
                colors: [.white, .rgb(0xfff3e8)], startPoint: .top, endPoint: .bottom)
            )
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.2), radius: 14, y: 9)
          VelaMark(size: side * 0.94)
        }.frame(width: 1024, height: 1024)
        let render = ImageRenderer(content: view)
        render.scale = CGFloat(s * f) / 1024
        render.isOpaque = false
        let cg = render.cgImage!
        let bitmap = NSBitmapImageRep(cgImage: cg)
        try bitmap.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: folder + "/" + filename))
        let row = ["filename": filename, "idiom": "mac", "size": "\(s)x\(s)", "scale": "\(f)x"]
        images.append(row)
      }
    }
    try JSONSerialization.data(
      withJSONObject: ["info": info, "images": images], options: [.prettyPrinted, .sortedKeys]
    ).write(to: URL(fileURLWithPath: folder + "/Contents.json"))
  }
}
