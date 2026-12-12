#import "Panel.h"
#import "Geometry.h"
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
    return ImGui::GetIO().Fonts->AddFontFromMemoryTTF(data,int(length),16,&cfg);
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
    Geometry _geometry, _original;
    int _handle;
    ImGuiWindow *_scrollWindow;
    BOOL _outside, _scrolling, _finished;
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

        _panel.keyboard=[[UITextField alloc] initWithFrame:CGRectMake(0,0,1,1)];
        _panel.keyboard.delegate=self;
        _panel.keyboard.text=@" ";
        _panel.keyboard.isAccessibilityElement=NO;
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
        fonts::body=loadFont("__ch_regular");
        fonts::bold=loadFont("__ch_bold");
        if (!fonts::body || !fonts::bold) return nil;
        io.FontDefault=fonts::body;
        gui::Reset(tab==Tab::Credits ? gui::Config : gui::Play);
        style::ResetToDefault();
        auto& s=_panel.model.settings;
        if (s.scale<0 || s.scale>5) s.scale=1;
        if (s.accent[0]!=style::accent.x || s.accent[1]!=style::accent.y || s.accent[2]!=style::accent.z)
            style::ApplyAccent(s.accent);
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
    Scope scope(_context);
    auto& io=ImGui::GetIO();
    if (!field.text.length) {
        io.AddKeyEvent(ImGuiKey_Backspace,true);
        io.AddKeyEvent(ImGuiKey_Backspace,false);
    } else {
        NSString *text=[field.text hasPrefix:@" "] ? [field.text substringFromIndex:1] : field.text;
        io.AddInputCharactersUTF8(text.UTF8String);
    }
    field.text=@" ";
}
- (BOOL)textFieldShouldReturn:(UITextField *)field {
    Scope scope(_context);
    ImGui::ClearActiveID();
    [field resignFirstResponder];
    return YES;
}
- (void)closeMenu {
    gui::open=false;
    [_panel.keyboard resignFirstResponder];
}
- (BOOL)accessibilityPerformEscape { [self closeMenu]; return YES; }
- (BOOL)accessibilityScroll:(UIAccessibilityScrollDirection)direction {
    if (direction!=UIAccessibilityScrollDirectionUp && direction!=UIAccessibilityScrollDirectionDown) return NO;
    Scope scope(_context);
    bool changed=false;
    for (auto *w:_context->Windows) {
        if (!w->Active || w->ScrollMax.y<=0 || !(w->Flags & ImGuiWindowFlags_ChildWindow)) continue;
        float y=ImClamp(w->Scroll.y+w->InnerRect.GetHeight()*.7f*
            (direction==UIAccessibilityScrollDirectionDown ? 1 : -1),0.f,w->ScrollMax.y);
        if (y!=w->Scroll.y) { ImGui::SetScrollY(w,y); changed=true; }
    }
    return changed;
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
    io.AddMousePosEvent(p.x/_panel.zoom,p.y/_panel.zoom);
    if (down>=0) io.AddMouseButtonEvent(0,down==1);
    if (!down) io.AddMousePosEvent(-FLT_MAX,-FLT_MAX);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_finger || !gui::open) return;
    Scope scope(_context);
    _finger=touches.anyObject;
    _down=_last=[_finger locationInView:self];
    ImVec2 pos(_down.x/_panel.zoom,_down.y/_panel.zoom);
    _outside=!gui::windowRect.Contains(pos) && !_context->OpenPopupStack.Size;
    _scrolling=NO;
    _scrollWindow=nullptr;
    if (_outside) return;
    if (!_context->OpenPopupStack.Size && !_panel.keyboard.isFirstResponder) {
        _handle=_geometry.handle(_down,_panel.model.settings.search);
        _original=_geometry;
        if (_handle) return;
    }
    for (auto *w:_context->Windows)
        if (w->Active && w->ScrollMax.y>0 && (w->Flags & ImGuiWindowFlags_ChildWindow)
            && w->InnerClipRect.Contains(pos) && !_context->OpenPopupStack.Size) _scrollWindow=w;
    [self pointer:_down down:1];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_finger || ![touches containsObject:_finger] || _outside) return;
    Scope scope(_context);
    CGPoint point=[_finger locationInView:self];
    if (_handle) {
        _panel.model.settings.layout[_original.orientation]=_original.edited(_handle,point.x-_down.x,point.y-_down.y);
        return;
    }
    CGFloat dx=fabs(point.x-_down.x), dy=fabs(point.y-_down.y);
    if (_scrollWindow && !_scrolling && MAX(dx,dy)>5) {
        if (dx>=dy) _scrollWindow=nullptr;
        else {
            _scrolling=YES;
            ImGui::ClearActiveID();
            [self pointer:_last down:0];
        }
    }
    if (_scrolling) {
        auto w=_scrollWindow;
        float delta=float(_last.y-point.y)/_panel.zoom;
        // Let the page continue scrolling at the end of a nested list.
        for (;w && (w->Flags & ImGuiWindowFlags_ChildWindow);w=w->ParentWindow) {
            if (w->ScrollMax.y<=0) continue;
            float start=w->ScrollTarget.y==FLT_MAX ? w->Scroll.y : w->ScrollTarget.y;
            float next=ImClamp(start+delta,0.f,w->ScrollMax.y);
            ImGui::SetScrollY(w,next);
            if (fabs(next-start-delta)<.01f) break;
            delta-=next-start;
        }
    } else [self pointer:point down:-1];
    _last=point;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_finger || ![touches containsObject:_finger]) return;
    CGPoint point=[_finger locationInView:self];
    if (_handle) {
        _panel.model.settings.layout[_original.orientation]=_original.edited(_handle,point.x-_down.x,point.y-_down.y);
        _panel.act(Action::Appearance);
        _handle=0;
    } else if (_outside) {
        if (!gui::windowRect.Contains({float(point.x/_panel.zoom),float(point.y/_panel.zoom)})) {
            if (_panel.keyboard.isFirstResponder) [self textFieldShouldReturn:_panel.keyboard];
            else [self closeMenu];
        }
    } else if (!_scrolling) [self pointer:point down:0];
    _finger=nil;
    _scrollWindow=nullptr;
}
- (void)interrupt {
    Scope scope(_context);
    ImGui::ClearActiveID();
    if (_handle) { _panel.act(Action::Appearance); _handle=0; }
    else if (_finger) [self pointer:_last down:0];
    _finger=nil;
    _scrollWindow=nullptr;
    _lastFrame=0;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self interrupt]; }

