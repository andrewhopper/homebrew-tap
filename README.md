# andrewhopper/homebrew-tap

Homebrew formulae for my tools.

```bash
brew install andrewhopper/tap/ai-file-manager
brew install andrewhopper/tap/overwatch
```

| Formula | What it does |
|---|---|
| `ai-file-manager` (`afm`) | Keeps your Mac's Desktop and photo archives in order: rules in one JSON file, sidecar photo indexes, local AI search. [Project page](https://blog.andrewhopper.com/projects/ai-file-manager) |
| `overwatch` (`overwatch-dashboard`, `owctl`, `overwatchd`) | Shows your AI agents' activity on a local dashboard at http://127.0.0.1:3456. Builds from private repos over SSH with your own GitHub key (loaded in ssh-agent), so only accounts with access can install it. |

`packages/` holds the compiled packages `ai-file-manager` installs (no source code); `overwatch` builds from source at install time. `ai-file-manager` and its package are updated automatically when a release is tagged.
