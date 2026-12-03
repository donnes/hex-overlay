# Hexpert

A macOS overlay that suggests what to say during a call. It reads the live transcript of a meeting Hex is recording, sends the other side's questions to several AI agents in parallel, and shows their answers in a small floating panel that stays out of screen shares.

The agents run on your own subscriptions through the [Agent Client Protocol](https://agentclientprotocol.com): Claude and Codex out of the box, plus Antigravity, Grok, Gemini CLI, GitHub Copilot, Cursor or any other ACP command.

## Requirements

- macOS 26 and Xcode 26 (Swift 6.2 or later)
- [Hex](https://anoma.ly/hex/), installed at `/Applications/Hex.app`
- Node.js, for the `npx` launchers of the Claude and Codex adapters
- A signed-in CLI for each agent you want to use, such as `claude` for Claude and `codex login` for Codex

API keys like `ANTHROPIC_API_KEY` and `OPENAI_API_KEY` are removed from the agents' environment, so they use your subscription login instead of billing an API key.

## Build and run

```sh
git clone git@github.com:donnes/hexpert.git
cd hexpert
scripts/build-app.sh
open build/Hexpert.app
```

`scripts/build-app.sh debug` builds a debug version. To keep the app, copy `build/Hexpert.app` into `/Applications`.

The app lives in the menu bar. On first launch, Set Up Hexpert walks through installing Hex, turning on its meeting settings (meetings, a calendar reminder 1 minute before each call, and stopping the recording when the call ends), checking that each provider is signed in, and your name. It comes back whenever Hex is missing.

## Set up

Open Settings from the menu bar icon or the gear on the overlay.

1. **General:** check your name and add a short About You. The overlay uses your name to spot questions meant for you.
2. **Providers:** run Test on each provider to check that it starts and is signed in. Pick a model and reasoning level, or add another provider under Add Provider.
3. **Knowledge Base:** pick an instruction preset such as Engineering Interview, add your own instructions, and drop in files or folders (text and PDF) the agents should know, like your resume or notes about the company.

### Set up with an agent

Hexpert includes an MCP server, so an agent like Claude Code or Codex can fill in your profile, quick facts, instructions and knowledge files for you. Add it to your agent:

```sh
claude mcp add hexpert -- /Applications/Hexpert.app/Contents/MacOS/Hexpert mcp
codex mcp add hexpert -- /Applications/Hexpert.app/Contents/MacOS/Hexpert mcp
```

For other agents, run `/Applications/Hexpert.app/Contents/MacOS/Hexpert` with the argument `mcp` as a stdio server. Then ask something like "set up Hexpert for my interview at Acme using my resume in ~/Documents".

| Tool | What it does |
| --- | --- |
| `get_settings` | Reads your profile, quick facts, instructions, presets, knowledge sources with their size, and overlay settings |
| `update_settings` | Changes any of those settings |
| `add_knowledge` | Adds files or folders to the knowledge base |
| `remove_knowledge` | Removes files or folders from the knowledge base |
| `write_note` | Saves a Markdown note, such as research about the company, to `~/.config/hexpert/notes/` and adds that folder to the knowledge base |

The server edits `~/.config/hexpert/config.json`, and a running Hexpert picks up the change within a couple of seconds. Knowledge files are read again when each meeting starts.

## Use it

Start recording a meeting in Hex. The overlay picks it up, primes every enabled agent with your profile and knowledge, and suggests an answer whenever the other side asks a question.

| Shortcut | Action |
| --- | --- |
| ⌃⌥Space | Suggest something to say now |
| ⌃⌥O | Show or hide the overlay |

Drag the overlay to snap it to a corner or edge. You can also type a private question into it. Use the arrows next to the question to go back to earlier ones from the same call.

Hexpert checks GitHub for a new version once a day, and from Check for Updates… in the menu bar. It installs an update only when it's signed by the same developer.

## Files

| Path | What it holds |
| --- | --- |
| `~/.config/hexpert/config.json` | Settings |
| `~/Library/Application Support/Hexpert/history/` | One JSON Lines file per meeting with every request, each provider's primer and every provider's attempt: prompt, reply, outcome, model options and timings |
| `~/Library/Caches/Hexpert/provider-options.json` | Cached model and reasoning options for each provider |
| `~/Library/Logs/Hexpert/` | One log per provider, useful when Test fails |

## Release

Run the Release workflow from the Actions tab, or:

```sh
gh workflow run release.yml -f version=0.2.0
```

Leave out the version to release one patch past the last one. The workflow tests main, builds the app, signs it with the Developer ID certificate, notarizes the disk image and publishes it as a GitHub release `vX.Y.Z`. The secrets it needs are listed at the top of `.github/workflows/release.yml`.

`scripts/release 0.2.0` builds the same disk image locally, signed ad hoc, and publishes nothing.

## Development

```sh
swift build
swift test
swift scripts/make-icon.swift   # regenerates Support/AppIcon.icns
```
