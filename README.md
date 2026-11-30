# Forever Vistas Capture

A WoW: Forever add-on that takes a screenshot and records where you took it for [Forever Vistas](https://forevervistas.org).

## Install

Download this repository as a ZIP and extract it. Copy the inner `ForeverVistasCapture` folder into the game's `Interface/AddOns` folder, then type `/reload` in-game.

## Capture and share

1. Type `/fv capture` or use your capture shortcut. The add-on briefly hides the UI, minimap, and on-screen names, then restores them after the shot.
2. Look for a faint location marker in the bottom-right corner of the screenshot. The add-on uses Data Matrix where possible and falls back to QR. If it can't show a marker, it opens a copy box after the screenshot.
3. To copy a location code later, type `/fv` or open the add-on from the Addon Compartment. Select one of your 10 most recent captures and press **Ctrl+C**. Upload the screenshot to Forever Vistas and paste the code into the location field.

The add-on records outdoor coordinates or a dungeon or raid location when available. It still takes the screenshot if it can't determine where you are.

In the `/fv` window, use **Set Capture Keybind** to assign a shortcut. **Optimise Screenshot Quality** saves future screenshots as JPEG at quality 10 across sessions. **Revert Screenshot Quality** restores your previous settings.
