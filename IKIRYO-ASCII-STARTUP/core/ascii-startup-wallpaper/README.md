# ASCII startup / unlock animation (Windows)

Two animations, no game branding. Everything is auto-detected on
every run; nothing to pick by hand.

## Sequence

**Startup** (at logon; a single no-password account auto-logs in and
skips the lock screen, so this runs right after boot):

1. Small red terminal text with real checks (display driver, audio,
   network, profile, explorer shell, startup CPU load). Lines enter
   like a real terminal, then blank lines scroll them off the top.
2. 0.5s blank.
3. Brand logo built from its real logo image (icon/emblem included,
   e.g. Alienware head, ROG eye, Predator mark) as ASCII: wave loads
   it, big text wobbles (changing glyphs) down to smaller text, white ASCII rain (13px, same as the terminal text) with trails
   falls **behind** the logo. The logo
   stays ASCII and never resolves to the image. Logo text never
   touches neighbouring cells; it is bold only at the smallest size.
4. Wave offloads the logo. Rain stops spawning first, then every
   remaining drop falls off screen.
5. 0.5s blank, then a second terminal showing what is still loading.
   It genuinely waits for the PC to be ready (35s cap so it can
   never trap you; audio/network are shown honestly but never
   block). Its text scrolls away the same way.
6. 0.5s blank, then the wallpaper: wave entry at the largest text
   (a bit smaller than the logo's largest), render-pass zoom
   large -> 56px -> 38px -> 26px (double the terminal text size)
   with change-text wobble before each shrink, no dot-like
   characters, text never touching, brighter colours matching the
   image. Shade-rectangle (`░▒▓█`) mix grows as it shrinks:
   25% / 50% / 75% / 100% at the smallest, wobbling through the
   brightest glyph (`@`) and back. The real image is not shown
   until the ASCII is gone.
7. Pixelised image at 26px (same size as the smallest ASCII),
   then glitch steps (same time gap as the wobble) raise the
   resolution 26 -> 18 -> 12 -> 8 -> 4 -> 2 -> original, landing
   on the full image at exactly the same position (no offset).

**Unlock** (Win+L, then unlock): plain lock-screen image cuts to the
logo sequence, rain drain, blank, then the wallpaper load. No
terminal sections.

**Preview**: opening `index.html` directly loops the whole sequence,
cycling through every brand logo, holding the final image a few
seconds each loop. Real startup/unlock play once, using only the
detected brand.

## Auto-detection

- **Wallpaper**: your current Windows wallpaper (registry, falling
  back to the transcoded copy Windows renders). Only if none is
  found does it use the HD Windows 11 Bloom default.
- **Brand**: manufacturer + model from the system (gaming lines like
  Predator / ROG / Alienware / AORUS detected from the model).
  Logo images live in `logos/` (real sourced icons/emblems where
  available; a few small brands still use wordmarks). Unknown
  brands, or a missing logo file, fall back to the Windows logo
  image. The logo is never built without an image, never stretched,
  and its ASCII colour is sampled from the image (dark logos are
  lightened for the black background). Windows only, no Apple.
  Note: the actual UEFI boot-logo bitmap (ACPI BGRT) cannot be read
  from a normal Windows program, so the detected brand's real logo
  image is used instead.

## Install

1. Unzip somewhere permanent, e.g. `C:\AsciiWallpaper` (not
   Downloads, and do not move it afterwards — the scheduled tasks
   point here).
2. Right-click `install.ps1` > Run with PowerShell
   (or: `powershell -ExecutionPolicy Bypass -File .\install.ps1`).
   This creates the `AsciiStartup` and `AsciiUnlock` tasks and
   removes the old `Cyberpunk-*` tasks from earlier versions.
3. Test immediately:
   `powershell -ExecutionPolicy Bypass -File .\play.ps1 -Mode startup`
   `powershell -ExecutionPolicy Bypass -File .\play.ps1 -Mode unlock`
4. Lock screen: Settings > Personalisation > Lock screen > Picture
   (plain image — Windows lock/login screens cannot play animation,
   so the plain image is the cut point into the unlock animation).
5. Optional: for the live layer underneath, install Lively
   Wallpaper (free, Microsoft Store), add `live.html` from this
   folder as the wallpaper, and enable "Start with Windows".
   Without Lively the animation resolves to your normal wallpaper
   and closes.

True pre-login boot animation is not possible on Windows (the boot
logo is a static firmware image; changing it needs Secure Boot off,
not advised).

## Timing

The launcher keeps Edge up for the full sequence: startup reaches
the full wallpaper image at ~21.4s (later if the second terminal
had to wait for boot), unlock at ~19.9s. Earlier packages closed
Edge at 17s / 16.5s and cut the wallpaper reveal off — fixed.

Custom images: if fetch fails, put `custom-logo.png` (logo) and/or `custom-wallpaper.jpg` in this folder; they are used as fallback.
