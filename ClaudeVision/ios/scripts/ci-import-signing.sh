#!/bin/bash
# Loads an Apple Development certificate and provisioning profile from environment
# variables (GitHub Secrets) into a throwaway keychain. CI only.

set -euo pipefail

: "${RUNNER_TEMP:?This script is for GitHub Actions}" "${GITHUB_ENV:?}"
for v in IOS_CERTIFICATE_P12_BASE64 IOS_CERTIFICATE_PASSWORD IOS_PROVISIONING_PROFILE_BASE64; do
  [[ -n "${!v:-}" ]] || { echo "::error::Add the repository secret $v, or choose signing: unsigned."; exit 1; }
done

KEYCHAIN="$RUNNER_TEMP/visionclaude.keychain-db"
KEYCHAIN_PASSWORD="$(uuidgen)"
P12="$RUNNER_TEMP/certificate.p12"
PROFILE="$RUNNER_TEMP/profile.mobileprovision"
trap 'rm -f "$P12" "$PROFILE" "$PROFILE.plist"' EXIT
umask 077

printf "%s" "$IOS_CERTIFICATE_P12_BASE64" | base64 -D > "$P12"
printf "%s" "$IOS_PROVISIONING_PROFILE_BASE64" | base64 -D > "$PROFILE"

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 3600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$P12" -k "$KEYCHAIN" -f pkcs12 -P "$IOS_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" > /dev/null
security list-keychains -d user -s "$KEYCHAIN" login.keychain-db

security cms -D -i "$PROFILE" > "$PROFILE.plist"
UUID="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$PROFILE.plist")"
for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
  mkdir -p "$dir"
  cp "$PROFILE" "$dir/$UUID.mobileprovision"
done
echo "IOS_PROFILE_UUID=$UUID" >> "$GITHUB_ENV"
echo "Signing certificate and profile loaded."
