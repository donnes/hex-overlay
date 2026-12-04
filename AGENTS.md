# Hexpert

Hexpert is a macOS menu bar app that suggests what to say during a call. It reads the live transcript of the meeting [Hex](https://anoma.ly/hex/) is recording, sends the other side's questions to the user's own AI agents over the Agent Client Protocol (ACP), and shows their answers in a floating panel. It's a native AppKit app with SwiftUI views, built with SwiftPM. It supports macOS 26 or later on Apple silicon only, because Hex is macOS only.

## Non-negotiables

1. **Fast enough to say out loud.** An answer is useful only while the question is still hanging in the air. Every enabled agent is primed when the meeting starts, so a question costs one prompt, not a session start. Agents run in parallel, answers stream into the panel as they arrive, and each card shows its first-words latency (logged as "first words after"). Don't add a step between a detected question and the prompts.
2. **Invisible on the call.** The panel is a non-activating panel, so it never takes focus from the call app, and with Hide from screen sharing on (the default) it sets `sharingType = .none`, which keeps it out of screen shares and recordings where macOS honors that setting. Apple calls it a legacy setting that newer capture APIs may ignore, so don't promise more than that. A change that makes the panel take focus, or drops `sharingType = .none` from a window, is a bug.
3. **The user's accounts and data stay theirs.** Agents run on the user's own subscription logins, and `ShellEnvironment.forAgents()` strips provider API keys so nothing bills an API key. Settings, notes and history stay on this Mac. Updates install only when they're signed by the same Developer ID team (`CodeSignatureVerifier`).

## How we build

Go after big ideas with small, plain systems. Existing complexity isn't a reason to keep it, and impressive architecture isn't a reason to add it. Find the constraint that actually matters and build the least that makes the right behavior obvious. Think before cutting, and keep the scope to what was asked.

Treat these as defaults. When one gets in the way of the task, say which and why, and wait for a yes before working around it.

## Glossary

- **you** means the agent reading this file.
- **user** means the person on the call using Hexpert.
- **agent** means a coding agent that sets Hexpert up through `Hexpert mcp`. Depending on context, that may include you.
- **provider** means an ACP agent that answers questions, like Claude or Codex: an `AgentSpec` in the config, run by `AgentSession`.
- **meeting** means the Hex recording in progress, read through the `hex` CLI and its `transcript.rolling.ndjson`.
- **Them** and **You** are transcript speakers: system audio is everyone else, the microphone is the user.
- **primer** means the first prompt each provider gets when a meeting starts: profile, instructions and knowledge.
- **request** means one question or action (suggest, follow-ups, recap, a typed question) sent to every provider. Each provider's reply to it is an **attempt**.
- **card** means one request and its answers in the overlay. The arrows step through a meeting's cards.
- **preset** means a built-in set of instructions, like Engineering Interview (`InstructionPreset`).
- **knowledge** means the files and folders whose text goes into the primer (`KnowledgeSource`).

## Sharp edges

1. **Killing by pattern.** Never `pkill`, `killall` or kill a PID found by name. The user's installed Hexpert at `/Applications/Hexpert.app` is usually running, with the same name and bundle id `dev.donnes.hexpert`, and it starts their agents. Start your build with `&`, keep `$!`, and stop only that PID.
2. **Writing the live state.** Every build reads and writes the user's real files: `~/.config/hexpert/config.json` (which the running app reloads within seconds), `notes/` beside it, `~/Library/Application Support/Hexpert/history/`, `~/Library/Logs/Hexpert/` and `~/Library/Caches/Hexpert/`. Run dev builds with `CFFIXED_USER_HOME=<scratch folder>`, which moves all of them, and Hex's meetings folder, into that folder. Never add sample files to the real history or edit the real config to test.
3. **Starting a real meeting.** Recording in Hex makes the running Hexpert prime the user's agents on their subscriptions and write the call to History. Ask before recording. To see the overlay with answers, use a fake meeting instead (see Verifying).
4. **Taking the user's screen.** Posting mouse or keyboard events moves the user's real cursor and types into whatever they're using. Drive the app with `cua-driver` instead, and capture a window with `screencapture -l <window id>`, never the full screen, which shows the user's other work. Settings and Set Up Hexpert activate the app and take keyboard focus, so ask before opening them while the user works.
5. **Publishing a release.** `gh workflow run release.yml` signs, notarizes and publishes a version that every signed installed copy offers to install at its next daily update check. Run it only when asked. `scripts/release <version>` builds the same disk image locally, signed ad hoc, and publishes nothing.

## Done means everywhere

A change usually breaks by working where you tried it and nowhere else. Before you call it done, go through this list and say which entries the change touched:

- **Settings and MCP.** A setting the Settings window changes should also be reachable through the `update_settings` tool in `SettingsMCP`, survive a hand edit of `config.json`, and appear in the README's MCP table.
- **Entry points.** The overlay's buttons, the ⌃⌥Space and ⌃⌥O hotkeys, the menu bar menu and the typed question field. A new action needs a decision for each.
- **Providers.** Behavior that touches ACP has to work with Claude and Codex, and degrade for a custom command that offers no config options or never answers.
- **Contracts.** `config.json`, the history JSON Lines and the MCP tools' names and schemas are read by other versions, other tools and other agents. Add fields with defaults; never rename or remove them. `ConfigStoreTests`, `HistoryTests` and `SettingsMCPTests` cover them.
- **Failure paths.** Hex missing, no meeting, a provider that fails to start, isn't signed in, errors mid-answer or gets cut off by a newer question. Each shows on its card or in Settings, not just in a log.
- **Reverse states.** A way in needs a way out and a way to see it: collapse and expand, show and hide, a stopped answer labelled Stopped.
- **Screen sharing.** New windows and panels follow Hide from screen sharing.

## Layout

- `Sources/HexpertCore` has no AppKit or SwiftUI, so it tests without launching the app. It holds the config and its store, transcript parsing and question detection, prompts, the ACP client (`AgentSession`), the `hex` CLI wrapper, knowledge reading, history, the settings MCP server and the updater's checks. New logic goes here.
- `Sources/Hexpert` is the app, isolated to the main actor by default. `Coordinator` runs a meeting and its providers, `OverlayPanel` and `OverlayView` are the floating panel, and the Settings, Setup and History views sit beside them. `Updater/` downloads and installs releases. Keep views thin; they call the coordinator.
- `Tests/HexpertCoreTests` tests the core only.
- `Support/` holds the bundle's `Info.plist`, the icon `scripts/make-icon.swift` writes and the provider and status icons. `assets/` and `public/` hold the README's logo and screenshot.
- `scripts/` builds the app bundle, the release disk image and the release notes.

## Running

- `scripts/build-app.sh debug` builds `build/Hexpert.app`. Omit `debug` for a release build.
- Start it isolated and keep the PID: `CFFIXED_USER_HOME=<scratch>/home build/Hexpert.app/Contents/MacOS/Hexpert &`. Write `<scratch>/home/.config/hexpert/config.json` first with `"setupComplete": true`, a `hexPath` to an executable fake `hex`, and `"agents": []`. Without the first two, Set Up Hexpert opens and takes focus; without the last, the default Claude and Codex start on the user's real logins. Use fake providers when you need answers.
- With the installed app running, the ⌃⌥Space and ⌃⌥O hotkeys belong to it. Trigger a dev build through its transcript or `cua-driver`, not the hotkeys.
- `build/Hexpert.app/Contents/MacOS/Hexpert mcp` runs the settings MCP server on stdio. It edits the same config, so give it the same `CFFIXED_USER_HOME`.
- Logs: `/usr/bin/log stream --level info --predicate 'subsystem == "dev.donnes.hexpert"'`, plus one file per provider in `Library/Logs/Hexpert/` under the home it runs with. Use the full path: zsh has a `log` builtin.
- Stop what you started, by its PID. Agent processes exit with the app.

## Verifying

- CI runs only inside the manual release workflow, so run what it runs before you push: `swift build --build-tests -Xswiftc -warnings-as-errors` and `swift test -Xswiftc -warnings-as-errors`. While iterating, `swift test --filter <Suite>`.
- Test behavior that can break: question detection, transcript parsing, config and history decoding, prompts, ACP handling, MCP tools and update checks. Skip tests for views, layout, copy and wiring.
- Extend an existing test before adding one. A bug fix's test must fail before the fix, for the reason the bug describes. No sleeps, polling or wall-clock assertions; tests write to a temporary folder, never the user's.
- To see the overlay with answers, fake the meeting inside the scratch home: set `hexPath` to a script that answers `meetings list --json` with one meeting whose `in_progress` is true, point each provider's `command` at a small script that speaks ACP over stdio (answer `initialize`, `session/new` and `session/prompt`, streaming `agent_message_chunk` updates), and append `system` lines to `<home>/Library/Application Support/hex/meetings/<id>/transcript.rolling.ndjson`. Set `hideFromSharing` to false in that config, or the window capture comes back empty.
- Drive the running build with `cua-driver` and check results through its accessibility tree. Visual changes get a before and after `screencapture -l <window id>` of the panel or window.
- After changing the icon drawing, run `swift scripts/make-icon.swift` and commit `Support/AppIcon.icns` and `assets/hexpert-1024.png` together.

## Conventions

- Complexity belongs at the boundary: ACP quirks in `AgentSession`, Hex's CLI and files in `Hex`, AppKit window behavior in `OverlayPanel`. The coordinator and views stay simple.
- MCP tools decode their arguments, change the config through `ConfigStore`, and reply in a short line.
- Prefer inferred types. No force unwraps or `try!` on user, disk or agent input.
- Default to no comment. Write one for a constraint, an external quirk or an invariant the code can't show, in a line or two.
- A user-facing message says what happened in a short sentence, like "The agent stopped before finishing." Pass an agent's own error text through instead of hiding it.

## Commits and pull requests

- Work lands on `main`. The ruleset asks for pull requests, and the user pushes directly as an admin. Push only when asked, and open a PR only when asked.
- Conventional commit subjects in plain language, like `fix: keep the overlay bar still when answers expand or collapse`. `scripts/release-notes` builds the notes from `feat` and `fix` subjects.
- A PR body states the problem, then the fix, then how it was verified. UI changes need before and after images; motion needs a short video. Never commit evidence.
- One request is one commit or PR.

## Documentation

Most changes need no documentation. Agents can read the code. The README is the user's manual: update its settings, shortcuts, MCP tools and file tables in the same change as the behavior. Add a doc only for a decision that spans components and that the code can't show. Keep plans, research notes and scratch files out of the repo.
