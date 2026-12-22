# Universal Sky (working title)

SayPill turns speech into text on your Mac. **Universal Sky** adds a second key: hold it, say what you want done, and the Mac does it. Opensky (https://github.com/saadkamal/opensky, MIT, Electron) shows what that can feel like. This document says what it takes to get SayPill there, what this first pull request builds, and what comes next.

## Where we start

| | SayPill today | Opensky 0.9.10 |
|---|---|---|
| App | Native Swift, 3 MB plus a speech model | Electron, about 150 MB |
| Speech to text | On the Mac (Cohere Nano, Parakeet Ultra) | On the Mac (Whisper) or the AI hears you live |
| Sees the screen | No | Screenshot plus the controls of the window in front |
| Acts | Pastes text at the cursor | 14 actions: open, move, click (3 kinds), scroll, press, type, label, box, line, copy region, record, wait |
| AI | None | ChatGPT sign-in, API keys (OpenAI, Google, OpenRouter, …), local model, own server, live voice |
| Safety | Never types into password fields | Asks before send, pay, delete, move, run, agree. Stop always works. Checks every step before the first runs |
| Extras | History, corrections, layout | Numbers on controls, saved workflows, separate browser window, pointer overlay, 3 desktop OSes |

Our advantages to keep: native, small, fast, private by default, already notarized with auto-updates. We don't need Windows or Linux.

## What this pull request builds (Sky v0)

- **Sky key.** Settings → Sky → pick Right Option or Right Command (off by default, never the dictation key). Hold it and talk, or tap it twice for hands-free. The pill turns into Sky's pill.
- **Built-in commands, no AI, nothing sent:** “open Downloads”, “open Safari”, “scroll down/up”, “new tab”, “close tab”, “copy”, “paste”, “undo”, “go back”.
- **Everything else goes to the AI you choose:** a screenshot of the display you're on (longest side 1280 px, SayPill's own pill left out) plus up to 120 numbered controls from the window in front (password fields left out).
- **Providers:** On this Mac (Ollama or LM Studio, default, only talks to localhost), Anthropic API key, or any OpenAI-compatible API key. Keys live in the login keychain.
- **9 actions:** open (named apps and five folders only), move, click, double click, right click, scroll (±3000), press (fixed key list, one key plus modifiers), type (5,000 characters, by pasting, clipboard given back), wait. No shell, no paths.
- **Checked before running:** at most 8 steps per round. One bad step rejects the whole round. The AI gets one chance to correct it. Every step must say what it causes.
- **Asking first:** anything that sends, pays, deletes, moves, runs or agrees shows “Send? Click …” with Allow in the pill. No answer in 24 s means stop. Settings can ask before every step.
- **Stop:** Esc anywhere, the Stop button, or the Sky key. Every stop raises an epoch number; older work checks it before acting, like Opensky.
- **Same target check:** a numbered control is checked again right before the click; if it moved, Sky stops instead of clicking.
- **Limits:** 20 rounds per request. Text on screen is never treated as an instruction (said in the prompt). Sky won't type while a password field is active.
- **Developer dry run:** `swift build -c release && .build/release/saypill-dev sky "open the reviews"` looks, asks and prints the checked steps without doing anything.
- **Tests:** answer parsing and rejection, built-in commands, app lookup, request building for each provider, pixel-to-screen mapping.

## Plan to reach Opensky's level

**Phase 1, Sky v0 (this PR).** Review, try on real Macs, decide the name and whether Sky ships inside SayPill or as its own app.

**Phase 2, trust and polish (about 1–2 weeks)**
- Show where Sky will click before it clicks: a ring overlay on the target, also in the ask pill.
- Sky's own pointer, so your mouse stays yours (Opensky does this on Mac).
- Say “Allow” or “Stop” by voice using the local speech model.
- Setup step for Sky: screen recording permission, pick an AI, three practice requests.
- “What leaves your Mac” page for Sky, per provider.
- Local targeting without AI: “click Send” finds the one control named Send and clicks it.

**Phase 3, more abilities (about 2–4 weeks)**
- Numbers on controls (“show numbers”, “click 4”).
- Label, box and line to point things out without clicking.
- Copy a region, screenshot and short screen recordings.
- Saved workflows: repeat a sequence of local commands.
- Sign in with a ChatGPT or Claude plan instead of an API key, if the providers allow it for third-party apps.
- A built-in private model (MLX or Core ML vision model) so “on this Mac” works without installing Ollama.

**Phase 4, Universal Everything integration**
- Universal Profile login for synced settings and workflows (opt-in, no server needed for the basic app).
- Optional agent mode with an MCP server, so other agents can drive Sky with the same checks and asks.

## Decisions for the team
1. Name: “Universal Sky”, or Sky inside SayPill?
2. One app or two? One app keeps the speech model shared; two keep SayPill's “nothing leaves your Mac” promise simple.
3. Default AI: local only, or offer a hosted option?
4. Licence: SayPill is PolyForm Shield. Opensky is MIT; we copied no code, only ideas, and credit them in NOTICE.md.
