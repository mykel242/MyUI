# 12.1 ground truth for MyUI

Verified against `Gethe/wow-ui-source` tag 12.1.0, build **12.1.0.69497**, read from
`Interface/AddOns/Blizzard_APIDocumentationGenerated/`. Re-checked against **12.1.5.70783**
(the live client, 2026-11-14) in R1 — see § 11 for what changed — and against **12.1.7.71423**
(2026-12-12) — see § 14. Nothing here is recalled; every claim cites a file.

Companion to `../_archive/Rebar/API-NOTES-12.1.md`, which covers frame walking, viewport and Edit
Mode. This file covers only the mechanisms the HUD design rests on.

---

## Summary

The handoff's four "sanctioned mechanisms" survive verification with **three corrections**.
Two make the design simpler; one is unresolved and blocks part of SPEC § 3.

| Handoff assumption | Verdict |
|---|---|
| `ColorCurveObject` drives continuous colour | **Confirmed, and better than assumed** — see 1 |
| Inverted `MaskTexture` for the depleted wash | **Wrong mechanism** — no inversion flag exists; use reverse fill — see 3 |
| `RegisterStateDriver` for the low-health state | **Refuted** — no health conditional exists; hook `LowHealthFrame` instead — see 4 |
| CDM at alpha 0 + mirror frames | Present as `Blizzard_CooldownViewer`; not yet examined (v2 / Phase 7) |

---

## 1. The forwarding path is a first-class API, not a workaround

`UnitDocumentation.lua:1431`

```
UnitHealthPercent(unit, usePredicted, curve) -> LuaCurveEvaluatedResult
  SecretWhenCurveSecret = true
  SecretReturns = true
  SecretArguments = "AllowedWhenUntainted"
  "Returns percent of health remaining - can be scaled via a curve for display purposes"
  "If no curve is specified, a floating point percentage value. Else, the result of
   evaluating the curve with the percentage as the input."
```

You hand it a curve and receive the *evaluated result*. The percentage never enters Lua.
This is exactly SPEC § 3's continuous layer, and it is the API's intended use rather than
a clever reading of it.

`UnitPowerPercent` (`UnitDocumentation.lua:2749`) has the same shape — the resource bar
gets the same treatment for free.

Curve construction: `CurveUtil.CreateColorCurve()` (`CurveUtilDocumentation.lua:11`),
then `AddPoint(x, colorRGBA)` or `SetPoints{...}` (`LuaColorCurveObjectAPIDocumentation.lua`).
`LuaCurveObject` is the scalar counterpart for non-colour output.

`SetToDefaults` "resets all state on the curve, and clears the secret values flag" — so a
curve that has touched a secret stays flagged until reset. Build curves once at load, before
any secret reaches them.

---

## 2. Which setters accept a secret from a tainted (addon) caller

This is the load-bearing distinction and it is not uniform. `SimpleRegionAPIDocumentation.lua`,
`SimpleStatusBarAPIDocumentation.lua`.

| Setter | `SecretArguments` | Usable by us? |
|---|---|---|
| `SetAlpha` | `AllowedWhenTainted` | **Yes** — adds `SecretAspect.Alpha` |
| `SetVertexColor` | `AllowedWhenTainted` | **Yes** — adds `VertexColor` + `Alpha` |
| `StatusBar:SetValue` | `AllowedWhenTainted` | **Yes** — adds `SecretAspect.BarValue` |
| `SetScale` | `AllowedWhenUntainted` | **No** |
| `StatusBar:SetColorFill` | `AllowedWhenUntainted` | **No** |

Two consequences:

- **Colour the fill via `bar:GetStatusBarTexture():SetVertexColor(...)`, never `SetColorFill`.**
  The obvious-looking call is the one that refuses us.
- **`SetScale` cannot take a secret.** RULES.md's "size changes require an event" is
  confirmed from the source, not inferred.

---

## 3. There is no mask inversion — use reverse fill instead

SPEC § 3 asks for "a flat wash masked to the **inverse** of the fill."

`SimpleMaskTextureAPI` (`SimpleMaskTextureAPIDocumentation.lua`) declares **zero functions**.
Masking is `AddMaskTexture` / `RemoveMaskTexture` on `SimpleTexture`
(`SimpleTextureAPIDocumentation.lua:10`), with no inversion parameter anywhere in the
generated docs. Inversion would require a texture asset with an inverted alpha channel —
which the design forbids, since it ships no assets.

