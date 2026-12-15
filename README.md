# Thock: satisfying keyboard sounds for your Mac

Every key you press plays a soft, mechanical-keyboard sound, in any app. It lives in the menu bar as a small ⌨︎ icon.

Pick a sound from the menu:

- **Creamy:** a deep, muted thock, like a lubed custom keyboard. This is the default.
- **Clacky:** bright plastic clack, with a little rattle on the space bar.
- **Clicky:** a crisp click on the way down and on the way up.
- **Typewriter:** metal strikes, a heavy space bar, and a bell when you press Return.
- **Bubble:** soft little pops.
- **Piano:** every key plays a note, low on the left and high on the right. The notes all fit together, so mashing keys still sounds nice. Space plays a low note and Return plays a chord.
- **Paws:** tiny paw taps, and a meow when you press Return.

Trackpad and mouse clicks get a soft tick too.

Choosing a sound plays a few typed words so you can hear it. Bigger keys (space, Return, Delete, Shift) sound deeper, like on a real board, and each key keeps its own slightly different sound.

Want to hear them first? The files in `demos/` are recordings of each sound.

## Settings

Open Thock again from Applications or Spotlight to get the **Settings** window. It also opens by itself the first time. In it:

- **The switch at the top:** sounds on or off.
- **Sound:** click a style to use it and hear a preview. Click the one you're using to hear it again.
- **Volume:** the slider plays a key sound when you let go.
- **Trackpad clicks make a sound**
- **Sound when keys come back up:** a quieter second sound when you let go of a key.
- **Stereo:** keys on the left sound a little to the left, keys on the right a little to the right. Best with headphones.
- **Start Thock when I log in**
- **Type here to try it:** a box for testing the sound.
- **Typing:** keys pressed today, your speed right now in words per minute, and your best speed. While you type, a small pill in the bottom-right corner shows your speed. When you beat your best during a real stretch of typing (at least 10 seconds), a pop-up celebrates the new record once you pause. You can turn off the pill and the pop-up.
- **Clean my keyboard:** locks every key for one minute so you can wipe the keyboard without typing gibberish. The screen goes dark with a countdown. Click **I'm done** to stop early. The first time, Thock asks for the **Accessibility** permission, because blocking keys needs more than hearing them.

The ⌨︎ in the menu bar has a quick on/off, the sound styles, today's key count and best speed, the speed pill and trackpad switches, Clean My Keyboard, and **Settings…**. If you can't see it, the notch on your MacBook may be hiding it because the menu bar is full, or it may be turned off in **System Settings → Menu Bar**.

## Install

Needs macOS 14 or newer. Works on Apple Silicon and Intel Macs.

1. Download **Thock.zip** from the [latest release](https://github.com/vitjapavlin75-gif/thock/releases/latest) and unzip it.
2. Drag **Thock.app** into your Applications folder.
3. Open it. The app isn't signed with an Apple developer ID, so macOS blocks it the first time:
   - **macOS 15 or newer:** click **Done**, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Thock.
   - **macOS 14:** right-click Thock.app, choose **Open**, then click **Open**.
   - If macOS still refuses, run `xattr -dr com.apple.quarantine /Applications/Thock.app` in Terminal.
4. macOS asks to let Thock **monitor input from your keyboard**. Click **Open System Settings** and turn **Thock** on under **Privacy & Security → Input Monitoring**.
5. You'll hear a short demo as soon as it can hear your keys. If nothing happens, click ⌨︎ → **Restart Thock**.

## Build it yourself

Needs Xcode or the Xcode Command Line Tools (`xcode-select --install`). There are no other dependencies.

```bash
./build.sh
open build/Thock.app
```

This builds `build/Thock.app` for both Apple Silicon and Intel, and `build/Thock.zip` for sharing. The code is in `Sources/` (Swift, AppKit + SwiftUI). The sounds are made in code (`Sources/Synth.swift`), so there are no audio files to ship.

`build.sh` signs the app with your Apple Development certificate if you have one, so the permission stays after a rebuild. Without a certificate, macOS treats every rebuild as a new app: in Input Monitoring, remove the old Thock with **−** and turn the new one on.

## Privacy

Thock only checks *which* key was pressed so it can pick the sound. The typing counter keeps only *when* keys were pressed, never which ones. It never saves, logs or sends what you type, and it makes no network connections. While you type into a password field, macOS hides your keys from every app, including Thock, so those keys make no sound.

Settings are kept in the app's normal preferences (`defaults read local.thock.keysounds`).

## Uninstall

Quit it from the menu, delete Thock.app, and remove it from Input Monitoring.
