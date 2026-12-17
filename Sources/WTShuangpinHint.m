#import "WTShuangpinHint.h"
#import "WTTheme.h"
#import <objc/runtime.h>

// 注意：WTShuangpinEnabled / WTShuangpinScheme / WTShuangpinFullLabel /
// WTShuangpinHintSize 四个常量在 WTThemeModel.m 中定义，此处经 WTTheme.h 引用即可。

static char WTSHLabelKey;
static char WTSHTextKey;

// 小鹤双拼：s=声母, y=韵母。单声母与字母同形者 s 记为字母本身；
// 三个双声母键 U/I/V 分别对应 sh/ch/zh；零声母键 y 用韵母首字母作声母。
// 数据来源：小鹤双拼官方键位图 flypy.cc 与双拼方案速查表，已逐键核对。
static NSDictionary<NSString *, NSDictionary *> *WTXiaohe(void) {
    static NSDictionary *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"Q": @{@"s":@"q",  @"y":@"iu"},
            @"W": @{@"s":@"w",  @"y":@"ei"},
            @"E": @{@"s":@"e",  @"y":@"e"},
            @"R": @{@"s":@"r",  @"y":@"uan"},
            @"T": @{@"s":@"t",  @"y":@"ue", @"alt":@"üe"},
            @"Y": @{@"s":@"y",  @"y":@"un"},
            @"U": @{@"s":@"sh", @"y":@"u"},
            @"I": @{@"s":@"ch", @"y":@"i"},
            @"O": @{@"s":@"",   @"y":@"o",  @"alt":@"uo"},
            @"P": @{@"s":@"p",  @"y":@"ie"},
            @"A": @{@"s":@"a",  @"y":@"a"},
            @"S": @{@"s":@"s",  @"y":@"ong", @"alt":@"iong"},
            @"D": @{@"s":@"d",  @"y":@"ai"},
            @"F": @{@"s":@"f",  @"y":@"en"},
            @"G": @{@"s":@"g",  @"y":@"eng"},
            @"H": @{@"s":@"h",  @"y":@"ang"},
            @"J": @{@"s":@"j",  @"y":@"an"},
            @"K": @{@"s":@"k",  @"y":@"ing", @"alt":@"uai"},
            @"L": @{@"s":@"l",  @"y":@"iang", @"alt":@"uang"},
            @"Z": @{@"s":@"z",  @"y":@"ou"},
            @"X": @{@"s":@"x",  @"y":@"ia", @"alt":@"ua"},
            @"C": @{@"s":@"c",  @"y":@"ao"},
            @"V": @{@"s":@"zh", @"y":@"ui", @"alt":@"ü"},
            @"B": @{@"s":@"b",  @"y":@"in"},
            @"N": @{@"s":@"n",  @"y":@"iao"},
            @"M": @{@"s":@"m",  @"y":@"ian"},
        };
    });
    return map;
}

NSDictionary<NSString *, NSDictionary *> *WTShuangpinXiaoheMap(void) {
    return WTXiaohe();
}

NSArray<NSArray<NSString *> *> *WTShuangpinSchemes(void) {
    return @[@[@"xiaohe", @"小鹤双拼"]];
}

NSString *WTShuangpinHintText(NSDictionary *settings, NSString *letter) {
    if (![letter isKindOfClass:NSString.class] || letter.length != 1) return nil;
    NSString *key = letter.uppercaseString;
    // 目前内置小鹤；scheme 仅小鹤一种，未知方案回退到小鹤。
    NSDictionary *map = WTXiaohe();
    NSDictionary *entry = map[key];
    if (!entry) return nil;

    NSString *s = entry[@"s"] ?: @"";
    NSString *y = entry[@"y"] ?: @"";
    NSString *alt = entry[@"alt"];
    NSString *finals = alt.length ? [NSString stringWithFormat:@"%@/%@", y, alt] : y;

    BOOL full = [settings[WTShuangpinFullLabel] boolValue];
    // 完整模式：声母+韵母都写出（如 Q → q·iu，U → sh·u）
    if (full) {
        if (!s.length) return finals.length ? finals : nil;
        return finals.length ? [NSString stringWithFormat:@"%@·%@", s, finals] : s;
    }
    // 智能模式：单声母与字母同形时省略，只留韵母；双声母键单独标出
    BOOL single = s.length == 1 && [s caseInsensitiveCompare:key] == NSOrderedSame;
    if (!single && s.length) {
        return finals.length ? [NSString stringWithFormat:@"%@·%@", s, finals] : s;
    }
    return finals.length ? finals : nil;
}

// 从 WBKeyView 读取按键名（A-Z / DEL / SHIFT ...）
static NSString *WTSHKeyName(UIView *key) {
    id item = WTObject(key, NSSelectorFromString(@"item"));
    id config = WTObject(item, NSSelectorFromString(@"config"));
    id name = WTObject(config, NSSelectorFromString(@"name"));
    if (![name isKindOfClass:NSString.class]) return nil;
    NSString *value = [[name stringByTrimmingCharactersInSet:
                        [NSCharacterSet characterSetWithCharactersInString:@"[]"]] uppercaseString];
    return [value hasPrefix:@"KEY_"] ? [value substringFromIndex:4] : value;
}

