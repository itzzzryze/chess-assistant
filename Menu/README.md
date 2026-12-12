# MenuMotion for iOS

The existing floating button opens a Metal-backed Dear ImGui view. The window owns the panel for its visible lifetime. Opening the window pauses scheduled board input. Closing restores focus to the previous window and resumes the player. Game review still uses the platform browser and iOS supplies the keyboard, clipboard and accessibility services.

- `Motion.mm` owns the Metal queue, context, touch input, keyboard and accessibility elements.
- `gui/gui.cpp` draws the MenuMotion window, title, tab strip and transitions. The 458 × 373 desktop layout remains available in landscape. The portrait layout starts at 400 × 540 logical units when space permits. The 10-unit title and 11-unit body use the same typefaces. Extra vertical space increases tap targets. Narrow layouts stack the columns and wrap the tabs.
- `Geometry.h` fits the surface to the safe area before ImGui lays out the frame. The Metal viewport and touch coordinates use inverse transforms. Resize with either side or the bottom, and drag the title to move the window.
- `Preferences.h` tracks both orientations and a separate global snapshot of applied settings. Opening drafts are kept out of the snapshot.
- `gui/framework` contains the original controls, layout and animation code. The iOS bridge records widget rectangles for accessibility and automated interaction tests.
- `Pages.mm` presents game, engine, display, repertoire and tool settings. `Tweak.xm` supplies live game data and applies changes through the same preference keys and engine callbacks.
- The opening picker edits a draft. Save writes both sides together. Switching tabs keeps the draft until you save, cancel or close the menu.
- `tests/ios/menu-smoke.inc` renders into a Metal texture, drives ImGui controls, checks stored preferences and saves PNGs. Run `tests/ios/run.sh` on macOS with an iOS simulator. Add `--engines` for the integrated engine tests.

## Sources

Adapted from the supplied MenuMotion source by Kingsley.dev. The palette and motion curves are in `gui/framework/style/style.hpp` and `gui/framework/anim.hpp`. The iOS version replaces Win32 and DirectX with touch handling and Metal. It does not build the Windows executable, example pages or keyboard bindings.

The vendored [Dear ImGui 1.92.9](https://github.com/ocornut/imgui/tree/01380c579715e62fb9a8d6ec0502c4ea83bfde6e) core and Metal backend are covered by the [MIT license](imgui/LICENSE.txt).

When the local pair is absent, public builds use Wine Tahoma regular and bold by Larry Snyder, based on Bitstream Vera Sans. See the [font sources and license](fonts/README.md). To use a different local pair, set `MENU_FONT_DIR` to a directory containing `tahoma.ttf` and `tahomabd.ttf` and do a clean build. The fonts are loaded privately from Mach-O sections and are never registered with the system.

For the original font pair, run `python3 scripts/menu-fonts.py /path/to/MenuMotion-Source.zip` and build with `make clean all FINALPACKAGE=1`. The Makefile and simulator tests prefer this pair automatically. The importer checks both original font hashes and writes only the fonts into an ignored directory. No Windows code runs. Use a clean build whenever changing font directories.
