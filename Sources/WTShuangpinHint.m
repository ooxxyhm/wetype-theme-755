#import "WTShuangpinHint.h"
#import "WTTheme.h"
#import <objc/runtime.h>
#import <objc/message.h>

// 注意：WTShuangpinEnabled / WTShuangpinScheme / WTShuangpinFullLabel /
// WTShuangpinHintSize 四个常量在 WTThemeModel.m 中定义，此处经 WTTheme.h 引用即可。

// ── 关联对象 key ────────────────────────────────────────────────────────
// v9 架构：字母与双拼提示合并进「同一个 label 的富文本」，物理上无法分离。
// 不再创建独立角标 label，也不再用 transform 移动主字母 —— 微信无论用什么路径
// （setTitle/setUpTitle/视图复用/直接改 frame、center、layer）重置字母，字母与
// 提示都作为同一段 attributedText 的两行一起被摆布，永远不会出现「重合」。
static char WTSHComposedKey;       // key -> 是否由本功能接管了 label 富文本
static char WTSHSubLabelHiddenKey; // key -> subLabel 原始 hidden 状态（NSNumber）
static char WTSHOrigFontKey;       // key -> 接管前主字母的原始 UIFont（还原时避免用被压小的字号）
static char WTSHOrigColorKey;      // key -> 接管前主字母的原始 UIColor

// 微信输入法面板类型（见 WTKeyAppearancePreview.m 的面板表）：
// 1=拼音9键 2=数字9键 3=数字26键 4=英文26键 5=中文26键拼音 6=手写
// 7=中文符号 8=英文符号 9=更多符号 10=数字键盘 11=五笔 15=笔画。
// 注意：双拼并非独立面板项——它复用拼音键盘，切换双拼后 key 祖先的 layout.panelType
// 可能变成其它值或读不到（NSNotFound）。因此采用“排除法”：只屏蔽明确的非字母/非中文
// 面板，其余（含双拼）一律显示角标。读不到 panelType 时保守放行，确保双拼不被误挡。
static BOOL WTSHIsNonChinesePanel(NSInteger panel) {
    if (panel == NSNotFound) return NO;   // 读不到 → 放行（双拼面板层级可能不同）
    return panel == 1 ||  // 拼音 9 键
           panel == 2 ||  // 数字 9 键
           panel == 3 ||  // 数字 26 键
           panel == 4 ||  // 英文 26 键
           panel == 6 ||  // 手写
           panel == 7 ||  // 中文符号
           panel == 8 ||  // 英文符号
           panel == 9 ||  // 更多符号
           panel == 10 || // 数字键盘
           panel == 11 || // 五笔
           panel == 15;   // 笔画
}

// 读取对象的整数型属性（仅接受无参、返回整型的方法），失败返回 NSNotFound。
static NSInteger WTSHIntegerProperty(id object, SEL selector) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    char result[8] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return NSNotFound;
    method_getReturnType(method, result, sizeof(result));
    if (result[0] != 'q' && result[0] != 'Q' && result[0] != 'i' && result[0] != 'I') return NSNotFound;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(object, selector);
}

