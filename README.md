# ReagentTip

A small addon for **WoW Forever** that adds recipe info to item tooltips:

- **Hover a material** (e.g. Purple Lotus): which recipes of your professions use it, the skill needed to learn each one
  (coloured for your skill: red, orange, yellow, green, grey), a check mark on recipes you know, the other materials
  ("+ Khadgar's Whisker") and how many of this one you need.
- **Hover a crafted item** (e.g. Greater Mana Potion): "Crafted with" the profession and skill of the recipe, a check
  mark when you know it, and the reagents.

Without Shift the tooltip stays short: up to 5 recipes per profession and about 10 lines; when a profession has more
recipes than fit, grey ones are left out first. Professions your character does not have share one grey line
("Also: …", or "Recipes: …" when none of your professions uses the item). Hold **Shift** for more: longer lists and the
other professions.

In the game (the Vendor and Auction prices come from Auctionator, not from ReagentTip):

| A material | The same, holding Shift |
| --- | --- |
| ![Purple Lotus: Alchemy recipes that use it](screenshots/material.png) | ![Purple Lotus with Shift: all recipes and professions](screenshots/material-shift.png) |

| A crafted item | A material only for professions you do not have |
| --- | --- |
| ![Greater Mana Potion: crafted with Alchemy, and its reagents](screenshots/crafted.png) | ![Silk Cloth: the professions that use it](screenshots/other-professions.png) |

## Requirements

- The WoW Forever client (`_forever_`, interface 16001).
- **OneForAll** (by Smoergi, on CurseForge). ReagentTip reads the recipes from OneForAll's public API (`OneForAll_API`)
  while the game runs and ships no recipe data of its own, so the recipes are always those of your installed OneForAll.
  Without OneForAll, ReagentTip shows nothing.

## Installation

1. Download this repository (Code → Download ZIP) or clone it.
2. Copy the `ReagentTip` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
3. Restart the game (a new addon is only seen after a full restart, not after `/reload`).
4. Open each of your profession windows once: that is where ReagentTip learns which recipes you know (the check marks).
   Recipes you learn later are added on their own.

## Commands

- `/rtip` (or `/reagenttip`): help and status.
- `/rtip status`: OneForAll version and number of recipes, your professions and skill, how many known recipes are saved.
- `/rtip on`, `/rtip off`: turn the tooltip on or off.
- Switches (each call flips it): `/rtip shift` (show only while holding Shift), `/rtip all` (all professions without
  Shift), `/rtip others` (the line with the professions you do not have), `/rtip partners` (the "+ other material"
  hint).

Settings are kept per account (`ReagentTipDB`), known recipes per character (`ReagentTipCharDB`).

## Notes

- Nothing is added to tooltips in combat, and nothing is sent over the network.
- Tooltips: `GameTooltip` and `ItemRefTooltip` (item links in chat).

## Status

Version 0.2.0. Works in the game (WoW Forever, OneForAll 6.11.0); the offline test covers the tooltip lines.

## Development

The test runs outside the game with LuaJIT or Lua 5.1 and needs an installed OneForAll:

```
luajit tests/test_reagenttip.lua "/path/to/World of Warcraft/_forever_/Interface/AddOns/OneForAll"
```

It loads OneForAll's recipe files (read only), stands in for the game's API and the tooltip, prints the tooltip for a few
items and ends with `ALL OK`. Because it reads OneForAll's data files directly, it may need a change when OneForAll
changes those files; the addon itself only uses the public API.

## License

MIT, see [LICENSE](LICENSE). OneForAll is a separate addon under its own license (GPL-3.0-or-later) and is not included
here.
