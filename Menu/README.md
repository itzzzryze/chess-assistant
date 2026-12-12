# MenuMotion for iOS

The existing floating button opens a Metal-backed Dear ImGui view. The window owns the panel for its visible lifetime. Opening the window pauses scheduled board input. Closing restores focus to the previous window and resumes the player. Game review still uses the platform browser and iOS supplies the keyboard, clipboard and accessibility services.

- `Motion.mm` owns the Metal queue, context, touch input, keyboard and accessibility elements.
- `Widgets.mm` implements the MenuMotion framing, controls, tab transitions and scrolling. Layout uses points. The font atlas and render target use the screen scale.
- `Pages.mm` presents game, engine, display, repertoire and tool settings. `Tweak.xm` supplies live game data and applies changes through the same preference keys and engine callbacks.
- The opening picker edits a draft. Save writes both sides together. Cancel, Back and dismissal discard the draft.
- `tests/ios/menu-smoke.inc` renders into a Metal texture, drives ImGui controls, checks stored preferences and saves PNGs. Run `tests/ios/run.sh` on macOS with an iOS simulator. Add `--engines` for the integrated engine tests.

## Sources

Adapted from the supplied MenuMotion source by Kingsley.dev. The palette and motion curves are in `Style.h` and `Animation.h`. The iOS version replaces Win32 and DirectX with touch handling and Metal. It does not build the Windows executable, example pages or keyboard bindings.

The vendored [Dear ImGui 1.92.9](https://github.com/ocornut/imgui/tree/01380c579715e62fb9a8d6ec0502c4ea83bfde6e) core and Metal backend are covered by the [MIT license](imgui/LICENSE.txt).

The default builds embed Wine Tahoma regular and bold by Larry Snyder, based on Bitstream Vera Sans. See the [font sources and license](fonts/README.md). To use a different local pair, set `MENU_FONT_DIR` to a directory containing `tahoma.ttf` and `tahomabd.ttf` and do a clean build. The fonts are loaded privately from Mach-O sections and are never registered with the system.

For the original font pair, run `python3 scripts/menu-fonts.py /path/to/MenuMotion-Source.zip` and build with `make clean all FINALPACKAGE=1 MENU_FONT_DIR=Menu/local-fonts`. The importer checks both original font hashes and writes only the fonts into an ignored directory. No Windows code runs. Use a clean build whenever changing font directories.
