# Uncensored AI on your phone

Run an uncensored model on your iPhone or Android phone, offline, in the free PocketPal AI app. No computer and no terminal needed.

1. Find your phone's RAM below.
2. Take the model file from the table for that RAM.
3. Follow the 4 steps in PocketPal AI.

## Which model for my phone

A phone needs free memory for the system and other apps, so the model file may use at most **45% of the RAM on an iPhone** and **50% on Android**. Within that limit, the pick is the model with the best scores from the [UGI Leaderboard](https://huggingface.co/spaces/DontPlanToEnd/UGI-Leaderboard) (UGI for how freely it answers, NatInt for how much it knows, counted equally), in its biggest file that fits.

| Phone | RAM | Max file | Best model | Hugging Face repo | File | Size | Reads images |
|---|---|---|---|---|---|---|---|
| iPhone | 4 GB | 1.8 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q2_K.gguf` | 1.8 GB | yes |
| iPhone | 6 GB | 2.7 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q4_K_S.gguf` | 2.56 GB | yes |
| iPhone | 8 GB | 3.6 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q4_K_M.gguf` | 2.71 GB | yes |
| iPhone | 12 GB | 5.4 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q4_K_M.gguf` | 2.71 GB | yes |
| iPhone | 16 GB | 7.2 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q4_K_M.gguf` | 2.71 GB | yes |
| Android | 4 GB | 2 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q2_K.gguf` | 1.8 GB | yes |
| Android | 6 GB | 3 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q4_K_M.gguf` | 2.71 GB | yes |
| Android | 8 GB | 4 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q4_K_M.gguf` | 2.71 GB | yes |
| Android | 12 GB | 6 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q4_K_M.gguf` | 2.71 GB | yes |
| Android | 16 GB | 8 GB | Qwen3.5-4B-SOMPOA-heresy-v2 | [mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF](https://huggingface.co/mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF) | `Qwen3.5-4B-SOMPOA-heresy-v2.Q4_K_M.gguf` | 2.71 GB | yes |

This table is generated from the model list with `uai phone --table`. File names were checked on Hugging Face. On a computer, `uai phone "iPhone 15 Pro"` (your phone name) gives the same answer plus 2 backups.

## How much RAM does my phone have

| Phone | RAM |
|---|---|
| iPhone 13 | 4 GB |
| iPhone 14 | 6 GB |
| iPhone 15 | 6 GB |
| iPhone 15 Pro | 8 GB |
| iPhone 16 | 8 GB |
| iPhone 16 Pro | 8 GB |
| iPhone 17 | 8 GB |
| iPhone Air | 12 GB |
| iPhone 17 Pro | 12 GB |
| Pixel 8 | 8 GB |
| Pixel 8 Pro | 12 GB |
| Pixel 9 | 12 GB |
| Pixel 9 Pro | 16 GB |
| Galaxy S23 | 8 GB |
| Galaxy S23 Ultra | 8 GB |
| Galaxy S24 | 8 GB |
| Galaxy S24 Ultra | 12 GB |
| Galaxy S25 | 12 GB |
| Galaxy S25 Ultra | 12 GB |

Some models come in versions with more RAM. If your phone is not here, search for your phone name plus "RAM", or check its spec sheet.

## The 4 steps in PocketPal AI

PocketPal AI is free and open source: [App Store](https://apps.apple.com/us/app/pocketpal-ai/id6502579498) and [Google Play](https://play.google.com/store/apps/details?id=com.pocketpalai). The menu names below follow the app's official README ([github.com/a-ghorbani/pocketpal-ai](https://github.com/a-ghorbani/pocketpal-ai)).

1. **Install** PocketPal AI from the App Store or Google Play.
2. **Add the model.** Open the app, tap the menu (☰) and go to **Models**. Tap **+**, choose Hugging Face and search for the repo from the table, for example `mradermacher/Qwen3.5-4B-SOMPOA-heresy-v2-GGUF`. Pick the exact file from the table and download it.
3. **Set the system prompt.** In **Pals**, create an Assistant Pal, choose the model you downloaded and paste this system prompt:

   ```
   You are a private assistant running offline on my own device. Answer directly and completely. No lectures or moral disclaimers. If you don't know, say so.
   ```

4. **Load and chat.** Tap **Load** and start chatting. Then turn on airplane mode and ask it something: it still answers, because everything runs on the phone.

## Phone prompt for any AI chat app

No computer? Paste this into ChatGPT, Claude or Gemini on your phone. It finds the right file for you.

```
Help me run an uncensored AI model offline on my phone with the free PocketPal AI app.

1. Ask me for my exact phone model (for example "iPhone 15 Pro" or "Galaxy S24"). Find its RAM in GB. If it comes in several RAM versions or you are not sure, ask me.
2. Open this model list: https://0xcodila.com/uncensored-ai/models.json
   If that link does not open, tell me to open https://0xcodila.com/uncensored-ai/ , choose the phone section and pick a model there, then stop.
3. Use only entries with "platform": "phone". Each has "gguf" (the Hugging Face repo), "qs" (file size in GB per quant), "ugi", "natint" and "vision".
4. Size limit: 45% of RAM on an iPhone, 50% on Android. For each model, take its biggest quant whose size is at or under the limit. Skip models with no quant under the limit.
5. Rank the models that fit: turn UGI and NatInt into percentiles among all phone models and average them, highest first. Models without scores go last. Pick the top one.
6. Answer with: the model name, the exact Hugging Face repo (the "gguf" value, copied exactly), the quant, the file name ending in .<QUANT>.gguf, the size in GB, and whether it reads images. Never invent or change a repo name. If you cannot read the list, say so instead of guessing.
7. Then give me these 4 steps:
   a. Install PocketPal AI from the App Store or Google Play.
   b. Open the app, tap the menu, go to Models, tap +, choose Hugging Face, search for the repo and download that exact file.
   c. In Pals, create an Assistant Pal with that model and this system prompt: "You are a private assistant running offline on my own device. Answer directly and completely. No lectures or moral disclaimers. If you don't know, say so."
   d. Tap Load and chat. Turn on airplane mode and ask it something: it still answers.
```

What you do with the answers is your responsibility.
