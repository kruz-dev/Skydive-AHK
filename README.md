# Skydive AHK

A floating desktop AI assistant for Windows, written in AutoHotkey v1. It provides a compact command pill, an animated status orb, screen/UI perception, and desktop automation actions.

> **Status:** Experimental personal project. Review the source before running it, especially the automation and PowerShell-related features. This repository intentionally contains no screenshots.

## Features

- Floating draggable orb with idle, thinking, and acting states
- Command pill opened with `Ctrl+Space`
- Optional ChatGPT Web mode through Microsoft Edge, or API mode with a configurable OpenAI-compatible endpoint
- UI Automation tree inspection with OCR fallback
- Optional live visual context in API mode
- Desktop actions such as click, drag, scroll, type, keyboard input, open, focus, and clipboard operations
- Stop control and task-state overlays
- Settings stored locally outside the repository

## Requirements

- Windows 10/11
- AutoHotkey **v1.1.33 or newer** (this is not an AutoHotkey v2 script)
- Microsoft Edge for Web mode
- Internet connection for AI features
- A compatible API key and endpoint only if using API mode

The script uses Windows APIs and built-in components. Some perception features depend on Windows UI Automation and OCR availability.

## Quick start

1. Install AutoHotkey v1.1.33+.
2. Download or clone this repository.
3. Run `Skydive.ahk`.
4. Press `Ctrl+Space` to open the command pill.
5. Use `/settings` to configure the operating mode.

### Operating modes

- **Web mode:** Uses ChatGPT in a hidden Edge window. Sign in to ChatGPT in the Edge session if prompted.
- **API mode:** Configure the API-compatible base URL, model, and API key in Settings. The default endpoint in the script is Groq's OpenAI-compatible API endpoint; change it if using another provider.

The API key is intentionally blank in the published source. Enter it locally through Settings. Do not paste secrets into source code or commit settings files.

## Hotkeys

| Shortcut | Action |
|---|---|
| `Ctrl+Space` | Show/hide the command pill |
| `Ctrl+Shift+Space` | Alternate show/hide command-pill shortcut |
| `Enter` / `Ctrl+Enter` | Send the current command |
| `Shift+Enter` | Insert a new line |
| `F12` | Stop the running task |
| `Esc` twice within 1 second | Stop the task; can also close the pill |
| `Ctrl+Alt+B` | Show/hide the Edge browser window |

## Commands and settings

- Type `/settings` in the command pill to open the settings panel.
- The tray menu also provides API-key setup, browser visibility, stop, session reset, and exit actions.
- Settings are saved under `%TEMP%\SkydiveAHK\settings.ini`.
- Debug output, when generated, is written beside the script. Review logs before sharing them.

## Security and privacy

Skydive can inspect screen/UI content and control desktop applications. Treat it as powerful automation software.

- Run it only on a computer and in applications you are authorized to control.
- Review each action and avoid using it with sensitive accounts or confidential information unless you understand the data flow.
- Web mode sends prompts through the ChatGPT web session. API mode sends prompts and any enabled visual context to the configured API provider.
- Keep API keys private. The repository version has no embedded key; rotate any key that may have been exposed in a source file, chat, commit, or log.
- Do not commit `%TEMP%\SkydiveAHK\settings.ini`, debug logs, browser profiles, or credentials.
- Stop an active task with `F12` if it behaves unexpectedly.

## Troubleshooting

- **Nothing opens:** Confirm AutoHotkey v1 is installed, not v2.
- **Web mode cannot connect:** Ensure Edge is installed and that ChatGPT can be opened in Edge.
- **API mode fails:** Check the endpoint, model name, network connection, and locally entered API key.
- **UI elements are missing:** Some applications expose limited UI Automation information; OCR/vision may help where supported.

## Project structure

```text
.
├── Skydive.ahk
├── README.md
├── LICENSE
├── SECURITY.md
└── .gitignore
```

## Contributing

Bug reports and focused pull requests are welcome. Include your Windows version and AutoHotkey v1 version when reporting an issue. Never attach credentials, private screen captures, or personal data to an issue.

## License

MIT. See [LICENSE](LICENSE).
