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

    static func thumbnail(_ data: Data, maxPixels: Int) -> Data? {
        cgImage(data, maxPixels: maxPixels).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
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
