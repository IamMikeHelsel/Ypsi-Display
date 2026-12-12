# Homebrew

Ypsi's public tap is [IamMikeHelsel/homebrew-ypsi](https://github.com/IamMikeHelsel/homebrew-ypsi).
The initial tap uses a source formula. This directory prepares its replacement
once the first notarized [Ypsi-Display release](https://github.com/IamMikeHelsel/Ypsi-Display/releases)
is public. The tap uses the `main` branch.

| File | Purpose |
|---|---|
| `README.md` | Release checks, migration and manual tap updates. |
| `prepare_tap.py` | Verify a local release, optionally compare the public assets and stage a standalone tap in a new directory. |
| `tap-readme.md` | Public instructions for installing and upgrading the stable cask. |
| `ypsi.rb.in` | Cask template with a versioned GitHub download and fixed SHA-256. |
| `test_tap.py` | Offline checks for package rejection, release identity, checksum pinning and tap layout. |

## Prepare a stable tap update

1. Follow [release preparation](../docs/building.md) on a trusted Mac. Keep the
   finalized ZIP and its adjacent SHA-256 file. For a local rehearsal before
   publication omit `--verify-public`. A local rehearsal still requires a
   stapled, signed app and a valid checksum.
2. Publish the accepted stable release and both files on `IamMikeHelsel/Ypsi-Display`
   through the separate release process. Preserve existing versions and their
   bytes. Use a new version for changed builds.
3. From a reviewed checkout, run the following command with an unused directory.

```bash
python3 Homebrew/prepare_tap.py /tmp/Ypsi-Stable/Ypsi-v1.1.0.zip /tmp/homebrew-ypsi --verify-public
```

The public check reads GitHub without credentials. It rejects drafts, prereleases,
wrong tags and any difference between the local and published assets. The command
writes a staging directory only. No runner, tap token or automatic push is involved.

4. Compare the staged files with a clean checkout of the public tap. For the
   **first stable version**, manually retire `Formula/ypsi.rb` in the same change
   that adds `Casks/ypsi.rb`. Preserve the formula directory's README and mark
   the transition there. Shipping both under the same token makes the short
   install command ambiguous. For later versions review the version and digest
   changes. Copy the staged files, review the diff and publish the tap change to
   `main` separately.
5. On a clean test Mac, check the installation and launch using the
   [tap instructions](tap-readme.md). Check an upgrade from the prior cask too.

[Homebrew tap trust](https://docs.brew.sh/Tap-Trust) applies separately to formulae
and casks. A fully qualified install selects the intended cask. The
[livecheck strategy](https://docs.brew.sh/Brew-Livecheck) discovers stable versions
without changing the pinned [cask checksum](https://docs.brew.sh/Cask-Cookbook#stanza-sha256).

Run `python3 -B Homebrew/test_tap.py` for disposable fixtures. No tap or installation
is changed by these tests.
