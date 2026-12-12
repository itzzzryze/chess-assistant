#import "OpeningPicker.h"

using namespace autoplay::book;

namespace {
UIColor *green() { return [UIColor colorWithRed:.68 green:.85 blue:.48 alpha:1]; }

UISegmentedControl *tabs(NSArray *names, NSString *label, NSInteger selection) {
    auto control = [[UISegmentedControl alloc] initWithItems:names];
    control.selectedSegmentIndex = selection;
    control.accessibilityLabel = label;
    control.selectedSegmentTintColor = [UIColor colorWithRed:.49 green:.66 blue:.32 alpha:1];
    [control setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.blackColor,
        NSFontAttributeName:[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]} forState:UIControlStateSelected];
    auto height = [control.heightAnchor constraintGreaterThanOrEqualToConstant:34];
    height.priority = 999;
    height.active = YES;
    return control;
}

NSString *preview(const Opening& o) {
    NSArray *moves = [@(o.line) componentsSeparatedByString:@" "];
    NSUInteger length = o.slot == Slot::E4 && [@(o.line) hasPrefix:@"1.e4 c5"] ? 10 : 6;
    return [[moves subarrayWithRange:NSMakeRange(0, MIN(length, moves.count))] componentsJoinedByString:@" "];
}
}

@interface CHOpeningPicker () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@end

@implementation CHOpeningPicker {
    NSMutableDictionary<NSString *, NSString *> *_draft;
    void (^_apply)(CHOpeningChoices);
    BOOL _black, _manual;
    UISegmentedControl *_side, *_reply;
    UISearchBar *_search;
    UITableView *_table;
    NSMutableArray<NSString *> *_results;
}

- (instancetype)initWithChoices:(CHOpeningChoices)choices black:(BOOL)black
                         manual:(BOOL)manual apply:(void (^)(CHOpeningChoices))apply {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _draft = [choices mutableCopy] ?: [NSMutableDictionary dictionary];
        _black = black;
        _manual = manual;
        _apply = [apply copy];
        _results = [NSMutableArray array];
    }
    return self;
}

- (Slot)slot {
    return _side.selectedSegmentIndex == 0 ? Slot::White : Slot(1 + _reply.selectedSegmentIndex);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Pick opening";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemSave target:self action:@selector(save)];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.view.tintColor = green();
    _side = tabs(@[@"White", @"Black"], @"Playing as", _black);
    _reply = tabs(@[@"vs e4", @"vs d4", @"vs c4", @"vs Nf3"], @"White’s first move", 0);
    for (UISegmentedControl *control in @[_side, _reply])
        [control addTarget:self action:@selector(switchSlot) forControlEvents:UIControlEventValueChanged];
    auto hint = [UILabel new];
    hint.text = _manual ? @"Saving an opening turns off Play my opening." :
                          @"Your engine takes over when the line ends.";
    hint.textColor = UIColor.secondaryLabelColor;
    hint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    hint.numberOfLines = 0;
    auto header = [[UIStackView alloc] initWithArrangedSubviews:@[_side, _reply, hint]];
    header.axis = UILayoutConstraintAxisVertical;
    header.spacing = 10;
    _search = [UISearchBar new];
    _search.delegate = self;
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _search.autocorrectionType = UITextAutocorrectionTypeNo;
    _search.placeholder = @"Search by name or moves";
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _table.delegate = self;
    _table.dataSource = self;
    _table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _table.rowHeight = UITableViewAutomaticDimension;
    _table.estimatedRowHeight = 68;
    _table.sectionHeaderTopPadding = 0;
    _table.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0,0,1,1)];
    for (UIView *view in @[header, _search, _table]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:view];
    }
    auto safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [header.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [header.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [_search.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:2],
        [_search.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [_search.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [_table.topAnchor constraintEqualToAnchor:_search.bottomAnchor],
        [_table.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_table.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_table.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor]
    ]];
    [self switchSlot];
}

- (void)switchSlot {
    _reply.hidden = [self slot] == Slot::White;
    _search.text = @"";
    [self filter];
}

- (void)filter {
    [_results removeAllObjects];
    Slot slot = [self slot];
    NSString *query = [_search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!query.length) [_results addObject:@""];
    for (const auto& item : catalog) {
        if (item.slot != slot) continue;
        NSString *line = @(item.line);
        NSString *moves = [line stringByReplacingOccurrencesOfString:@"[0-9]+\\." withString:@""
            options:NSRegularExpressionSearch range:NSMakeRange(0, line.length)];
        NSString *text = [NSString stringWithFormat:@"%@ %@ %@ %@ %@", @(item.name), @(item.aliases),
                          @(item.id), line, moves];
        if (!query.length || [text localizedStandardContainsString:query]) {
            if ([_draft[CHOpeningKey(slot)] isEqualToString:@(item.id)] && !query.length)
                [_results insertObject:@(item.id) atIndex:1];
            else [_results addObject:@(item.id)];
        }
    }
    [_table reloadData];
    [_table setContentOffset:CGPointZero animated:NO];
}

- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _results.count;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (!_results.count) return @"No matching openings";
    auto slot = [self slot];
    return slot == Slot::White ? @"First move as White" :
        [NSString stringWithFormat:@"Black against 1.%@", CHOpeningKey(slot)];
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (!_results.count) return @"Try another name or switch sides.";
    return @"Tap an opening to preview the full line. Save applies all your choices together.";
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    auto cell = [table dequeueReusableCellWithIdentifier:@"opening"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"opening"];
    auto slot = [self slot];
    NSString *key = _results[path.row];
    const auto *item = find(slot, key.UTF8String);
    BOOL selected = [key isEqualToString:(_draft[CHOpeningKey(slot)] ?: @"")];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = item ? @(item->name) : @"Engine choice";
    content.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    content.textProperties.numberOfLines = 0;
    content.textProperties.color = selected ? green() : UIColor.labelColor;
    if (item && selected)
        content.secondaryText = [NSString stringWithFormat:@"%@\n%d positions", @(item->line), item->end - item->begin];
    else content.secondaryText = item ? preview(*item) : @"Use the engine from move one";
    content.secondaryTextProperties.numberOfLines = 0;
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.secondaryTextProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    content.textToSecondaryTextVerticalPadding = 4;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 12);
    cell.contentConfiguration = content;
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    cell.accessibilityIdentifier = key.length ? key : @"engine";
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSString *key = CHOpeningKey([self slot]);
    NSString *idString = _results[path.row];
    if (idString.length) _draft[key] = idString;
    else [_draft removeObjectForKey:key];
    [_search resignFirstResponder];
    [table reloadData];
    [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionNone animated:YES];
    self.navigationController.modalInPresentation = YES;
}

- (void)save {
    _apply([_draft copy]);
    [self cancel];
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
@end
