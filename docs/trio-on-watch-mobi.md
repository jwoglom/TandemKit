# Tandem Mobi on Trio on Watch: what it would take

Investigation, 2026-12-11. Contributor-facing. Nothing here is built or tested.

Sources read: dnzxy/Trio `feat/trio-on-watch` @ `ffa2351` (its `docs/trio-on-watch/`, `Trio Watch App Extension/Loan/`,
`Trio/Sources/Services/WatchManager/`), dnzxy/MedtrumKit `feat/trio-on-watch` @ `4688245`, dnzxy/LoopKit
`feat/trio-on-watch` (LoopKit#687), this repo at `3c683f1`, and jwoglom-osaid/Trio `dev` (the Trio fork that embeds
TandemKit).

## How Trio on Watch works

The watch does not stay in touch with the pump through the phone. The phone **lends** the pump to the watch:

1. The phone stops commanding the pump, cancels its temp basal and calls `releaseControl()`.
2. It exports the pump manager's state (`exportConfiguration()`) in a grant.
3. The watch builds its own pump manager from that export (`init(adopting:localState:)`), takes control and loops on
   its own.
4. When the loan ends, the watch releases and sends its records back. The phone merges them, takes control again, and
   checks the pump's delivered total against what it was told (the "odometer audit").

The kit has to provide most of the safety. In v1 the scope is Omnipod DASH. Medtrum was added later, and it is the
template for a second pump.

A pump kit must give the watch host (`LoanPump` in `WatchLoanPump.swift`) and the phone (`LoanablePump` in
`WatchLoanPumpAdapter.swift`):

