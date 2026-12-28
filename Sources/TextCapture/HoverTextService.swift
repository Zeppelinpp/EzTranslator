import AppKit
import ScreenCaptureKit
import Vision

class HoverTextService {
    private let ocrCaptureSize = CGSize(width: 320, height: 120)

    func requestScreenCaptureAccessIfNeeded() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }

        return CGRequestScreenCaptureAccess()
    }

    func hasScreenCaptureAccess() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    func hoveredWordUsingOCR(at point: CGPoint) -> String? {
        guard let image = captureImage(around: point) else { return nil }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "zh-Hans", "zh-Hant"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])

        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        guard let observations = request.results, !observations.isEmpty else {
            return nil
        }

        let captureRect = captureRect(around: point)
        let localPoint = CGPoint(x: point.x - captureRect.minX, y: point.y - captureRect.minY)

        let matches: [(text: String, distance: CGFloat)] = ocrTokenMatches(from: observations, imageSize: captureRect.size).map { match in
            (match.text, distanceFrom(point: localPoint, to: match.rect))
        }

        guard !matches.isEmpty else { return nil }

        let bestMatch = matches.min { lhs, rhs in
            if abs(lhs.distance - rhs.distance) < 1 {
                return lhs.text.count < rhs.text.count
            }
            return lhs.distance < rhs.distance
        }

        return bestMatch?.text
    }

    private func captureImage(around point: CGPoint) -> CGImage? {
        guard #available(macOS 15.2, *) else { return nil }

        let rect = captureRect(around: point)
        let semaphore = DispatchSemaphore(value: 0)
        var image: CGImage?

        SCScreenshotManager.captureImage(in: rect) { capturedImage, _ in
            image = capturedImage
            semaphore.signal()
        }

        _ = semaphore.wait(timeout: .now() + 1)
        return image
    }

    private func captureRect(around point: CGPoint) -> CGRect {
        CGRect(
            x: point.x - (ocrCaptureSize.width / 2),
            y: point.y - (ocrCaptureSize.height / 2),
            width: ocrCaptureSize.width,
            height: ocrCaptureSize.height
        )
    }

    private func convertObservationRect(_ normalizedRect: CGRect, imageSize: CGSize) -> CGRect {
        CGRect(
            x: normalizedRect.minX * imageSize.width,
            y: (1 - normalizedRect.maxY) * imageSize.height,
            width: normalizedRect.width * imageSize.width,
            height: normalizedRect.height * imageSize.height
        )
    }

    private func ocrTokenMatches(from observations: [VNRecognizedTextObservation], imageSize: CGSize) -> [(text: String, rect: CGRect)] {
        var matches: [(text: String, rect: CGRect)] = []

        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }

            let tokenMatches = tokenRanges(in: candidate.string).compactMap { range -> (text: String, rect: CGRect)? in
                guard let box = try? candidate.boundingBox(for: range),
                      let normalized = normalizeCandidate(String(candidate.string[range])) else {
                    return nil
                }

                return (normalized, convertObservationRect(box.boundingBox, imageSize: imageSize))
            }

            if !tokenMatches.isEmpty {
                matches.append(contentsOf: tokenMatches)
                continue
            }

            if let normalized = normalizeCandidate(candidate.string) {
                matches.append((normalized, convertObservationRect(observation.boundingBox, imageSize: imageSize)))
            }
        }

        return matches
    }

    private func tokenRanges(in text: String) -> [Range<String.Index>] {
        let pattern = #"[[:script=Han:]]+|[\p{L}\p{N}][\p{L}\p{N}'._-]*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        let nsRange = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: nsRange).compactMap { match in
            Range(match.range, in: text)
        }
    }

    private func distanceFrom(point: CGPoint, to rect: CGRect) -> CGFloat {
        let clampedX = min(max(point.x, rect.minX), rect.maxX)
        let clampedY = min(max(point.y, rect.minY), rect.maxY)
        let dx = point.x - clampedX
        let dy = point.y - clampedY
        return sqrt((dx * dx) + (dy * dy))
    }

    private func normalizeCandidate(_ text: String) -> String? {
        let cleaned = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty,
              cleaned.count <= 80,
              cleaned.lowercased() != "terminal pane" else {
            return nil
        }
        return cleaned
    }
}
