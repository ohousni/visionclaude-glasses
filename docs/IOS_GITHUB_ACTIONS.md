# Building and installing the iPhone app without a Mac

GitHub compiles the app on one of its own Macs and gives you an **unsigned** IPA. You then sign and install it from Windows with your Apple ID.

If you have a Mac, use `./setup.sh` instead. It is simpler, and nothing here changes it.

## What has been checked

| Step | Status |
|---|---|
| Compiling for a physical arm64 iPhone and packaging the IPA | Checked by every workflow run |
| `set-ipa-identity.ps1` on Windows | Checked by every workflow run, on the IPA it just built |
| Signing and installing with Sideloadly or AltStore | **Not tested.** Needs an iPhone and an Apple ID |
| `development` signing in the workflow | **Not tested.** Needs a paid Apple team |
| Registering with Meta AI, camera, audio, glasses button | **Not tested with an IPA built this way.** Needs glasses. The project's own testing was on Gen 2 only |

## 1. Build the IPA

1. In your fork, open **Actions**. Enable workflows if GitHub asks.
2. Optional: under **Settings → Secrets and variables → Actions → Variables**, add:
   - `IOS_BUNDLE_IDENTIFIER`: an ID unique to you, such as `com.yourname.visionclaude`
   - `IOS_DEVELOPMENT_TEAM`: your 10-character Apple Team ID, if you know it

   These are not secrets, but they do appear in the build and its logs, which anyone can see in a public repository. You can set both on your PC instead (step 2).
3. Choose **iOS build → Run workflow**, and pick your branch.
4. When it finishes, download **VisionClaude-unsigned-ipa** from the run's **Artifacts** and unzip it. The IPA is inside. Artifacts are kept for 14 days.

The **Run workflow** button only appears once the workflow is on your default branch.

**The build never starts?** GitHub sometimes has no Mac free. The run then ends after about 15 minutes with "The job was not acquired by Runner". Run it again and pick the other **runner**. Intel is the default because Apple silicon runs never started while this was being built (December 2026). The IPA is arm64 either way.

**The build fails?** The run's summary lists the compiler errors, and **ios-build-logs** has the full log and Xcode result bundle.

## 2. Set your Team ID and bundle ID

