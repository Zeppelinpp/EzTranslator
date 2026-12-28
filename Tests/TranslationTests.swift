import Foundation

func runTranslationTests() throws {
    try testCacheHitRetiresPendingTranslation()
    try testCacheSeparatesEffectiveSettings()
    try testEchoRetryUsesOriginalSettings()
    try testRepeatedEchoIsNotCached()
    try testTypedFailuresAreNotCached()
    try testClearCacheKeepingCurrentContent()
    try testPermissionAndDismissalRetirePendingTranslation()
    try testOllamaThinkingFallback()
    try testOpenAICompatibleRequest()
}

private func testCacheHitRetiresPendingTranslation() throws {
    let fixture = TranslationFixture()
    let monitor = fixture.monitor
    monitor.translateText("  first\n")
    try fixture.complete(0, with: .success("  primera\n"))
    try expect(monitor.selectedText == "first" && monitor.translatedText == "primera", "Translation trims source and response")

    monitor.translateText("second")
    try expect(monitor.isTranslating && monitor.translatedText.isEmpty, "A cache miss should show progress")
    // Queue the callback before the hit, so arbitration must happen at publication time.
    try fixture.reply(1, with: .success("segunda"))
    monitor.translateText("first")
    try expect(fixture.calls.count == 2, "The cache hit should not call a provider")
    try expect(monitor.selectedText == "first" && monitor.translatedText == "primera" && !monitor.isTranslating, "The hit should publish immediately")
    try drainTranslationUpdates()
    try expect(monitor.selectedText == "first" && monitor.translatedText == "primera" && !monitor.isTranslating, "An older completion must not replace the hit")

    monitor.translateText("second")
    try expect(fixture.calls.count == 3 && monitor.isTranslating, "A retired result should not enter the cache")
}

private func testCacheSeparatesEffectiveSettings() throws {
    let fixture = TranslationFixture()
    let source = "translate me"
    let revisions = (UUID(), UUID())
    let snapshots: [TranslationSettings] = [
        .init(instructions: "French|part", provider: .ollama(model: "model", think: false)),
        .init(instructions: "French", provider: .ollama(model: "part|model", think: false)),
        .init(instructions: "German", provider: .ollama(model: "part|model", think: false)),
        .init(instructions: "German", provider: .ollama(model: "other-model", think: false)),
        .init(instructions: "German", provider: .ollama(model: "other-model", think: true)),
        openAISettings(instructions: "German", model: "other-model", revision: revisions.0),
        openAISettings(instructions: "German", model: "different", revision: revisions.0),
        openAISettings(instructions: "German", model: "different", baseURL: "https://other.invalid/v1", revision: revisions.0),
        openAISettings(instructions: "German", model: "different", baseURL: "https://other.invalid/v1", apiKey: "changed-token", revision: revisions.1)
    ]

    for (index, settings) in snapshots.enumerated() {
        fixture.settings = settings
        fixture.monitor.translateText(source)
        try expect(fixture.calls.count == index + 1, "Effective settings at index \(index) should miss the earlier contexts")
        try fixture.complete(index, with: .success("translation \(index)"))
    }
    for (index, settings) in snapshots.enumerated() {
        fixture.settings = settings
        fixture.monitor.translateText(source)
        try expect(fixture.calls.count == snapshots.count, "The original context should still be cached")
        try expect(fixture.monitor.translatedText == "translation \(index)", "Each effective-settings context has its own result")
    }
}

