# NXNative Flex

NXNative Flex is a macOS front end for [NxNative](https://github.com/seedds/nxnative). Build game ports for Mac, iPhone, and iPad, queue multiple projects, and export to a folder you choose. You can also import a signed IPA or an Xcode archive and install it on a compatible device.

The interface starts in English. You can choose French, Italian, Spanish, Portuguese, or German from the language menu. Your language and build preferences are restored when you reopen Flex.

## Screenshots

![Prepare a game build with platform, game language, and export settings](docs/screenshots/build-a-game.png)

| Import an IPA | Manage NxNative versions |
| --- | --- |
| <img src="docs/screenshots/import-ipa.png" width="420" alt="IPA import with separate sections for physical devices and simulators"> | <img src="docs/screenshots/engine-menu.png" width="420" alt="Engine menu showing the installed revision, update check, and option to install a specific commit"> |

## Get started

1. Run `Scripts/build-app.sh`, then open `.build/NXNative Flex.app`.
2. Pick the recommended engine revision from the **Engine** menu. The same menu lists recent revisions and lets you return to the previous one.
3. In **Prepare**, select **Build a game** and choose the game files or their folder. Add any updates and DLC alongside the base game. For encrypted formats, select your own local `prod.keys` from **Keys**.
4. Set the target, game language, export folder, and any advanced options. For iPhone or iPad builds, select your Xcode development team and optionally choose a physical device for installation. **Build profiles** saves reusable settings, and each queued job keeps its own settings and NxNative revision.
5. Select **Add to queue**. Open **Queue** in the bottom bar and select **Run queue**. You can close the panel while the build runs. If an export was saved for recovery, reconnect the destination volume and choose **Recover export** in the queue. If the volume is mounted at a different path, use **Locate export folder** from the recovery menu and select the original export folder. **Forget recovery entry** removes the entry and preserves its files. After exporting, open a job’s actions to locate the file or install the IPA on a compatible device.

## Import an IPA

Choose **Import an IPA** in **Prepare**, select an IPA or `.xcarchive`, then choose a physical iPhone or iPad and an export folder. Flex checks the app and the provisioning profile. Xcode can export and sign an archive for the selected team. The device must be registered with that team before the Xcode export. Flex detects local Apple Development identities and lists simulators separately.

Direct re-signing is experimental and intended for apps without embedded frameworks, extensions, App Clips, or Watch apps. Use Xcode for those cases. IPAs support stored or Deflate-compressed entries. Encrypted executables are unsupported. The original import file is preserved. [Apple developer device distribution](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices)

## Requirements

Apple silicon, macOS 14 or later, Xcode with the Metal and iOS components required for your target, ARM64 Python 3.12 or later, and the tools listed in the [NxNative requirements](https://github.com/seedds/nxnative#requirements). Device installation also requires a development account configured in Xcode, pairing, and Developer Mode if prompted.

Advanced options depend on the game. Use your own games and keys. See [verification results](VERIFICATION.md) for the builds and installations that have been tested.

## Contribute

Community contributions are welcome. [Open an issue](https://github.com/Romain04240/nxnative-flex/issues) to report a bug, suggest a feature, or share a compatibility result. Pull requests for fixes, translations, tests, and documentation are welcome.

Include your macOS and Xcode versions, the NxNative revision, and the steps to reproduce a problem. Remove personal paths and signing information from logs before sharing, and keep game files, keys, and provisioning profiles private. Run `swift test` before submitting changes.

## Credits

Powered by [NxNative, by seedds and its contributors](https://github.com/seedds/nxnative).
