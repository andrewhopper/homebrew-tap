# Homebrew formula for Overwatch: overwatchd (the node daemon), ow-broker, owctl and the
# local agent-activity dashboard. Lives in andrewhopper/homebrew-tap as Formula/overwatch.rb.
#
# Sources are the private andrewhopper/streambus and andrewhopper/open-context-protocol repos,
# fetched with git, so the install uses your own GitHub credentials (gh auth setup-git, the
# osxkeychain helper, or an SSH insteadOf rule). Nothing private is copied into this tap.
#
#   brew install andrewhopper/tap/overwatch
#   overwatch-dashboard        # installs overwatchd + hooks on first run, opens http://127.0.0.1:3456
class Overwatch < Formula
  desc "See your AI agents' activity on a local dashboard (overwatchd, owctl, dashboard)"
  homepage "https://github.com/andrewhopper/streambus"
  url "https://github.com/andrewhopper/streambus.git",
      revision: "52ba4cc4215d41dea9e5b4f0119ffbc0196d691f"
  version "0.3.0"
  license "MIT"

  depends_on "node"
  depends_on "python@3.12"
  depends_on "valkey"

  resource "owctl" do
    url "https://github.com/andrewhopper/open-context-protocol.git",
        revision: "770b4be835c8597714c8a2bc38c964e118313dc3"
  end

  def python3
    formula_opt_bin("python@3.12")/"python3.12"
  end

  def install
    npm_cache = "--cache=#{HOMEBREW_CACHE}/npm_cache"

    # 1. overwatchd, ow-broker and the hook entry points, in a private virtualenv
    venv = libexec/"venv"
    system python3, "-m", "venv", venv
    system venv/"bin/python", "-m", "pip", "install", "--no-cache-dir", "--disable-pip-version-check",
           "#{buildpath}[cli,node,control]"

    # Hook scripts embed a python path: point them at opt/, which survives `brew upgrade`.
    hook_env = { OVERWATCH_PYTHON: opt_libexec/"venv/bin/python" }
    %w[
      overwatchd ow-broker ow-broker-hook overwatch-acp overwatch-control
      streambus streambus-hook streambus-gate
    ].each do |cmd|
      (bin/cmd).write_env_script venv/"bin"/cmd, hook_env
    end

    # 2. the dashboard, prebuilt: dist/ (the SPA) + dist-server/overwatch-dashboard.mjs (Node only)
    cd "viewer" do
      system "npm", "ci", "--no-audit", "--no-fund", npm_cache
      system "npm", "run", "build:standalone"
      (pkgshare/"dashboard").install "dist", "dist-server"
    end

    # 3. owctl (open-context-protocol CLI), built and pruned to its runtime deps
    resource("owctl").stage do
      cd "cli" do
        system "npm", "ci", "--no-audit", "--no-fund", npm_cache
        system "npm", "run", "build"
        system "npm", "prune", "--omit=dev", "--no-audit", "--no-fund", npm_cache
        (libexec/"owctl").install Dir["*"]
      end
    end
    node_path = { PATH: "#{formula_opt_bin("node")}:$PATH" }
    %w[owctl ow].each { |cmd| (bin/cmd).write_env_script libexec/"owctl/bin/overwatch.js", node_path }

    # 4. the one command: set up, start the dashboard service, open it
    libexec.install "packaging/homebrew/overwatch-dashboard"
    # PATH: launchd starts the service with /usr/bin:/bin only, and the launcher looks up
    # valkey-server, overwatch-control and owctl by name.
    # OVERWATCH_DASHBOARD_JS: the real path, not opt/. The bundle's main guard compares argv[1]
    # with its own resolved path, so through the opt/ symlink it exits without listening.
    (bin/"overwatch-dashboard").write_env_script libexec/"overwatch-dashboard",
      PATH:                   "#{HOMEBREW_PREFIX}/bin:$PATH",
      OVERWATCH_PYTHON:       opt_libexec/"venv/bin/python",
      OVERWATCH_DASHBOARD_JS: pkgshare/"dashboard/dist-server/overwatch-dashboard.mjs",
      OVERWATCH_NODE:         formula_opt_bin("node")/"node",
      OVERWATCH_BIN:          opt_bin/"ow-broker",
      STREAMBUS_BIN:          opt_bin/"streambus"
  end

  service do
    run [opt_bin/"overwatch-dashboard", "serve"]
    keep_alive true
    log_path var/"log/overwatch-dashboard.log"
    error_log_path var/"log/overwatch-dashboard.log"
  end

  def caveats
    <<~EOS
      Start watching your agents:
        overwatch-dashboard

      The first run sets up a local control plane (Valkey on 127.0.0.1:6379, password in
      ~/.config/overwatch/central), installs overwatchd under launchd phoning home to it live, adds the
      Claude Code, Codex and Kiro hooks at global scope, starts one brew service that runs Valkey,
      overwatch-control (:8787) and the console (:3456), and opens http://127.0.0.1:3456.
      Open a new Claude Code session: its harness, session and events appear live.
      Already ran the old version? `overwatch-dashboard` re-runs setup once on its own.

      Before `brew uninstall overwatch`:
        brew services stop overwatch
        owctl node uninstall
        ow-broker install uninstall --all --scope global
    EOS
  end

  test do
    assert_match "Usage", shell_output("#{bin}/ow-broker --help")
    assert_match "owctl", shell_output("#{bin}/owctl --help")
    assert_match "serve", shell_output("#{bin}/overwatch-control --help")
    assert_match "overwatch-dashboard setup", shell_output("#{bin}/overwatch-dashboard --help")
    assert_path_exists pkgshare/"dashboard/dist/index.html"
    # the wrapper hands the dashboard the venv python (the Node page's inspector needs it)
    assert_match "OVERWATCH_PYTHON", (bin/"overwatch-dashboard").read
    inspect = JSON.parse(shell_output("#{opt_libexec}/venv/bin/python -m overwatch_broker.inspect_node --json"))
    assert_equal %w[at environments harnesses platform processes runtimes], inspect.keys.sort

    port = free_port
    ENV["OVERWATCH_DASHBOARD_PORT"] = port.to_s
    ENV["OVERWATCH_HOME"] = (testpath/"ow").to_s
    pid = spawn bin/"overwatch-dashboard", "serve"
    begin
      sleep 3
      assert_match "label", shell_output("curl -fsS http://127.0.0.1:#{port}/api/status")
      assert_match "<html", shell_output("curl -fsS http://127.0.0.1:#{port}/")
      # the Node page's data: fails with "spawnSync python3 ENOENT" if OVERWATCH_PYTHON is lost
      assert_match "\"runtimes\"", shell_output("curl -fsS --max-time 30 http://127.0.0.1:#{port}/api/inspect")
    ensure
      Process.kill("TERM", pid)
      Process.wait(pid)
    end
  end
end
