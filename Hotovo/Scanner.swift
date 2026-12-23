import SwiftUI
import UIKit
import Vision
import ImageIO

struct CameraCapture: UIViewControllerRepresentable {
    var completed: (Data?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completed) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController(); picker.sourceType = .camera; picker.delegate = context.coordinator; return picker
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let completed: (Data?) -> Void
        private var processing = false
        init(_ completed: @escaping (Data?) -> Void) { self.completed = completed }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { guard !processing else { return }; completed(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard !processing else { return }; processing = true
            guard let image = info[.originalImage] as? UIImage else { completed(nil); return }
            DispatchQueue.global(qos: .userInitiated).async {
                let data = image.jpegData(compressionQuality: 0.9)
                DispatchQueue.main.async { self.completed(data) }
            }
        }
    }
}
private final class VisionCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var request: VNRecognizeTextRequest?
    private var cancelled = false
    func install(_ request: VNRecognizeTextRequest) throws {
        lock.lock(); defer { lock.unlock() }
        guard !cancelled else { throw CancellationError() }; self.request = request
    }
    func cancel() {
        lock.lock(); cancelled = true; let active = request; lock.unlock(); active?.cancel()
    }
    func check() throws {
        lock.lock(); let value = cancelled; lock.unlock(); if value { throw CancellationError() }
    }
}
enum ReceiptScanner {
    static func scan(_ data: Data) async throws -> ReceiptDraft {
        let cancellation = VisionCancellation()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try cancellation.check()
                        // Downsample before decoding a full camera image; respect EXIF orientation.
                        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                                kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceCreateThumbnailWithTransform: true,
                                kCGImageSourceThumbnailMaxPixelSize: 2600,
                                kCGImageSourceShouldCacheImmediately: true
                              ] as CFDictionary) else { throw HotovoError.unreadableImage }
                        let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate; request.usesLanguageCorrection = true
                        try cancellation.install(request)
                        let supported = try request.supportedRecognitionLanguages()
                        let languages = ["sk-SK", "cs-CZ", "en-US"].filter { supported.contains($0) }
                        if !languages.isEmpty { request.recognitionLanguages = languages }
                        try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
                        try cancellation.check()
                        let blocks: [OCRBlock] = (request.results ?? []).compactMap { observation in
                            guard let text = observation.topCandidates(1).first?.string else { return nil }
                            let b = observation.boundingBox
                            return OCRBlock(text: text, x: Double(b.minX), y: Double(b.minY), width: Double(b.width), height: Double(b.height))
                        }
                        let text = blocks.map(\.text).joined(separator: "\n")
                        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw HotovoError.noText }
                        continuation.resume(returning: ReceiptParser.parse(text: text, blocks: blocks))
                    } catch { continuation.resume(throwing: error) }
                }
            }
        }, onCancel: { cancellation.cancel() })
    }
}
