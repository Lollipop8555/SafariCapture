import AppKit
import ImageIO
import UniformTypeIdentifiers
import os.log

/// Handles native messages from the web extension:
///  - `tile`   stores each captured viewport slice as a PNG on disk
///  - `finish` composites all slices into one long image and writes it to the pasteboard
///  - `cancel` removes temporary slices
enum ScreenshotService {

    private static let log = Logger(subsystem: "SafariCapture.Extension", category: "ScreenshotService")

    /// Upper bound for the composed bitmap so extraordinarily long pages cannot
    /// exhaust the extension's memory. Pages above this limit are scaled down.
    private static let maxOutputPixels = 64_000_000
    private static let maxOutputDimension = 32_000

    static func handle(message: [String: Any]) -> [String: Any] {
        guard let type = message["type"] as? String else {
            return failure("无效的原生消息")
        }

        switch type {
        case "tile":
            return handleTile(message)
        case "finish":
            return handleFinish(message)
        case "cancel":
            return handleCancel(message)
        default:
            return failure("未知的消息类型：\(type)")
        }
    }

    // MARK: - Tile

    private static func handleTile(_ message: [String: Any]) -> [String: Any] {
        guard let directory = sessionDirectory(for: message, create: true) else {
            return failure("无效的截图会话")
        }
        guard let index = number(message["index"])?.intValue, index >= 0 else {
            return failure("无效的分块序号")
        }
        guard let y = number(message["y"])?.doubleValue else {
            return failure("无效的分块位置")
        }
        guard let dataURL = message["dataUrl"] as? String,
              let comma = dataURL.firstIndex(of: ",") else {
            return failure("无效的截图数据")
        }

        let base64 = String(dataURL[dataURL.index(after: comma)...])
        guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters), !data.isEmpty else {
            return failure("无法解码截图数据")
        }

