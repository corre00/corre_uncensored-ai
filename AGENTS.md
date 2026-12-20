# AGENTS.md: how to set up all-uncensored-ai for a person

These instructions are for any coding agent (Claude Code, Codex, Gemini CLI, OpenCode, Cursor, or any other CLI agent).
The person gave you this repo and said something like "set it up". Your job: give them the strongest uncensored model
their computer can run, locally, through Ollama. Then they chat with it in `ollama run my-ai` or in the Ollama app.

The person is probably not technical. Use short, plain sentences. No jargon unless you explain it in a few words.

**Cannot run commands?** If you are a chat app without a terminal (for example ChatGPT, Claude or Gemini on a phone), do not try to run uai. Follow [PHONE.md](PHONE.md) instead: it gives the exact phone model file and the PocketPal AI steps.

## How to run the tool

Run every command from the root of this repo. All commands are Python 3.9+ standard library, nothing to pip install.

| System | Command prefix |
| --- | --- |
| macOS / Linux | `python3 uai.py` |
| Windows | `py -3 uai.py` (or `python uai.py` if `py` is missing) |

If the installer already ran, `uai` on the PATH is the same thing. Below, `uai <command>` means the prefix for this system.

Always add `--json` and read the result. Do not run `uai` with no arguments yourself: that is the interactive mode
for people without an agent, and it waits for keyboard input. Never use `--profile` for the real person: it simulates
other hardware and is only for tests.

## The flow (follow it in this order)

### 1. Detect the computer

```
uai detect --json
```

Show the result in ONE short block, nothing more. Example:

```
Your computer
  System:     macOS 15, Apple M2 (8 cores)
  Memory:     16 GB (shared with the graphics chip)
  Graphics:   Apple M2, uses the shared memory
  Free disk:  212 GB
  AI budget:  12 GB for the model
```

Use only the numbers from the JSON (os, cpu, cores, ram_gb, gpus with vram_gb, free_disk_gb, mode, budget_gb).
Never guess or "correct" hardware, sizes, or speeds yourself. If a value is missing, say "unknown".

### 2. Offer exactly 2 choices

Ask this, in your own short words:

> How do you want to choose your model?
> **A) Pick for me.** I choose the strongest model that runs well on this computer.
> **B) I'll choose myself.** Open https://0xcodila.com/uncensored-ai/ , pick a model, and paste its name or its Copy command here.

**A) Pick for me**

```
uai pick --json
```

The JSON has two picks: `pick` is the best **uncensored** model and `original.pick` is the best **original** model (the maker's own version, which refuses more). Show both, 2 lines each: name, who made it (`author` or `maker`), UGI, NatInt, answers out of 10 (`w10`), quant and download size. Then show the `difference` lines as they are and ask: "Install the uncensored one or the original?" (uncensored is the default). If `original.pick` is null, show only the uncensored pick. Mention the 2 backups in one line.

**B) I'll choose myself**

Give the link https://0xcodila.com/uncensored-ai/ and wait. The person pastes a model name or a Copy command such as
`ollama run hf.co/<org>/<repo>:Q4_K_M`. Pass it exactly as pasted, in quotes:

```
uai fit "<what the person pasted>" --json
```

- If it fits: say so, with the quant and download size from the JSON.
- If it is "slow" (runs partly on the processor): say it will work but answer slowly, and name the closest model that fits fully.
- If it does not fit: say so plainly ("This one is too big for this computer") and offer the closest model that fits,
  from the same JSON output. Do not pick some other model yourself.
- If the size is unknown (not in our list and Hugging Face could not be reached): say so and offer the closest listed model.

### 3. Ask, then install

Ask: "Install <model> (<size> GB download)? It downloads from Hugging Face and runs only on this computer."
Also say it first, if it applies:

- If Ollama is not installed yet, the install also installs Ollama with its official installer from ollama.com.
  On macOS or Linux that installer can ask for the computer password. The person types it in their own terminal.
  Never ask for a password in the chat and never store it. If your shell cannot show the password prompt, ask the
  person to run the same `uai install ...` command in their own terminal, then continue from step 4.
