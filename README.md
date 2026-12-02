# Skritch's Post

An EllesmereUI plugin with quality-of-life features for WoW Forever. It reminds you what to buy while you're in a city, and adds some druid tools.

Made for **WoW Forever** (interface `16001`). **Requires EllesmereUI.** All settings are on the *Skritch's Post* page of the EllesmereUI options.

## Features

### Shopping Reminders (all classes)

While you're in a major city, a bar of icons shows what you're running low on. You can move it in EllesmereUI's Unlock Mode. Each section has its own threshold:

- **Ammo** (hunters): your quiver or ammo pouch has empty slots to fill.
- **Water** (mana users): you're low on vendor water for your level. Conjured water doesn't count.
- **Reagents**: the reagents for the highest rank you know of each class spell that needs one, such as Arcane Powder, Sacred Candles or Flash Powder. Skipped if you have the Reagent Economy perk.
- **Poisons** (rogues): Instant, Deadly, Crippling, Mind-numbing and Wound, each with its own toggle.
- **My Items**: add any item with its own "remind at or below" amount. The search covers your bags and the inventory EllesmereUI Bags has saved for all your characters. You can also add an item by ID or by Shift-clicking a link.

The reminders don't poll: they only watch your bags while you're in a city.

### Druid Things (druids only)

- **Bear Form threat**: in Bear or Dire Bear Form, your target's nameplate reads `>ME< (78%)` while you hold aggro. The percentage is the next-highest threat as a share of yours, so you can see how close someone is to pulling. Needs EllesmereUI Nameplates.
- **Unsafe shift**: Innervate and Rebirth drop you out of animal form. Their Cooldown Manager icons get a red dashed border and an UNSAFE label when casting would be risky: you're tanking in bear, or you don't have the mana to shift back. Needs the EllesmereUI Cooldown Manager.
- **Shift Count**: a movable icon showing how many more times you can shift before you run out of mana.

Nothing in Druid Things runs on other classes.

### Inventory Enhancements (all classes)

- **Blizzard sort in OneBag**: a checkbox that makes the Sort button in EllesmereUI Bags' OneBag view run Blizzard's own bag sort instead of EllesmereUI's. MultiBag already uses Blizzard's sort. It's off by default, and Sort to Bottom still works with it on. The other views are unchanged, because their Sort only reorders the display.

## Install

1. Install EllesmereUI first.
2. Download the latest release, or this repository as a ZIP.
3. Put the folder in `World of Warcraft\_forever_\Interface\AddOns\`. The folder must be named exactly `EUI-SkritchsPost`.
4. Restart the game, or `/reload` if it was already running.

## Commands

| Command | What it does |
|---|---|
| `/skritch` or `/skritchspost` | Open the settings |
| `/druidthings` | Open the Druid Things settings |
| `/skritch debug` | Show which client features are available (useful in bug reports) |

**Minimap button:**
- **Click:** open the options.
- **Shift-click:** list what to buy in chat.
- **Right-click:** turn the reminders on or off.

## Good to know

- WoW Forever hides your exact mana from addons while you're in an animal form. Shift Count and the unsafe-shift mana check work around this with the client's own display helpers, so they never read the number directly. If a client update blocks those helpers, the feature switches itself off rather than showing a wrong warning.
- The Bear Form threat, unsafe-shift and Blizzard sort features rely on parts of EllesmereUI that aren't a public API. Every access is guarded, so an EllesmereUI update can switch a feature off, but it can't cause errors.

## Issues

Found a bug or have an idea? Open an [issue](../../issues). Please include the output of `/skritch debug`.

## AI disclosure

Much of this addon's code was written with the help of an AI coding assistant (Claude). It's tested in game and maintained by me, but it hasn't been audited line by line. Any destructive behavior (updating bars, buying things, etc.) is human audited prior to release. Please report anything that misbehaves.

## Credits

- Built on the EllesmereUI plugin API. This addon is not affiliated with EllesmereUI.
- Bundles LibStub, CallbackHandler-1.0, LibDataBroker-1.1 and LibDBIcon-1.0, each under its own license.

World of Warcraft is a trademark of Blizzard Entertainment. This addon is not affiliated with or endorsed by Blizzard or the WoW Forever team.

## License

This addon's own code is released into the public domain under [The Unlicense](LICENSE): use it, copy it, change it, sell it, no attribution needed.

Not covered:
- Everything in `Libs/` keeps its original license (LibStub: public domain; CallbackHandler-1.0: BSD, see its `LICENSE.txt`; LibDataBroker-1.1 and LibDBIcon-1.0: their authors' terms).
