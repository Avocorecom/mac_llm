class Macllm < Formula
  desc "Access Apple's on-device LLM from the terminal"
  homepage "https://github.com/Avocorecom/mac_llm"
  url "https://github.com/Avocorecom/mac_llm/archive/refs/tags/v0.1.0.tar.gz"
  sha256 "13d02b2e383de0ad93699a2555af6d091fc3abb4e98cd2cff8bbdd3ba8ea7c3b"
  license "MIT"

  depends_on :macos
  depends_on arch: :arm64
  depends_on macos: :tahoe

  def install
    system "swift", "build",
           "-c", "release",
           "--disable-sandbox"
    bin.install ".build/release/macllm"
  end

  test do
    assert_match "macllm", shell_output("#{bin}/macllm --help")
  end
end
