# Security

Report a suspected vulnerability through [private reporting](https://github.com/IamMikeHelsel/Ypsi-Display/security/advisories/new).
Include the version or commit, macOS release, reproduction steps and impact.
Remove serial numbers, display IDs, private paths and identifying data. Avoid
public issues and raw configuration backups for security reports.

The current development branch is `testing`. The first stable version is pending.
Ypsi stores settings on the Mac and uses no account, telemetry or update service.
Display changes can disrupt output. Previewed modes and layouts attempt automatic
recovery. An input change may require using the monitor’s buttons to return.

The app uses Hardened Runtime and runs outside App Sandbox. Access to undocumented
DDC and virtual display interfaces is isolated and checked at runtime. Stable Mac
binaries require Developer ID signing, Apple notarization and a stapled ticket.
The source preview is compiled and signed locally for the current machine.
Never disable Gatekeeper, SIP or privacy protections to run Ypsi.