**Substitute:** a second `StatusBar` with `SetReverseFill(true)`
(`SimpleStatusBarAPIDocumentation.lua:79` documents the getter; the setter is its pair),
fed the same forwarded value, tinted `rgba(242,107,97,α)` with α from a scalar curve.
It occupies exactly the depleted region by construction.

This is strictly better than the spec's mechanism: zero assets, no mask, no inspection,
and the "empty part of the trough" is defined by the same secret value that fills the bar.

---

## 4. No health macro conditional exists. Blizzard's own frame is the event.

SPEC.md § 3's discrete layer hangs on `RegisterStateDriver`. Verified:

- `RegisterStateDriver` is a thin wrapper over `RegisterAttributeDriver`
  (`Blizzard_RestrictedAddOnEnvironment/SecureStateDriver.lua:26`) and resolves values
  through `SecureCmdOptionParse`, which is engine-side and absent from the Lua source.
- `C_Secrets` (`SecretPredicateAPIDocumentation.lua`) is entirely introspection about
  *whether* a value is secret. No comparison, no health predicate.

### Measured on a live client, 2026-08-27

**An unrecognised conditional is ignored, so the clause matches.** `[zzznope]` returns
`hit`; `[nozzznope]` returns `miss`. This is the opposite of what the probe first assumed,
and it matters: "unknown" then produces the same signature as "known and true", so a bare
`[hp<20]` reading `hit` proves nothing at unknown health.

The probe therefore tests numeric candidates as a **complementary pair** — one clause that
must always be false and one that must always be true if the conditional is real:

| Clauses | Unknown | Real |
|---|---|---|
| `[hp<0]` / `[hp<101]` | `hit/hit` | `miss/hit` |

That discriminates at any health. Both baselines are measured with a nonsense conditional
rather than assumed. Result on this client:

```
control: known     [combat] / [nocombat]        miss/hit    --
control: unknown   [zzznope] / [nozzznope]      hit/miss    --
control: unknown n [zzznope<0] / [zzznope<101]  hit/hit     --
hp                 [hp<0] / [hp<101]            hit/hit     not recognised
health             [health<0] / [health<101]    hit/hit     not recognised
hurt, lowhealth                                 hit/miss    not recognised
```

**No health conditional exists.** `RegisterStateDriver` cannot deliver SPEC § 3's state.

### The event source that does exist: `LowHealthFrame`

`Blizzard_FrameXML/Shared/LowHealthFrame.lua`, frame declared in
`Blizzard_FrameXML/Mainline/LowHealthFrame.xml:3` as a named global. It is Blizzard's own
low-health screen flash, and it does exactly what RULES.md forbids us:

```lua
function LowHealthFrameMixin:GetHealthPercent()
    local maxHealth = UnitHealthMax("player")
    if maxHealth <= 0.0 then return 1.0 end
    return UnitHealth("player") / maxHealth
end

function LowHealthFrameMixin:IsAtLowHealth()
    return self:GetHealthPercent() <= self.lowHealthPercentStart   -- .35
end
```

Blizzard's code is untainted and may do that. **We may not copy it — but we may watch the
result.** `HookScript("OnShow", ...)` on `LowHealthFrame` delivers a discrete event at the
moment health crosses the threshold, computed entirely inside Blizzard's own access. We
read no health, compute no percentage, and compare nothing. The threshold is Blizzard's,
never ours.

This satisfies the one principle, but it is **not one of RULES.md's four sanctioned
mechanisms** — it is a fifth. That is a rules amendment and wants sign-off rather than
quiet adoption.

Because it is a real event and not a forwarded secret, everything a driver state could
carry is legal inside it, including the `SetScale` and font-size changes that a forwarded
value can never drive (see § 2).

**What it costs:**

- **Threshold is fixed at 0.35**, not the ~20% SPEC's ticks imply. `lowHealthPercentStart`
  is a frame field, so it is readable but not ours to set.
- **Gated by the `doNotFlashLowHealthWarning` CVar.** If the player has turned the flash
  off, the frame never shows and the event never arrives. `GetCVarBool` is not secret, so
  this is detectable and worth warning about at load.
- **Suppressed while a fullscreen panel is open**, and the same frame is reused for the
  in-combat fullscreen flash. We cannot tell the two apart, but the fullscreen case only
  fires when a fullscreen panel is up, where the HUD is hidden anyway.

### What actually needs the event — two of the three tells, not one

An earlier reading of this claimed a curve could drive the breathe. It cannot. A curve maps
**health to a value**; a breathe maps **time to a value**. Nothing in the curve APIs
oscillates.

