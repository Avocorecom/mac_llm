import Foundation
import Hummingbird
import NIOCore

enum LLMServer {
    static func start(port: Int, systemPrompt: String?) async throws {
        let router = Router()
        addCORSMiddleware(to: router)
        addRoutes(to: router, systemPrompt: systemPrompt)

        let app = Application(
            router: router,
            configuration: .init(address: .hostname("127.0.0.1", port: port))
        )

        print("macllm server running on http://127.0.0.1:\(port)")
        print("OpenAI-compatible endpoint: POST /v1/chat/completions")
        print("Press Ctrl+C to stop.\n")

        try await app.runService()
    }

    private static func addCORSMiddleware(to router: Router<some RequestContext>) {
        router.middlewares.add(CORSMiddleware())
    }

    private static func addRoutes(to router: Router<some RequestContext>, systemPrompt: String?) {
        router.get("/v1/models") { _, _ in
            let body = ModelsResponse(
                data: [
                    ModelInfo(
                        id: "apple-on-device",
                        object: "model",
                        created: Int(Date().timeIntervalSince1970),
                        owned_by: "apple"
                    )
                ]
            )
            return try jsonResponse(body)
        }

        router.post("/v1/chat/completions") { request, _ in
            let buffer = try await request.body.collect(upTo: 1_048_576)
            let data = Data(buffer: buffer)
            let chatReq = try JSONDecoder().decode(ChatCompletionRequest.self, from: data)

            let combinedSystem = [systemPrompt, chatReq.systemPrompt].compactMap { $0 }.joined(separator: "\n")
            let service = ModelService(systemPrompt: combinedSystem.isEmpty ? nil : combinedSystem)

            let userPrompt = chatReq.userPrompt

            if chatReq.stream == true {
                return try await streamingResponse(service: service, prompt: userPrompt)
            } else {
                return try await nonStreamingResponse(service: service, prompt: userPrompt)
            }
        }

        router.get("/health") { _, _ in
            Response(status: .ok, body: .init(byteBuffer: .init(string: "ok")))
        }
    }

    private static func nonStreamingResponse(service: ModelService, prompt: String) async throws -> Response {
        let content = try await service.respond(to: prompt)
        let id = "chatcmpl-\(UUID().uuidString.prefix(8))"
        let body = ChatCompletionResponse(
            id: id,
            object: "chat.completion",
            created: Int(Date().timeIntervalSince1970),
            model: "apple-on-device",
            choices: [
                .init(index: 0, message: .init(role: "assistant", content: content), finish_reason: "stop")
            ]
        )
        return try jsonResponse(body)
    }

    private static func streamingResponse(service: ModelService, prompt: String) async throws -> Response {
        let id = "chatcmpl-\(UUID().uuidString.prefix(8))"
        let created = Int(Date().timeIntervalSince1970)

        return Response(
            status: .ok,
            headers: [
                .contentType: "text/event-stream",
                .init("Cache-Control")!: "no-cache",
                .init("Connection")!: "keep-alive",
            ],
            body: .init { writer in
                let encoder = JSONEncoder()
                do {
                    for try await delta in service.streamDeltas(for: prompt) {
                        let chunk = StreamChunk(
                            id: id,
                            created: created,
                            delta: .init(content: delta)
                        )
                        if let json = try? encoder.encode(chunk),
                           let str = String(data: json, encoding: .utf8) {
                            try await writer.write(ByteBuffer(string: "data: \(str)\n\n"))
                        }
                    }

                    let doneChunk = StreamChunk(
                        id: id,
                        created: created,
                        delta: .init(content: nil),
                        finish_reason: "stop"
                    )
                    if let json = try? encoder.encode(doneChunk),
                       let str = String(data: json, encoding: .utf8) {
                        try await writer.write(ByteBuffer(string: "data: \(str)\n\n"))
                    }
                    try await writer.write(ByteBuffer(string: "data: [DONE]\n\n"))
                } catch {
                    let errorEvent = "data: {\"error\":\"\(error.localizedDescription)\"}\n\n"
                    try await writer.write(ByteBuffer(string: errorEvent))
                }
                try await writer.finish(nil)
            }
        )
    }

    private static func jsonResponse<T: Encodable>(_ value: T) throws -> Response {
        let data = try JSONEncoder().encode(value)
        return Response(
            status: .ok,
            headers: [.contentType: "application/json"],
            body: .init(byteBuffer: .init(data: data))
        )
    }
}

// MARK: - CORS Middleware

struct CORSMiddleware<Context: RequestContext>: RouterMiddleware {
    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        var response = try await next(request, context)
        response.headers[.init("Access-Control-Allow-Origin")!] = "*"
        response.headers[.init("Access-Control-Allow-Methods")!] = "GET, POST, OPTIONS"
        response.headers[.init("Access-Control-Allow-Headers")!] = "Content-Type, Authorization"
        return response
    }
}

// MARK: - Request / Response Models

struct ChatCompletionRequest: Codable {
    let model: String?
    let messages: [Message]
    let stream: Bool?
    let temperature: Double?
    let max_tokens: Int?

    struct Message: Codable {
        let role: String
        let content: String
    }

    var systemPrompt: String? {
        messages.first(where: { $0.role == "system" })?.content
    }

    var userPrompt: String {
        messages.last(where: { $0.role == "user" })?.content ?? ""
    }
}

struct ChatCompletionResponse: Codable {
    let id: String
    let object: String
    let created: Int
    let model: String
    let choices: [Choice]

    struct Choice: Codable {
        let index: Int
        let message: Message
        let finish_reason: String?
    }

    struct Message: Codable {
        let role: String
        let content: String
    }
}

struct ModelsResponse: Encodable {
    let data: [ModelInfo]
    let object: String = "list"
}

struct ModelInfo: Codable {
    let id: String
    let object: String
    let created: Int
    let owned_by: String
}

struct StreamChunk: Encodable {
    let id: String
    let object: String = "chat.completion.chunk"
    let created: Int
    let model: String = "apple-on-device"
    let choices: [StreamChoice]

    init(id: String, created: Int, delta: StreamDelta, finish_reason: String? = nil) {
        self.id = id
        self.created = created
        self.choices = [StreamChoice(index: 0, delta: delta, finish_reason: finish_reason)]
    }

    struct StreamChoice: Encodable {
        let index: Int
        let delta: StreamDelta
        let finish_reason: String?
    }

    struct StreamDelta: Encodable {
        let content: String?
    }
}
