# MacRemote setup guide

MacRemote lets you see and use your Mac from your iPhone, at home or anywhere with an internet connection. You can also copy and paste between them and move files. This guide is for anyone installing it from the `MacRemote.dmg` file, either the one you were sent or the one on the repository's [Releases page](https://github.com/yugkhandelwal/macremote/releases/latest) if you have access. Setup takes about 10 minutes.

## What you need

- **A Mac** with macOS 15 Sequoia or later. Apple silicon and Intel Macs both work.
- **An iPhone** with a recent version of iOS and Safari.
- **A relay address.** It starts with `https://` and introduces your iPhone to your Mac. Either the person who gave you MacRemote sends you theirs, or you set up your own for free (see "Your own relay" below).
- **Internet** on both the Mac and the iPhone. They don't need to be on the same network.

## 1. Install on the Mac

1. Double-click the MacRemote `.dmg` file. A window opens with the MacRemote icon and your Applications folder.
2. Drag **MacRemote** onto **Applications**.
3. Eject the MacRemote disk in the Finder sidebar, then delete the `.dmg` if you like.
4. Open MacRemote from Applications or Launchpad.

**The first time you open it,** macOS says it can't check MacRemote for malicious software. This happens because MacRemote isn't distributed through Apple. To open it:

1. Click **Done** in that message, not Move to Trash.
2. Open **System Settings › Privacy & Security** and scroll down to Security.
3. Next to "MacRemote was blocked to protect your Mac", click **Open Anyway**. Then confirm with your password or Touch ID.

You only do this once. Updates open normally.

## 2. The setup assistant

MacRemote opens its setup assistant once, on first launch. When you finish, the main window opens. You can run the assistant again from **Settings › About**.

1. **Welcome.** Click **Get Started**.
2. **Screen Recording.** Click **Allow Screen Recording…**. In System Settings, turn on MacRemote under Screen & System Audio Recording. If MacRemote still says it isn't allowed, click **Reopen MacRemote**.
3. **Control.** Click **Open Accessibility Settings…** and turn on MacRemote. Then click **Test Control**, which moves the pointer by one point and back. You can skip this step; your phone will then only be able to view the screen.
4. **Relay.** Paste your relay address and click **Check Address**. A green check means it's reachable.
5. **Your iPhone.** Click **Show Pairing Code** and follow section 3 below on the iPhone.
6. **Ready.** Turn on **Open MacRemote when you log in**, so your Mac can be reached after a restart. Then click **Start Using MacRemote**.

## 3. Set up the iPhone

1. In **Safari**, open your relay address.
2. Tap the **Share** button, then **Add to Home Screen**, then **Add**.
3. Open **MacRemote from your Home Screen**. From now on, always open it from there, because Safari tabs keep their own separate pairing.
4. Tap **Scan Pairing Code**, allow the camera, and point it at the code on the Mac. The code works once and expires after 5 minutes. To get a new one, use **Pair a Phone…** on the Mac.
5. The phone and the Mac each show a six-digit code. If they match, choose **Allow Control** on the Mac to let the phone click, type and use files, or **View Only**. If they don't match, choose **Don't Pair**: someone else scanned your code.

Your iPhone now connects to the Mac whenever you open the app and the Mac is reachable.

## Using it

