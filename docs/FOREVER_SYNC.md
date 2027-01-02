# Forever sync

Where this Classic Era copy stands against Forever Farmer
(`Blackthornes/Blackthornes_Farmer`). Forever is only ever read from here.

This copy was made from Forever main at `f4a63c0` (the merge of its PR
#357, 2026-10-23) with its history on 2026-10-24.

Copied over since, one at a time:
- `16167e1` Add a fold gem beside the close gem (2026-10-24, cherry-picked
  as it is; `UI/FoldWindow.lua`, its art tool and test match the other
  Classic repos).
- `c493162` Start release posts with the game name (2026-10-24, copied
  by hand with "Classic Era" in place of "Forever"; see
  `docs/CLASSIC_DIFFERENCES.md`).
- `3e278ad` Show the gathered item on map markers, greyed until it grows
  back (2026-10-24, blended with Retail's spot counts and joining; see
  "Gathered spots on the maps" in `docs/CLASSIC_DIFFERENCES.md`).
- `82cb9cd` Share data with Blackthornes faster (2026-10-26, copied by
  hand: hellos and syncs every five minutes; Classic's own recipients
  kept, see "Sending drops to Blackthornes goes to Era characters").
- `2c4977a` One minimap button for every Blackthornes addon (2026-10-28,
  Forever PR #381, cherry-picked as it is; `UI/SharedMinimap.lua` and its test
  are the same in all five Classic repos).
- `5df8a9c` Shared minimap button shows the Blackthornes thorn B (2026-10-29,
  taken as it is: `UI/SharedMinimap.lua` at FILE_VERSION 2,
  `Media/Frame/MinimapBadge.tga` and `tools/make_minimap_art.py`, the same
  in all five Classic repos).
- `2a7e7f3` Slim the shared minimap menu: names only, sized to fit (2026-10-29,
  taken as it is: `UI/SharedMinimap.lua` at FILE_VERSION 3 and its test, the
  same in all five Classic repos).
- `6049bf6` Time arrow flights by their real length (2026-10-29, as it is).
- `a61b1c5` Where to farm says pinned only when a marker really shows
  (2026-10-29, as it is; `UI/SpotMarker.lua` is the same in Farmer, Butler,
  Tradeskills and Pets Classic).
- `dea75f5` (Butler's) the way there card's rows grow when a step wraps
  (2026-10-29, `UI/TravelCard.lua` only; the rest of `a246e8c` is not taken yet).
- `af3d6fd` Settings as the window's last tab (2026-10-29, Forever PR
  #373, as it is).
- `a2c2aa4` House look for the right-click menu and close gems (2026-10-29,
  Forever PR #374, as it is, with the menu's rows kept at Classic's height).
- `3154560` One look across the five addons (2026-10-29, Forever PR #388):
  `UI/HouseKit.lua`, `UI/RowMenu.lua`, `UI/Notice.lua` and
  `UI/SharedChoices.lua` as they are (the same in all five Classic repos),
  `UI/PanelSnap.lua`, and the footers, hovers, Title Case tabs and General
  page. Left out: Arrow Size (Farmer Classic has none, so an arrowSize from
  a sister is ignored). The Grind tab's hover hint keeps Classic's camp
  worth line, and the search hover hint has no "not yet seen" part.
  `UI/Plaque.lua` keeps Classic's own copy with the new `Plaque.TextWidth`,
  the same in Farmer, Pets, Equipment and Tradeskills Classic.
- `88d21a8` One Window steps aside for an open letter (2026-10-31): docked at
  the mailbox it moves beside the letter and back, and tells side panels
  when it docks, moves or undocks (`SharedWindow.Watch`, `DockedFrame`).
  `UI/SharedWindow.lua` is FILE_VERSION 5, the same in all five Classic
  repos.
- `8a7fff4` Set Default under Window Position keeps Settings in the one
  window (2026-11-02, as it is).
- `700ed82` One Key Fishing says "Your bobber is too far to reel in. Cast
  again from closer." when the key picks nothing (2026-11-02; only the new
  line added to each locale).
- `773be8f` My Professions Only map markers (2026-11-02, on unless
  unticked). Blended with Classic's joined herbs and veins: `JoinedOn` reads
  the filtered `SpotsOn` and keys its cache on the kinds shown, so the
  filter runs before joining. Era has no `GetProfessions`, so the skill
  lines answer.

- `f6bccf4` The fishing panel: This Session, This Spot and Fish Log with
  small cheers (2026-11-02, `UI/FishingPanel.lua` as it is but for
  `PlaceStrip`, which Classic's fishing bar hands its lure line; see "The
  fishing bar" in `docs/CLASSIC_DIFFERENCES.md`).

- Fixes of 2026-11-05 (copied 2026-11-07, as they are): `efabe13` One
  Window keeps its size when it docks or undocks while folded
  (`UI/SharedWindow.lua` FILE_VERSION 8, the same in all five Classic
  repos; Classic has no `SharedWindow.Fit`, so only Dock, Undock and Refit
  read `FullSize`); `7232ac3` and `3c43153` sparkles leave the Interact Key
  as the player sets it and take the interact plate off NPCs; `65b920f`,
  `b0357be`, `6fee325`, `a24df14` and `789c756` guild sharing answers a
  guildmate's hello after a reload, with the typed `/farm share guild
  check`. Left out: `45ccea4` (guild drops in the loot table).
- `e6a9531` The Top 15 window can be dragged and keeps its spot (2026-11-07,
  as it is: `rankUpX`/`rankUpY`, "Top 15 Position:" Set Default on the Kills
  page, `/farm rankup reset`).
- `45ccea4` and its test `a5b7d3b` Guild drops blend into the loot table's
  Drop Rate and Per Kill once the player has 20 kills of the mob (2026-11-07,
  as they are: `GuildShare:LootFor`, `LootTableUI.Blend`; only items already
  on the player's own table, read from `guildDrops`, nothing saved).
- `719f15c` A switch for the bobber's beam (2026-11-07, as "Bobber
  Sparkles:", since Classic's bobber shows the beacon or sparkles, whichever
  look is picked; `nodeSparkleBobber`, `/farm sparkle bobber`).

- Fixes of 2026-11-08 to 11-14 (copied 2026-11-15): `665b9b3` the fishing
  panel drops its cast count (the fishing bar part left out, see
  `docs/CLASSIC_DIFFERENCES.md`); `fd66758` goals keep the item named;
  `b738ee0` Confirm buttons say Confirm; `a25a1c7` party loot counts only
  what the game says you got; `38ed7f5` a missing loot icon is filled from
  the item's ID; `b8f75d3`, `242d9e4`, `d731e35` and `0b570a7` lighter
  lookups and old opened corpses let go after half an hour.
- `39a961d`, `eec855b`, `e53d2e7` and `7d11272` Loot Beacons (2026-11-15,
  with an on-screen beam where Era gives a body no plate).
- `5e934b9` Node Sound is not taken: Classic already says what you found
  (`nodeVoice`).
- `13724ba` Mute All Sounds (2026-11-15; `UI/SharedChoices.lua` the same in
  all five Classic repos; Farmer Classic's choices leave out Arrow Size).
- `165712e` windows remember where they were dragged, and "Window Spots:"
  Set Default (2026-11-15; `UI/SharedWindow.lua` FILE_VERSION 9 and
  `UI/WhatsNew.lua` FILE_VERSION 7, the same in all five Classic repos).
- `c1a260c`, `ac6cb6e`, `95f85fe`, `d547d07`, `73d3aa8` and `7cb96d4` the
  quest count's place and "Only My Quests:" (2026-11-15, with Classic's
  own rule for Era's level line, see "The quest count" in
  `docs/CLASSIC_DIFFERENCES.md`).
- `3a4cd7b`, `072e5be`, `4399743`, `98e959a` and `de7e555` the Price Order
  note and the TSM Price Source and TSM BoE Price Source boxes (2026-11-15,
  as they are).
- `974998c` the world map gem that hides every Farmer mark, and camps only
  while the Grind tab is open (2026-11-15, as it is, after the owner saw a
  mockup; "Map Button:" on the Map & goals page).
- `0108fde`, `f0fb888`, `cd8fa75`, `d6ae3ea`, `3d94d92`, `ddd86c1` and
  `2a52160` the Zone Board (2026-11-30, from the 2026-11-21 idea check),
  with the Heat eye that tracks several mobs at once. Left out: ZoneHunt's
  hunt window (`2a52160` put the hunt in the board), `1718746` on by
  default and `79c9c4c` the round fold. Save Farm shows only while Saved
  Farms is ticked. See "The Zone Board" in `docs/CLASSIC_DIFFERENCES.md`.
- `25574f0`, `cdbcd82`, `084a8c2` and `6ff2ecd` the session timer strip on
  Kills & Loot (2026-11-30, as they are, off unless ticked).
- `ce23bcf`, `0cbd122`, `cb2d4d2`, `7bad3dc`, `d8e4fda`, `fdeed35`, `0cb5201`,
  `4750b90`, `7517476`, `d493b33`, `88865f8`, `6f22526`, `3121bc7`, `0cbc187`,
  `5fe7cee`, `e4bb186` and `ac7f26d` Gather Route, Route Mode, Leveling Mode
  and the Route Window (2026-11-30, as they are, off unless ticked). From
  `0b574e2` only the Route Window's fight fix (its Saved Farms part is left
  for that work), and from `75995f5` only the 90 yard reach (no Farm HUD on
  Classic). `1718746`, which turned them on for everyone, was not taken.
- `976796f`, `8bbad44`, `fc79d6f`, `e6ed298`, `bfcc803`, `8ac9ec8`,
  `47bbf2b` and the Saved Farms parts of `0b574e2` and `287338e`: Saved
  Farms, the Farms tab, Last Farm and runs (2026-11-30). Left out:
  `d85c2c6` (on by default; Classic keeps it off) and `a20a00a` (the run
  graph).
- `14a60aa` loot feed rows show the item's tooltip on hover, `5223bb7` Lucky
  and Finally cheers only for truly rare drops, `50feede` and `213812d`
  schools told by the loot window (Classic's check is `/farm fishing schools
  check`), `1ba0af8` only its `GatherToCap.ReadSkill` part (Era's fishing
  bar is older), `a61d74a` Marker Size, `44550ad` the 20th-kill fanfare by
  line, `9665ea7` guild Chat Notice, `59c0981` guild finds in the loot
  window, `d31583b` the sizable Kill Heat card (starts at 60% on Era),
  `99fe476` picked pockets on the card and `9153cbf` Exclude Rarity (on the
  tab's second line after Vendor only) (2026-11-30). Not taken: `0fb4ec7`
  (a shared file, left for its own all-five change) and `0ccd3da` (nothing
  on Classic for it to fix).
- Shared travel and arrow files, the same in all five Classic repos
  (2026-12-06): `56ef6fa`, `9a4b4fa`, `c966260`, `b44f7eb`, `837b2c9`,
  `f5a2a54` and `47bd0bd` (Farmer's): mage portals and teleports, Walk
  Around Danger, roads and paths (`Data/TravelPaths.lua`: six walked
  borders, all in zones Era shares), the trail, steadier steps, boats and the
  corpse run, with "Use Teleports:", "Walk Around Danger:", "Show Trail:"
  and "Corpse Run:" under Guide Me (on unless unticked, shared through
  `UI/SharedChoices.lua`). The card and arrow looks those commits came
  with (`671a4fc`, `c3f783e`, `9015c91`, `9e47da4`) were not taken: Era
  keeps its own card and dial, and only the words and the ghost tint came.
- `1a145c0`, `31e6f5c` and `4021188` the arrow put away for good: its close
  gem (or TomTom's arrow cleared) cancels what it tracked, and a newer
  Blackthornes arrow puts it away (2026-12-06, as they are).
- Shared fixes (2026-12-06, the same in all five): `b16792e` notes pushed
  out are reused (`UI/Notice.lua`; its HouseKit part has nothing to fix on
  Era); `07b3699` an addon drawer that takes the minimap button keeps it
  (`UI/SharedMinimap.lua` FILE_VERSION 4, `SharedMinimap.TakenAway`);
  `e408e2f` vendor pop-ups show over the one window (`UI/SharedWindow.lua`
  FILE_VERSION 10, `SharedWindow.STRATA`, `Strata`, the vendor's `below`).
  Not taken: `bd73884` (a launcher needs another library), `564cda0` and
  `d12dbff` (built on Forever's newer window, which Era's has not caught up to).

- Catch-up of 2026-12-06, Forever main up to `7135811`: `7fdf6fa`,
  `994e815`, `198d710`, `695dab8`, `cb9312a`, `1bddf15`, `ce5c083`,
  `4473953`, `0ccdedf`, `836cc69`, `83531a6`, `4ad9f02`, `c1b7c6d`,
  `6393596`, `df57253`, `b3e7711`, `4905636`, `d306626`, `ee018e1`,
  `f3bdbd8`, `8381193` (bug pass fixes); `17262ea`, `19e6b5a`, `b24a5ea`,
  `da99104` Rankings' Near My Level and building over frames; `36d2f1b`
  names as you type (on the General page); `bf6d35e`, `ed75772`,
  `5d253bc`, `15574e4`; `b39fc25` and `f0a7d53` Grow Upward (a tick box);
  `a9c3096`, `3f46d36`, `4fe0081`, `a577929`, `10dc87a`, `a2e39f2`,
  `fe12f51` lighter work after login and loot; `bd2346f` Run Recap as a
  drop-down (no Stays choice); `779883c`, `6d2b321` My Data Only (General
  page); `c12bcd9`, `60ea2b5`, `1140201` Kill Time (Map page); `ce9f906`,
  `05f1570`, `0869dd7` and the Zone Board part of `e134dba`: click a mob on
  the Zone Board to target it (tick boxes in the Map page's second
  column). Not taken: `5d12fe2` (Classic's fishing bar differs),
  `2894895` Move Windows, `b5c92b4` lure greying, Restore Defaults,
  `6218135` and `1a81ad0` (need Forever's words over the world),
  `39cf2d0` (Classic's database differs too much), `d8b0148`, `8ea7413`
  and `4f59fbc` (Zone Board looks still to be checked on Classic), the
  shared look files, travel, Rares and Treasures, Farm HUD, Slim Bar, Home,
  Grind to 60 and Level Up, Polestar, Forever's data and recipients, and
  release and tooling work.

- Idea check of 2026-12-12 (Trent's yes, 2026-12-13): `b2e6c5d` the gather
  arrow moves on past spots you reached; the goal arrow putting itself away
  on arrival; `b0c63a0` clam openings without the bag hook; `ced72d4` open
  what is already in the bags; `b3b5461` the Rankings search box; two
  German mob names as one and a mob's other name (`b7e2386`, `cb9cac6`);
  `a87322c` removing an import a record at a time; `d2011be` the Zone
  Board hunt ending with the arrow; `7915325` a light gather route;
  `e53dbaf` and `c843fc0` Kills & Loot columns and how to bring it back;
  `3e5dd41` middle-click on the shared minimap button (FILE_VERSION 5);
  `5b5dc5b` Take Me There on the Rankings menu; the lock gem (Kills & Loot
  and the Zone Board only); `2dd7e21` lockboxes on the Grind tab with chest
  pins (Rares, Level Up and the grouped pins left out); Travel FILE_VERSION
  9 (the Hearthstone spot), as Pets'. Not taken: `02d64dc`, `c34cd70`,
  `7d7370c` (built on Panel Style and Level Up, not on Era), `d042292` and
  `49882cd` (Forever's newer fishing window; Classic's differs).

- 2026-12-19: Veil fixes `0998d97` (a faded window takes no clicks when the
  game turns its mouse on again) and `8451f94` (a faded window comes back in
  full); `acb1251` the one window stays shut after a close on leaving a
  vendor (Classic SharedWindow FILE_VERSION 11, with its test). Not taken:
  `21ce017`, since Classic has no switches or toggle chips and its house kit
  chips already measure their own label.
  Also the same day, up to Forever `da9aea4`: `d051b33` hidden nodes leave
  Gather Route and Gather to cap, and the goal's places skip hidden mobs
  (its Slim Bar, Grind to 60, Polestar and the other Forever-only parts left
  out); `e1f936a` shared drops make room for a new sender or guildmate
  (`Share.MakeRoom`); `7bb1baf` a respawned mob can be skinned again;
  `bf7cec8` creature types kept only for mobs the Grind tab knows;
  `7b39dcc` the route map's Next Stop line translated; `03f9d8e` the
  fishing panel's This Spot counts all time; `b5c40e1` a dead mob's plate
  hides its empty bar; `1848276` and `70398a3` Lockboxes keep a mob's
  second camp in a zone and leave level-less mob rows out of the band (with
  the Lockboxes test, which the test loader now loads); `cda5e22` the Fish
  key in the addon's own Key Bindings section. Not taken: the Lockpicking
  Route (`964f090`, `9f4c026`), since its footlocker spots and the
  Lockpicking each needs are made from Forever's client tables and Era's
  are not here to make them again; World Drops tile colours (`0aa907e`,
  `c62c17c`) and the heat map's new look (`fa7f544` and after), which wait
  for a mockup. Forever Tradeskills' Farmed split (`4e18246`) needs nothing
  new from Farmer: it still asks only `Looted:Has(item)`.
  The 2026-12-26 catch-up (the week's idea check), up to Forever
  `75dc34b`: `c2108eb`, `22a4396`, `d43ec54` a mob keeps its kills on one
  line near a zone line; `fc7922e` a mob that also lives outside stays on
  Rankings with Outside Dungeons Only; `6417e87` Search puts the nearest
  level first; `4d9285d` off switches for the windows that open by
  themselves; `67cfe3e` a Kills & Loot key; `77c7dd9`, `d383082`,
  `5843cca`, `553ea9c`, `f6850b0`, `5429504`, `b5b8260`, `3deb086`,
  `75dc34b`, `e0569b8` vein, saved farm and guild drop fixes; `afb603b`
  the route, arrow, map marks and sparkles in step (its Rares and Polestar
  parts left out); Butler's `28e42ba` a stopped animation stays stopped;
  from `df8982a` only the What's New font fix (WhatsNew FILE_VERSION 8).
  Not taken: `7f1f8d9` and `f6a0146` (coin by level, which leans on Grind
  to 60), `bf65ceb`, `a2eff9c`, `2c7d093` (Saved Spots), and the rest of
  `df8982a` (shelves and one Settings window, Forever only).
  The 2027-01-02 catch-up (the week's idea check), up to Forever
  `678ddf0`: `f5fc05a` Hide Count After 20 Kills on nameplates
  (`killPlatesHideDone`, off unless ticked); `abb34cf`, `07b9643` and the
  commits after them, dungeon mob names in the client's language (without
  Forever's harvest spot packing); `db1a1cd`, `c52dedac`, `4f19c45` the
  bug shape check (the Era copy leaves out the glass look, bare item info
  and ReloadUI shapes, which are fine on Era).
- The world drop line and the Rankings loading bar (2027-01-02, the owner
  said build them with no mockup): `3f4bba8`, `d063017`, `b2a2d61` (a kill
  reads only the drop record that moved, the first read always ends). Era
  takes Forever's whole `Logic/WorldDrops.lua` as it stood at `b2a2d61`,
  so the tiles' colour logic from `0aa907e` is in it, unused: the tiles'
  look (`0aa907e`, `c62c17c` in `UI/Rankings.lua`) still waits for a
  mockup. `WorldDrops.GreenWorth` stays for Era's rows, through `Worth`.
  `e621d91`, `8ed1776`, `8f0f88a`, `c032bd9` (the Rankings first list
  stops starting over, with a loading bar, `Widgets.CreateLoadingBar`),
  without Grind to 60's parts (`UI/LevelUpView.lua`, `Rankings.CoinNear`);
  Era keeps its Rankings footer. Tested in `tools/test_lootfreeze.lua` and
  `tools/test_loadingbar.lua`.

Every catch-up reads `docs/CLASSIC_DIFFERENCES.md` first, and the PR that
brings Forever commits over updates the line above to the newest one it took.