| SPEC § 3 tell | Needs an event? |
|---|---|
| Screen-edge hairline appears at alpha 0.35 | **No.** Static appearance, alpha as a function of health — exactly what a curve does. The v1 hairline does not breathe; SPEC defers that to a second driver state that v1 does not ship |
| Health number 12pt → 14pt | **Yes.** `SetScale` is `AllowedWhenUntainted`, and font size is not alpha |
| Health group breathes 1.0 ↔ 0.55 at 1.60s | **Yes.** An `AnimationGroup` has to be started, and only an event can start one |

Substitutes exist for both, and both are visibly worse:

- **Font size** — two stacked FontStrings at 12pt and 14pt, cross-faded by curve-driven
  alpha. Faithful; costs one extra FontString.
- **Breathe** — a permanently animating overlay whose base alpha comes from a curve, so it
  is invisible at full health. But alpha composites *additively*: the overlay can pulse the
  group brighter, never dim it to 0.55 as specified. Dimming would need a backdrop-coloured
  wash over the group, which tints as well as dims because the game background behind it is
  not a fixed colour. There is no faithful alpha-only breathe.

So without an event, one tell ships as specified, one ships with an extra frame, and one
cannot ship at all.

## 6. Audit of shipped unit-frame addons

Four popular addons linted with `rules_lint.py --audit`, 2026-08-27. The portable rules
(R1/R2/R4/R6) say whether an addon still does what 12.1 forbids; the mechanism scan says
whether it has actually adopted the new APIs.

| Addon | TOC | Lua | R1 | R2 | R6 | 12.1 mechanisms |
|---|---|---|---|---|---|---|
| oUF | 120100 | 39 | 1 | 1 | 7 | ColorCurve, ReverseFill, UnitHealthPercent, C_Secrets |
| Plater | 120100 | 185 | 3 | 2 | 39 | ColorCurve, ReverseFill, UnitHealthPercent, C_Secrets |
| Cell | 120005 | 174 | 4 | 0 | 22 | ColorCurve, ReverseFill, UnitPowerPercent, C_Secrets |
| ShadowedUnitFrames | 30300 | 35 | 3 | 6 | 5 | none |

ShadowedUnitFrames is a control: TOC 30300, no 12.1 mechanism anywhere, and `fader.lua:131`
reads `UnitHealth(unit) ~= UnitHealthMax(unit)`. That is the pre-12.1 pattern RULES.md
warns is everywhere, and it is what an untargeted search would have surfaced first.

The remaining hits in the 12.1-aware three are mostly cast and threat code, not health.
**They have all migrated their health paths and none of them hooks `LowHealthFrame`.**

### Three corrections this produced, all to our own code

1. **The namespace is `C_CurveUtil`, not `CurveUtil`.** `CurveUtilDocumentation.lua`
   declares `Namespace = "C_CurveUtil"`. `Guard.ColorCurve` had it wrong and would have
   returned nil on the live client while every offline test passed, because the mock
   encoded the same wrong assumption. Third time that has happened on this project.

2. **The curve input is a fraction, 0..1 — not a percentage.**
   `Blizzard_SharedXMLBase/CurveConstants.lua` builds `ZeroToOne` from `AddPoint(0.0, 0.0)`
   to `AddPoint(1.0, 1.0)`, and `ScaleTo100` exists precisely because the input is not
   already a percentage. SPEC's stops are percentages and must be divided by 100.

3. **`Enum.LuaCurveType.Step` exists**, and it is the piece the design was missing.

### A threshold without a branch — Plater's execute-range technique

`Plater.lua:11693` and `:7120`. A Step curve holding one alpha below a cutoff and another
above it, evaluated against health, yields an alpha that flips at the boundary. It is
forwarded straight to `SetAlpha` and never compared:

```lua
local curve = C_CurveUtil.CreateColorCurve()
curve:SetType(Enum.LuaCurveType.Step)
curve:AddPoint(0,    CreateColor(0, 0, 0, 1))   -- below the cutoff
curve:AddPoint(0.35, CreateColor(0, 0, 0, 0))   -- above it

local _, _, _, a = UnitHealthPercent(unit, true, curve):GetRGBA()
frame:SetAlpha(a)                                -- forwarded, never read
```

Only the alpha channel carries signal; the colour channels are unused. Shipped as
`Guard.StepCurve` and `Guard.AlphaAt`.

### What this does to SPEC § 3

