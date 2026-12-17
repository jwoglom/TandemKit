# Tandem Mobi on Trio on Watch: what it would take

Investigation, 2026-12-11, and a prototype of the hand-off, 2026-12-13 (see [Prototype](#prototype-2026-12-13)).
Contributor-facing. Nothing here has run on a pump, and none of it is for use on a person.

Sources read: dnzxy/Trio `feat/trio-on-watch` @ `ffa2351` (its `docs/trio-on-watch/`, `Trio Watch App Extension/Loan/`,
`Trio/Sources/Services/WatchManager/`), dnzxy/MedtrumKit `feat/trio-on-watch` @ `4688245`, dnzxy/LoopKit
`feat/trio-on-watch` (LoopKit#687), this repo at `3c683f1`, and a Trio `dev` that embeds TandemKit. The Trio work is
on jwoglom/Trio `cc/epic-wozniak-1ze4c9`, built on its `dev`, which is nightscout/Trio's.

Hardware facts, from the maintainer (2026-12-11): a Mobi does not accept a second device with an existing pairing key,
and it does not accept two devices connected at once. Every move of the pump between phone and watch is a full
re-pairing. On a Mobi, pairing needs the pump on its wireless charging pad, a double-press of its button, and the
6-digit pairing code (TandemKitUI's pairing steps).

## Prototype (2026-12-13)

Built on the re-pairing constraint: every move of the pump is a pairing with its 6-digit code. Branch
`cc/epic-wozniak-1ze4c9` in each repository.

**TandemKit**, behind the `deviceHandoff` feature flag, off by default (rules in `CLAUDE.md`, "Handing the pump to
another controller"):
- `ControlHandoff` (persisted): `.holding`, `.released`, `.taking`, `.needsPairing`. Released or needing a pairing,
  the driver connects to nothing and refuses every dose.
- `ExclusiveDeviceControl` and `DeviceConfigurationSharing` (LoopKit's protocols, as the watch branch uses them):
  `releaseControl()`, `takeControl()`, `exportConfiguration()`, `init(adopting:localState:)`. The export carries no
  key.
- `pairToTakeControl(code:peripheral:)` for a screen with a scan, and `pairToTakeControl(code:searchingFor:)` for a
  host without TandemKitUI: it pairs the pump the hand-off names, at its code step, and refuses another pump
  (`pairedPumpIsAnother`).
- A key the pump stops taking: `jpakeFailureLimit` failed handshakes while taking put the driver in `.needsPairing`,
  and it stops trying. An adopted manager does the same while it holds the pump, since nothing tells it the lender
  paired again.
- "Hand off pump" in the pump's settings (TandemKitUI): hand off, take back with the key held, pair again.
- `TandemKit-watchOS`: TandemCore and the driver for watchOS, without TandemKitUI (section A).
- History: the lender keeps its ledgers and reports what the borrower gave from the pump's history, under the pump's
  own identities, once it has the pump back. The borrower reports no history from before each of its pairings. This
  is neither design under E: nothing comes back from the watch, and the lender floors nothing.

**faketandem**: `POST /api/state/pairing/replace` stands in for another controller pairing: it drops the link and
replaces the key, so the app's next handshake fails as it would at a pump someone else paired.

**Trio** (jwoglom/Trio): `feat/trio-on-watch` merged into `dev`, which carries TandemKit (step 0), plus a
debug-only "Tandem pump" page in the Watch app. The watch asks the phone for the export, which the phone gives only
once it has handed the pump off; the user enters the pump's code on the watch; the watch pairs, holds the link and
shows the reservoir, battery and last read; "Give pump back" releases it. **The watch sends the pump no insulin
command.** It is not wired into the loan (`LoanPump`, `LoanablePump`): that needs the odometer and the connect-on-demand
mode below, and its state machine reworked for a take that waits on the user.

**trio-test-harness**: the Watch app's launch passes faketandem's address, as the phone app's does.

What the prototype left out, and the loan work below takes up: C (connect on demand), `PumpDeliveryOdometer`, the
superseding take, refusing a release while a bolus runs, and `arm64_32`. Every hardware question is still open.

### What was run

All against faketandem or a stub; no pump.

| Check | Result |
|---|---|
| `DeviceHandoffTests`, `TandemKitHandoffViewModelTests` (stubbed Bluetooth), on Linux and in the macOS `unit tests` job with the real LoopKit | pass |
| `DeviceHandoffIntegrationTests` (two managers, one faketandem: release and take with the key held; a second controller pairs, the first pairs again; a lent pump's controller learns its lender paired again), on Linux | pass |
| `TandemKit-watchOS` in the macOS `watchos` job (run 49082416216) | simulator: builds. Watch, `arm64_32`: **does not build**. BigInt, under SwiftECC, stops at `Factorial.swift` (`integer literal ... overflows when stored into 'Int'`), before any TandemKit source is compiled for that architecture. Run 49087477475, the watch destination held to arm64: simulator and watch both build |
| trio-test-harness run 49079178467, Trio `feat/tandem` on the simulator, phone only: flag off and on; hand off (link dropped, a bolus refused, state kept across a relaunch); take back with the key held; another controller pairs (`pairing/replace`) and gives 0.5 U; take back stops at "paired with another device" after three refused handshakes and sends nothing more; a wrong code is refused; pairing again; the 0.5 U reaches Trio from history once and counts in IOB | pass, with one finding: Trio's home screen kept the reservoir and battery until its next refresh, and showed "Pump Handed Off" only then. Trio reads `pumpStatusHighlight` with a dose, a reservoir reading or a settings change, not with a status update |
| trio-test-harness run 49080669910, the Trio branch on the simulators, phone and watch | **partial.** The Watch app with `TandemKit-watchOS` built and ran, the phone handed off, and the watch got the export. The watch never found the pump: its search was held to a pump whose advertised name ended in the serial's last digits, which faketandem's does not, and which is confirmed of no pump. The search now takes any pump at its code step, with unit tests, and the integration scenarios pair through it |
| trio-test-harness run 49085634372, the same with the search fixed | **7 of 8 steps.** The watch refuses a wrong code in about 3 s and pairs with the right one; it reads the reservoir and battery and still holds the pump after the Watch app restarts; the phone refuses to connect meanwhile; "Give pump back" drops the link; the phone's take back stops at "paired with another device" and pairs again; a 0.5 U bolus given on the pump while the watch held it is in Trio's history once, at the pump's time, and in its IOB; a bolus from Trio afterwards works. Not met: "Read pump" on the watch sent the pump nothing, each tap falling inside the 4.5 minutes `ensureCurrentPumpData` answers from its last read. Also: the number pad's first row sat under the clock. Both are changed in the Trio branch. Trio's home screen showed "Pump Handed Off", but only after the phone app had been relaunched, so "at once" is not shown by this run |
| trio-test-harness run 49091869070, the two changes and the home screen | **3 of 5 checks.** "Read pump" reads on every tap (27 new requests at the pump each time); Trio's home screen showed "Pump Handed Off" about 23 s after the hand-off with no relaunch; the watch pairs and gives back. Not met: at the page's last scroll position the pad's first row was still under the clock, where a tap does not land, so the pad is now a sheet of its own that does not scroll. Not met, and a bug in the kit: "Pair Pump Again" tapped while the phone was still retrying its replaced key reported the pump paired with no handshake and left the phone with no key. The pairing took the retry's link, still up and unanswered, for its own. Fixed in `connect`, with `testPairingWhileTheReplacedKeyIsStillBeingTriedPairsAfresh` failing before the fix and passing after |
| trio-test-harness run 49097213622, the pad as a sheet and pairing again while the replaced key is still being tried | **pass, 5 of 5.** On the watch the PIN line and all four rows show at once and every key took its first tap; the watch pairs, holds and gives back. On the phone, "Pair Pump Again" tapped 25 s after "Take Back Pump", between two refused handshakes with the replaced key, raised no "Pump Already Connected" prompt and ran a whole new handshake (`Jpake1aRequest` through `Jpake4KeyConfirmationRequest`) at the pump; Trio's home screen went back to the reservoir and battery, a 0.1 U bolus from Trio is in its history once, and the app reconnects after a relaunch |
| `TandemKitIntegrationTests`, all of it, on Linux with the pairing fix | pass (271 tests) |
| macOS run 49099996579 with the pairing fix: unit tests with the real LoopKit, `TandemKit-watchOS`, the integration tests, Loop and Trio in the simulator | pass. `LoopSuspendTests` failed once in run 49082416216 ("the control channel closed") and passed in the two runs since |

## The loan: a watch that loops (2026-12-14)

For test devices only. The watch runs oref and doses a lent pump through the watch branch's own loan path
(`LoanablePump` on the phone, `LoanPump` on the watch), still behind `deviceHandoff`. This section is the plan; what
of it is built and what was run is in the two tables at its end.

### What the loan asks of a kit, and what TandemKit gives it

| The loan needs | TandemKit |
|---|---|
| `PumpDeliveryOdometer.deliveredUnits`, a total that only grows, read by the phone at Start and again at Take Back; the difference is audited against what the watch booked | `PumpDeliveryTotal` (persisted as `state.deliveryOdometer`): a count of the pump's own history, by sequence number, from the first history pass a manager makes. `BolusCompleted` and `BolexCompleted` add `insulinDelivered`; each `BasalDelivery` record adds 300 s at its `commandedRate`, and the next record, or a `PumpingSuspended`, takes back the part of a cycle that did not run. The cycle in progress at a read counts for the seconds it had run by the pump's clock at that pass's anchor, and whole when the pass took none. A bolus under way at the read adds its share at the pump's delivery rate. The lender keeps counting from where it stopped once it has the pump back, since the loan's records are all in the pump |
| `deliveryPulseUnits` | 0.001 U, the resolution of the records |
| `refreshDeliveredUnits()` inside the phone's 60 s lend budget | A sync, then up to `deliveryRefreshTimeout` (20 s) for the history pass it starts to count through the pump's newest record. False with `historyBackfill` off, or when the pass has not reached the pump's newest record: no loan starts then |
| A total the host can tell is unreliable | When records it has not counted can no longer be read (pruned, unreadable, or the walk ended short), the count starts over from zero at the pump's newest record, and the loan's audit reads a total below the last as unreliable. A restart from a total of zero is not told apart |
| `releaseControl()` that refuses while a bolus runs or delivery is uncertain | `releaseRefusal`: `.deliveryIsUncertain` for an unconfirmed bolus, `.bolusIsRunning` while a bolus this controller started has not been seen to end. A refused release changes nothing and `isControlReleased` stays false, which is how the loan reads it |
| `setConnectsOnDemand`, `readStatusIfOlder(than:)`, `releaseLink()` | On demand, the driver starts no reconnect and no sync of its own, a command or read connects, and the link is dropped `onDemandIdleDelay` (10 s) after the last job, or at once by `releaseLink()` behind the jobs queued. `readStatusIfOlder` answers from the last sync when it is new enough and no bolus is unconfirmed |
| `takeControl(supersedingAnotherControllerUntil:)`, `takeControlLiftingRefusal()`, `stopSupersedingAnotherController()` | The pump keeps one key, so there is no window in which two controllers run it: a superseding take is a take, and lifting the refusal clears it and leaves the pairing to the user |
| `refusesSessions`, `foreignSessionDetectedAt` | Set when a borrower holding the pump has `jpakeFailureLimit` handshakes refused: the lender paired again. A lender's failed take after its own release expects the borrower's pairing and sets neither |
| A take that is done when the call returns | **Not possible.** A take ends at a pairing the user makes at the pump, minutes later. The hosts wait for it (below) |

### What changes in the loan

The state machine (`WatchLoan.decide`) is left alone. Each side waits for the pairing inside the state it is in.

**Watch, after a grant.** `adopt()` builds a `TandemPumpManager` from the export in `.needsPairing`, connecting on
demand. The loan is `.holding`, as the phone needs to hear within its 60 s, but the host shows "pair your pump" and runs
no cycle until the kit holds the pump: `LoanPump.needsPairingCode`, read from the kit so it survives a relaunch. The
number pad from the prototype's page pairs through `pairToTakeControl(code:searchingFor:)`. The 60 s "pod unreachable"
alert does not run while a code is awaited. End from here releases a pump the watch never paired, and the phone's key
still works.

**Phone, at Take Back.** `takeControl()` tries the key held. If the watch never paired, that is the whole take. If it
did, the driver reaches `.needsPairing` after three refused handshakes, or stays `.taking` while the watch still has the
link, which reads as out of range. The adapter's `take` reports the pump held only once the kit is `.holding`, so no
temp cancel or total read is tried before then; the Take Back sheet offers the pairing, in TandemKitUI's own "Hand off
pump" screen, which the gate lets through while taking back. `deviceManagerControlDidBecomeReady` then runs the take
again, which cancels the temp, reads the total and audits.

**Counting the loan's insulin.** The watch's records reach Trio under the kit's identities: an app bolus under its
`bolusId`, a temp under its `tempRateId`. The lender's own history pass reads the same records once it has the pump
back and reports them under the same identities, so Trio keeps one row for each. Its basal corrections land on Trio's
temp basal timeline, where the latest row wins, and add nothing.

Known gaps, each erring toward more insulin counted:
- An unanswered watch bolus the kit cannot settle is booked by the watch as delivered, under an identity of the
  watch's own. `WatchDoseIntent.resolve` takes a total that moved less than one pulse as "not delivered", and a
  history total moves with every basal cycle.
- The audit compares the total with basal expected by the wall clock, and the pump changes rate at its next 5-minute
  cycle. Each rate change so leaves up to 5 minutes at the difference between the two rates, which the booked rows
  do miscount, as they do with no loan. Over a loan the changes cancel, down to the difference between the rates in
  force at its two ends, so the audit's 0.15 U band is passed only when those are more than about 1.8 U/hr apart.
  The total itself no longer adds to this: it takes the cycle in progress at each read for the seconds it had run.
  Trio's audit tests hold the band there: late rate changes between end rates 1.8 U/hr apart book nothing, and
  1.83 U/hr apart book the excess or report a shortfall, so a change to the 0.15 U fails one of them.
- When the watch's records never arrive, the lender's history reports the loan's doses after the Take Back audit has
  booked them as an external bolus. Trio recomputes the audit of a window whenever a pump record dated inside it is
  stored (`WatchLoanCoordinator.pumpRecordsStored`), which replaces that bolus. A notice already shown stays.

### arm64_32

BigInt does not compile where `Int` is 32 bits, so the JPAKE curve math moves off it:
- `EcJpake` works on a curve backend. The SwiftECC backend stays on iOS and macOS. A native P-256 backend on
  fixed-width limbs, which reads no `Int` width, is what watchOS and Linux use.
- macOS tests run both backends on the same inputs and compare bytes; Linux runs the native one against known
  answers, swift-crypto, and a two-party exchange, natively and on 32-bit WebAssembly (`scripts/jpake-32bit-check.sh`).
- `TandemKit-watchOS` drops SwiftECC, BigInt and the two packages that came with them, and the `watchos` job builds
  `arm64_32` again, on its own.
- The UInt32-to-`Int` conversions in TandemCore and the driver are audited, and fixed where a value past `Int32.max`
  is possible.
- With the stub gone, fresh JPAKE pairing runs on Linux against faketandem, which it never had.

### What is built

**TandemKit.** Everything in the table above but the last row, with unit tests on a stubbed link
(`PumpDeliveryTotalTests`, `DeliveryOdometerTests`, `DeviceHandoffTests`) and scenarios against faketandem
(`DeviceHandoffIntegrationTests`): the lender's total counts what the borrower gave, boluses and basal cycles; a release
is refused until the bolus this controller started has ended; on demand, the link is up only while there is something
to send. The total is counted only once `deviceHandoff` has been on, or in a manager built from an export.

**Trio** (`cc/epic-wozniak-1ze4c9`, whose `Config.xcconfig` sets `TRIO_ON_WATCH = YES`, which is not for a branch that
ships: `dev` leaves it off and does not track `ConfigOverride.xcconfig`):
- Watch: `TandemPumpManager` is a `LoanPump`, built from the grant's export and restored from the loan record,
  connecting on demand. The loan's status page asks for the pairing and opens the number pad; no cycle runs until the
  kit holds the pump. The prototype's own page, its model and its phone query are gone.
- Phone: `TandemPumpManager` is a `LoanablePump` while `deviceHandoff` is on or a loan is out. `take` waits for the
  kit while it tries its key, the home banner and the Take Back sheet send the user to "Hand off pump" to pair, and
  `deviceManagerControlDidBecomeReady` finishes the take-back.
- Simulator only, so the harness can run a loan with no sensor and no entitlement: the watch loops on the phone's
  readings where the phone shares no Dexcom G7; notifications count as allowed without the time-sensitive setting, and
  a watch that was never asked takes provisional permission; the phone queues the grant when it reads the watch as
  unreachable, which a paired simulator's phone does with the watch app in front; and the watch asks the phone for its
  readings every 30 s, since nothing the phone queued for it arrived. A device build has none of these.

Not built: the three gaps above; the loan's texts say "pod" or "patch" for a Tandem pump; the watch still learns that
the phone paired again only from three refused handshakes, which on demand is three cycles.

### What was run for the loan

All against faketandem or a stub; no pump.

| Check | Result |
|---|---|
| Linux unit tests, all of them, with the loan API and the integer audit | pass (2623 tests). An earlier run's two failures were real and were read as expected ones: the state's description and its equality tests did not cover the new fields. The macOS unit job (run 49185742558) failed on the same two; fixed |
| Harmonize rules | pass (16), after `bolusUnderWay` joined the state's `==` |
| `DeviceHandoffIntegrationTests` on Linux, eight scenarios | pass. The first run of the two delivered-total scenarios **failed and found a bug in the kit**: a watch that has just paired holds everything in the pump under its pairing floor, its history pass reads nothing, and the count never started, so the loan's first read of the total failed. The count now starts at such a floor |
| `NativeP256Tests` on Linux: known answers from a Python reference (which agrees with OpenSSL), four whole JPAKE transcripts, and 64 seeded public keys and shared secrets against swift-crypto | pass. A one-line carry mutant fails 30 assertions; the random cross-checks alone missed it, the limb-edge vectors caught it |
| `scripts/jpake-32bit-check.sh`: the same known answers and a two-party exchange on wasm32 | pass, printing `Int is 4 bytes` |
| SwiftECC against the native curve, byte for byte, on Linux with SwiftECC and BigInt patched to build | pass, on a scratch copy; `JpakeCurveAgreementTests` runs it wherever SwiftECC builds |
| `PairingIntegrationTests` on Linux: fresh JPAKE pairing on the native curve against faketandem, right and wrong code | pass (6 tests) |
| The Linux configuration compiled for 32-bit ARM (armv7) after the integer audit | compiles; not run |
| Linux workflow on the branch (run 49191381047): doc references, the 32-bit JPAKE check, Harmonize, the virtual pump build, the plain build, every integration shard | pass |
| macOS workflow (run 49191924129): unit tests against the real LoopKit, with `JpakeCurveAgreementTests` on unpatched SwiftECC | pass (2943 tests) |
| The same run's `watchos` job: `LoopKit-watchOS` and `TandemKit-watchOS` for the simulator, arm64 and `arm64_32` | builds |
| The same run's integration job on macOS, fresh pairing on SwiftECC included | pass (27 tests) |
| The same run's Trio job: `TrioIntegrationTests` against faketandem, Trio's `BasalRateConversionTests`, and Trio's Watch app for `arm64 arm64_32` | pass (19 tests; 7 tests; builds) |
| The same run's Loop job | failed once on `testAnAutomaticBolusIsStoredByLoopAsAutomatic`, passed on a re-run. Not the loan: the delegate queue's grace ended as the bolus was enacted, the held batches and the bolus's first report reached Loop within 35 ms, and a `DoseStore` sync begun before the bolus deleted its mutable dose after it was added. Loop never revives one, so the finalized bolus stayed out of its doses |
| macOS workflow's Trio job on Trio `deab0d622` (run 49491319429): the loan's decision-table, flow and invariant suites in the iPhone simulator, and the Watch app tests on a watch simulator, with the watch asking the phone's epoch at a hand-back resend | pass (the suites; 118 Watch app tests) |
| macOS workflow's Trio job on Trio `aed1de19f` (run 50006984901): the audit suite with the two tests of the band against a pump's late rate changes | pass. On Linux, the audit source and its tests in a scratch package: 17 pass, and the limit set to 0.14, 0.149, 0.152 or 0.16 U fails one of the two |

Harness runs of the loan on a paired iPhone and watch simulator against faketandem (`trio-e2e-tandemkit.yml`), each
on the branch heads of the time:

| Run | Result |
|---|---|
| 49186673408 | Trio and its Watch app build with the loan wiring, install and launch. Start was refused: a watch simulator that was never asked about notifications fails the loan's notification check and shows no prompt |
| 49189594861 | Start failed. The phone released the pump, read the watch as unreachable for the grant's 30 s, and took the pump back; the watch stayed on "Starting Trio on Watch…" |
| 49193526656 | Met: Start, with the phone's temp cancelled and the pump released; "Pair your pump" on the watch with no unreachable alert in 90 s; a wrong code refused and the right one paired by a full JPAKE handshake; End; the phone's three refused handshakes and "Pair Your Pump Again"; pairing from "Hand off pump"; the take-back finishing by itself and Trio looping again. **Not met: the watch never looped.** No reading the phone forwarded reached it, so no cycle ran and no watch bolus could be tried. The audit raised a 0.232 U shortfall, which is the schedule's basal over the loan: faketandem's basal cycle was off, so the pump wrote no BasalDelivery records and the total counted no basal |
| 49199163478 | **All seven steps met**, with faketandem's basal cycle on. Start and the pairing on the watch as before. The watch looped twice, about 6 minutes apart, connecting for 11 to 12 s each time: the first set a 93% temp (`SetTempRateResponse` from the watch, the phone silent), the second found no change needed. A 0.3 U bolus from the watch's bolus screen is in the pump's history once. End, the phone's three refused handshakes, the pairing from "Hand off pump", and Trio looping again by itself. Trio's history shows the bolus once and the watch's temps, with no audit notice; IOB 0.3 U in Trio against 0.29 U on the pump. The take-back texts still say "pod" |
| 49454798763 | On jwoglom/Trio `be39d3f3a`. Start, the pairing, two watch loops, a 0.3 U bolus, End, the pairing from "Hand off pump" and the take-back met, with the bolus in Trio's history once and no audit notice. **The watch stayed on "Ending Trio on Watch…"** for the 14 minutes left of the run, a relaunch included, sending its hand-back about once a minute to a phone already at the next epoch |
| 49463822705 | The same code. The watch left "Ending…" within 15 s of End |
| 49491322600 | On `deab0d622`, which has the watch ask the phone's epoch with each resend. The phone sent its acknowledgement reading the watch as unreachable, so it was queued; the watch was still on "Ending…" 24 s after End and on "Your iPhone is in control" at 81 s, which fits the ask 60 s after the hand-back and does not prove it: the watch's log never reached the phone. It stayed there through the take-back and 5 minutes after |
| 49491338548 | The same code. The phone read the watch as reachable, sent its acknowledgement live a second after the hand-back, and the watch left "Ending…" within 15 s |

The hand-back's acknowledgement is a push from the phone, and the phone queues a push when it reads the watch as
unreachable, which a paired simulator's phone does while the watch can still reach it. Nothing queued in run
49454798763 arrived, and nothing else ended `returning`. So the watch now asks the phone's epoch with each resend
(W17a, added to the loan's decision table on the branch), over the status query the phone answers in its reply, and an epoch past the loan's
ends the hand-back as the acknowledgement does. The cause is read from the code and from the two runs on `deab0d622`;
run 49454798763 kept no app log. A lost acknowledgement cannot be forced in the harness, so the rule itself is held by
the loan's state machine tests, the exhaustive search included.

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

dnzxy's branch left nightscout/Trio `dev` before TandemKit was merged there, so it has no TandemKit submodule.
`dev` wires TandemKit in:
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
- **Dependencies.** BigInt does not compile for `arm64_32` (found by the prototype's `watchos` job): its factorial
  table holds `Int` literals past 32 bits. `TandemKit-watchOS` therefore links none of SwiftECC, BigInt, ASN1 or
  Digest, and JPAKE runs there on `NativeP256`, P-256 on 64-bit limbs, which the same handshake code
  (`EcJpakeSession`) uses through `NativeJpakeCurve`. iOS and macOS stay on SwiftECC. The native math is held to a
  Python reference and swift-crypto on Linux, to SwiftECC byte for byte where SwiftECC builds, and to the same known
  answers where `Int` is 32 bits (`scripts/jpake-32bit-check.sh`, on wasm32). It is not constant-time, as its header
  says, and neither is BigInt.
- **`arm64_32` audit.** Done for `Sources/TandemCore` and `Sources/TandemKit`, 599 `Int(` conversions read. No site
  trapped on in-range pump data; what could trap needed a pump field at or past 2^31 (a lost clock, a garbage id,
  rate or percent). Pump-time arithmetic is now in `Int64`, `milliunits(_:)` returns `Int64`, enum lookups from a
  `UInt32` field go through `init?(pumpField:)`, and the remaining narrowings are `Int(exactly:)` with the nil
  handled (a backfill range too long to count is refused, not clamped). The rule is in AGENTS.md under "Integer
  width". The Linux configuration compiles for 32-bit ARM (armv7); nothing has been run on a 32-bit watch.

### B. Pairing on the watch at every hand-off (large; changes the hand-off itself)

The export can't carry the pairing. `derivedSecret`, `serverNonce` and `peripheralUuid` are left out, and the watch
pairs from scratch. That changes the shape of the hand-off.

**Every hand-off is a pairing ritual, both ways.**
- **Start:** the phone releases. Then, with the watch app in the foreground, the user puts the Mobi on its pad,
  double-presses it and types the code on the watch. Only then does the watch hold the pump.
- **End:** the same on the phone.
- **Take Back from a dead or lost watch:** the same on the phone. A user away from the pad can't take the pump back.
  The pump runs its profile in the meantime, since Control-IQ is off. Both devices have to say so before Start.
- **The intended use still works:** lend at home, then loop on the watch with the phone off or left behind.
- **What doesn't work:** a hand-off on the move. The watch branch's drag-to-watch Start and its "Start, then go"
  flow assume a hand-off that takes seconds.

**Fresh JPAKE on the watch.**
- The full exchange (`Jpake1a` to `Jpake4KeyConfirmation`) runs elliptic-curve math in SwiftECC and BigInt on the
  watch's CPU. Series 6 and SE 2 are `arm64_32`.
- It has to finish inside the pump's own round timeouts. Measure it on the slowest supported watch. If it is too
  slow, there is no fallback: the pump has to be paired by the device that will control it.
- `JpakeRound1Framing` is still unconfirmed against firmware on the phone (`CLAUDE.md` open work). On the watch it
  stays so too.

**Bluetooth pairing at the OS level.**
- TandemKitUI's scan step tells the user to Forget the pump in iOS Bluetooth Settings when the phone is already
  connected. So the phone's OS holds its own link or bond to the pump, and the phone has to let go of it before the
  watch can pair.
  - The release needs `cancelPeripheralConnection` and no reconnect. If the OS keeps a bond, the user may have to
    Forget the pump on the phone, at every Start.
  - Find out on hardware which of the two it is.
- On watchOS a bond prompt is shown by the system. The watch branch's G7 text already asks the user to accept one.

**A pairing API for the host.**
- Today only `pairPump(code:peripheral:)` pairs, driven by TandemKitUI's scan and pairing steps.
- The watch needs, without TandemKitUI:
  - a scan that finds a Mobi on its pad;
  - a call that pairs an adopted manager with a code, keeping its exported state;
  - errors the host can show: `pairingCodeRejected`, a timeout, several pumps nearby.
- `connectIfNeeded` already refuses a manager with no derived secret (`CLAUDE.md`, Pairing). An adopted manager stays
  off the radio until it is paired, and never replays a code.
- A take after a release is the same pairing on the phone. `takeControl()` can't connect on its own.

**Pairing UI on the watch.** Trio needs new watch screens: a 6-digit entry, the pad and double-press steps, the
two-beep check, the code-rejected path, and the several-pumps-nearby notice.

**Setup's pairing checks.** `readDeliveryForSetup` runs the recall check and records the pre-service history floor
(`preServiceThroughSequenceNum`). A pairing at a take or an adopt should take the floor the same way (design 1 under
E). It should not run onboarding again: `applyOnboardingSettings` and `turnOffControlIQForSetup`. The pump keeps its
profile, limits and clock across the re-pair.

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

**Detecting another controller.** The pump enforces exclusivity, which is stronger than either OmnipodKit's
session counter or MedtrumKit's inference. Only the last device to pair can connect. A device whose pairing was
replaced fails authentication. It is not refused partway through a session.

- **When this manager's key no longer works:** a reconnect with the derived secret fails at key confirmation. Today
  TandemKit treats that as `noResponse` on any connect after the first pairing, and the auto-reconnect retries it
  with backoff. Instead it needs to:
  - give a "pairing replaced" result;
  - set `refusesSessions` and `foreignSessionDetectedAt`;
  - stop reconnecting.

  The watch host then persists `stopped(foreignSession)` and alerts, as it does for a pod. The radio glitch at that
  round (the first-pairing case in `CLAUDE.md`) means one failure can't decide it. Confirm with a second attempt, or
  with a different signature (the Mobi drops the link): only hardware can tell which the firmware gives.
- **Does a new pairing revoke the old key?** If a pairing doesn't revoke it, a stale device could reconnect once the
  new one drops its link, and kit-side detection is still needed.
- **Stale devices are covered either way:** a stale watch after Take Back, a stale phone after Start, and Tandem's
  own app re-paired by the user.
- **Still worth checking at each connect:** the `bolusId` and `tempRateId` counters and the newest history sequence
  number, against what this manager last knew. A Bluetooth bolus (`BolusSource.bluetoothRemoteBolus`), temp or
  suspend this manager didn't command, in a stretch it held the pump, is an alarm: something had the key.
- **Pump-started boluses:** a quick bolus (`BolusSource.quickBolus`) or a t:slim screen bolus (`gui`) is the user's,
  not another controller's. It is reported as now. The quick bolus button should stay off for a loan unless decided
  otherwise.
- **The superseding window has no use here:** the phone's Take Back re-pairs, which locks the watch out at once. The
  `takeControl(supersedingAnotherControllerUntil:)` and `takeControlLiftingRefusal()` calls reduce to "pair now".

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
- The loan state machine has to wait on the user:
  - **Grant and pairing:** the grant expires 30 s after it is sent (V2-1), and a pairing takes minutes. So the
    watch accepts the grant, then pairs. It holds the loan but not the pump until the pairing succeeds. That is a
    state with no commander, so the not-looping alarms are armed (V2-12).
  - **A failed or abandoned pairing:** leaves the phone's key in place if a new pairing is what revokes it (hardware
    question 1). So Take Back there is a plain take, not a re-pair.
  - **End and Take Back:** both become pairings on the phone, with the same screens TandemKitUI already has.
  - **Before Start:** both devices say that the pad is needed to get the pump back.
- Start preconditions:
  - Control-IQ off;
  - no bolus running;
  - no pending bolus finalization or held history.
- The audit: either history-based (design 2), or skipped in favour of the floor (design 1) with the whole-unit
  odometer only as a backstop alert.
- Tests: the watch branch's hand-off suite (P/W/T rows) run against a Tandem double, and against faketandem through
  `TandemKitIntegrationTests` (`docs/integration-harness.md`), which can play both centrals.

## What only hardware can answer

Answered: a second device can't use the same key, and two devices can't be connected at once.

Still open:
1. Does pairing a new device revoke the old device's key, or only take the link?
2. Does the phone keep an OS-level bond the user has to Forget before the watch can pair?
3. What does the stale device's failed authentication look like (a link drop at key confirmation, or a
   `Jpake4KeyConfirmation` digest mismatch), and can a single radio glitch mimic it?
4. How long does fresh JPAKE take on an `arm64_32` watch, and does it beat the pump's round timeouts?
5. Do connect, authentication, the status reads and `SetTempRate` with its readback fit a watchOS background wake?
   What is the pump connect latency on watchOS?
6. Do the pump's notifications on an idle link wake the watch the way Medtrum's did?
7. The watch branch's own M8 items (E1 TestFlight, E2 wake budget), which nothing on that branch has passed yet: its
   readiness assessment is "not ready for in-vivo use".

## Size

| Piece | Estimate |
|---|---|
| Merge TandemKit into the watch branch's Trio | Small, but two forks to reconcile |
| A. watchOS target and compile fixes | Small (days) |
| B. Re-pairing at every hand-off: host pairing API, fresh JPAKE on watchOS, the floor at pairing | Large, gated on hardware questions 1, 2 and 4 |
| Trio: watch pairing screens; the state machine reworked for a hand-off that waits on the user | Medium to large |
| C. Connect-on-demand mode and trimmed sync | Large |
| D. Release, take, a "pairing replaced" state, history odometer | Medium: the pump enforces exclusivity |
| E. Ledger floor at take (design 1) | Medium; design 2 is large |
| Trio glue | Small to medium |

C, D and E change dose reporting, so each needs the conformance scenarios (`docs/conformance-test-plan.md`) and
integration tests. Nothing here is for use on a person until the hardware questions above and the watch branch's M8
are done.
