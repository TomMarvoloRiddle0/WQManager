#import "WQMStorageChangesViewController.h"
#import "WQMScanHistory.h"
#import "WQMAppModel.h"
#import "WQMSpaceLensViewController.h"
#import "WQMDirectoryChangesViewController.h"
#import "WQMLanguageManager.h"
#import "WQMTheme.h"

typedef NS_ENUM(NSInteger, WQMStorageWindow) {
    WQMStorageWindowPrevious = 0,
    WQMStorageWindowSevenDays,
    WQMStorageWindowThirtyDays,
};

typedef struct {
    CGPoint point;
    double bytes;
    double fraction;
    BOOL connectsPrevious;
} WQMTrendNode;

@interface WQMStorageTrendView : UIView
@property (nonatomic, copy) NSArray<NSDictionary *> *samples;
/// Drawn top-left: the newest measured size.
@property (nonatomic, copy) NSString *caption;
/// Drawn top-right in the colour of its direction: growth, shrinkage or flat.
@property (nonatomic, copy) NSString *deltaText;
@property (nonatomic) NSInteger deltaSign;
@end
@implementation WQMStorageTrendView
- (void)drawRect:(CGRect)rect
{
    NSUInteger count = self.samples.count;
    CGFloat width = CGRectGetWidth(rect), height = CGRectGetHeight(rect);
    if (!count || width < 48 || height < 32) return;

    BOOL hasCaption = self.caption.length > 0 || self.deltaText.length > 0;
    CGFloat top = hasCaption ? 20 : 6;
    CGFloat bottom = 12, left = 12, right = 12;
    CGFloat plotHeight = height - top - bottom;
    CGFloat plotWidth = width - left - right;
    if (plotHeight <= 1 || plotWidth <= 1) return;

    // Long histories are thinned so single samples stay distinguishable. The
    // newest sample always survives, and so does every break: if a skipped
    // sample was not comparable to its predecessor, the kept point keeps that
    // break instead of drawing a line across two unrelated containers.
    NSUInteger limit = 72;
    NSUInteger step = count > limit ? (NSUInteger)ceil((double)count / (double)limit) : 1;
    NSMutableArray<NSNumber *> *kept = [NSMutableArray arrayWithCapacity:MIN(count, limit) + 1];
    for (NSUInteger i = 0; i < count; i += step) [kept addObject:@(i)];
    if (kept.lastObject.unsignedIntegerValue != count - 1) [kept addObject:@(count - 1)];

    NSUInteger nodes = kept.count;
    WQMTrendNode *node = calloc(nodes, sizeof(WQMTrendNode));
    if (!node) return;

    double minimum = DBL_MAX, maximum = -DBL_MAX;
    NSUInteger previousIndex = 0;
    for (NSUInteger k = 0; k < nodes; k++) {
        NSUInteger index = kept[k].unsignedIntegerValue;
        double bytes = [self.samples[index][@"Bytes"] doubleValue];
        node[k].bytes = bytes;
        minimum = MIN(minimum, bytes);
        maximum = MAX(maximum, bytes);
        if (k == 0) {
            node[k].connectsPrevious = NO;
        } else {
            BOOL connects = YES;
            for (NSUInteger j = previousIndex + 1; j <= index; j++) {
                NSNumber *comparable = self.samples[j][@"ComparableToPrevious"];
                if (comparable && !comparable.boolValue) { connects = NO; break; }
            }
            node[k].connectsPrevious = connects;
        }
        node[k].fraction = nodes > 1 ? (double)k / (double)(nodes - 1) : 0.5;
        previousIndex = index;
    }

    // Time drives the horizontal axis. A minimum gap keeps scans that happened
    // seconds apart from collapsing into one vertical spike; if that pushes the
    // line past the right edge, the whole series is squeezed back.
    NSTimeInterval start = [self.samples[kept.firstObject.unsignedIntegerValue][@"Date"] timeIntervalSince1970];
    NSTimeInterval end = [self.samples[kept.lastObject.unsignedIntegerValue][@"Date"] timeIntervalSince1970];
    for (NSUInteger k = 0; k < nodes; k++) {
        NSUInteger index = kept[k].unsignedIntegerValue;
        if (end > start) {
            node[k].fraction = ([self.samples[index][@"Date"] timeIntervalSince1970] - start) / (end - start);
        }
        node[k].point.x = left + (CGFloat)node[k].fraction * plotWidth;
    }
    CGFloat gap = MIN(10.0, plotWidth / (CGFloat)MAX(nodes - 1, (NSUInteger)1) * 0.6);
    for (NSUInteger k = 1; k < nodes; k++) node[k].point.x = MAX(node[k].point.x, node[k - 1].point.x + gap);
    CGFloat overflow = node[nodes - 1].point.x - (left + plotWidth);
    if (overflow > 0.5) {
        CGFloat span = MAX(node[nodes - 1].point.x - left, 1);
        for (NSUInteger k = 0; k < nodes; k++) node[k].point.x -= overflow * ((node[k].point.x - left) / span);
    }

    // Breathing room above and below keeps a flat-looking series off the edges
    // instead of pinning it to the top or bottom of the box.
    CGFloat range = (CGFloat)(maximum - minimum);
    CGFloat breathing = range > 0 ? range * 0.14 : MAX(fabs(maximum) * 0.02, 1024.0);
    CGFloat lower = (CGFloat)minimum - breathing, upper = (CGFloat)maximum + breathing;
    for (NSUInteger k = 0; k < nodes; k++) {
        CGFloat position = upper > lower ? ((CGFloat)node[k].bytes - lower) / (upper - lower) : 0.5;
        node[k].point.y = top + (1.0 - MIN(MAX(position, 0), 1)) * plotHeight;
    }

    CGFloat baseY = top + plotHeight;
    UIBezierPath *baseline = [UIBezierPath bezierPath];
    [baseline moveToPoint:CGPointMake(left, baseY + 0.5)];
    [baseline addLineToPoint:CGPointMake(width - right, baseY + 0.5)];
    [WQMTheme.separatorColor setStroke]; baseline.lineWidth = 1; [baseline stroke];

    // Direction decides the colour of each segment: growth uses the alert red,
    // shrinkage the calm green, so a glance separates "using more space" from
    // "freed space" without reading the numbers.
    for (NSUInteger k = 1; k < nodes; k++) {
        if (!node[k].connectsPrevious) continue;
        UIBezierPath *segment = [UIBezierPath bezierPath];
        [segment moveToPoint:node[k - 1].point];
        [segment addLineToPoint:node[k].point];
        segment.lineWidth = 2;
        segment.lineCapStyle = kCGLineCapRound;
        segment.lineJoinStyle = kCGLineJoinRound;
        UIColor *color = WQMTheme.textSecondaryColor;
        if (node[k].bytes > node[k - 1].bytes) color = WQMTheme.dangerColor;
        else if (node[k].bytes < node[k - 1].bytes) color = WQMTheme.highlightColor;
        [color setStroke];
        [segment stroke];
    }

    // An isolated sample keeps a dot: a single measurement is still a data
    // point even when nothing can be connected to it.
    UIBezierPath *dots = [UIBezierPath bezierPath];
    for (NSUInteger k = 0; k + 1 < nodes; k++) {
        BOOL connectsNext = node[k + 1].connectsPrevious;
        if (node[k].connectsPrevious || connectsNext) continue;
        [dots appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(node[k].point.x - 2.5, node[k].point.y - 2.5, 5, 5)]];
    }
    [WQMTheme.textSecondaryColor setFill]; [dots fill];

    NSUInteger last = nodes - 1;
    UIColor *lastColor = WQMTheme.textPrimaryColor;
    if (last > 0 && node[last].connectsPrevious) {
        if (node[last].bytes > node[last - 1].bytes) lastColor = WQMTheme.dangerColor;
        else if (node[last].bytes < node[last - 1].bytes) lastColor = WQMTheme.highlightColor;
    }
    [lastColor setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(node[last].point.x - 3.5, node[last].point.y - 3.5, 7, 7)] fill];
    free(node);

    UIFont *captionFont = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    if (self.caption.length) {
        [self.caption drawInRect:CGRectMake(left, 2, width * 0.6, 14)
                 withAttributes:@{NSFontAttributeName: captionFont,
                                  NSForegroundColorAttributeName: WQMTheme.textSecondaryColor}];
    }
    if (self.deltaText.length) {
        NSMutableParagraphStyle *rightAligned = [NSMutableParagraphStyle new];
        rightAligned.alignment = NSTextAlignmentRight;
        [self.deltaText drawInRect:CGRectMake(width * 0.5, 1, width * 0.5 - right, 15)
                   withAttributes:@{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold],
                                    NSForegroundColorAttributeName: self.deltaSign > 0 ? WQMTheme.dangerColor : (self.deltaSign < 0 ? WQMTheme.highlightColor : WQMTheme.textSecondaryColor),
                                    NSParagraphStyleAttributeName: rightAligned}];
    }
}
@end