A hard boundary is now expressible with no event at all, which changes the answer recorded
in § 4:

| Tell | With a step curve |
|---|---|
| Screen-edge hairline at 0.35 | Forward the step alpha to `SetAlpha`. Done |
| Number 12pt → 14pt | Two stacked FontStrings, cross-faded by step alpha. The step makes the change instant rather than a fade |
| Breathe 1.0 ↔ 0.55 at 1.60s | Two copies of the health group — one steady, one running a permanent 1.60s alpha animation — cross-faded by step alpha. The animation never starts or stops, so no event is needed to start it |

The cost is duplicated frames for two of the three, and a threshold we choose rather than
Blizzard's 0.35. Against that, hooking `LowHealthFrame` costs a CVar dependency, a fixed
threshold, and a fifth mechanism outside RULES.md.

**Recommendation: step curves.** They stay inside the existing rules, keep the threshold
ours, and are the technique a shipped 12.1 addon already relies on.

## 7. Hiding Blizzard's player frame: rolesets, not Hide()

The design implies a bare screen (the mock's backdrop has no Blizzard UI at all). Most of
that is Edit Mode configuration the player can do: `EditModeAccountSetting` carries
`ShowTargetAndFocus`, `ShowCastBar`, `ShowBuffsAndDebuffs`, `ShowPartyFrames`,
`ShowRaidFrames`, `ShowBossFrames` and more, and each action bar has a `VisibleSetting`.

**There is no setting for the player frame.** Twenty-three `EditModeUnitFrameSetting`
values and thirty-six account settings, and the closest is `HidePortrait`. It is the one
element only an addon can remove — and it sits directly under what Phase 4 draws.

### The technique changed at 12.1

Two approaches in the audited addons, and the split is by TOC version:

```lua
-- ShadowedUnitFrames, TOC 30300 (pre-12.1)
PlayerFrame:UnregisterAllEvents()
PlayerFrame:Hide()

-- oUF, TOC 120100
frame:UnregisterAllEvents()
frame:SetRolesets('alwaysBlocked')     -- and no Hide() at all
```

oUF is the only one of the four claiming 12.1 support, and it **stopped calling `Hide()`**.
That is worth taking seriously as a signal about what still works.

### Why an undefined roleset name is the point

`Frame:IsRolesetFiltered()` is documented as "returns whether this frame is hidden because
of its rolesets being filtered" — the roleset system is a real visibility gate, separate
from `Hide()`. A frame tagged with a roleset that no active UI mode includes is filtered
out and stays hidden.

The Rebar project's note that `"alwaysBlocked"` does not exist in 12.1 is factually correct
— it appears nowhere in the source. But that is not a mistake in oUF: **the name existing
is not required, and its not existing is exactly what makes it work.** Any string no
roleset matches would do; `alwaysBlocked` is a self-documenting one. The real rolesets are
`actionBars, alwaysIncluded, bags, buffs, chat, cooldownViewers, encounterUI,
extraAbilities, microMenu, minimap, objectives, pvp, statusBars, unitFrames, widgets`.

### The one thing to verify in game before Phase 4 relies on it

`SetRolesets` is declared `IsProtectedFunction = true`
(`SimpleFrameAPIDocumentation.lua:1458`), and `PlayerFrame` is a protected frame. oUF calls
it unprotected, with no pcall and no version guard, which suggests it is permitted in
practice — but that is inference from someone else's shipping code, not something read off
the API. **Test it before building on it.**

## 8. Two things Plater turned up that Phase 4 should use

Plater replaces nameplates, not unit frames, so it never touches `PlayerFrame` and has
nothing to say about § 0. But it carries 452 `IS_WOW_PROJECT_MIDNIGHT` branches and a
2,865-line `unitframe_midnight.lua` gated on `IsMidnightWowAPI()` — the closest thing to a
reference implementation of a 12.1 health bar in the audited set. Two findings.

### 8a. The engine animates the bar for you

```lua
StatusBar:SetValue(value, interpolation)
StatusBar:SetMinMaxValues(min, max, interpolation)
```

`SimpleStatusBarAPIDocumentation.lua` declares the second argument
`{ Name = "interpolation", Type = "StatusBarInterpolation", NeverSecret = true,
Default = "Immediate" }`, and the enum has two values: `Immediate` and
`ExponentialEaseOut`.

**A smooth health bar therefore needs no OnUpdate, no manual lerp, and no arithmetic on the
value.** You forward the secret to `SetValue` and name an easing; the engine does the rest.
That matters twice over here — RULES.md permits exactly one `OnUpdate` and it is already
spent on cursor proximity and the peek clock.

### 8b. `UnitHealPredictionCalculator` does the arithmetic inside the engine

```lua
UnitGetDetailedHealPrediction(unit, healerUnit, calculator)
calculator:SetMaximumHealthMode(Enum.UnitMaximumHealthMode.Default)
calculator:SetDamageAbsorbClampMode(Enum.UnitDamageAbsorbClampMode.MaximumHealth)

calculator:EvaluateCurrentHealthPercent(curve)   -- curve in, evaluated result out
calculator:EvaluateMissingHealthPercent(curve)
calculator:GetCurrentHealth()  GetMissingHealth()  GetMaximumDamageAbsorbs()
calculator:GetDamageAbsorbs()  GetHealAbsorbs()   GetIncomingHeals()
```

Every clamp, absorb and percentage is computed engine-side against configured modes, and
handed back. Plater has **migrated to it**: the direct `UnitHealth` / `UnitHealthPercent`
reads in `SetUnit` are commented out and the calculator replaced them.

`EvaluateMissingHealthPercent(curve)` is worth flagging specifically. SPEC § 3's wash
occupies "only the empty part of the trough", and this is a first-class API for exactly
that quantity, with a curve evaluator on it. The reverse-fill substitute in § 3 above still
works and needs no extra call; this is the alternative if the wash ever needs to account
for absorbs.

**The returns are secret.** The accessors carry no `SecretReturns` flag, which was worth
being careful about — and Cell settles it in a source comment:

> 12.0.5 secret-safe formatters. HealPredictionCalculator returns secret numbers even in
> normal gameplay; Lua arithmetic and comparisons throw.

So treat every value the calculator hands back as secret and route it through `Guard.Send`.

## 9. How to *display* a secret number

SPEC § 2 puts a health number left of the bar group. The value is secret, so it cannot be
concatenated or compared — but it can be formatted.

Cell, continuing the comment above: *"Values go through calculator methods and
**C-implemented pass-throughs (string.format, AbbreviateNumbers, BreakUpLargeNumbers)**."*

oUF reaches the same place independently, in `elements/tags.lua`:

```lua
return string.format('%d', UnitHealthPercent(u, true, CurveConstants.ScaleTo100))
```

Two addons, arrived at separately: **`string.format` is a legal pass-through.** It is
C-implemented, so it never performs Lua arithmetic on the value. `AbbreviateNumbers` and
`BreakUpLargeNumbers` are the same. That is the whole answer to the health number.

Cell also builds its own scaling curves rather than relying on `CurveConstants`:

```lua
local c = C_CurveUtil.CreateCurve()
c:AddPoint(0.0, 0.0)
c:AddPoint(1.0, 100.0)     -- and a 0 -> -100 variant for missing health
```

## 10. Three techniques for hiding a Blizzard frame, and they are dated

| Addon | TOC | Technique |
|---|---|---|
| ShadowedUnitFrames | 30300 | `UnregisterAllEvents()` + `Hide()` |
| Cell | 120005 | `UnregisterAllEvents()` + `Hide()` + `SetParent(hiddenParent)` — a hidden frame it creates, credited to ElvUI |
| oUF | 120100 | `UnregisterAllEvents()` + `SetRolesets(...)`, and **no `Hide()` at all** |

The progression tracks the TOC versions, which is the useful part: the newest one stopped
calling `Hide()`. Note also that `SetParent` is what `Enum.ForbiddenAspect.ChangeParent`
guards, so the reparent route is only available on frames carrying no such aspect — the
Rebar audit found none in 625 frames, but that is a measurement, not a guarantee.

Neither Cell nor Plater hides the player frame; both are party/raid/nameplate addons. oUF
is the only one of the four that does.

## 5. Cooldown Manager

## 5. Cooldown Manager

`Interface/AddOns/Blizzard_CooldownViewer` (and `Blizzard_CooldownBroadcaster`) exist.
Not examined — Phase 7 / v2.

## 11. Patch check: 12.1.0.69497 → 12.1.5.70783 (R1, 2026-11-14)

The client patched during the August–November pause. `Rebar/reference/wow-ui-source` is
now tag 12.1.5 (build matches the client exactly); 12.1.0 is kept beside it as
`wow-ui-source-12.1.0` for diffing.

**Method.** Every file in `Blizzard_APIDocumentationGenerated` was loaded and flattened to
one normalised line per function, event, callback and table, then the two builds were
diffed: **10 removed, 142 added, 151 changed**. Those were intersected with the API surface
actually in use — every widget method, `C_` call, global function, event string and enum
in MyUI (`main` and `wip/aug28`) and the Rebar addon — plus every API named in this file
and in `../Rebar/API-NOTES-12.1.md`. Blizzard frames and functions we reference by name
were checked for removal and their defining files diffed.

### Result: nothing we call changed

- No API MyUI or Rebar calls was removed, and none changed signature, return types or
  secrecy flags. All 65 events we register exist with unchanged payloads.
- The three sanctioned sinks in `Guard.lua` (`SetAlpha`, `SetVertexColor`, `SetValue`)
  are unchanged, down to the cited line numbers.
- `Blizzard_EditMode` is byte-identical — nothing for Rebar. `LowHealthFrame`'s source is
  unchanged (§ 4). `SetRolesets` and `IsRolesetFiltered` are unchanged (§ 7).
- `ColorCurveObject`, reverse fill, `UnitHealthPercent`, `UnitHealPredictionCalculator`
  and `C_Secrets` are unchanged (§ 1, 3, 8, 9).

### Changes that touch our surface — no action now

1. **Forbidden-aspect checks on 56 widget methods.** `ChecksForbiddenAspects` is new on,
   among ours, `Texture:SetColorTexture`, `AnimationGroup:CreateAnimation`,
   `Animation/AnimationGroup:IsPlaying` and `Animation:SetParent`. Four aspects are new:
   `SetTexture`, `QueryRotation`, `QueryAnimationProgress`, `AddAnimations`. A check only
   bites on an object carrying that aspect; MyUI calls these on its own objects only. If
   we ever call them on a Blizzard object, check `HasAnyForbiddenAspects()` first.
2. **`C_Roleset.ApplyRolesetFilters`** is now `HasRestrictions`: "Blocked for tainted
   callers while in combat lockdown." Consistent with RULES (screen-clearing is
   out-of-combat only); worth knowing for § 7 and SPEC § 11.

