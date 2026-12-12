#import "Panel.h"
#import "OpeningPicker.h"

using namespace autoplay;

namespace {
UIColor *accent() { return [UIColor colorWithRed:0.49 green:0.66 blue:0.32 alpha:1.0]; }
UIColor *highlight() { return [UIColor colorWithRed:0.68 green:0.85 blue:0.48 alpha:1]; }
UIColor *secondary() { return [UIColor colorWithWhite:1 alpha:0.67]; }

UILabel *label(NSString *text, BOOL detail = NO) {
    auto l = [UILabel new];
    l.text = text;
    l.numberOfLines = 0;
    l.textColor = detail ? secondary() : UIColor.whiteColor;
    l.font = [UIFont systemFontOfSize:detail ? 13 : 15 weight:detail ? UIFontWeightRegular : UIFontWeightMedium];
    return l;
}

UILabel *valueLabel() {
    auto l = label(@"");
    l.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold];
    l.textColor = highlight();
    return l;
}

UIStackView *row(UIView *title, UIView *control) {
    auto line = [[UIStackView alloc] initWithArrangedSubviews:@[title, control]];
    line.alignment = UIStackViewAlignmentCenter;
    line.spacing = 10;
    [title setContentHuggingPriority:249 forAxis:UILayoutConstraintAxisHorizontal];
    [control setContentHuggingPriority:999 forAxis:UILayoutConstraintAxisHorizontal];
    [control setContentCompressionResistancePriority:999 forAxis:UILayoutConstraintAxisHorizontal];
    return line;
}

UIView *divider() {
    auto line = [UIView new];
    line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    [line.heightAnchor constraintEqualToConstant:1].active = YES;
    return line;
}

NSString *secondsText(double seconds) {
    if (seconds == 0) return @"No delay";
    if (seconds == floor(seconds)) return [NSString stringWithFormat:@"%.0f s", seconds];
    return [NSString stringWithFormat:@"%.1f s", seconds];
}
} // namespace

@implementation CHAutoPlayPanel {
    CHAutoPlayer *_player;
    CHAutoOptions *_o;
    void (^_dismiss)(void);
    NSTimer *_timer;
    BOOL _advanced;
    UIButton *_once, *_turn;
    UIStackView *_actions;
    UISlider *_delaySlider;
    UIStepper *_delayStep;
    UILabel *_state, *_clock, *_last, *_delayValue, *_preview, *_opening, *_jitterValue, *_percent;
}

- (instancetype)initWithPlayer:(CHAutoPlayer *)player dismiss:(void (^)(void))dismiss {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.axis = UILayoutConstraintAxisVertical;
        self.spacing = 11;
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _player = player;
        _dismiss = [dismiss copy];
        _o = player.options;
        [self buildControls];
    }
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_timer invalidate];
    _timer = nil;
    if (!self.window) return;
    __weak CHAutoPlayPanel *panel = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer * __unused timer) {
        [panel refresh];
    }];
}

- (void)dealloc { [_timer invalidate]; }

