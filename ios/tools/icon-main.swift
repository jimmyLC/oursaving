// 產生 App 圖示：tools/make-icon.sh 會把 Palette.swift + BrandMark.swift 和這個檔案接在一起跑
import AppKit

@MainActor func render() {
    let size: CGFloat = 1024
    let view = ZStack {
        LinearGradient(colors: [Color(hex: 0xFBF7F0), Color(hex: 0xF4E9DA)], startPoint: .top, endPoint: .bottom)
        BrandMark()
            .frame(width: size * 0.78, height: size * 0.78)
            .offset(y: size * 0.01)
    }
    .frame(width: size, height: size)

    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    guard let cg = renderer.cgImage else { fatalError("render failed") }
    let rep = NSBitmapImageRep(cgImage: cg)
    let out = CommandLine.arguments[1]
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print("wrote", out)
}
MainActor.assumeIsolated { render() }