        let yValue = max(0, Int(y.rounded()))
        let fileName = String(format: "tile-%04d-%010d.png", index, yValue)
        let fileURL = directory.appendingPathComponent(fileName, isDirectory: false)

        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            log.error("Failed to save tile: \(error.localizedDescription, privacy: .public)")
            return failure("无法保存截图分块：\(error.localizedDescription)")
        }

        return ["ok": true]
    }

    // MARK: - Finish

    private static func handleFinish(_ message: [String: Any]) -> [String: Any] {
        guard let directory = sessionDirectory(for: message, create: false) else {
            return failure("无效的截图会话")
        }
        guard let viewportHeight = number(message["viewportHeight"])?.doubleValue, viewportHeight > 0 else {
            return failure("无效的视口高度")
        }
        guard let totalHeight = number(message["totalHeight"])?.doubleValue, totalHeight > 0 else {
            return failure("无效的页面高度")
        }

        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let tileFiles: [(y: Double, url: URL)]
        do {
            let urls = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            tileFiles = urls.compactMap { url -> (y: Double, url: URL)? in
                guard url.pathExtension.lowercased() == "png" else { return nil }
                let name = url.deletingPathExtension().lastPathComponent
                let parts = name.split(separator: "-")
                guard parts.count == 3, parts[0] == "tile", let y = Double(parts[2]) else { return nil }
                return (y: y, url: url)
            }
            .sorted { $0.url.lastPathComponent < $1.url.lastPathComponent }
        } catch {
            log.error("Failed to list tiles: \(error.localizedDescription, privacy: .public)")
            return failure("无法读取截图分块：\(error.localizedDescription)")
        }

        guard !tileFiles.isEmpty else {
            return failure("没有可合成的截图分块")
        }

        if let expected = number(message["tileCount"])?.intValue, expected != tileFiles.count {
            log.error("Tile count mismatch: expected \(expected), got \(tileFiles.count)")
            return failure("截图分块不完整（\(tileFiles.count)/\(expected)）")
        }

        guard let firstImage = decodeImage(at: tileFiles[0].url) else {
            return failure("无法解析截图图像")
        }

        let tilePixelWidth = firstImage.width
        let tilePixelHeight = firstImage.height
        guard tilePixelWidth > 0, tilePixelHeight > 0 else {
            return failure("截图图像尺寸无效")
        }

        let scaleY = Double(tilePixelHeight) / viewportHeight
        let originalWidth = tilePixelWidth
        let originalHeight = max(tilePixelHeight, Int((totalHeight * scaleY).rounded()))

        // Scale down when the resulting bitmap would exceed safe bounds.
        var renderScale = 1.0
        let pixelCount = Double(originalWidth) * Double(originalHeight)
        if pixelCount > Double(maxOutputPixels) {
            renderScale = min(renderScale, (Double(maxOutputPixels) / pixelCount).squareRoot())
        }
        let longestSide = Double(max(originalWidth, originalHeight))
        if longestSide * renderScale > Double(maxOutputDimension) {
            renderScale = min(renderScale, Double(maxOutputDimension) / longestSide)
        }

        let renderWidth = max(1, Int((Double(originalWidth) * renderScale).rounded()))
        let renderHeight = max(1, Int((Double(originalHeight) * renderScale).rounded()))
        let didScale = renderScale < 0.9999

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: renderWidth,
                  height: renderHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              ) else {
            return failure("无法创建画布（内存不足？）")
        }

        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: renderWidth, height: renderHeight))

        for (index, tile) in tileFiles.enumerated() {
            autoreleasepool {
                let image: CGImage?
                if index == 0 {
                    image = firstImage
                } else {
                    image = decodeImage(at: tile.url)
                }
                guard let image else { return }

                let topOffset = CGFloat(tile.y * scaleY * renderScale)
                let drawHeight = CGFloat(image.height) * CGFloat(renderScale)
                let drawRect = CGRect(
                    x: 0,
                    y: CGFloat(renderHeight) - topOffset - drawHeight,
                    width: CGFloat(renderWidth),
                    height: drawHeight
                )
                context.draw(image, in: drawRect)
            }
        }

        guard let composed = context.makeImage() else {
            return failure("无法生成合成图像")
        }

        guard let pngData = encodePNG(composed) else {
            return failure("无法编码 PNG 图像")
        }

        // Write to the system pasteboard on the main thread.
        var pasteboardError: String?
        let writeToPasteboard = {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            let item = NSPasteboardItem()
            guard item.setData(pngData, forType: .png) else {
                pasteboardError = "无法创建剪贴板图像"
                return
            }
            if !pasteboard.writeObjects([item]) {
                pasteboardError = "写入剪贴板失败"
            }
        }
        if Thread.isMainThread {
            writeToPasteboard()
        } else {
            DispatchQueue.main.sync(execute: writeToPasteboard)
        }

        if let pasteboardError {
            log.error("Pasteboard error: \(pasteboardError, privacy: .public)")
            return failure(pasteboardError)
        }

        return [
            "ok": true,
            "width": renderWidth,
            "height": renderHeight,
            "scaled": didScale,
            "originalWidth": originalWidth,
            "originalHeight": originalHeight
        ]
    }

    // MARK: - Cancel

    private static func handleCancel(_ message: [String: Any]) -> [String: Any] {
        if let directory = sessionDirectory(for: message, create: false) {
            try? FileManager.default.removeItem(at: directory)
        }
        return ["ok": true]
    }

    // MARK: - Helpers

    private static func decodeImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private static func sessionDirectory(for message: [String: Any], create: Bool) -> URL? {
        guard let raw = message["sessionId"] as? String, !raw.isEmpty else { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        guard raw.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SafariCaptureTiles", isDirectory: true)
        let directory = root.appendingPathComponent(raw, isDirectory: true)

        if create {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                log.error("Failed to create session directory: \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }
        return directory
    }

    private static func number(_ value: Any?) -> NSNumber? {
        if let number = value as? NSNumber { return number }
        if let string = value as? String { return NSNumber(value: Double(string) ?? 0) }
        return nil
    }

    private static func failure(_ message: String) -> [String: Any] {
        ["ok": false, "error": message]
    }
}
