#import "Panel.h"
using namespace ImGui;
using namespace autoplay;

namespace motion {
namespace {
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

void Panel::pages() {
    switch (tab) {
        case Tab::Play: play(); break;
        case Tab::Engine: engines(); break;
        case Tab::Board: board(); break;
        case Tab::Stats: stats(); break;
        case Tab::Tools: tools(); break;
        case Tab::Book: book(); break;
        case Tab::Log:
            begin(@"Debug log");
            if (button(@"Copy logs",false,model.log.count,0)) {
                UIPasteboard.generalPasteboard.string = [model.log componentsJoinedByString:@"\n"];
                notify(@"Logs copied");
            }
            if (button(@"Clear",false,model.log.count,1)) [model.log removeAllObjects];
            if (!model.log.count) note(@"No entries.");
            for (NSString *s in model.log.reverseObjectEnumerator) note(s);
            end();
            break;
        case Tab::Credits:
            begin(@"Chess Assistant");
            note(@"Made by @epicccccc",true);
            note(@"YouTube  @epicccccc\nDiscord  itzzace.");
            note(@"Stockfish 18 + Auto Play",true);
            note(@"Yousseif  ·  GitHub usif-x");
            note(@"iOS fork maintainer and tester: @itzzzryze",true);
            end();
            begin(@"Interface");
            note(@"MenuMotion  ·  Kingsley.dev\nDear ImGui  ·  Omar Cornut and contributors\nOpenings  ·  Lichess (CC0)");
            end();
            if (button(@"Done",true)) close();
            break;
    }
}

void Panel::play() {
    auto p = model.player;
    auto o = p.options;
    if (GetTime()>=nextClockRead) {
        status=p.status;
        clock=p.clockText;
        timing=p.timingPreview;
        nextClockRead=GetTime()+.25;
    }
    begin(@"Auto Play");
    if (check(@"Auto Play",o.enabled)) { o.enabled = !o.enabled; act(Action::Analysis); }
    note(model.settings.enabled ? status : @"Assistant paused. Enable it in Tools.");
    note(p.lastMove);
    if (p.canPlayOnce || p.canSkip || p.canTakeOver) {
        if (button(@"Play once",false,p.canPlayOnce,0)) { [p requestOnce]; close(); }
        if (button(p.inOpening ? @"Take over now" : p.skipped ? @"Resume turn" : @"Skip this turn",
                   false,p.inOpening ? p.canTakeOver : p.canSkip,1)) {
            if (p.inOpening) { [p takeOver]; act(Action::Analysis); }
            else [p toggleSkip];
            close();
        }
    }
    if (check(@"Auto new game",o.autoNewGame)) { o.autoNewGame = !o.autoNewGame; act(Action::Save); }
    if (o.autoNewGame) note(@"Queue the same time control after 3 seconds. Tap Cancel to stay.");
    end();

    begin(@"Opening repertoire");
    if (button(@"Pick opening",true)) go(Tab::Book);
    for (int i=0;i<int(book::Slot::Unknown);++i) {
        auto key = book::Slot(i);
        auto opening = CHOpening(o.repertoire,key);
        if (!opening) continue;
        NSString *side = i ? [@"Black vs " stringByAppendingString:CHOpeningKey(key)] : @"White";
        note([NSString stringWithFormat:@"%@   ·   %@",side,@(opening->name)]);
    }
    if (!o.enabled && o.repertoire.count) note(@"Enable Auto Play to use these openings.");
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
    end();
    begin(@"Timing");
    int pace = segment(@"Timing",@[@"Natural",@"Fixed"],o.pace==Pace::Fixed);
    if (pace != (o.pace==Pace::Fixed)) { o.pace = pace ? Pace::Fixed : Pace::Natural; act(Action::Analysis); }
    double delay = pace ? o.fixedDelay : o.typicalTime;
    int tick = slider(pace ? @"Move delay" : @"Typical think time",seconds(delay),stepFromSeconds(delay),0,MaxStep);
    if (tick != stepFromSeconds(delay)) {
        if (pace) o.fixedDelay = secondsFromStep(tick);
        else o.typicalTime = secondsFromStep(tick);
        act(Action::Save);
    }
    note(timing);
    if (pace) {
        if (check(@"Jitter",o.jitterEnabled)) { o.jitterEnabled = !o.jitterEnabled; act(Action::Save); }
        if (o.jitterEnabled) {
            int range = slider(@"Jitter range",[NSString stringWithFormat:@"±%.1f s",o.jitter],lround(o.jitter*10),0,20);
            if (range!=lround(o.jitter*10)) { o.jitter=range*.1; act(Action::Save); }
        }
    }
    end();
    begin(@"My clock");
    int source = segment(@"Clock",@[@"Auto",@"Below",@"Above",@"Off"],int(o.clockSide));
    if (source != int(o.clockSide)) { o.clockSide=ClockSide(source); act(Action::Save); }
    note(clock);
    if (o.clockSide!=ClockSide::Off) {
        note(@"Skip delays at or below",true);
        int selected = 0;
        for (int i=0;i<4;i++) if (HurrySeconds[i]==o.hurrySeconds) selected=i;
        int next = segment(@"Hurry",@[@"5 s",@"10 s",@"15 s",@"30 s"],selected);
        if (next != selected) { o.hurrySeconds=HurrySeconds[next]; act(Action::Save); }
        if (check(@"Require a clock",o.requireClock)) { o.requireClock=!o.requireClock; act(Action::Save); }
        if (o.requireClock) note(@"Wait for a clock reading before moving. Play once still works.");
    }
    end();
    begin(@"Move gesture");
    int input = segment(@"Gesture",@[@"Auto",@"Tap",@"Drag"],int(o.input));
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
    end();
}

void Panel::engines() {
    auto& s = model.settings;
    begin(@"Your engine");
    NSArray *engines = @[@"Stockfish 18",@"Maia"];
    int engine = segment(@"Engine",engines,s.maia);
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
    int next=slider(s.maia ? @"Strength (human-like)" : @"Strength (Elo)",@(s.elo).stringValue,index,
                    0,s.maia ? 23 : int(std::size(levels))-1);
    if (index!=next) { s.elo=s.maia ? 600+next*100 : levels[next]; act(Action::Analysis); }
    metric(@"Level",tier(s.elo));
    if (!s.maia) metric(@"Depth",@(model.game.depth).stringValue);
    note(@"For bot practice and analysis. Chess.com prohibits engine help against people.");
    end();
    begin(@"Opponent predictions");
    if (check(@"Show on opponent’s turn",s.opponent)) { s.opponent=!s.opponent; act(Action::Opponent); }
    if (s.opponent) {
        int mode=segment(@"Opponent engine",engines,s.opponentMaia);
        if (mode!=s.opponentMaia) { s.opponentMaia=mode; act(Action::Opponent); }
        note(@"Candidate moves",true);
        int n=segment(@"Predictions",@[@"1",@"2",@"3"],s.predictions-1)+1;
        if (n!=s.predictions) { s.predictions=n; act(Action::Opponent); }
    }
    end();
}

void Panel::board() {
    auto& s=model.settings;
    begin(@"Evaluation");
    bool percentMode = segment(@"Evaluation",@[@"Pawns",@"Win %"],s.percent);
    if (percentMode!=s.percent) { s.percent=percentMode; act(Action::Display); }
    if (check(@"Eval bar",s.bar)) { s.bar=!s.bar; act(Action::Display); }
    if (check(@"Eval labels",s.labels)) { s.labels=!s.labels; act(Action::Display); }
    auto opacity = [&](NSString *name,float& a,int minimum) {
        int n=slider(name,percent(a),lround(a*100),minimum,100);
        if (n!=lround(a*100)) { a=n*.01f; act(Action::Display); }
    };
    opacity(@"Eval label opacity",s.labelAlpha,0);
    end();
    begin(@"Arrows");
    note(@"Suggested moves",true);
    int count=segment(@"Arrows",@[@"1",@"2",@"3"],s.arrows-1)+1;
    if (count!=s.arrows) { s.arrows=count; act(Action::Analysis); }
    note(@"Thickness",true);
    int t=segment(@"Thickness",@[@"Fine",@"Thin",@"Medium",@"Thick"],s.thickness);
    if (t!=s.thickness) { s.thickness=t; act(Action::Display); }
    opacity(@"Arrow opacity",s.arrowAlpha,1);
    if (check(@"Arrow outline",s.outline)) { s.outline=!s.outline; act(Action::Display); }
    if (check(@"Color by evaluation",s.colors)) { s.colors=!s.colors; act(Action::Display); }
    end();
    begin(@"Floating button");
    opacity(@"Button opacity",s.buttonAlpha,0);
    note(@"Drag to move. Long press to pause or resume.");
    end();
}

void Panel::stats() {
    auto& s=model.settings;
    auto& g=model.game;
    begin(@"Game");
    metric(@"Playing",g.side<0 ? @"Waiting" : g.side ? @"Black" : @"White");
    note(g.opening,true);
    if (button(@"Game review",true)) act(Action::Review);
    if (button(@"Copy FEN",false,true,0)) act(Action::CopyFEN);
    if (button(@"Copy PGN",false,true,1)) act(Action::CopyPGN);
    end();
    begin(@"Move analysis");
    if (check(@"Move analysis",s.grades)) { s.grades=!s.grades; act(Action::Quality); }
    if (s.grades && g.count) {
        metric(@"Accuracy",[NSString stringWithFormat:@"%.0f%%  ·  %d moves",g.accuracy,g.count]);
        note(g.lastGrade);
        for (int i=0;i<Q_COUNT;i++)
            metric(qName(i),[NSString stringWithFormat:@"%d   (%.0f%%)",g.totals[i],100.*g.totals[i]/g.count],i);
    } else note(s.grades ? @"Play a move to see your accuracy and grades." : @"Turn on move analysis to grade your moves.");
    end();
}

void Panel::tools() {
    auto& s=model.settings;
    begin(@"Assistant");
    if (button(s.enabled ? @"Pause assistant" : @"Enable assistant",true)) act(Action::Power);
    if (button(@"Preferred settings")) act(Action::Preset);
    note(@"Applies the Maia preset, disables Auto Play and resets move grades.");
    end();
    begin(@"Game tools");
    if (button(@"Game review")) act(Action::Review);
    if (button(@"Copy FEN",false,true,0)) act(Action::CopyFEN);
    if (button(@"Copy PGN",false,true,1)) act(Action::CopyPGN);
    end();
    appearance();
    begin(@"About");
    if (button(@"Debug log",false,true,0)) go(Tab::Log);
    if (button(@"Credits",false,true,1)) go(Tab::Credits);
    end();
}

void Panel::searchBar() {
    int side = segment(@"Playing as",@[@"White",@"Black"],slot!=0);
    int next = side ? ImMax(1,slot) : 0;
    if (side) next = 1+segment(@"Against",@[@"e4",@"d4",@"c4",@"Nf3"],next-1);
    if (next!=slot) {
        slot = next;
        firstOpening = draft[CHOpeningKey(book::Slot(slot))];
        search = keyboard.text = @"";
        resetScroll();
    }
    ImRect r(x,y+3,x+width,y+41);
    if (hit(@"Search openings",r,search,UIAccessibilityTraitSearchField)) {
        if (search.length && GetIO().MousePos.x>r.Max.x-40) {
            search = keyboard.text = @"";
            resetScroll();
        } else [keyboard becomeFirstResponder];
    }
    draw->AddRectFilled(r.Min,r.Max,ImColor(style::controlBg));
    draw->AddRect(r.Min,r.Max,ImColor(keyboard.isFirstResponder ? style::accent : style::stroke));
    PushClipRect(r.Min,r.Max-ImVec2(35,0),true);
    PushFont(body,14);
    float length = CalcTextSize(search.UTF8String).x;
    float start = x+10-ImMax(0.f,length-width+51);
    text(search.length ? search : @"Search by name or moves",{start,y+22},style::text);
    if (keyboard.isFirstResponder && (anim::reduced || fmod(GetTime(),1.)<.6))
        draw->AddRectFilled({start+length,y+13},{start+length+1.5f,y+31},ImColor(style::accent));
    PopFont();
    PopClipRect();
    if (search.length) text(@"×",{r.Max.x-17,y+21},style::textStrong,true,18,.5);
    y+=46;
}

void Panel::book() {
    auto category = book::Slot(slot);
    NSString *key = CHOpeningKey(category);
    NSString *selected = draft[key] ?: @"";
    if (!search.length)
        note(model.player.options.openingMoves ? @"Saving an opening turns off Play my opening." :
             @"Your engine takes over when the line ends.");
    NSString *query = [search stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    int count=0;
    auto row = [&](const book::Opening *item) {
        NSString *value=item ? @(item->id) : @"";
        NSString *name=item ? @(item->name) : @"Engine choice";
        BOOL active=[selected isEqual:value];
        NSString *line=item ? @(item->line) : @"Use the engine from move one";
        if (!active && item) {
            NSArray *moves=[line componentsSeparatedByString:@" "];
            int length=[line hasPrefix:@"1.e4 c5"] ? 10 : 6;
            line=[[moves subarrayWithRange:NSMakeRange(0,MIN(NSUInteger(length),moves.count))] componentsJoinedByString:@" "];
        }
        PushFont(body,13);
        float h=CalcTextSize(line.UTF8String,nullptr,false,width-34).y;
        PopFont();
        ImRect r(x-8,y,x+width+8,y+42+h);
        if (hit(name,r,line,UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0))) {
            if (item) draft[key]=value;
            else [draft removeObjectForKey:key];
            [keyboard resignFirstResponder];
        }
        if (IsItemVisible()) {
            auto id=GetItemID();
            anim::Interaction motion(id,r,IsItemHovered(),IsItemActive());
            draw->AddRectFilled(r.Min,r.Max,ImColor(count%2 ? style::listRowOdd : style::listRowEven));
            text(name,{x,y+16},active ? style::accent : style::textStrong,true,width<285 ? 12 : 14);
            anim::Check(id,active,{x+width-19,y+8},18);
            draw->AddText(body,13,{x,y+29},ImColor(style::text),line.UTF8String,nullptr,width-34);
        }
        y=r.Max.y+1;
        ++count;
    };
    // Keep the list still when the user expands a line. Pin the saved
    // choice only on entering a slot, so a tap never reorders the rows.
    if (!query.length) {
        row(nullptr);
        if (firstOpening.length)
            if (auto favorite=book::find(category,firstOpening.UTF8String)) row(favorite);
    }
    for (const auto& item : book::catalog) {
        if (item.slot!=category) continue;
        if (!query.length && [firstOpening isEqual:@(item.id)]) continue;
        if (query.length) {
            NSString *line=@(item.line);
            NSString *moves=[line stringByReplacingOccurrencesOfString:@"[0-9]+\\." withString:@""
                options:NSRegularExpressionSearch range:NSMakeRange(0,line.length)];
            NSString *s=[NSString stringWithFormat:@"%@ %@ %@ %@ %@",@(item.name),@(item.aliases),@(item.id),line,moves];
            if (![s localizedStandardContainsString:query]) continue;
        }
        row(&item);
    }
    if (!count) note(@"No matches. Try another opening or side.");
}
}
