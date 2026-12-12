# Phase 5 status: files and hardening

Goal: move files between the iPhone and the Mac safely, and finish the security requirements in the project plan.

## Built (12 December 2026)

- **Shared folders:** the Mac window has a **Shared folders** row. **Share…** picks a folder and **Stop** stops sharing it. None are shared by default.
- **Whole Mac, on purpose:** the Share… window has a "Share the whole Mac instead" checkbox, followed by a warning to confirm. While it's shared, the Mac window shows a red warning line, the folder reads "⚠︎ Whole Mac", and the phone shows an orange warning at the top of Files. Hidden files stay hidden, and macOS may still ask before MacRemote opens protected folders. Each transfer also shows in the Mac window's status line as it happens.
- **Files on the phone:** a **Files** button in the top bar, for phones allowed to control the Mac. It shows the shared folders, then their files and subfolders.
  - **Download:** tap a file. When it's ready, **Save** opens the share sheet (Save to Files, or Save to Photos for pictures and videos). Up to 1 GB, because the phone holds the file in memory until it's saved.
  - **Upload:** **Upload** inside a folder picks one or more files from the phone. If a file with that name exists, the phone asks before replacing it. Up to 4 GB a file.
  - Transfers show progress and can be cancelled. Files up to 128 MB are checked with SHA-256 in both directions.
- **Path safety:** the phone sends a folder id and one name per level, never a path. The Mac refuses `..`, hidden names, separators and control characters. It follows links and requires the result to stay inside the shared folder. Hidden files and links that lead outside aren't listed.
- **Hardening:**
  - The Mac's private key moved from a private file into the login keychain. The old file is deleted after the move.
  - A session ends after 30 minutes without input or file activity. A transfer in progress keeps it open. The phone explains why it ended.
  - An **Activity Log** on the Mac records pairing, removals, refused phones, session start and end with the route, and file transfers by name and size. It never records screen content, key presses, clipboard text, file contents, codes or keys, and keeps 90 days or 2,000 lines.

## Control stopped after the Phase 5 build

The owner reported that buttons and the pointer stopped working although Accessibility showed MacRemote as allowed. The Mac had started the session with control, so macOS was most likely ignoring an Accessibility entry made for an earlier build. The Mac now checks that control really works before offering it, by moving the pointer one point and back. If macOS lists MacRemote but ignores it, the Mac window says so and explains the fix: remove MacRemote from the Accessibility list with −, add it again with +, and reopen it. **Check Accessibility** runs the same test.

After the owner removed and re-added MacRemote in Accessibility and restarted both apps, control worked again on the iPhone. To find any repeat quickly, the phone now includes its input counts in its stats, and each session ends with an "Input check" line in the Activity Log: what the phone sent, and what the Mac received and applied.

## Data channel messages

See the "Files channel" section of `packages/protocol/README.md`.

## Verified locally

- `tools/test-mac.sh`: 33 checks, including whole-Mac sharing (hidden names and `..` still refused), including `..`, hidden files, links leading outside by folder or by file, uploading over or through a link, unknown folder ids, sharing `/`, and access ending when a folder is unshared.
- In test mode, with the browser pane as the phone:
  - Listing showed the folder's items and left out a hidden file and a link to a folder outside.
  - Downloads arrived intact (checked by content and SHA-256); 3 MB took about 0.1 s on this Mac.
  - Upload saved the file. Uploading the same name asked first, then replaced it.
  - Requests sent straight down the channel for `..`, a link leading outside, a hidden file, an upload through the outside link, and an unshared folder id were all refused. Nothing was written outside, and no partial files were left.
  - The activity log recorded pairing, the session's start with its route, each transfer, and the end.
  - With a 15-second idle limit, the Mac ended the session at 15 s and the phone explained why.
- The test identity key went into the keychain without a prompt.

## Verified on the iPhone (12 December 2026)

- Control works again after re-adding MacRemote in Accessibility.
- Files from the shared Downloads folder were downloaded to the iPhone, and a photo was uploaded from it.
- The Mac's key is in the login keychain, and `identity.key` is gone; the paired iPhone still connects.

## Required for Phase 5 exit

- On the iPhone: replace an existing file, and try whole-Mac sharing with its warnings.

## Not done

- Resuming an interrupted transfer: a transfer that stops is started again from the beginning.
- Optional TOTP second factor (the plan lists it as optional).
