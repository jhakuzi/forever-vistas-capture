# Forever Vistas Capture

A small WoW: Forever addon that takes a screenshot and remembers the zone-map position for [Forever Vistas](https://forevervistas.org).

## Install and Use

Copy the **ForeverVistasCapture** folder into the game's **Interface/AddOns** folder, then type **/reload** in-game. You're good to go.

- **/fv capture** briefly hides the game UI, overhead names, nameplates, chat bubbles, and the target circle. Your target stays selected and your display settings return after the screenshot. The addon saves the best available location, including the instance ID when available in a dungeon or raid. It still takes the screenshot if no location data is available.
- **/fv** or the **Addon Compartment** entry opens your five most recent captures. Select one and press **Ctrl+C** in the highlighted field to copy its capture code.
- In that window, **Optimise Screenshot Quality** sets WoW to save future screenshots as JPEG at quality 10. The setting persists across sessions. **Revert Screenshot Quality** restores the format and quality saved before you first enabled the optimisation.
- In the **/fv** window, click **Set Capture Keybind** and press the key or key combination you want to assign. Press **Esc** to cancel. If the key is already assigned to another action, choose a different shortcut. WoW saves the new shortcut in your active keybinding set.
- After the screenshot completes, the game UI returns and a small box opens with the capture code selected. Press **Ctrl+C** to copy it and **Escape** to close the box.

## Capture Code Format

- **FV2:mapID:x:y** for mapped outdoor zones.
- **FV4:DUNGEON:instanceID** or **FV4:RAID:instanceID** for a dungeon or raid. This is the numeric instance Map ID, not a zone UI map ID. It is the same across game languages.
- Older indoor captures and clients that do not return an instance ID use **FV3:DUNGEON:name** or **FV3:RAID:name**, with a URL-encoded name. Existing capture history still works.
- New captures without usable location data use **FV3:UNKNOWN:** without a location name.

**mapID** is the numeric UI map ID for the zone. The Forever Vistas website uses it to identify the correct illustrated zone map.

**x** and **y** are in-game map coordinates.

If the client returns a continent instead of a zone, the addon requires a unique child map matching the game's current zone name and reads coordinates on that zone map. If it cannot establish a zone and position, it still takes the screenshot and saves an unknown-location code. Dungeon/raid screenshots do not require a continent or zone map. Continent coordinates from older capture codes cannot be converted by the website.

**Examples:** **FV2:1429:12.34:56.78** (Elwynn Forest), **FV4:DUNGEON:2970** (The Drowned City)

The capture list displays the game's zone or instance name to help you identify each screenshot. FV2 and FV4 codes do not contain that local display name.
