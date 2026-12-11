"""Compile the production gesture code against a self-contained UIKit test board."""
from pathlib import Path
import plistlib

source = Path('Tweak.xm').read_text()
def section(begin, end):
    start = source.index(begin)
    return source[start:source.index(end, start)]

Path('board-input.inc').write_text(''.join([
    section('@class CHAutoMove;', 'static NSMutableString *gUciSeq'),
    section('static CGPoint squareToPoint(', 'static UIBezierPath *arrowPath('),
    section('static BOOL isBoardOnScreen(UIView *v) {', '#pragma mark - Eval Bar'),
    section('static BOOL detectBoardFlipped(UIView *board) {', '#pragma mark - Auto Play'),
    section('static int fenSideToMove(', 'static NSMutableSet *sDumpedClasses'),
    section('@interface CHBoardTouch', 'static void applyEngineResult('),
]))
app = Path('BoardSmoke.app')
app.mkdir(exist_ok=True)
(app / 'Info.plist').write_bytes(plistlib.dumps(dict(
    CFBundleExecutable='BoardSmoke', CFBundleName='BoardSmoke', CFBundleIdentifier='dev.chess.BoardSmoke',
    CFBundlePackageType='APPL', CFBundleVersion='1', CFBundleShortVersionString='1.0',
    MinimumOSVersion='15.0', UILaunchScreen={}, UIDeviceFamily=[1, 2],
)))