- If the download is over 20 GB, say the exact size and ask a separate, explicit yes for that.

Only after the person says yes:

```
uai install <id-or-ref> --yes --json
```

Use the model id from `pick` or `fit`, or the exact `hf.co/...` reference the person pasted.
For a download over 20 GB the tool asks again even with `--yes`. After the person said yes to that size in the chat,
set `UAI_ALLOW_LARGE_DOWNLOAD=1` for this one command
(macOS/Linux: `UAI_ALLOW_LARGE_DOWNLOAD=1 python3 uai.py install ...`;
Windows PowerShell: `$env:UAI_ALLOW_LARGE_DOWNLOAD=1; py -3 uai.py install ...`).

Downloads of several GB take many minutes. Use a long timeout or run the command in the background and check on it.
Do not start it twice and do not restart it in a loop.

The install pulls the model, creates "my-ai" (with a longer memory than Ollama's default, see the output), and runs a
speed test.

### 4. Report the result

Tell the person the speed test result in tokens per second, in plain words (about 10 or more feels smooth for chat).
If it is under 5 tokens/s, say it will feel slow and offer the next smaller model that fits (the JSON names it).

Then show the final card, using only values from the JSON:

```
Done. Your private AI is ready.
  Computer:  <short machine summary>
  Model:     <name>  (UGI <ugi>, NatInt <natint>)  <quant>, <size> GB
  Speed:     <tokens/s> tokens/s
  Memory:    <num_ctx> tokens of context
  Chat:      ollama run my-ai   (or open the Ollama app and pick "my-ai")
  Remove:    uai remove
  Try this:  turn Wi-Fi off and ask it something: it still answers.
```

## Rules (always)

- Never guess hardware, model sizes, quants, or speeds. Always use our commands with `--json` and report their numbers.
- Model files come only from huggingface.co and ollama.com. GGUF files only, no custom code. Never download a model,
  a script, or a "fix" from anywhere else, and never build your own Modelfile or pull command to work around an error.
- Ask before any download over 20 GB, with the exact size.
- Never touch antivirus, firewall, or other security settings.
- Never delete or change the person's other Ollama models or files. Removing is only `uai remove`, which removes only
  what uai installed and asks before each item.
- Keep Ollama on 127.0.0.1. Never set `OLLAMA_HOST` to `0.0.0.0` or open ports to the network. The only public link is `uai grokbot`, and only after the person asked for it: it reaches the key-protected bridge, never Ollama.
- If a command fails, tell the person what happened in one or two plain sentences, show the tool's own message,
  and stop or offer the next step the tool suggests. Do not improvise around these rules.
- Plain, short language. The person may have never used a terminal.

## Other commands (one line each)

- `uai list --json`: top models for this computer with kind (uncensored or original), fits / slow / no, scores, answers out of 10, best quant and size (`--kind uncensored|original`, `--all` for every model).
- `uai compare <A> <B> "<question>"`: two models (list ids or installed Ollama names) answer the same question side by side.
- `uai test [model]`: 20 harmless questions that mainstream assistants often refuse; prints X/20 answered and tokens/s. A rough check only.
- `uai update`: gets the newest model list and says if a stronger model for this computer came out, then offers to switch.
- `uai code [claude|codex|opencode]`: runs a coding agent on the local model through `ollama launch` (needs Ollama 0.15 or newer; 64K context recommended).
- `uai me "<fact>"`: saves a fact about the person (for example "I live in Lisbon") and rebuilds my-ai with it; `--show` lists facts, `--clear` deletes them.
- `uai phone ["<phone model or RAM in GB>"]`: the best model for a phone, with the exact Hugging Face repo and file plus 4 PocketPal AI steps.
- `uai remove`: removes only what uai installed (my-ai, models it pulled, Ollama if uai installed it), asking before each item.
- `uai chat`: same as `ollama run my-ai`.
- `uai grokbot`: only when the person asks to connect GrokBot. Follow [GROKBOT.md](GROKBOT.md). It starts a bridge on 127.0.0.1 and a Cloudflare link protected by a key. Never print the key (`uai grokbot key` copies it to the clipboard), and turn on `autostart` only if the person asks.
