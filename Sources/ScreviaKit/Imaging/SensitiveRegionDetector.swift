import CoreGraphics
import Foundation
import Vision

/// Finds sensitive text substrings and faces in an image with Vision, on this
/// Mac. Detection runs off the main actor and nothing leaves the device.
nonisolated enum SensitiveRegionDetector {
    @concurrent
    static func detect(
        in image: CGImage,
        language: TextLanguage = .automatic
    ) async throws -> [SensitiveRegion] {
        let textRequest = TextRecognizer.makeRequest(language: language)
        let faceRequest = VNDetectFaceRectanglesRequest()

        try VNImageRequestHandler(cgImage: image).perform([textRequest, faceRequest])

        let imageWidth = max(CGFloat(image.width), 1)
        let imageHeight = max(CGFloat(image.height), 1)
        var regions: [SensitiveRegion] = []

        for observation in textRequest.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else {
                continue
            }
            for match in SensitiveTextMatcher.matches(in: candidate.string) {
                let visionRect = (try? candidate.boundingBox(for: match.range))?.boundingBox
                    ?? observation.boundingBox
                let padding = textPadding(
                    for: visionRect,
                    imageWidth: imageWidth,
                    imageHeight: imageHeight
                )
                let rect = AnnotationSpace.fromVision(visionRect, padding: padding)
                guard !rect.isNull, !rect.isEmpty else {
                    continue
                }
                regions.append(SensitiveRegion(rect: rect, kind: match.kind))
            }
        }

        for face in faceRequest.results ?? [] {
            let visionRect = face.boundingBox
            let padding = CGSize(
                width: visionRect.width * 0.1,
                height: visionRect.height * 0.1
            )
            let rect = AnnotationSpace.fromVision(visionRect, padding: padding)
            guard !rect.isNull, !rect.isEmpty else {
                continue
            }
            regions.append(SensitiveRegion(rect: rect, kind: .face))
        }

        regions.sort { lhs, rhs in
            if abs(lhs.rect.minY - rhs.rect.minY) > 0.005 {
                return lhs.rect.minY < rhs.rect.minY
            }
            return lhs.rect.minX < rhs.rect.minX
        }

        Log.ui.info("Auto blur detected \(regions.count, privacy: .public) region(s)")
        return regions
    }

    /// Slight pixel-proportional margin around a tight glyph box so Gaussian
    /// blur hides character edges cleanly at any aspect ratio.
    static func textPadding(
        for visionRect: CGRect,
        imageWidth: CGFloat,
        imageHeight: CGFloat
    ) -> CGSize {
        let lineHeightPixels = visionRect.height * imageHeight
        let padPixels = max(4, lineHeightPixels * 0.2)
        return CGSize(
            width: padPixels / imageWidth,
            height: padPixels / imageHeight
        )
    }
}