private func testEchoRetryUsesOriginalSettings() throws {
    let revision = UUID()
    let original = openAISettings(instructions: "Translate to French", revision: revision)
    let fixture = TranslationFixture(settings: original)
    fixture.monitor.translateText("Hello")
    try expect(fixture.calls.first?.prompt == "Translate to French\n\nText:\nHello", "The initial prompt should use the original instructions")

    fixture.settings = .init(instructions: "Translate to German", provider: .ollama(model: "different", think: true))
    try fixture.complete(0, with: .success(" “HELLO” "))
    try expect(fixture.calls.count == 2 && fixture.monitor.isTranslating, "An echo should trigger one retry without publishing the echo")
    let retry = fixture.calls[1]
    guard case .openAICompatible(let model, let baseURL, let apiKey, let retriedRevision) = retry.provider else {
        throw TestFailure(description: "The echo retry used the new provider")
    }
    try expect(model == "test-model" && baseURL == "https://provider.invalid/v1" && apiKey == "test-token" && retriedRevision == revision, "The retry must preserve all original provider settings")
    try expect(retry.prompt == "Translate to French\n\nTranslate any source text that has an equivalent in the requested language. Leave names or identifiers unchanged when appropriate.\n\nText:\nHello", "The retry must preserve original instructions and add the same echo guidance")
    try fixture.complete(1, with: .success("Bonjour"))
    try expect(fixture.monitor.translatedText == "Bonjour" && !fixture.monitor.isTranslating, "The retry result should finish the translation")

    fixture.monitor.translateText("Hello")
    try expect(fixture.calls.count == 3 && fixture.monitor.isTranslating, "The retry result must not be cached against new settings")
    fixture.settings = original
    fixture.monitor.translateText("Hello")
    try expect(fixture.calls.count == 3 && fixture.monitor.translatedText == "Bonjour", "The retry result should be cached under the original settings")
}

private func testRepeatedEchoIsNotCached() throws {
    let fixture = TranslationFixture()
    fixture.monitor.translateText("Identifier")
    try fixture.complete(0, with: .success("Identifier"))
    try fixture.complete(1, with: .success("“IDENTIFIER”"))
    try expect(fixture.calls.count == 2 && !fixture.monitor.isTranslating, "Repeated echoes should stop after a single retry")
    try expect(fixture.monitor.translatedText == "“IDENTIFIER”", "The final echo is still displayed")
    fixture.monitor.translateText("Identifier")
    try expect(fixture.calls.count == 3 && fixture.monitor.isTranslating, "A repeated echo must not be cached")
}

private func testTypedFailuresAreNotCached() throws {
    let fixture = TranslationFixture()
    let monitor = fixture.monitor
    monitor.translateText("source")
    try fixture.complete(0, with: .failure(.transport("offline")))
    try expect(monitor.translatedText == "Error: offline" && !monitor.isTranslating, "Transport errors should keep their display text and end progress")
    monitor.translateText("source")
    try fixture.complete(1, with: .failure(.parsing))
    try expect(monitor.translatedText == "Parse error" && !monitor.isTranslating, "Parse errors should keep their display text and end progress")

    monitor.translateText("source")
    try fixture.complete(2, with: .success("Parse error"))
    monitor.translateText("source")
    try expect(fixture.calls.count == 3 && monitor.translatedText == "Parse error", "A success with error-like text should still be cached")
}

private func testClearCacheKeepingCurrentContent() throws {
    let fixture = TranslationFixture()
    let monitor = fixture.monitor
    monitor.translateText("source")
    try fixture.complete(0, with: .success("first translation"))
    let idleStatus = monitor.status

    monitor.clearCache(keepCurrentContent: true)
    try expect(monitor.selectedText == "source" && monitor.translatedText == "first translation", "Clearing the cache should preserve completed content")
    monitor.translateText("source")
    try expect(fixture.calls.count == 2 && monitor.isTranslating, "A clear should remove completed cache entries")

    monitor.clearCache(keepCurrentContent: true)
    try expect(monitor.selectedText == "source" && monitor.translatedText.isEmpty && !monitor.isTranslating && monitor.status == idleStatus, "Clearing in flight should keep the source and stop progress immediately")
    try fixture.complete(1, with: .success("stale translation"))
    try expect(monitor.translatedText.isEmpty && !monitor.isTranslating, "An in-flight clear should retire the previous display update")
    monitor.translateText("source")
    try expect(fixture.calls.count == 3 && monitor.isTranslating, "Pre-clear work must not refill the cache")
    try fixture.complete(2, with: .success("fresh translation"))
    monitor.translateText("source")
    try expect(fixture.calls.count == 3 && monitor.translatedText == "fresh translation", "Post-clear work can fill the cache")

    monitor.clearCache()
    try expect(monitor.selectedText.isEmpty && monitor.translatedText.isEmpty && !monitor.isTranslating, "Default clear should also remove visible content")
    monitor.translateText("source")
    try expect(fixture.calls.count == 4, "Default clear also empties the cache")
}