- (UISwitch *)toggle:(NSString *)title on:(BOOL)on action:(SEL)action {
    auto s = [UISwitch new];
    s.accessibilityLabel = title;
    s.onTintColor = accent();
    s.on = on;
    [s addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return s;
}

- (void)addToggle:(NSString *)title on:(BOOL)on action:(SEL)action {
    [self addArrangedSubview:row(label(title), [self toggle:title on:on action:action])];
}

- (void)segments:(NSArray<NSString *> *)names selected:(int)selected label:(NSString *)name action:(SEL)action {
    auto s = [[UISegmentedControl alloc] initWithItems:names];
    s.accessibilityLabel = name;
    s.selectedSegmentIndex = selected;
    s.selectedSegmentTintColor = accent();
    s.backgroundColor = [UIColor colorWithWhite:1 alpha:0.09];
    [s setTitleTextAttributes:@{NSForegroundColorAttributeName:[UIColor colorWithWhite:.06 alpha:1],
        NSFontAttributeName:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]} forState:UIControlStateSelected];
    [s.heightAnchor constraintGreaterThanOrEqualToConstant:36].active = YES;
    [s addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [self addArrangedSubview:s];
}

- (UIButton *)button:(NSString *)title action:(SEL)action {
    auto b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.accessibilityLabel = title;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithWhite:1 alpha:0.43] forState:UIControlStateDisabled];
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.8;
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    b.layer.cornerRadius = 11;
    NSLayoutConstraint *height = [b.heightAnchor constraintEqualToConstant:44];
    height.priority = 999;
    height.active = YES;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UISlider *)slider:(NSString *)title value:(double)value max:(double)max action:(SEL)action {
    auto slider = [UISlider new];
    slider.minimumTrackTintColor = accent();
    slider.accessibilityLabel = title;
    slider.maximumValue = max;
    slider.value = value;
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return slider;
}

- (void)addNewGameControls {
    [self addArrangedSubview:divider()];
    [self addToggle:@"Auto new game" on:_o.autoNewGame action:@selector(autoNewGame:)];
    if (_o.autoNewGame)
        [self addArrangedSubview:label(@"Queue the same time control after a game. Tap Cancel within 3 seconds to stay.", YES)];
}

- (void)addPicker {
    auto pick = [self button:@"Pick opening" action:@selector(pickOpening)];
    [pick setImage:[UIImage systemImageNamed:@"book"] forState:UIControlStateNormal];
    pick.tintColor = highlight();
    [pick setTitle:@"  Pick opening" forState:UIControlStateNormal];
    [self addArrangedSubview:pick];
    if (!_o.repertoire.count) return;
    NSMutableArray *lines = [NSMutableArray array];
    for (int i = 0; i < int(book::Slot::Unknown); ++i) {
        auto slot = book::Slot(i);
        auto opening = CHOpening(_o.repertoire, slot);
        if (!opening) continue;
        NSString *side = i ? [@"Black vs " stringByAppendingString:CHOpeningKey(slot)] : @"White";
        [lines addObject:[NSString stringWithFormat:@"%@  ·  %@", side, @(opening->name)]];
    }
    if (!_o.enabled) [lines addObject:@"Enable Auto Play to use these openings."];
    else if (_o.forcedOnly) [lines addObject:@"Forced moves only is on. Other moves stay yours."];
    else if (_o.openingMoves) [lines addObject:@"Your manual moves come first."];
    [self addArrangedSubview:label([lines componentsJoinedByString:@"\n"], YES)];
}

- (void)pickOpening {
    UIViewController *root = self.window.rootViewController;
    if (!root || root.presentedViewController) return;
    __weak CHAutoPlayPanel *weakSelf = self;
    auto picker = [[CHOpeningPicker alloc] initWithChoices:_o.repertoire black:_player.playingBlack
        manual:_o.openingMoves > 0 apply:^(CHOpeningChoices choices) {
            CHAutoPlayPanel *panel = weakSelf;
            if (!panel) return;
            panel->_o.repertoire = choices;
            if (choices.count) panel->_o.openingMoves = 0;
            [panel->_player openingChanged];
            [panel rebuild];
            if (panel.analysisChanged) panel.analysisChanged();
        }];
    auto nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    nav.navigationBar.tintColor = highlight();
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [root presentViewController:nav animated:YES completion:nil];
}

