# Thock: satisfying keyboard sounds for your Mac

Every key you press plays a soft, mechanical-keyboard sound, in any app. It lives in the menu bar as a small ⌨︎ icon.

Pick a sound from the menu:

- **Creamy:** a deep, muted thock, like a lubed custom keyboard. This is the default.
- **Clacky:** bright plastic clack, with a little rattle on the space bar.
- **Clicky:** a crisp click on the way down and on the way up.
- **Typewriter:** metal strikes, a heavy space bar, and a bell when you press Return.
- **Bubble:** soft little pops.

Choosing a sound plays a few typed words so you can hear it. Bigger keys (space, Return, Delete, Shift) sound deeper, like on a real board, and each key keeps its own slightly different sound.

Want to hear them first? The files in `demos/` are recordings of each sound.

## Settings

Open Thock again from Applications or Spotlight to get the **Settings** window. It also opens by itself the first time. In it:

- **The switch at the top:** sounds on or off.
- **Sound:** click a style to use it and hear a preview. Click the one you're using to hear it again.
- **Volume:** the slider plays a key sound when you let go.
- **Sound when keys come back up:** a quieter second sound when you let go of a key.
- **Stereo:** keys on the left sound a little to the left, keys on the right a little to the right. Best with headphones.
- **Start Thock when I log in**
- **Type here to try it:** a box for testing the sound.

The ⌨︎ in the menu bar has a quick on/off, the sound styles, and **Settings…**. If you can't see it, the notch on your MacBook may be hiding it because the menu bar is full, or it may be turned off in **System Settings → Menu Bar**.

## Install

Needs macOS 14 or newer.

1. Run `./build.sh`, then drag `build/Thock.app` into Applications (or unzip `build/Thock.zip`).
2. Open it. macOS asks to let Thock **monitor input from your keyboard**. Click **Open System Settings** and turn **Thock** on under **Privacy & Security → Input Monitoring**.
3. You'll hear a short demo as soon as it can hear your keys. If nothing happens, click ⌨︎ → **Restart Thock**.

The first time, a plain double-click may be blocked because the app isn't signed with an Apple developer ID. Right-click it, choose **Open**, then click **Open**.

`build.sh` signs the app with your Apple Development certificate if you have one, so the permission stays after a rebuild. Without a certificate, macOS treats every rebuild as a new app: in Input Monitoring, remove the old Thock with **−** and turn the new one on.

## Privacy

Thock only checks *which* key was pressed so it can pick the sound. It never saves, logs or sends what you type, and it makes no network connections. While you type into a password field, macOS hides your keys from every app, including Thock, so those keys make no sound.

Settings are kept in the app's normal preferences (`defaults read local.thock.keysounds`).

## Uninstall

Quit it from the menu, delete Thock.app, and remove it from Input Monitoring.
