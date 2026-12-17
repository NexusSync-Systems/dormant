# Release notes

English notes for each release. The Czech ones are in CHANGELOG.md. `app/appcast.py`
puts both into appcast.xml, and Sparkle shows the one matching the user's language.

## 1.7.0

- **Open source.** Dormant is now open source under the MIT license:
  https://github.com/NexusSync-Systems/dormant

- **A note for AI assistants.** A sleeping project's folder now also has `AGENTS.md` and
  `CLAUDE.md`, so a coding agent (Claude Code, Codex…) that opens it knows right away that the
  project is asleep, should not change anything there, and how to wake it.
- **How much space Dormant freed.** The menu header shows “8.4 GB freed”: the size of sleeping
  projects before they went to sleep, minus what the quarantine still holds.

## 1.6.0

- **AI summaries in the app.** The AI tab in Settings (turn on, Ollama status, model, Obsidian,
  try it out) and Summary (AI) in a project's menu are no longer locked. The “where I left off”
  note is written locally through Ollama; your code never leaves the Mac.
- **Recommended models and memory warnings.** Dormant shows each model's size and recommends
  models for your Mac's memory (up to 12 GB: gemma3:4b or llama3.2:3b; up to 24 GB: gemma3:4b
  or qwen2.5:7b; more: gemma3:12b or qwen2.5:14b). It warns about a model larger than half
  of the memory (the Mac starts swapping and loading takes minutes) and explains what happens
  during a summary on a Mac with less memory.
- “Automatic” picks an installed recommended model, otherwise the first one that fits in memory.
  Embedding models are skipped even without “embed” in their name.
- **Summaries are actually written now.** Small models could keep writing until the time ran
  out, so projects went to sleep without a summary. Summaries now have a length limit
  (`AI_MAX_TOKENS`, default 400) and Dormant waits up to 300 s (loading a model on an 8 GB Mac
  can take two minutes).
- Summaries don't invent unfinished work: it comes only from TASKS.md, TODO.md and what
  CLAUDE.md explicitly calls unfinished. Greetings, cut-off endings and empty headings are
  removed, and each part has at most 5 bullets.
- If a summary fails while a project goes to sleep, the reason is in `~/.dormant/dormant.log`.
- Fix: the Settings, Projects and Summary window titles stayed in Czech in the English app.

## 1.5.1

- **Open at login can be turned on again.** On some Macs the switch in Settings → General was
  locked with a warning that Dormant is probably not in Applications, even though it was. macOS reports this for an app that simply hasn't been registered
  yet; Dormant now treats it as off, so the switch works. If turning it on fails, you see the
  system's actual error.

## 1.5.0

- **English version.** The app and the `dormant` command speak English or Czech, following
  the first of your Mac's preferred languages that Dormant supports (English otherwise). To
  change the app's language, go to System Settings → General → Language & Region → Applications.
  The command follows the app, or `UI_LANGUAGE` in the config and `DORMANT_LANG`.
- Windows, the menu, notifications, help tags and VoiceOver labels are in English, and so are
  the reasons a project can't sleep, errors, the command's help, the scheduler report and
  `install.sh`, with English plurals, dates and sizes. The placeholder in a sleeping folder
  (DORMANT.md) is always in both languages.
- Blocker codes and the fields of `stav --json` don't change; `settings` gains `language`
  and `languageSetting`.
- The **Wake** button no longer gets squeezed in the row of a sleeping project.
- The `spanek` command and the `~/.spanek` link from version 1.1 are gone. The `~/.spanek`
  link stays only while version 1.1 is still installed, so its scheduler doesn't create an
  empty folder.
