# ASCII startup / unlock animation (Windows)

The animation itself. The app in `../src` writes the settings and
installs it; this folder is what actually plays.

Everything is auto-detected on every run: the brand from the
manufacturer and model, and the wallpaper from the current Windows
wallpaper. Custom images from the app override both.

## Sequence

**Startup:** terminal boot text with real checks, scrolls off,
0.2s blank, brand logo built in ASCII with rain behind it, wave
off, then IKIRYO the same way if IKIRYO BOOT is on and a real brand
was found (if not, IKIRYO plays once on its own). 0.2s blank, a
second terminal that waits until the PC is actually ready, scrolls
off, then the wallpaper: ASCII wave down to 10px, pixelised from
10px down to the real image, then a slow drift.

The logo stays ASCII and never resolves to the image. Only the
wallpaper does. Glyphs never touch, and the logo is never stretched
or built without an image.

**Unlock:** same, without the terminal sections.

**Preview** in the app runs the real startup sequence once.

## Files

- `index.html` - the animation
- `live.html` - drift-only layer, if used as a live wallpaper
- `Play.ps1` - launcher: opens the app's own black fullscreen
  window first so the desktop is never seen, detects brand and
  wallpaper, then releases the animation inside it and closes it
  when the sequence finishes. Toasts are muted while it plays and
  the animation is kept on top, so startup apps popping dialogs
  wait underneath until it ends
- `Install.ps1` - creates the `AsciiStartup` and `AsciiUnlock`
  scheduled tasks
- `logos/` - brand logo images the ASCII is sampled from

Applying also sets a 45 second Windows startup-app delay, so other
apps wait until the animation has finished instead of popping up
over it. Services and scheduled tasks are not delayed.

Everything generated locally (`config.js`, `brand.js`, `progress.js`,
`wallpaper.jpg`, custom images) lives in `cache/` and are not in the repo. `progress.js` is how the
launcher tells the animation the PC is ready, so the second
terminal waits for real boot progress, not a timer.

True pre-login boot animation is not possible on Windows; the
firmware boot logo is a static image. This runs at logon, so a
no-password account goes straight into it.
