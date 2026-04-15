import FoundationModels
import Foundation

final class ModelService: @unchecked Sendable {
    let session: LanguageModelSession

    init(systemPrompt: String? = nil) {
        if let systemPrompt {
            self.session = LanguageModelSession(instructions: systemPrompt)
        } else {
            self.session = LanguageModelSession()
        }
    }

    static func checkAvailability() throws {
        let model = SystemLanguageModel.default
        guard model.isAvailable else {
            fputs("""
            ╔══════════════════════════════════════════════════════════╗
            ║  Apple Intelligence model is NOT available.             ║
            ║                                                        ║
            ║  To fix:                                               ║
            ║  1. System Settings > Apple Intelligence & Siri        ║
            ║  2. Enable Apple Intelligence                          ║
            ║  3. Wait for the model to download (~2-3 GB)           ║
            ║  4. Try again                                          ║
            ║                                                        ║
            ║  Requires: Apple Silicon + macOS 26 (Tahoe)            ║
            ╚══════════════════════════════════════════════════════════╝\n
            """, stderr)
            throw LLMError.modelNotAvailable
        }
    }

    func respond(to prompt: String) async throws -> String {
        let response = try await session.respond(to: prompt)
        return response.content
    }

    func streamResponse(to prompt: String, onToken: @escaping @Sendable (String) async -> Void) async throws -> String {
        var accumulated = ""
        let stream = session.streamResponse(to: prompt)
        for try await partial in stream {
            let current = partial.content
            if current.count > accumulated.count {
                let delta = String(current.dropFirst(accumulated.count))
                await onToken(delta)
            }
            accumulated = current
        }
        return accumulated
    }

    func streamDeltas(for prompt: String) -> AsyncThrowingStream<String, Error> {
        let session = self.session
        return AsyncThrowingStream { continuation in
            let task = Task {
                var accumulated = ""
                let stream = session.streamResponse(to: prompt)
                do {
                    for try await partial in stream {
                        let current = partial.content
                        if current.count > accumulated.count {
                            let delta = String(current.dropFirst(accumulated.count))
                            continuation.yield(delta)
                        }
                        accumulated = current
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

enum LLMError: Error, LocalizedError {
    case modelNotAvailable
    case emptyPrompt

    var errorDescription: String? {
        switch self {
        case .modelNotAvailable:
            return "Apple Intelligence model is not available. Enable it in System Settings > Apple Intelligence & Siri."
        case .emptyPrompt:
            return "No prompt provided."
        }
    }
}
