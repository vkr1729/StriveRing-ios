#!/usr/bin/env bash
# Build StriveRing on Linux with xtool + the Xcode 27 Darwin SDK (`xtool sdk
# install`), no macOS runner needed:
#   1. run the core tests natively (scoring, live timer, JSON store)
#   2. build the arm64 app with xtool and validate the bundle
#   3. write dist/StriveRing-unsigned.ipa
#   4. with --sign, sign it with DNS Guard's tools/resign-ios.sh (~/.iphone-cert)
#      into dist/StriveRing-signed.ipa (gitignored: it embeds the profile)
#
# Usage: scripts/build-ipa.sh [debug|release] [--sign] [--skip-tests]   (default: release)
# Env:   SWIFT_TOOLCHAIN_BIN  Swift toolchain matching the SDK's compiler
#                             (default: Swift 6.4.2 under ~/.local/share)
#        DNS_DIR              DNS Guard checkout (default: ~/DNS)
set -euo pipefail

CONFIGURATION="release"; SIGN=0; TESTS=1
for arg in "$@"; do
    case "$arg" in
        debug|release) CONFIGURATION="$arg" ;;
        --sign) SIGN=1 ;;
        --skip-tests) TESTS=0 ;;
        *) echo "usage: $0 [debug|release] [--sign] [--skip-tests]" >&2; exit 64 ;;
    esac
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SWIFT_TOOLCHAIN_BIN="${SWIFT_TOOLCHAIN_BIN:-$HOME/.local/share/swift-6.4.2-RELEASE-ubuntu26.04/usr/bin}"
DNS_DIR="${DNS_DIR:-$HOME/DNS}"
SDK_DIR="$HOME/.swiftpm/swift-sdks/darwin.artifactbundle"

[ -x "$SWIFT_TOOLCHAIN_BIN/swift" ] || { echo "error: Swift toolchain not found at $SWIFT_TOOLCHAIN_BIN (set SWIFT_TOOLCHAIN_BIN)" >&2; exit 1; }
command -v xtool >/dev/null || { echo "error: xtool is not on PATH" >&2; exit 1; }
[ -d "$SDK_DIR" ] || { echo "error: Darwin SDK missing; run: xtool sdk install" >&2; exit 1; }
export PATH="$SWIFT_TOOLCHAIN_BIN:$PATH"

# xtool's AppImage and the toolchain both print a harmless libxml2 notice.
quiet() { "$@" 2> >(grep -v 'libxml2.so.2: no version information' >&2); }

echo "== $(quiet swift --version 2>&1 | head -n1)"
echo "== SDK: $(ls "$SDK_DIR/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/" | grep -E 'iPhoneOS[0-9]' | tr '\n' ' ')"

cd "$REPO_ROOT"

if [ "$TESTS" = 1 ]; then
    echo "== core tests (Linux)"
    STRIVERING_CORE_ONLY=1 quiet swift test --scratch-path .build/linux 2>&1 |
        grep -E 'error|failed|Executed .* tests' | tail -n 4
    # pipefail doesn't see swift's status through the grep above; re-check.
    STRIVERING_CORE_ONLY=1 quiet swift test --scratch-path .build/linux >/dev/null 2>&1 ||
        { echo "error: core tests failed (STRIVERING_CORE_ONLY=1 swift test)" >&2; exit 1; }
fi

echo "== xtool build ($CONFIGURATION)"
quiet xtool dev build --configuration "$CONFIGURATION" --ipa
IPA="$REPO_ROOT/xtool/StriveRing.ipa"
[ -s "$IPA" ] || { echo "error: xtool did not produce $IPA" >&2; exit 1; }

# Validate the bundle, and that the xtool plist and project.yml agree.
python3 -I - "$IPA" "$REPO_ROOT/project.yml" <<'PY'
import plistlib, re, struct, sys, zipfile
ipa, project = zipfile.ZipFile(sys.argv[1]), open(sys.argv[2]).read()
app = "Payload/StriveRing.app/"
info = plistlib.loads(ipa.read(app + "Info.plist"))
binary = ipa.read(app + "StriveRing")
yml = lambda key: re.search(rf'{key}: "?([^"\n]+)"?', project).group(1)

def min_os(b):
    ncmds, off = struct.unpack("<I", b[16:20])[0], 32
    for _ in range(ncmds):
        cmd, size = struct.unpack("<II", b[off:off + 8])
        if cmd == 0x32:  # LC_BUILD_VERSION
            v = struct.unpack("<I", b[off + 12:off + 16])[0]
            return f"{v >> 16}.{(v >> 8) & 0xff}"
        off += size

checks = {
    "arm64 Mach-O executable": binary[:4] == b"\xcf\xfa\xed\xfe" and binary[4:8] == b"\x0c\x00\x00\x01",
    "bundle id com.kedar.strivering": info.get("CFBundleIdentifier") == "com.kedar.strivering",
    "MinimumOSVersion = project.yml": info.get("MinimumOSVersion") == yml("IPHONEOS_DEPLOYMENT_TARGET") == min_os(binary),
    "version = project.yml": (info.get("CFBundleShortVersionString"), info.get("CFBundleVersion"))
        == (yml("MARKETING_VERSION"), yml("CURRENT_PROJECT_VERSION")),
    "iPhone only, portrait, light": info.get("UIDeviceFamily") == [1]
        and info.get("UISupportedInterfaceOrientations") == ["UIInterfaceOrientationPortrait"]
        and info.get("UIUserInterfaceStyle") == "Light",
    "home-screen icons": all(app + f in ipa.namelist() for f in ("AppIcon60x60@2x.png", "AppIcon60x60@3x.png")),
}
for name, ok in checks.items():
    print(f"{'✓' if ok else '✗'} {name}")
print(f"  {info['CFBundleShortVersionString']} ({info['CFBundleVersion']}), iOS {info['MinimumOSVersion']}+")
sys.exit(0 if all(checks.values()) else 1)
PY

mkdir -p dist
cp "$IPA" dist/StriveRing-unsigned.ipa
echo "✓ dist/StriveRing-unsigned.ipa ($(du -h dist/StriveRing-unsigned.ipa | cut -f1))"

[ "$SIGN" = 1 ] || exit 0

RESIGN="$DNS_DIR/tools/resign-ios.sh"
[ -x "$RESIGN" ] || { echo "error: $RESIGN not found (set DNS_DIR)" >&2; exit 69; }
"$RESIGN" dist/StriveRing-unsigned.ipa dist/StriveRing-signed.ipa
echo "✓ dist/StriveRing-signed.ipa (not committed; install via DNS Guard Apps, ideviceinstaller or SideStore)"
