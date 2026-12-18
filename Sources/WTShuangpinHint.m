#import "WTShuangpinHint.h"
#import "WTTheme.h"
#import <objc/runtime.h>
#import <objc/message.h>

// 注意：WTShuangpinEnabled / WTShuangpinScheme / WTShuangpinFullLabel
// 三个常量在 WTThemeModel.m 中定义，此处经 WTTheme.h 引用即可。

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

// 构造合并富文本：字母行 + 提示区，跨键按行对齐（v15 修正单行提示贴底）。
//
// 背景：v14 让单韵母键的提示独占一个 24pt 行高，期望文字在该行内垂直居中，
// 但 UILabel/CoreText 不会把文字在「行高 > 字体自然行高」的行内居中——多余行高
// 被算在文字下方，于是提示贴到底边。改用「对称不可见占位行」精确定位：
//
//   - 双韵母键（R → uan/er）：字母(18) + 主韵母(12) + 备韵母(12)，共 42pt，
//     两行提示中心分别在 y=24、y=36，中间位置 y=30。
//   - 单韵母键（Q → iu）：字母(18) + 占位(6) + 提示(12) + 占位(6)，共 42pt，
//     提示行中心 = 18+6+6 = y=30，正好对齐双韵母键两行提示的正中间。
//
// 占位行用「零宽空格 U+200B」+ 6pt 行高，不显示任何字符、只占高度；提示行 12pt
// 接近 11pt 字体的自然行高，文字不会贴底。三者总高均为 42pt，label 等高垂直居中
// 后，字母行对字母行、提示对提示，完全对齐。
static NSAttributedString *WTSHComposeText(NSString *letter, NSString *text,
                                           UIFont *mainFont, UIColor *mainColor,
                                           UIColor *tint) {
    NSMutableAttributedString *composed = [NSMutableAttributedString new];

    // 通用段落样式工厂：水平居中、裁行、固定行高。
    NSMutableParagraphStyle * (^style)(CGFloat) = ^NSMutableParagraphStyle *(CGFloat lh) {
        NSMutableParagraphStyle *s = [NSMutableParagraphStyle new];
        s.alignment = NSTextAlignmentCenter;
        s.lineBreakMode = NSLineBreakByClipping;
        s.lineSpacing = 0;
        s.minimumLineHeight = lh;
        s.maximumLineHeight = lh;
        return s;
    };

    // 字母行：保留主题字体家族，字号 16pt，行高 18。
    UIFont *base = [mainFont isKindOfClass:UIFont.class] ? mainFont : [UIFont systemFontOfSize:22];
    UIFont *letterFont = [base fontWithSize:16] ?: [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    NSDictionary *mainAttrs = @{
        NSFontAttributeName: letterFont,
        NSForegroundColorAttributeName: mainColor ?: tint,
        NSParagraphStyleAttributeName: style(18),
    };
    // 提示行：固定 11pt、行高 12；占位行：零宽空格、行高 6。
    UIFont *hintFont = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    NSDictionary *hintAttrs = @{
        NSFontAttributeName: hintFont,
        NSForegroundColorAttributeName: tint,
        NSParagraphStyleAttributeName: style(12),
    };
    NSDictionary *gapAttrs = @{
        NSFontAttributeName: hintFont,
        NSForegroundColorAttributeName: tint,
        NSParagraphStyleAttributeName: style(6),
    };
    NSString *gap = @"\u200B"; // 零宽空格：不显示，只占行高

    NSArray<NSString *> *parts = [text componentsSeparatedByString:@"/"];
    NSString *primary = parts.count > 0 ? parts[0] : @"";
    NSString *alternate = parts.count > 1 ? parts[1] : @"";
    BOOL dual = alternate.length > 0;

    // 字母行 + 换行（换行归属字母段落，行高 18）。
    [composed appendAttributedString:[[NSAttributedString alloc] initWithString:letter attributes:mainAttrs]];
    [composed appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:mainAttrs]];

    if (dual) {
        // 双韵母：主韵母(12) + 换行 + 备韵母(12)，总高 18+12+12=42。
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:primary attributes:hintAttrs]];
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:hintAttrs]];
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:alternate attributes:hintAttrs]];
    } else {
        // 单韵母：占位(6) + 提示(12) + 占位(6)，总高 18+6+12+6=42，提示中心 y=30。
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:gap attributes:gapAttrs]];
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:gapAttrs]];
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:primary attributes:hintAttrs]];
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:hintAttrs]];
        [composed appendAttributedString:[[NSAttributedString alloc] initWithString:gap attributes:gapAttrs]];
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
    NSAttributedString *composed = WTSHComposeText(name, text, mainFont, mainColor, tint);

    ((void (*)(id, SEL, NSAttributedString *))objc_msgSend)(label, @selector(setAttributedText:), composed);
    if ([label respondsToSelector:@selector(setTextAlignment:)])
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(label, @selector(setTextAlignment:), NSTextAlignmentCenter);
    // 单韵母键为 4 行（字母 + 占位 + 提示 + 占位），双韵母键为 3 行；
    // numberOfLines 取 4 保证单韵母键的下方占位行不被裁，从而提示位置精确对齐。
    if ([label respondsToSelector:@selector(setNumberOfLines:)])
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(label, @selector(setNumberOfLines:), 4);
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
