# Connect GrokBot to your own uncensored AI

GrokBot sends a task to the model on your computer (`my-ai`) through a private link with a key, and gets the answer back. Your own model writes the answer, with no refusals and no usage limits.

You need:

- uai set up first, so `my-ai` exists (see the [README](README.md#install)).
- Your computer on and awake while GrokBot uses it.

## One paste into GrokBot

In the GrokBot desktop app, turn on Execution on this computer (Settings, Computer, Your computer) and leave it on Ask every time. Then paste:

```
Connect my local AI to you. Use only the commands of github.com/corre00/corre-uncensored-ai.
1. Check that uai works on this computer (uai --version). If it does not, install it with the one-line command from that repo's README, then run uai --yes --json to set up my model. Ask me before any download.
2. Run uai grokbot --json. It starts a private link to my model, protected by a key. Tell me the address.
3. Run uai grokbot key. It copies the key to my clipboard without printing it. Show me your secret field LOCAL_AI_TOKEN so I can paste it there.
4. Run uai grokbot skill and save its text as a skill named ask-local-ai.
5. Test the skill with "Say OK in one word" and stats true. Tell me the answer and the speed.
6. Run uai grokbot doctor and tell me whether all 4 checks pass.
Never print the key. If an approval or a safety check blocks a step, do not work around it: tell me the exact command to run myself.
```

## By hand

```
uai grokbot            # start: key, inbox folder, bridge and link; shows the address
uai grokbot key        # copies the key to your clipboard (never printed)
uai grokbot skill      # the ask-local-ai skill text for GrokBot, with the current address
uai grokbot doctor     # checks the link from outside
uai grokbot status     # running or not, and the address
uai grokbot stop       # turns the bridge and the link off
uai grokbot autostart on    # start it when you log in (off turns it off)
```

Put the key into GrokBot's secret field `LOCAL_AI_TOKEN` and save the skill text as a skill named `ask-local-ai`.

## Files from your computer

`uai grokbot` makes a folder called **Uncensored Brain** on your Desktop. Put a file there and ask GrokBot to use it, for example "ask my local AI to summarize notes.md from the inbox". Only `.txt`, `.md`, `.csv`, `.json`, `.log` and `.html` files are read, up to 60,000 characters each. The bridge says so when it cuts a file.

## What doctor checks

1. A question with the key gets an answer, with the speed.
2. A question without the key is refused (401).
3. A 40,000-character file in the inbox is read and the model finds a code word in the middle of it.
4. A file name that tries to leave the inbox (`../key.txt`) is refused.

## How it works

| Part | What it does |
|---|---|
| Bridge | A small web server in Python's standard library, on 127.0.0.1 only. `POST /ask` with `Authorization: Bearer <key>`. Every other path is 404. |
| Model call | Ollama `/api/chat` with a short "do exactly the task, be brief" system message, thinking off, up to 1,500 answer tokens, and the model kept loaded. The context is the one `my-ai` already has. |
| Time limit | Cloudflare closes a request at 100 seconds, so the bridge returns the answer so far at 85 seconds and says it stopped. |
| One at a time | A second request waits up to 20 seconds, then gets "busy, retry". |
| Link | A Cloudflare quick tunnel through `cloudflared`; if missing, uai asks before downloading the official GitHub release and verifies its SHA-256 digest before saving it. |
| Always on | The bridge and the link run in the background and keep running after the command or GrokBot's session ends. `autostart on` adds a login item: the Startup folder on Windows, a LaunchAgent on macOS, a systemd user service on Linux. |
| Files | Everything lives in `~/.uncensored-ai/grokbot`: `key.txt`, `run.json`, `new-url.txt`, logs. |

## Safety

- Ollama itself stays on 127.0.0.1. The link reaches only the bridge.
- Every request needs the key: 43 random characters in `key.txt`, readable only by you. It is never printed or logged. For a new key, run `uai grokbot stop`, delete `key.txt` and start again.
- The bridge only returns text from your model. It never runs commands, and it reads files only from the inbox folder.
- The usage log (`savings.log`) keeps the time and token counts of each answer, never your questions or answers.
- Anyone with both the address and the key can use your model while the link is on. Keep the key secret. `uai grokbot stop` turns everything off.
- A quick tunnel has no uptime guarantee and gets a new address each time it starts. After a restart, `uai grokbot` copies a "New URL" line to your clipboard: paste it into GrokBot so it updates the skill. For an address that never changes, set up a named Cloudflare tunnel on your own domain.
