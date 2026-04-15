class Macllm < Formula
  desc "Access Apple's on-device LLM from the terminal"
  homepage "https://github.com/huseyinavocore/mac_llm"
  url "https://github.com/huseyinavocore/mac_llm/archive/refs/tags/v0.1.0.tar.gz"
  sha256 "3305c55c9461187eca09df475f2e3e10e901ec4e43768c70ccf3592537386436"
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