@interface WQMStorageChangesViewController ()
@property (nonatomic, copy) NSArray<WQMAppModel *> *apps;
@property (nonatomic, strong) WQMAppModel *selectedApp;
@property (nonatomic, copy) NSArray<NSDictionary *> *samples;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *deltas;
@property (nonatomic) WQMStorageWindow window;
@property (nonatomic) unsigned long long knownBytes;
@property (nonatomic) long long totalDelta;
@property (nonatomic) BOOL hasTotalDelta;
@end
@implementation WQMStorageChangesViewController
- (instancetype)initWithApps:(NSArray<WQMAppModel *> *)apps
{
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.apps = apps;
    return self;
}
- (instancetype)initWithApp:(WQMAppModel *)app
{
    self = [self initWithApps:@[]];
    if (self) self.selectedApp = app;
    return self;
}
- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = self.selectedApp ? self.selectedApp.displayName : WQML(@"SPACE_CHANGES", @"空间变化");
    self.tableView.backgroundColor = WQMTheme.canvasColor;
    self.view.tintColor = WQMTheme.accentColor;
    self.tableView.accessibilityIdentifier = @"storage.changes.table";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 68;
    self.tableView.contentInset = UIEdgeInsetsMake(4, 0, 82, 0);
    self.tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 82, 0);
    if (self.selectedApp) {
        self.samples = [[[WQMScanHistory samplesForApp:self.selectedApp] reverseObjectEnumerator] allObjects];
        [self configureDetailHeader];
        UIBarButtonItem *lens = [[UIBarButtonItem alloc] initWithTitle:WQML(@"LENS_TITLE", @"空间透镜")
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(openLens)];
        UIBarButtonItem *directories = [[UIBarButtonItem alloc] initWithTitle:WQML(@"DIR_SHORT", @"目录")
                                                                       style:UIBarButtonItemStylePlain
                                                                      target:self
                                                                      action:@selector(openDirectories)];
        directories.accessibilityIdentifier = @"storage.detail.directories";
        self.navigationItem.rightBarButtonItems = @[lens, directories];
    } else {
        [self configureWindowHeader];
        [self reloadRanking];
    }
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    if (self.selectedApp) return;
    UIView *header = self.tableView.tableHeaderView;
    CGFloat width = self.tableView.bounds.size.width;
    if (!header || width <= 0) return;
    CGSize size = [header systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                       withHorizontalFittingPriority:UILayoutPriorityRequired
                             verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    if (header.frame.size.width != width || header.frame.size.height != ceil(size.height)) {
        header.frame = CGRectMake(0, 0, width, ceil(size.height));
        self.tableView.tableHeaderView = header;
    }
}

