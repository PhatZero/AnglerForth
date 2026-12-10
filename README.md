# AnglerForth

Standalone easy fishing for WoW: Forever (interface 16001). No SKTools code or external dependencies.

## Install and use
Extract the AnglerForth folder into Interface/AddOns and restart WoW. Learn Fishing, equip a pole, and open /anglerforth or Esc > Options > AddOns > AnglerForth. Choose a key, press it to cast, and press again when the bobber splashes. Each cast and reel requires user input. Auto-loot is optional. Disable conflicting easy-fishing addons.

## 0.3.0-alpha
- Grouped Fishing controls, Fishing audio, Display and minimap.
- Fishing sound-effects volume and optional master-volume override, 0–100%.
- Volume settings apply during casts and restore afterward. These are game-wide channels, not an isolated splash sound.
- Native addon options, movable minimap icon, and optional background audio.
- Left-click icon for options, right-click to toggle, drag to move.
- Existing settings preserved.

## Commands
/anglerforth or /afish; on, off, bind, clear, status, log, resetlog, minimap. Session counts reflect loot-window observations, not confirmed bag receipts.

## Release process
Local QA first. Pushes to main produce a testable ZIP artifact. A manually approved release run can publish to GitHub and, when configured and explicitly selected, CurseForge. No CurseForge uploads on ordinary pushes. WoW: Forever only until additional client support is tested.