// 从按键的父视图向上找到所属面板，读取其 layout.panelType。
// 按键本身是面板的子视图，从 superview 起查找以避开按键自身 layout 属性的干扰。
static NSInteger WTSHPanelType(UIView *key) {
    SEL layoutSel = NSSelectorFromString(@"layout");
    SEL typeSel = NSSelectorFromString(@"panelType");
    for (UIView *view = key.superview; view; view = view.superview) {
        id layout = WTObject(view, layoutSel);
        if (!layout) continue;
        NSInteger kind = WTSHIntegerProperty(layout, typeSel);
        if (kind != NSNotFound) return kind;
    }
    return NSNotFound;
}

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
            @"R": @{@"s":@"r",  @"y":@"uan", @"alt":@"er"},
            @"T": @{@"s":@"t",  @"y":@"ue", @"alt":@"üe"},
            @"Y": @{@"s":@"y",  @"y":@"un", @"alt":@"ün"},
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
    // 分隔符用 "-" 而非 "·"：部分键盘字体不含间隔号，会渲染成方块（缺字形）。
    // 多个韵母仍用 "/" 连写在同一行，绝不拆行——拆行会因键帽高度不足被裁切。
    // 完整模式：声母+韵母都写出（如 Q → q-iu，U → sh-u）
    if (full) {
        if (!s.length) return finals.length ? finals : nil;
        return finals.length ? [NSString stringWithFormat:@"%@-%@", s, finals] : s;
    }
    // 智能模式：单声母与字母同形时省略，只留韵母；双声母键单独标出
    BOOL single = s.length == 1 && [s caseInsensitiveCompare:key] == NSOrderedSame;
    if (!single && s.length) {
        return finals.length ? [NSString stringWithFormat:@"%@-%@", s, finals] : s;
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

// 读取当前 attributedText（对象未必是 UILabel 子类，用 respondsToSelector 保护）。
static NSAttributedString *WTSHCurrentText(id label) {
    SEL sel = @selector(attributedText);
    if (![label respondsToSelector:sel]) return nil;
    id value = ((id (*)(id, SEL))objc_msgSend)(label, sel);
    return [value isKindOfClass:NSAttributedString.class] ? value : nil;
}

// 读取主题文字色；未启用主题时用系统文字色。
static UIColor *WTSHHintColor(UIView *key, NSDictionary *settings) {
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
    return tint ?: (dark ? UIColor.whiteColor : UIColor.blackColor);
}

// 从当前富文本首字符提取主字母的字体与颜色，作为字母行样式基准（延续主题字体设置）。
static UIFont *WTSHMainFont(id label, NSAttributedString *current) {
    UIFont *font = current.length ? [current attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
    if (![font isKindOfClass:UIFont.class] && [label respondsToSelector:@selector(font)]) {
        id value = ((id (*)(id, SEL))objc_msgSend)(label, @selector(font));
        if ([value isKindOfClass:UIFont.class]) font = value;
    }
    return [font isKindOfClass:UIFont.class] ? font : [UIFont systemFontOfSize:22];
}

static UIColor *WTSHMainColor(id label, NSAttributedString *current, UIColor *fallback) {
    UIColor *color = current.length ? [current attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] : nil;
    if (![color isKindOfClass:UIColor.class] && [label respondsToSelector:@selector(textColor)]) {
        id value = ((id (*)(id, SEL))objc_msgSend)(label, @selector(textColor));
        if ([value isKindOfClass:UIColor.class]) color = value;
    }
    return [color isKindOfClass:UIColor.class] ? color : fallback;
}

// 构造合并富文本：第一行主字母，第二行双拼提示（一行内主韵母+备选韵母）。
// v11：单行连写（v10）塞不下长韵母（ong/iong、iang/uang 缩到 7pt 仍超 40pt 键帽宽）；
// 三行分行（v9）又超过约 33pt 键帽高被裁。故采用"字母 18pt + 提示单行内联"：
// 主韵母用设置字号，备选韵母用约 0.72 倍小字跟在后面（如 ong + 小字 iong）。
// 这样 iang/uang 宽约 22+11=33pt < 40pt，总高约 20+11=31pt < 33pt，宽高都放得下，
// 且字母只从 22pt 缩到 18pt，视觉上仍是主视觉。
static NSAttributedString *WTSHComposeText(NSString *letter, NSString *text,
                                           UIFont *mainFont, UIColor *mainColor,
                                           UIColor *tint, NSDictionary *settings) {
    NSMutableAttributedString *composed = [NSMutableAttributedString new];

    // 字母行：保留主题字体家族，字号压到 ≤18pt（22→18，仍是最大视觉元素）。
    UIFont *base = [mainFont isKindOfClass:UIFont.class] ? mainFont : [UIFont systemFontOfSize:22];
    CGFloat letterSize = base.pointSize;
    if (letterSize > 18) letterSize = 18;
    if (letterSize < 13) letterSize = 13;
    UIFont *letterFont = [base fontWithSize:letterSize] ?: [UIFont systemFontOfSize:letterSize weight:UIFontWeightRegular];

    NSMutableParagraphStyle *mainStyle = [NSMutableParagraphStyle new];
    mainStyle.alignment = NSTextAlignmentCenter;
    mainStyle.lineBreakMode = NSLineBreakByClipping;
    mainStyle.lineSpacing = 0;
    mainStyle.minimumLineHeight = 20;
    mainStyle.maximumLineHeight = 20;
    NSDictionary *mainAttrs = @{
        NSFontAttributeName: letterFont,
        NSForegroundColorAttributeName: mainColor ?: tint,
        NSParagraphStyleAttributeName: mainStyle,
    };
    [composed appendAttributedString:[[NSAttributedString alloc] initWithString:letter attributes:mainAttrs]];

    // 提示行字号跟随设置（7~11pt），行高 11pt；总高 20+11=31pt < 键帽 33pt。
    CGFloat size = [settings[WTShuangpinHintSize] doubleValue];
    if (size < 7 || size > 11) size = 10;
    UIFont *hintFont = [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
    NSMutableParagraphStyle *hintStyle = [NSMutableParagraphStyle new];
    hintStyle.alignment = NSTextAlignmentCenter;
    hintStyle.lineBreakMode = NSLineBreakByClipping;
    hintStyle.lineSpacing = 0;
    hintStyle.minimumLineHeight = 11;
    hintStyle.maximumLineHeight = 11;
    NSDictionary *hintAttrs = @{
        NSFontAttributeName: hintFont,
        NSForegroundColorAttributeName: tint,
        NSParagraphStyleAttributeName: hintStyle,
    };
    NSArray<NSString *> *parts = [text componentsSeparatedByString:@"/"];
    // 备选韵母用更小字号，同一行内联，避免换行被裁。
    // 主段较长（如 iang/uang）时进一步压小备选段，保证整行塞进约 40pt 键帽宽。
    NSUInteger mainLen = parts.count ? parts[0].length : 0;
    CGFloat altScale = mainLen >= 4 ? 0.58 : 0.72;
    CGFloat altSize = MAX(5.5, size * altScale);
    UIFont *altFont = [UIFont systemFontOfSize:altSize weight:UIFontWeightSemibold];
    NSMutableDictionary *altAttrs = [hintAttrs mutableCopy];
    altAttrs[NSFontAttributeName] = altFont;

    [composed appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:hintAttrs]];
    for (NSUInteger i = 0; i < parts.count; i++) {
        NSString *part = parts[i];
        if (!part.length) continue;
        if (i > 0) [composed appendAttributedString:[[NSAttributedString alloc] initWithString:@"/" attributes:altAttrs]];
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:part attributes:(i > 0 ? altAttrs : hintAttrs)]];
    }
    return composed;
}