static BOOL WTSHIsLetter(NSString *name) {
    if (name.length != 1) return NO;
    unichar c = [name characterAtIndex:0];
    return c >= 'A' && c <= 'Z';
}

void WTApplyShuangpinHint(UIView *key, NSDictionary *settings) {
    if (![key isKindOfClass:UIView.class]) return;

    BOOL enabled = [settings[WTShuangpinEnabled] boolValue];

    NSString *name = WTSHKeyName(key);
    NSString *text = enabled && WTSHIsLetter(name) ? WTShuangpinHintText(settings, name) : nil;
    UIView *mainLabel = WTObject(key, NSSelectorFromString(@"label"));
    UILabel *label = objc_getAssociatedObject(key, &WTSHLabelKey);

    if (!text.length) {
        if (label.superview) [label removeFromSuperview];
        objc_setAssociatedObject(key, &WTSHTextKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        // 无角标时把主字母恢复原位
        if ([mainLabel isKindOfClass:UIView.class] && !CGAffineTransformIsIdentity(mainLabel.transform))
            mainLabel.transform = CGAffineTransformIdentity;
        return;
    }

    // 多个可选韵母（以 / 分隔）改为分行显示，避免长文本被压缩成小字
    NSArray<NSString *> *parts = [text componentsSeparatedByString:@"/"];
    NSUInteger lines = MAX(1, parts.count);
    NSString *display = [text stringByReplacingOccurrencesOfString:@"/" withString:@"\n"];

    NSString *cached = objc_getAssociatedObject(key, &WTSHTextKey);
    BOOL textChanged = ![cached isEqualToString:text];

    if (!label) {
        label = [UILabel new];
        label.userInteractionEnabled = NO;
        label.backgroundColor = UIColor.clearColor;
        label.lineBreakMode = NSLineBreakByClipping;
        label.numberOfLines = 0;                 // 支持多行
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.7;          // 不再压缩到极小
        label.textAlignment = NSTextAlignmentCenter;
        objc_setAssociatedObject(key, &WTSHLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // 缓存键用原始 text（含 /），显示文本用换行版
    if (textChanged) {
        label.text = display;
        objc_setAssociatedObject(key, &WTSHTextKey, text, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }

    // 颜色跟随主题文字色；未启用主题时用系统 label 色
    UIColor *tint = nil;
    if ([settings[WTEnabled] boolValue]) {
        SEL tintSel = NSSelectorFromString(@"tintColorForCurrentState");
        if ([key respondsToSelector:tintSel]) {
            IMP imp = [key methodForSelector:tintSel];
            id value = ((id (*)(id, SEL))imp)(key, tintSel);
            if ([value isKindOfClass:UIColor.class]) tint = value;
        }
        if (!tint) {
            SEL subSel = NSSelectorFromString(@"subTintColorForCurrentState");
            if ([key respondsToSelector:subSel]) {
                IMP imp = [key methodForSelector:subSel];
                id value = ((id (*)(id, SEL))imp)(key, subSel);
                if ([value isKindOfClass:UIColor.class]) tint = value;
            }
        }
    }
    BOOL dark = key.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    label.textColor = (tint ?: (dark ? UIColor.whiteColor : UIColor.blackColor));

    // 角标放到字母下方。布局：上半区留给主字母，下半区放角标。
    CGRect bounds = key.bounds;
    CGFloat w = CGRectGetWidth(bounds), h = CGRectGetHeight(bounds);
    CGFloat top = h * 0.50;                       // 字母/角标分界
    CGFloat labelW = w - 4;
    CGFloat x = (w - labelW) / 2;
    CGFloat labelH = MAX(0, h - top - 2);         // 角标可用高度
    CGFloat y = top + 1;
    CGRect frame = CGRectMake(x, y, labelW, labelH);
    if (!CGRectEqualToRect(label.frame, frame)) label.frame = frame;

    // 字号：以设置值为基准，再受角标区高度约束，保证 lines 行都放得下且清晰
    CGFloat size = [settings[WTShuangpinHintSize] doubleValue];
    if (size < 6 || size > 16) size = 11;
    CGFloat byHeight = labelH / (CGFloat)lines * 0.92;   // 每行留一点行距
    CGFloat lineSize = MIN(size, byHeight);
    if (lineSize < 7) lineSize = 7;                       // 保证可读下限
    UIFont *font = [UIFont systemFontOfSize:lineSize weight:UIFontWeightSemibold];
    if (![label.font isEqual:font]) label.font = font;

    // 主字母上移到键帽上半区，给下方角标腾空间（用 transform，不改原生 frame，避免与插件字号逻辑冲突）
    if ([mainLabel isKindOfClass:UIView.class]) {
        CGFloat lift = h * 0.17;
        CGAffineTransform want = CGAffineTransformMakeTranslation(0, -lift);
        if (!CGAffineTransformEqualToTransform(mainLabel.transform, want)) mainLabel.transform = want;
    }

    if (label.superview != key) [key addSubview:label];
}
