#if os(macOS)
import Foundation
import Vision

// Inspect only the screenshots of our disposable simulator pair. Vision is
// local to this Mac and no app-side hook is needed to verify the visible UI.
for screenshot in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: screenshot)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["ko-KR", "en-US"]
    try VNImageRequestHandler(url: url, options: [:]).perform([request])
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    print(url.lastPathComponent, lines.joined(separator: " "))
}
#endif
