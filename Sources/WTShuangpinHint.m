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

    UILabel *label = objc_getAssociatedObject(key, &WTSHLabelKey);
    if (!text.length) {
        if (label.superview) [label removeFromSuperview];
        objc_setAssociatedObject(key, &WTSHTextKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return;
    }

    NSString *cached = objc_getAssociatedObject(key, &WTSHTextKey);
    BOOL textChanged = ![cached isEqualToString:text];

    if (!label) {
        label = [UILabel new];
        label.userInteractionEnabled = NO;
        label.backgroundColor = UIColor.clearColor;
        label.lineBreakMode = NSLineBreakByClipping;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.45;
        label.textAlignment = NSTextAlignmentCenter;
        objc_setAssociatedObject(key, &WTSHLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (textChanged) {
        label.text = text;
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

    CGFloat size = [settings[WTShuangpinHintSize] doubleValue];
    if (size < 6 || size > 14) size = 9;
    UIFont *font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    if (![label.font isEqual:font]) label.font = font;

    // 角标放在键帽右上角，避开中央主字母（等你真机验证后可微调系数）
    CGRect bounds = key.bounds;
    CGFloat w = CGRectGetWidth(bounds), h = CGRectGetHeight(bounds);
    CGFloat labelW = w * 0.72;
    CGFloat labelH = h * 0.34;
    CGFloat x = (w - labelW) / 2;
    CGFloat y = h * 0.06;
    CGRect frame = CGRectMake(x, y, labelW, labelH);
    if (!CGRectEqualToRect(label.frame, frame)) label.frame = frame;

    if (label.superview != key) [key addSubview:label];
}
