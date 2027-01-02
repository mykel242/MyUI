# MyUI

A World of Warcraft HUD built on one premise: **at rest, the screen is the game.**
Nothing is permanent. The bar, frames and panels are summoned by cursor proximity, a held
modifier, a state change or a key, and fade back when that stops being true. What happened
while you weren't looking arrives as a toast and waits in a history.

Retail only: **Midnight 12.1.7**, TOC `120107`. There is no Classic version; the curve APIs
and Cooldown Manager it relies on don't exist there.

The design lives in `design/current/`. `SPEC.md` is authoritative for every colour, alpha,
size and timing; the HTML mock beside it holds rejected explorations and is not a reference.

## Install

Download `MyUI-<version>.zip` from the
[GitHub releases](https://github.com/mykel242/MyUI/releases) and unzip it into
`World of Warcraft/_retail_/Interface/AddOns/`, so the folder is `AddOns/MyUI/MyUI.toc`.

| Track | Where | Tag | For |
|---|---|---|---|
| **Release** | GitHub (Latest) and Forgejo | `vX.Y.Z` | everyone |
| **Beta** | GitHub prereleases and Forgejo; newest 10 kept | `vX.Y.Z-N-g<sha>` | test players; one per merge to `main` |
| **PR build** | Forgejo only; deleted when the PR closes | `pr<N>-<sha>` | the author, testing a branch |

Betas and PR builds also carry `MyUI_Test-<version>.zip`, the in-game test harness. It is
for test kits only and never needed to play.

An addon manager such as InterWoven can follow any track. A new or changed file is picked up
by `/reload`; no restart is needed.

## What it replaces

Each replacement is a switch: `/myui features` shows them as a panel, `/myui override` as a
list. Off means Blizzard's own. A switch steps aside by itself when a well-known addon for the
same job is loaded (Bartender4, Details, ElvUI and so on).

| Switch | MyUI's version |
|---|---|
| Notifications | loot, mail, quests and gains as cards, kept in a list |
| Quests | progress as cards; the list on a key, by kind, with the delve or dungeon you are in |
| Chat | MyUI's chat panel in place of Blizzard's |
| Who's Online | friends and guild online, on a key; a card as they come on |
| Map | out of the corner; the map on a key |
| Buffs and Debuffs | buffs on peek; debuffs beside the bar |
| Cast Bar | shown only while casting |
| Cooldown Manager | beside the bar, with it |
| Menu and Bags | on peek |
| Damage Meter | on peek |
| Action Bars | one row; pages on modifiers |
| Player, Target and Focus | MyUI's strips |
| Party and Raid | MyUI's group frames, per role |

Keys for peek, the panels (Notifications, Quests, Chat, Who's Online, Map, MyUI Home), reply
to a whisper, name what's under the cursor and the debug report are under
**Key Bindings → MyUI**.

### Settings

In MyUI home, a feature's switch turns it on or off and its name opens its settings:

- **Show:** Always, Hide in Combat, or Only When Opened.
- **Size:** Small, Medium or Large.
- Some have more: which loot gets a card, the party's layout, where the health percent sits.

### Appearance

The last row of MyUI home opens the Appearance page. A change shows at once.

- **Palette:** Paper (light, the default), Graphite, Nord, Gruvbox, Catppuccin, Solarized.
- **Font:** Open Sans (the default), Roboto, Inter, Carlito.
- **Text size**, apart from the size of each panel.
- **Corners** soft or square, and how solid the **panel background** is.

Panels and cards follow the palette. What is drawn straight on the world, such as health bars,
stays light on any palette so it can be read there.

### Edit Mode layout

MyUI builds its own Edit Mode layout, one per screen size (Wide, Standard, Compact), as a
character layout so the account's few slots stay free. `/myui layout use` puts this spec on
it. If another setup later switches the spec to a different layout, MyUI asks once per login
to put its own back (`/myui layout keep ask|auto|off`). A layout you pick in Edit Mode is your
choice for that spec, and when an InterWoven kit sets the layout itself, MyUI leaves it alone.

## The one rule

> **Forwarding a secret value is legal. Inspecting one is not.**

On 12.1 a protected value may be handed to a widget setter or mapped through a curve. It may
never be read into a Lua variable that is then compared, measured, sorted or used in
arithmetic. Most published addon code predates 12.1 and does exactly that: it reads health,
computes a percentage, and branches on a threshold. That fails as taint in a raid, not as a
wrong-looking frame on a dummy.

Two halves enforce it:

- **`MyUI/Guard.lua`** at runtime. `Guard.Send` is the only sanctioned way to hand a value to
  a widget, and it refuses any sink not verified to accept a secret.
- **`rules_lint.py`** in the source: static rules, including no arithmetic on a unit value
  anywhere.

## Commands

`/myui help` lists everything, `/mui` is an alias, and any unambiguous prefix works. The
ones used most:

```
/myui features        the switches as a panel
/myui override        the switches as a list: <name> on|off
/myui layout          preview the layout | use | keep ask|auto|off
/myui place           where a part goes, per character and screen size
/myui profile         layout profiles: list | <name> | save <name> | delete <name>
/myui center          the notification history
/myui quests          the quest list
/myui social          who's online
/myui map             the map on a key
/myui group           group frames per role: combat | hover | always
/myui restore         put back everything MyUI cleared
/myui report          a debug report into SavedVariables (its key also reloads)
/myui copy            the last output in a selectable window
/myui dev             the debug log
```

Every command's output is also written to `MyUIDB.lastOutput` without colour codes, so after
a `/reload` it can be read from `WTF/Account/<account>/SavedVariables/MyUI.lua`.

## Repository

```
MyUI/              the addon (Core, Guard, Reveal, Summon, Switches, Clear, Keep, ...)
MyUI_Test/         in-game test suites and screenshot harness; ships as its own zip
design/current/    SPEC, PLAN, RULES and decision records
test/              offline tests against a 12.1 mock (secrets throw, setters enforce taint)
tools/             release.sh, ci.sh, toc/dependency checks, screenshot diffing
rules_lint.py      the static compliance scan
smoke.sh           every check that runs without the client
API-NOTES-12.1.md  verified 12.1 behaviour, with citations
STATUS.md          where things stand
```

## Development

Needs `luajit` (Lua 5.1, as the client uses) and Python 3, nothing else.

```sh
./smoke.sh                     # everything below, plus toc and dependency checks
cd test && luajit run_tests.lua
python3 rules_lint.py
python3 test/test_lint.py
```

The offline suite cannot see a frame in the wrong place; `/myui test` runs the in-game
checklist, and `MyUI_Test` runs suites that set states from code and take screenshots.

Work goes through pull requests on Forgejo, which push-mirrors to GitHub:

- **A pull request** runs `tools/ci.sh` and publishes a PR build.
- **A merge to `main`** publishes a beta.
- **A `vX.Y.Z` tag** publishes a release.

`tools/release.sh` makes every build, in CI or by hand (`--dry-run` builds the zips without
uploading). It takes the version from git and never from a hand edit.

## License

MIT; see `LICENSE`. The fonts in `MyUI/Fonts` are their authors', under the SIL Open Font
License beside each.
