import Foundation

enum WebSearch {
    struct Result: Sendable {
        let title: String
        let snippet: String
        let url: String
    }

    static func search(query: String, maxResults: Int = 5) async throws -> [Result] {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let urlString = "https://html.duckduckgo.com/html/?q=\(encoded)"
        guard let url = URL(string: urlString) else { return [] }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let html = String(data: data, encoding: .utf8) else { return [] }

        return parseResults(html: html, max: maxResults)
    }

    private static func parseResults(html: String, max: Int) -> [Result] {
        var results: [Result] = []

        // Extract result blocks from DuckDuckGo HTML
        let blocks = html.components(separatedBy: "class=\"result__body")
        for block in blocks.dropFirst().prefix(max) {
            let title = stripHTML(extractBetween(block, start: "class=\"result__a\"", end: "</a>"))
            let snippet = stripHTML(extractBetween(block, start: "class=\"result__snippet", end: "</a>"))
            let url = extractHref(block, marker: "class=\"result__url\"")
                ?? extractHref(block, marker: "class=\"result__a\"")
                ?? ""

            if !title.isEmpty || !snippet.isEmpty {
                results.append(Result(title: title, snippet: snippet, url: url.trimmingCharacters(in: .whitespaces)))
            }
        }

        return results
    }

    private static func extractBetween(_ text: String, start: String, end: String) -> String {
        guard let startRange = text.range(of: start) else { return "" }
        let after = text[startRange.upperBound...]
        // Skip to after the next '>'
        guard let gtRange = after.range(of: ">") else { return "" }
        let content = after[gtRange.upperBound...]
        guard let endRange = content.range(of: end) else { return String(content) }
        return String(content[..<endRange.lowerBound])
    }

    private static func extractHref(_ text: String, marker: String) -> String? {
        guard let markerRange = text.range(of: marker) else { return nil }
        let before = text[..<markerRange.lowerBound]
        // Look for the closest href before the marker
        guard let hrefRange = before.range(of: "href=\"", options: .backwards) else {
            // Try after marker
            let after = text[markerRange.upperBound...]
            guard let hrefRange = after.range(of: "href=\"") else { return nil }
            let urlStart = after[hrefRange.upperBound...]
            guard let quoteEnd = urlStart.range(of: "\"") else { return nil }
            return String(urlStart[..<quoteEnd.lowerBound])
        }
        let urlStart = before[hrefRange.upperBound...]
        guard let quoteEnd = urlStart.range(of: "\"") else { return nil }
        return String(urlStart[..<quoteEnd.lowerBound])
    }

    static func buildContext(results: [Result]) -> String {
        if results.isEmpty { return "No web results found." }

        var context = "Web search results:\n\n"
        for (i, r) in results.enumerated() {
            context += "[\(i + 1)] \(r.title)\n"
            if !r.snippet.isEmpty { context += "\(r.snippet)\n" }
            if !r.url.isEmpty { context += "Source: \(r.url)\n" }
            context += "\n"
        }
        return context
    }
}

private func stripHTML(_ text: String) -> String {
    var result = text
    // Remove HTML tags
    while let start = result.range(of: "<"), let end = result.range(of: ">", range: start.upperBound..<result.endIndex) {
        result.removeSubrange(start.lowerBound...end.lowerBound)
    }
    // Decode common entities
    result = result.replacingOccurrences(of: "&amp;", with: "&")
    result = result.replacingOccurrences(of: "&lt;", with: "<")
    result = result.replacingOccurrences(of: "&gt;", with: ">")
    result = result.replacingOccurrences(of: "&quot;", with: "\"")
    result = result.replacingOccurrences(of: "&#x27;", with: "'")
    result = result.replacingOccurrences(of: "&nbsp;", with: " ")
    result = result.replacingOccurrences(of: "&#39;", with: "'")
    // Collapse whitespace
    result = result.components(separatedBy: .whitespacesAndNewlines)
        .filter { !$0.isEmpty }
        .joined(separator: " ")
    return result.trimmingCharacters(in: .whitespaces)
}
