# Screen capture options on iPhone with iOS 27

**Can the user see the assistant while a screenshot or viewer sees only the board?** I found no public Apple API that does this for an arbitrary UIKit window or Metal-rendered ImGui menu. The system screenshot thumbnail is system UI. Its behavior doesn't establish a capability available to apps.

## Experimental option in v2.16.0

**Visuals → Capture privacy** is off by default. When enabled, the assistant puts its own visuals inside transparent secure text rendering containers. It does not change the app's window, board, pieces, system keyboard, or native highlights. It doesn't observe screenshot notifications or wait for recording to begin.

This uses undocumented UIKit behavior. A view can still appear in the capture, or the area can be blank. The menu warns when it cannot find a compatible container and keeps the controls accessible without protection. Even a successful attachment cannot verify the output of the compositor. If the menu renders incorrectly, close it or relaunch, then hold the floating button still for three seconds and release to turn protection off.

### Device checks before sharing

1. On a practice board, first check a normal screenshot with the option off.
2. Enable the option. Take separate screenshots with the menu open and closed. Inspect the saved images in Photos, including the score, button, arrows and move grade. Check for blank rectangles or missing board pieces.
3. Record a short clip while moving the button and changing tabs. Check the first and last frames. Verify mirroring or screen sharing separately on the receiving device.
4. Check that the board still accepts taps, the menu opens and search works. Turn the option off and verify the original display returns. Repeat after any iOS update.

If you need to avoid revealing an overlay, use the manual controls below and inspect the result before sending it.

## What works today

Before sharing a screenshot, enable **Visuals → Hide overlays**, close the menu and verify the screen looks right. To restore the overlays, tap the floating button's usual location and disable the switch. The button still responds at zero opacity. The switch preserves all individual levels. It affects your own screen too.

This hides only the assistant's on-board displays and notices. The settings menu itself, Chess.com's own highlights and matchmaking UI, notifications, and identifying details such as account names can still appear. Hiding an indicator does not cancel its action. Check the image before sending.

## What Apple makes available

| Use case | Documented behavior | Implication |
| --- | --- | --- |
| Ordinary screenshot | [UIApplication.userDidTakeScreenshotNotification](https://developer.apple.com/documentation/uikit/uiapplication/userdidtakescreenshotnotification) arrives **after** the capture. [UIScreenshotService](https://developer.apple.com/documentation/uikit/uiscreenshotservice) provides a PDF representation. | Neither lets the app change the ordinary screenshot after the fact. |
| Recording, mirroring or screen sharing | [Apple's protection guide](https://developer.apple.com/documentation/swiftui/protecting-sensitive-content-when-screen-sharing) describes responding to active capture. UIKit exposes [sceneCaptureState](https://developer.apple.com/documentation/uikit/uitraitcollection/scenecapturestate) since iOS 17. Apple deprecated [UIScreen.isCaptured](https://developer.apple.com/documentation/uikit/uiscreen/iscaptured) in iOS 27. | A future option could hide selected views locally while capture is active. Both audiences see the change. A reactive signal cannot guarantee protection of the first frame. |
| App-initiated recording | [ScreenCaptureKit for iOS 27](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios) uses a user-approved sharing picker. Apple doesn't list iOS for the [window-exclusion initializer](https://developer.apple.com/documentation/screencapturekit/sccontentfilter/init%28display:excludingwindows:%29). | An app's own recording workflow can't impose a window exclusion on a system screenshot or another app's broadcast. |
| Protected video | [AVSampleBufferDisplayLayer.preventsCapture](https://developer.apple.com/documentation/avfoundation/avsamplebufferdisplaylayer/preventscapture) covers a video display layer. FairPlay protects eligible media. | These protections do not give arbitrary UI a transparent background in a recording. |
| Protected app content | The [App-Protected Content entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.protected-content) is for visionOS. [contentCaptureProtected](https://developer.apple.com/documentation/swiftui/view/contentcaptureprotected%28_:%29) has no documented iOS availability. | These names sound relevant but neither applies to this iPhone overlay. |
| Secure fields and privacy labels | [Secure text entry](https://developer.apple.com/documentation/uikit/uitextinputtraits/issecuretextentry) is for text input. [privacySensitive](https://developer.apple.com/documentation/swiftui/view/privacysensitive%28_:%29) participates in SwiftUI privacy redaction. | Neither promises screenshot exclusion for general views. Depending on private secure-field view internals would be fragile across OS updates. |

For a guaranteed overlay-free **export**, a future share feature could render the position from game data onto a separate board image. This would produce a clean file without changing the live display or relying on capture detection.