// 还原为只有主字母的单行富文本（关闭功能/切到非中文面板时）。
// 字体/色优先用接管前缓存的原始值，避免从被压小的 16pt 富文本提取导致字母回不去。
static void WTSHRestoreMainLabel(UIView *key, id label, NSString *letter, UIColor *fallback) {
    NSAttributedString *current = WTSHCurrentText(label);
    UIFont *cachedFont = objc_getAssociatedObject(key, &WTSHOrigFontKey);
    UIColor *cachedColor = objc_getAssociatedObject(key, &WTSHOrigColorKey);
    UIFont *font = [cachedFont isKindOfClass:UIFont.class] ? cachedFont : WTSHMainFont(label, current);
    UIColor *color = [cachedColor isKindOfClass:UIColor.class] ? cachedColor : WTSHMainColor(label, current, fallback);
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = NSTextAlignmentCenter;
    style.lineBreakMode = NSLineBreakByClipping;
    NSMutableDictionary *attrs = [NSMutableDictionary dictionary];
    if (font) attrs[NSFontAttributeName] = font;
    if (color) attrs[NSForegroundColorAttributeName] = color;
    attrs[NSParagraphStyleAttributeName] = style;
    NSAttributedString *single = [[NSAttributedString alloc] initWithString:letter ?: @"" attributes:attrs];
    if ([label respondsToSelector:@selector(setAttributedText:)])
        ((void (*)(id, SEL, NSAttributedString *))objc_msgSend)(label, @selector(setAttributedText:), single);
    if ([label respondsToSelector:@selector(setNumberOfLines:)])
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(label, @selector(setNumberOfLines:), 1);
}

