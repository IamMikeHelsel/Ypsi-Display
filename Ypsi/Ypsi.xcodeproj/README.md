# Ypsi.xcodeproj

Xcode application and XCTest project configuration.

| File or folder | Purpose |
|---|---|
| `project.pbxproj` | App/test targets, synchronized groups, Utilities category, bundled notices, version and build numbers, direct-distribution settings and Hardened Runtime. |
| `project.xcworkspace/` | Xcode workspace metadata. |
| `xcshareddata/` | Shared build and test scheme. |

User-specific Xcode state stays on the local Mac and is excluded from Git.
The app excludes internal documentation and editor settings. Its resources include
the [hardware risk notice and EULA](../../EULA.txt), [MIT license](../../LICENSE)
and [privacy manifest](../Ypsi/PrivacyInfo.xcprivacy).
