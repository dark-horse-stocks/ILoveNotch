# ILoveNotch design preview

Use the design/ilovenotch-3 branch on the dark-horse-stocks fork. This is a development build for Apple Silicon Macs with Xcode 26 and XcodeGen. The script can install XcodeGen using Homebrew.

Quit any running copy and run this from a fresh checkout of the branch.

```sh
bash scripts/design-preview.sh
```

The app runs from .build/design-preview/Build/Products/Debug/ILoveNotch.app. It has a separate preferences domain and no automatic updates. It can still access the same notes directory, local files and system services as the regular app. Use sample data. Nothing in the installer replaces the application in /Applications.

## First session

1. The preview starts with Home pinned in Midnight. Unpin to try hover. Check the five favourites and open All Apps. Search for Music or Files, switch to list view and try editing the row.
2. Save a workspace in the menu bar. Change theme, font, icons, accent and panel size in Appearance. Switch back to the saved workspace. Export and import a workspace and confirm an off feature stays off.
3. Right-click a Home card to adjust its span. Check normal, large and full width at the standard and wide sizes. Short panels automatically switch to the compact grid.
4. Play a song in Music. Open Media, move away, hover again and expand the compact player. Verify play, pause, animated waveform, seek, Hi-Fi meters and Terminal mode.
5. Check Notes focus mode and Command-F. Inspect history filters with non-sensitive sample clips, then try the Shelf's Copy Path and Preview actions.
6. Check Network, provider chart selection and timer controls at the smallest and largest sizes. Try all themes with increased contrast, reduced motion and reduced transparency.
7. Quit and reopen the preview. Verify saved settings and disabled features. To return to the regular app, quit the preview and open the existing copy from Applications.

For package tests use `make test TEST_FLAGS=--no-parallel`. The branch preview workflow builds the same preview, runs tests and uploads the app only if both steps pass. No signing identity for distribution or release is used.
