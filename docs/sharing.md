# Sharing MacRemote with someone

Each person who installs MacRemote controls only their own Mac from their own iPhone. Sharing the app never gives anyone access to your Mac, and it never gives you access to theirs.

## 1. Build the installer

```sh
tools/make-dmg.sh
```

This builds the Release app (Apple silicon and Intel) and writes `dist/MacRemote-<version>.dmg`. The disk image opens to a window where you drag MacRemote into Applications. The first time you run the script, macOS asks whether it may control Finder, which arranges that window. Allow it.

## Publish a release (optional)

To keep the README's Download link current, attach the DMG to a GitHub release under the fixed name `MacRemote.dmg`:

```sh
cp dist/MacRemote-<version>.dmg dist/MacRemote.dmg
gh release create v<version> dist/MacRemote.dmg --title "MacRemote <version>" --notes "…"
```

The link `releases/latest/download/MacRemote.dmg` always points to the newest release, and anyone can download from it.

## 2. Send the file

The DMG is about 15 MB. Any of these work:

- **AirDrop**, for someone nearby.
- **iCloud Drive, Google Drive or Dropbox:** upload the file and send a link.
- **Messages or WhatsApp,** as a file attachment.
- **A USB drive.**

Avoid public posts. MacRemote isn't notarized by Apple, so it's meant for people you know.

## 3. Give them a relay address

Their Mac and iPhone need a relay to find each other. Choose one:

- **Use yours (simplest).** Send them your relay address privately. Each Mac gets its own identity and its own pairings, so sharing a relay doesn't link your devices. The relay can't see anyone's screen, typing or files. It only passes the signed messages that start each connection, and the picture travels directly between their own phone and Mac. Cloudflare's free plan comfortably covers a few people.
- **Their own.** They create a free Cloudflare account and deploy the relay from the source code (see `docs/install.md`). This needs Node.js and a copy of the repository. They can clone it from GitHub.

## 4. Send the setup guide

Send them `docs/setup-guide.md`, or a PDF of it. It covers everything they need:

- requirements
- installing from the DMG
- the one-time **Open Anyway** step in Privacy & Security
- the setup assistant
- adding the phone app to the Home Screen and pairing

## Updates

From 0.9, people can update in **Settings** once you publish a release whose DMG is named `MacRemote.dmg` and whose tag is the app's version, such as `v0.9.0`. For older versions, run `tools/make-dmg.sh` again and send the new DMG. They quit MacRemote, drag the new copy onto Applications and choose Replace. Their pairings, settings and permissions carry over.

That works because every build is signed with the same **MacRemote Local Signing** certificate in your keychain. Keep that certificate safe and never send it to anyone. If you lose it and make a new one, everyone has to allow Screen Recording and Accessibility again after their next update.

## What they'll see the first time

macOS says it can't check MacRemote for malicious software, because the app isn't signed with an Apple Developer ID. They open it once through **System Settings › Privacy & Security › Open Anyway**. Removing that step for everyone would need an Apple Developer Program membership ($99 a year) to sign and notarize the app.
