# Changelog

## v0.4.0 — Draw the healthy area

Draw a rectangle around the working part of the built-in display and press Return to save it. ScreenCrop remembers all four edges and scales the selection when the resolution changes.

The picker opens during setup when the built-in display is the only connected display. To redraw the rectangle later, choose **Adjust Healthy Area…** from the ◧ menu. Existing width and height settings carry over until you save a new selection.

## v0.3.0 — Fit windows to the healthy area

ScreenCrop now checks window positions every two seconds and adjusts windows that overlap the damaged area. This removes the continuous display capture and compositing that made motion and games expensive in earlier releases. The [benchmark results](docs/benchmarks.md) cover the previous implementation.

| Behavior | v0.2.1 | v0.3.0 |
| --- | --- | --- |
| Desktop | Streams a smaller virtual desktop into the healthy area and paints the rest black. | Moves and resizes ordinary windows on the built-in desktop. |
| Full-screen apps | Can fill the smaller virtual display. | Native full screen uses the physical display. Choose windowed mode to fit an app. |
| Menu bar and pointer | The virtual desktop contains the menu bar and confines the pointer. | The pointer moves freely. The ◧ menu brings the clock, battery, app menu items, and settings shortcuts into reach. |
| Permissions | Screen Recording and Accessibility. | Accessibility only. |

**Upgrading from v0.2.x.** Quit the old copy before replacing it. Your existing width and height settings carry over. If macOS prompts, grant the new app Accessibility access and reopen it. Press ⌃⌥⌘M to open the menu or ⌃⌥⌘C to toggle the crop.

**Ending a session.** End ScreenCrop, Quit, or connecting an external display restores windows that ScreenCrop resized from a maximized layout. For supported graphical Emacs installations, ScreenCrop also preserves the proportions of a two-column split as the frame changes width.

## v0.2.1 — Overlay cleanup

Fixed an overlay that could remain on screen after a display change interrupted startup. This was the last virtual-display release. [Download v0.2.1](https://github.com/sponrad/screencrop/releases/tag/v0.2.1).

## v0.2.0 — Window gathering and capture controls

Added automatic window gathering onto the virtual desktop, a capture frame-rate setting, and an event-driven cursor fence.

## v0.1.0 — Initial release

Created a smaller virtual display and streamed its contents into the top-left corner of the built-in screen.
