#import "Panel.h"
#import "imgui_impl_metal.h"
#import <dlfcn.h>
#import <mach-o/getsect.h>

using namespace motion;
namespace {
struct Scope {
    ImGuiContext *previous = ImGui::GetCurrentContext();
    explicit Scope(ImGuiContext *context) { ImGui::SetCurrentContext(context); }
    ~Scope() { ImGui::SetCurrentContext(previous); }
};

ImFont *loadFont(const char *section) {
    Dl_info image{};
    if (!dladdr((void *)&loadFont,&image)) return nullptr;
    unsigned long length = 0;
    auto data = getsectiondata((const mach_header_64 *)image.dli_fbase,"__TEXT",section,&length);
    if (!data || !length) return nullptr;
    ImFontConfig cfg;
    cfg.FontDataOwnedByAtlas = false;
    return ImGui::GetIO().Fonts->AddFontFromMemoryTTF(data,int(length),14,&cfg);
}

// Reuse the board's grade artwork, including its offline symbol fallback.
NSMutableArray *gradeTextures(id<MTLDevice> device) {
    NSMutableArray *images = [NSMutableArray array];
    auto fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 3;
    auto renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(22,22) format:fmt];
    auto loader = [[MTKTextureLoader alloc] initWithDevice:device];
    for (int i=0;i<Q_COUNT;i++) {
        UIView *v=CHGradeBadge(i,22);
        v.frame=CGRectMake(0,0,22,22);
        [v layoutIfNeeded];
        UIImage *badge=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context){
            [v.layer renderInContext:context.CGContext];
        }];
        id<MTLTexture> tex=[loader newTextureWithCGImage:badge.CGImage
            options:@{MTKTextureLoaderOptionSRGB:@NO} error:nil];
        if (!tex) break;
        [images addObject:tex];
    }
    return images;
}
}

@interface CHMenuElement : UIAccessibilityElement
@property(nonatomic,copy) void (^change)(int);
@end
@implementation CHMenuElement
- (BOOL)accessibilityActivate { if (!self.change) return NO; self.change(0); return YES; }
- (void)accessibilityIncrement { if (self.change) self.change(1); }
- (void)accessibilityDecrement { if (self.change) self.change(-1); }
@end

@interface CHMotionMenu () <MTKViewDelegate, UITextFieldDelegate>
@end

@implementation CHMotionMenu {
    ImGuiContext *_context;
    Panel _panel;
    id<MTLCommandQueue> _queue;
    CFTimeInterval _lastFrame;
    __weak UITouch *_finger;
    CGPoint _down, _last;
    NSTimeInterval _eventTime;
    BOOL _outside, _horizontal, _finished;
}

