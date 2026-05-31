import Foundation
import Vision
import UIKit
import PDFKit

// MARK: - OCR 服务

@MainActor
class OCRService: ObservableObject {
    @Published var isProcessing = false
    @Published var lastError: Error?

    // MARK: - 文字识别

    /// 从图片数据中识别文字
    /// - Parameter imageData: 图片数据
    /// - Returns: 识别的文字
    func recognizeText(from imageData: Data) async throws -> String {
        isProcessing = true
        lastError = nil
        defer { isProcessing = false }

        guard let image = UIImage(data: imageData),
              let cgImage = image.cgImage else {
            throw OCRError.invalidImageData
        }

        return try await performOCR(on: cgImage)
    }

    /// 从 PDF 数据中识别文字
    /// - Parameter pdfData: PDF 数据
    /// - Returns: 识别的文字（按页分组）
    func recognizeText(from pdfData: Data) async throws -> [Int: String] {
        isProcessing = true
        lastError = nil
        defer { isProcessing = false }

        guard let document = PDFDocument(data: pdfData) else {
            throw OCRError.invalidPDFData
        }

        var results: [Int: String] = [:]

        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }

            let pageRect = page.bounds(for: .mediaBox)
            let renderer = UIGraphicsImageRenderer(size: pageRect.size)

            let image = renderer.image { context in
                UIColor.white.setFill()
                context.fill(pageRect)

                context.cgContext.translateBy(x: 0, y: pageRect.size.height)
                context.cgContext.scaleBy(x: 1, y: -1)

                page.draw(with: .mediaBox, to: context.cgContext)
            }

            if let cgImage = image.cgImage {
                let text = try await performOCR(on: cgImage)
                results[pageIndex] = text
            }
        }

        return results
    }

    /// 从 UIImage 中识别文字
    /// - Parameter image: UIImage
    /// - Returns: 识别的文字
    func recognizeText(from image: UIImage) async throws -> String {
        guard let cgImage = image.cgImage else {
            throw OCRError.invalidImageData
        }

        return try await performOCR(on: cgImage)
    }

    // MARK: - OCR 实现

    private func performOCR(on cgImage: CGImage) async throws -> String {
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: "")
                    return
                }

                let recognizedText = observations.compactMap { observation in
                    observation.topCandidates(1).first?.string
                }.joined(separator: "\n")

                continuation.resume(returning: recognizedText)
            }

            // 配置识别请求
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            // 支持的语言
            request.recognitionLanguages = [
                "zh-Hans",
                "zh-Hant",
                "en-US",
                "ja-JP",
                "ko-KR",
                "fr-FR",
                "de-DE"
            ]

            // 执行请求
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // MARK: - 条形码/二维码识别

    /// 识别图片中的二维码
    /// - Parameter imageData: 图片数据
    /// - Returns: 识别到的二维码内容
    func recognizeBarcode(from imageData: Data) async throws -> [String] {
        isProcessing = true
        lastError = nil
        defer { isProcessing = false }

        guard let image = UIImage(data: imageData),
              let cgImage = image.cgImage else {
            throw OCRError.invalidImageData
        }

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNDetectBarcodesRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let observations = request.results as? [VNBarcodeObservation] else {
                    continuation.resume(returning: [])
                    return
                }

                let codes = observations.compactMap { $0.payloadStringValue }
                continuation.resume(returning: codes)
            }

            // 设置支持的条码格式
            request.symbologies = [
                .qr,
                .ean13,
                .ean8,
                .upce,
                .code39,
                .code128,
                .pdf417,
                .aztec,
                .dataMatrix
            ]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // MARK: - 文字检测

    /// 检测图片中的文字区域
    /// - Parameter imageData: 图片数据
    /// - Returns: 文字区域数组
    func detectTextRegions(in imageData: Data) async throws -> [TextRegion] {
        isProcessing = true
        lastError = nil
        defer { isProcessing = false }

        guard let image = UIImage(data: imageData),
              let cgImage = image.cgImage else {
            throw OCRError.invalidImageData
        }

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: [])
                    return
                }

                let regions = observations.map { observation in
                    let boundingBox = observation.boundingBox
                    let text = observation.topCandidates(1).first?.string ?? ""
                    let confidence = observation.confidence

                    return TextRegion(
                        text: text,
                        boundingBox: boundingBox,
                        confidence: confidence
                    )
                }

                continuation.resume(returning: regions)
            }

            request.recognitionLevel = .accurate

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

// MARK: - 文字区域

struct TextRegion: Identifiable {
    let id = UUID()
    let text: String
    let boundingBox: CGRect
    let confidence: Float
}

// MARK: - OCR 错误

enum OCRError: LocalizedError {
    case invalidImageData
    case invalidPDFData
    case noTextFound
    case processingFailed

    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "无效的图片数据"
        case .invalidPDFData:
            return "无效的 PDF 数据"
        case .noTextFound:
            return "未识别到文字"
        case .processingFailed:
            return "文字识别失败"
        }
    }
}

// MARK: - OCR 结果

struct OCRResult: Identifiable {
    let id = UUID()
    let originalText: String
    let language: String?
    let confidence: Float
    let processedAt: Date

    init(originalText: String, language: String? = nil, confidence: Float = 1.0) {
        self.originalText = originalText
        self.language = language
        self.confidence = confidence
        self.processedAt = Date()
    }
}

// MARK: - 附件处理结果

struct AttachmentOCRResult {
    let attachmentId: String
    let recognizedText: String
    let pageCount: Int
    let languages: [String]
    let timestamp: Date

    init(attachmentId: String, recognizedText: String, pageCount: Int = 1, languages: [String] = []) {
        self.attachmentId = attachmentId
        self.recognizedText = recognizedText
        self.pageCount = pageCount
        self.languages = languages
        self.timestamp = Date()
    }
}
