# <a href="https://github.com/mdrzn/macos-computer-use-mcp/releases"><img align="right" height="20" src="https://shieldcn.dev/github/downloads-all/mdrzn/macos-computer-use-mcp.svg?split=true&amp;label=downloads" alt="Release downloads"></a> <a href="README.it.md" title="Italiano"><img align="right" width="22" height="22" src="https://github.githubassets.com/images/icons/emoji/unicode/1f1ee-1f1f9.png?v8" alt="IT"></a><a href="README.md" title="English"><img align="right" width="22" height="22" src="https://github.githubassets.com/images/icons/emoji/unicode/1f1ec-1f1e7.png?v8" alt="EN"></a>&nbsp; macOS Computer Use MCP

A Swift MCP server for Codex, Claude Code and other stdio clients. Capture a single Mac window, find text, inspect accessible controls and preview actions before enabling real input.

**0.3.0 · Experimental**  |  [Windows version](https://github.com/mdrzn/windows-computer-use-mcp)  |  [Remote setup](remote/README.md)  |  [AGPL-3.0-only](LICENSE)

![Illustration of a test locating Salva documento at x 163 and y 100](docs/mac-use.svg)

## Quick start

Use a recent macOS SDK, Xcode Command Line Tools and a writable checkout. Developed on Apple Silicon. Swift and macOS frameworks handle the core server and menu. Python is optional for models, remote access and integration tests.

```sh
git clone https://github.com/mdrzn/macos-computer-use-mcp.git
cd macos-computer-use-mcp
./build.sh
bin/mac-use --selftest
open bin/MacUseMenu.app
codex mcp add mac-use -- "$PWD/bin/mac-use"
```

For Claude Code use `claude mcp add --transport stdio mac-use -- "$PWD/bin/mac-use"`. Other clients can launch the absolute path to `bin/mac-use` over stdio. The Italian launcher **Attiva Codex.command** also builds, registers and opens the menu.

Run `bin/mac-use --permissions` to request Screen Recording for capture and Accessibility for inspection and input. Check the responsible host in System Settings → Privacy & Security. Restart that host if prompted. Rebuilding the ad hoc signed executables can require new approval. Start a fresh client session and ask it to run `status`.

> Open a blank TextEdit document. Use mac-use to find its window, capture it and preview typing “Hello”. Stay in dry-run and report whether any input was sent.

## Control modes

| Mode | Behavior |
| --- | --- |
| `dry-run` | Default for each connection. Validates actions and previews steps without sending input. Capture, OCR and inference still run. |
| `background` | Targets the app's top visible window. Uses Accessibility for supported controls and text insertion, and process-directed events for other gestures. An app can ignore events or activate itself. There is no automatic switch to drive. |
| `drive` | Uses the shared desktop pointer and keyboard. Requires a foreground target. Local unrestricted clients can request focus. |

For real input, choose **Abilita input** in the MCP menu, then call `set_mode` with the desired mode and capture the window again. The menu grants **all control-capable clients** a 15-minute window. The menu bar shows activity and a solid dot while input is enabled. Pause or disable input to revoke it. After re-enabling, select a mode again. A stopped menu's authorization expires within four seconds.

**Stop** with the menu, **Pausa.command**, or two Esc presses within one second when global key monitoring is available. Check the menu for Input Monitoring permission and reopen it after granting access. Already delivered events can still take effect. Verify the result before retrying any interrupted action.

The server shares your logged-in desktop. It creates no VM or independent desktop. Use trusted clients, close sensitive windows and supervise actions. A local process with write access to the checkout can change the same control files. Keep the checkout private. These controls do not isolate clients running as your user.

## Tools

- **Observe** with `status`, `windows`, `screenshot`, `inspect`, `ocr`, `find` and `wait_for`. Vision reads Italian and English. An optional Homebrew Tesseract fallback handles Vision errors. Status reports the previous call duration in milliseconds.
- **Act** with `set_mode`, `focus`, `move`, `click`, `double_click`, `drag`, `scroll`, `type_text`, `press_keys`, `batch` and `act`. A batch accepts up to 12 steps on one window. Earlier steps can take effect if a later one fails.
- **Locate** with `predict`. Exact labels use OCR. For a click via `act`, the label must match uniquely across two captures. Model predictions can miss the target. Inspect the preview first.
- **Manage** optional local inference with `warmup` and `close`. Each client has its own Dexter worker which exits after five idle minutes.
- **Dictate** with `voice_instruction` from a local control-capable client.

Use the string window ID from `windows`. Coordinates start at the upper left of the last image, with a maximum side of 1568 pixels. A screenshot region is [left, top, width, height] in full image pixels. Subsequent actions use crop-relative coordinates. Recapture after changes. An example `act` request is `{"window":"123","label":"Salva documento","gesture":"click"}`.

## Optional local models

On Apple Silicon, run `./model/install.sh` for [Dexter-1](https://github.com/Steelman-Labs/dexter) or `./voice/install.sh` for [Cohere Transcribe 2 via MLX Audio](https://huggingface.co/mlx-community/cohere-transcribe-2.0-6bit). Installers download dependencies and model weights under .refs. Review the upstream terms before use.

Choose **Registra istruzione** in the menu. Allow microphone access, speak in Italian for up to 15 seconds and review the transcript. Approving makes the text available once to the first eligible local client for 60 seconds. Ask the client to call `voice_instruction`. The tool returns text. Your agent decides what to do with it. Temporary audio is removed after processing. Screenshots, window titles, text and approved transcripts can reach your client's online provider.

## Access and testing

Set `MACUSE_READONLY=1` to expose only observation tools. Set `MACUSE_APPS=com.apple.TextEdit` or a comma-separated bundle ID list to restrict targets. Shortcuts and dialogs can still affect other apps. No network listener starts by default. The optional [private bridge](remote/README.md) uses mutual TLS, explicit app lists and local approval for control connections.

```sh
bin/mac-use --selftest --vision
python3 tests/verify.py
python3 tests/sessions.py
python3 tests/network.py
python3 tests/live.py
```

Network tests use disposable certificates and OpenSSL 3. The live test opens a disposable window and measures eight captures. Add `--model` after installing Dexter. With Accessibility and input enabled, `--background` tests a button press while the fixture stays inactive and `--input` types in the foreground fixture. Run these separately.

To remove the Codex registration, run `codex mcp remove mac-use`, stop any bridge, quit the menu with **Pausa ed esci** and revoke permissions you no longer need.

## Credits

Background control, activity feedback and double-Esc pause were inspired by [Freefall](https://github.com/walidboulanouar/freefall). This project is independently implemented. Optional models and dependencies retain their respective licenses.
