// MenuMotion controls, adapted for single-finger input and density-independent layout.
#import "Panel.h"
using namespace ImGui;
namespace motion {
namespace {
ImVec4 muted = ImColor(176,176,176);
const ImVec4 accents[] = {ImColor(240,110,30),ImColor(152,201,97),ImColor(62,202,183),
                          ImColor(104,175,250),ImColor(193,147,250)};
ImVec4 blend(ImVec4 a, ImVec4 b, float t) { return ImLerp(a,b,t); }
ImRect rect(float x, float y, float w, float h) { return {x,y,x+w,y+h}; }
void bevel(ImDrawList *d, ImRect r, ImVec4 base, bool inset = false) {
    d->AddRectFilled(r.Min,r.Max,ImColor(base));
    auto hi = ImColor(inset ? style::bevelDark : style::bevelLight);
    auto lo = ImColor(inset ? style::bevelLight : style::bevelDark);
    d->AddRectFilled(r.Min,{r.Max.x,r.Min.y+1},hi);
    d->AddRectFilled(r.Min,{r.Min.x+1,r.Max.y},hi);
    d->AddRectFilled({r.Min.x,r.Max.y-1},r.Max,lo);
    d->AddRectFilled({r.Max.x-1,r.Min.y},r.Max,lo);
}
}

void Panel::text(NSString *s, ImVec2 pos, ImVec4 color, bool strong, float size, float align) {
    if (!s.length) return;
    PushFont(strong ? bold : body,size);
    if (align) pos.x -= align * CalcTextSize(s.UTF8String).x;
    draw->AddText({roundf(pos.x),roundf(pos.y-size*.5f)},ImColor(color),s.UTF8String);
    PopFont();
}

bool Panel::hit(NSString *key, ImRect r, NSString *value, UIAccessibilityTraits traits) {
    SetCursorScreenPos(r.Min);
    bool pressed = InvisibleButton(key.UTF8String,r.GetSize());
    if (IsItemVisible()) {
        ImRect visible = r;
        visible.ClipWith(GetCurrentWindow()->ClipRect);
        if (visible.GetHeight() >= 12)
            targets.push_back({key,value,CGRectMake(visible.Min.x,visible.Min.y,visible.GetWidth(),visible.GetHeight()),traits});
    }
    return pressed && !scrolling && !closing;
}

void Panel::begin(NSString *title) {
    IM_ASSERT(!caption);
    caption = title;
    PushID(title.UTF8String);
    groupTop = y;
    y += 14;
}

void Panel::end() {
    IM_ASSERT(caption);
    ImRect r(x-11,groupTop+7,x+width+11,y+7);
    if (r.Overlaps(content)) {
        auto hot = anim::Get(GetID("border")).hover.To(r.Contains(GetIO().MousePos) ? 1.f : 0.f,.25f);
        draw->AddRect(r.Min+ImVec2(1,1),r.Max,ImColor(blend(style::stroke,style::strokeHover,hot)),2);
        draw->AddRect(r.Min,r.Max-ImVec2(1,1),ImColor(style::bevelDark),2);
        PushFont(bold,13);
        float w = CalcTextSize(caption.UTF8String).x;
        draw->AddRectFilled({x-4,groupTop+6},{x+w+5,groupTop+10},ImColor(style::panelBg));
        PopFont();
        text(caption,{x,groupTop+7},blend(style::textStrong,style::accent,.4f*hot),true,13);
    }
    caption = nil;
    y += 22;
    PopID();
}

void Panel::note(NSString *value, bool emphasis) {
    if (!value.length) return;
    PushFont(emphasis ? bold : body,13);
    const char *s = value.UTF8String;
    float h = CalcTextSize(s,nullptr,false,width).y;
    if (y+h+8 > content.Min.y && y < content.Max.y)
        draw->AddText(GetFont(),13,{x,roundf(y+4)},ImColor(emphasis ? style::textStrong : muted),s,nullptr,width);
    y += h+10;
    PopFont();
}

void Panel::metric(NSString *key, NSString *value, int grade) {
    float mid = y+15;
    ImVec4 col = style::accent;
    if (grade >= 0) {
        CGFloat r=0,g=0,b=0;
        [qColor(grade) getRed:&r green:&g blue:&b alpha:nil];
        col = ImVec4(r,g,b,1);
        if (grade < (int)badges.count) {
            ImTextureID tex = (ImTextureID)(__bridge void *)badges[grade];
            draw->AddImage(tex,{x,mid-10},{x+20,mid+10});
        } else draw->AddCircleFilled({x+10,mid},6,ImColor(col));
    }
    text(key,{x+(grade >= 0 ? 28 : 0),mid},style::text);
    text(value,{x+width,mid},col,true,14,1);
    y += 30;
}

bool Panel::check(NSString *title, bool on) {
    ImRect r = rect(x,y,width,40);
    y += 40;
    bool pressed = hit(title,r,on ? @"On" : @"Off",UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0));
    if (IsItemVisible()) {
        ImGuiID id = GetItemID();
        anim::Interaction motion(id,r,IsItemHovered(),IsItemActive());
        if (pressed) on = !on;
        ImRect box = rect(x,r.Min.y+11,18,18);
        bevel(draw,box,style::controlBg,true);
        draw->AddRect(box.Min,box.Max,ImColor(105,105,105));
        float t = anim::Check(id,on,box.Min,18);
        text(title,{x+28,r.GetCenter().y},blend(style::text,style::textStrong,t));
    }
    return pressed;
}

