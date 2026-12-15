require "json"
require "open3"

class Astrolabe < Formula
  desc "Runtime UI inspection for AI coding agents"
  homepage "https://github.com/regulusleow/astrolabe"
  url "https://github.com/regulusleow/astrolabe/archive/refs/tags/2.6.0.tar.gz"
  sha256 "d90de79d75da2eba2f0ec0d538af95c5139a39709cbd8d107fe6b6605d227f39"
  license "Apache-2.0"

  bottle do
    root_url "https://ghcr.io/v2/regulusleow/tap"
    manifest_sha256 "caac12283001275e373f81109af1e9a443ccc5ce2fae55ff3ee16d4ef1623e14"
    sha256 cellar: :any_skip_relocation, arm64_sequoia: "8baed092eb9ccc6cb012c7eaa9dcbb10733d0fc40479f41bb7d4a8686c05b661"
  end

  depends_on xcode: ["15.0", :build]
  depends_on arch: :arm64
  depends_on macos: :ventura
  depends_on "node@22"

  def install
    ENV.prepend_path "PATH", formula_opt_bin("node@22")
    inreplace "scripts/distribution/source-distribution-builder.mjs",
              '["build", "-c", "release", "--product", "astrolabe"]',
              '["build", "--disable-sandbox", "-c", "release", "--product", "astrolabe"]'
    system "npm", "ci"
    architecture = "arm64"
    distribution = buildpath/"astrolabe-distribution"
    system "npm", "run", "distribution:assemble", "--",
           "--output", distribution,
           "--channel", "homebrew",
           "--architecture", architecture
    inreplace distribution/"libexec/astrolabe-launcher.mjs",
              "#!/usr/bin/env node",
              "#!#{formula_opt_bin("node@22")}/node"
    libexec.install distribution.children
    bin.install_symlink libexec/"bin/astrolabe"
  end

  def caveats
    <<~EOS
      Configure Astrolabe for a specific AI client after installation:
        astrolabe install --client codex
        astrolabe install --client opencode
        astrolabe install --client claude-code

      Or configure every detected AI client:
        astrolabe install --all-detected

      Homebrew lifecycle operations do not modify AI-client configuration.
    EOS
  end

  test do
    ENV["HOME"] = testpath
    assert_equal version.to_s, shell_output("#{bin}/astrolabe --version").strip

    manifest = JSON.parse((libexec/"distribution-manifest.json").read)
    assert_equal version.to_s, manifest.fetch("version")
    assert_equal "homebrew", manifest.fetch("channel")
    assert_equal "darwin", manifest.fetch("platform")
    assert_equal "arm64", manifest.fetch("architecture")

    assert_path_exists libexec/"bin/astrolabe"
    assert_path_exists libexec/"libexec/astrolabe-native"
    assert_path_exists libexec/"libexec/mcp-adapter/dist/index.js"
    assert_path_exists libexec/"skills/astrolabe/SKILL.md"
    assert_path_exists libexec/"LICENSE"
    assert_path_exists libexec/"THIRD_PARTY_NOTICES"

    doctor = JSON.parse(shell_output("#{bin}/astrolabe doctor --verbose --json"))
    assert doctor.fetch("success")

    mcp_input = [
      {
        jsonrpc: "2.0",
        id:      1,
        method:  "initialize",
        params:  {
          protocolVersion: "2025-06-18",
          capabilities:    {},
          clientInfo:      { name: "homebrew-test", version: "1.0.0" },
        },
      },
      {
        jsonrpc: "2.0",
        method:  "notifications/initialized",
        params:  {},
      },
      {
        jsonrpc: "2.0",
        id:      2,
        method:  "tools/call",
        params:  { name: "list_apps", arguments: {} },
      },
    ].map(&:to_json).join("\n") + "\n"
    stdout, stderr, status = Open3.capture3(bin/"astrolabe", "mcp", stdin_data: mcp_input)
    assert status.success?, stderr
    responses = stdout.each_line.map { |line| JSON.parse(line) }
    tool_response = responses.find { |response| response["id"] == 2 }
    refute_nil tool_response
    assert tool_response.dig("result", "structuredContent", "success"), stdout

    refute_path_exists testpath/".codex/config.toml"
    refute_path_exists testpath/".config/opencode/opencode.json"
    refute_path_exists testpath/".claude.json"
    refute_path_exists testpath/".agents/skills/astrolabe"
  end
end
