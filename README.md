# WarDash

Summons, portals, food and water for WoW Forever in the classic look and feel. `/wardash` or `/wd` opens it.

- **Travel**: every Warlock's summon and every Mage's portal, filtered by place and sorted by price. `/wd ratchet` filters straight away. After a request a small window follows the trip step by step; it can be dragged and closed, and the minimap button brings it back. Click the star on a row to keep that player at the top.
- **Provisions**: Mages who deliver conjured water and food.
- **My Services**: list yourself, as a Warlock (price, place, clickers, riders) or as a Mage (food and water, or portals). Advertise posts one line for each click, in one channel after the other of those you tick beside it.
- **History**: everything you bought or sold in one list, filtered by side and type, with what you spent and earned in all.
- **Settings**, which also has **Messages**: every whisper and advert WarDash writes for you, to change in your own words. The request whisper ("WTB summon to ... for ...") is fixed, because the Warlock's addon reads it.

It speaks on two networks at once, and listens to a third:

| | Shared with Wuber and Wyft | WarDash's own | Hitchhiker's |
|---|---|---|---|
| Summons from 1g | yes | yes | listens |
| Summons from 50s to 1g | yes, but Wuber 3.0.1 and newer hides them | yes | listens |
| Summons under 50s | no | yes | listens (from 30s) |
| Food and water | yes | no | listens |
| Mage portals | no | yes | listens |

Run only one of the three addons at a time. WarDash's own network is a second hidden chat channel (`WarDashRideA` or `WarDashRideH`), held only while the addon is in use.

The sellers of [Hitchhiker](https://github.com/SideQuest-Guild/hitchhiker) are listed as well and can be asked from Travel and Provisions; their Mages come to you. WarDash only listens in that addon's hidden channel (`HitchhikerRides`), writes nothing there, and sends hidden whispers to the seller you pick and to sellers it met lately. A setting turns it off.

## Tests

    lua5.1 tools/test.lua
    lua5.1 tools/test_import.lua
    lua5.1 tools/test_rename.lua
    lua5.1 tools/test_window.lua . WarDash.toc MAGE
    lua5.1 tools/test_window.lua . WarDash.toc WARLOCK
    lua5.1 tools/test_network.lua . [folder of the real Wuber]
    lua5.1 tools/test_hitch.lua . <folder of the real Hitchhiker, with its .toc without Libs and UI as Core.toc>

## Credits and licence

The messages exchanged with Hitchhiker's sellers follow the protocol of [Hitchhiker](https://github.com/SideQuest-Guild/hitchhiker) by Jacob Coffee (MIT).

Built on [Wyft](https://github.com/tidewarden/Wyft) by tidewarden, which is built on [Wuber](https://github.com/WuberAddon/wuber) by Anita Lift. The network, summoning and food code is theirs; the window is new. Changed since Wyft 1.0.3, from December 2026: the phone app, map pins, star ratings and Stowaways are gone; the classic window, the ride window, Mage portals, fares under 50s, the message editor and our own network were added. GPL-3.0-only, see LICENSE.
