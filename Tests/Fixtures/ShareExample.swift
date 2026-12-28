import AppKit
import CoreImage
import HideFromShareCore
import SwiftUI

/// Synthetic windows for the README. No display, running app or message is read.
/// The capture policy decides which layers are present before the compositor runs.
@main @MainActor
struct ShareExample {
    static let display = CGRect(x: 0, y: 0, width: 680, height: 400)
    static let chat = CGRect(x: 343, y: 127, width: 301, height: 224)
    static let scale: CGFloat = 2

    static func main() throws {
        let context = CIContext()
        let compositor = Compositor()
        let canvas = display.size.applying(.init(scaleX: scale, y: scale))
        let root = URL(fileURLWithPath: ".build/shots")
        for language in ["en", "ko"] {
            let folder = root.appendingPathComponent(language)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for hide in [false, true] {
                let policy = CapturePolicy(processes: [AppIdentity(1, "demo.slides"), AppIdentity(2, "demo.chat")],
                                           protected: hide ? ["demo.chat"] : [], ownPID: 3, ownBundle: AppBrand.bundleID)
                let view = sample(korean: language == "ko", includeChat: policy.admits(2, bundle: "demo.chat"))
                let renderer = ImageRenderer(content: view)
                renderer.scale = scale
                let image = CIImage(cgImage: renderer.cgImage!)
                var buffer: CVPixelBuffer?
                let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary
                guard CVPixelBufferCreate(nil, Int(canvas.width), Int(canvas.height), kCVPixelFormatType_32BGRA,
                                          attributes, &buffer) == kCVReturnSuccess, let buffer else {
                    fatalError("Could not allocate a sample frame")
                }
                context.render(image, to: buffer)
                let masks = Geometry.regions(frontToBack: [WindowRegion(2, chat), WindowRegion(1, display)],
                                             policy: policy, display: display, pixels: canvas)
                precondition(masks.isEmpty == !hide)
                let frame = compositor.render(filtered: buffer, regions: masks, style: .black)!
                let name = hide ? "shared.png" : "local.png"
                try context.writePNGRepresentation(of: CIImage(cvPixelBuffer: frame), to: folder.appendingPathComponent(name),
                                                   format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            }
        }
    }

    static func sample(korean: Bool, includeChat: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.13, green: 0.24, blue: 0.62), Color.blue, Color.indigo],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 22) {
                Text(korean ? "출시 일정" : "Launch plan")
                    .font(.system(size: 41, weight: .bold, design: .rounded))
                    .padding(.bottom, 9)
                let steps = korean ? ["제품 디자인", "사용성 테스트", "공개 출시"] : ["Design", "User testing", "Release"]
                ForEach(steps.indices, id: \.self) { index in
                    HStack(spacing: 14) {
                        Image(systemName: index < 2 ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(index < 2 ? .blue : .gray)
                        Text(steps[index]).fontWeight(.medium)
                    }.font(.system(size: 25))
                }
            }
            .foregroundStyle(Color(red: 0.08, green: 0.14, blue: 0.24))
            .padding(.leading, 42).frame(width: 512, height: 308, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.15), radius: 14, y: 8)
            .offset(x: 36, y: 36)
            if includeChat {
                VStack(spacing: 0) {
                    HStack {
                        Image(systemName: "message.fill").foregroundStyle(.green)
                        Text(korean ? "메시지" : "Messages").fontWeight(.semibold)
                        Spacer()
                    }.font(.system(size: 21)).padding(19)
                    Divider().overlay(.gray.opacity(0.3))
                    VStack(spacing: 12) {
                        Text(korean ? "저녁 예약" : "Dinner reservation")
                            .padding(.horizontal, 15).padding(.vertical, 10)
                            .background(.white.opacity(0.14), in: Capsule())
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(korean ? "오후 7시 30분 · 2인" : "7:30 pm · Table for two")
                            .padding(.horizontal, 15).padding(.vertical, 10)
                            .background(.blue, in: Capsule())
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }.font(.system(size: 19, weight: .medium)).padding(18)
                    Spacer(minLength: 0)
                }
                .frame(width: chat.width, height: chat.height)
                .foregroundStyle(.white)
                .background(Color(red: 0.11, green: 0.12, blue: 0.16), in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.3), radius: 15, y: 9)
                .offset(x: chat.minX, y: chat.minY)
            }
        }
        .frame(width: display.width, height: display.height)
        .environment(\.colorScheme, .light)
    }
}
