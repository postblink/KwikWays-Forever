# KwikWays for WoW: Forever

**One addon. Minimum: WoW: Forever 1.60.1 (interface `16001`); no required addons.** Everyone gets the same planner. KwikWays uses compatible optional features from addons you already have enabled; nothing from those addons is bundled.

No flight or boat routes are included. KwikWays can plan with compatible trips you record locally; it doesn't guess routes when the data is missing.

## Optional features

| Feature | Compatibility reference | Without it |
| --- | --- | --- |
| More recorded NPCs, services, and entrances | Polestar Codex and Dungeons runtime interfaces; `0.4.3.1` is the reviewed version, not a certified minimum. | Native map results and discovered entrances; local vendor/trainer observations when enabled. |
| Shared direction arrow | Polestar navigation API v1, exercised offline against `0.4.3.1`; opt-in. | KwikWays' own HUD and minimap. |
| Experimental terrain geometry | The adapter accepts only `Polestar_Nav` `0.3.7.2` with its expected methods. The checked `0.4.3.1` terrain module does not pass this guard. | Labeled straight-line native guidance when terrain support is missing or unavailable. A reported no-path result does not draw a shortcut. |
| Export a destination pin | Compatible WaypointUI or TomTom runtime export API; explicit command, not required for navigation. | Use KwikWays' own guidance. |

The optional integrations still need final client qualification. A listed version is a tested or reviewed reference only where stated; version alone does not make an API usable.

## Get started

If testing this source snapshot, use a disposable Forever profile. With the client closed, place the inner `KwikWays` directory in `_forever_/Interface/AddOns/`. The TOC must be directly inside `KwikWays/`. Do not overlay a working install or its symlink while testing. Log in outdoors and run `/kw gps`, or use the **KwikWays → Open trip planner** keybind. Paste a nearby `x, y` in percentages, then choose **Review → Add reviewed → Start**.

**Upgrading an earlier KwikWays install:** Keep a backup of the old addon and its SavedVariables. The addon copies compatible old preferences on first use if you don't already have native preferences on that character. It also copies valid local vendor/trainer sightings without replacing existing sightings or recorded trips. The old account-wide values are left intact; old graph data, shared timings, and imported routes are not used for navigation.

## Record trips for your own planner

- **Flight:** Open the taxi map and run `/kw survey flight`. Take a reachable flight normally. At the matching landing point, run `/kw survey land`.
- **Boat:** On the departure dock, run `/kw survey boat <short route name>`. Ride normally. On the destination dock in a different outdoor map, run `/kw survey land`. This manually confirms a boat crossing, not a teleport, hearth, or aborted ride.
- Use `/kw survey cancel` if interrupted. `/kw status` shows your local sample count. A recorded journey is available in that direction only. Your samples stay on your character; no export is required.

## Limits in this build

- Routing is limited to local straight-line legs within a verified outdoor map and measured inter-map links. It does not validate terrain, invent land borders, or add teleport/zeppelin/tram routes. Most cross-zone destinations will be unavailable before survey coverage exists.
- Taxi results discovered by native reads are locations, not guaranteed flight paths. A complete offered journey may include intermediate hops. Local samples apply only to the captured build and faction; graph availability remains tied to native node discovery. No group sync or provider data cache.

KwikWays is licensed under GPL-3.0-or-later. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