- (instancetype)initWithFrame:(CGRect)frame model:(const Model&)model tab:(Tab)tab {
    auto device = MTLCreateSystemDefaultDevice();
    if (!device) return nil;
    if ((self=[super initWithFrame:frame device:device])) {
        self.paused=YES;
        self.opaque=NO;
        self.backgroundColor=UIColor.clearColor;
        self.clearColor=MTLClearColorMake(0,0,0,0);
        self.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        self.accessibilityViewIsModal=YES;
        self.preferredFramesPerSecond=60;
        self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
        _queue=[device newCommandQueue];
        if (!_queue) return nil;
        _panel.model=model;
        _panel.tab=tab;
        _panel.keyboard=[[UITextField alloc] initWithFrame:CGRectMake(0,0,1,1)];
        _panel.keyboard.delegate=self;
        _panel.keyboard.autocorrectionType=UITextAutocorrectionTypeNo;
        _panel.keyboard.autocapitalizationType=UITextAutocapitalizationTypeNone;
        _panel.keyboard.returnKeyType=UIReturnKeyDone;
        _panel.keyboard.textColor=_panel.keyboard.tintColor=UIColor.clearColor;
        [_panel.keyboard addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];
        [self addSubview:_panel.keyboard];
        Scope scope(nullptr);
        IMGUI_CHECKVERSION();
        _context=ImGui::CreateContext();
        ImGui_ImplMetal_Init(device);
        auto& io=ImGui::GetIO();
        io.IniFilename=io.LogFilename=nullptr;
        io.ConfigWindowsMoveFromTitleBarOnly=true;
        _panel.body=loadFont("__ch_regular");
        _panel.bold=loadFont("__ch_bold");
        if (!_panel.body || !_panel.bold) return nil;
        io.FontDefault=_panel.body;
        auto& s=ImGui::GetStyle();
        s.WindowPadding=s.ItemSpacing={0,0};
        s.WindowBorderSize=0;
        s.AntiAliasedFill=true;
        anim::states.clear();
        self.delegate=self;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interrupt)
            name:UIApplicationWillResignActiveNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_context) {
        Scope scope(_context);
        ImGui_ImplMetal_Shutdown();
        ImGui::DestroyContext(_context);
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    self.paused = !self.window;
}
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {}
- (void)searchChanged:(UITextField *)field {
    _panel.search=field.text ?: @"";
    _panel.resetScroll();
}
- (BOOL)textFieldShouldReturn:(UITextField *)field { [field resignFirstResponder]; return YES; }
- (void)closeMenu { _panel.close(); }
- (BOOL)accessibilityPerformEscape { Scope scope(_context); _panel.back(); return YES; }
- (BOOL)accessibilityScroll:(UIAccessibilityScrollDirection)direction {
    if (direction!=UIAccessibilityScrollDirectionUp && direction!=UIAccessibilityScrollDirectionDown) return NO;
    float before=_panel.scroll;
    _panel.scroll=ImClamp(before+_panel.content.GetHeight()*.7f*
        (direction==UIAccessibilityScrollDirectionDown ? 1 : -1),0.f,_panel.limit);
    return before!=_panel.scroll;
}

- (void)syncAccessibility {
    NSArray *previous=self.accessibilityElements;
    NSMutableArray *items=[NSMutableArray array];
    for (auto& target:_panel.targets) {
        NSUInteger index=items.count;
        CHMenuElement *item=index<previous.count ? previous[index] : nil;
        if (![item.accessibilityLabel isEqual:target.label]) {
            item=[[CHMenuElement alloc] initWithAccessibilityContainer:self];
            item.accessibilityLabel=target.label;
            __weak CHMotionMenu *weakSelf=self;
            __weak CHMenuElement *weakItem=item;
            item.change=^(int delta) {
                CHMotionMenu *menu=weakSelf;
                CHMenuElement *element=weakItem;
                if (!menu || !element || (element.accessibilityTraits&UIAccessibilityTraitNotEnabled)) return;
                if (delta) {
                    menu->_panel.adjustLabel=element.accessibilityLabel;
                    menu->_panel.adjustment=delta;
                } else {
                    CGRect r=element.accessibilityFrameInContainerSpace;
                    CGPoint p=CGPointMake(CGRectGetMidX(r),CGRectGetMidY(r));
                    [menu pointer:p down:1]; [menu pointer:p down:0];
                }
            };
        }
        item.accessibilityValue=target.value;
        item.accessibilityTraits=target.traits;
        item.accessibilityFrameInContainerSpace=target.frame;
        [items addObject:item];
    }
    if (![items isEqual:previous]) self.accessibilityElements=items;
}

