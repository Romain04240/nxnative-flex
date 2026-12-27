# NXNative Flex

![NXNative Flex engine version menu](docs/screenshots/engine-menu.png)

**En français :** interface macOS pour NxNative, avec file de projets, profils réutilisables et gestion des versions du moteur.

[**Download NXNative Flex for macOS / Télécharger**](https://github.com/Romain04240/nxnative-flex/releases/tag/v0.2.0) · Apple silicon · macOS 14+ · Release notes and SHA-256 checksum

[← All projects / Tous les projets](https://github.com/Romain04240)

NXNative Flex is a macOS front end for [NxNative](https://github.com/seedds/nxnative). Build game ports for Mac, iPhone, and iPad, queue multiple projects, and export to a folder you choose. You can also import a signed IPA or an Xcode archive and install it on a compatible device.

The interface starts in English. You can choose French, Italian, Spanish, Portuguese, or German from the language menu. Your language and build preferences are restored when you reopen Flex.

## Screenshots

![Prepare a game build with platform, game language, and export settings](docs/screenshots/build-a-game.png)

**Import an IPA**

<img src="docs/screenshots/import-ipa.png" width="420" alt="IPA import with separate sections for physical devices and simulators">

## Get started

1. Run `Scripts/build-app.sh`, then open `.build/NXNative Flex.app`.
2. Pick the recommended engine revision from the **Engine** menu. The same menu lists recent revisions and lets you return to the previous one.
3. In **Prepare**, select **Build a game** and choose the game files or their folder. Add any updates and DLC alongside the base game. For encrypted formats, use the official signed build. Open **Keys**, import your own `prod.keys` under **Manage key versions**, and select the version to use.
4. Set the target, game language, export folder, and any advanced options. For iPhone or iPad builds, select your Xcode development team and optionally choose a physical device for installation. **Build profiles** saves reusable settings, and each queued job keeps its own settings and NxNative revision.
5. Select **Add to queue**. Open **Queue** in the bottom bar and select **Run queue**. You can close the panel while the build runs. If an export was saved for recovery, reconnect the destination volume and choose **Recover export** in the queue. If the volume is mounted at a different path, use **Locate export folder** from the recovery menu and select the original export folder. **Forget recovery entry** removes the entry and preserves its files. After exporting, open a job’s actions to locate the file or install the IPA on a compatible device.

If you previously added key files by path, use **Keys → Import existing keys** to import those versions into the local macOS Keychain. Profiles and queued builds keep their selected version. The original files stay in place.

Flex keeps the previous settings format until it verifies a Keychain import. Once that happens, use the newer release to continue any pending imports and to edit the key catalogue.

Local development builds use their own settings and cache. Open the official signed build to migrate keys from an earlier release.

## Import an IPA

Choose **Import an IPA** in **Prepare**, select an IPA or `.xcarchive`, then choose a physical iPhone or iPad and an export folder. Flex checks the app and the provisioning profile. Xcode can export and sign an archive for the selected team. The device must be registered with that team before the Xcode export. Flex detects local Apple Development identities and lists simulators separately.

Direct re-signing is experimental and intended for apps without embedded frameworks, extensions, App Clips, or Watch apps. Use Xcode for those cases. IPAs support stored or Deflate-compressed entries. Encrypted executables are unsupported. The original import file is preserved. [Apple developer device distribution](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices)

## Requirements

Apple silicon, macOS 14 or later, Xcode with the Metal and iOS components required for your target, ARM64 Python 3.12 or later, and the tools listed in the [NxNative requirements](https://github.com/seedds/nxnative#requirements). Device installation also requires a development account configured in Xcode, pairing, and Developer Mode if prompted.

Advanced options depend on the game. Use your own games and keys. See [verification results](VERIFICATION.md) for the builds and installations that have been tested.

## Contribute

Community contributions are welcome. [Open an issue](https://github.com/Romain04240/nxnative-flex/issues) to report a bug, suggest a feature, or share a compatibility result. Pull requests for fixes, translations, tests, and documentation are welcome.

Include your macOS and Xcode versions, the NxNative revision, and the steps to reproduce a problem. Remove personal paths and signing information from logs before sharing, and keep game files, keys, and provisioning profiles private. Run `swift test` before submitting changes.

### Developer ID signing and Keychain updates

For an official release, pass a staged app, its Developer ID provisioning profile, and the signing certificate's SHA-1 fingerprint to `Scripts/sign-distribution-app.sh`. The script enforces the official Keychain identity and checks the profile expiration before signing.

Run the signed update test with the Developer ID profile and certificate installed for the official app.

```sh
Scripts/test-keychain-update.sh /path/to/Flex.provisionprofile CERT_SHA1
```

The test installs a frozen v1 and a v2 built from the current Flex code, each from its signed DMG. The v2 fixture adds a test suffix to the service used by a default Flex Keychain store. It removes the synthetic entry when finished. To check a signing renewal, append the updated profile path and its certificate fingerprint.

Set `FLEX_SMOKE_MUTATE_SERVICE=1` to change only the default service in a temporary copy of the v2 source. Expect exit code 1 and the message `Version 2 could not find the synthetic item.`

Set `FLEX_SMOKE_FAIL_SECOND_MOUNT=1` to force a mounting error after v1 has stored the test entry. Expect a nonzero exit and confirmation that v1 removed the synthetic item.

## Credits

Powered by [NxNative, by seedds and its contributors](https://github.com/seedds/nxnative).

## Branch protection

To prevent accidental changes, the main branch is protected: updates go through a pull request, and deletion or force-pushing is blocked. This is a safety measure only. It does not change the project's terms, access to the repository, or anyone's ability to propose contributions.

## Protection de la branche principale

Pour éviter les erreurs accidentelles, la branche principale est protégée : les modifications passent par une pull request, et sa suppression ou la réécriture forcée de son historique sont bloquées. C'est uniquement une mesure de sécurité. Elle ne modifie ni les conditions du projet, ni l'accès au dépôt, ni la possibilité pour chacun de proposer des contributions.
