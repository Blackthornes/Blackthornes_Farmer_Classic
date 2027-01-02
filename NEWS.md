# News

What each release says in the Discord server's #general channel: a few
short bullets per version, in plain words for players, saying what they'll
notice, then one line thanking, by their Discord name, everyone whose
feedback or report led to the changes (each name once; no line when nobody
asked). Each release PR writes the new version's section here next to its
CHANGELOG.md section, and after the upload `tools/post_general.py` posts it
under a line with the addon's name and version that points players to
#announcements for the full list. No link or addon card goes with it. This
is the only report that names players. A version with no section here posts
nothing in #general.
This file does not ship in the addon, but its newest sections do, without
the thanks line: `python tools/make_whatsnew.py` writes them into
Core/WhatsNewText.lua for the in-game What's New window. Run it after
writing a section; the release check refuses a tag while it is behind.

The window shows new features only. Write a section's features first, then
a "Fixes and changes:" line with the fixes and other changes under it: those
go to Discord but stay out of the window, and a section of only fixes puts
nothing in it. Say what each feature does in a few plain words, the way you'd
tell a friend: no hype, no questions to the reader, no exclamation marks
outside the thanks line, no dashes as punctuation, no "now you can". The
tool prints a note for a shipped line that reads like an advert.

## 0.18.0

- Rankings show a loading bar while your list is built.

Fixes and changes:

- Various bug fixes.

## 0.17.0

- Nameplates can hide the kill count once a mob has 20 kills.

Fixes and changes:

- Various bug fixes.

## 0.16.0

- A key opens and closes Kills & Loot.
- Every window that opens by itself can be turned off.
- Search shows the places nearest your level first.

Fixes and changes:
- Various bug fixes.

## 0.15.1

Fixes and changes:
- Various bug fixes.

## 0.15.0

- Rankings has a search box for mobs, zones, levels and drops.
- Lockboxes have their own page on the Grind tab, with chests on the map.
- The gather arrow moves on past spots you already reached.
- Take Me There is on the Rankings right-click menu.
- A lock gem keeps Kills & Loot and the Zone Board in place.
- Clams and sacks already in your bags can be opened.
- Middle-click the minimap button to bring back Kills & Loot.

Fixes and changes:
- Various bug fixes.

## 0.14.0

- Kill Time shows how long you take to kill a mob.
- Click a mob on the Zone Board to target it.
- Run Recap can be a card, a chat line or off.
- Kills & Loot can grow upward.
- The way there walks around zones too high for you.
- The way there leads a ghost back to its body.

Fixes and changes:
- Various bug fixes.

## 0.13.0

- Gather Route plans a short loop through your herb and ore spots.
- A session timer sits under Kills & Loot.
- Saved Farms keeps your favorite farms and how each run went.
- The Zone Board lists the mobs in the zone you stand in.
- Rankings can leave out drops by rarity.
- Map markers come in three sizes.

Fixes and changes:
- Various bug fixes.

0.12.0

- Loot Beacons put a beam over a body that still has loot.
- A map button hides every Farmer mark on the world map.
- Mute All Sounds quiets every Blackthornes sound at once.
- Windows remember where you drag them.

Fixes and changes:
- Various bug fixes.

## 0.11.0

- The Top 15 window can be dragged anywhere and remembers its place.

Fixes and changes:
- Various bug fixes.

## 0.10.2

Fixes and changes:
- Various bug fixes.

## 0.10.1

Fixes and changes:
- Various bug fixes.

## 0.10.0

- A new fishing panel shows your session, your spot and every fish you've caught.

Fixes and changes:
- Various bug fixes.

## 0.9.4

Fixes and changes:
- Various bug fixes.

## 0.9.3

Fixes and changes:
- Various bug fixes.

## 0.9.2

Fixes and changes:
- Various bug fixes.

## 0.9.1

Fixes and changes:
- Various bug fixes.

## 0.9.0

- Item icons now have a ring and a name colour that match their quality.
- Stack counts show on the corner of item icons.
- Items show a small mark and colour for what to do with them.
- Loot table worth shows in gold, silver and copper coins.

Fixes and changes:
- Various bug fixes.

## 0.8.0

- All your Blackthornes add-ons now open in one window, with a button for each add-on down the side.
- The window moves beside the auction house, mailbox, vendor and trainer when you open them.

Fixes and changes:
- Various bug fixes.

## 0.7.0

- Every window has a new look that matches the other Blackthornes add-ons.

Fixes and changes:
- Various bug fixes.

## 0.6.0

- The Grind tab now shows what each camp earns an hour.
- The minimap button has a new Blackthornes badge.
- Show the way now puts a gold marker on your map.

Fixes and changes:
- Various bug fixes.

## 0.5.0

- One minimap button now opens all your Blackthornes add-ons.

## 0.4.0

- One key fishing lets you add a lure, cast and reel in with a single key.
- Rankings has a new Vendor Only box that counts drops at what a vendor pays.
- The fishing buttons have a new gold look.

Fixes and changes:
- Various bug fixes.

## 0.4.1

Fixes and changes:
- Various bug fixes.

## 0.3.1

Fixes and changes:
- Various bug fixes.

## 0.3.0

Fixes and changes:
- Various bug fixes.

## 0.2.1

Fixes and changes:
- Ore veins, herbs and chests show on every language client.
- Ooze-covered veins, obsidian and more crates are found too.
- The beam shows over you when a node's spot isn't known.
- Account sharing takes one-word names.

## 0.2.0

- A fishing bar with Cast and Add Lure shows while you hold a fishing pole.
- A Node Pointer shows the way to herbs, ore and chests near you, with an arrow, a beam of light or sparkles.
- Node Sound plays a ping or a spoken line when it finds one.

Fixes and changes:
- The beam and sparkles show up on Era even without a nameplate.

## 0.1.0

- Farmer is here for Classic Era. Search any material, mob or zone to see where to farm it.
- Rankings sort mobs by what one kill is worth, and the Grind tab lists the best camps for your level.
- Set a goal and an arrow points you to the nearest place to get it.
- Your herb, ore and fishing spots show on the map.
- Kills and Loot shows your kills, your loot and gold an hour.

Thanks for trying it on Era.
