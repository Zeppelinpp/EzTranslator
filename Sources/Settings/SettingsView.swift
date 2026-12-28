import AppKit
import Combine
import SwiftUI

final class PermissionStatus: ObservableObject {
    struct Snapshot: Equatable {
        var screenRecording = false
        var accessibility = false
    }

    @Published private(set) var current = Snapshot()

    func update(screenRecording: Bool, accessibility: Bool) {
        let snapshot = Snapshot(screenRecording: screenRecording, accessibility: accessibility)
        if current != snapshot {
            current = snapshot
        }
    }
}

struct SettingsView: View {
    private static let targetLanguages = [
        "Arabic", "Bengali", "Cantonese", "Chinese (Simplified)", "Chinese (Traditional)",
        "Czech", "Danish", "Dutch", "English", "Filipino", "Finnish", "French", "German", "Greek",
        "Hebrew", "Hindi", "Hungarian", "Indonesian", "Italian", "Japanese", "Korean", "Malay",
        "Norwegian", "Persian", "Polish", "Portuguese", "Romanian", "Russian", "Spanish", "Swahili",
        "Swedish", "Tamil", "Telugu", "Thai", "Turkish", "Ukrainian", "Urdu", "Vietnamese"
    ]

    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: PermissionStatus
    let onClearCache: () -> Void
    let onRequestScreenRecordingPermission: () -> Void
    let onOpenScreenRecordingSettings: () -> Void
    let onOpenAccessibilitySettings: () -> Void
    @StateObject private var ollamaDiscovery = OllamaModelDiscovery()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("FloatTranslator Settings")
                    .font(.title3.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            ScrollView {
                VStack(spacing: 12) {
                    SettingsCard(
                        title: "Translation",
                        subtitle: "Choose the service and model used for translations."
                    ) {
                        VStack(spacing: 10) {
                            settingsRow("Provider") {
                                Menu {
                                    ForEach(TranslationProvider.allCases) { provider in
                                        Button {
                                            settings.provider = provider
                                        } label: {
                                            Text(provider.displayName)
                                        }
                                    }
                                } label: {
                                    dropdownLabel(settings.provider.displayName)
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                            }

                            Divider()

                            if settings.provider == .ollama {
                                ollamaConfiguration
                                Divider()
                                ollamaThinkingToggle
                            } else {
                                openAIConfiguration
                            }

                            Divider()
                            targetLanguageConfiguration
                        }
                    }

                    SettingsCard(
                        title: "System Prompt",
                        subtitle: "Control the translation style and output behavior."
                    ) {
                        VStack(spacing: 10) {
                            TextEditor(text: $settings.systemPrompt)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(minHeight: 105)
                                .padding(6)
                                .background(Color(NSColor.textBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                                )

                            HStack {
                                Button("Reset to Default") {
                                    settings.resetSystemPrompt()
                                    onClearCache()
                                }

                                Spacer()

                                Button("Clear Translation Cache") {
                                    onClearCache()
                                }
                            }
                        }
                    }

                    SettingsCard(
                        title: "Permissions",
                        subtitle: "Required to read hovered and selected text."
                    ) {
                        VStack(spacing: 12) {
                            permissionRow(
                                title: "Screen Recording",
                                detail: "Reads the word beneath the pointer using OCR.",
                                isGranted: permissions.current.screenRecording
                            ) {
                                HStack(spacing: 12) {
                                    Button("Request Access", action: onRequestScreenRecordingPermission)
                                    Button("Open System Settings", action: onOpenScreenRecordingSettings)
                                        .buttonStyle(.link)
                                }
                                Text("If macOS asks, quit and reopen FloatTranslator to finish granting access.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Divider()

                            permissionRow(
                                title: "Accessibility",
                                detail: "Reads text selected in other applications.",
                                isGranted: permissions.current.accessibility
                            ) {
                                Button("Open System Settings", action: onOpenAccessibilitySettings)
                            }

                            if !permissions.current.screenRecording || !permissions.current.accessibility {
                                Divider()

                                DisclosureGroup("Already enabled in System Settings?") {
                                    Text("After an ad hoc rebuild, macOS may keep an entry for the old build. Remove FloatTranslator from the affected list, add it again from Applications, then reopen the app.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 4)
                                }
                                .font(.caption)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 620, height: 560)
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            if settings.provider == .ollama {
                refreshOllamaModels()
            }
        }
        .onReceive(settings.$provider.dropFirst()) { provider in
            if provider == .ollama {
                refreshOllamaModels()
            }
        }
    }

    @ViewBuilder
    private var ollamaConfiguration: some View {
        switch ollamaDiscovery.state {
        case .idle, .loading:
            settingsRow("Model") {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading local models…")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

        case .available:
            settingsRow("Model") {
                HStack(spacing: 8) {
                    Button {
                        refreshOllamaModels()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh local models")

                    Menu {
                        ForEach(ollamaDiscovery.models, id: \.self) { model in
                            Button(model) {
                                settings.ollamaModel = model
                            }
                        }
                    } label: {
                        dropdownLabel(settings.ollamaModel)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                }
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                Text("Ollama is running · Models loaded from the local service")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }

        case .empty:
            ollamaNotice(
                title: "Ollama is running, but no local models were found.",
                detail: "Install one with ollama pull, then refresh the list.",
                color: .orange
            )

        case .unavailable(let detail):
            ollamaNotice(
                title: "Ollama is not available.",
                detail: "Start the Ollama service and try again. \(detail)",
                color: .red
            )
        }
    }

    private var ollamaThinkingToggle: some View {
        Toggle(isOn: $settings.ollamaThinkingEnabled) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Thinking")
                    .font(.system(size: 13, weight: .medium))
                Text("Lets supported models reason before translating. This can slow translations.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private var openAIConfiguration: some View {
        VStack(spacing: 10) {
            settingsRow("Model") {
                TextField("gpt-4.1-mini", text: $settings.openAIModel)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 360)
            }

            settingsRow("Base URL") {
                TextField("https://api.openai.com/v1", text: $settings.openAIBaseURL)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 360)
            }

            settingsRow("API Key") {
                SecureField("Optional", text: $settings.openAIAPIKey)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 360)
            }
        }
    }

    private var targetLanguageConfiguration: some View {
        let selection = settings.targetLanguage
        let label = selection.isEmpty ? "Automatic" : selection

        return VStack(alignment: .leading, spacing: 6) {
            settingsRow("Target language") {
                Menu {
                    Picker("Target language", selection: $settings.targetLanguage) {
                        Text("Automatic").tag("")
                        if !selection.isEmpty && !Self.targetLanguages.contains(selection) {
                            Text(selection).tag(selection)
                        }
                        ForEach(Self.targetLanguages, id: \.self) { language in
                            Text(language).tag(language)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    dropdownLabel(label)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .accessibilityLabel("Target language")
                .accessibilityValue(label)
            }

            Text("The model detects the source language automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func settingsRow<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 110, alignment: .leading)
            Spacer(minLength: 12)
            content()
        }
        .frame(maxWidth: .infinity)
    }

    private func dropdownLabel(_ title: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(width: 240, height: 26)
        .background(Color(NSColor.controlColor))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color(NSColor.separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    private func ollamaNotice(title: String, detail: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                refreshOllamaModels()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh local models")
        }
        .padding(10)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func permissionRow<Actions: View>(
        title: String,
        detail: String,
        isGranted: Bool,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isGranted {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                        .accessibilityLabel("Access allowed")
                } else {
                    Label {
                        Text("Access needed")
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(.orange)
                    }
                    .font(.caption.weight(.medium))
                }
            }
            .accessibilityElement(children: .combine)

            if !isGranted {
                actions()
            }
        }
    }

    private func refreshOllamaModels() {
        ollamaDiscovery.refresh { models in
            guard !models.isEmpty else { return }
            if !models.contains(settings.ollamaModel) {
                settings.ollamaModel = models[0]
            }
        }
    }
}

struct SettingsCard<Content: View>: View {
    let title: String
    let subtitle: String
    let content: Content

    init(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(NSColor.controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(NSColor.separatorColor).opacity(0.65), lineWidth: 1)
        )
    }
}
