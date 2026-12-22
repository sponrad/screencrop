<p align="center">
  <img src="Resources/AppIcon.png" alt="ScreenCrop icon" width="160">
</p>

<h1 align="center">ScreenCrop</h1>

<p align="center">Use only the working part of a damaged MacBook screen.</p>

ScreenCrop checks app windows every two seconds. If a window crosses into the
damaged part of the built-in screen, ScreenCrop moves it into the working
area and shrinks it only when necessary. It uses macOS Accessibility and
requires no screen recording, virtual display, or video overlay.

ScreenCrop runs only while the built-in screen is the only display. When an
external display connects, ScreenCrop pauses. When the external display
disconnects, ScreenCrop starts again.

For the differences between the virtual-display releases and v0.3.0, including full-screen behavior and upgrade instructions, see the [changelog](CHANGELOG.md).

## Install

1. Download `ScreenCrop-vX.Y.Z.zip` from the
   [latest release](https://github.com/sponrad/screencrop/releases/latest).
2. Unzip it, and move `ScreenCrop.app` to `/Applications`.
3. Open the app. The release has no Apple Developer ID signature, so macOS
   blocks it the first time. Go to System Settings > Privacy & Security, and
   click **Open Anyway** next to the ScreenCrop message. You can also clear
   the download flag from a terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/ScreenCrop.app
   ```

## Build and run

```bash
./build.sh
open build/ScreenCrop.app
```

The build is a universal app for Apple silicon and Intel Macs.

## Release

Push a version tag. The `Release` workflow builds the app and attaches a zip
to a new GitHub release.

```bash
git tag v0.1.0
git push origin v0.1.0
```

For a safe trial, quit after a set number of seconds:

```bash
open build/ScreenCrop.app --args --for 60
```

## Permissions

Grant **Accessibility** in System Settings > Privacy & Security so ScreenCrop
can move and resize windows. After granting access, reopen the app.

### Keep permissions across rebuilds

macOS ties the permissions to the app's signature. An ad-hoc signature changes
on each build, so macOS asks again after each rebuild. A local signing
certificate stops this. `build.sh` uses it when the keychain has it.

1. Open Keychain Access.
2. Select Keychain Access > Certificate Assistant > Create a Certificate.
3. Set the name to `ScreenCrop Local Signing`.
4. Set Identity Type to Self Signed Root.
5. Set Certificate Type to Code Signing.
6. Click Create.
7. Run `./build.sh` again, and grant the permissions one more time.

## Use

- Press ⌃⌥⌘C to turn the crop on or off.
- Click **◧** or press **⌃⌥⌘M** to open the menu inside the working area.
  It shows the time, battery charge, Wi-Fi, Bluetooth and Sound settings, and
  **Open an App’s Menu Bar Item…** for app shortcuts exposed through Accessibility. Selecting an app item
  reveals its native icon and asks the app to open its controls.
- ScreenCrop reserves space to the right of ◧ and tucks icons to the left of
  its divider away. To adjust the grouping, choose **Show Original Icons in Menu Bar**,
  Command-drag icons to the left of **│**, then choose **Tuck Away App Icons**.
  Showing original icons also gives access to icons whose apps omit Accessibility actions.
  Apps control the placement of their own popovers.
- Choose **Gather Windows** for an immediate check. ScreenCrop skips checks
  during mouse drags and leaves hidden apps and minimized windows alone.
- For games and other full-screen apps, choose windowed mode. Apps enforce
  their own minimum window sizes, so some windows may only partially fit.
- **End ScreenCrop**, quitting, and connecting an external display all release
  the menu bar space. Windows that filled the available desktop immediately
  before ScreenCrop resized them are enlarged to fill their current display.
  A subsequent manual resize takes precedence. Restoration is tracked during
  the current session. Native full-screen Spaces are left alone.
- For graphical Emacs with a running local server and a bundled `emacsclient`,
  ScreenCrop uses Emacs frame commands to fit windows and restore maximization.
  It leaves native full-screen frames alone.
- After an automatic pause, unplugging the external display resumes the crop.
  After **End ScreenCrop**, choose **Start ScreenCrop** to resume.

## Settings

On first launch with the built-in display alone, drag a rectangle around the
part of the panel you can see, then press **Return**. Drag again to redraw
or press **Escape** to cancel. ScreenCrop remembers all four edges and
scales them when the display resolution changes.

Choose **Adjust Healthy Area…** from the ◧ menu to change the selection.
If the physical menu bar is damaged, **⌃⌥⌘M** opens the menu inside the
configured area. Existing Terminal width and height settings continue to
work until you save a drawn selection.

## License

MIT. See [LICENSE](LICENSE).