| Requirement | Purpose |
|---|---|
| `DeviceConfigurationSharing`: `exportConfiguration()`, `init(adopting:localState:)`, `localState` | Move the pump to the watch, without what is local to one device |
| `ExclusiveDeviceControl`: `releaseControl()`, `takeControl()`, `isControlReleased`, `isControlReady`, `takeControlNeedsSearch` | One commander at a time, persisted |
| `takeControl(supersedingAnotherControllerUntil:)`, `takeControlLiftingRefusal()`, `stopSupersedingAnotherController()` | The phone's Take Back while the watch may still be alive |
| `refusesSessions`, `foreignSessionDetectedAt` | Detect that another controller used the pump, then send nothing more (fail closed) |
| `PumpDeliveryOdometer`: `deliveredUnits`, `deliveryPulseUnits`, `refreshDeliveredUnits()`, `bolusUnderWayEndsAt` | The audit at Take Back |
| `deliveryStartedAt`, `deliveryEndsAt`, `deliveredUnitsAreFinal` | Audit window, "ends within 6 h" warning, fault state |
| `readStatusIfOlder(than:)`, `releaseLink()` | Short status reads in a background wake, and dropping the link afterwards |
| Builds for watchOS without LoopKitUI | LoopKit-watchOS (LoopKit#687) |

For Medtrum this took about 1,750 lines in the kit (`MedtrumPumpManager+DeviceHandoff.swift`, about 500 lines plus
tests), five follow-up fixes, and Trio-side branches on `pluginIdentifier` in roughly six places.

## Step 0: TandemKit is not in that Trio tree

dnzxy's branch tracks nightscout/Trio `dev`, which has no TandemKit submodule. TandemKit is wired in on
jwoglom-osaid/Trio `dev`:
- the submodule;
- `DeviceCatalog` (the "Tandem Mobi (Beta)" entry);
- `DeviceDataManager` (reservoir);
- `AlertCatalogRegistry`;
- the project's framework embed.

That has to be merged with `feat/trio-on-watch` first. The watch branch's `TandemKitAlertEmissionTests` also says
TandemKit issues no LoopKit alerts, which is stale now (see "LoopKit alerts" in `CLAUDE.md`).

## Work in TandemKit

### A. Build for watchOS (small)

- **New target.** Add a `TandemKit-watchOS` framework target with TandemCore and the driver (`PumpManager/`,
  `State/`) and no TandemKitUI. It links LoopKit-watchOS and builds for `arm64_32`. Today the project builds only for
  `iphoneos` / `iphonesimulator`.
- **`TandemPumpManager.swift`.** The lifecycle observers are under `#if canImport(UIKit)`, which is true on watchOS,
  but `UIApplication.didEnterBackgroundNotification` doesn't exist there. Change it to `#if os(iOS)`.
- **`TandemSilentToneManager`.**
  - It is created unconditionally (`TandemPumpManager.swift:210`).
  - It anchors its bundle on `TandemUICoordinator`.
  - The silent-audio keep-alive has no place on a watch.
  - Fix: exclude it on watchOS.
- **`TandemCore/Common/Extensions/String.swift`.** It anchors localization on `TandemKitHUDProvider`, a UI class, under
  `canImport(SwiftUI)`. It needs a non-UI anchor.
- **Dependencies.** Check that SwiftECC and BigInt build for watchOS. Pairing never runs on the watch, but TandemCore
  links them.
- **`arm64_32` audit.** UInt32 values are converted to `Int` (`CreateIDP.swift:33`, `SetMaxBasalLimit.swift:20`, and
  the other 270-odd `readUint32` call sites, which have not been checked). The watch branch's own rule V3-3 asks for
  fixed-width integers on the watch path.

### B. Connecting from a second device (medium; needs hardware)

- **Reconnecting is cheap.** With a derived secret, authentication is only `Jpake3SessionKey` and
  `Jpake4KeyConfirmation`: HKDF and HMAC on a fresh server nonce, with no elliptic-curve math. Any central that holds
  `derivedSecret` can authenticate.
- **What isn't known:**
  - whether the pump accepts that from a different central;
  - whether a Mobi accepts a second central while the first is connected.
- **Export without the Bluetooth identity.** `peripheralUuid` is a per-device CoreBluetooth identifier, so the export
  must leave it out, the same way Medtrum leaves out `peripheralIdentifier`. The watch has to find the pump by
  scanning, by serial or advertised name, not by the phone's UUID. Its own handle then goes in `localState`.
  `takeControlNeedsSearch` is true until the watch has one, since scanning works only in the foreground.
- **`derivedSecret` handling.**
  - It is stored in plain form in `rawValue`, and the grant would carry it over WatchConnectivity.
  - It is also printed into the debug description (`PumpState.swift:117`). That should be fixed regardless.

### C. Connect on demand (large)

The driver assumes a process that stays alive with a long-lived link:
- auto-reconnect with backoff;
- reconnect after link loss;
- `PumpTelemetryScheduler` timers;
- pump notifications (qualifying events) that start reads;
- a silent audio tone to stay alive in the background.

On watchOS, every notification on an open link wakes the app. Medtrum's fork found that "an open link wakes the watch
app every few seconds until watchOS cuts its Bluetooth links". Background wakes ride on the G7 reading, about every 5
minutes, with a short budget.

What is needed:
- A `setConnectsOnDemand(true)` mode:
  - connect and authenticate inside the cycle;
  - do the reads and the command;
  - drop the link (`releaseLink()`);
  - no reconnect loop, telemetry timers or silent tone.
- A sync trimmed to what fits in the window. `syncPumpData` today makes about 10 sequential reads (time since reset,
  reservoir, battery, `CurrentBolusStatus`, `CurrentBasalStatus`, IOB, notifications, CGM session), plus the daily
  settings, plus a history tick with two clock reads for an anchor. While `awaitsHistoryBoluses` holds, it waits for
  that tick.
- A shorter response timeout on the watch. One unanswered request costs 30 s (`responseTimeout`).
- Measurements, as the watch branch's E5 does for DASH: whether connect, auth, sync and a `SetTempRate` with its
  readback fit in a wake.
- The watch branch never relies on StartDelay connects (V3-10). TandemKit doesn't use them either.

### D. Hand-off, detecting another controller, odometer (large; the safety core)

**Release and take.**
- **`releaseControl()`:**
  - refuses while a bolus runs or delivery is uncertain;
  - finalizes the held temp basal at the release (cut at segment changes as usual) and reports it;
  - persists `controlReleased`;
  - disconnects and stops reconnecting.
- **Commands while released.** Every command path refuses while released or refusing, `syncBasalRateSchedule`,
  `writePumpTime`, the cartridge wizard and alert acknowledgement included.
- **A take** starts this manager's dose booking afresh, as Medtrum's does.

**Detecting another controller.** Tandem has better evidence than Medtrum:
- `bolusId` and `tempRateId` are pump counters;
- every record has a history sequence number.

At each connect, before any command, compare the following against what this manager last knew. Anything new that
this manager didn't command means another controller ran the pump:
- `LastBolusStatus` / `CurrentBolusStatus` `bolusId`;
- the temp's `tempRateId`;
- the history's newest sequence number with the record types in between.

**Pump-started boluses.** Unlike a pod or patch, a Tandem pump starts boluses itself: the quick bolus button and the
t:slim screen.
- `BolusSource` tells `quickBolus` / `gui` from `bluetoothRemoteBolus`. Only a Bluetooth bolus (or temp, or
  suspend) that isn't ours is foreign.
- A quick bolus is the user's and is reported as now.
- The quick bolus button should stay off for a loan unless that is decided otherwise.
- Tandem's own app (Mobi app / t:connect) is a third possible controller. It is detected the same way.

**Recommendation.** Fail closed as OmnipodKit and MedtrumKit do (`refusesSessions`, nothing sent), with the
superseding window for the phone's Take Back. Hardware has to show what a Mobi does when two centrals both hold the
secret.

**Odometer.** Tandem has no pulse-level delivered total:
- `InsulinStatus.currentInsulinAmount` is whole units;
- the Mobi reservoir is estimated.

The exact total is in history: `BolusCompleted.insulinDelivered` and the `BasalDelivery` cycles between two sequence
numbers. So `PumpDeliveryOdometer` would be history-derived: the delivered total since the release's sequence number,
with `deliveryPulseUnits` the pump's resolution. `refreshDeliveredUnits()` then means a history read, which does not
fit a watch wake. On the phone at Take Back it fits.
- `deliveryStartedAt` / `deliveryEndsAt`: cartridge fill to its rated use (Mobi), or nil, which the host treats as no
  limit.
- `deliveredUnitsAreFinal`: a malfunction.

### E. Two managers, one history (large; double-counting risk)

This is the part with no counterpart in OmnipodKit or MedtrumKit. They book only what they command. TandemKit also
reports from the pump's history:
- pump-UI and lost-acknowledgement boluses;
- extended parts;
- suspends and resumes it didn't command;
- basal reconciliation corrections.

Its per-manager state decides what counts as already reported: `BolusReportLedger`, `ReportedBasalLedger`,
`HistoryBackfillState` floors and `reconciledThrough`, `lastTempRateEventRaw`, `pumpClockAnchors`,
`DeliveryTransitionLedger`, `HeldHistoryLedger`, `trackingSince`.

After a loan the phone's ledgers don't contain the watch's doses. Its next history pass would then:
- **Boluses and temps:** report the watch's boluses and temps from history. They are keyed on `bolusId` /
  `tempRateId`, the same keys the watch's live reports used when the serial was known, so Trio's merge by sync
  identifier should drop the copies. This needs verifying.
- **Basal corrections:** find the pump's `BasalDelivery` chunks during the loan differing from H (the phone's view
  has the schedule). It would then report corrections at the pump's rate over the watch's temps under different
  `raw`s, which over-counts basal.