- (void)configureWindowHeader
{
    UISegmentedControl *control = [[UISegmentedControl alloc] initWithItems:@[
        WQML(@"SPACE_WINDOW_PREVIOUS", @"较上次"),
        WQML(@"SPACE_WINDOW_7D", @"近 7 天"),
        WQML(@"SPACE_WINDOW_30D", @"近 30 天"),
    ]];
    control.selectedSegmentIndex = WQMStorageWindowPrevious;
    control.accessibilityIdentifier = @"storage.window";
    [control addTarget:self action:@selector(windowChanged:) forControlEvents:UIControlEventValueChanged];

    NSMutableArray<UIView *> *views = [NSMutableArray new];
    NSArray<NSDictionary *> *totals = [WQMScanHistory totalSamples];
    if (totals.count >= 2) {
        UILabel *caption = [UILabel new];
        caption.text = WQML(@"SPACE_TOTAL_TREND", @"已测 App 占用趋势");
        caption.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        caption.adjustsFontForContentSizeCategory = YES;
        caption.textColor = WQMTheme.textSecondaryColor;
        caption.numberOfLines = 0;
        [views addObject:caption];
        WQMStorageTrendView *chart = [[WQMStorageTrendView alloc] init];
        chart.samples = totals;
        [self decorateChart:chart withSamples:totals];
        chart.backgroundColor = UIColor.clearColor;
        chart.isAccessibilityElement = YES;
        chart.accessibilityLabel = WQML(@"SPACE_TOTAL_TREND_ACCESSIBILITY", @"已测 App 合计占用趋势图。");
        chart.accessibilityIdentifier = @"storage.total.trend";
        [chart.heightAnchor constraintEqualToConstant:120].active = YES;
        [views addObject:chart];
        UILabel *coverage = [UILabel new];
        coverage.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        coverage.adjustsFontForContentSizeCategory = YES;
        coverage.textColor = WQMTheme.textSecondaryColor;
        coverage.numberOfLines = 0;
        coverage.accessibilityIdentifier = @"storage.total.coverage";
        coverage.text = [NSString stringWithFormat:WQML(@"SPACE_TOTAL_TREND_COVERAGE", @"最新数据点包含 %lu 个 App。测量范围或容器变化时，曲线断开。"),
                         (unsigned long)[totals.lastObject[@"AppCount"] unsignedIntegerValue]];
        [views addObject:coverage];
    }
    [views addObject:control];
    [control.heightAnchor constraintEqualToConstant:32].active = YES;

    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:views];
    header.axis = UILayoutConstraintAxisVertical;
    header.spacing = 8;
    header.layoutMarginsRelativeArrangement = YES;
    header.layoutMargins = UIEdgeInsetsMake(12, 16, 12, 16);
    header.frame = CGRectMake(0, 0, self.tableView.bounds.size.width, 56);
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.tableView.tableHeaderView = header;
}