- (void)buildControls {
    for (UIView *v in self.arrangedSubviews.copy) [v removeFromSuperview];
    _turn = nil;
    _actions = nil;
    _clock = nil;
    _preview = nil;
    _opening = nil;
    _state = label(@"", YES);
    _last = label(@"", YES);
    [self addToggle:@"Auto Play" on:_o.enabled action:@selector(togglePlay:)];
    [self addArrangedSubview:_state];
    [self addArrangedSubview:_last];
    [self setCustomSpacing:4 afterView:_state];
    _once = [self button:@"Play once" action:@selector(playOnce)];
    if (!_o.enabled) {
        [self addArrangedSubview:_once];
        [self addPicker];
        [self addNewGameControls];
        [self refresh];
        return;
    }
    _turn = [self button:[self turnTitle] action:@selector(turnAction)];
    _actions = [[UIStackView alloc] initWithArrangedSubviews:@[_once, _turn]];
    _actions.spacing = 8;
    _actions.distribution = UIStackViewDistributionFillEqually;
    [self addArrangedSubview:_actions];
    [self addArrangedSubview:divider()];

    [self segments:@[@"Natural", @"Fixed"] selected:_o.pace == Pace::Natural ? 0 : 1
              label:@"Timing" action:@selector(pace:)];
    BOOL natural = _o.pace == Pace::Natural;
    NSString *title = natural ? @"Typical think time" : @"Move delay";
    double seconds = natural ? _o.typicalTime : _o.fixedDelay;
    _delayValue = valueLabel();
    _delayValue.text = secondsText(seconds);
    [self addArrangedSubview:row(label(title), _delayValue)];
    _delaySlider = [self slider:title value:sliderFromSeconds(seconds) max:1 action:@selector(delay:)];
    _delayStep = [UIStepper new];
    _delayStep.maximumValue = MaxStep;
    _delayStep.value = stepFromSeconds(seconds);
    _delayStep.accessibilityLabel = @"Adjust seconds";
    _delayStep.accessibilityValue = _delaySlider.accessibilityValue = _delayValue.text;
    [_delayStep addTarget:self action:@selector(stepDelay:) forControlEvents:UIControlEventValueChanged];
    [self addArrangedSubview:row(_delaySlider, _delayStep)];
    _preview = label(@"", YES);
    _preview.accessibilityIdentifier = @"AutoPlayTimingPreview";
    [self addArrangedSubview:_preview];
    [self addArrangedSubview:divider()];
    [self addArrangedSubview:label(@"My clock")];
    [self segments:@[@"Auto", @"Below", @"Above", @"Off"] selected:int(_o.clockSide)
              label:@"Player clock location" action:@selector(clockSource:)];
    _clock = label(@"", YES);
    [self addArrangedSubview:_clock];
    [self addArrangedSubview:divider()];

    [self addPicker];
    [self addToggle:@"Play my opening" on:_o.openingMoves > 0 action:@selector(openingOn:)];
    if (_o.openingMoves > 0) {
        _opening = label(@"");
        UIStepper *step = [UIStepper new];
        step.minimumValue = 1;
        step.maximumValue = 40;
        step.value = _o.openingMoves;
        step.accessibilityLabel = @"Opening moves to play yourself";
        [step addTarget:self action:@selector(openingCount:) forControlEvents:UIControlEventValueChanged];
        [self addArrangedSubview:row(_opening, step)];
        [self addToggle:@"Hide opening hints" on:_o.hideOpeningHints action:@selector(hideHints:)];
    }

    [self addNewGameControls];
    auto more = [self button:_advanced ? @"Fewer options" : @"More options" action:@selector(advanced)];
    more.backgroundColor = [UIColor colorWithWhite:1 alpha:0.055];
    [self addArrangedSubview:more];
    if (_advanced) {
        if (_o.clockSide != ClockSide::Off) {
            [self addArrangedSubview:label(@"Skip delays at or below")];
            NSMutableArray *names = [NSMutableArray array];
            int current = 0;
            for (int seconds : HurrySeconds) {
                if (seconds == _o.hurrySeconds) current = int(names.count);
                [names addObject:[NSString stringWithFormat:@"%d s", seconds]];
            }
            [self segments:names selected:current label:@"Skip delays at or below" action:@selector(hurry:)];
            [self addToggle:@"Require a clock" on:_o.requireClock action:@selector(requireClock:)];
            if (_o.requireClock)
                [self addArrangedSubview:label(@"Wait for a clock reading each turn. Play once still works without one.", YES)];
        }
        [self addArrangedSubview:label(@"Move gesture")];
        [self segments:@[@"Auto", @"Tap", @"Drag"] selected:int(_o.input)
                  label:@"Move gesture" action:@selector(gesture:)];
        if (_o.input == Input::Automatic)
            [self addArrangedSubview:label(_player.prefersDrag ? @"Using drag for this game."
                : @"Try one drag if tapping fails. Keep using it if the move lands.", YES)];
        [self addToggle:@"Forced moves only" on:_o.forcedOnly action:@selector(forced:)];
        [self addToggle:@"Countdown ring" on:_o.showCountdown action:@selector(countdown:)];
        if (!natural) {
            [self addToggle:@"Jitter" on:_o.jitterEnabled action:@selector(jitterOn:)];
            if (_o.jitterEnabled) {
                _jitterValue = valueLabel();
                _jitterValue.text = [NSString stringWithFormat:@"±%.1f s", _o.jitter];
                [self addArrangedSubview:row(label(@"Jitter range"), _jitterValue)];
                [self addArrangedSubview:[self slider:@"Jitter range" value:_o.jitter max:2 action:@selector(jitter:)]];
            }
        }
        [self addToggle:@"Second choice" on:_o.alternateEnabled action:@selector(alternateOn:)];
        if (_o.alternateEnabled) {
            _percent = valueLabel();
            _percent.text = [NSString stringWithFormat:@"%ld%%", (long)_o.alternatePercent];
            [self addArrangedSubview:row(label(@"Chance"), _percent)];
            [self addArrangedSubview:[self slider:@"Second choice chance" value:_o.alternatePercent max:50 action:@selector(percent:)]];
        }
    }
    [self refresh];
}

