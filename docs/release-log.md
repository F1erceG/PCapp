# Verification log

## PC Tuner 1.0.8

Document repair tests cover a single automatic ChatGPT handler, text and Office alternatives, explicit choices, existing editors and repeated launches. The check uses file extensions without opening documents.

## PC Tuner 1.0.7

Simulated window tests cover top and bottom taskbars, stale work areas, maximized Discord, ordinary desktop apps, user dragging, fullscreen playback, borderless games and taskbar restoration on two displays.

## PC Tuner 1.0.6

Release tests simulate an interrupted first request, a compact update with unchanged artwork, a tampered asset digest, a full repair for damaged artwork and a failed offline check.

## PC Tuner 1.0.5

The menu test passed 325 checks across 51 controls. Simulated windows covered fullscreen apps, maximized Discord, changing focus, multiple monitors and taskbar restoration. The release checks cover duplicate launches during updates, wallpaper fallback, left alignment in all nine themes and shared transparency.

## PC Tuner 1.0.4

The menu test passed 325 checks across 51 controls. YouTube tests covered watch-page addresses, unrelated sites, ad and button classes, retry limits and opt-in behavior. A separate Firefox profile exercised simulated ads with hidden, disabled and lookalike buttons. Verified the standard-user sign-in task and player detection on a live YouTube page. The signed package passed installation, upgrade, offline startup, rollback, Explorer and fullscreen checks.

## PC Tuner 1.0.3

The Windows menu test covered 50 controls across six tabs. Isolated fullscreen tests covered independent monitors, maximized windows, minimized players, native auto-hide, Start, exiting fullscreen and disabling the feature. Verified the standard-user sign-in task and checked fullscreen Firefox stacking on Windows 11.

## PC Tuner 1.0.2

The off-screen menu test exercised 49 controls across all six tabs. The Downloads test used a real helper process, a temporary folder and simulated task registration. It covered a 160-file burst, partial downloads, browser renames, changing and locked files, conflicting names, theme icons, undo and shutdown. Tests left the feature off on the test PC.

## PC Tuner 1.0.1

| Area | Verification |
| --- | --- |
| Menus | Exercised all six tabs and 47 controls in an isolated Windows PowerShell window. Covered every theme, keyboard selection, cancellation, failure and retry. |
| Read-only checks | Ran the standard drive scan, settings check, organizer previews, duplicate comparison, network test, largest-folder scan, system event query and driver lookups on Windows 11. |
| Cleanup | Used temporary files and simulated services to check age limits, optional categories, component analysis, overlapping paths and failure handling. |
| Drivers | Simulated missing offers, download and installation failures, unsupported machines and unavailable NVIDIA tools. |
| Tuning and Boost | Tested saved configuration parsing, restoration, task state and failed service changes with fixtures. |
| Explorer | Checked repeated application, icon registration, alphabetical sorting, shared transparency and conflict-safe undo in isolation. |

System-changing actions used test data. Personal logs and local diagnostic results remain on the device.

## PC Tuner 1.0.0

| Area | Result |
| --- | --- |
| Windows PowerShell | All packaged scripts parsed successfully. All six app tabs opened during a read-only scan. |
| Installer | First installation and repair produced one working desktop shortcut, including a redirected desktop and a path containing an apostrophe. |
| Updates | Verified the signed package, rejected altered metadata, simulated an older installation, exercised a failed connection and rolled back a locked-file update. Local settings and backups survived. |
| Desktop | Verified readout rendering, accent switching and exit on restore. Cold boot timing varies and was not measured. |
| Themes | Checked all nine theme cards, two wallpaper formats, Terminal palettes and Recycle Bin icons. |
| Icons | Decoded eight sizes for each sampled icon. Tested 49 extension registrations, switching palettes, repeated application and restoration against isolated registry keys. |
| Explorer | Tested shared blur settings, A-Z sorting, reapplication and restore in isolated settings. Actual glass requires the Windhawk mods. |
| Organize | Checked fresh install, redirected library folders, duplicate destinations, icon changes before and after organizing, custom icon preservation and undo. |
| Public release | An isolated older test installation downloaded v1.0.0 from GitHub without credentials. All 112 application files matched the release and the selected theme survived. A second check skipped the download. |
| Shared glass | Confirmed all nine themes use one set of presets for Explorer, Start, notifications, taskbar and flyouts. |

This log contains test results only. Local scan details, screenshots, hardware information and personal files are excluded.
