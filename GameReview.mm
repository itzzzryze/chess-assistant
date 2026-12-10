#import "GameReview.h"
#import <JavaScriptCore/JavaScriptCore.h>
#import <SafariServices/SafariServices.h>
#import <dlfcn.h>
#import <mach-o/getsect.h>

static NSString *const storageKey = @"ChessAssist_LichessReview";
static NSString *const startPlacement = @"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w ";

static void saveRecording(NSDictionary *record) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![record isEqual:[defaults dictionaryForKey:storageKey]]) [defaults setObject:record forKey:storageKey];
}

void ReviewRecordMoves(NSString *startFEN, NSString *moves, NSString *fen, NSInteger color) {
    // Match teardown can send an empty list. Keep the last match until another move arrives.
    if (!moves.length) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ ReviewRecordMoves(startFEN, moves, fen, color); });
        return;
    }
    saveRecording(@{@"start": startFEN, @"moves": moves, @"end": fen, @"color": @(color)});
}

void ReviewRecordPosition(NSString *fen, NSInteger color, id board) {
    static __weak id owner;
    static NSMutableArray *positions;
    static NSDictionary *prefix;
    if (owner == board && [positions.lastObject isEqual:fen]) return;
    NSDictionary *latest = [NSUserDefaults.standardUserDefaults dictionaryForKey:storageKey];
    if (owner != board || !positions || [fen hasPrefix:startPlacement]) {
        owner = board;
        positions = [NSMutableArray array];
        prefix = nil;
        // Reopening the same board after a restart should preserve the recorded line.
        if (![fen hasPrefix:startPlacement] && [[latest[@"positions"] lastObject] isEqual:fen]) {
            positions = [latest[@"positions"] mutableCopy];
            if (latest[@"moves"]) prefix = latest;
            return;
        }
    }
    NSString *end = latest[@"end"];
    NSArray *fields = [fen componentsSeparatedByString:@" "];
    if (fields.count >= 2 && [end hasPrefix:[NSString stringWithFormat:@"%@ %@ ", fields[0], fields[1]]]) {
        // A board can switch from move-list to snapshot updates after the final move.
        prefix = latest;
        [positions removeAllObjects];
        [positions addObject:fen];
        return;
    }
    [positions addObject:[fen copy]];
    if (![fen hasPrefix:startPlacement]) {
        NSMutableDictionary *record = prefix ? [prefix mutableCopy] : [NSMutableDictionary dictionary];
        [record removeObjectForKey:@"end"];
        record[@"positions"] = [positions copy];
        record[@"color"] = @(color);
        saveRecording(record);
    }
}

static NSString *reviewSource(const char *name) {
    Dl_info info;
    if (!dladdr((void *)&reviewSource, &info)) return nil;
    unsigned long length = 0;
    auto header = (const struct mach_header_64 *)info.dli_fbase;
    const uint8_t *bytes = getsectiondata(header, "__TEXT", name, &length);
    return bytes ? [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] : nil;
}

static NSDictionary *exportRecording(NSDictionary *record) {
    NSString *library = reviewSource("__review_chess"), *exporter = reviewSource("__review_pgn");
    if (!library || !exporter) return nil;
    JSContext *context = [JSContext new];
    [context evaluateScript:library];
    [context evaluateScript:exporter];
    JSValue *value = [context[@"lichessReview"] callWithArguments:@[record]];
    return value.isObject ? [value toDictionary] : nil;
}

static void showReviewMessage(UIViewController *presenter, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Game review" message:message
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

static void openBoard(UIViewController *presenter, NSURL *url) {
    SFSafariViewController *browser = [[SFSafariViewController alloc] initWithURL:url];
    [presenter presentViewController:browser animated:YES completion:nil];
}

void PresentGameReview(UIViewController *presenter) {
    static BOOL preparing = NO;
    if (!presenter || presenter.presentedViewController || preparing) return;
    NSDictionary *record = [NSUserDefaults.standardUserDefaults dictionaryForKey:storageKey];
    if (!record) {
        showReviewMessage(presenter, @"Play a match with the assistant enabled to record its moves.");
        return;
    }
    preparing = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *analysis = exportRecording(record);
        dispatch_async(dispatch_get_main_queue(), ^{
            preparing = NO;
            if (presenter.presentedViewController || !presenter.view.window || presenter.view.window.hidden) return;
            if (!analysis) {
                showReviewMessage(presenter, @"The complete move history for this match is unavailable.");
                return;
            }
            if ([analysis[@"url"] isKindOfClass:NSString.class]) {
                openBoard(presenter, [NSURL URLWithString:analysis[@"url"]]);
                return;
            }
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Long game"
                message:@"This game exceeds Lichess’s link limit. Copy the full PGN and paste it into the PGN field on the analysis board."
                preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"Copy PGN and open Lichess" style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) {
                    UIPasteboard.generalPasteboard.string = analysis[@"pgn"];
                    [alert dismissViewControllerAnimated:YES completion:^{
                        openBoard(presenter, [NSURL URLWithString:@"https://lichess.org/analysis"]);
                    }];
                }]];
            [presenter presentViewController:alert animated:YES completion:nil];
        });
    });
}