bool Panel::button(NSString *title, bool primary, bool enabled, int column) {
    float w = column < 0 ? width : floorf((width-8)*.5f);
    ImRect r = rect(x+(column==1 ? w+8 : 0),y,w,44);
    if (column != 0) y += 44;
    BeginDisabled(!enabled);
    bool pressed = hit(title,r,nil,UIAccessibilityTraitButton | (enabled ? 0 : UIAccessibilityTraitNotEnabled));
    if (IsItemVisible()) {
        anim::Interaction motion(GetItemID(),r,enabled && IsItemHovered(),IsItemActive());
        ImRect face = r;
        face.Expand({0,-4});
        bevel(draw,face,primary && enabled ? style::accentDim : ImColor(42,42,42).Value);
        if (primary && enabled)
            draw->AddRectFilled({face.Min.x+1,face.Min.y+1},{face.Max.x-1,face.Min.y+3},ImColor(style::accent));
        text(title,r.GetCenter(),enabled ? style::textStrong : style::textDisabled,true,width < 285 ? 12 : 13,.5f);
    }
    EndDisabled();
    return pressed;
}

int Panel::segment(NSString *key, NSArray<NSString *> *names, int selected) {
    PushID(key.UTF8String);
    const int n = int(names.count);
    const float w = width/n;
    ImRect bar = rect(x,y+4,width,35);
    bevel(draw,bar,style::controlBg,true);
    auto& track = anim::Get(GetID("cursor")).position;
    float left = roundf(bar.Min.x + w*track.To(selected,.22f));
    ImVec2 a(left+2,bar.Min.y+2), b(left+roundf(w)-2,bar.Max.y-2);
    draw->AddRectFilled(a,b,ImColor(55,51,48));
    draw->AddRectFilled({a.x,b.y-2},b,ImColor(style::accent));
    int result = selected;
    for (int i=0;i<n;++i) {
        ImRect r = rect(x+i*w,y,w,43);
        NSString *s = names[i];
        if (hit([NSString stringWithFormat:@"%@, %@",key,s],r,nil,
                UIAccessibilityTraitButton | (i == selected ? UIAccessibilityTraitSelected : 0))) result = i;
        float t = anim::Get(GetItemID()).select.To(i==selected ? 1.f : 0.f,.18f);
        text(s,r.GetCenter(),blend(style::text,style::textStrong,t),true,w<72 ? 12 : 13,.5f);
    }
    PopID();
    y += 43;
    return result;
}

