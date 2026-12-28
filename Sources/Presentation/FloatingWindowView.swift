import AppKit
import SwiftUI

private let floatingWindowCornerRadius: CGFloat = 10

struct FloatingWindowView: View {
    struct Content: Equatable {
        let selectedText: String
        let translatedText: String
        let isTranslating: Bool
        let status: String
    }

    let content: Content

    func fittingPanelSize() -> NSSize {
        let idealSize = NSHostingView(rootView: fixedSize()).fittingSize
        let width = FloatingPanelGeometry.clampedSize(idealSize).width
        // Reflow the same view at the chosen width before bounding its scroll viewport.
        let wrappedSize = NSHostingView(rootView: fixedSize(horizontal: false, vertical: true).frame(width: width)).fittingSize
        return FloatingPanelGeometry.clampedSize(wrappedSize)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if !content.selectedText.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Original")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(content.selectedText)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                    }

                    Divider()
                }

                if content.isTranslating {
                    HStack(spacing: 6) {
                        ProgressView()
                            .scaleEffect(0.65)
                        Text("Translating...")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                } else if !content.translatedText.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Translation")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(content.translatedText)
                            .font(.system(size: 13))
                            .textSelection(.enabled)
                    }
                } else {
                    Text(content.status)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            // Preserve the previous 420 pt text-width preference before horizontal padding.
            .frame(maxWidth: 420, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: floatingWindowCornerRadius, style: .continuous)
                .fill(Color(NSColor.windowBackgroundColor))
        )
        .clipShape(RoundedRectangle(cornerRadius: floatingWindowCornerRadius, style: .continuous))
    }
}