- (void)renderPass:(MTLRenderPassDescriptor *)pass command:(id<MTLCommandBuffer>)cmd
              area:(CGRect)area delta:(float)dt {
    Scope scope(_context);
    auto& io=ImGui::GetIO();
    // Keep MenuMotion's logical coordinate system intact, including its font sizes.
    // The Metal viewport and touch coordinates use inverse transforms.
    _geometry=Geometry::fit(area,self.bounds.size.height>self.bounds.size.width,_panel.model.settings);
    _panel.zoom=_geometry.zoom;
    CGRect box=_geometry.frame;
    gui::surface=ImRect(ceil(CGRectGetMinX(box)/_panel.zoom),ceil(CGRectGetMinY(box)/_panel.zoom),
                        floor(CGRectGetMaxX(box)/_panel.zoom),floor(CGRectGetMaxY(box)/_panel.zoom));
    io.DisplaySize=ImVec2(self.bounds.size.width/_panel.zoom,self.bounds.size.height/_panel.zoom);
    id<MTLTexture> texture=pass.colorAttachments[0].texture;
    io.DisplayFramebufferScale=ImVec2(texture.width/io.DisplaySize.x,texture.height/io.DisplaySize.y);
    io.DeltaTime=dt;
    ImGui_ImplMetal_NewFrame(pass);
    ImGui::NewFrame();
    if (gui::currentTab==gui::Analysis && !_panel.badges) _panel.badges=gradeTextures(self.device);
    _panel.render(area);
    ImGui::Render();
    gui::AnimateDrawData();
    if (gui::open && io.WantTextInput && self.window) {
        if (!_panel.keyboard.isFirstResponder) [_panel.keyboard becomeFirstResponder];
    } else if (_panel.keyboard.isFirstResponder) [_panel.keyboard resignFirstResponder];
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
        if (gui::hidden) {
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
