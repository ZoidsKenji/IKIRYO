IKIRYO-ASCII-STARTUP.exe  <- launch the app (built once on Windows, see below)
README.txt                <- this file
core/                     <- everything else: app source, PowerShell (.ps1)
                             scripts and the animation files. The app runs
                             these automatically when you hold APPLY.
                             Keep this folder next to the exe - the exe
                             alone will not work yet.

Build the exe (once, on Windows):
  cd core
  powershell -ExecutionPolicy Bypass -File .\build-exe.ps1
First run installs Rust + Tauri CLI for you if missing, then puts
IKIRYO-ASCII-STARTUP.exe in this top folder.
Rebuild after updating core/ - the PREVIEW button runs
core\ascii-startup-wallpaper\play.ps1 -Mode startup for you (Edge kiosk,
extensions disabled), it does not open index.html in your default browser.

Sharing on GitHub: post this whole folder as a release zip, not just the
exe - the animation and scripts live in core/ and are not embedded in
the exe yet. Unsigned exe: SmartScreen -> More info -> Run anyway.
