#import "Panel.h"
#import "CapturePrivacy.h"
#include "gui/framework/badge/badge.hpp"
#include "gui/framework/button/button.hpp"
#include "gui/framework/checkbox/checkbox.hpp"
#include "gui/framework/colorswatch/colorswatch.hpp"
#include "gui/framework/combo/combo.hpp"
#include "gui/framework/groupbox/groupbox.hpp"
#include "gui/framework/layout/layout.hpp"
#include "gui/framework/list/list.hpp"
#include "gui/framework/search/search.hpp"
#include "gui/framework/slider/slider.hpp"
#include "gui/framework/tab/tab.hpp"

using namespace ImGui;
using namespace autoplay;

namespace fonts {
ImFont *body = nullptr;
ImFont *bold = nullptr;
}
namespace motion {
namespace {
Panel *collecting = nullptr;
void record(const char *label, ImRect r, gui::Role role, const char *value) {
    auto& p=*collecting;
    UIAccessibilityTraits traits=UIAccessibilityTraitButton;
    if (!strcmp(label,"-")) label="Decrease delay";
    if (!strcmp(label,"+")) label="Increase delay";
    if (role==gui::Slider) traits=UIAccessibilityTraitAdjustable;
    if (role==gui::Search) traits=UIAccessibilityTraitSearchField;
    if (role==gui::Selected) traits|=UIAccessibilityTraitSelected;
    if (GImGui->CurrentItemFlags & ImGuiItemFlags_Disabled) traits|=UIAccessibilityTraitNotEnabled;
    CGRect frame=CGRectMake(r.Min.x*p.zoom,r.Min.y*p.zoom,r.GetWidth()*p.zoom,r.GetHeight()*p.zoom);
    p.targets.push_back({@(label),value ? @(value):nil,frame,traits});
}
void note(NSString *text, bool strong=false) {
    if (!text.length) return;
    PushStyleColor(ImGuiCol_Text,strong ? style::textStrong : style::text);
    TextWrapped("%s",text.UTF8String);
    PopStyleColor();
}
void metric(NSString *label, NSString *value) {
    TextUnformatted(label.UTF8String);
    SameLine(GetCursorPosX()+GetContentRegionAvail().x-CalcTextSize(value.UTF8String).x);
    TextColored(style::accent,"%s",value.UTF8String);
}
bool button(NSString *label, bool enabled=true, int column=-1) {
    if (column==1 && !ksd::IsRowFiltered()) SameLine();
    float width=GetContentRegionAvail().x;
    if (column==0) width=(width-GetStyle().ItemSpacing.x)*.5f;
    BeginDisabled(!enabled);
    bool pressed=ksd::Button(label.UTF8String,{width,style::Scaled(16+style::rowExtra)});
    EndDisabled();
    return pressed;
}
bool check(NSString *title,bool on) { return ksd::Checkbox(title.UTF8String,&on); }
int combo(NSString *title,NSArray<NSString *> *labels,int current) {
    std::vector<const char *> items;
    for (NSString *label in labels) items.push_back(label.UTF8String);
    ksd::Combo(title.UTF8String,&current,items.data(),int(items.size()));
    return current;
}
NSString *percent(float v) { return [NSString stringWithFormat:@"%.0f%%",v*100]; }
NSString *seconds(double v) {
    if (!v) return @"No delay";
    return [NSString stringWithFormat:v==floor(v) ? @"%.0f s" : @"%.1f s",v];
}
NSString *tier(int elo) {
    const int thresholds[] = {600,800,1000,1200,1400,1600,1800,2000,2200,2400,2800,3200,3500};
    NSArray *names = @[@"Novice",@"Beginner",@"Casual",@"Improving",@"Intermediate",@"Club",
        @"Strong Club",@"Expert",@"Candidate Master",@"Master",@"IM / GM",@"Super-GM",@"Engine",@"Maximum"];
    return names[std::upper_bound(std::begin(thresholds),std::end(thresholds),elo)-thresholds];
}
}

int Panel::slider(NSString *title,NSString *value,int current,int low,int high) {
    float fraction=float(current-low)/(high-low);
    if (ksd::SliderRow(title.UTF8String,value.UTF8String,&fraction))
        return low+int(lround(fraction*(high-low)));
    if (adjustment && [title isEqual:adjustLabel]) {
        int next=ImClamp(current+adjustment,low,high);
        adjustment=0;
        return next;
    }
    return current;
}

void Panel::notify(NSString *s) {
    if (s.length) { message=s; messageEnd=GetTime()+1.6; }
}
void Panel::act(Action a) {
    nextRead=0;
    if (model.perform) notify(model.perform(a,model.settings));
}
void Panel::render(CGRect safe) {
    auto& s=model.settings;
    if (GetTime()>=nextRead) {
        if (model.readGame) model.readGame(model.game);
        status=model.player.status;
        clock=model.player.clockText;
        timing=model.player.timingPreview;
        nextRead=GetTime()+.25;
    }
    gui::viewport=ImRect(CGRectGetMinX(safe)/zoom,CGRectGetMinY(safe)/zoom,
                         CGRectGetMaxX(safe)/zoom,CGRectGetMaxY(safe)/zoom);
    anim::reduced=s.reduceMotion || UIAccessibilityIsReduceMotionEnabled();
    style::scale=1.f;
    ksd::searchEnabled=s.search;
    targets.clear();
    collecting=this;
    gui::onItem=record;
    gui::Render([](void *p,int tab){static_cast<Panel*>(p)->pages(tab);},this);
    collecting=nullptr;
    gui::onItem=nullptr;
    if (gui::open && GetTime()<messageEnd) {
        PushFont(fonts::body,style::Scaled(style::textSize));
        auto dl=GetForegroundDrawList();
        auto size=CalcTextSize(message.UTF8String);
        auto pos=ImVec2(gui::windowRect.GetCenter().x-size.x*.5f,gui::windowRect.Max.y-size.y-12);
        dl->AddRectFilled(pos-ImVec2(6,4),pos+size+ImVec2(6,4),ImColor(style::headerBg));
        dl->AddText(pos,ImColor(style::accent),message.UTF8String);
        PopFont();
    }
}

void Panel::pages(int tab) {
    switch (tab) {
        case gui::Play: play(); break;
        case gui::Engines: engines(); break;
        case gui::Openings: book(); break;
        case gui::Visuals: board(); break;
        case gui::Analysis: stats(); break;
        case gui::Config: tools(); break;
    }
}

void Panel::play() {
    auto p = model.player;
    auto o = p.options;
    ksd::BeginColumn(.5f);
    ksd::BeginColumnBox("Auto Play",0.54f);
    if (check(@"Enable Auto Play",o.enabled)) { o.enabled = !o.enabled; act(Action::Analysis); }
    ksd::StatusBadge(o.enabled);
    note(model.settings.enabled ? status : @"Assistant paused. Enable it in Config.");
    note(p.lastMove);
    if (p.canPlayOnce || p.canSkip || p.canTakeOver) {
        if (button(@"Play once",p.canPlayOnce,0)) { [p requestOnce]; gui::open=false; }
        if (button(p.inOpening ? @"Take over now" : p.skipped ? @"Resume turn" : @"Skip this turn",
                   p.inOpening ? p.canTakeOver : p.canSkip,1)) {
            if (p.inOpening) { [p takeOver]; act(Action::Analysis); }
            else [p toggleSkip];
            gui::open=false;
        }
    }
    if (check(@"Auto new game",o.autoNewGame)) { o.autoNewGame = !o.autoNewGame; act(Action::Save); }
    if (o.autoNewGame) note(@"Queue the same time control after 3 seconds. Tap Cancel to stay.");
    ksd::EndGroupBox();

    ksd::BeginColumnBox("Opening repertoire");
    if (button(@"Pick opening")) gui::GoTo(gui::Openings);
    if (o.repertoire.count) {
        note(o.repertoire.count == 1 ? @"1 line selected" :
             [NSString stringWithFormat:@"%lu lines selected",(unsigned long)o.repertoire.count]);
        if (check(@"Adapt to sidelines",o.adaptOpenings)) {
            o.adaptOpenings = !o.adaptOpenings;
            act(Action::Analysis);
        }
    }
    if (check(@"Play my opening",o.openingMoves>0)) {
        o.openingMoves = o.openingMoves ? 0 : o.preferredOpening;
        [p openingChanged];
        act(Action::Analysis);
    }
    if (o.openingMoves) {
        if (o.repertoire.count) note(@"Your manual moves come first.");
        int n = slider(@"Moves to play yourself",@(o.openingMoves).stringValue,int(o.openingMoves),1,40);
        if (n != o.openingMoves) {
            o.openingMoves = o.preferredOpening = n;
            [p openingChanged]; act(Action::Analysis);
        }
        if (check(@"Hide opening hints",o.hideOpeningHints)) {
            o.hideOpeningHints = !o.hideOpeningHints; act(Action::Analysis);
        }
    }
    ksd::EndGroupBox();
    ksd::EndColumn();
    ksd::BeginColumn();
    ksd::BeginColumnBox("Timing",0.54f);
    int pace = combo(@"Timing",@[@"Natural",@"Fixed"],o.pace==Pace::Fixed);
    if (pace != (o.pace==Pace::Fixed)) { o.pace = pace ? Pace::Fixed : Pace::Natural; act(Action::Analysis); }
    double delay = pace ? o.fixedDelay : o.typicalTime;
    int tick = slider(pace ? @"Move delay" : @"Typical think time",seconds(delay),stepFromSeconds(delay),0,MaxStep);
    if (!ksd::IsRowFiltered()) {
        if (button(@"-",tick>0,0)) --tick;
        if (button(@"+",tick<MaxStep,1)) ++tick;
    }
    if (tick != stepFromSeconds(delay)) {
        if (pace) o.fixedDelay = secondsFromStep(tick);
        else o.typicalTime = secondsFromStep(tick);
        act(Action::Save);
    }
    note(timing);
    if (!pace) {
        if (check(@"Safe premoves",o.safePremoves)) { o.safePremoves=!o.safePremoves; act(Action::Analysis); }
        if (o.safePremoves) note(@"Enable premoves in Chess.com. Sent means a gesture was sent. Red squares confirm the queue. Plan stays local.");
    }
    if (pace) {
        if (check(@"Jitter",o.jitterEnabled)) { o.jitterEnabled = !o.jitterEnabled; act(Action::Save); }
        if (o.jitterEnabled) {
            int range = slider(@"Jitter range",[NSString stringWithFormat:@"±%.1f s",o.jitter],lround(o.jitter*10),0,20);
            if (range!=lround(o.jitter*10)) { o.jitter=range*.1; act(Action::Save); }
        }
    }
    ksd::EndGroupBox();
    ksd::BeginColumnBox("My clock");
    int source = combo(@"Clock",@[@"Auto",@"Below",@"Above",@"Off"],int(o.clockSide));
    if (source != int(o.clockSide)) { o.clockSide=ClockSide(source); act(Action::Save); }
    note(clock);
    if (o.clockSide!=ClockSide::Off) {
        int selected = 0;
        for (int i=0;i<4;i++) if (HurrySeconds[i]==o.hurrySeconds) selected=i;
        int next = combo(@"Skip delays at or below",@[@"5 s",@"10 s",@"15 s",@"30 s"],selected);
        if (next != selected) { o.hurrySeconds=HurrySeconds[next]; act(Action::Save); }
        if (check(@"Require a clock",o.requireClock)) { o.requireClock=!o.requireClock; act(Action::Save); }
        if (o.requireClock) note(@"Wait for a clock reading before moving. Play once still works.");
    }
    ksd::EndGroupBox();
    ksd::EndColumn();
}

void Panel::gestures() {
    auto p=model.player;
    auto o=p.options;
    ksd::BeginColumnBox("Move gesture");
    int input = combo(@"Gesture",@[@"Auto",@"Tap",@"Drag"],int(o.input));
    if (input!=int(o.input)) { o.input=Input(input); act(Action::Save); }
    if (!input) note(p.prefersDrag ? @"Using drag for this game." : @"Retry with a drag if tapping fails.");
    if (check(@"Forced moves only",o.forcedOnly)) { o.forcedOnly=!o.forcedOnly; act(Action::Save); }
    if (o.forcedOnly) note(@"Positions with multiple legal moves stay yours.");
    if (check(@"Countdown ring",o.showCountdown)) { o.showCountdown=!o.showCountdown; act(Action::Save); }
    if (check(@"Second choice",o.alternateEnabled)) { o.alternateEnabled=!o.alternateEnabled; act(Action::Analysis); }
    if (o.alternateEnabled) {
        int n = slider(@"Chance",percent(o.alternatePercent*.01),int(o.alternatePercent),0,50);
        if (n!=o.alternatePercent) { o.alternatePercent=n; act(Action::Save); }
        note(@"Only applies outside the opening book.");
    }
    ksd::EndGroupBox();
}

void Panel::engines() {
    auto& s = model.settings;
    ksd::BeginColumn(.5f);
    ksd::BeginColumnBox("Your engine");
    NSArray *engines = @[@"Stockfish 18",@"Maia"];
    int engine = combo(@"Engine",engines,s.maia);
    if (s.maia!=engine) {
        s.maia=engine;
        s.elo = s.maia ? ImClamp(s.elo,600,2900) : ImClamp(s.elo,400,3500);
        act(Action::Analysis);
    }
    const int levels[] = {400,600,800,1000,1200,1400,1600,1800,2000,2200,2400,2800,3200,3500};
    int index=0;
    for (int i=1;i<int(std::size(levels));i++)
        if (abs(levels[i]-s.elo)<abs(levels[index]-s.elo)) index=i;
    if (s.maia) index = ImClamp((s.elo-550)/100,0,23);
    int next=slider(s.maia ? @"Maia strength" : @"Strength (Elo)",@(s.elo).stringValue,index,
                    0,s.maia ? 23 : int(std::size(levels))-1);
    if (index!=next) { s.elo=s.maia ? 600+next*100 : levels[next]; act(Action::Analysis); }
    metric(@"Level",tier(s.elo));
    if (!s.maia) metric(@"Depth",@(model.game.depth).stringValue);
    note(@"For bot practice and analysis. Chess.com prohibits engine help against people.");
    ksd::EndGroupBox();
    ksd::EndColumn();
    ksd::BeginColumn();
    ksd::BeginColumnBox("Opponent predictions",0.43f);
    if (ksd::Checkbox("Show on opponent’s turn",&s.opponent)) act(Action::Opponent);
    ksd::StatusBadge(s.opponent);
    if (s.opponent) {
        int mode=combo(@"Opponent engine",engines,s.opponentMaia);
        if (mode!=s.opponentMaia) { s.opponentMaia=mode; act(Action::Opponent); }

        int n=combo(@"Predictions",@[@"1",@"2",@"3"],s.predictions-1)+1;
        if (n!=s.predictions) { s.predictions=n; act(Action::Opponent); }
    }
    ksd::EndGroupBox();
    gestures();
    ksd::EndColumn();
}

void Panel::board() {
    auto& s=model.settings;
    auto& o=s.opacity;
    auto opacity = [&](NSString *name,float& a) {
        int n=slider(name,percent(a),lround(a*100),0,100);
        if (n!=lround(a*100)) { a=n*.01f; act(Action::Display); }
    };
    ksd::BeginColumn(.5f);
    ksd::BeginColumnBox("Visibility",.43f);
    if (check(@"Hide overlays",o.hidden)) { o.hidden=!o.hidden; act(Action::Display); }
    opacity(@"Master opacity",o.master);
    if (button(@"Reset opacity")) { o=OverlayOpacity{}; act(Action::Display); }
    if (check(@"Capture privacy",s.capturePrivacy)) {
        s.capturePrivacy=!s.capturePrivacy;
        act(Action::Display);
    }
    if (s.capturePrivacy && CHCaptureUnavailable())
        note(@"Unavailable for some overlays. Use Hide overlays before sharing.",true);
    else if (s.capturePrivacy)
        note(@"Test before sharing. Hold the floating button for 3s to turn off.");
    else
        note(@"Experimental capture protection for assistant overlays.");
    note(@"At zero the button still works. Auto Play and the queue keep running.");
    ksd::EndGroupBox();
    ksd::BeginColumnBox("Board");
    bool percentMode = combo(@"Evaluation",@[@"Pawns",@"Win %"],s.percent);
    if (percentMode!=s.percent) { s.percent=percentMode; act(Action::Display); }
    if (check(@"Eval bar",s.bar)) { s.bar=!s.bar; act(Action::Display); }
    if (s.bar) note(@"Stockfish 18 · Both turns · White perspective");
    opacity(@"Eval bar opacity",o.bar);
    opacity(@"Move grades",o.grade);
    if (check(@"Eval labels",s.labels)) { s.labels=!s.labels; act(Action::Display); }
    opacity(@"Eval label opacity",o.labels);
    opacity(@"Opponent labels",o.opponentLabels);
    ksd::EndGroupBox();
    ksd::EndColumn();
    ksd::BeginColumn();
    ksd::BeginColumnBox("Arrows",.45f);
    int count=combo(@"Arrows",@[@"1",@"2",@"3"],s.arrows-1)+1;
    if (count!=s.arrows) { s.arrows=count; act(Action::Analysis); }
    int t=combo(@"Thickness",@[@"Fine",@"Thin",@"Medium",@"Thick"],s.thickness);
    if (t!=s.thickness) { s.thickness=t; act(Action::Display); }
    opacity(@"Arrow opacity",o.arrows);
    opacity(@"Opponent arrows",o.opponentArrows);
    if (check(@"Arrow outline",s.outline)) { s.outline=!s.outline; act(Action::Display); }
    if (check(@"Color by evaluation",s.colors)) { s.colors=!s.colors; act(Action::Display); }
    ksd::EndGroupBox();
    ksd::BeginColumnBox("Button and alerts");
    opacity(@"Button opacity",o.button);
    opacity(@"Game result",o.result);
    opacity(@"Premove indicator",o.premove);
    opacity(@"Move timer ring",o.ring);
    opacity(@"New game banner",o.queue);
    opacity(@"Notices",o.notices);
    note(@"Tap the game screen during the countdown to cancel the queue.");
    ksd::EndGroupBox();
    ksd::EndColumn();
}

void Panel::stats() {
    auto& s=model.settings;
    auto& g=model.game;
    ksd::BeginColumn(.5f);
    ksd::BeginColumnBox("Game");
    metric(@"Playing",g.side<0 ? @"Waiting" : g.side ? @"Black" : @"White");
    note(g.opening,true);
    if (button(@"Game review")) act(Action::Review);
    if (button(@"Copy FEN",true,0)) act(Action::CopyFEN);
    if (button(@"Copy PGN",true,1)) act(Action::CopyPGN);
    if (s.grades) {
        auto options = model.player.options;
        int rating = int(options.reviewRating);
        int index = rating ? (rating - 550) / 50 : 0;
        NSString *value = rating ? @(rating).stringValue : [NSString stringWithFormat:@"Auto (%d)",s.elo];
        int next = slider(@"Review rating", value, index, 0, 47);
        if (next != index) { options.reviewRating = next ? 550 + next * 50 : 0; act(Action::Save); }
        note(@"Applies to future grades for both sides. Auto uses the engine rating.");
    }
    ksd::EndGroupBox();
    ksd::EndColumn();
    ksd::BeginColumn();
    ksd::BeginColumnBox("Move analysis");
    if (ksd::Checkbox("Move analysis",&s.grades)) act(Action::Quality);
    ksd::StatusBadge(s.grades);
    if (s.grades && g.count) {
        metric(@"Accuracy",[NSString stringWithFormat:@"%.0f%%  ·  %d moves",g.accuracy,g.count]);
        note(g.lastGrade);
        for (int i=0;i<Q_COUNT;i++) {
            if (i<int(badges.count)) {
                float size=style::Scaled(13);
                Image((ImTextureID)(__bridge void*)badges[i],ImVec2(size,size));
                SameLine();
            }
            metric(qName(i),[NSString stringWithFormat:@"%d   (%.0f%%)",g.totals[i],100.*g.totals[i]/g.count]);
        }
    } else note(s.grades ? @"Play a move to see your accuracy and grades." : @"Turn on move analysis to grade your moves.");
    ksd::EndGroupBox();
    ksd::EndColumn();
}

void Panel::tools() {
    auto& s=model.settings;
    ksd::BeginColumn(.39f);
    ksd::BeginColumnBox("Interface",.5f);
    static const char *sizes[]={"75%","100%","125%","150%","175%","200%"};
    if (ksd::Combo("Menu scale",&s.scale,sizes,IM_ARRAYSIZE(sizes))) {
        act(Action::Appearance);
    }
    if (ksd::MatchesSearch("Accent color")) {
        TextUnformatted("Accent color");
        if (ksd::ColorSwatch("##configAccent",s.accent)) {
            style::ApplyAccent(s.accent);
            act(Action::Appearance);
        }
    }
    if (ksd::Checkbox("Enable search",&s.search)) act(Action::Appearance);
    if (ksd::Checkbox("Reduce motion",&s.reduceMotion)) act(Action::Appearance);
    if (button(@"Reset appearance")) {
        auto defaults=Settings{};
        s.scale=defaults.scale;
        s.layout[0]=s.layout[1]=CGRectZero;
        s.search=s.reduceMotion=false;
        std::copy_n(defaults.accent,4,s.accent);
        style::ResetToDefault();
        act(Action::Appearance);
    }
    ksd::EndGroupBox();
    ksd::BeginColumnBox("Assistant");
    bool pending=draft && ![draft isEqual:model.player.options.repertoire ?: @{}];
    if (button(@"Save global config")) {
        if (pending)
            notify(@"Save or cancel opening edits first");
        else act(Action::SaveGlobal);
    }
    if (button(@"Load global config")) {
        if (pending)
            notify(@"Save or cancel opening edits first");
        else {
            act(Action::RestoreGlobal);
            draft=nil;
            style::ResetToDefault();
            style::ApplyAccent(s.accent);
            ksd::ClearSearch();
        }
    }
    Spacing();
    if (button(s.enabled ? @"Pause assistant" : @"Enable assistant")) act(Action::Power);
    if (button(@"Preferred settings")) act(Action::Preset);
    note(@"The Maia preset disables Auto Play and resets move grades.");
    ksd::EndGroupBox();
    ksd::EndColumn();
    ksd::BeginColumn();
    ksd::BeginColumnBox("About");
    if (ksd::TopTab("Credits",!showLog)) showLog=false;
    SameLine(0,0);
    if (ksd::TopTab("Debug log",showLog)) showLog=true;
    Spacing();
    if (showLog) {
        if (button(@"Copy logs",model.log.count,0)) {
            UIPasteboard.generalPasteboard.string=[model.log componentsJoinedByString:@"\n"];
            notify(@"Logs copied");
        }
        if (button(@"Clear",model.log.count,1)) [model.log removeAllObjects];
        if (BeginChild("##log")) {
            if (!model.log.count) note(@"No entries.");
            for (NSString *line in model.log.reverseObjectEnumerator) note(line);
        }
        EndChild();
    } else {
        note(@"Chess Assistant",true);
        note(@"Made by @epicccccc\nYouTube  @epicccccc\nDiscord  itzzace.");
        Spacing();
        note(@"Stockfish 18 + Auto Play",true);
        note(@"Yousseif  ·  GitHub usif-x");
        note(@"iOS fork maintainer and tester: @itzzzryze");
        Spacing();
        note(@"Interface",true);
        note(@"MenuMotion  ·  Kingsley.dev\nDear ImGui  ·  Omar Cornut and contributors\nOpenings  ·  Lichess (CC0)");
        Spacing();
        if (button(@"Done")) gui::open=false;
    }
    ksd::EndGroupBox();
    ksd::EndColumn();
}

void Panel::book() {
    auto o=model.player.options;
    if (!draft) {
        draft=[o.repertoire mutableCopy] ?: [NSMutableDictionary dictionary];
        slot=model.player.playingBlack ? 1 : 0;
        query[0]=0;
        resetList=true;
    }
    ksd::BeginColumn(.52f);
    ksd::BeginColumnBox("Pick opening");
    int next=slot;
    for (int i=0;i<int(book::Slot::Unknown);++i) {
        if (i) SameLine(0,0);
        NSString *name=CHOpeningKey(book::Slot(i));
        if (i) name=[@"vs " stringByAppendingString:name];
        if (ksd::TopTab(name.UTF8String,i==slot,4)) next=i;
    }
    if (next!=slot) {
        slot=next;
        query[0]=0;
        resetList=true;
    }
    PushStyleColor(ImGuiCol_FrameBg,style::controlBg);
    PushStyleVar(ImGuiStyleVar_FramePadding,ImVec2(style::Scaled(4),style::Scaled(3)));
    SetNextItemWidth(GetContentRegionAvail().x);
    if (InputTextWithHint("##opening","Search by name or moves",query,sizeof(query))) resetList=true;
    gui::Record("Search openings",ImRect(GetItemRectMin(),GetItemRectMax()),gui::Search,query);
    anim::Field();
    PopStyleVar();
    PopStyleColor();
    auto category=book::Slot(slot);
    NSString *key=CHOpeningKey(category);
    if (resetList) {
        matches.clear();
        NSString *filter=[@(query) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        showDefault=!filter.length;
        for (const auto& item:book::catalog) {
            if (item.slot!=category) continue;
            if (filter.length) {
                NSString *line=@(item.line);
                NSString *moves=[line stringByReplacingOccurrencesOfString:@"[0-9]+\\." withString:@""
                    options:NSRegularExpressionSearch range:NSMakeRange(0,line.length)];
                NSString *haystack=[NSString stringWithFormat:@"%@ %@ %@ %@ %@",@(item.name),@(item.aliases),@(item.id),line,moves];
                if (![haystack localizedStandardContainsString:filter]) continue;
            }
            matches.push_back(&item);
        }
    }
    if (ksd::BeginList("##lines")) {
        if (resetList) { SetScrollY(0.f); resetList=false; }
        if (showDefault && ksd::ListRowText("Engine choice",!draft[key])) [draft removeObjectForKey:key];
        for (auto item:matches) {
            if (ksd::ListRowText(item->name,[draft[key] isEqual:@(item->id)])) draft[key]=@(item->id);
        }
        if (matches.empty()) note(@"No matches");
    }
    ksd::EndList();
    ksd::EndGroupBox();
    ksd::EndColumn();
    ksd::BeginColumn();
    ksd::BeginColumnBox("Selected line",.46f);
    if (auto opening=CHOpening(draft,category)) {
        note(@(opening->name),true);
        note(@(opening->line));
    } else {
        note(@"Engine choice",true);
        note(@"Use the engine from move one.");
    }
    ksd::EndGroupBox();
    ksd::BeginColumnBox("Repertoire");
    for (int i=0;i<int(book::Slot::Unknown);++i) {
        auto side=book::Slot(i);
        auto opening=CHOpening(draft,side);
        NSString *label=i ? [@"Black vs " stringByAppendingString:CHOpeningKey(side)] : @"White";
        note([NSString stringWithFormat:@"%@   %@",label,opening ? @(opening->name) : @"Engine choice"],i==slot);
    }
    Spacing();
    note(o.openingMoves && draft.count ? @"Saving turns off Play my opening." :
         o.adaptOpenings ? @"Stockfish checks off-book setups locally." : @"The engine takes over when a line ends.");
    if (button(@"Save",true,0)) {
        o.repertoire=[draft copy];
        if (draft.count) o.openingMoves=0;
        [model.player openingChanged];
        act(Action::Analysis);
        draft=nil;
        gui::GoTo(gui::Play);
        notify(@"Openings saved");
    }
    if (button(@"Cancel",true,1)) { draft=nil; gui::GoTo(gui::Play); }
    ksd::EndGroupBox();
    ksd::EndColumn();
}
}