private func testPermissionAndDismissalRetirePendingTranslation() throws {
    let idle = SelectionMonitor().status
    let replacements: [(String, (SelectionMonitor) -> Void)] = [
        ("Enable Screen Recording permission for FloatTranslator", { $0.showPermissionStatus() }),
        ("Enable Accessibility permission for selected-text translation", { $0.showSelectionPermissionStatus() }),
        (idle, { $0.clearTransientContent() }),
        (idle, { $0.translateText("  \n") }),
        (idle, { $0.clearCache() })
    ]
    for (message, replace) in replacements {
        let fixture = TranslationFixture()
        let monitor = fixture.monitor
        monitor.translateText("source")
        replace(monitor)
        try fixture.complete(0, with: .success("retired result"))
        try expect(monitor.status == message, "A retired completion should not replace \(message)")
        try expect(monitor.selectedText.isEmpty && monitor.translatedText.isEmpty && !monitor.isTranslating, "A retired completion should not restore content or progress")
        monitor.translateText("source")
        try expect(fixture.calls.count == 2 && monitor.isTranslating, "Retired work should not enter the cache")
    }
}

private func testOllamaThinkingFallback() throws {
    let http = TranslationHTTPFixture()
    let settings = TranslationSettings(instructions: "Translate to French", provider: .ollama(model: "test-ollama", think: true))
    let monitor = SelectionMonitor(translator: TranslatorService(settings: { settings }, request: http.providers.request))
    monitor.translateText("hello")

    try http.reply(0, status: 400, body: #"{"error":"test-ollama does not support thinking"}"#)
    try expect(http.calls.count == 2 && monitor.isTranslating, "The real Ollama adapter should retry HTTP 400 with thinking disabled")
    let first = http.calls[0].request
    let retry = http.calls[1].request
    try expect(first.url?.absoluteString == "http://localhost:11434/api/generate" && first.url == retry.url, "The fallback should use the original Ollama endpoint")
    try expect(first.httpMethod == "POST" && first.timeoutInterval == 60 && first.value(forHTTPHeaderField: "Content-Type") == "application/json", "The Ollama request should preserve HTTP options")
    var firstBody = try translationJSONBody(first)
    var retryBody = try translationJSONBody(retry)
    try expect(firstBody.removeValue(forKey: "think") as? Bool == true && retryBody.removeValue(forKey: "think") as? Bool == false, "Only the fallback should disable thinking")
    try expect(NSDictionary(dictionary: firstBody).isEqual(to: retryBody), "The fallback should preserve the rest of the original payload")
    try expect(firstBody["model"] as? String == "test-ollama" && firstBody["stream"] as? Bool == false && (firstBody["options"] as? [String: Double])?["temperature"] == 0.1, "The Ollama payload should include the effective model and options")
    try expect(firstBody["prompt"] as? String == "Translate to French\n\nText:\nhello", "The fallback should not rewrite the prompt")
    try http.reply(1, status: 200, body: #"{"response":"bonjour"}"#)
    try drainTranslationUpdates()
    try expect(monitor.translatedText == "bonjour" && !monitor.isTranslating, "The fallback result should be published")

    monitor.translateText("another source")
    try http.reply(2, status: 400, body: #"{"error":"test-ollama does not support thinking"}"#)
    try http.reply(3, status: 400, body: #"{"error":"test-ollama does not support thinking"}"#)
    try drainTranslationUpdates()
    try expect(http.calls.count == 4 && monitor.translatedText == "Error: test-ollama does not support thinking" && !monitor.isTranslating, "The HTTP fallback should not loop or lose the error detail")
}

private func testOpenAICompatibleRequest() throws {
    let http = TranslationHTTPFixture()
    let settings = openAISettings(instructions: "Translate to French", baseURL: "https://provider.invalid/v1/chat/completions", revision: UUID())
    let monitor = SelectionMonitor(translator: TranslatorService(settings: { settings }, request: http.providers.request))
    monitor.translateText("hello")

    guard let request = http.calls.first?.request else { throw TestFailure(description: "Missing OpenAI-compatible request") }
    try expect(request.url?.absoluteString == "https://provider.invalid/v1/chat/completions", "A complete OpenAI-compatible endpoint should not get a duplicate path")
    try expect(request.httpMethod == "POST" && request.timeoutInterval == 60 && request.value(forHTTPHeaderField: "Content-Type") == "application/json", "The OpenAI-compatible request should preserve HTTP options")
    try expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token", "The original credential should reach the adapter header")
    let body = try translationJSONBody(request)
    try expect(body["model"] as? String == "test-model" && body["temperature"] as? Double == 0.1, "The OpenAI-compatible payload should use the effective model and options")
    let messages = body["messages"] as? [[String: String]]
    try expect(messages == [["role": "user", "content": "Translate to French\n\nText:\nhello"]], "The OpenAI-compatible payload should preserve the user-message prompt")
    try http.reply(0, status: 200, body: #"{"choices":[{"message":{"role":"assistant","content":"bonjour"}}]}"#)
    try expect(monitor.isTranslating, "Provider replies should be delivered asynchronously on the main queue")
    try drainTranslationUpdates()
    try expect(monitor.translatedText == "bonjour" && !monitor.isTranslating, "The OpenAI-compatible adapter should decode and publish the response")
}

private func openAISettings(
    instructions: String,
    model: String = "test-model",
    baseURL: String = "https://provider.invalid/v1",
    apiKey: String = "test-token",
    revision: UUID
) -> TranslationSettings {
    .init(instructions: instructions, provider: .openAICompatible(model: model, baseURL: baseURL, apiKey: apiKey, credentialRevision: revision))
}

private final class TranslationFixture {
    struct Call {
        let provider: TranslationSettings.Provider
        let prompt: String
        let completion: (TranslationResult) -> Void
    }

    var settings: TranslationSettings
    private(set) var calls: [Call] = []
    lazy var monitor = SelectionMonitor(translator: TranslatorService(
        settings: { [unowned self] in self.settings },
        request: { [unowned self] provider, prompt, completion in
            self.calls.append(Call(provider: provider, prompt: prompt, completion: completion))
        }
    ))

    init(settings: TranslationSettings = .init(instructions: "Translate to French", provider: .ollama(model: "test-ollama", think: false))) {
        self.settings = settings
    }

    func reply(_ index: Int, with result: TranslationResult) throws {
        try expect(calls.indices.contains(index), "Missing provider call \(index)")
        calls[index].completion(result)
    }

    func complete(_ index: Int, with result: TranslationResult) throws {
        try reply(index, with: result)
        try drainTranslationUpdates()
    }
}

private final class TranslationHTTPFixture {
    struct Call {
        let request: URLRequest
        let completion: (Data?, URLResponse?, Error?) -> Void
    }

    private(set) var calls: [Call] = []
    lazy var providers = TranslationProviders(send: { [unowned self] request, completion in
        self.calls.append(Call(request: request, completion: completion))
    })

    func reply(_ index: Int, status: Int, body: String) throws {
        try expect(calls.indices.contains(index), "Missing HTTP call \(index)")
        let call = calls[index]
        guard let url = call.request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            throw TestFailure(description: "Could not make a fake HTTP response")
        }
        call.completion(Data(body.utf8), response, nil)
    }
}

private func translationJSONBody(_ request: URLRequest) throws -> [String: Any] {
    guard let body = request.httpBody,
          let json = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
        throw TestFailure(description: "Missing JSON object in provider request")
    }
    return json
}

private func drainTranslationUpdates() throws {
    var reachedMarker = false
    DispatchQueue.main.async { reachedMarker = true }
    let deadline = Date().addingTimeInterval(2)
    while !reachedMarker && Date() < deadline {
        _ = RunLoop.main.run(mode: .default, before: deadline)
    }
    try expect(reachedMarker, "Timed out draining translation updates from the main queue")
}
