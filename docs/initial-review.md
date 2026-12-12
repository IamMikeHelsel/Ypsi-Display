# Initial release review

**Branch** `testing` · **Started** 2026-12-12 · **Target** 1.1.0 source preview 4

## User scenarios and acceptance

1. **Adjust a screen quickly (P1).** The menu bar should offer a small set of useful sizes even on displays with dozens of timings. A person with one screen should see no unnecessary identification button. Users can still search every available size in the workspace. Reading the display page must never probe or write to a monitor.
2. **Get the picture back (P1).** A momentarily unreadable display must not lose a pending rollback. Failed recovery must remain visible and retryable. Recovery must check identity, mode and mirroring. A partial restore must not turn into a successful quit on retry.
3. **Keep physical controls deliberate (P1).** Software controls should stay in effect while using other apps. Physical adjustments require opening Monitor controls and checking compatibility. Reject stale, overlapping and ambiguous writes. Preserve hardware warnings and the input confirmation.
4. **Know which preview is running (P2).** The Settings build must agree with the reviewed project, source tag and installation. A tag that is still being pushed should wait for the next publisher check.

## Verification

Use injected displays and transports to test interruptions without changing a physical screen. Render the menu and workspace at ordinary sizes. Check packaging and publisher failure cases offline, then verify the clean public checkout and source install on macOS. Physical display and signed distribution coverage is recorded separately in [Compatibility](compatibility.md) and [Release channels](release-channels.md).

## Recovery after interruption (P1)

Before changing a resolution, applying a layout, restoring a mode on reconnect or creating a temporary desktop, write a private local copy of the relevant original physical settings. Use stable identifiers and portable timings. A series of previews keeps the first original. A write that cannot be protected must stop before changing the desktop.

After an interruption, pause reconnect actions and show **Restore** and a confirmed **Discard**. Match the original screens and resolve their modes again, including refresh, flags and encoding. Reapply only on explicit request, check the result and keep the original on failure. Do not replay monitor commands. Normal Keep, verified rollback or completed virtual removal retire their own record. Simulate process loss, unreadable files, ID reuse, missing modes and failed write or readback in isolated tests.

## Findings and changes

| Area reviewed | Failure or friction | Change and regression coverage |
|---|---|---|
| Menu and workspace | Long lists, single-choice refresh rates and duplicate active favorites obscured frequent controls. | Show the current size and up to six alternatives, preferring stars and nearby sizes. Hide empty Setups and single-screen Identify. Fold physical controls behind a disclosure. Render both menu appearances and check the workspace with example screens. |
| Software appearance | Panels could hide on focus changes, and dragging saved the entire library on each event. | Keep overlays visible across application switches, update immediately and coalesce saves. Flush on shutdown. Check actual panel flags and saved values. |
| Identity and mode changes | A missing mode or temporary UUID loss could look like a disconnect. A changed mirror group or reused ID could redirect rollback. | Reject incomplete inventory. Check identity and mirror status at writes, preserve original timing flags and encoding, reject ambiguous old records and verify readback before leaving recovery. |
| Preview state | Reset skipped single-screen changes. A partial restore could lose the original or make Keep ambiguous. | Reset attempts rollback and clears overlays. After failed recovery, prioritize retry and require explicit confirmation to keep a validated manual repair. A partial layout never becomes a reconnect preference through that action. |
| Relaunch | A forced quit lost in-memory rollback. | Store the first original in a synchronized local file before a change. Test interruption, repeated failure, reconnect opt-in, changed IDs, replacement screens, corrupted and replaced files and write failures. Require a deliberate restore after relaunch. |
| Virtual desktops | A partial restore could detach the temporary screen and then bypass verification on the next quit. | Preserve the baseline across retries, check identity separately from online state and recheck the entire visible layout before accepting manual recovery. Test cancellation and unplanned disappearance. |
| Monitor I/O | Queued changes could race previews, stale connections, cancellation and sleep. Some partial responses looked successful. | Serialize physical writes with workspace changes. Invalidate old requests on topology events and sleep, validate packet type and registry traversal, check before each transfer, bound the wait and verify partial success where possible. Inject blocked and interrupted transports. |
| App lifecycle | A login item awaiting macOS approval looked unregistered. | Show pending approval separately and refresh when the app becomes active. Test with an injected service. |
| Delivery | The publisher could wake before a tag reached GitHub. A universal ZIP with a stale build could pass a version check. | Wait for the exact remote annotated tag, recheck before publication and pin both project version and build during packaging. Verify extracted notices, architecture and signatures. |

## What remains to verify

This review covers the initial source preview. It does not certify every display, driver or system configuration. Automated tests simulate display changes and transport failures. A native transfer already handed to a driver cannot be withdrawn. Ypsi reports uncertainty when readback fails. Physical monitor settings can persist after quit and are outside desktop rollback.

Before stable distribution, check sleep and wake on a real multi-screen desk, forced termination during a preview, physical mirroring, unplugging through docks, monitor input recovery and an Intel Mac. Complete Developer ID notarization, stapling and clean-machine Gatekeeper testing. See [hardware observations](compatibility.md#what-weve-tested) for the separate record of hands-on work.

## Review result

The build 5 verification on macOS passed 174 XCTest cases, 10 website checks,
4 tap checks, 10 packaging checks and 16 publisher checks. Strict Swift formatting
and the Release build passed. The workspace and light and dark menu screenshots
use synthetic displays. The existing CoreGraphics pixel encoding accessor still
emits an SDK deprecation warning. Removing that field needs a migration for
identifying stored modes. An unavailable or ambiguous match must remain a refusal
to restore automatically.
