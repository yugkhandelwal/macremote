# Troubleshooting

## The phone says "Waiting for your Mac"

- Is remote access on? The menu bar icon shows a laptop with a slash when it's off. Turn it on from the menu bar or the main window.
- Is the Mac asleep? A sleeping Mac can't be reached. **Settings › Keep this Mac awake while remote access is on** prevents idle sleep. Closing a laptop's lid still puts it to sleep unless it's connected to a display and power.
- Is the relay address right? **Settings › Connection › Check and Use** checks that the relay answers.
- After a restart, MacRemote only comes back if **Open MacRemote when you log in** is on. That setting needs the app installed in Applications.

## The phone says the network is blocking the connection

The phone reached your relay, but no direct route to the Mac opened. Some office, school, hotel and mobile networks do this.

- Try another network: switch the phone between Wi-Fi and mobile data.
- If it happens often, set up the fallback route once. See [A fallback for strict networks](install.md#optional-a-fallback-for-strict-networks). The picture stays encrypted, and the phone uses the fallback only when a direct route fails.

## Pointer and keys do nothing

The phone shows the key bar, so the Mac offered control, but nothing reacts.

1. In MacRemote, go to **Settings › Privacy and security › Accessibility › Test**. If it says macOS is ignoring the permission, the Accessibility entry belongs to an earlier build.
2. In **System Settings › Privacy & Security › Accessibility**, select MacRemote and click **−**. Then click **+** and add `/Applications/MacRemote.app` again.
3. Quit MacRemote from its menu bar icon and open it again. Reopen the phone app too.

Each session ends with an "Input check" line in the activity log. It shows what the phone sent and what the Mac received and applied, which tells you which side dropped the input.

## The picture is black or never appears

Screen Recording isn't allowed, or macOS hasn't applied it yet. Allow MacRemote under **Privacy & Security › Screen & System Audio Recording**, then quit and reopen MacRemote.

## The Home Screen app shows an old version

It reloads itself when it's opened after a deploy, and every 5 minutes while it isn't connected. To force it, close the app from the app switcher and open it again.

## Scanning the pairing code fails

- The code works once, for 5 minutes. Show a new one.
- Scan with **Scan Pairing Code** inside the Home Screen app, not with the Camera app. A pairing made in Safari belongs to Safari, not to the Home Screen app.
- The code is for one relay. The phone page must come from the same relay address the Mac uses.

## Picture lags or looks soft

- While a phone is connected, the Mac's main window shows the route. A route through a relay adds delay. Home Wi-Fi normally connects directly. After each session the activity log has a **Delay check** line: a high *network round trip* is the connection, a high *phone waiting* is uneven Wi-Fi, and a high *Mac encoding* is the Mac being busy.
- On the phone, **Display › Automatic** switches between Sharp and Fast as the network changes. Choose **Fast** to stay on a quarter as many pixels, **Sharp** to keep as much detail as the phone can show, or **Full** to always get every pixel, with a little more delay and data.
- Showing a single window instead of a whole display, from the **Screen** button, sends fewer pixels and makes small text bigger on the phone.

## The window I was showing disappeared

When a shown window closes, the Mac switches back to the main display, and the phone says so. Choose another window from **Screen**.

## Where the logs are

- **Activity log:** open it from the menu bar icon or the main window. It's stored in `~/Library/Application Support/MacRemote/activity.log` and records connections, pairing and file transfers, never screen content or typing.
- **Developer output:** run the app from Xcode to see live frame and connection statistics in the console.