- **Uncommanded transitions:** report suspends, resumes or temp ends the watch commanded as uncommanded ones.

Two designs:

1. **Floor at take.** At `takeControl` the phone sets a history floor at the pump's newest record (the
   `preServiceThroughSequenceNum` mechanism setup already uses). It reports nothing from the loan and relies on the
   watch's records plus the audit. This is simple and the same model as Medtrum. Its weakness: after a dead watch,
   whatever it never sent is lost to the phone, except as an audit bolus. The watch's own manager also starts at a
   floor at adopt.
2. **History hands back.**
   - **The watch's state returns with its records:** the watch returns its TandemKit export with them, and the phone
     folds the watch's ledgers into its own.
   - **Dead-watch Take Back:** the phone reads the loan's history and reports every dose with its pump identity, in
     place of an odometer audit bolus.
   - **What this gains:** Tandem's history is complete and exact, so this is better than any pod's odometer.
   - **What it costs:**
     - it touches every ledger;
     - it needs H rebuilt from the watch's rows before basal reconciliation runs over the loan;
     - the Trio-side audit has to be skipped for this kit, or it double-books.

Recommendation: ship 1 first and treat 2 as the follow-up. The watch should run with `basalHistoryReporting` and
`historyBackfill` off, or at least without backfill in a background wake. Then only live reports leave the watch, and
the phone's floor covers the loan.

