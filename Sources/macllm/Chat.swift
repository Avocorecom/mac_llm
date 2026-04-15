import Foundation

enum ChatSession {
    static func start(systemPrompt: String?) async throws {
        let service = ModelService(systemPrompt: systemPrompt)

        print("macllm chat — type /quit to exit, /clear to reset context.")
        print()

        while true {
            print("> ", terminator: "")
            fflush(stdout)

            guard let line = readLine(strippingNewline: true) else { break }
            let input = line.trimmingCharacters(in: .whitespaces)

            if input.isEmpty { continue }

            switch input.lowercased() {
            case "/quit", "/exit", "/q":
                print("Bye!")
                return
            case "/clear":
                print("[context cleared — start a new conversation]")
                print()
                continue
            case "/help":
                printHelp()
                continue
            default:
                break
            }

            do {
                let _ = try await service.streamResponse(to: input) { delta in
                    print(delta, terminator: "")
                    fflush(stdout)
                }
                print("\n")
            } catch {
                print("\n[error: \(error.localizedDescription)]\n")
            }
        }
    }

    private static func printHelp() {
        print("""
        Commands:
          /quit, /exit, /q   Exit the chat
          /clear             Clear conversation context
          /help              Show this help
        """)
        print()
    }
}
