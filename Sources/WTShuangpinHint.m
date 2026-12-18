#import "WTShuangpinHint.h"
#import "WTTheme.h"
#import <objc/runtime.h>
#import <objc/message.h>

// 注意：WTShuangpinEnabled / WTShuangpinScheme / WTShuangpinFullLabel /
// WTShuangpinHintSize 四个常量在 WTThemeModel.m 中定义，此处经 WTTheme.h 引用即可。

static char WTSHLabelKey;
static char WTSHTextKey;
static char WTSHSubLabelHiddenKey;
static char WTSHRaisedKey;       // 标记主字母已被本功能 transform 上移
static char WTSHWantTransformKey;// 存放本功能期望的上移 transform（NSValue）
static char WTSHSuspendKey;      // suspend 期间临时允许归位，避免与 hook 打架

// ── 持久锁 ────────────────────────────────────────────────────────────────
// 微信在键盘视图复用时会直接把字母 label 的 transform 重置为 identity，且该路径
// 不触发按键 layoutSubviews / setTitle —— 这是"收起再唤醒后字母掉回原位与角标重合"
// 的根因。仅靠补调用时机无法穷举重置点，故直接 hook 字母 label 所属类的 setTransform:：
// 只要该 label 被本功能上移过（有 want 值），任何对 identity 的设置都被强制还原，
// 让上移成为 label 自身不可被外部抹除的状态。suspend（字号布局临时归位）期间经
// WTSHSuspendKey 放行。
typedef void (*WTSetTransformIMP)(id, SEL, CGAffineTransform);
// 每个 label 类各存一份原始 IMP（class -> NSValue(IMP)），避免多类共用一个导致调用错实现。
static NSMutableDictionary<NSString *, NSValue *> *WTSHOrigByClass;

static void WTSHPatchedSetTransform(id self, SEL _cmd, CGAffineTransform transform) {
    if (![objc_getAssociatedObject(self, &WTSHSuspendKey) boolValue]) {
        NSValue *want = objc_getAssociatedObject(self, &WTSHWantTransformKey);
        if (want && CGAffineTransformIsIdentity(transform))
            transform = want.CGAffineTransformValue;
    }
    NSString *key = NSStringFromClass(object_getClass(self));
    WTSetTransformIMP original = (WTSetTransformIMP)[WTSHOrigByClass[key] pointerValue];
    if (original) original(self, _cmd, transform);
}

static void WTSHEnsureTransformHook(UIView *label) {
    if (![label isKindOfClass:UIView.class]) return;
    if (!WTSHOrigByClass) WTSHOrigByClass = [NSMutableDictionary new];
    Class cls = object_getClass(label);
    NSString *key = NSStringFromClass(cls);
    if (WTSHOrigByClass[key]) return;   // 该类已 hook
    Method method = class_getInstanceMethod(cls, @selector(setTransform:));
    if (!method) return;
    // 先记录"替换前实际会调用的实现"（继承时即父类实现），再用 class_replaceMethod
    // 仅在 cls 上装补丁。切勿用 class_addMethod + method_setImplementation 的组合：
    // addMethod 成功后 setImplementation 返回的 old IMP 就是补丁自身，会造成递归。
    IMP original = method_getImplementation(method);
    class_replaceMethod(cls, @selector(setTransform:), (IMP)WTSHPatchedSetTransform,
                        method_getTypeEncoding(method));
    WTSHOrigByClass[key] = [NSValue valueWithPointer:original];
}