Meta's SDK reads your Apple Team ID from inside the app. Meta says the app [won't connect if its identifiers are wrong](https://wearables.developer.meta.com/docs/develop/dat/build-integration-ios/). A signing tool may not fill this in, so do it before signing:

```powershell
powershell -ExecutionPolicy Bypass -File .\ClaudeVision\ios\scripts\set-ipa-identity.ps1 -Ipa .\VisionClaude-unsigned-arm64.ipa -TeamId ABCDE12345 -BundleId com.yourname.visionclaude
```

This writes a new IPA next to the original. Skip it if you set both variables in step 1.

**Finding your Team ID.** With a paid account it is under **Membership details** at [developer.apple.com/account](https://developer.apple.com/account). A free Apple ID has no such page. If you have any IPA already signed with your Apple ID, for example one saved with Sideloadly's export option, this prints the Team ID from it:

```powershell
powershell -ExecutionPolicy Bypass -File .\ClaudeVision\ios\scripts\set-ipa-identity.ps1 -ShowTeamId .\signed.ipa
```

## 3. Sign and install from Windows

On the iPhone, turn on **Settings → Privacy & Security → Developer Mode**. It may only appear after a first install attempt. Connect with a data cable, unlock the phone and tap **Trust**.

### Sideloadly

1. Install [Sideloadly](https://sideloadly.io/) and the iTunes and iCloud versions it links to. It does not work with the Microsoft Store versions.
2. Drop in the IPA from step 2, enter your Apple ID, and check under the advanced options that the bundle ID is the one you chose. Start.
3. On the iPhone: **Settings → General → VPN & Device Management → your Apple ID → Trust**.

Sideloadly can renew the app automatically while the PC is on and can reach the phone.

### AltStore Classic

Follow [AltStore's Windows guide](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows), then add the IPA under **My Apps → +**. AltStore itself uses one of your three app slots. AltStore may change the bundle ID, so prefer Sideloadly if Meta registration fails.

Both tools ask for your Apple ID. That is between you and the tool: never put an Apple password in GitHub.

## 4. Meta and the glasses

1. **Verify your developer account.** Since December 9, 2026, Developer Mode needs a [verified Meta developer account](https://wearables.developer.meta.com/docs/develop/verification/). As an individual: register in the Wearables Developer Center, create an organization, and complete identity verification with a government photo ID and a live selfie. You must be 18 or over.
2. **Designate your test account.** In **Team → Members → Connect**, link the personal Meta account you use in the Meta AI app. You get one.
3. **Turn on Developer Mode.** In Meta AI: **Settings → App Info**, tap the version five times. Then turn the glasses off and on with the power switch.
4. In VisionClaude: **Settings → Connect Glasses via Meta AI**, approve, and choose Meta Ray-Ban as the camera.

**Ray-Ban Meta Gen 1** is on [Meta's supported list](https://developers.meta.com/wearables/faq/), which covers the Wayfarer. The glasses need firmware V130+ and Meta AI V292+. Nobody has reported testing this app on Gen 1 yet. Meta also limits the toolkit to countries where its AI glasses are sold.

## Free or paid Apple account?

A free Apple ID should be enough for the default build, because the only entitlement it asks for is a keychain group. Apple's [capability table](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) shows:

| Used by | Capability | Free | Paid |
|---|---|---|---|
| Default build | Keychain sharing | Yes | Yes |
| Default build | Background modes (audio, Bluetooth) | Yes | Yes |
| Wi-Fi glasses video | Hotspot | **No** | Yes |
| Wi-Fi glasses video | Access Wi-Fi information | **No** | Yes |

[Limits of a free Apple ID](https://developer.apple.com/help/account/basics/about-your-developer-account/): the app stops opening after **7 days** and must be signed again, with at most 3 such apps on a phone and 10 App IDs per 7 days. Keep the same bundle ID and Apple ID when renewing, so your settings survive.

Without the Wi-Fi capabilities, glasses video uses Bluetooth at 504×896, 15 fps. If that is too limiting, the cheapest supported step up is the **Apple Developer Program, US$99 a year**. Signatures then last a year, and Wi-Fi video becomes possible.

## Signing inside GitHub (paid team)

Only needed for Wi-Fi video, or to skip Sideloadly's signing. In your Apple developer account:

1. Register your iPhone and an App ID with your bundle ID. For Wi-Fi video, turn on **Hotspot** and **Access Wi-Fi Information** for it.
2. Create an **Apple Development** certificate and export it as a password-protected `.p12`.
3. Create an **iOS App Development** profile for that App ID, certificate and iPhone.

Set both variables from step 1, and add these repository **secrets**:

| Secret | Value |
|---|---|
| `IOS_CERTIFICATE_P12_BASE64` | the `.p12`, base64-encoded |
| `IOS_CERTIFICATE_PASSWORD` | its password |
| `IOS_PROVISIONING_PROFILE_BASE64` | the `.mobileprovision`, base64-encoded |

To copy a file as base64:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\certificate.p12")) | Set-Clipboard
```

Then run the workflow with **signing: development**, and tick **wifi_streaming** if you want it. The certificate goes into a temporary keychain that is deleted after the build. Pull requests never use it. In a public repository, anyone signed in to GitHub can download the signed IPA, but it only runs on iPhones in your profile. Never commit a `.p12` or a profile.

## Troubleshooting

| Problem | Try |
|---|---|
| "maximum App ID limit" | You created 10 App IDs in 7 days. Wait, and reuse one bundle ID. |
| "maximum number of installed apps" | A free Apple ID allows 3 sideloaded apps. Remove one. |
| The app won't open after a week | The free signature expired. Install the same IPA again. |
| The app installs but Meta registration fails | Check Developer Mode is still on, that Meta AI uses your designated account, and that the Team ID in the app is the one you signed with (step 2). |
| "Unsupported capability" or Hotspot errors | The build has Wi-Fi video on. Rebuild with **wifi_streaming** off. |
