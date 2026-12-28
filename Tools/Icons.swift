import AppKit
import SwiftUI

@main @MainActor struct Icons {
  static func main() throws {
    let files = FileManager.default
    for mac in [true, false] {
      let path = (mac ? "Mac" : "iPhone") + "/Assets.xcassets"
      let folder = path + "/AppIcon.appiconset"
      try files.createDirectory(atPath: folder, withIntermediateDirectories: true)
      let info: [String: Any] = ["version": 1, "author": "xcode"]
      try JSONSerialization.data(withJSONObject: ["info": info]).write(
        to: URL(fileURLWithPath: path + "/Contents.json"))
      var images = [[String: String]]()
      for s in (mac ? [16, 32, 128, 256, 512] : [1024]) {
        for f in (mac ? [1, 2] : [1]) {
          let filename = "Vela-\(s)-\(f).png"
          let side: CGFloat = mac ? 837 : 1024
          let view = ZStack {
            RoundedRectangle(cornerRadius: mac ? 192 : 0, style: .continuous)
              .fill(
                LinearGradient(
                  colors: [.white, .rgb(0xfff3e8)], startPoint: .top, endPoint: .bottom)
              )
              .frame(width: side, height: side)
              .shadow(color: .black.opacity(0.2), radius: mac ? 14 : 0, y: mac ? 9 : 0)
            VelaMark(size: side * 0.94)
          }.frame(width: 1024, height: 1024)
          let render = ImageRenderer(content: view)
          render.scale = CGFloat(s * f) / 1024
          render.isOpaque = !mac
          let cg = render.cgImage!
          let bitmap = NSBitmapImageRep(cgImage: cg)
          try bitmap.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: folder + "/" + filename))
          var row = ["filename": filename, "idiom": mac ? "mac" : "universal", "size": "\(s)x\(s)"]
          if mac { row["scale"] = "\(f)x" } else { row["platform"] = "ios" }
          images.append(row)
        }
      }
      try JSONSerialization.data(
        withJSONObject: ["info": info, "images": images], options: [.prettyPrinted, .sortedKeys]
      ).write(to: URL(fileURLWithPath: folder + "/Contents.json"))
    }
  }
}
