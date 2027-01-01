# Battles and factions: the plan

Realism is the aim. Where the player is, bullets decide; farther off, formulas fitted to bullet fights stand in.
Numbers here are starting values until stage 4 measures them.

## Stages
Each is done when its line under "Done when" is true.

### 1. Fear
- **Suppression** from near misses, in two parts: a flinch that fades in seconds and stress that fades in half a
  minute. One hit adds `k * sqrt(energy) * (1 - miss / radius)` and saturates:
  `s = s_max - (s_max - s) * exp(-hit / s_max)`.
- Suppressed bots shoot worse, peek less and above a limit stay down.
- **Nerve** is fixed for each soldier: about 15% fighters, 70% followers, 15% who barely fire (a guess).
  Followers take heart from fighters and leaders nearby.
- **Morale** weighs nerve, losses, how fast they came, supply, encirclement and leaders. No risk of breaking while
  it is safe; checks happen on shocks (a death, being pinned, the last magazine, being surrounded).
- Done when heavy fire visibly pins bots and a losing squad breaks before it is wiped out.
- Built (`nerve.gd`), awaiting a play test. Supply and encirclement join morale once the fight has either; there
  is no surrender yet, and bots do not fire to suppress.

### 2. Wounds and ammunition
- A hit kills, disables or lightly wounds. The disabled bleed and need carrying, which takes rifles off the line.
- About 7 magazines each, passed around and taken from casualties. Resupply, and no respawning mid-battle.
- Done when a long fight runs low on rounds and people.
- Built, awaiting a play test. The 4 v 4 skirmish is decided in well under a minute, long before anyone runs low
  on rounds, so running dry is only covered by tests until fights are bigger. The player still comes back.

### 3. Indirect fire
- Mortars first, then artillery and drones, flown with the same ballistics as bullets.
- Fragment speed (Gurney): `v = C / sqrt(casing / explosive + 0.5)`, C about 2400 to 2700 m/s.
- Fragments slow as `v(r) = v0 * exp(-k * r)`, spray by the shell's angle of fall, and are traced to head, chest
  and legs, so posture and trenches matter.
- Each shell's own speed decides whether it is heard before it lands.
- Done when being in the open under mortars is deadly and being dug in mostly is not.

### 4. Prove it
- Thousands of fights without graphics: meeting, defence and assault, at squad and platoon size.
- Log rounds per casualty, time pinned, losses at breaking and wounded to killed.
- Targets: weapons about a tenth as effective as on a range, a few percent losses a day in ordinary fighting,
  quiet spells nobody scripted. Bots that fire to suppress must not waste rounds on empty cover.

### 5. The war attacks
- `losses per hour = fire rate x soldiers firing x exposure`, where soldiers firing is capped by frontage and
  falls as `1 / (1 + beta * incoming per head)`. This slows battles; cover and frontage still hold the line.
- One record per soldier (nerve, health, magazines, morale), updated by formulas and by bullets. Nothing is rolled
  twice. Fighters are a little likelier to be hit.
- Landing zones and depots produce at a limited rate.

### 6. Factions, first pass
Numbers and voices only. See below.

### 7. Tournament
Commander bots play hundreds of wars: no strategy should dominate, and each counter should work. Run it again
after stages 8 and 9.

### 8. Not knowing
Noisy sightings, recon posts and feints. Red's cliff teams arrive here.

### 9. Changing the map
Beachheads and cliff landings (Red), airfield upgrades (Blue), demolitions and pack trails (Black), bridges and
sea mines (all).

Later: air strikes, armoured vehicles, day and night.

## Factions

| | Red: sea raiders | Blue: combined arms | Black: revanchists |
|---|---|---|---|
| Voice | Irreverent, junior leaders act alone | Clinical, by procedure | Austere, bitter, brief |
| Wants | Ports and cliff lookouts | Airfields and hubs | Hill forts, passes and mines |
| Moves by | Fast sealift and coastal craft | Transport planes and trucks | Rugged trucks, barges, pack trails |
| Fleet | Most craft, fewest trucks, quick unloading | Most aircraft, quickest turnaround | Most trucks and barges, few aircraft and ships |
| Upkeep | Moderate | High | Low rations |
| Risk | Bold at sea, careful inland | Goes round danger | Drives through it |
| Fights | Raids what is soft, runs from what is hard | Waits for stocks and recon | Holds longer, shoots only when close |
| Weakness | Short reach inland | Collapses fastest when starved | Slow to change front |

- **Red** are modern Vikings: cutters and boats put small teams on cliffs others ignore, then everything lands at
  once on an open beach.
- **Blue** are a Western coalition: palletised airlift, strict timetables, little tolerance for casualties.
- **Black**, *tutta nera*, are fighting to take back what they hold to be their own land, and will burn it before
  handing it over.

Rationing stretches food during a quiet siege, never ammunition in a firefight. That Red beats Blue, Blue beats
Black and Black beats Red is a hope until the tournament tests it.
