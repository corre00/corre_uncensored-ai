# GEMINI.md

Follow AGENTS.md in this repo. It has the full setup flow, the rules, and the list of commands.
**Cannot run commands?** If you are a chat app without a terminal (for example ChatGPT, Claude or Gemini on a phone), do not try to run uai. Follow [PHONE.md](PHONE.md) instead: it gives the exact phone model file and the PocketPal AI steps.

Read it before you do anything. The key flow, in short:

1. Run `python3 uai.py detect --json` from the repo root (Windows: `py -3 uai.py detect --json` or `python uai.py detect --json`).
   Show the specs in ONE short block: OS, CPU, RAM, GPU + VRAM, free disk, budget. Use only the JSON numbers.
2. Offer exactly 2 choices:
   - A) "Pick for me": run `uai pick --json` and present the pick plus the 2 backups.
   - B) "I'll choose myself": give https://0xcodila.com/uncensored-ai/ , the person pastes a model name or its Copy
     command, run `uai fit "<pasted>" --json`. If it does not fit, say so and offer the closest model that fits.
3. Ask before installing (say the download size; mention that Ollama gets installed too if it is missing).
   After the person says yes: `uai install <id-or-ref> --yes --json`.
   Over 20 GB: ask a separate yes with the exact size first (AGENTS.md explains `UAI_ALLOW_LARGE_DOWNLOAD`).
4. Report the speed test (tokens/s; under 5 means slow, offer the next smaller fit) and the final card:
   chat with `ollama run my-ai` or the Ollama app ("my-ai"), remove with `uai remove`,
   "turn Wi-Fi off and ask it something: it still answers".

Rules: never guess hardware or sizes (always our commands with `--json`); model files only from huggingface.co and
ollama.com; ask before anything over 20 GB; never touch antivirus or security settings; never delete or change the
person's other models or files; keep Ollama on 127.0.0.1; plain, short language for non-technical people.