- (void)configureDetailHeader
{
    UILabel *summary = [UILabel new];
    summary.numberOfLines = 0;
    summary.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    summary.textColor = WQMTheme.textSecondaryColor;
    summary.accessibilityIdentifier = @"storage.detail.summary";

    NSString *current = self.samples.count
        ? WQMFormatBytes([self.samples.firstObject[@"Bytes"] unsignedLongLongValue])
        : WQML(@"SPACE_NEEDS_SAMPLES", @"等待两次可比较的扫描");
    summary.attributedText = [self detailSummaryTextWithCurrent:current];

    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:summary];
    if (self.samples.count >= 2) {
        WQMStorageTrendView *chart = [[WQMStorageTrendView alloc] init];
        NSArray<NSDictionary *> *chronological = [[self.samples reverseObjectEnumerator] allObjects];
        chart.samples = chronological;
        [self decorateChart:chart withSamples:chronological];
        chart.backgroundColor = UIColor.clearColor;
        chart.isAccessibilityElement = YES;
        chart.accessibilityLabel = WQML(@"SPACE_TREND_ACCESSIBILITY", @"占用趋势图，具体时间和大小见下方记录。");
        chart.accessibilityIdentifier = @"storage.trend.chart";
        [chart.heightAnchor constraintEqualToConstant:140].active = YES;
        [views addObject:chart];
    }

    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:views];
    header.axis = UILayoutConstraintAxisVertical;
    header.spacing = 8;
    header.layoutMarginsRelativeArrangement = YES;
    header.layoutMargins = UIEdgeInsetsMake(12, 16, 12, 16);
    header.frame = CGRectMake(0, 0, self.tableView.bounds.size.width, self.samples.count >= 2 ? 214 : 66);
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.tableView.tableHeaderView = header;
}

- (void)windowChanged:(UISegmentedControl *)control
{
    self.window = (WQMStorageWindow)control.selectedSegmentIndex;
    [self reloadRanking];
}

- (NSInteger)windowDays
{
    if (self.window == WQMStorageWindowSevenDays) return 7;
    if (self.window == WQMStorageWindowThirtyDays) return 30;
    return 0;
}

