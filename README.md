# macllm

Access Apple's on-device LLM from the terminal. No API keys, no model downloads, no configuration.

Uses Apple's FoundationModels framework — the ~3B parameter model already on your Mac.

**Requires:** Apple Silicon · macOS Tahoe (26+) · Apple Intelligence enabled

## Install

### Homebrew (tap)

```bash
brew tap huseyinavocore/macllm https://github.com/huseyinavocore/mac_llm
brew install macllm
```

### Build from source

```bash
git clone https://github.com/huseyinavocore/mac_llm.git
cd mac_llm
make install
```

## Usage

### CLI — one-shot prompt

```bash
macllm "What is the capital of Turkey?"

# JSON output
macllm -o json "Translate to Turkish: Hello"

# with system prompt
macllm -s "You are a shell expert" "list files modified today"

# pipe from stdin
echo "Summarize this" | macllm
```

### Server — OpenAI-compatible API

```bash
macllm --serve
# → http://127.0.0.1:11435

# use with any OpenAI client
curl http://127.0.0.1:11435/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"messages":[{"role":"user","content":"Hello"}]}'
```

```python
from openai import OpenAI

client = OpenAI(base_url="http://localhost:11435/v1", api_key="unused")
r = client.chat.completions.create(
    model="apple-on-device",
    messages=[{"role": "user", "content": "Hello"}],
)
print(r.choices[0].message.content)
```

### Chat — interactive session

```bash
macllm --chat
macllm --chat -s "You are a coding assistant"
```

## Options

| Flag | Description | Default |
|------|-------------|---------|
| `--serve` | Start OpenAI-compatible HTTP server | — |
| `--chat` | Start interactive chat | — |
| `-o, --output` | Output format: `text` or `json` | `text` |
| `-s, --system` | System prompt | — |
| `--port` | Server port | `11435` |
| `--version` | Show version | — |

## Privacy

Everything runs on-device. No network calls. No telemetry. No data leaves your Mac.

## License

MIT
