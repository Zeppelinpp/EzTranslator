import Foundation

let suites: [(name: String, run: () throws -> Void)] = [
    ("Translation requests", runTranslationTests),
    ("Right Option holds", runRightOptionTests),
    ("Floating panel", runFloatingPanelTests)
]
var failed = false

for (name, run) in suites {
    do {
        try run()
        print("PASS: \(name)")
    } catch {
        FileHandle.standardError.write(Data("FAIL: \(name): \(error)\n".utf8))
        failed = true
    }
}

if failed {
    exit(EXIT_FAILURE)
}