int Panel::slider(NSString *title, NSString *value, int current, int low, int high) {
    // Capture only horizontal movement. The containing page still scrolls
    // when a finger starts a vertical swipe over a track.
    PushID(title.UTF8String);
    text(title,{x,y+14},style::text);
    float pulse = anim::Get(GetID("number")).Pulse(current);
    text(value,{x+width,y+14-pulse},style::accent,true,14+2*pulse,1);
    ImRect r = rect(x+36,y+25,width-72,40);
    bool released = hit(title,r,value,UIAccessibilityTraitAdjustable);
    auto id = GetItemID();
    auto& io = GetIO();
    bool dragging = IsItemActive() && IsMousePosValid(&io.MousePos) && fabsf(io.MousePos.x-io.MouseClickedPos[0].x)>5;
    int next = current;
    if ((dragging || released) && !scrolling && !closing) {
        float t = ImSaturate((io.MousePos.x-r.Min.x-6)/(r.GetWidth()-12));
        next = low + int(roundf(t*(high-low)));
    }
    if ([adjustLabel isEqualToString:title]) { next += adjustment; adjustLabel = nil; }
    float target = float(ImClamp(next,low,high)-low)/(high-low);
    float pos = anim::Get(id).position.To(target,dragging ? .05f : .19f,!dragging);
    float mid = r.GetCenter().y;
    float knob = roundf(r.Min.x+6+ImSaturate(pos)*(r.GetWidth()-12));
    bevel(draw,rect(r.Min.x,mid-3,r.GetWidth(),7),style::sliderTrack,true);
    draw->AddRectFilled({r.Min.x+1,mid-2},{knob,mid+3},ImColor(style::sliderFill));
    float size = anim::Get(id).press.To(IsItemActive() ? 1.f : 0.f,.15f,true);
    bevel(draw,rect(knob-5,mid-10-size*2,11,21+4*size),blend(style::sliderKnob,style::textStrong,size));
    for (int delta : {-1,1}) {
        ImRect key = rect(delta<0 ? x-4 : x+width-36,y+25,40,40);
        NSString *label = [(delta<0 ? @"Decrease " : @"Increase ") stringByAppendingString:title];
        if (hit(label,key)) next += delta;
        anim::Interaction motion(GetItemID(),key,IsItemHovered(),IsItemActive());
        text(delta < 0 ? @"−" : @"+",key.GetCenter(),style::textStrong,true,18,.5f);
    }
    y += 65;
    PopID();
    return ImClamp(next,low,high);
}

void Panel::drawTab(NSString *name,int index,float left,float right) {
    ImRect r(left,bounds.Min.y+46,right,bounds.Min.y+85);
    bool selected = int(tab)==index;
    if (hit(name,r,nil,UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0)) && !selected)
        go(Tab(index));
    anim::Interaction motion(GetItemID(),r,IsItemHovered(),IsItemActive());
    float active = anim::Get(GetItemID()).select.To(selected ? 1.f : 0.f,.25f,false,true);
    bevel(draw,r,style::panelBg);
    if (active > 0) {
        const ImVec4 rows[] = {style::accentBarDark,style::accentBar,style::accentBarBright};
        for (int i=0;i<3;i++) {
            float inset = ImLerp(r.GetWidth()*.5f,float(3-i),active);
            draw->AddRectFilled({left+inset,r.Min.y-3+i},{right-inset,r.Min.y-2+i},anim::Tint(rows[i],active));
        }
        draw->AddRectFilled(r.Min,{right-1,r.Min.y+1},anim::Tint(style::tabHighlight,active));
        draw->AddRectFilled({left+1,r.Max.y-1},{right-1,r.Max.y+1},ImColor(style::panelBg));
    }
    text(name,r.GetCenter(),blend(style::textStrong,style::accent,active),true,r.GetWidth()<64 ? 12 : 13,.5f);
}

void Panel::appearance() {
    auto& settings=model.settings;
    begin(@"Menu appearance");
    note(@"Accent color",true);
    NSArray *names=@[@"Orange",@"Lime",@"Teal",@"Blue",@"Lilac"];
    float cell=width/std::size(accents);
    for (int i=0;i<int(std::size(accents));++i) {
        ImRect r=rect(x+cell*i,y,cell,44);
        bool selected=i==settings.accent;
        if (hit([names[i] stringByAppendingString:@" accent"],r,nil,
                UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0))) {
            settings.accent=i;
            act(Action::Appearance);
        }
        auto id=GetItemID();
        anim::Interaction motion(id,r,IsItemHovered(),IsItemActive());
        motion.pop=anim::Get(id).Pulse(selected,.25f);
        float alpha=anim::Get(id).select.To(selected ? 1.f : 0.f);
        r.Expand({-4,-7});
        bevel(draw,r,style::controlBg,true);
        draw->AddRectFilled(r.Min+ImVec2(4,4),r.Max-ImVec2(4,4),ImColor(accents[i]));
        draw->AddRect(r.Min,r.Max,anim::Tint(style::textStrong,alpha),0,1.5f);
    }
    y+=44;
    if (check(@"Reduce motion",settings.reduceMotion)) {
        settings.reduceMotion=!settings.reduceMotion;
        act(Action::Appearance);
    }
    if (UIAccessibilityIsReduceMotionEnabled()) note(@"Reduce Motion is on in iOS.");
    end();
}

