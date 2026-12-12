# site

Static website for https://ypsi.lab44.dev. Only the output of the build belongs on the public host.

| File | Purpose |
|---|---|
| README.md | Build, release, test and deployment steps |
| index.html | Product page with an interactive preview, Homebrew instructions, hardware notice, compatibility, feedback and FAQ |
| style.css | Responsive typography, landscape, controls and accessibility |
| demo.js | Page-only display simulation and clipboard buttons for visible installation commands |
| ShareCard.swift | SwiftUI layout for link previews, rendered from the existing app icon and wallpaper |
| share.jpg | Public 1200 × 630 link preview for messaging and social apps |
| twilight.webp | Original twilight landscape shared with the Mac workspace |
| workspace.webp | The real SwiftUI workspace rendered with two example displays by WorkspaceRenderTests |
| icons.svg | Local subset of Lucide React 0.561.0 with the ISC and MIT notices embedded |
| ypsi.png | App icon for the page and favicon |
| build.py | Stage assets, notices and sharing metadata for the custom domain or GitHub Pages, and verify optional releases |
| test_site.py | Regression tests for Homebrew instructions, public links, notices, sponsorship, host metadata and release archives |

## Preview

Run these commands from the repository root with Python 3. Choose a fresh output
directory each time. There are no package installs, account services or analytics.

```bash
python3 -B site/test_site.py
python3 -B site/build.py /tmp/ypsi-site
python3 -m http.server 8844 --bind 127.0.0.1 --directory /tmp/ypsi-site
```

Open [the local preview](http://127.0.0.1:8844/). Select Evening and wait 15 seconds.
The original scene should return. Choose Focus, keep it, try another resolution
and revert. Reset restores Daylight. The demo operates on the page alone.
With JavaScript disabled the installation commands, compatibility, support and FAQ still work.
Choose **Install with Homebrew** or **Get Ypsi**. Both the source preview and release put **Before you install**
above the installation links. Check the local [EULA](../EULA.txt) and
[MIT license](../LICENSE) links there and in the footer. The builder copies the
authoritative files byte for byte as `EULA.txt` and `LICENSE.txt`. Serve both as
`text/plain; charset=utf-8`. No acceptance or account is required to read them.

On HTTPS or localhost, choose **Copy commands** and paste into a text editor.
Check for the two lines in the [tap guide](https://github.com/IamMikeHelsel/homebrew-ypsi).
Expand **Prefer brew install Ypsi?** and check the four lines there, including
[trust for the individual formula](https://docs.brew.sh/Tap-Trust). The site
never runs the commands. Check keyboard access, narrow screens and the manual
copy fallback when the browser blocks clipboard access.

## Prepare for hosting

Serve the **contents** of the output directory at the root of a static host.
The default build shows the source preview, the Homebrew commands and the formula
to review before installation. It omits binary downloads. It contains the
page and local assets, social image, sitemap, robots.txt and a `_headers` file.
Use the rules in that file in the host configuration if it does not read them
automatically. The Python development server does not apply these rules.

The [public preview](https://ypsi.lab44.dev/) uses only
the `site` branch of the public repository. Keep the branch separate from
source branches and include its inventory. The Pages host serves files directly
and ignores `_headers`. Keep the existing `CNAME` file, `.nojekyll` and
branch README alongside the default custom-domain build. Update the checked-out
`site` branch by fast-forward before copying files. Never replace its history.

When the icon, wallpaper or headline changes, run `xcrun swift site/ShareCard.swift`
on a Mac and visually review the refreshed `site/share.jpg` before publishing.

Only for a fallback without a custom domain, run
`python3 -B site/build.py /tmp/ypsi-pages --github-pages`. Include the generated
`.nojekyll` file at the root. The builder writes the project URL into the
canonical link, sharing metadata, sitemap and robots.txt. Keep local assets and
notice links relative so they work under either path. The builder versions the
script and stylesheet URLs with a hash of their contents. This lets returning
visitors use the installation buttons immediately after an update.

For a stable release, first follow [the direct distribution process](../docs/building.md)
on macOS. Keep the finalized archive and its adjacent `.zip.sha256` together.

```bash
python3 -B site/build.py /tmp/ypsi-public --release /tmp/Ypsi-Stable/Ypsi-v1.1.0.zip
```

The builder checks the staged bytes using [package.py](../scripts/package.py),
including the checksum, version, signature, stapled ticket and Gatekeeper.
Only a successful verification replaces the source preview and Homebrew steps
with the app download and checksum. The hardware notice stays above the download.
Keep each published version immutable. Retain earlier verified downloads when
replacing a public site so existing version links remain usable.

The `ypsi` alias points to `iammikehelsel.github.io`. Check the root page, icons, demo, support address
(`mike@lab44.dev`), social image, notices and sitemap over HTTPS. Open
[Sponsor Ypsi](https://github.com/IamMikeHelsel/Ypsi-Display/blob/testing/SPONSORS.md)
while signed out to verify that visitors can see the contact instructions.
For releases, download
both files from the public host and run `python3 scripts/package.py verify` on
the downloaded archive. The builder performs no publishing or DNS operations.

### Artwork

The built-in image generation tool created the wallpaper. The site uses `site/twilight.webp` and the Mac app uses `Ypsi/Ypsi/Twilight.jpg`.
The vector master for the app icon is in `Resources/Ypsi.svg`.

To refresh the workspace image, export `Workspace-Light.png` from the XCTest
attachments of [WorkspaceRenderTests](../Ypsi/YpsiTests/WorkspaceRenderTests.swift).
The test draws the real view offscreen with an opaque sidebar selection and
synthetic screen names. Encode that attachment with
`cwebp -q 94 Workspace-Light.png -o site/workspace.webp` and check the dimensions
on the page. Keep identifiers from personal displays out of the image.

<details><summary>Landscape prompt</summary>

Create a single full-bleed ultra-wide 2:1 premium desktop wallpaper, edge-to-edge pure landscape artwork. A breathtaking stylized digital illustration of the Great Lakes at twilight in late summer. Minimal, confident, modernist national park screen print, smooth luminous gradient skies, rich matte ink, a touch of paper grain, clean precise shapes with natural intricate edges. Expansive sweep of a deep midnight indigo sky at the top with a few tiny delicate pinpoint stars, sweeping thin long pale lavender and salmon streaks of cloud across the horizon; tranquil violet to vivid apricot and rose light near the horizon. Small, perfectly round glowing pale golden sun centered EXACTLY at 52% from left and 62% down, just above the distant shore, reflecting as a trail of flecks in a serene lake. Layered headlands of purple rolling ridges with fir trees, receding in luminous mist. A very dark navy pine-covered rocky bluff and a few beautiful tall wind-swept white pine silhouettes on the far left descending toward the middle low in the composition, another on far right, and a tiny lone canoe with paddler in silhouette on the water just off center near the reflection. Elegant, cinematic, magical, super crisp with depth, big simple shapes, not photo. Keep left third very dark (navy, silhouetted cliff) for later overlay. No typography, no graphics, no logos, no UI, no mockup, no border. Wide landscape orientation.

</details>
