# Build Minis Unified

## Requirements

The native dependency job uses macOS 26 ARM64, Xcode and its Metal Toolchain, Go 1.26 and Homebrew. The reverse-tools job uses ARM64 Linux with Docker. The final application archive runs on macOS with Xcode; the checked-in workflow uses `macos-26-intel` because the assembled native payload is iOS arm64 and host `fakefsify` is rebuilt for that runner.

All application source, native build scripts, `ish-jit.patch` and ModKit integration helpers are present in this repository. The pinned `deps/ish` submodule is upstream open-source source, not a private dependency. Original platform build notes remain in [BUILDING.md](BUILDING.md).

## GitHub Actions

1. Run **Unified native dependencies from source** (`.github/workflows/clean116-native.yml`) from `main`. It builds iSH/JIT, LAME, FFmpeg, rootfs, rclone and the aarch64 reverse-tool rootfs from source. Wait for both jobs to succeed; record its run ID.
2. Run **Minis repaired source final IPA** (`.github/workflows/runtime-final.yml`) from the same source commit. Set `native_repository` to `musnm/minis-unified` and `native_run` to the successful run ID from step 1.
3. The final job checks the source/settings contracts, executes the production host/context regression check, parses the changed Swift, verifies the native payload checksum and iSH/JIT provenance, converts the reverse rootfs, archives Release, signs app/extensions, verifies arm64 and ZIP integrity, and creates SHA-256 sums.
4. A successful job uploads the validation files and IPA as one artifact and publishes the same files to a source-linked GitHub Release. A successful build is not physical-device runtime acceptance; read `VALIDATION.txt`.

To reuse the already-built public dependency payload for this integration, the known successful donor run is `musnm/minis-pro-kit` run `52018122585`. Supply both values explicitly. Those Actions artifacts expire; build fresh dependencies using step 1 when unavailable. No application Swift or settings sources are imported from that repository during the final build.

## Local check and archive

```sh
git clone --recurse-submodules https://github.com/musnm/minis-unified.git
cd minis-unified
python3 source-build/check_runtime_repairs.py .
# On macOS, executes real production host-access and context resolution code:
python3 clean116/check_host_context.py .
```

The workflow documents the remaining exact commands and environment. `source-build/build_native.py` runs from repository root. Put its native artifact in `native-payload/` and the reverse rootfs artifact in `reverse-payload/`; `source-build/assemble_current.py` requires `GH_TOKEN`, `GITHUB_REPOSITORY`, `GITHUB_SHA`, `NATIVE_RUN` and `NATIVE_REPOSITORY` to verify provenance before unpacking. It records the actual source commit and payload SHA-256.

Copy `src/ios/Configs/ProviderCustomization.xcconfig.example` to `ProviderCustomization.xcconfig`, then archive the `Minis` scheme in `src/ios/Minis.xcodeproj`. `source-build/sign_app.py` takes `--app`, `--source .` and `--report`; it removes launch-prohibited entitlements and verifies the final app/extensions. The IPA is intended for an installation method supporting its requested permissions, not a normal provisioning profile. Real JIT is separately self-tested at runtime and can remain unavailable on a given OS/device.