### Heads-up for later phases (not yet used)

3. **Cooldown frames:** `SetCooldown`, `SetCooldownDuration`,
   `SetCooldownFromDurationObject`, `SetCooldownFromExpirationTime`, `SetCooldownUNIX`
   and `Clear` are now `IsProtectedFunction`. That is the same flag `Show`/`SetPoint`
   carry — restricted on protected frames in combat — so MyUI's own insecure cooldown
   cells (SPEC § 5, Phase 7) should be unaffected. **Verify in Phase 7.** Duration
   arguments are retyped `DurationSeconds` → `Seconds` (same value, new name).
   `Blizzard_CooldownViewer` changed in five files; re-read it before Phase 7.
4. **`UNIT_COMBAT`'s `amount` is now `SecretValue`.** Forward it; never inspect it.
5. `UnitCastingInfo` / `UnitChannelInfo` and the `UNIT_SPELLCAST_*` events type
   `castBarID` as `UnitCastBarID` rather than `number`.

### FrameXML changes that matter for the replacements (SPEC § 10–13)

6. **Chat:** chat tabs, the menu button and the voice buttons gained looping
   `FlashAnim` alpha animations (`FloatingChatFrame.xml`, `FloatingChatFrameVoiceChat.xml`).
   They animate child textures, not the tab itself, but check in R5 that the Chat
   module's quieting does not fight them.
