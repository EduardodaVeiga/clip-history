import AppKit
import ImageIO
import UniformTypeIdentifiers
import Vision

public enum Imaging {
    static let png = "public.png"
    static let tiff = "public.tiff"

    /// macOS image copies carry an uncompressed TIFF (tens of MB for a screenshot). Keep a lossless PNG instead;
    /// `PasteboardIO.write` puts the TIFF back.
    static func compactImages(_ reps: [Rep]) -> [Rep] {
        guard let i = reps.firstIndex(where: { $0.type == tiff }) else { return reps }
        var out = reps
        if reps.contains(where: { $0.type == png }) {
            out.remove(at: i)
        } else if let data = NSBitmapImageRep(data: reps[i].data)?.representation(using: .png, properties: [:]) {
            out[i] = Rep(type: png, data: data)
        }
        return out
    }

    public static func imageData(_ reps: [Rep]) -> Data? {
        if let rep = reps.first(where: { $0.type == png }) { return rep.data }
        if let rep = reps.first(where: { UTType($0.type)?.conforms(to: .image) == true && !$0.data.isEmpty }) { return rep.data }
        return reps.first { $0.type == "com.adobe.pdf" }?.data
    }

    static func pixelSize(_ data: Data) -> (width: Int, height: Int) {
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
            let rotated = (props[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            return rotated ? (h, w) : (w, h)
        }
        let size = NSImage(data: data)?.size ?? .zero
        return (Int(size.width), Int(size.height))
    }

    public static func cgImage(_ data: Data, maxPixels: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) { return image }
        return NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// A wide slice from the middle of the image, for its line in the picker.
    public static func strip(_ data: Data) -> Data? {
        let width = 680, height = 52
        let size = pixelSize(data)
        guard size.width > 0, size.height > 0 else { return nil }
        // Big enough that the image covers the strip in both directions.
        let scale = max(Double(width) / Double(size.width), Double(height) / Double(size.height))
        let longest = Int((Double(max(size.width, size.height)) * scale).rounded(.up))
        guard let image = cgImage(data, maxPixels: min(max(longest, 1), 6000)),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let fill = max(Double(width) / Double(image.width), Double(height) / Double(image.height))
        let w = Double(image.width) * fill, h = Double(image.height) * fill
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: (Double(width) - w) / 2, y: (Double(height) - h) / 2, width: w, height: h))
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    /// On-device text recognition. Returns "" when the image has no text.
    public static func recognizeText(_ data: Data) -> String {
        guard let image = cgImage(data, maxPixels: 4096) else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
