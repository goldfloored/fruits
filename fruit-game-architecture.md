# Fruit-Style Combat RPG — Script Architecture Prompt

> A master build spec for a One Piece–style action RPG on Roblox (devil fruits, swords, fighting styles, mastery, leveling, quests, raids). Written to be fed into a build session and expanded system-by-system. Original assets and names only — no copied code or trademarked content.

---

## 0. Build context (for the AI doing the work)

- **Environment:** Roblox Studio + Rojo + VS Code + Roblox MCP connection.
- **Rojo mapping:**
  - `src/server` → `ServerScriptService.Server`
  - `src/client` → `StarterPlayer.StarterPlayerScripts.Client`
  - `src/shared` → `ReplicatedStorage.Shared`  *(add this mapping — holds data tables + module contracts both sides read)*
  - `src/starterpack` → `StarterPack`
  - `src/startergui` → `StarterGui`
- **Extensions:** `.server.luau` = Script, `.client.luau` = LocalScript, `.luau` = ModuleScript.
- **MCP discipline:** `script_read` before any `multi_edit`; create Instances via `execute_luau` with `datamodel_type: Edit`; never push scripts outside the Rojo mapping (they get wiped on sync); reconnect with `list_roblox_studios` → `set_active_studio` if Studio loses focus.

---

## 1. Architecture principles

1. **Server-authoritative.** The client requests actions and plays cosmetic VFX; the server owns all state, validates every hit, and is the single source of truth for damage, currency, and inventory. (Same model as the WaveSurvival LaserGun: client raycasts for feel, server validates for truth.)
2. **Data-driven, not hard-coded.** Fruits, swords, fighting styles, quests, and enemies are *entries in data tables*, not bespoke scripts. Adding a new fruit = adding a table entry + a VFX module, never rewriting combat.
3. **Module contracts over duplication.** Shared module shapes (`Ability`, `Move`, `Quest`, `EnemyDef`) are defined once in `src/shared` and consumed by both sides.
4. **One combat pipeline.** All damage — fruit, sword, fist — flows through a single `CombatService` so balance, mastery, and PvP rules live in one place.

---

## 2. Folder / file layout

```
src/
├── shared/                         (ReplicatedStorage.Shared)
│   ├── Remotes.luau                -- central RemoteEvent/Function registry
│   ├── Config.luau                 -- level cap, XP curve, global tunables
│   ├── types/
│   │   ├── Ability.luau            -- type/contract for a moveset entry
│   │   └── Quest.luau
│   └── data/
│       ├── Fruits.luau             -- every fruit: rarity, moves, mastery gates
│       ├── Swords.luau
│       ├── FightingStyles.luau
│       ├── Enemies.luau            -- NPC/boss stat blocks
│       └── Quests.luau
│
├── server/                         (ServerScriptService.Server)
│   ├── init.server.luau            -- bootstraps all services in order
│   └── services/
│       ├── DataService.luau        -- profile load/save (ProfileService-style)
│       ├── StatService.luau        -- level, XP, stat points
│       ├── CombatService.luau      -- THE damage pipeline + hit validation
│       ├── MasteryService.luau     -- mastery gain → move unlocks
│       ├── AbilityService.luau     -- resolves a move request → CombatService
│       ├── InventoryService.luau   -- owned fruits/swords, equip logic
│       ├── EconomyService.luau     -- currencies + transactions
│       ├── FruitSpawnService.luau  -- world fruit spawns + dealer restock
│       ├── QuestService.luau       -- quest assignment, progress, rewards
│       ├── EnemyService.luau       -- NPC/boss spawning + AI (reuse EnemyAI)
│       └── RaidService.luau        -- timed event instances
│
└── client/                         (StarterPlayerScripts.Client)
    ├── init.client.luau            -- bootstraps controllers
    └── controllers/
        ├── InputController.luau    -- keybinds → ability requests
        ├── AbilityController.luau  -- plays local VFX, sends request
        ├── HUDController.luau      -- level/XP/currency/mastery bars
        ├── InventoryUIController.luau
        └── QuestUIController.luau
```

---

## 3. Shared data contracts

**Ability / Move shape** (every fruit move, sword slash, or fist skill conforms to this):

```
Move = {
  id          = "flame_f",
  name        = "...",
  masteryReq  = 0,            -- mastery needed to unlock
  cooldown    = 4,           -- seconds
  staminaCost = 10,
  damage      = 150,          -- base, before stat scaling
  scaling     = "fruit",     -- which stat multiplies it: fruit/sword/melee/gun
  hitbox      = "projectile", -- projectile/raycast/sphere/cone
  vfxModule   = "FlameF",    -- client VFX module name
}
```