7. **Minimap:** `MinimapCluster` gained a `PlayerCoords` child (`MinimapPlayerCoordsMixin`,
   below the map). One more element for § 10 to clear.
8. **Lua library:** new `math.clamp/lerp/round/sign/...`, `table.count/keys/values/contains`,
   `string.contains`; FrameXML's `Round`, `Clamp`, `Lerp` are now aliases of them.
   `C_TableUtil` and `C_StringUtil.trim` were removed. MyUI uses none of these — and the
   test mock does not provide them, so do not start without shimming the mock.

---

## 12. Replacing the chat log: the focus override is supported, and `ActivateChat` drops it

Verified in `Blizzard_ChatFrameBase` at 12.1.0.69497, and confirmed in game with a
stack trace on 2026-08-28.

### The override is a real extension point

| | |
|---|---|
| `ChatFrameUtil.SetChatFocusOverride(editBox)` | `ChatFrameUtil.lua:104` |
| `ChatFrameUtil.OpenChat` consults it **first** | `ChatFrameUtil.lua:367` |
| `ChatFrameUtil.ChooseBoxForSend` never returns it | `ChatFrameUtil.lua:490` |

`Blizzard_Communities` uses the same mechanism for its own chat, which is what makes it
an extension point rather than a trick. The `ENTER` binding is `ChatFrameUtil.OpenChat(nil)`
(`Bindings_Standard.xml:109`), so `chatFrame` is nil and the override branch is taken.

