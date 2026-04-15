# macllm — Complete Project Plan

> **Goal:** Build and ship an open-source CLI tool that wraps Apple's on-device FoundationModels LLM (macOS Tahoe), distribute it so anyone with an Apple Silicon Mac can install it in one command, and promote it through a polished marketing website. Essentially: build our own version of [apfel](https://apfel.franzai.com).

---

## Table of Contents

1. [What This Project Is](#1-what-this-project-is)
2. [How Apple's On-Device LLM Works](#2-how-apples-on-device-llm-works)
3. [Architecture & Codebase](#3-architecture--codebase)
4. [Current Status — What Is Already Built](#4-current-status--what-is-already-built)
5. [What Still Needs to Be Done — The CLI Tool](#5-what-still-needs-to-be-done--the-cli-tool)
6. [Distribution — Making It Installable](#6-distribution--making-it-installable)
7. [The Website](#7-the-website)
8. [Stretch Goals & Future Features](#8-stretch-goals--future-features)
9. [Competitive Landscape](#9-competitive-landscape)
10. [Risk & Constraints](#10-risk--constraints)
11. [Step-by-Step Execution Order](#11-step-by-step-execution-order)

---

## 1. What This Project Is

**macllm** is a command-line tool written in Swift that gives terminal access to the ~3 billion parameter language model Apple ships inside macOS 26 (Tahoe) as part of Apple Intelligence.

Apple provides this model through the `FoundationModels` framework, but it is only accessible via a Swift API — there is no built-in CLI, no HTTP endpoint, and no way to pipe text through it from the terminal. Apple uses it for Siri, Writing Tools, and other first-party features.

**macllm bridges that gap.** It exposes the model three ways:

1. **CLI tool** — `macllm "prompt"` — pipe-friendly, scriptable, JSON output
2. **HTTP server** — `macllm --serve` — OpenAI-compatible API on localhost
3. **Interactive chat** — `macllm --chat` — multi-turn REPL in the terminal

The entire point: **zero configuration, zero model downloads, zero API keys, zero token costs.** The model is already on the user's Mac. We just give it a front door.

---

## 2. How Apple's On-Device LLM Works

### The Model

- **Name:** Apple Foundation Model (AFM), part of Apple Intelligence
- **Size:** ~3 billion parameters
- **Quantization:** Mixed 2-bit and 4-bit precision (~3.5 bpw)
- **Context window:** 4,096 tokens (input + output combined, ~3,000 words)
- **Runs on:** Apple Neural Engine + GPU (Apple Silicon only)
- **Languages:** en, de, es, fr, it, ja, ko, pt, zh
- **Ships with:** macOS 26 Tahoe (not available on Sequoia or earlier)

### The Framework

Apple exposes the model through `FoundationModels.framework`:

```swift
import FoundationModels

// Check if model is available
let model = SystemLanguageModel.default
guard model.isAvailable else { /* not enabled */ }

// Create a session (optionally with system instructions)
let session = LanguageModelSession()
let session = LanguageModelSession(instructions: "You are a helpful assistant")

// Non-streaming response
let response = try await session.respond(to: "What is Swift?")
print(response.content) // String

// Streaming response (each partial has accumulated content)
let stream = session.streamResponse(to: "Tell me about Swift")
for try await partial in stream {
    print(partial.content)
}
```

### Key Constraints

| Constraint | Impact |
|---|---|
| 4,096 token context window | Cannot handle long documents or extended conversations without trimming |
| Model is fixed | Cannot swap models, adjust size, or fine-tune |
| Apple Silicon only | No Intel Mac support |
| macOS 26+ only | No backward compatibility |
| Apple Intelligence must be enabled | User must opt-in via System Settings |
| Model prefers to refuse over hallucinate | May refuse some prompts (Apple design choice) |

### What the Model Is Good At

- Shell scripting assistance
- Text transformation (rewrite, summarize, extract)
- Classification and labeling
- Short summaries
- JSON restructuring
- Translation (10 languages)

### What the Model Struggles With

- Math and arithmetic
- Factual recall (knowledge cutoff, small model)
- Long conversations (context window)
- Complex code generation
- Multi-step reasoning

---

## 3. Architecture & Codebase

### Tech Stack

| Layer | Technology |
|---|---|
| Language | Swift 6.2 (strict concurrency) |
| LLM Access | FoundationModels.framework (system SDK) |
| CLI Parsing | [swift-argument-parser](https://github.com/apple/swift-argument-parser) |
| HTTP Server | [Hummingbird 2.x](https://github.com/hummingbird-project/hummingbird) (SwiftNIO-based) |
| Build System | Swift Package Manager + Makefile |
| Distribution | Homebrew formula + GitHub Releases |
| License | MIT |

### File Structure

```
mac_llm/
├── Package.swift                    # Swift 6.2 package manifest
├── Makefile                         # build / install / uninstall / clean
├── Formula/macllm.rb                # Homebrew formula template
├── LICENSE                          # MIT
├── README.md                        # User-facing documentation
├── PLAN.md                          # This file
└── Sources/macllm/
    ├── MacLLM.swift                 # Entry point — ArgumentParser command
    ├── ModelService.swift           # FoundationModels wrapper (session, respond, stream)
    ├── Server.swift                 # Hummingbird HTTP server + OpenAI-compatible routes
    └── Chat.swift                   # Interactive multi-turn REPL
```

### Module Responsibilities

#### `MacLLM.swift` — Entry Point
- Parses CLI arguments via `AsyncParsableCommand`
- Routes to one of three modes: CLI one-shot, server, or chat
- Handles stdin piping for composability (`echo "hello" | macllm`)
- Supports `--output json` for structured output
- Supports `--system` for system prompt injection

#### `ModelService.swift` — Model Wrapper
- Wraps `LanguageModelSession` from FoundationModels
- Provides three interfaces:
  - `respond(to:)` → full response as String
  - `streamResponse(to:onToken:)` → callback-based streaming (for CLI/chat)
  - `streamDeltas(for:)` → `AsyncThrowingStream<String, Error>` (for HTTP SSE)
- Handles availability checking with user-friendly error messages
- Computes deltas from accumulated partial responses

#### `Server.swift` — HTTP Server
- Hummingbird 2.x application on `127.0.0.1:<port>` (default 11435)
- **Routes:**
  - `GET /v1/models` — list available models (OpenAI format)
  - `POST /v1/chat/completions` — chat completion (OpenAI format)
  - `GET /health` — health check
- **Features:**
  - Non-streaming JSON responses
  - Streaming via Server-Sent Events (SSE), matching OpenAI's `stream: true` format
  - CORS middleware for browser clients
  - System prompt merging (server-level + request-level)
- **OpenAI compatibility:** Any client using the OpenAI SDK can point `base_url` at this server

#### `Chat.swift` — Interactive Chat
- REPL loop with `>` prompt
- Commands: `/quit`, `/exit`, `/q`, `/clear`, `/help`
- Streaming output (token by token)
- Uses a persistent `ModelService` instance for multi-turn context

---

## 4. Current Status — What Is Already Built

### Done

- [x] Swift package compiles (Swift 6.2, macOS 26 target, zero warnings)
- [x] CLI mode with streaming output
- [x] CLI mode with JSON output (`-o json`)
- [x] System prompt support (`-s "..."`)
- [x] Stdin piping (`echo "text" | macllm`)
- [x] OpenAI-compatible HTTP server (Hummingbird)
- [x] Server: `POST /v1/chat/completions` (streaming + non-streaming)
- [x] Server: `GET /v1/models`
- [x] Server: `GET /health`
- [x] Server: CORS middleware
- [x] Server: SSE streaming matching OpenAI format
- [x] Interactive chat mode with `/quit`, `/clear`, `/help`
- [x] Release build (18MB arm64 Mach-O binary)
- [x] Makefile with `build`, `install`, `uninstall`, `clean`
- [x] Homebrew formula template
- [x] MIT license
- [x] README with install + usage docs
- [x] Availability check with clear error message when Apple Intelligence is off

### Blocked

- [ ] **Live testing** — Apple Intelligence is not enabled on the development machine. `SystemLanguageModel.default.isAvailable` returns `false`. Need to enable it in System Settings and wait for the model to download.

---

## 5. What Still Needs to Be Done — The CLI Tool

### Priority 1 — Must Have Before Launch

| Task | Description |
|---|---|
| **Enable Apple Intelligence** | System Settings > Apple Intelligence & Siri > Enable. Wait for model download. |
| **End-to-end test all three modes** | Test CLI, server (with curl + Python OpenAI SDK), and chat with real prompts. |
| **Fix any FoundationModels API mismatches** | The current code is written based on documented API signatures. Some method names or types may differ at runtime. Compiler will guide fixes. |
| **Token counting** | Add token usage info to JSON output and server responses (FoundationModels SDK provides this). |
| **Graceful error handling** | Handle context window overflow, model refusals, and unexpected errors without crashing. |
| **`--version` auto-update check** | Optional: `macllm --update` that checks GitHub for newer release. |

### Priority 2 — Nice to Have

| Task | Description |
|---|---|
| **File attachments** | `macllm -f file.txt "Summarize this"` — read file and include in prompt. |
| **Context trimming strategies** | When context window fills up in chat mode, intelligently trim old messages (sliding window, summary, etc). |
| **Temperature / max_tokens** | Expose model parameters if FoundationModels supports them. |
| **Bearer token auth for server** | `macllm --serve --token SECRET` to restrict server access. |
| **Multiple output formats** | Beyond text/json: markdown, CSV for structured extraction. |
| **Shell completion scripts** | Bash/Zsh/Fish auto-completion for flags and options. |
| **`--quiet` flag** | Suppress all non-content output (for scripting). |

### Priority 3 — Power User Features

| Task | Description |
|---|---|
| **MCP (Model Context Protocol) support** | `macllm --mcp ./server.py "query"` — attach external tool servers. |
| **Tool calling / function calling** | Convert OpenAI tool schemas to Apple's `Transcript.ToolDefinition`. |
| **Bundled demo scripts** | `cmd`, `explain`, `gitsum` etc. (like apfel's `demo/` folder). |
| **Response format enforcement** | `response_format: json_object` in server mode. |
| **Conversation export** | Save chat sessions to file. |

---

## 6. Distribution — Making It Installable

### 6.1 GitHub Repository

1. Create a public repo (e.g., `github.com/<user>/macllm`)
2. Push all code
3. Replace `GITHUB_USER` placeholders in `Formula/macllm.rb` and `README.md`
4. Add topics: `macos`, `apple-intelligence`, `llm`, `cli`, `on-device`, `swift`

### 6.2 GitHub Releases

For each version:

1. Tag the commit: `git tag v0.1.0 && git push --tags`
2. Build the release binary: `make build`
3. Create a GitHub Release with:
   - The source tarball (auto-generated by GitHub)
   - The pre-built binary (`.build/release/macllm`) as an asset
   - Release notes

### 6.3 Homebrew Distribution

**Option A — Homebrew Tap (easiest, do this first)**

The tap is the repo itself. Users install with:

```bash
brew tap <user>/macllm https://github.com/<user>/macllm
brew install macllm
```

Steps:
1. After creating a GitHub release with a tag (e.g., `v0.1.0`):
2. Download the source tarball: `https://github.com/<user>/macllm/archive/refs/tags/v0.1.0.tar.gz`
3. Compute SHA256: `shasum -a 256 v0.1.0.tar.gz`
4. Update `Formula/macllm.rb` with the real URL and SHA256
5. Commit and push

**Option B — Homebrew Core (later, when popular)**

Submit to [homebrew-core](https://github.com/Homebrew/homebrew-core). Requires:
- Significant GitHub stars / usage
- Stable release history
- Formula review process

### 6.4 Direct Binary Download

For users who don't use Homebrew:

```bash
curl -L https://github.com/<user>/macllm/releases/download/v0.1.0/macllm -o /usr/local/bin/macllm
chmod +x /usr/local/bin/macllm
```

### 6.5 Build from Source

Always available as a fallback:

```bash
git clone https://github.com/<user>/macllm.git
cd macllm && make install
```

Requires: Apple Silicon, macOS 26, Swift 6.2+ (comes with Command Line Tools).

---

## 7. The Website

### 7.1 Purpose

A **single-page marketing/landing site** (like [apfel.franzai.com](https://apfel.franzai.com)) that:

- Explains what macllm is in 10 seconds
- Shows a terminal demo (animated or video)
- Provides install instructions
- Links to the GitHub repo
- Builds trust (privacy, open source, no telemetry)

### 7.2 Proposed Sections (Top to Bottom)

| # | Section | Content |
|---|---------|---------|
| 1 | **Hero** | Tagline + `brew install macllm` copy-to-clipboard + GitHub stars badge |
| 2 | **What It Does** | Three cards: CLI, Server, Chat — each with a terminal screenshot/animation |
| 3 | **Zero Config** | Three stats: $0 token cost, 100% on-device, 0 config steps |
| 4 | **Demo** | Embedded terminal recording (asciinema or custom) showing install → first prompt |
| 5 | **How It Works** | Simple diagram: Hardware → Model → SDK → macllm → You |
| 6 | **The Model** | Specs table: ~3B params, 4096 context, languages, quantization |
| 7 | **OpenAI Compatible** | Code snippet showing Python OpenAI SDK pointing to localhost |
| 8 | **Privacy** | On-device, no tracking, no telemetry, open source — with links to Apple docs |
| 9 | **Install** | Homebrew, build from source, direct download — tabbed or stacked |
| 10 | **FAQ** | Accordion: macOS version, Apple Intelligence setup, context window, model quality, security |
| 11 | **Footer** | GitHub link, license, credits |

### 7.3 Tech Stack for the Website

| Option | Stack | Pros | Cons |
|--------|-------|------|------|
| **A — Static HTML** | Single `index.html` + CSS + minimal JS | Simplest, fastest, no build step, deploy anywhere | Manual styling, no components |
| **B — Next.js** | React + Tailwind + Vercel | Component reuse, easy deploy, modern DX | Heavier, requires Node |
| **C — Astro** | Astro + Tailwind | Static output, fast, minimal JS shipped | Less mainstream |
| **D — Hugo/11ty** | Static site generator + Markdown | Fast builds, content-focused | Template learning curve |

**Recommendation:** Option A (static HTML + Tailwind CSS via CDN) for maximum simplicity. One `index.html` file, deploy to GitHub Pages or Vercel. No build step. Can always migrate later.

### 7.4 Design Principles

- **Dark theme** (terminal aesthetic, like apfel's site)
- **Monospace typography** for code and terminal sections
- **Minimal JavaScript** — only for copy-to-clipboard and FAQ accordion
- **Mobile-responsive** — single column on mobile, wider layout on desktop
- **Fast** — no heavy frameworks, no images except maybe one hero screenshot
- **Accessible** — semantic HTML, proper contrast ratios, keyboard navigation

### 7.5 Hosting Options

| Option | Cost | Custom Domain | SSL |
|--------|------|---------------|-----|
| **GitHub Pages** | Free | Yes | Yes |
| **Vercel** | Free tier | Yes | Yes |
| **Netlify** | Free tier | Yes | Yes |
| **Cloudflare Pages** | Free | Yes | Yes |

**Recommendation:** GitHub Pages (free, tied to the repo, no extra account needed).

---

## 8. Stretch Goals & Future Features

### Companion macOS Apps (like apfel's ecosystem)

| App | Description |
|-----|-------------|
| **macllm-gui** | SwiftUI native chat app with streaming markdown, speech input/output |
| **macllm-quick** | Ctrl+Space overlay — ask a question from anywhere, answer streams to clipboard |
| **macllm-clip** | Menu bar app — select text anywhere, apply AI actions (summarize, translate, fix grammar) |

### MCP Ecosystem

- Bundle a calculator MCP server as proof-of-concept
- Build MCP servers for: web fetch, search, file system access
- Allow `--mcp https://...` for remote MCP servers

### Developer Tools

- **VS Code extension** — inline AI completions using macllm's server mode
- **Raycast extension** — quick AI queries from Raycast
- **Alfred workflow** — pipe queries through macllm

---

## 9. Competitive Landscape

| Tool | Model Source | Config | Context | Cost |
|------|-------------|--------|---------|------|
| **macllm (us)** | Apple on-device (3B) | Zero | 4K | Free |
| **apfel** | Apple on-device (3B) | Zero | 4K | Free |
| **Ollama** | Download any model | Some | Varies | Free |
| **LM Studio** | Download any model | Some | Varies | Free |
| **llama.cpp** | Download + convert | High | Varies | Free |
| **ChatGPT CLI** | OpenAI cloud API | API key | 128K+ | Per-token |

### Our Differentiation vs. apfel

Since apfel already exists and does the same thing, we need to differentiate:

| Dimension | Strategy |
|-----------|----------|
| **Features** | Match apfel's core, then add unique features (better MCP, GUI apps, etc.) |
| **Branding** | Different name, different visual identity, different website |
| **Documentation** | Better docs, more examples, tutorial-style guides |
| **Community** | Active GitHub issues, quick response time, contributor-friendly |
| **Ecosystem** | Ship companion apps (GUI, clipboard, overlay) faster |

---

## 10. Risk & Constraints

| Risk | Severity | Mitigation |
|------|----------|------------|
| Apple Intelligence not enabled on dev machine | **HIGH** | Enable it now. Required for any testing. |
| FoundationModels API might differ from our assumptions | MEDIUM | Build compiles, but runtime behavior untested. Fix after enabling AI. |
| 4,096 token limit is very small | MEDIUM | Implement context trimming strategies. Be upfront about limitations in docs. |
| Apple could restrict FoundationModels access in future OS updates | LOW | Open source, MIT license. Community can adapt. |
| apfel already dominates this niche (4,600+ stars) | MEDIUM | Differentiate on features, docs, ecosystem. Or: contribute to apfel instead. |
| Homebrew core submission might be rejected | LOW | Tap works fine for distribution. Core is a nice-to-have. |
| Model quality is limited (3B params, refuses often) | MEDIUM | Set expectations clearly. Position as "free, private, scriptable" not "best AI". |

---

## 11. Step-by-Step Execution Order

### Phase 1 — Get It Working (TODAY)

```
1. [ ] Enable Apple Intelligence (System Settings > Apple Intelligence & Siri)
2. [ ] Wait for the on-device model to download
3. [ ] Test: macllm "Hello, world"
4. [ ] Test: macllm -o json "Translate to Turkish: Hello"
5. [ ] Test: macllm --chat
6. [ ] Test: macllm --serve → curl localhost:11435/v1/chat/completions
7. [ ] Fix any runtime errors or API mismatches
8. [ ] Test stdin piping: echo "Summarize: Swift is great" | macllm
```

### Phase 2 — Polish & Harden (1-2 days)

```
9.  [ ] Add token counting to responses
10. [ ] Add file input support (-f flag)
11. [ ] Add context trimming for chat mode
12. [ ] Add --token flag for server auth
13. [ ] Add --quiet flag for scripting
14. [ ] Improve error messages for all failure modes
15. [ ] Write comprehensive --help text
16. [ ] Test with Python OpenAI SDK
17. [ ] Test with Node.js OpenAI SDK
```

### Phase 3 — Distribution (1 day)

```
18. [ ] Create GitHub repository
19. [ ] Push code
20. [ ] Create v0.1.0 tag and GitHub Release
21. [ ] Upload pre-built binary as release asset
22. [ ] Update Homebrew formula with real URL + SHA256
23. [ ] Test: brew tap + brew install on a clean machine (or ask someone to test)
24. [ ] Write release announcement
```

### Phase 4 — Website (1-2 days)

```
25. [ ] Create website/ directory with index.html
26. [ ] Build hero section with tagline and install command
27. [ ] Build "three modes" section with terminal demos
28. [ ] Build "how it works" diagram
29. [ ] Build install section (Homebrew, source, binary)
30. [ ] Build FAQ accordion
31. [ ] Build privacy section
32. [ ] Add dark theme, responsive design
33. [ ] Deploy to GitHub Pages
34. [ ] Add custom domain (optional)
```

### Phase 5 — Growth (ongoing)

```
35. [ ] Post on Hacker News
36. [ ] Post on Reddit (r/macapps, r/swift, r/LocalLLM)
37. [ ] Post on Twitter/X
38. [ ] Add demo scripts (cmd, explain, gitsum)
39. [ ] Add MCP support
40. [ ] Build macllm-gui (SwiftUI chat app)
41. [ ] Build macllm-quick (overlay app)
42. [ ] Submit to Homebrew core (when >1000 stars)
```

---

*Last updated: April 15, 2026*