**Fruit entry:**
```
Flame = { rarity = "Common", type = "Elemental", price = ..., moves = { Z=.., X=.., C=.., F=.. }, awakening = {...} }
```

This is the key lever: **the entire combat catalog is data.** New content is new rows.

---

## 4. The combat pipeline (single source of truth)

Request → validate → resolve → apply → broadcast:

1. **Client** (`AbilityController`) detects input, checks *local* cooldown, plays windup VFX, fires `AbilityRequest` remote with `{moveId, aimCFrame, timestamp}`.
2. **Server** (`AbilityService`) validates: does the player own/equip this? Is mastery met? Is the server-side cooldown elapsed? Is stamina sufficient? Reject silently if not (anti-exploit).
3. **CombatService** computes hitbox on the server, finds valid targets, applies damage = `base × statScaling × buffs`, respecting PvP/faction rules.
4. **MasteryService** awards mastery to the equipped fruit/weapon on a successful hit; checks for move unlocks.
5. **Server** broadcasts `AbilityFired` (for other clients' VFX) and `DamageDealt` (for hit numbers).

> Everything routes through CombatService so balance and PvP toggles live in one file.

---

## 5. Network event catalog (define in `Remotes.luau`)

| Remote | Type | Direction | Payload |
|---|---|---|---|
| `AbilityRequest` | Event | client→server | moveId, aimCFrame, timestamp |
| `AbilityFired` | Event | server→clients | userId, moveId, origin |
| `DamageDealt` | Event | server→client | targetId, amount, isCrit |
| `EquipFruit` | Event | client→server | fruitId |
| `BuyItem` | Function | client→server | shopId, itemId → success/reason |
| `QuestAction` | Event | client→server | accept/abandon, questId |
| `StatUpdate` | Event | server→client | level, xp, stats, currencies |
| `MasteryUpdate` | Event | server→client | itemId, mastery, unlockedMove? |

---

## 6. Core systems summary

- **DataService** — loads a profile on join, autosaves + saves on leave. Holds: level, xp, stat points (melee/defense/sword/gun/fruit), currencies, owned fruits, equipped loadout, mastery map, quest progress, faction, bounty.
- **StatService** — XP curve from `Config`, level cap, applies stat-point allocation to combat multipliers.
- **MasteryService** — mastery per fruit/weapon, gained on hit/kill; gates moves from the data table.
- **InventoryService** — owned items, equip/unequip, one-fruit-equipped rule, fruit-eating consumption.
- **EconomyService** — three currencies (common / raid-tier / progression); all transactions go through here so nothing else mutates balances.
- **FruitSpawnService** — periodic world fruit spawn that despawns on a timer; dealer with rotating stock on a restock clock.
- **QuestService** — data-driven kill/objective quests; tracks progress via CombatService kill events; pays out through EconomyService.
- **EnemyService** — NPC + boss spawning, reusing your WaveSurvival `EnemyAI` (Pathfinding chase) with stat blocks from `Enemies.luau`.
- **RaidService** — timed instanced events that gate fruit awakening.
- **PvP/Faction** — pirate vs marine, a toggle for open-world PvP, and a bounty/honor value updated on player kills.

---

## 7. Suggested build phases (mirrors your WaveSurvival approach)

1. **Foundation** — **[done]** Remotes, Config, DataService (load/save). *(StatService + HUD deferred — see §9.)*
2. **Combat core** — **[done]** CombatService pipeline + test fruit, server-validated.
3. **Mastery + movesets** — **[in progress]** mastery system done; one move per fruit so far (4-move kits pending). See §9.
4. **Inventory + economy** — **[in progress]** EconomyService + InventoryService + the fruit dealer (BuyItem) are in; own/equip + buy work. See §9.
5. **World content** — **[in progress]** EnemyService (monsters + bosses, stat-scaled attacks, XP/Money/Luck-loot on kill), FruitSpawnService, QuestService. See §9.
6. **Endgame** — **[in progress]** fruit awakening (Fragments + mastery gate, CombatService dmg mult), Sea Beast raid (RaidService) dropping Fragments. See §9.
7. **PvP + polish** — **[planned]** faction choice, bounty, PvP rules, leaderboards, UI pass.

---

## 8. Where to add detail next

Each section above is intentionally a skeleton. Point me at any one — e.g. "flesh out CombatService," "design the Fruits data table for 5 starter fruits," "write the DataService save/load" — and I'll expand it into actual `.luau` modules that fit this layout.

---

## 9. Implementation status & deviations (as built)

Living log of the big changes vs. the spec above. Phases 1–6 are in.

**Done**
- **Phase 1 — Foundation:** `Remotes`, `Config`, and `DataService` (load / save / autosave, schema reconcile) are live. `DataService` also has a **Studio-only in-memory fallback** (gated on `RunService:IsStudio()`) so the game runs without a published place / API access; live servers behave exactly as before. *Not yet built:* `StatService` and the HUD — combat reads stat points straight off the profile for now.
- **Phase 2 — Combat core:** full `AbilityRequest → validate → CombatService → DamageDealt` pipeline, server-authoritative. `CombatService` implements `sphere` and `raycast` hitboxes (cone/projectile fall back to sphere). Verified live against a training dummy.
- **Phase 3 — Mastery:** `MasteryService` accrues per-fruit mastery from landed hits/kills (`Config.Mastery`), persists it on the profile, mirrors it to a replicated `Mastery_<itemId>` attribute, and fires `MasteryUpdate` on unlocks; `AbilityService` enforces each move's `masteryReq`. Verified live (`Mastery_Ember` 0→1). *Movesets: one `Z` move per fruit so far — 4-slot Z/X/C/F kits deferred.*
- **Phase 4 — Inventory + economy:** `EconomyService` owns the 3 currencies (all via `grant`/`spend`); `InventoryService` owns `OwnedFruits` / `EquippedFruit` / gear slots; `DealerService` sells a rarity-rolled, restocked stock via `BuyItem` from a merchant NPC by spawn. Full HUD: always-on Inventory button → All Fruits (rarity-coloured; click an owned fruit to equip) + Equipment (character preview, Weapon/Shield slots, looted-gear list); a basic **Rod** weapon with a cross-platform M1 swing (`WeaponService`). Verified live.

- **Phase 5 — World content:** `EnemyService` roaming monsters + bosses (lairing on the ship, leashed) chase + hit for damage scaled to the target (level + Defense); kills (credited via the Humanoid's `LastAttacker` attribute) grant XP (`StatService`) + Money + a Luck-based loot roll (`Loot`) shown as the **roll %** coloured by rarity; `FruitSpawnService` pickups; `QuestService` kill quest + HUD tracker; new **Luck** stat. Verified live (6-kill test).

**In progress**
- **Phase 6 — Endgame:** fruit **awakening** (`AwakeningService`) — spend Fragments + meet a mastery gate to permanently boost an owned fruit; awakened fruit moves get `Config.Awakening.DamageMult` in `CombatService`. **Sea Beast** world-boss raid (`RaidService`) summons a heavy boss onto the ship every ~2 min that drops Fragments on death, announced via the `Notify` toast. HUD gained a Fragments readout + an Awaken button (Equipment tab).

**New since the spec**
- **`shared/data/Rarities.luau`** — 6-tier rarity ladder (Common→Mythic) owning drop weights, price multipliers, and UI colors. Fruits reference a rarity and inherit price + color.
- **Fruit catalog** — `Fruits.luau` holds 52 original-named fruits across 3 types (Elemental / Beast / Natural); the `Fruit` contract gained `color` and `description`, and price is derived from rarity.
- **Phase 4 services** — `EconomyService`, `InventoryService`, `DealerService` (server) and `InventoryController` (client), plus three remotes added to the §5 catalog: `InventoryUpdate`, `CurrencyUpdate`, `DealerStock`.
- **`server/services/DevSandbox.luau`** — TEMPORARY test scaffolding: seeds the starter fruit + `Config.Dev.StartingMoney` (now via the real Economy/Inventory services) and spawns a respawning training dummy. Gated behind `Config.Dev`; delete once Phases 4–5 fully land.
- **`client/controllers/MasteryController.luau`** — reads mastery off the replicated attribute and surfaces unlock notifications.
- **Weapons + basic attack** — `shared/data/Weapons.luau` (the Rod) + `server/services/WeaponService.luau`; an M1 `BasicAttack` swing bound cross-platform via ContextActionService. Gear (`Equipment = {Weapon, Shield}`) + a looted-gear list live on the profile.
- **Phase 5 world content** — `server/services/{StatService, EnemyService, FruitSpawnService, QuestService}` + `shared/data/{Enemies, Quests, Loot}`. Adds the **Luck** stat, monster `LastAttacker` kill-credit (set in `CombatService`), remotes `BasicAttack` + `QuestUpdate`, and `Config.Dev.StartingLuck` seeding.
- **Phase 6 endgame** — `server/services/{AwakeningService, RaidService}`; `Enemies.luau` gains the `SeaBeast` (with a `fragments` reward) + an optional `fragments` field; profile gains `AwakenedFruits`; remotes `AwakenFruit` + `Notify`; `Config.Awakening` + `Config.Raid`. `EnemyService` gained `spawnBoss`, a leash + ship-deck lairs (monsters no longer crowd spawn).
- **World map + DataStore + economy/inventory/trading hardening** —
  - **World map** — `client/controllers/MapController.luau` bakes the whole explorable world into an `EditableImage` (coarse land-bbox raycast, then a fine sea/sand/grass/rock grid) shown in a zoomable (1–6×, +/− + scroll-wheel) overlay opened by a **Map** button next to Inventory, with Spawn / Dealer / Ship / player markers.
  - **DataStore** — `DataService` is a self-contained **ProfileService-style session-locking** wrapper: the stored value is `{ Data, Lock }`; load **acquires** the lock via `UpdateAsync` (refusing a fresh lock held by another live server), autosaves **refresh** it every `Config.AutosaveInterval` (5 min), leave / `BindToClose` **release** it; every call is pcall'd with exponential-backoff retry; the cache is cleared on release; Studio keeps the in-memory mock. (Session-locking only exercises on a published live server.)
  - **Economy** — an in-memory **transaction ledger** records every `grant` / `spend` / `transfer` as `{time,userId,currency,delta,balance,reason}` (capped at 1000, echoed to the Studio console, read back via `getLedger`). Amounts are validated **positive + finite**, so a negative/NaN grant or spend is rejected (no overdraw, no "spend −x to gain" exploit). New afford-checked, yield-free `transfer(from,to,currency,amount,reason)` for trades; callers tag a reason (`dealer:<id>`, `quest:<id>`, `kill:<id>`, `awaken:<id>`, `trade:in/out`).
  - **Inventory** — `OwnedFruits` changed from an array to a **set / nested dictionary** `{ [fruitId] = true }` (O(1) ownership; matches the existing `Mastery` / `AwakenedFruits` / `Equipment` dict shape, never stores full objects). `DataService.migrate()` upgrades legacy array saves in place. New `InventoryService.remove` + `count`; ownership checks in `AbilityService` / `AwakeningService` and the client `ownedSet()` updated to the set form.
  - **Trading (new)** — `server/services/TradeService.luau` + `client/controllers/TradeController.luau`; remotes `TradeAction` (c→s) + `TradeUpdate` (s→c). Server-authoritative **3-phase** flow: **invite** (request the nearest player → accept/decline) → **negotiate** (each side offers owned fruits + a Money amount; **any edit locks the window — both confirmations reset**) → **confirm** (both confirm → the server re-validates ownership + funds + that the receiver doesn't already own an incoming fruit, then swaps everything in one **yield-free, atomic** step and persists both profiles). The client only names item ids in its offer; the server performs the transfer itself ("clone via server storage"). HUD gained a **Trade** button next to Map. *Needs 2 players to exercise end-to-end (Studio Play Solo has one).*
- **Meta / progression systems (Phase 7 groundwork)** — the gameplay-systems checklist items that weren't already covered:
  - **Level-up event** — `StatService` now fires a `LevelUp` remote + a toast + a server-side `onLevelUp` signal each time a level is gained (AchievementService subscribes).
  - **Rebirth** (`RebirthService`) — at `Config.Rebirth.RequiredLevel` (50) a player may prestige: Level/XP/allocated Stats wipe, `Rebirths` rises, and they gain `SkillPointsPerRebirth` + a permanent, **capped** XP multiplier (`1 + min(n·0.10, 5.0)`, read by `StatService.addXP` straight off the profile). `Rebirth` remote + `RebirthUpdate`.
  - **Skill tree** (`SkillTreeService` + `shared/data/Skills.luau`) — the tree is a GRAPH (nodes with `requires` edges + a point cost); unlocking re-validates prerequisites + points server-side (`UnlockSkill` remote). Effects (stat bonuses / XP mult) are read LIVE by `CombatService` / `StatService` via `Skills.statBonus` / `Skills.xpMult` — never baked into Stats, so a rebirth's stat wipe can't desync them. Points come from level-ups + rebirths.
  - **Achievements & badges** (`AchievementService` + `shared/data/Achievements.luau`) — earned state is tracked on the profile FIRST; a matching Roblox badge (optional `badgeId`) is awarded as a best-effort side effect via `BadgeService`, wrapped in **pcall** and gated on `UserHasBadgeAsync` (off-thread) so the API is never spammed or fatal. Hooks: first kill / 100 kills (lifetime `Kills` counter), rebirth, + state checks (level 25, 10 fruits, 1M money). Unlock feedback rides the Notify toast.
  - **Unlockable areas** (`AreaService` + `shared/data/Areas.luau`) — each area builds a force-field gate near spawn + a **Region3** zone; a gate **Touched** handler AND a throttled (1 Hz) Region3 sweep run the unlock DATA check (`Areas.meets`: level / rebirths / fruit-count). Unlocking persists (`UnlockedAreas`) + fires `AreaUpdate`; the client **tweens** the gate open. (Gate offsets are spawn-relative placeholders — reposition in-world.)
  - **Daily rewards** (`DailyRewardService` + `shared/data/DailyRewards.luau`) — server `os.time()` ONLY; the delta since `lastClaim` gates re-claims (20 h cooldown) and advances/resets the 7-day streak (reset after 48 h), so it can't be client-cheated. `ClaimDailyReward` remote + `DailyRewardUpdate`; client shows a claim popup.
  - **NPC AI** (`EnemyService`) — the chase is now **loop-rate-limited** (steps at ~15 Hz, not every Heartbeat) and uses a **SimplePath-style** async planner (PathfindingService on its own throttled loop, since `ComputeAsync` yields) so monsters path around obstacles, with a straight-line fallback. Network ownership: rigs are anchored + server-`PivotTo`-driven, so the server already owns their motion — `SetNetworkOwner` is intentionally never called (it errors on anchored parts).
  - **Client**: one new `MetaController` (Skills + Rebirth window via a HUD "Skills" button, Daily Reward popup, area-gate tweens). Profile gained `Rebirths / SkillPoints / UnlockedSkills / UnlockedAreas / Achievements / Kills / DailyReward`; `Config` gained `Rebirth / Skills / DailyReward`; remotes `LevelUp / SkillTreeUpdate / UnlockSkill / Rebirth / RebirthUpdate / AchievementUpdate / AreaUpdate / DailyRewardUpdate / ClaimDailyReward`.
  - *Already covered by earlier phases (no change needed): currency server-validation + price-check-before-buy (Economy/Dealer), combat server raycast + spatial queries + client VFX (Combat/Ability), quest state-machine + event-bound progress (Quest).*
- **Optimization / anti-exploit / streaming pass** — the remaining gameplay-systems checklist items:
  - **StreamingEnabled** is now ON (`default.project.json` → Workspace `$properties`) for the large multi-island world. Because that streams distant terrain OUT on clients, the **world-map bake moved to the server**: new `MapService` raycasts the whole world once (the server always has all of it), caches an elevation-tinted pixel buffer + landmark list, and serves it via the `GetMapData` RemoteFunction; `MapController` now just rebuilds the `EditableImage` from that buffer (`buffer.fromstring`) and tracks the local player dot. Net win: baked once for everyone (not per-client) and streaming-safe.
  - **Dealer anti-exploit (server distance check)** — `DealerService.onBuy` now also verifies the buyer is within 24 studs of the merchant server-side (don't trust that `BuyItem` only fires from the proximity-gated UI). Combat already rejects over-range aim (`MaxAimDistance`), and the client never sends a damage amount — the server computes it from the move data.
  - **Already in place (verified, no change):** `task.wait`/`task.spawn`/`task.delay` throughout (no legacy `wait()`); short-lived VFX + world-fruit orbs are cleaned via `Debris:AddItem`/`Destroy`; the primary action binds through `ContextActionService` (PC/mobile/gamepad); remote inputs are shape/type-checked in every handler; risky external calls (DataStore, BadgeService, PathfindingService, map bake/decode) are pcall-wrapped; one service per system (modular) with state decoupled from view (server services own state, client controllers render).

**Boot order note:** `init.server` starts services in dependency order and starts `DataService` LAST, so every `onProfileLoaded` hook (DevSandbox seed, Economy/Inventory/Mastery sync) is registered before the first profile loads.