void Panel::header() {
    float top=bounds.Min.y, left=bounds.Min.x+7, right=bounds.Max.x-7;
    bool sub = tab >= Tab::Book;
    NSString *title = tab==Tab::Book ? @"Pick opening" : tab==Tab::Log ? @"Debug log" : @"Credits";
    if (sub) text(title,{left+6,top+22},style::textStrong,true,16);
    else {
        text(@"Chess",{left+6,top+22},style::titleText,true,16);
        PushFont(bold,16);
        float length = CalcTextSize("Chess ").x;
        PopFont();
        text(@"Assistant",{left+6+length,top+22},style::accent,true,16);
        ImRect badge=rect(right-120,top+1,78,41);
        bool enabled=model.settings.enabled;
        if (hit(enabled ? @"Pause assistant" : @"Enable assistant",badge)) act(Action::Power);
        auto id=GetItemID();
        anim::Interaction motion(id,badge,IsItemHovered(),IsItemActive());
        motion.pop=anim::Get(id).Pulse(enabled,.35f);
        float state=anim::Get(id).select.To(enabled ? 1.f : 0.f);
        badge.Expand({-3,-8});
        bevel(draw,badge,style::controlBg,true);
        draw->AddCircleFilled({badge.Min.x+12,top+22},3.5f,ImColor(blend(style::accent,style::toggleOn,state)));
        text(enabled ? @"Active" : @"Paused",{badge.Min.x+22,top+22},style::textStrong,false,13);
    }
    if (hit(sub ? @"Back" : @"Close",rect(right-40,top,44,43))) back();
    text(sub ? @"‹" : @"×",{right-18,top+21},style::textStrong,true,22,.5f);
    if (!sub) {
        NSArray *names = @[@"Play",@"Engine",@"Board",@"Stats",@"Tools"];
        for (int i=0;i<5;i++)
            drawTab(names[i],i,roundf(left+i*(right-left)/5),roundf(left+(i+1)*(right-left)/5));
    }
}

void Panel::resetScroll() { speed=scroll=0; }
void Panel::go(Tab to) {
    [keyboard resignFirstResponder];
    search = keyboard.text = @"";
    if (to == Tab::Book) {
        draft = [model.player.options.repertoire mutableCopy] ?: [NSMutableDictionary dictionary];
        slot = model.player.playingBlack ? 1 : 0;
        firstOpening = draft[CHOpeningKey(autoplay::book::Slot(slot))];
    } else draft = nil;
    direction = int(to)>int(tab) ? 1 : -1;
    tab = to;
    nextGameRead = nextClockRead = 0;
    resetScroll();
    changedPage = true;
    pageStart = GetTime();
}
void Panel::back() {
    if (tab == Tab::Book) go(Tab::Play);
    else if (tab >= Tab::Log) go(Tab::Tools);
    else close();
}
void Panel::close() {
    [keyboard resignFirstResponder];
    closing = true;
    speed = 0;
}
void Panel::notify(NSString *s) {
    if (s.length) { message = s; messageEnd = GetTime()+1.6; }
}
void Panel::act(Action a) {
    nextGameRead = nextClockRead = 0;
    if (model.perform) notify(model.perform(a,model.settings));
}

