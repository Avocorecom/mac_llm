import ArgumentParser
import Foundation

@main
struct MacLLM: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "macllm",
        abstract: "Access Apple's on-device LLM from the terminal.",
        version: "0.1.0"
    )

    @Flag(name: .long, help: "Start an OpenAI-compatible HTTP server.")
    var serve = false

    @Flag(name: .long, help: "Start an interactive chat session.")
    var chat = false

    @Flag(name: .shortAndLong, help: "Search the web and use results as context.")
    var web = false

    @Option(name: .shortAndLong, help: "Output format: text or json.")
    var output: OutputFormat = .text

    @Option(name: .shortAndLong, help: "System prompt / instructions.")
    var system: String?

    @Option(name: .long, help: "Server port (used with --serve).")
    var port: Int = 11435

    @Argument(help: "The prompt to send to the model.")
    var prompt: String?

    enum OutputFormat: String, ExpressibleByArgument, Sendable {
        case text
        case json
    }

    func run() async throws {
        try ModelService.checkAvailability()

        if serve {
            try await LLMServer.start(port: port, systemPrompt: system)
        } else if chat {
            try await ChatSession.start(systemPrompt: system)
        } else {
            let input = try resolvePrompt()
            try await executePrompt(input)
        }
    }

    private func resolvePrompt() throws -> String {
        if let prompt { return prompt }

        if isatty(fileno(stdin)) == 0 {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            if let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                return text
            }
        }

        throw LLMError.emptyPrompt
    }

    private func executePrompt(_ prompt: String) async throws {
        let finalPrompt: String
        var systemInstruction = system

        if web {
            fputs("Searching the web...\n", stderr)
            let results = try await WebSearch.search(query: prompt)
            if results.isEmpty {
                fputs("No results found.\n", stderr)
            } else {
                fputs("Found \(results.count) results. Thinking...\n\n", stderr)
            }
            let context = WebSearch.buildContext(results: results)
            let webSystem = "Answer the user's question using the web search results below as context. Cite sources when possible.\n\n\(context)"
            systemInstruction = [system, webSystem].compactMap { $0 }.joined(separator: "\n")
            finalPrompt = prompt
        } else {
            finalPrompt = prompt
        }

        let service = ModelService(systemPrompt: systemInstruction)

        switch output {
        case .text:
            let _ = try await service.streamResponse(to: finalPrompt) { delta in
                print(delta, terminator: "")
                fflush(stdout)
            }
            print()

        case .json:
            let content = try await service.respond(to: finalPrompt)
            let result = JSONResult(content: content, model: "apple-on-device")
            let data = try JSONEncoder.pretty.encode(result)
            print(String(data: data, encoding: .utf8) ?? "")
        }
    }
}

struct JSONResult: Codable {
    let content: String
    let model: String
}

extension JSONEncoder {
    static let pretty: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return enc
    }()
}