- (void)reloadRanking
{
    NSInteger days = [self windowDays];
    NSMutableDictionary<NSString *, NSNumber *> *deltas = [NSMutableDictionary new];
    unsigned long long knownBytes = 0;
    long long totalDelta = 0;
    for (WQMAppModel *app in self.apps) {
        if (app.sizeKnown) knownBytes += app.dataSize;
        NSNumber *delta = days > 0 ? [WQMScanHistory changeForApp:app overDays:days] : [WQMScanHistory changeForApp:app];
        if (delta != nil) {
            deltas[app.bundleIdentifier] = delta;
            totalDelta += delta.longLongValue;
        }
    }
    self.deltas = deltas;
    self.knownBytes = knownBytes;
    self.totalDelta = totalDelta;
    self.hasTotalDelta = deltas.count > 0;
    self.apps = [self.apps sortedArrayUsingComparator:^NSComparisonResult(WQMAppModel *a, WQMAppModel *b) {
        NSNumber *x = deltas[a.bundleIdentifier], *y = deltas[b.bundleIdentifier];
        if (x == nil || y == nil) {
            if (x != nil) return NSOrderedAscending;
            if (y != nil) return NSOrderedDescending;
        } else {
            NSComparisonResult order = [y compare:x];
            if (order != NSOrderedSame) return order;
        }
        NSComparisonResult name = [a.displayName localizedStandardCompare:b.displayName];
        return name != NSOrderedSame ? name : [a.bundleIdentifier compare:b.bundleIdentifier];
    }];
    [self.tableView reloadData];
}

- (void)openLens { [self.navigationController pushViewController:[[WQMSpaceLensViewController alloc] initWithApp:self.selectedApp] animated:YES]; }

- (void)openDirectories
{
    if (!self.selectedApp) return;
    [self.navigationController pushViewController:[[WQMDirectoryChangesViewController alloc] initWithApp:self.selectedApp] animated:YES];
}

- (NSString *)signedBytes:(long long)bytes
{
    if (!bytes) return @"0 B";
    return [NSString stringWithFormat:@"%@%@", bytes < 0 ? @"−" : @"+", WQMFormatBytes((unsigned long long)llabs(bytes))];
}

/// The chart prints the newest size on the left and the latest comparable
/// change on the right, in the colour of its direction.
- (void)decorateChart:(WQMStorageTrendView *)chart withSamples:(NSArray<NSDictionary *> *)samples
{
    NSDictionary *newest = samples.lastObject;
    if (newest) {
        chart.caption = [NSString stringWithFormat:WQML(@"SPACE_TREND_LATEST", @"最新 %@"),
                         WQMFormatBytes([newest[@"Bytes"] unsignedLongLongValue])];
    }
    long long change = 0;
    if ([self latestChange:&change forSamples:samples]) {
        chart.deltaText = [self signedBytes:change];
        chart.deltaSign = change > 0 ? 1 : (change < 0 ? -1 : 0);
    }
    NSString *spoken = chart.caption ?: @"";
    if (chart.deltaText.length) spoken = [spoken stringByAppendingFormat:@" · %@", chart.deltaText];
    chart.accessibilityValue = spoken;
}

/// The newest change only counts when the two samples actually describe the
/// same container; otherwise the chart shows no delta rather than a made-up one.
- (BOOL)latestChange:(long long *)change forSamples:(NSArray<NSDictionary *> *)samples
{
    if (samples.count < 2) return NO;
    NSDictionary *newest = samples.lastObject;
    NSNumber *comparable = newest[@"ComparableToPrevious"];
    if (comparable && !comparable.boolValue) return NO;
    unsigned long long before = [samples[samples.count - 2][@"Bytes"] unsignedLongLongValue];
    unsigned long long after = [newest[@"Bytes"] unsignedLongLongValue];
    if (before > LLONG_MAX || after > LLONG_MAX) return NO;
    if (change) *change = (long long)after - (long long)before;
    return YES;
}

- (NSAttributedString *)detailSummaryTextWithCurrent:(NSString *)current
{
    NSString *recent = [self changeTextForDays:0];
    NSString *weekly = [self changeTextForDays:7];
    NSString *text = [NSString stringWithFormat:WQML(@"SPACE_DETAIL_SUMMARY", @"当前 %@ · 较上次 %@ · 近 7 天 %@"),
                      current, recent, weekly];
    NSMutableAttributedString *attributed = [[NSMutableAttributedString alloc] initWithString:text
                                                                                  attributes:@{NSForegroundColorAttributeName: WQMTheme.textSecondaryColor}];
    // Growth and shrinkage keep their colour wherever a number appears, so the
    // summary reads the same way as the chart underneath it.
    NSRange search = NSMakeRange(0, text.length);
    for (NSString *value in @[recent, weekly]) {
        if (!value.length) continue;
        NSRange found = [text rangeOfString:value options:0 range:search];
        if (found.location == NSNotFound) continue;
        [attributed addAttribute:NSForegroundColorAttributeName value:[self colorForChangeText:value] range:found];
        search = NSMakeRange(NSMaxRange(found), text.length - NSMaxRange(found));
    }
    return attributed;
}