// 主字母上移的统一实现：按当前 key 高度计算位移，安装持久锁 hook 并记下 want 值。
static void WTSHRaiseMainLabel(UIView *key, UIView *mainLabel) {
    if (![mainLabel isKindOfClass:UIView.class]) return;
    CGFloat h = CGRectGetHeight(key.bounds);
    if (h <= 0) return;
    CGFloat lift = h * 0.17;
    CGAffineTransform want = CGAffineTransformMakeTranslation(0, -lift);
    WTSHEnsureTransformHook(mainLabel);
    objc_setAssociatedObject(mainLabel, &WTSHWantTransformKey,
                             [NSValue valueWithCGAffineTransform:want], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!CGAffineTransformEqualToTransform(mainLabel.transform, want)) mainLabel.transform = want;
    objc_setAssociatedObject(mainLabel, &WTSHRaisedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

CGAffineTransform WTShuangpinSuspendLabelTransform(UIView *label) {
    // 只有被本功能上移过的 label 才归位；返回 identity 表示无需处理
    BOOL raised = [objc_getAssociatedObject(label, &WTSHRaisedKey) boolValue];
    if (!raised) return CGAffineTransformIdentity;
    CGAffineTransform t = label.transform;
    // 临时放行：suspend 期间 hook 不拦截 identity，字号布局拿到干净的 frame
    objc_setAssociatedObject(label, &WTSHSuspendKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    label.transform = CGAffineTransformIdentity;
    objc_setAssociatedObject(label, &WTSHSuspendKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return t;
}

void WTShuangpinRestoreLabelTransform(UIView *label, CGAffineTransform transform) {
    if (CGAffineTransformIsIdentity(transform)) return;  // suspend 未归位，无需还原
    label.transform = transform;
    objc_setAssociatedObject(label, &WTSHRaisedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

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
    UIView *mainLabel = WTObject(key, NSSelectorFromString(@"label"));
    UIView *subLabel = WTObject(key, NSSelectorFromString(@"subLabel"));

    // 排除法：英文/五笔/数字/符号/手写/笔画面板不显示，其余（中文拼音、双拼等）显示。
    // 双拼会改变面板内部状态，无法用 panel==5 命中，故只排除已知的非中文键盘。
    NSInteger panel = WTSHPanelType(key);
    BOOL allowedPanel = !WTSHIsNonChinesePanel(panel);
    NSString *text = (enabled && allowedPanel && WTSHIsLetter(name))
        ? WTShuangpinHintText(settings, name) : nil;
    UILabel *label = objc_getAssociatedObject(key, &WTSHLabelKey);

    if (!text.length) {
        if (label.superview) [label removeFromSuperview];
        objc_setAssociatedObject(key, &WTSHTextKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        // 恢复上移：仅在确实读到按键名时执行。name 尚未就绪（键盘初始化时序）时
        // 不干预 transform，避免把 layoutSubviews 刚设好的上移误清、导致字母掉回原位。
        if (name.length && [mainLabel isKindOfClass:UIView.class]) {
            // 先清 want 再归位，否则 setTransform: hook 会把 identity 拦截回上移值。
            objc_setAssociatedObject(mainLabel, &WTSHWantTransformKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!CGAffineTransformIsIdentity(mainLabel.transform)) mainLabel.transform = CGAffineTransformIdentity;
            objc_setAssociatedObject(mainLabel, &WTSHRaisedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        // 恢复原生上滑数字/符号提示（subLabel）到原状态
        NSNumber *wasHidden = objc_getAssociatedObject(key, &WTSHSubLabelHiddenKey);
        if (wasHidden && [subLabel isKindOfClass:UIView.class])
            subLabel.hidden = wasHidden.boolValue;
        objc_setAssociatedObject(key, &WTSHSubLabelHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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

    // 主字母上移到键帽上半区，给下方角标腾空间（用 transform，不改原生 frame）。
    // 打标记供字号布局在读写 frame 前后临时归位，避免 transform 污染 frame 导致字母漂移回位。
    WTSHRaiseMainLabel(key, mainLabel);

    // 隐藏原生上滑数字/符号提示（subLabel），避免与字母、角标重叠。
    // 记住原始 hidden 状态，切到英文面板/关闭功能时恢复。
    if ([subLabel isKindOfClass:UIView.class] && !subLabel.hidden) {
        if (!objc_getAssociatedObject(key, &WTSHSubLabelHiddenKey))
            objc_setAssociatedObject(key, &WTSHSubLabelHiddenKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        subLabel.hidden = YES;
    }

    if (label.superview != key) [key addSubview:label];
}

void WTReassertShuangpinHint(UIView *key, NSDictionary *settings) {
    if (![key isKindOfClass:UIView.class]) return;
    if (![settings[WTShuangpinEnabled] boolValue]) return;

    // 关键保护：只有该键当前确实挂着双拼角标（=layoutSubviews 已判定要显示）时，
    // 才恢复被视图复用重置的上移。初始化早期角标尚未创建，绝不触碰 transform，
    // 从而避开 v5 那种「name 未就绪误清上移 → 开局重合」的回归。
    UILabel *label = objc_getAssociatedObject(key, &WTSHLabelKey);
    if (!label || label.superview != key) return;

    UIView *mainLabel = WTObject(key, NSSelectorFromString(@"label"));
    WTSHRaiseMainLabel(key, mainLabel);

    // 同步恢复上滑数字/符号提示的隐藏状态（复用时也可能被还原为可见）
    UIView *subLabel = WTObject(key, NSSelectorFromString(@"subLabel"));
    if ([subLabel isKindOfClass:UIView.class] && !subLabel.hidden) {
        if (!objc_getAssociatedObject(key, &WTSHSubLabelHiddenKey))
            objc_setAssociatedObject(key, &WTSHSubLabelHiddenKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        subLabel.hidden = YES;
    }
}
