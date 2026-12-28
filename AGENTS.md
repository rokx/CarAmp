# CarAmp project memory

## Publishing an Android preview

The user wants builds and APK delivery through GitHub Actions by default. Publish updated APKs as GitHub prereleases and return GitHub links. Local builds are only for compilation checks. Skip tests until requested.

Use **CarAmp Android preview** in `.github/workflows/caramp-preview.yml` on `rokx/CarAmp`. GitHub Actions builds the optimized ARM64 APK, signs it with the persistent preview key and publishes a prerelease with a SHA-256 file. A push alone does not publish.

1. Check `git status -sb`, `gh auth status` and `gh release list -R rokx/CarAmp`. Use an unused, increasing Android build number after the plus sign in `pubspec.yaml`. Keep an already prepared number if it is newer than published builds.
2. Review and commit the intended changes, push to `main`, and confirm the remote head matches the intended commit. Dispatch the workflow on that branch.
3. Identify the new run by commit and dispatch time. Wait for it to finish. Inspect failed logs before retrying. Check for an existing tag or release before any rerun.

```sh
repo=rokx/CarAmp
sha=$(git rev-parse HEAD)
gh workflow run caramp-preview.yml --repo "$repo" --ref main
gh run list --repo "$repo" --workflow caramp-preview.yml --commit "$sha" --event workflow_dispatch
# Set run_id to the new run's numeric ID.
gh run watch "$run_id" --repo "$repo" --exit-status
code=$(sed -n 's/^version: .*+\([0-9]*\)$/\1/p' pubspec.yaml)
gh release view "caramp-build-$code" --repo "$repo" --json isDraft,isPrerelease,tagName,targetCommitish,assets,url
```

4. Verify the tag points at the intended commit, the release is public and marked prerelease, and both `CarAmp-build-<code>.apk` and its `.sha256` file are present. Download to a fresh directory, check the checksum and use Android SDK `aapt dump badging` and `apksigner verify --print-certs` to confirm the version, package and signer. Return the release and APK links.

## Update compatibility

- Starting with build 208, use `ORG_GRADLE_PROJECT_carampPreview=true flutter build apk --release --target-platform android-arm64 --no-pub` for preview compilation. Verify that only `arm64-v8a` is packaged. Keep Android vector resources in sync with `images/caramp.svg`.

- The launcher name is **CarAmp Debug** until stable. Preserve package `dev.caramp.player.localpreview` and the build 205 certificate SHA-256 fingerprint `c51207013ee4de421a6b5bfc137cb57f9080c685b07cc4fa2e003870bd76d9fc`. Preview 1 used a different package and key.
- The repository already has Actions secrets `CARAMP_PREVIEW_KEYSTORE_BASE64`, `CARAMP_PREVIEW_STORE_PASSWORD`, `CARAMP_PREVIEW_ALIAS` and `CARAMP_PREVIEW_KEY_PASSWORD`. Keep values private. Never publish an APK signed only with the runner's temporary debug key.
- Build 205 was signed locally and uploaded through a one-time workflow. Future previews use the persistent signing step above. The in-app updater depends on the exact APK filename and increasing build number.
