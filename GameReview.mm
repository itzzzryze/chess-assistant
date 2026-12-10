#import "GameReview.h"
#import "engine.h"
#import <WebKit/WebKit.h>
#import <dlfcn.h>
#import <mach-o/getsect.h>

static NSString *const storageKey = @"ChessAssist_ReviewGames_v1";
static NSString *const initialPlacement = @"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR";

static NSArray<NSDictionary *> *savedGames() {
    return [[NSUserDefaults standardUserDefaults] arrayForKey:storageKey] ?: @[];
}

// Replace just this recording. Keep the last games available across rematches and restarts.
static void saveGame(NSDictionary *game) {
    NSMutableArray *games = [savedGames() mutableCopy];
    NSUInteger previous = [games indexOfObjectPassingTest:^BOOL(NSDictionary *entry, NSUInteger i, BOOL *stop) {
        return [entry[@"id"] isEqual:game[@"id"]];
    }];
    if (previous != NSNotFound) [games removeObjectAtIndex:previous];
    [games insertObject:game atIndex:0];
    while (games.count > 3) [games removeLastObject];
    [[NSUserDefaults standardUserDefaults] setObject:games forKey:storageKey];
}

void ReviewRecordMoves(NSString *startFEN, NSString *moves, NSInteger color, id game) {
    if (![NSThread isMainThread]) {
        NSString *snapshot = [moves copy];
        dispatch_async(dispatch_get_main_queue(), ^{ ReviewRecordMoves(startFEN, snapshot, color, game); });
        return;
    }
    static __weak id owner;
    static NSString *lastStart, *lastMoves, *recordID;
    static NSInteger lastColor;
    if (owner != game || ![lastStart isEqual:startFEN] || ![moves hasPrefix:lastMoves ?: @""]) {
        recordID = nil;
        lastMoves = nil;
    }
    owner = game;
    lastStart = [startFEN copy];
    if ([lastMoves isEqual:moves] && lastColor == color) return;
    lastColor = color;
    lastMoves = [moves copy];
    if (!moves.length) return;
    if (!recordID) recordID = [NSUUID UUID].UUIDString;
    saveGame(@{@"id": recordID, @"start": startFEN, @"moves": lastMoves,
               @"color": @(color), @"date": @([[NSDate date] timeIntervalSince1970])});
}

void ReviewRecordPosition(NSString *fen, NSInteger color, id board) {
    // Called on the main thread by board adapters that only expose positions.
    static __weak id owner;
    static NSMutableArray<NSString *> *positions;
    static NSString *recordID;
    if (board == owner && [positions.lastObject isEqual:fen]) return;
    NSString *placement = [fen componentsSeparatedByString:@" "].firstObject;
    if (owner != board || !positions || [placement isEqual:initialPlacement]) {
        owner = board;
        positions = [NSMutableArray array];
        recordID = [NSUUID UUID].UUIDString;
    }
    [positions addObject:[fen copy]];
    if (positions.count < 2) return;
    saveGame(@{@"id": recordID, @"positions": [positions copy],
               @"color": @(color), @"date": @([[NSDate date] timeIntervalSince1970])});
}

static NSString *reviewSection(const char *name) {
    Dl_info info;
    if (!dladdr((void *)&reviewSection, &info)) return nil;
    unsigned long length = 0;
    auto header = (const struct mach_header_64 *)info.dli_fbase;
    const uint8_t *bytes = getsectiondata(header, "__TEXT", name, &length);
    return bytes ? [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] : nil;
}

@interface CHGameReview : UIViewController <WKScriptMessageHandlerWithReply>
@property(nonatomic) BOOL retry;
@property(nonatomic, strong) NSArray *games;
@end

@implementation CHGameReview

- (void)loadView {
    self.title = @"Game review";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closeReview)];
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    [config.userContentController addScriptMessageHandlerWithReply:self
        contentWorld:WKContentWorld.pageWorld name:@"review"];
    WKWebView *web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    self.view = web;
    NSString *html = reviewSection("__review_html");
    NSString *chess = reviewSection("__review_chess");
    NSString *script = reviewSection("__review_js");
    if (html && chess && script) {
        html = [html stringByReplacingOccurrencesOfString:@"/* CHESS_LIBRARY */" withString:chess];
        html = [html stringByReplacingOccurrencesOfString:@"/* REVIEW_SCRIPT */" withString:script];
    } else {
        html = @"<p>The review interface could not be loaded.</p>";
    }
    [web loadHTMLString:html baseURL:nil];
}

- (void)closeReview {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    // WKUserContentController retains its handler.
    WKWebView *web = (WKWebView *)self.view;
    [web.configuration.userContentController removeScriptMessageHandlerForName:@"review"
        contentWorld:WKContentWorld.pageWorld];
}

- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id, NSString *))reply {
    if (!message.frameInfo.isMainFrame || ![message.body isKindOfClass:NSDictionary.class]) {
        reply(nil, @"Invalid review request");
        return;
    }
    NSDictionary *request = message.body;
    if ([request[@"action"] isEqual:@"open"]) {
        reply(@{@"games": self.games, @"retry": @(self.retry)}, nil);
        return;
    }
    NSString *fen = request[@"fen"];
    if (![request[@"action"] isEqual:@"evaluate"] || ![fen isKindOfClass:NSString.class] || fen.length > 200) {
        reply(nil, @"Invalid position");
        return;
    }
    static NSCache *cache;
    if (!cache) { cache = [NSCache new]; cache.countLimit = 1024; }
    NSDictionary *hit = [cache objectForKey:fen];
    if (hit) { reply(hit, nil); return; }
    // A single full-strength search at a fixed depth keeps all graph points comparable.
    EngineReview(fen.UTF8String, ^(const EngineLine *lines, int count) {
        NSDictionary *result = nil;
        if (count && lines[0].hasScore) {
            result = @{@"move": [NSString stringWithUTF8String:lines[0].move], @"score": @(lines[0].score), @"mate": @(lines[0].isMate)};
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (result) [cache setObject:result forKey:fen];
            reply(result, result ? nil : @"Stockfish could not score this position");
        });
    });
}

@end

void PresentGameReview(UIViewController *presenter, BOOL retry) {
    if (!presenter || presenter.presentedViewController) return;
    CHGameReview *review = [CHGameReview new];
    review.games = savedGames();
    review.retry = retry;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:review];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [presenter presentViewController:nav animated:YES completion:nil];
}