// 隐藏微信原生「上滑数字/符号」提示 subLabel，避免与字母/提示重合；记住原始状态。
static void WTSHHideSubLabel(UIView *key) {
    UIView *sub = WTObject(key, NSSelectorFromString(@"subLabel"));
    if (![sub isKindOfClass:UIView.class]) return;
    if (!objc_getAssociatedObject(key, &WTSHSubLabelHiddenKey))
        objc_setAssociatedObject(key, &WTSHSubLabelHiddenKey, @(sub.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!sub.hidden) sub.hidden = YES;
}

// 恢复 subLabel 到接管前的状态。
static void WTSHRestoreSubLabel(UIView *key) {
    NSNumber *orig = objc_getAssociatedObject(key, &WTSHSubLabelHiddenKey);
    UIView *sub = WTObject(key, NSSelectorFromString(@"subLabel"));
    if ([sub isKindOfClass:UIView.class] && orig) sub.hidden = orig.boolValue;
    objc_setAssociatedObject(key, &WTSHSubLabelHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 核心：在 WBKeyView 的布局/标题时机调用。字母与提示合并进同一个 label 富文本。
static void WTSHApply(UIView *key, NSDictionary *settings) {
    if (![key isKindOfClass:UIView.class]) return;

    BOOL enabled = [settings[WTShuangpinEnabled] boolValue];
    NSString *name = WTSHKeyName(key);
    id label = WTObject(key, NSSelectorFromString(@"label"));
    if (!label || ![label respondsToSelector:@selector(setAttributedText:)]) return;

    NSInteger panel = WTSHPanelType(key);
    BOOL allowedPanel = !WTSHIsNonChinesePanel(panel);
    BOOL shouldShow = enabled && allowedPanel && WTSHIsLetter(name);

    // 不满足显示条件：若本功能接管过，则还原字母与 subLabel；否则完全不干预。
    if (!shouldShow) {
        if ([objc_getAssociatedObject(key, &WTSHComposedKey) boolValue]) {
            WTSHRestoreMainLabel(key, label, name, WTSHHintColor(key, settings));
            WTSHRestoreSubLabel(key);
            objc_setAssociatedObject(key, &WTSHComposedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    NSString *text = WTShuangpinHintText(settings, name);
    if (!text.length) {
        if ([objc_getAssociatedObject(key, &WTSHComposedKey) boolValue]) {
            WTSHRestoreMainLabel(key, label, name, WTSHHintColor(key, settings));
            WTSHRestoreSubLabel(key);
            objc_setAssociatedObject(key, &WTSHComposedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    // 每次都重新注入，不依赖判重：微信视图复用会把富文本重置成单行字母，而字体美化
    // 模块也可能改写已注入的多行富文本；无条件重建保证字母行 + 提示行样式始终正确。
    // 主字母字体/色从当前富文本首字符提取，故重复注入不会丢失主题字体设置。
    NSAttributedString *current = WTSHCurrentText(label);

    UIColor *tint = WTSHHintColor(key, settings);
    UIFont *mainFont = WTSHMainFont(label, current);
    UIColor *mainColor = WTSHMainColor(label, current, tint);
    // 首次接管前缓存原始字体/色：此刻 current 仍是原生单行字母（原始字号）。
    // 之后 current 变成我们压到 16pt 的富文本，绝不能再覆盖缓存，否则还原时字母变小。
    if (![objc_getAssociatedObject(key, &WTSHComposedKey) boolValue]) {
        if ([mainFont isKindOfClass:UIFont.class])
            objc_setAssociatedObject(key, &WTSHOrigFontKey, mainFont, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([mainColor isKindOfClass:UIColor.class])
            objc_setAssociatedObject(key, &WTSHOrigColorKey, mainColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSAttributedString *composed = WTSHComposeText(name, text, mainFont, mainColor, tint, settings);

    ((void (*)(id, SEL, NSAttributedString *))objc_msgSend)(label, @selector(setAttributedText:), composed);
    if ([label respondsToSelector:@selector(setTextAlignment:)])
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(label, @selector(setTextAlignment:), NSTextAlignmentCenter);
    // 固定 2 行（字母 + 一行内联提示），提示含备选韵母时靠小字号同段显示，绝不换行。
    if ([label respondsToSelector:@selector(setNumberOfLines:)])
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(label, @selector(setNumberOfLines:), 2);
    if ([label respondsToSelector:@selector(setLineBreakMode:)])
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(label, @selector(setLineBreakMode:), NSLineBreakByClipping);
    if ([label respondsToSelector:@selector(setAdjustsFontSizeToFitWidth:)])
        ((void (*)(id, SEL, BOOL))objc_msgSend)(label, @selector(setAdjustsFontSizeToFitWidth:), NO);

    // 让 label 覆盖整个键帽，两行富文本自然垂直居中（字母在上、提示在下）。
    // 基于 key.bounds 计算，幂等；且本调用在 WTSizeLabel 之后执行，此处结果最终生效。
    // 用 UIView* 点语法读写 frame，让编译器生成正确的结构体返回调用（objc_msgSend.stret）。
    UIView *labelView = (UIView *)label;
    CGRect kb = key.bounds;
    if (!CGRectIsEmpty(kb)) {
        CGRect frame = CGRectMake(CGRectGetMinX(kb), CGRectGetMinY(kb),
                                  CGRectGetWidth(kb), CGRectGetHeight(kb));
        if (!CGRectEqualToRect(labelView.frame, frame)) labelView.frame = frame;
    }

    WTSHHideSubLabel(key);
    objc_setAssociatedObject(key, &WTSHComposedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void WTApplyShuangpinHint(UIView *key, NSDictionary *settings) {
    WTSHApply(key, settings);
}

void WTReassertShuangpinHint(UIView *key, NSDictionary *settings) {
    // 合并方案下无需“重新断言上移”：重新走一次注入即可，天然幂等。
    WTSHApply(key, settings);
}

// 兼容旧签名：字号布局曾为 transform 上移做 suspend/restore；合并方案不再使用
// transform，故返回 identity / 空操作，保证 WTKeyboard.m 无需改动即可安全运行。
CGAffineTransform WTShuangpinSuspendLabelTransform(UIView *label) {
    return CGAffineTransformIdentity;
}

void WTShuangpinRestoreLabelTransform(UIView *label, CGAffineTransform transform) {
}
