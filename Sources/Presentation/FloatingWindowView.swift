import AppKit
import SwiftUI

private let floatingWindowCornerRadius: CGFloat = 10

struct FloatingWindowView: View {
    @ObservedObject var monitor: SelectionMonitor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if !monitor.selectedText.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Original")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(monitor.selectedText)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                    }

                    Divider()
                }

                if monitor.isTranslating {
                    HStack(spacing: 6) {
                        ProgressView()
                            .scaleEffect(0.65)
                        Text("Translating...")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                } else if !monitor.translatedText.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Translation")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(monitor.translatedText)
                            .font(.system(size: 13))
                            .textSelection(.enabled)
                    }
                } else {
                    Text(monitor.status)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