- (NSString *)turnTitle {
    return _player.inOpening ? @"Take over now" : _player.skipped ? @"Resume turn" : @"Skip this turn";
}

- (void)refresh {
    _state.text = _player.status;
    _last.text = _player.lastMove;
    _last.hidden = !_last.text.length;
    _once.enabled = _player.canPlayOnce;
    _once.hidden = !_o.enabled && !_once.enabled;
    if (!_o.enabled) return;
    _clock.text = _player.clockText;
    _preview.text = _player.timingPreview;
    _opening.text = [NSString stringWithFormat:@"First %ld %@", (long)_o.openingMoves, _o.openingMoves == 1 ? @"move" : @"moves"];
    NSString *action = [self turnTitle];
    _turn.accessibilityLabel = action;
    if (![_turn.currentTitle isEqualToString:action])
        [UIView performWithoutAnimation:^{ [_turn setTitle:action forState:UIControlStateNormal]; [_turn layoutIfNeeded]; }];
    _turn.enabled = _player.inOpening ? _player.canTakeOver : _player.canSkip;
    _actions.hidden = !_once.enabled && !_turn.enabled;
}

- (void)save { [_o save:NSUserDefaults.standardUserDefaults]; [self refresh]; }
- (void)rebuild { [self save]; [self buildControls]; }
- (void)togglePlay:(UISwitch *)s {
    BOOL hidden = _player.hidingHints;
    _o.enabled = s.on;
    if (!s.on) _advanced = NO;
    [self rebuild];
    if ((s.on || hidden || _o.repertoire.count) && _analysisChanged) _analysisChanged();
}
- (void)playOnce {
    if (!_player.canPlayOnce) return;
    [_player requestOnce];
    if (_dismiss) _dismiss();
}
- (void)turnAction {
    BOOL refresh = _player.hidingHints || (_player.inOpening && _o.repertoire.count);
    if (_player.inOpening) [_player takeOver];
    else [_player toggleSkip];
    if (refresh && _analysisChanged) _analysisChanged();
    if (_dismiss) _dismiss();
}
- (void)advanced { _advanced = !_advanced; [self buildControls]; }
- (void)autoNewGame:(UISwitch *)s { _o.autoNewGame = s.on; [self rebuild]; }
- (void)pace:(UISegmentedControl *)s {
    _o.pace = s.selectedSegmentIndex == 0 ? Pace::Natural : Pace::Fixed;
    [self rebuild];
    if (_analysisChanged) _analysisChanged();
}
- (void)clockSource:(UISegmentedControl *)s {
    _o.clockSide = ClockSide(s.selectedSegmentIndex);
    if (_advanced) [self rebuild];
    else [self save];
}
- (void)hurry:(UISegmentedControl *)s {
    _o.hurrySeconds = HurrySeconds[s.selectedSegmentIndex];
    [self save];
}
- (void)requireClock:(UISwitch *)s { _o.requireClock = s.on; [self rebuild]; }
- (void)gesture:(UISegmentedControl *)s { _o.input = Input(s.selectedSegmentIndex); [self rebuild]; }
- (void)delay:(UISlider *)s {
    double seconds = secondsFromSlider(s.value);
    _delayStep.value = stepFromSeconds(seconds);
    [self setSeconds:seconds];
}
- (void)stepDelay:(UIStepper *)step {
    double seconds = secondsFromStep(int(step.value));
    _delaySlider.value = sliderFromSeconds(seconds);
    [self setSeconds:seconds];
}
- (void)setSeconds:(double)seconds {
    if (_o.pace == Pace::Natural) _o.typicalTime = seconds;
    else _o.fixedDelay = seconds;
    _delayStep.accessibilityValue = _delaySlider.accessibilityValue = _delayValue.text = secondsText(seconds);
    _preview.text = _player.timingPreview;
    [_o save:NSUserDefaults.standardUserDefaults];
}
- (void)openingOn:(UISwitch *)s {
    BOOL hidden = _player.hidingHints;
    _o.openingMoves = s.on ? _o.preferredOpening : 0;
    [_player openingChanged];
    [self rebuild];
    if ((hidden != _player.hidingHints || _o.repertoire.count) && _analysisChanged) _analysisChanged();
}
- (void)openingCount:(UIStepper *)step {
    BOOL hidden = _player.hidingHints;
    _o.openingMoves = _o.preferredOpening = NSInteger(step.value);
    [_player openingChanged];
    [self save];
    if ((hidden != _player.hidingHints || _o.repertoire.count) && _analysisChanged) _analysisChanged();
}
- (void)hideHints:(UISwitch *)s {
    _o.hideOpeningHints = s.on;
    [self save];
    if (_player.inOpening && _analysisChanged) _analysisChanged();
}
- (void)forced:(UISwitch *)s { _o.forcedOnly = s.on; [self save]; }
- (void)countdown:(UISwitch *)s { _o.showCountdown = s.on; [self save]; }
- (void)jitterOn:(UISwitch *)s { _o.jitterEnabled = s.on; [self rebuild]; }
- (void)alternateOn:(UISwitch *)s {
    _o.alternateEnabled = s.on;
    [self rebuild];
    if (s.on && _analysisChanged) _analysisChanged();
}
- (void)jitter:(UISlider *)s {
    _o.jitter = round(s.value * 10) / 10;
    s.accessibilityValue = _jitterValue.text = [NSString stringWithFormat:@"±%.1f s", _o.jitter];
    _preview.text = _player.timingPreview;
    [_o save:NSUserDefaults.standardUserDefaults];
}
- (void)percent:(UISlider *)s {
    _o.alternatePercent = lround(s.value);
    s.accessibilityValue = _percent.text = [NSString stringWithFormat:@"%ld%%", (long)_o.alternatePercent];
    [_o save:NSUserDefaults.standardUserDefaults];
}
@end
