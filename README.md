# YogaLite OS kit

A phone-style tile shell (lock screen, themes, wallpapers, app store) that boots on old 2-in-1 laptops like the Lenovo Yoga 2. Built on Debian 13.

## Get the ISO (no Linux machine needed)

This kit can't produce the ISO by itself here, because building one needs a Debian machine and a 1-2 GB download. The included GitHub workflow builds it for you in the cloud:

1. Create a free GitHub account and a new repository.
2. Upload everything in this folder to it, including the hidden `.github` folder.
3. Open the repository's Actions tab, choose "Build YogaLite ISO", then Run workflow.
4. In about 30-60 minutes the run finishes. Open it and download the `YogaLite-ISO` artifact.
   (Push a tag like `v1` instead and the ISO is attached to a Release with a normal download link.)

Or build locally on Debian: `sudo ./build-yogalite.sh` (ISO ends up in `yogalite-build/`).

## Which ISO

- `YogaLite-amd64.iso`: normal 64-bit UEFI / BIOS.
- `YogaLite-amd64-ia32.iso`: also boots 32-bit UEFI. Use this one on the Yoga 2 11" (Bay Trail).

## Flash and boot

    sudo dd if=YogaLite-amd64-ia32.iso of=/dev/sdX bs=4M status=progress conv=fsync

On Windows use balenaEtcher or Rufus (DD mode). Boot with the Novo button, then Boot Menu (or F12). Turn Secure Boot off if the USB doesn't show.

## What's inside

- `shell/`: the tile shell (lock screen with notifications and PIN, quick settings, six themes, wallpapers, store). Fully touch-driven: swipe gestures, long-press, bigger tap targets, and a built-in on-screen keyboard that appears when you tap a text field (Settings can set it to Always or Off).
- `daemon/yogalite-store.py`: local helper that serves the shell and installs apps from the Debian repos when you tap Install in the Store. It only installs apps from a fixed list.
- `session/`: login session that starts the shell full screen.
- `build-yogalite.sh`: the ISO builder.

## Limits

- Not tested on real hardware or built end to end yet. Expect a fix or two on the first build.
- Store apps need internet and are a fixed list of 21 apps, not "any app". Add more by editing the `APPS` list in `daemon/yogalite-store.py` and `CAT` in `shell/index.html`.
- The live session logs in automatically as `user` (password `live`). PIN lock in the shell is 1234 and is cosmetic.
- The installed (Calamares) system may need its autologin setting adjusted.
- Ctrl+Alt+F2 opens a text console if the shell fails to start.