void Panel::render(CGRect safe) {
    auto& io = GetIO();
    float dt = io.DeltaTime;
    // Clock and opening detection inspect host views. Keep them independent
    // of the rendering frame rate and refresh immediately after edits.
    if (model.readGame && GetTime()>=nextGameRead) {
        model.readGame(model.game);
        nextGameRead = GetTime()+.25;
    }
    targets.clear();
    changedPage = false;
    const int accent=ImClamp(model.settings.accent,0,int(std::size(accents))-1);
    if (accent==0) style::ResetToDefault();
    else style::ApplyAccent(&accents[accent].x);
    bool reduced = model.settings.reduceMotion || UIAccessibilityIsReduceMotionEnabled();
    anim::reduced = reduced;
    visibility = fade.To(closing ? 0.f : 1.f,closing ? .15f : .25f,false,true);
    const float w = floorf(ImMin(520.f,float(safe.size.width)-16));
    const float h = floorf(ImMin(724.f,float(safe.size.height)-14));
    bounds = rect(roundf(CGRectGetMidX(safe)-w/2),roundf(CGRectGetMidY(safe)-h/2),w,h);
    SetNextWindowPos({0,0});
    SetNextWindowSize(io.DisplaySize);
    Begin("##ChessMotion",nullptr,ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoBackground |
          ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoScrollWithMouse |
          (closing ? ImGuiWindowFlags_NoInputs : 0));
    draw = GetWindowDrawList();
    draw->AddRectFilled({0,0},io.DisplaySize,IM_COL32(0,0,0,132));
    int panelStart = draw->VtxBuffer.Size;
    bevel(draw,bounds,style::headerBg);
    header();
    content = ImRect(bounds.Min+ImVec2(7,tab>=Tab::Book ? 44 : 85),bounds.Max-ImVec2(7,7));
    bevel(draw,content,style::panelBg);
    content.Expand(-2);
    const bool picker = tab==Tab::Book;
    if (picker) {
        x = content.Min.x+10;
        width = content.GetWidth()-20;
        y = content.Min.y+5;
        searchBar();
        content.Min.y = y+2;
        content.Max.y -= 48;
    }
    if (!scrolling) {
        if (reduced) speed=0;
        scroll = ImClamp(scroll+speed*dt,0.f,limit);
        speed *= expf(-7*dt);
        if (fabsf(speed)<3) speed=0;
    }
    float origin = content.Min.y+11-roundf(scroll);
    y = origin;
    x = content.Min.x+20;
    width = content.GetWidth()-40;
    PushClipRect(content.Min,content.Max,true);
    int pageFirst = draw->VtxBuffer.Size;
    PushID(int(tab));
    pages();
    PopID();
    PopClipRect();
    if (!changedPage) limit = ImMax(0.f,y-origin+11-content.GetHeight());
    float progress = reduced ? 1.f : anim::Ease(float((GetTime()-pageStart)/.25));
    if (progress < 1.f) {
        for (int i=pageFirst;i<draw->VtxBuffer.Size;i++) {
            auto& v=draw->VtxBuffer[i];
            v.pos.x += direction*8*(1-progress);
            v.col = (v.col&0xffffff) | (ImU32((v.col>>24)*progress)<<24);
        }
    }
    if (limit>0 && !changedPage) {
        float track = content.GetHeight();
        float len = ImMax(18.f,track*track/(track+limit));
        float t = content.Min.y+(track-len)*ImSaturate(scroll/limit);
        draw->AddRectFilled({content.Max.x-4,t},{content.Max.x-1,t+len},IM_COL32(139,139,139,165));
    }
    if (picker && tab==Tab::Book) {
        y = content.Max.y+2;
        x = content.Min.x+10;
        width = content.GetWidth()-20;
        if (button(@"Cancel",false,true,0)) back();
        if (button(@"Save",true,true,1) && tab==Tab::Book) {
            auto o = model.player.options;
            o.repertoire = draft;
            if (draft.count) o.openingMoves = 0;
            [model.player openingChanged];
            act(Action::Analysis);
            back();
            notify(@"Openings saved");
        }
    }
    if (message.length && GetTime()<messageEnd) {
        ImVec2 p(bounds.GetCenter().x,bounds.Max.y-38);
        draw->AddRectFilled({bounds.Min.x+14,p.y-18},{bounds.Max.x-14,p.y+18},IM_COL32(12,12,12,248));
        text(message,p,style::accent,true,13,.5f);
    }
    // Same 96% -> 100% geometry reveal as MenuMotion. Move clip rectangles
    // with the vertices so list rows never leak into the title or footer.
    if (visibility<1.f) {
        auto c=bounds.GetCenter();
        float scale = reduced ? 1.f : .96f+.04f*visibility;
        for (int i=0;i<draw->VtxBuffer.Size;i++) {
            auto& v=draw->VtxBuffer[i];
            if (i>=panelStart) v.pos = c+(v.pos-c)*scale;
            v.col = (v.col&0xffffff) | (ImU32((v.col>>24)*visibility)<<24);
        }
        for (auto& cmd:draw->CmdBuffer) {
            auto& r=cmd.ClipRect;
            if (r.x>0 || r.y>0)
                r = {c.x+(r.x-c.x)*scale,c.y+(r.y-c.y)*scale,c.x+(r.z-c.x)*scale,c.y+(r.w-c.y)*scale};
        }
    }
    End();
}
}