### `supportsSlashCommands` is why the chat frame must be hidden, never removed

`OpenChat` only honours the override when `CHAT_FOCUS_OVERRIDE.supportsSlashCommands` is
true **or** the text does not begin with `/`. Setting it false — as Communities does —
means every slash command falls through to Blizzard's real edit box. Setting it true would
mean owning slash-command routing for the whole game, which is exactly the pipeline
replacement that makes other chat addons fragile.

### `ActivateChat` clears the override, by design

```lua
function ChatFrameUtil.ActivateChat(editBox)          -- ChatFrameUtil.lua:449
    if ( editBox.disableActivate ) then return end
    ChatFrameUtil.ClearChatFocusOverride();           -- :454
```

Nothing else in `Interface/` writes `CHAT_FOCUS_OVERRIDE` except this and the file-load
line. So an override installs, verifies, and is silently gone later — which is exactly how
this presented in game, twice, before a hook on `ClearChatFocusOverride` named the caller:

```
[C]: in function 'ClearChatFocusOverride'
ChatFrameUtil.lua:454: in function 'ActivateChat'
ChatFrameUtil.lua:407: in function 'OpenChat'
[OPENCHATSLASH]:1
```

**Pressing `/` is the trigger.** The fall-through we deliberately asked for activates
Blizzard's box, and activation drops the override — their semantics are "whoever was just
activated owns focus".

**Consequence:** an addon holding the override must re-assert it after every activation.
Do it on the next frame rather than inside the hook — the clear is the first step of an
activation that has not finished, and re-claiming mid-teardown fights a frame still putting
itself away. `MyUI/Chat.lua` hooks `ClearChatFocusOverride`, re-asserts through
`C_Timer.After(0)`, and skips the re-assert if someone else legitimately holds it.

**The reference source cannot answer this on its own.** Reading it tells you the override
exists and who clears it, but not that ordinary play calls that clearer constantly. Only
the hook did.

---

## 13. Edit Mode's "Frames" checkboxes do not hide anything in play (R3b, 2026-11-14)

SPEC § 11 says target frame, cast bar, buffs, party and raid frames are things "the player
already turns off in Edit Mode, and MyUI's layout does it for them." Read against the source,
that is not what those settings are.

`ShowTargetAndFocus`, `ShowCastBar`, `ShowBuffsAndDebuffs` and their siblings are
**account settings that show a frame while Edit Mode is open, so it can be positioned**:

- `EditModeAccountSettingsMixin:RefreshTargetAndFocus` (`Blizzard_EditMode/Shared/
  EditModeManager.lua:1932`) targets *yourself* so the target frame appears, and highlights it.
- `RefreshCastBar` (`:2206`) sets `PlayerCastingBarFrame.isInEditMode` and highlights it.

They are previews, not gameplay visibility. What Edit Mode *can* hide in play is the action
bars (`VisibleSetting`: always / in combat / out of combat / hidden). So a `MyUI` layout clears
the bars and nothing else; the target and focus frames, cast bar and buffs each need their own
technique, decided per frame like the player frame.

**Probed in game, 2026-11-14 18:18, 12.1.5.70783: the roleset filter does not hide
`PlayerFrame`.** `SetRolesets("myuiCleared")` succeeded out of combat, but
`IsRolesetFiltered()` stayed false and the frame stayed visible; no UI mode was active
(`GetActiveBlockedRolesets()` empty). Put back to `unitFrames` cleanly, no errors. An unknown
roleset is only filtered when a mode's allowlist is active — so oUF's `'alwaysBlocked'` does
not hide anything either, it only stops Blizzard's modes from *showing* the frame. SPEC § 11's
"filtered" technique is dead for normal play.

Two more facts for that decision:

- **No `GetRolesets`.** Only `SetRolesets`, `AddRoleset` and `IsRolesetFiltered`. Restoring a
  frame means knowing its XML roleset (`PlayerFrame.xml`: `unitFrames`).
