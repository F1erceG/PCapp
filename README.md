# PC Tuner

A Windows 11 desktop utility for themed workspaces, file organization, cleanup and driver checks.

**[Download PC Tuner for Windows](https://github.com/F1erceG/PCapp/releases/latest/download/PC-Tuner-portable.zip)** · [Release history](https://github.com/F1erceG/PCapp/releases) · [Test log](docs/release-log.md)

Extract the ZIP and open **Install PC Tuner.cmd**. The installer creates a desktop shortcut and opens the app. Windows asks for administrator rights for system tools. Existing PC Tuner installations keep their local settings, logs and undo history. Use **Start PC Tuner.cmd** to run from a permanent portable folder.

## Cleaning and diagnostics

**Scan all drives** checks routine cleanup targets. Select **Deep Windows check** to include the slower Windows component store analysis. Review the selected rows before cleaning. Crash dumps, update downloads, game shaders, Recycle Bins and component cleanup start unchecked.

**Tuning** shows saved CPU and GPU settings and matching Windows events from the past seven days. **Reset saved tuning** backs up supported settings first. **Undo boost** restores services. Reopen any apps that Boost closed manually.

## Themes

**Auto-skip YouTube ads in Firefox** is optional on each PC. The helper uses Windows accessibility controls to press Skip on a YouTube watch or live page in the selected tab of a visible Firefox window. It checks the page address and player locally and saves no browsing history. It leaves sound and speed alone. Ads without an available Skip button play through. Turn it off here to stop the helper and remove its sign-in task.

**Hide taskbar in fullscreen** works per display. Maximized desktop apps, including Discord, fit below a top taskbar or above a bottom taskbar. Fullscreen videos, borderless fullscreen apps and fullscreen games can cover it. The helper defaults to on, runs at sign-in as a standard user and works when PC Tuner is closed. Uncheck the option to stop it and remove the sign-in task. Windows handles its own auto-hide mode.

![Vesper, Aurora, Outrun, Abyss and Solstice wallpapers](docs/themes.jpg)

Choose a theme for the app, desktop, live system readout, Windows accents, Terminal, folders, file icons and Recycle Bin. Terminal, Obsidian, Midnight and Stealth are also included. Every theme places desktop icon groups from left to right. Applying a full theme restarts Explorer, so finish any file transfers first.

Every theme uses the same transparency settings for the taskbar, Start, notifications, flyouts and File Explorer. These effects use [Windhawk](https://windhawk.net/). Enable Windows transparency effects and install the four Windows 11 Styler mods for Taskbar, Start Menu, Notification Center and File Explorer. Taskbar Dock Animation provides hover animation. The artwork and icon features work independently of Windhawk.

![Matching folder and file icon sets](docs/folders.jpg)

## Organize

- **Auto-sort new downloads** is optional on each PC. When enabled, a small background helper starts at sign-in and runs at below-normal priority even with PC Tuner closed. It listens for new files in the top level of the local Downloads folder and groups them by type after two stable checks, normally within 10 seconds. Files move inside Downloads, so a browser's original download link may point to the old path.
- **Undo auto-sort** returns the last batch. Changed files and name conflicts stay in place. Turn off the checkbox to stop the helper and remove its sign-in task. Existing downloads, subfolders, scripts, unknown formats, links and online-only files are excluded from automatic sorting. Use **Downloads** to preview files left behind.
- **Apply icons & A-Z** changes eligible folder icons, registers icons for 49 file extensions and sorts standard Explorer folder views by name. It leaves files in place. Use **Restore icons & order** to restore the saved settings.
- **Preview everything** lists proposed moves and additional folder colors. It uses Windows library paths, including relocated folders. Document and media sorting is opt-in. Confirm the selected actions and use **Undo last** to reverse the last run.
- **Find duplicates** compares local files in Desktop, Documents, Downloads, Pictures, Music and Videos by size and SHA-256. Review matches before recycling. Hidden, offline, linked and protected paths may be skipped.

Windows may display thumbnails or app-provided icons instead of extension icons. Reopen Explorer or sign out if Windows caches an older view. PC Tuner leaves explicit default apps, executable icons and shortcut targets intact.

On launch, PC Tuner checks common document and text types for an automatic ChatGPT association. When ChatGPT is the only registered handler and no default is set, PC Tuner adds the Windows app picker for Office formats or offers Notepad for text. This applies to existing files and new downloads. Choose an installed editor and select **Always** to set a default. No documents are opened or uploaded.

## Updates and privacy

Open the desktop shortcut once. PC Tuner checks GitHub before its window opens and applies updates automatically. It verifies the release signature and ZIP digest before replacing application files. Starting with 1.0.6, it reuses verified artwork and falls back to a full download if needed. An interrupted download retries once. A failed update leaves the installed version available and shows a notice in the title bar. See the Log tab for details. The readout runs separately at sign-in without a network check.

Raw logs, hardware readings, screenshots, journals and backup files remain local. The public [changelog](CHANGELOG.md) and [verification log](docs/release-log.md) describe releases. PC Tuner sends no diagnostic uploads. Driver and update checks contact the relevant providers.

## Development

The app runs on Windows PowerShell 5.1. Run **Make PC Tuner zip.cmd** to package the allowlisted files. Run `powershell.exe -NoProfile -STA -File .\build\Test-Menu.ps1` for the isolated menu tests. Separate tests in `build` cover cleanup, drivers, tuning, file review, organization and Explorer. `build/FolderGallery.ps1` checks icon rendering. The wallpaper generator is in `build/ThemeArt.cs`.

For a new official update, increment `VERSION`, add a matching changelog entry and push the reviewed changes to main. Run `powershell.exe -NoProfile -File .\build\Publish-Release.ps1 -Publish` from the publisher's Windows profile. The release script validates the signing key, builds and tests the package, then uploads it as a draft before publishing. Without `-Publish` it builds and tests locally. The private key is protected by Windows DPAPI outside the repository. Keep the publisher profile backed up.