- (void)pointer:(CGPoint)p down:(int)down {
    Scope scope(_context);
    auto& io=ImGui::GetIO();
    io.AddMouseSourceEvent(ImGuiMouseSource_TouchScreen);
    io.AddMousePosEvent(p.x,p.y);
    if (down>=0) io.AddMouseButtonEvent(0,down==1);
    if (!down) io.AddMousePosEvent(-FLT_MAX,-FLT_MAX);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_finger || _panel.closing) return;
    _finger=touches.anyObject;
    _eventTime=_finger.timestamp;
    _down=_last=[_finger locationInView:self];
    _outside=!_panel.bounds.Contains({float(_down.x),float(_down.y)});
    _panel.scrolling=_horizontal=NO;
    _panel.speed=0;
    if (!_outside) [self pointer:_down down:1];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_finger || ![touches containsObject:_finger] || _outside) return;
    CGPoint point=[_finger locationInView:self];
    CGFloat dx=fabs(point.x-_down.x), dy=fabs(point.y-_down.y);
    if (!_horizontal && !_panel.scrolling && MAX(dx,dy)>6) {
        _horizontal=dx>=dy;
        if (!_horizontal && _panel.content.Contains({float(_down.x),float(_down.y)})) {
            _panel.scrolling=true;
            [self pointer:CGPointMake(-FLT_MAX,-FLT_MAX) down:0];
            [_panel.keyboard resignFirstResponder];
        }
    }
    if (_panel.scrolling) {
        float change=_last.y-point.y;
        _panel.scroll=ImClamp(_panel.scroll+change,0.f,_panel.limit);
        _panel.speed=ImClamp(change/float(MAX(.008,_finger.timestamp-_eventTime)),-2200.f,2200.f);
    } else [self pointer:point down:-1];
    _eventTime=_finger.timestamp;
    _last=point;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_finger || ![touches containsObject:_finger]) return;
    CGPoint point=[_finger locationInView:self];
    if (_outside) {
        if (!_panel.bounds.Contains({float(point.x),float(point.y)})) {
            if (_panel.keyboard.isFirstResponder) [_panel.keyboard resignFirstResponder];
            else [self closeMenu];
        }
    } else if (!_panel.scrolling) [self pointer:point down:0];
    else if (_finger.timestamp-_eventTime>.08) _panel.speed=0;
    _finger=nil;
    _panel.scrolling=false;
}
- (void)interrupt {
    if (_finger) [self pointer:CGPointMake(-FLT_MAX,-FLT_MAX) down:0];
    _finger=nil;
    _panel.speed=0;
    _panel.scrolling=false;
    _lastFrame=0;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self interrupt]; }

- (void)renderPass:(MTLRenderPassDescriptor *)pass command:(id<MTLCommandBuffer>)cmd
              area:(CGRect)area delta:(float)dt {
    Scope scope(_context);
    auto& io=ImGui::GetIO();
    io.DisplaySize=ImVec2(self.bounds.size.width,self.bounds.size.height);
    id<MTLTexture> texture=pass.colorAttachments[0].texture;
    io.DisplayFramebufferScale=ImVec2(texture.width/io.DisplaySize.x,texture.height/io.DisplaySize.y);
    io.DeltaTime=dt;
    ImGui_ImplMetal_NewFrame(pass);
    ImGui::NewFrame();
    if (_panel.tab==Tab::Stats && !_panel.badges) _panel.badges=gradeTextures(self.device);
    _panel.render(area);
    ImGui::Render();
    auto encoder=[cmd renderCommandEncoderWithDescriptor:pass];
    ImGui_ImplMetal_RenderDrawData(ImGui::GetDrawData(),cmd,encoder);
    [encoder endEncoding];
    if (UIAccessibilityIsVoiceOverRunning() || UIAccessibilityIsSwitchControlRunning()) [self syncAccessibility];
}

- (void)drawInMTKView:(MTKView *)view {
    @autoreleasepool {
        if (_finished || !self.window || self.window.rootViewController.presentedViewController) return;
        CGRect area=UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets);
        CGRect keyboard=self.keyboardLayoutGuide.layoutFrame;
        if (_panel.keyboard.isFirstResponder && keyboard.size.height>60 && CGRectGetMinY(keyboard)-area.origin.y>290)
            area.size.height=CGRectGetMinY(keyboard)-area.origin.y;
        if (area.size.width<240 || area.size.height<220) return;
        auto pass=self.currentRenderPassDescriptor;
        auto drawable=self.currentDrawable;
        if (!pass || !drawable) return;
        double now=CACurrentMediaTime();
        auto cmd=[_queue commandBuffer];
        [self renderPass:pass command:cmd area:area delta:float(_lastFrame ? std::clamp(now-_lastFrame,.001,.1) : 1./60)];
        _lastFrame=now;
        [cmd presentDrawable:drawable];
        [cmd commit];
        if (_panel.closing && _panel.visibility==0) {
            _finished=YES;
            self.paused=YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self removeFromSuperview];
                if (self->_panel.model.dismiss) self->_panel.model.dismiss();
            });
        }
    }
}
@end
