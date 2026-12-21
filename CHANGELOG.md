# Release history

## v1.0.8 (2026-12-21)

- On launch, PC Tuner checks for document types that Windows sends to ChatGPT because it is the only registered handler. It restores the app picker for affected Office documents and offers Notepad for plain text.
- Existing default apps, explicit choices and document contents stay intact. The repair installs no software.

## v1.0.7 (2026-12-19)

- Maximized Discord follows the same taskbar rules as other desktop apps. The active window fits below a top taskbar or above a bottom taskbar, even when Windows still reserves the opposite edge.
- Fullscreen videos, borderless fullscreen apps and fullscreen games cover the taskbar on their own display. Taskbar position and transparency stay unchanged.

## v1.0.6 (2026-12-19)

- PC Tuner retries interrupted downloads and checks for fresh release information each time you open it. If the update fails, the title bar points to the Log tab.
- Future updates reuse verified wallpapers and icons. PC Tuner automatically downloads the full package if the artwork changes or needs repair.
- Versions through 1.0.5 use their existing updater to download this release in full. Open the shortcut once and wait for the window. No reinstall is needed for routine updates.

## v1.0.5 (2026-12-19)

- Hide the taskbar on the matching display for fullscreen apps and focused, maximized Discord. Other maximized apps keep their taskbar.
- Arrange desktop icon groups from left to right with every theme. Existing right-aligned Stealth layouts move left once on launch.
- Retry wallpaper detection when Windows cannot read a display. Use the Windows desktop wallpaper setting if no displays respond.
- Skip a second launch while another copy is updating. Game Boost skips services that cannot stop or have active dependents.

## v1.0.4 (2026-12-18)

- Added **Auto-skip YouTube ads in Firefox** under **Themes**. Enable it once per PC to press Skip when YouTube makes it available in a visible Firefox window.
- Playback speed, sound and existing extensions stay unchanged. Ads without a Skip button play through.

## v1.0.3 (2026-12-17)

- Fixed the taskbar appearing over fullscreen browser and player windows when focus changes, including on a second monitor.
- Added **Hide taskbar for fullscreen video** under **Themes**. The setting is on by default and works across all themes. Turn it off to remove the sign-in task and restore normal Windows handling.
- Taskbar transparency, Windows auto-hide and work areas stay unchanged.

## v1.0.2 (2026-12-17)

- Added **Auto-sort new downloads** under **Organize**. Enable it separately on each PC. The lightweight helper sleeps while idle, groups arrivals and checks for unfinished transfers.
- Added **Undo auto-sort** with its own local history. Existing names are preserved. New category folders use the current theme's icons.
- Turning the option off stops the helper and removes its sign-in task.

## v1.0.1 (2026-12-17)

PC Tuner 1.0.0 checks for this update on launch. For a fresh installation, extract **PC-Tuner-portable.zip** and run **Install PC Tuner.cmd**.

- **Scan all drives** now runs without the lengthy Windows component analysis. Select **Deep Windows check** to include it.
- Cleanup respects each optional category. Protected files stay out of duplicate results, and uncertain game folders open for review.
- Keyboard and mouse selections update the action buttons consistently. Failed jobs show an error and release their controls for retry.
- Background tasks load only the modules they use. The Log tab refreshes when visible.
- Fixed the seven-day system event filter, saved tuning detection, Boost recovery and task status reporting.
- Driver checks distinguish failed searches from empty results. Failed downloads no longer proceed to installation.
- Organization skips unchanged icons and folder views. Undo preserves later user changes. All nine themes keep shared transparency.

## v1.0.0 (2026-12-17)

Extract **PC-Tuner-portable.zip** and run **Install PC Tuner.cmd**. Replace older builds once to enable automatic updates on each PC.

- Added a per-user installer, automatic desktop shortcut creation and signed updates at launch.
- Moved slow hardware queries off the wallpaper startup path and improved positioning during sign-in.
- Added Vesper, Aurora, Outrun, Abyss and Solstice with original wallpapers and matching app, folder, file and Recycle Bin icons.
- Unified glass settings across all nine themes and enabled full-window Explorer blur with Windhawk.
- Added **Apply icons & A-Z**, **Restore icons & order** and a SHA-256 duplicate review. Fresh installations can color folders before running Organize.
- Expanded the read-only preview to relocated folders, document types and media by year. Identical destination files are skipped. A preview leaves your files and Explorer settings alone.

[View the themes and installation guide](https://github.com/F1erceG/PCapp#themes)
