#include "gui/gui.hpp"
#import "Menu/Geometry.h"
#import "Menu/Preferences.h"

// Exercise the actual Metal renderer and ImGui input queue, with a deterministic
// offscreen target so screenshots include the contents of the CAMetalLayer.
@interface CHMotionMenu (Smoke)
- (void)pointer:(CGPoint)p down:(int)down;
- (void)syncAccessibility;
- (void)renderPass:(MTLRenderPassDescriptor *)pass command:(id<MTLCommandBuffer>)cmd area:(CGRect)area delta:(float)dt;
@end

static void checkMotion(CHAutoPlayer *player, UILabel *clock) {
    motion::Model model;
    model.player=player;
    model.settings.elo=1800;
    model.settings.maia=true;
    model.settings.opponent=true;
    model.game.side=0;
    model.game.count=25;
    model.game.accuracy=95;
    model.game.opening=@"Italian Game";
    model.game.totals[Q_BEST]=14;
    model.game.totals[Q_GREAT]=4;
    model.game.totals[Q_EXCELLENT]=7;
    auto defaults=[[NSUserDefaults alloc] initWithSuiteName:@"dev.chess.BoardSmoke.openings"];
    [defaults removePersistentDomainForName:@"dev.chess.BoardSmoke.openings"];
    // Migrate old shared levels, then test independent values and snapshots.
    [defaults setFloat:0 forKey:@"ChessAssist_ButtonAlpha"];
    [defaults setFloat:.25f forKey:@"ChessAssist_ArrowAlpha"];
    motion::saveGlobal(defaults);
    auto levels=motion::loadOpacity(defaults);
    CHECK(!levels.hidden && levels.master==1 && levels.button==0 && levels.premove==0);
    CHECK(levels.ring==0 && levels.result==0 && levels.opponentArrows==.25f);
    levels.hidden=true;
    levels.queue=0;
    levels.premove=.5f;
    motion::storeOpacity(defaults,levels);
    [defaults setBool:YES forKey:motion::captureKey];
    CHECK(motion::restoreGlobal(defaults));
    CHECK(![defaults boolForKey:motion::captureKey]);
    levels=motion::loadOpacity(defaults);
    CHECK(!levels.hidden && levels.queue==1 && levels.premove==0);
    int ordinal=0;
    for (auto& f:motion::opacityFields) levels.*f.level=(++ordinal)*.05f;
    levels.hidden=true;
    motion::storeOpacity(defaults,levels);
    [defaults setBool:YES forKey:motion::captureKey];
    motion::saveGlobal(defaults);
    [defaults setBool:NO forKey:motion::captureKey];
    motion::storeOpacity(defaults,{});
    CHECK(motion::restoreGlobal(defaults));
    auto snapshot=motion::loadOpacity(defaults);
    CHECK(snapshot.hidden && [defaults boolForKey:motion::captureKey]);
    for (auto& f:motion::opacityFields) CHECK(snapshot.*f.level==levels.*f.level);
    [defaults removePersistentDomainForName:@"dev.chess.BoardSmoke.openings"];
    __block int saves=0;
    __block int scale=1;
    __block bool reduced=false;
    model.perform=^NSString *(motion::Action action,motion::Settings& s){
        ++saves;
        if (action==motion::Action::Power) s.enabled=!s.enabled;
        if (action==motion::Action::Display) {
            motion::storeOpacity(defaults,s.opacity);
            [defaults setBool:s.capturePrivacy forKey:motion::captureKey];
        }
        if (action==motion::Action::Appearance) {
            motion::storeAppearance(defaults,s);
            scale=s.scale;
            reduced=s.reduceMotion;
        }
        if (action==motion::Action::SaveGlobal) {
            motion::storeAppearance(defaults,s);
            [player.options save:defaults];
            motion::saveGlobal(defaults);
        }
        if (action==motion::Action::RestoreGlobal) {
            CHECK(motion::restoreGlobal(defaults));
            motion::loadAppearance(defaults,s);
            [player.options load:defaults];
            scale=s.scale;
            reduced=s.reduceMotion;
        }
        [player.options save:defaults];
        return nil;
    };
    auto view=[[CHMotionMenu alloc] initWithFrame:CGRectMake(0,0,390,800) model:model tab:motion::Tab::Play];
    CHECK(view);
    if (!view) return;
    auto queue=[view.device newCommandQueue];
    id<MTLTexture> tex=nil;
    auto frame=[&](int count=1) {
        @autoreleasepool {
            NSUInteger w=2*view.bounds.size.width,h=2*view.bounds.size.height;
            if (tex.width!=w || tex.height!=h) {
                auto desc=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                    width:w height:h mipmapped:NO];
                desc.storageMode=MTLStorageModeShared;
                desc.usage=MTLTextureUsageRenderTarget;
                tex=[view.device newTextureWithDescriptor:desc];
            }
            auto pass=[MTLRenderPassDescriptor renderPassDescriptor];
            pass.colorAttachments[0].texture=tex;
            pass.colorAttachments[0].loadAction=MTLLoadActionClear;
            pass.colorAttachments[0].storeAction=MTLStoreActionStore;
            for (int i=0;i<count;i++) {
                auto cmd=[queue commandBuffer];
                [view renderPass:pass command:cmd area:view.bounds delta:.10f];
                [cmd commit];
                [cmd waitUntilCompleted];
                CHECK(cmd.status==MTLCommandBufferStatusCompleted);
            }
            [view syncAccessibility];
        }
    };
    auto screenshot=[&](NSString *name) {
        frame(5);
        auto rgb=CGColorSpaceCreateDeviceRGB();
        auto bitmap=CGBitmapContextCreate(nullptr,tex.width,tex.height,8,4*tex.width,rgb,
            kCGBitmapByteOrder32Little | CGBitmapInfo(kCGImageAlphaPremultipliedFirst));
        [tex getBytes:CGBitmapContextGetData(bitmap) bytesPerRow:4*tex.width
            fromRegion:MTLRegionMake2D(0,0,tex.width,tex.height) mipmapLevel:0];
        auto image=CGBitmapContextCreateImage(bitmap);
        NSData *png=UIImagePNGRepresentation([UIImage imageWithCGImage:image]);
        CHECK(png.length>12000);
        [png writeToFile:document([NSString stringWithFormat:@"controls-%@.png",name]) atomically:YES];
        CGImageRelease(image);
        CGContextRelease(bitmap);
        CGColorSpaceRelease(rgb);
    };
    auto find=[&](NSString *label) -> UIAccessibilityElement * {
        for (UIAccessibilityElement *a in view.accessibilityElements)
            if ([a.accessibilityLabel isEqual:label] && a.accessibilityFrameInContainerSpace.size.height>=4) return a;
        return nil;
    };
    auto tap=[&](NSString *label,float at=.5f) {
        if (!find(label)) {
            for (int i=0;i<5 && [view accessibilityScroll:UIAccessibilityScrollDirectionUp];i++) frame(2);
            for (int i=0;i<6 && !find(label) && [view accessibilityScroll:UIAccessibilityScrollDirectionDown];i++) frame(2);
        }
        auto item=find(label);
        if (!item) { check(false,label.UTF8String,__LINE__); return; }
        CGRect r=item.accessibilityFrameInContainerSpace;
        CGPoint point=CGPointMake(r.origin.x+at*r.size.width,CGRectGetMidY(r));
        [view pointer:point down:1]; frame();
        [view pointer:point down:0]; frame(3);
    };
    auto search=[&](NSString *query) {
        tap(@"Search openings");
        for (UIView *child in view.subviews) if ([child isKindOfClass:UITextField.class]) {
            auto field=(UITextField *)child;
            field.text=query;
            [field sendActionsForControlEvents:UIControlEventEditingChanged];
        }
        frame(2);
    };
    auto o=player.options;
    o.pace=Pace::Natural;
    o.typicalTime=5;
    for (int w : {320,390,430}) {
        view.frame=CGRectMake(0,0,w,w==320 ? 540 : 800);
        screenshot(@(w).stringValue);
        CHECK(gui::windowRect.GetHeight()>gui::windowRect.GetWidth() && !gui::stacked);
        CHECK(gui::viewport.Contains(gui::windowRect));
        auto close=find(@"Close");
        CHECK(close && CGRectContainsRect(view.bounds,close.accessibilityFrameInContainerSpace));
        if (w==320) {
            tap(@"Config");
            CHECK(find(@"Reduce motion"));
            tap(@"Auto Play");
        }
    }
    // Drag both sides, persist the width, and exercise the extreme DPI presets.
    auto drag=[&](CGPoint from,CGPoint to){
        TestFinger *finger=[TestFinger new];
        finger.point=from;
        NSSet *touches=[NSSet setWithObject:finger];
        [view touchesBegan:touches withEvent:nil];
        finger.point=to;
        [view touchesMoved:touches withEvent:nil];
        frame(2);
        [view touchesEnded:touches withEvent:nil];
        frame(2);
    };
    drag({425,400},{337,400});
    motion::Settings edited;
    motion::loadAppearance(defaults,edited);
    CHECK(edited.layout[1].size.width>.75 && edited.layout[1].size.width<.85);
    CHECK(gui::viewport.Contains(gui::windowRect));
    drag({5,400},{-300,400});
    CHECK(gui::viewport.Contains(gui::windowRect));
    tap(@"Config");
    tap(@"Menu scale"); tap(@"200%");
    screenshot(@"zoom");
    CHECK(gui::stacked && gui::viewport.Contains(gui::windowRect) && find(@"Close"));
    tap(@"Reset appearance");
    tap(@"Auto Play");
    view.frame=CGRectMake(0,0,490,405);
    screenshot(@"native");
    CHECK(gui::windowRect.Min.x==16 && gui::windowRect.Min.y==16);
    CHECK(gui::windowRect.GetWidth()==458 && gui::windowRect.GetHeight()==373);
    CHECK(find(@"Enable Auto Play").accessibilityFrameInContainerSpace.size.height==11);
    tap(@"Config");
    tap(@"Pause assistant");
    CHECK(find(@"Enable assistant"));
    tap(@"Enable assistant");
    CHECK(find(@"Pause assistant"));
    tap(@"Auto Play");
    tap(@"Play my opening");
    CHECK(o.openingMoves==5 && player.canTakeOver && find(@"Take over now"));
    tap(@"Hide opening hints");
    CHECK(player.hidingHints);
    tap(@"Typical think time",.85);
    CHECK(o.typicalTime>85);
    for (int i=0;i<32 && o.typicalTime<120;i++) {
        [find(@"Typical think time") accessibilityIncrement]; frame();
    }
    CHECK(o.typicalTime==120);
    clock.text=@"0:04";
    CHECK([player.timingPreview containsString:@"No extra wait"]);
    clock.text=@"10:00";
    [find(@"Typical think time") accessibilityDecrement]; frame();
    CHECK(o.typicalTime==119);
    tap(@"Increase delay");
    CHECK(o.typicalTime==120);
    tap(@"Decrease delay");
    CHECK(o.typicalTime==119);
    tap(@"Typical think time",.303);
    if (o.typicalTime<7) { [find(@"Typical think time") accessibilityIncrement]; frame(); }
    if (o.typicalTime>7) { [find(@"Typical think time") accessibilityDecrement]; frame(); }
    CHECK(o.typicalTime==7);
    CHECK([player.timingPreview containsString:@"1.3 s"] && [player.timingPreview containsString:@"22 s"]);
    tap(@"Skip delays at or below"); tap(@"30 s");
    tap(@"Require a clock");
    tap(@"Engines"); tap(@"Second choice"); tap(@"Auto Play");
    CHECK(!o.safePremoves);
    tap(@"Safe premoves");
    screenshot(@"advanced");
    tap(@"Moves to play yourself",.292);
    CHECK(o.openingMoves==12);
    tap(@"Auto new game");
    auto restored=[CHAutoOptions new];
    [restored load:defaults];
    CHECK(restored.autoNewGame && restored.safePremoves && restored.hurrySeconds==30 && restored.hideOpeningHints && restored.requireClock);
    CHECK(restored.preferredOpening==12 && restored.alternateEnabled && restored.typicalTime==7);
    tap(@"Timing"); tap(@"Fixed");
    tap(@"Jitter");
    CHECK(o.jitterEnabled && o.pace==Pace::Fixed);
    tap(@"Pick opening");
    search(@"London");
    tap(@"London System");
    tap(@"Cancel");
    CHECK(!o.repertoire.count && o.openingMoves==12);
    tap(@"Pick opening");
    search(@"London");
    tap(@"London System");
    tap(@"vs e4");
    search(@"Sicilian Defense");
    tap(@"Sicilian Defense");
    screenshot(@"openings");
    tap(@"vs d4");
    search(@"Grunfeld");
    tap(@"Grünfeld Defense");
    tap(@"Save");
    [restored load:defaults];
    CHECK(!restored.openingMoves && restored.repertoire.count==3 && restored.adaptOpenings);
    tap(@"Adapt to sidelines");
    [restored load:defaults];
    CHECK(!restored.adaptOpenings);
    CHECK([restored.repertoire[@"White"] isEqual:@"london"] && [restored.repertoire[@"e4"] isEqual:@"sicilian"]
        && [restored.repertoire[@"d4"] isEqual:@"grunfeld"]);
    CHECK(!player.hidingHints);
    [defaults setObject:@{@"White":@"sicilian",@"d4":@4,@"e4":@"unknown"} forKey:@"ChessAssist_APRepertoire"];
    [restored load:defaults];
    CHECK(!restored.repertoire.count);
    [defaults removePersistentDomainForName:@"dev.chess.BoardSmoke.openings"];
    for (NSString *label in @[@"Engines",@"Visuals",@"Analysis",@"Config"]) {
        tap(label);
        frame(14);
        screenshot(label);
        if ([label isEqual:@"Visuals"]) {
            tap(@"Capture privacy");
            CHECK([defaults boolForKey:motion::captureKey]);
            tap(@"Capture privacy");
            CHECK(![defaults boolForKey:motion::captureKey]);
            tap(@"Master opacity",.5f);
            auto dimmed=motion::loadOpacity(defaults);
            CHECK(dimmed.master>.4 && dimmed.master<.6);
            tap(@"Hide overlays");
            CHECK(motion::loadOpacity(defaults).hidden);
            tap(@"Reset opacity");
            CHECK(motion::loadOpacity(defaults).master==1 && !motion::loadOpacity(defaults).hidden);
        }
        if ([label isEqual:@"Analysis"]) {
            tap(@"Review rating",.3f);
            [restored load:defaults];
            CHECK(restored.reviewRating>=600 && restored.reviewRating==o.reviewRating);
        }
    }
    tap(@"Menu scale"); tap(@"75%");
    tap(@"Reduce motion");
    CHECK(scale==0 && reduced);
    [defaults setBool:YES forKey:@"ChessAssist_CreditShown"];
    tap(@"Save global config");
    NSInteger savedRating=o.reviewRating;
    o.reviewRating=0;
    o.safePremoves=NO;
    o.adaptOpenings=YES;
    [defaults setBool:NO forKey:@"ChessAssist_CreditShown"];
    o.repertoire=@{};
    tap(@"Reset appearance");
    CHECK(scale==1 && !reduced);
    tap(@"Load global config");
    CHECK(scale==0 && reduced && o.repertoire.count==3 && o.safePremoves && !o.adaptOpenings);
    CHECK(o.reviewRating==savedRating);
    CHECK(![defaults boolForKey:@"ChessAssist_CreditShown"]);
    tap(@"Reset appearance");
    CHECK(scale==1 && !reduced);
    tap(@"Debug log");
    tap(@"Credits");
    CHECK(find(@"Done"));
    tap(@"Auto Play");
    tap(@"Enable Auto Play");
    tap(@"Auto new game");
    CHECK(!o.autoNewGame && !o.enabled && saves>10);
    tap(@"Close");
    frame(4);
    CHECK(gui::hidden);
    o.repertoire=@{};
    [defaults removePersistentDomainForName:@"dev.chess.BoardSmoke.openings"];
}