- **`C_Roleset.ApplyRolesetFilters` belongs to `UIModeManagerMixin`** (`Blizzard_UIModes`),
  which recomputes and reapplies the global filter whenever a mode is pushed or popped, and
  applies `{}`/`{}` when none is. An addon calling it directly would be overwritten, and
  calling the manager's methods would taint it. Neither is a route.

## 14. Patch check: 12.1.5.70783 → 12.1.7.71423 (2026-12-12)

The live client is 12.1.7.71319. Rebar was archived on 2026-11-14, so the reference now lives at
`~/Development/_archive/Rebar/reference/`: `wow-ui-source` is tag 12.1.7 (build 71423, one
hotfix ahead of the client), and 12.1.5 and 12.1.0 are kept beside it for diffing. The bump to
TOC `120107` rests on this section. **It has not been run in game yet.**

**Method.** As in § 11: every file in `Blizzard_APIDocumentationGenerated` (623 → 650) was
loaded and flattened to one normalised line per function, event, callback and table, then the
two builds were diffed: **18 removed, 377 added, 211 changed**. That was intersected with the
API surface MyUI and MyUI_Test use: every `C_` call, widget method (matched by name on any
object, so it over-counts), global function, event string and enum. That came to 295 entries,
49 of them events. Blizzard frames and functions MyUI names were checked for removal.

### Result: nothing MyUI calls was removed, three entries changed

1. **`PLAYER_LEVEL_UP`** gains a tenth payload field, `spiritDelta`, appended. `Bars.lua`
   reads only the event name.
2. **`GetFrameStrata` can now return a secret.** It carries
   `SecretReturnsForAspect = FrameStrata`, and `SetFrameStrata` went from
   `SecretArguments = NotAllowed` to `AllowedWhenUntainted`, adding that aspect. A frame
   whose strata a secure caller set from a secret value now reports a secret strata. MyUI
   sets strata only with literals on its own frames. It reads strata off Blizzard frames
   only in diagnostics: the `Actions.lua` probe and `Outline.lua`, which `tostring()` the
   result. `Commands.lua` already goes through `Compat.Get`. If a diagnostic ever errors on
   a secret strata, route it the same way.
3. **The `Guard.lua` sinks hold.** All six keep `SecretArguments = "AllowedWhenTainted"`.
   `SimpleRegionAPIDocumentation.lua` and `SimpleFontStringAPIDocumentation.lua` are
   byte-identical. In `SimpleStatusBarAPIDocumentation.lua`, `SetValue` moved from line 355 to
   356 because `GetTimerDuration` gained a forbidden-aspect check (`QueryTimerDuration`); the
   cite is updated. MyUI calls `SetTimerDuration`, not the getter.

Also checked: all 53 Blizzard frames and functions MyUI names are still defined, including the
`CompactRaidFrameManager_Expand`/`_Collapse` hook targets, `ChatFrame_SetChatFocusOverride`
and the chat buttons `Stow.lua` quiets. `LowHealthFrame`'s source is unchanged (§ 4).

### Changed around us — check in game

4. **Edit Mode is no longer byte-identical** (it was in § 11). `EditModeManager.lua` changed by
   about 370 lines: the bottom action bars can now stack relative to the first bar
   (`ACTION_BARS_RELATIVE_TO_BASE_POSITIONING`), and `EDIT_MODE_LAYOUTS_UPDATED` wraps
   `UpdateLayoutInfo` in a `pcall`. MyUI uses only `C_EditMode.GetLayouts`, `SaveLayouts`
   and `SetActiveLayout`, which are unchanged. Clear's save-and-restore of the `MyUI` layout
   is the thing to watch.
5. **FrameXML: 753 files changed**, among them the action bars, chat frames, unit frames,
   objective tracker, minimap, buff frame and cooldown viewer. They were not read line by
   line. The capture harness, run against the shots approved on 12.1.5, is the check.

### Heads-up for later phases (not yet used)

6. **`ScriptedInput`** is a new forbidden aspect on `FocusEnter`, `FocusExit`, `MouseDown` and
   `MouseUp`.
7. **`C_UnitAuras.GetUnitAuras`** drops the blanket `Secret = true` and keeps
   `ConditionalSecretContents`. **`C_ActionBar.FindSpellActionButtons`,
   `HasSpellActionButtons` and `IsOnBarOrSpecialBar`** now return secrets.
8. All of `C_Intl` and `C_Spell.IsSpellCrowdControl` went from `AllowedWhenTainted` to
   `AllowedWhenUntainted`: an addon can no longer pass them a secret.
