<img src="assets/Lightbulb_on.png" width="64" height="64" alt="LightSwitch">

# LightSwitch

A World of Warcraft Forever addon that toggles a custom **Contrast**, **Brightness**, and **Gamma** preset via a minimap button or slash commands. It is designed for dark environments, playing at night, or anytime you want to quickly brighten or dim the game without manually readjusting your video sliders every time.

> **Note:** It is normal for the game's interface (UI) to brighten or dim along with the world. This is a limitation of how the game applies Contrast, Brightness, and Gamma settings.

## Features

- **Quick toggle:** Switch between your normal video settings and your custom LightSwitch preset with one click or a slash command (defaults: Contrast `83%`, Brightness `63%`, Gamma `1.1`).
- **Automatic backup and restore:** Saves your current video settings before turning on and restores them when turned off. If you manually change Contrast, Brightness, or Gamma in-game while LightSwitch is active, it detects the change and turns itself off without overwriting your adjustment.
- **Minimap button:** Shows ON/OFF lightbulb icons with switch sound effects.
  - **Left-click:** Toggle LightSwitch ON/OFF
  - **Right-click:** Open or close the quick settings popup
- **Built-in Blizzard Options:** Available under **Escape > Options > AddOns > LightSwitch** with support for mouse, keyboard, and controller navigation.

## Slash Commands

- `/light` or `/lightswitch`: Toggle LightSwitch ON/OFF
- `/light settings`: Open the quick settings popup
- `/light options` (or `/light config`): Open **Options > AddOns > LightSwitch**

## Packaging and Libraries

Third-party libraries (`LibStub`, `CallbackHandler-1.0`, `LibDataBroker-1.1`, `LibDBIcon-1.0`) are excluded from Git via `.gitignore` and fetched automatically through `.pkgmeta` `externals` during CurseForge or BigWigsMods packager builds.

Source artwork lives in `assets/` and is excluded from release ZIPs via `.pkgmeta`. Once your CurseForge project is created, add `## X-Curse-Project-ID: <your-project-id>` to `LightSwitch.toc`.

## Attributions

- `Light_On.mp3`: Sound Effect by [DRAGON-STUDIO](https://pixabay.com/users/dragon-studio-38165424/) from Pixabay
- `Light_Off.mp3`: Sound Effect by [DRAGON-STUDIO](https://pixabay.com/users/dragon-studio-38165424/) from Pixabay

Also included in [Attributions.txt](Attributions.txt).