- **Main window:** shows what's happening now, your paired phones and your shared folders. **Remote access** at the top right turns everything on or off.
- **Menu bar:** when you close the window, MacRemote keeps running in the menu bar. Its icon shows whether remote access is off, ready, or has a phone connected. Choose **Quit MacRemote** there to stop it completely.
- **On the iPhone:**
  - Drag to move the pointer and tap to click. Use **Type** for the keyboard and **Trackpad** to switch pointer modes. Scrolling with two fingers glides on after you lift them.
  - The key bar sits under the picture in portrait and beside it in landscape. While the phone keyboard is open, its Delete and Return keys work on the Mac, and tapping the key bar keeps the keyboard open.
  - The **•••** button opens the menu:
    - The tiles at the top change the Mac's volume and brightness and control music. The menu stays open so you can tap them again. Brightness works on the Mac's own display and Apple displays.
    - **Copy from Mac** brings what's selected on the Mac to your phone, and **Paste to Mac** sends your phone's clipboard to the Mac.
    - **Display** shows another display, and sets the picture to Sharp, Full or Fast.
    - **External Display** makes the phone one more display of your Mac. Drag windows to it from the Mac, and arrange it in **System Settings › Displays** like any other. Turn the phone and the display turns too. Switch it off, choose something else in **Display**, or disconnect, and macOS moves its windows back. After a lost connection the display stays for 30 seconds, so the phone can come back to it.
    - **Phone View** shows the buttons, lists and fields of the window in front at phone size.
    - **Files** opens folders you've shared. If the connection drops during a transfer, it continues when the phone is back, for up to 10 minutes.
    - **Tell Me When** watches part of the screen. Drag over it, choose **It changes** or **It stops changing**, and tap **Start Watching**. Allow notifications when asked, and you can close the app. On an iPhone, notifications need the Home Screen app. The Mac's menu bar shows that it's watching, with a way to stop.
    - **Open & Run** opens an app or runs a Shortcut.
    - **Listen** plays the Mac's sound on the phone. It uses about 90 MB an hour.
    - **Desktops & Windows** shows your desktops and full-screen apps as small maps. Tap one to go there, or tap a window to bring it up. Three fingers on the picture do it too: swipe left or right to move one along, up to see them all.
    - **Hide Screen** (the Privacy Curtain) covers the Mac's displays. When you disconnect, the Mac locks first, so you may need to be there to unlock it.
    - **Settings › Your Macs** lists the Macs this phone is paired with, and pairs another. All of them need the same relay address.
    - **Lock Mac** locks the Mac at once.
    - **Settings › Key bar**, switched off, gives the picture the whole screen.
    - **Settings › Face ID to connect** asks for Face ID before the phone connects, and again after 5 minutes away.
    - **Settings › Gestures and keys** explains every gesture again.
    - **Disconnect** ends the session.
- **While a phone is connected,** a banner at the top of the Mac's screen says so, with a **Disconnect** button. **⌃⌥⌘D** also disconnects it from anywhere.
- **Shared folders:** on the Mac, click **Share… › Share a Folder…**. Phones can only see folders you share. You can also share the whole Mac; MacRemote warns you on both devices while it's shared.

## Keep in mind

- **The Mac must be awake.** MacRemote stops it from sleeping on its own while remote access is on. Closing a MacBook's lid still puts it to sleep unless it's connected to power and a display.
- **Privacy.** Only phones you pair and approve can connect, and you can remove a phone at any time. The picture, typing and files travel directly between your iPhone and your Mac, encrypted. Tell Me When notifications travel through your phone's push service, also encrypted, and never say what was on the screen. The relay only passes along the signed messages that start each connection, so whoever runs the relay can't see your screen or files. The activity log (in Settings and the menu bar) records connections and file transfers, never what's on screen.
- **Some networks block direct connections,** for example some office or hotel Wi-Fi. If the phone can't connect there, try mobile data.

## Your own relay

If nobody gave you a relay address, you can run your own on Cloudflare's free plan. You need a free Cloudflare account, Node.js and a copy of the MacRemote source. Then follow "1. The relay and phone page" in `docs/install.md`. It's a few commands and gives you your own `https://…workers.dev` address.

## Updating and removing

- **Update from the app (0.9 and later):** open **Settings**, click **Check for Updates**, then **Update**, then **Reopen MacRemote**. The app checks that the download comes from the same maker before it replaces anything.
- **Update by hand:** quit MacRemote from its menu bar icon. Open the new `.dmg`, drag MacRemote onto Applications, and choose **Replace**. Your pairing, settings and permissions stay. (One exception: the first version that keeps the Mac's key in its Secure Enclave gives the Mac a new identity, so pair your phone once more after that update.)
- **Remove:**
  1. Quit MacRemote and drag it from Applications to the Bin.
  2. Optionally, delete `~/Library/Application Support/MacRemote`, and the `com.yugkhandelwal.MacRemote` item in Keychain Access.
  3. Remove MacRemote from **System Settings › Privacy & Security** under Screen & System Audio Recording and Accessibility.
  4. On the iPhone, delete the Home Screen icon.

## If something goes wrong

See `docs/troubleshooting.md`. The most common fix: if the iPhone shows the key bar but clicks do nothing, open **Settings › Permissions › Accessibility › Test** on the Mac and follow what it says.