/// The size stays secondary; only the change carries a colour, so a red number
/// on the ranking row means the same thing as a red segment in the chart.
- (NSAttributedString *)secondaryTextWithSize:(NSString *)size change:(NSString *)change
{
    NSString *text = [NSString stringWithFormat:@"%@ · %@", size, change];
    NSMutableAttributedString *attributed = [[NSMutableAttributedString alloc] initWithString:text];
    NSRange found = [text rangeOfString:change options:NSBackwardsSearch];
    if (found.location != NSNotFound) {
        [attributed addAttribute:NSForegroundColorAttributeName value:[self colorForChangeText:change] range:found];
    }
    return attributed;
}

- (UIColor *)colorForChangeText:(NSString *)text
{
    if ([text hasPrefix:@"+"]) return WQMTheme.dangerColor;
    if ([text hasPrefix:@"−"]) return WQMTheme.highlightColor;
    return WQMTheme.textSecondaryColor;
}

- (NSString *)changeTextForDays:(NSInteger)days
{
    NSNumber *change = days > 0 ? [WQMScanHistory changeForApp:self.selectedApp overDays:days] : [WQMScanHistory changeForApp:self.selectedApp];
    return change != nil ? [self signedBytes:change.longLongValue] : @"—";
}

- (NSString *)rankingTitle
{
    if (self.window == WQMStorageWindowSevenDays) return WQML(@"SPACE_RANKING_7D", @"近 7 天 · 按增长排序");
    if (self.window == WQMStorageWindowThirtyDays) return WQML(@"SPACE_RANKING_30D", @"近 30 天 · 按增长排序");
    return WQML(@"SPACE_GROWTH_RANKING", @"较上次扫描 · 按增长排序");
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return MAX(1, self.selectedApp ? self.samples.count : self.apps.count); }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return self.selectedApp ? WQML(@"SPACE_SAMPLES", @"扫描记录") : [self rankingTitle]; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    if (self.selectedApp) return WQML(@"SPACE_HISTORY_FOOTER", @"仅记录扫描时测得的大小，保留最近 60 次扫描。首次记录、缺失测量或容器更换后重新累计；变化不等同于可清理空间。");
    NSString *change = self.hasTotalDelta ? [self signedBytes:self.totalDelta] : @"—";
    NSString *summary = [NSString stringWithFormat:WQML(@"SPACE_TOTAL_SUMMARY", @"已知占用 %@ · 可比 App 合计变化 %@"),
                         WQMFormatBytes(self.knownBytes), change];
    return [summary stringByAppendingFormat:@"\n%@",
            WQML(@"SPACE_HISTORY_FOOTER", @"仅记录扫描时测得的大小，保留最近 60 次扫描。首次记录、缺失测量或容器更换后重新累计；变化不等同于可清理空间。")];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    UIListContentConfiguration *content = [cell defaultContentConfiguration];
    if (self.selectedApp && self.samples.count) {
        NSDictionary *sample = self.samples[indexPath.row];
        content.text = [NSDateFormatter localizedStringFromDate:sample[@"Date"] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
        content.secondaryText = WQMFormatBytes([sample[@"Bytes"] unsignedLongLongValue]);
    } else if (!self.selectedApp && self.apps.count) {
        WQMAppModel *app = self.apps[indexPath.row];
        NSNumber *delta = self.deltas[app.bundleIdentifier];
        NSString *change = delta != nil ? [self signedBytes:delta.longLongValue] : WQML(@"SPACE_NEEDS_SAMPLES", @"等待两次可比较的扫描");
        content.text = app.displayName;
        content.secondaryAttributedText = [self secondaryTextWithSize:app.formattedSize change:change];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else { content.text = WQML(@"SPACE_HISTORY_EMPTY", @"还没有扫描记录"); }
    content.textProperties.color = WQMTheme.textPrimaryColor;
    content.secondaryTextProperties.color = WQMTheme.textSecondaryColor;
    cell.contentConfiguration = content;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.selectedApp || !self.apps.count) return;
    WQMStorageChangesViewController *detail = [[WQMStorageChangesViewController alloc] initWithApp:self.apps[indexPath.row]];
    [self.navigationController pushViewController:detail animated:YES];
}
@end