### F. Behaviour the watch host has to keep

- **Control-IQ.** Control-IQ must be off. Setup already turns it off. A grant from a pump reading Control-IQ on is
  refused.
- **Delegate queue.** The delegate-queue rules (`canNotifyDelegate`, `pumpDelegate.notify`) apply to the watch host's
  `WatchLoanPumpDelegate`. It returns `delegateQueue` from `pumpManagerDelegate`, and must set both.
- **Basal schedule.** `hasSyncedBasalRateSchedule` and the schedule travel in the export. The watch never writes a
  schedule: its delegate refuses `didRequestBasalRateScheduleChange`. So a pump whose profile differs refuses non-zero
  temps on the watch, which is the fail-safe direction.
- **Pump clock.** Clock skew compensation and `pumpClockUntrusted` behave as on the phone. The watch must not call
  `writePumpTime`.
- **Recall check.** `RecalledPumpSerials` runs on the restored state, which is harmless.

## Work in Trio (`feat/trio-on-watch`)

Mostly mechanical, following Medtrum:
- `WatchLoanPump.swift`:
  - `extension TandemPumpManager: LoanPump`;
  - a `case "Tandem"` in `LoanPumpFactory.kits`, adopt and restore, with `setConnectsOnDemand(true)`;
  - `import TandemKit`.
- `WatchLoanPumpAdapter.swift`: `extension TandemPumpManager: SupersedingDeviceControl`.
- `WatchLoanHost+UI.swift`: last contact, reservoir, end date and fault from TandemKit's status.
- Wording: `WatchLoanAlerts`, `WatchLoanPhoneHost.pumpIsPatch` and `WatchLoanStartFacts` choose "pod" or "patch". A
  third word, "pump", is needed. Replace the `"Medtrum"` literals with a per-kit noun.
- Project:
  - embed `TandemKit-watchOS` in the watch target;
  - add it to `scripts/check-watch-frameworks.sh`;
  - add `bluetooth-central`, which is already behind `TRIO_ON_WATCH`.
- Start preconditions:
  - Control-IQ off;
  - no bolus running;
  - no pending bolus finalization or held history.
- The audit: either history-based (design 2), or skipped in favour of the floor (design 1) with the whole-unit
  odometer only as a backstop alert.
- Tests: the watch branch's hand-off suite (P/W/T rows) run against a Tandem double, and against faketandem through
  `TandemKitIntegrationTests` (`docs/integration-harness.md`), which can play both centrals.

## What only hardware can answer

1. Whether a Mobi authenticates a second central with an existing derived secret, and whether that invalidates the
   first.
2. Whether a Mobi accepts two centrals at once. If it does, exclusivity rests on the kits alone.
3. Whether connect, authenticate, sync and `SetTempRate` with its readback fit a watchOS background wake. Pump connect
   latency on watchOS.
4. Whether the pump's notifications on an idle link wake the watch the way Medtrum's did.
5. The watch branch's own M8 items (E1 TestFlight, E2 wake budget), which nothing on that branch has passed yet: its
   readiness assessment is "not ready for in-vivo use".

## Size

| Piece | Estimate |
|---|---|
| Merge TandemKit into the watch branch's Trio | Small, but two forks to reconcile |
| A. watchOS target and compile fixes | Small (days) |
| B. Second-central connect, export and adopt | Medium, gated on hardware question 1 |
| C. Connect-on-demand mode and trimmed sync | Large |
| D. Release, take, foreign detection, history odometer | Large; Medtrum's equivalent was about 1.7k lines with tests |
| E. Ledger floor at take (design 1) | Medium; design 2 is large |
| Trio glue | Small to medium |

C, D and E change dose reporting, so each needs the conformance scenarios (`docs/conformance-test-plan.md`) and
integration tests. Nothing here is for use on a person until the hardware questions above and the watch branch's M8
are done.
