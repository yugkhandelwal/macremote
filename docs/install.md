# Installing MacRemote

This page is for building MacRemote from source. If someone gave you a `.dmg`, follow `docs/setup-guide.md` instead. To share the app, see `docs/sharing.md`.

MacRemote has three parts: the Mac app, your own relay on Cloudflare's free plan, and a web app on your iPhone's Home Screen. Setting it up takes about 15 minutes.

## 1. The relay and phone page

You need a free Cloudflare account. Then, from the repository:

```sh
cd services/signaling
npm ci
npx wrangler login
npx wrangler deploy
npx wrangler logout   # optional; deploying again needs a new login
```

Wrangler prints the relay address, such as `https://macremote.<your-subdomain>.workers.dev`. That address is both the relay the Mac connects to and the page your iPhone opens. Keep it to yourself. Only paired phones can connect, but there's no reason to publish it.

The relay also serves the phone app, and phones update themselves from it, so guard the Cloudflare account like a key: turn on two-factor sign-in, and if you deploy from a script or CI, use an API token limited to Workers on this account rather than a global key.

### Optional: a fallback for strict networks

Some office, school and hotel networks block direct connections, so the phone can't connect there. Cloudflare's TURN service passes the (still encrypted) picture along in that case.

1. In the Cloudflare dashboard, open **Realtime › TURN Server** and create a TURN key. Copy its **Turn Token ID** and **API Token**.
2. Give them to the relay:

   ```sh
   npx wrangler secret put TURN_KEY_ID
   npx wrangler secret put TURN_KEY_API_TOKEN
   ```

The relay hands short-lived credentials only to Macs that prove who they are, and each Mac passes them only to its paired phones. TURN is billed by traffic beyond a free monthly allowance; check Cloudflare's current pricing. Without these secrets everything works as before, just without the fallback.

## 2. The Mac app

Requirements: macOS 15 or later and Xcode 16 or later.

1. Create the signing certificate once: `tools/make-signing-cert.sh`. macOS ties the Screen Recording and Accessibility permissions to this certificate, so they survive every update.
2. Build, check and install in Applications: `tools/install.sh`. It quits a running MacRemote, replaces it and opens the new one. Use `tools/install.sh --check` to build and check without installing.
   To make an installer for another Mac instead, run `tools/make-dmg.sh`. It writes `dist/MacRemote-<version>.dmg`.
3. On first launch only, MacRemote opens **Set Up MacRemote**. The main window appears when setup is finished. Setup walks through:
   - **Screen Recording.** Allow it in System Settings. If MacRemote still says not allowed, use **Reopen MacRemote**.
   - **Control (Accessibility).** Allow it, then **Test Control**. You can skip this step; phones can then only view.
   - **Relay.** Paste the relay address from step 1 and click **Check Address**.
   - **Your iPhone.** See step 3 below.
   - **Ready.** Turn on **Open MacRemote when you log in**, so the Mac can be reached after a restart.

Run setup again at any time from **Settings › About**.

## 3. The iPhone

1. In Safari, open the relay address and tap **Share › Add to Home Screen**. Open MacRemote from the Home Screen from now on. Safari keeps the Home Screen app's pairing apart from Safari tabs.
2. On the Mac, show the pairing code: during setup, from the main window (**Pair a Phone…**), or from the menu bar icon.
3. In the Home Screen app, tap **Scan Pairing Code** and point the camera at the code.
4. On the Mac, choose **Allow Control** or **View Only**.

The phone can now connect from any network while remote access is on.

## Updating

- **Mac:** pull the changes and run `tools/install.sh` again. Permissions stay, because the signature stays the same.
- **Phone page:** run `npx wrangler deploy` in `services/signaling` again. The Home Screen app reloads itself the next time it's opened.

## Removing

1. Quit MacRemote from its menu bar icon.
2. Delete `/Applications/MacRemote.app`.
3. Optionally, delete these too:
   - `~/Library/Application Support/MacRemote`, which holds paired phones, shared folders and the activity log.
   - The `com.yugkhandelwal.MacRemote` item in Keychain Access, which is the Mac's identity.
4. Remove MacRemote from **System Settings › Privacy & Security** under Screen & System Audio Recording and Accessibility.
