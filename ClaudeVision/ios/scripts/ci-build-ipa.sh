#!/bin/bash
# Builds the iPhone app for real devices (arm64) and packages it as an IPA.
# Used by .github/workflows/ios-unsigned-build.yml; also runs on any Mac with Xcode and XcodeGen.
#
#   SIGNING=unsigned      (default) no Apple account needed; sign it later, e.g. with Sideloadly
#   SIGNING=development   signs with an installed certificate + profile (see ci-import-signing.sh)

set -euo pipefail

IOS="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${OUT_DIR:-$IOS/build}"
mkdir -p "$OUT_DIR/logs"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
SIGNING="${SIGNING:-unsigned}"
TEAM="${IOS_DEVELOPMENT_TEAM:-}"
BUNDLE_ID="${IOS_BUNDLE_IDENTIFIER:-com.example.visionclaude}"
WIFI="${WIFI_STREAMING:-NO}"
LOGS="$OUT_DIR/logs"
DERIVED="$OUT_DIR/DerivedData"
APP="$DERIVED/Build/Products/Release-iphoneos/ClaudeVision.app"
IPA="$OUT_DIR/VisionClaude-$SIGNING-arm64.ipa"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"

die() { echo "::error::$1"; echo "**Failed:** $1" >> "$SUMMARY"; exit 1; }

[[ "$SIGNING" == "unsigned" || "$SIGNING" == "development" ]] || die "SIGNING must be unsigned or development."
[[ -z "$TEAM" || "$TEAM" =~ ^[A-Z0-9]{10}$ ]] || die "IOS_DEVELOPMENT_TEAM must be a 10-character Apple Team ID."
[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || die "IOS_BUNDLE_IDENTIFIER must look like com.yourname.visionclaude."
[[ "$SIGNING" == "unsigned" || -n "$TEAM" ]] || die "Development signing needs IOS_DEVELOPMENT_TEAM."

xcodebuild -version | tee "$LOGS/xcode-version.txt"
XC_VER="$(awk '/^Xcode /{print $2}' "$LOGS/xcode-version.txt")"
XC_MAJOR="${XC_VER%%.*}"; XC_MINOR="$(echo "$XC_VER.0" | cut -d. -f2)"
if (( XC_MAJOR < 26 || (XC_MAJOR == 26 && XC_MINOR < 4) )); then
  die "Meta's glasses SDK needs Xcode 26.4 or later; this Mac has $XC_VER."
fi

# Same settings file ./setup.sh writes. Never replace one that belongs to a developer's own Mac.
LOCAL_CFG="$IOS/Config/Local.xcconfig"
if [[ -n "${CI:-}" || ! -f "$LOCAL_CFG" ]]; then
  {
    echo "DEVELOPMENT_TEAM = $TEAM"
    echo "PRODUCT_BUNDLE_IDENTIFIER = $BUNDLE_ID"
    if [[ "$WIFI" == "YES" ]]; then
      echo "VC_WIFI_STREAMING = YES"
      echo "CODE_SIGN_ENTITLEMENTS = ClaudeVision/ClaudeVision-WiFi.entitlements"
    fi
  } > "$LOCAL_CFG"
fi

cd "$IOS"
xcodegen generate 2>&1 | tee "$LOGS/xcodegen.log"

if [[ "$SIGNING" == "unsigned" ]]; then
  SIGN_ARGS=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=)
else
  SIGN_ARGS=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=Apple Development" "PROVISIONING_PROFILE_SPECIFIER=${IOS_PROFILE_UUID:?run ci-import-signing.sh first}")
fi

# The XML plist lets set-ipa-identity.ps1 fill in your Team ID on Windows.
if ! xcodebuild \
    -project ClaudeVision.xcodeproj -scheme ClaudeVision -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED" -resultBundlePath "$LOGS/build.xcresult" \
    INFOPLIST_OUTPUT_FORMAT=xml "${SIGN_ARGS[@]}" \
    build > "$LOGS/xcodebuild.log" 2>&1; then
  grep -E "(error|fatal error):" "$LOGS/xcodebuild.log" | sort -u | head -40 | tee "$LOGS/errors.txt" || true
  echo "--- end of xcodebuild.log ---"
  tail -60 "$LOGS/xcodebuild.log"
  { echo "### Compiler errors"; echo '```'; cat "$LOGS/errors.txt"; echo '```'; } >> "$SUMMARY"
  die "xcodebuild failed. The full log is in the ios-build-logs artifact."
fi
tail -3 "$LOGS/xcodebuild.log"

# ── Check it really is an iPhone build ────────────────────────────────────
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Info.plist"; }
BIN="$APP/$(plist CFBundleExecutable)"
[[ "$(lipo -archs "$BIN")" == "arm64" ]] || die "Expected an arm64 binary, got: $(lipo -archs "$BIN")"
xcrun vtool -show-build "$BIN" | tee "$LOGS/platform.txt"
grep -qE "platform (IOS|2)$" "$LOGS/platform.txt" || die "The binary is not built for physical iPhones."
for fw in MWDATCore MWDATCamera MWDATInputs; do
  [[ "$(lipo -archs "$APP/Frameworks/$fw.framework/$fw")" == *arm64* ]] || die "$fw is missing from the app."
done
[[ "$(plist CFBundleIdentifier)" == "$BUNDLE_ID" || -z "${CI:-}" ]] || die "Unexpected bundle identifier."

if [[ "$SIGNING" == "development" ]]; then
  codesign --verify --deep --strict "$APP" || die "The signature does not verify."
  SIGN_STATE="**signed** for team $TEAM. Installs only on devices listed in your provisioning profile."
else
  [[ ! -e "$APP/embedded.mobileprovision" ]] || die "Unsigned build unexpectedly has a provisioning profile."
  SIGN_STATE="**unsigned**. It will not install until you sign it, for example with Sideloadly."
fi

# ── Package ───────────────────────────────────────────────────────────────
STAGE="$OUT_DIR/stage"
rm -rf "$STAGE" "$IPA"
mkdir -p "$STAGE/Payload"
ditto "$APP" "$STAGE/Payload/ClaudeVision.app"
(cd "$STAGE" && zip -qry "$IPA" Payload)
unzip -tq "$IPA"
(cd "$OUT_DIR" && shasum -a 256 "$(basename "$IPA")" | tee "$(basename "$IPA").sha256")

{
  echo "## VisionClaude iPhone build"
  echo "- Architecture: arm64, physical iPhone, iOS $(plist MinimumOSVersion) or later, Xcode $XC_VER"
  echo "- Signing: $SIGN_STATE"
  echo "- Bundle ID: \`$BUNDLE_ID\`"
  echo "- Team ID for Meta's SDK: $([[ -n "$TEAM" ]] && echo "set" || echo "**not set**; run set-ipa-identity.ps1 before signing")"
  echo "- Wi-Fi glasses video: $WIFI"
  echo "- Not tested here: installing, pairing glasses, camera or audio"
} | tee -a "$SUMMARY"
