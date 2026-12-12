# Feature specification for license and hardware notice

**Branch** `testing` · **Created** 2026-12-12 · **Status** Implemented in the source preview

## User scenarios and testing

1. **Understand risk before installing (P1).** A visitor can read the MIT license
   and end-user license agreement before building or downloading the software.
   A stable build and a source preview must both retain the links.
2. **Recognize a hardware change (P1).** A user can read the same terms offline
   in Settings and see a concise warning near physical controls. Distinguish
   software overlays from hardware changes, including persistent effects and
   possible input loss. Opening a notice must never send commands to a display.
3. **Support development (P2).** A visitor can use Sponsor to discuss voluntary
   sponsorship without an account in Ypsi or a paid feature tier. A missing
   GitHub Sponsors enrollment must not lead to a broken checkout.

## Requirements and edge cases

- Keep MIT rights and the original license text unchanged. Provide a readable
  hardware-risk explanation, warranty disclaimer and liability limits subject
  to applicable law. Do not claim complete immunity or firmware modification.
- Keep a single authoritative text in `EULA.txt` with an offline copy of
  `LICENSE`. A release with missing or substituted notices fails validation.
- Preserve the 15-second recovery action during use. No mandatory sign-in, click
  acceptance, external service or consent logging. Do not alter hardware limits.
- A public sponsorship route must identify the owner and explain how to inquire.
  Verify an anonymous read of the funding destination.

## Success criteria

Build a working Mac app, inspect both notices offline and test the release
gate, website copies and sponsor link on the public default branch. Keep
public source, local signing and any sponsor account onboarding separate.
