#import <sys/stat.h>
#import "WTTheme.h"
#import "WTKeyLayout.h"
#import "WTShuangpinHint.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>
#import <notify.h>
#import <errno.h>
#import <fcntl.h>
#import <unistd.h>

static NSDictionary *WTCurrent;
static NSDictionary *WTLastReadSettings;
static struct stat WTLastReadSettingsFile;
static __weak UIViewController *WTKeyboardController;
static void (*WTOriginalKeyboardAppear)(id, SEL, BOOL);
static void (*WTOriginalKeyLayout)(id, SEL);
static void (*WTOriginalReturnStyle)(id, SEL);
static NSString *(*WTOriginalReturnText)(id, SEL);
static Class WTReturnKeyClass;
static void (*WTOriginalToolbarAppearance)(id, SEL);
static void (*WTOriginalInputLayout)(id, SEL);
static void (*WTOriginalBottomPanelAnimating)(UIView *, SEL, BOOL);
static BOOL WTKeyboardViewFlag(id view, SEL selector);
static void (*WTOriginalControlCenterLayout)(UIView *, SEL);
static void (*WTOriginalLogoHidden)(UIButton *, SEL, BOOL);
static void (*WTOriginalLogoAlpha)(UIButton *, SEL, CGFloat);
static __weak UIButton *WTMainLogoButton;
static BOOL (*WTOriginalButtonPointInside)(UIButton *, SEL, CGPoint, UIEvent *);
static char WTNativeRadiusKey;
static __weak UIView *WTInputRoot;
static dispatch_source_t WTSettingsObserver;
static __weak UIView *WTLastAppliedRoot;
static NSDictionary *WTLastAppliedSettings;
static NSUInteger WTLastAppliedKeyCount;
static __weak UIViewController *WTAppearingController;
static NSDictionary<NSValue *, NSArray *> *WTPreAppearanceViews;
static BOOL WTPreAppearanceEditing;
static NSCache<NSArray *, UIImage *> *WTRenderedIconCache;
static void (*WTOriginalDidDisappear)(id, SEL, BOOL);
static void (*WTOriginalDidAppear)(id, SEL, BOOL);
static void WTObserveVisibleSettings(void);
static void WTReloadKeyboard(NSString *trigger, BOOL liveOnly);
static BOOL WTLayoutEditing;
static id (*WTOriginalBackground)(id, SEL);
static id (*WTOriginalForeground)(id, SEL);
static CGFloat (*WTOriginalItemRadius)(id, SEL);
static void (*WTOriginalSetTitle)(id, SEL, NSString *);
static void (*WTOriginalSetUpTitle)(id, SEL, NSString *);
static id (*WTOriginalTint)(id, SEL);
static id (*WTOriginalKeyShadowColor)(id, SEL);
static id (*WTOriginalSubTint)(id, SEL);
static void (*WTOriginalButtonLayout)(UIView *, SEL);
static void (*WTOriginalToolLayout)(UIView *, SEL);
static void (*WTOriginalButtonBackground)(UIButton *, SEL, UIColor *);
static void (*WTOriginalCandidateLayout)(UIView *, SEL);
static void (*WTOriginalCandidateText)(UIView *, SEL);
static void (*WTOriginalCandidateFocus)(UIView *, SEL);
static void (*WTOriginalCandidateCellLayout)(UIView *, SEL);
static void (*WTOriginalSplitCandidateLayout)(UIView *, SEL);
static CGFloat (*WTOriginalCandidateWidth)(id, SEL, id, NSDictionary *, CGFloat, CGFloat);
static Class WTCandidateViewClass;
static Class WTCandidateCellClass;
static Class WTKeyboardKeyClass;
static Class WTFunctionToolbarClass;
static char WTToolbarDiskKey;
static char WTToolbarDiskBaseKey;
static char WTNativeLogoImageKey;
static char WTLogoOverlayKey;
static char WTLogoHostOverlayKey;
static char WTLogoHighlightKey;
static char WTSpaceOverlayKey;
static char WTToolbarBackgroundImagesKey;
static void WTLayoutSpace(UIView *key);
static void WTToolbarButton(id view, NSString *slot);
static char WTCandidateBarKey;
static char WTCandidateBarBaseKey;
static char WTCandidateDecorationHiddenKey;
static char WTCandidateNativeFocusKey;
static char WTCandidateFontStampKey;
static char WTLabelSizeFrameKey;
static char WTCandidateFocusKey;
static id (*WTOriginalCandidateFont)(id, SEL);
static id (*WTOriginalIcon)(id, SEL);
static char WTMaskKey;
static char WTBaseTintKey;
static char WTPanelColorLayerKey;
static char WTKeyFontActiveKey;
static char WTLabelOriginalTextKey;
static char WTLabelStyledTextKey;
static char WTLabelFontSettingsKey;
static char WTPlainOriginalFontKey, WTPlainAppliedFontKey;
static char WTToolbarSlotKey;
static char WTToolbarOriginalImagesKey;
static char WTToolbarReplacementsKey;
static Class WTToolBarButtonClass;
static void (*WTOriginalSetButtonImage)(UIButton *, SEL, UIImage *, UIControlState);
static UIButton *(*WTOriginalLogoFactory)(id, SEL);
static char WTReturnImageKey;
static char WTNativeReturnHiddenKey;

static BOOL WTOn(void) { return [WTCurrent[WTEnabled] boolValue]; }

static BOOL WTDark(id object) {
    return [object isKindOfClass:UIView.class] &&
           ((UIView *)object).traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

static UIColor *WTTintForView(id view) {
    return WTThemeColor(WTCurrent, WTDark(view), @"text");
}

static NSString *WTKeyName(id key) {
    id item = WTObject(key, NSSelectorFromString(@"item"));
    id config = WTObject(item, NSSelectorFromString(@"config"));
    id name = WTObject(config, NSSelectorFromString(@"name"));
    if (![name isKindOfClass:NSString.class]) return nil;
    NSString *value = [[name stringByTrimmingCharactersInSet:
                        [NSCharacterSet characterSetWithCharactersInString:@"[]"]] uppercaseString];
    return [value hasPrefix:@"KEY_"] ? [value substringFromIndex:4] : value;
}

static BOOL WTHighlighted(id view) {
    if ([view isKindOfClass:UIControl.class]) return [(UIControl *)view isHighlighted];
    SEL selector = NSSelectorFromString(@"isHighlighted");
    Method m = class_getInstanceMethod(object_getClass(view), selector);
    char result[4] = {0};
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    method_getReturnType(m, result, sizeof(result));
    if (result[0] != 'B' && result[0] != 'c') return NO;
    return ((BOOL (*)(id, SEL))method_getImplementation(m))(view, selector);
}

static NSInteger WTShiftIndex(id key) {
    SEL state = NSSelectorFromString(@"keyStyleIndex");
    if (![key respondsToSelector:state]) return -1;
    Method method = class_getInstanceMethod(object_getClass(key), state);
    char type[4] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return -1;
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'q' && type[0] != 'Q') return -1;
    return ((NSInteger (*)(id, SEL))method_getImplementation(method))(key, state);
}

static NSString *WTFunctionSlot(id key) {
    return WTKeyFunctionSlot(WTKeyName(key));
}

static UIColor *WTKeySpecificColor(UIView *key, NSString *role) {
    if (![WTCurrent[WTKeyColorMode] boolValue]) return nil;
    BOOL dark = WTDark(key);
    NSString *individual = WTKeyIndividualColorKey(key, WTCurrent[WTCustomColors], dark, role);
    return (individual ? WTColorFromComponents(WTCurrent[WTCustomColors][individual]) : nil) ?:
        WTElementColor(WTCurrent, dark, WTFunctionSlot(key), role);
}

static UIColor *WTKeySpecificTint(UIView *key) {
    return WTOn() ? WTKeySpecificColor(WTKeyColorSource(key), @"tint") : nil;
}

static UIColor *WTKeyFillOverride(id key) {
    if (!WTOn() || !WTKeyName(key).length) return nil;
    UIView *source = WTKeyColorSource(key);
    NSString *slot = WTFunctionSlot(source);
    BOOL mainKey = !slot || [slot isEqual:@"space"];
    BOOL pressed = WTHighlighted(key);
    BOOL dark = WTDark(key);
    UIColor *specific = WTKeySpecificColor(source, pressed ? @"pressed" : @"fill");
    return specific ?: WTThemeColor(WTCurrent, dark, pressed ? @"pressed" : mainKey ? @"letter" : @"function");
}

static UIColor *WTBackground(id key, SEL selector) {
    return WTKeyFillOverride(key) ?: WTOriginalBackground(WTOn() ? WTKeyColorSource(key) : key, selector);
}

static UIColor *WTKeyShadowColor(UIView *key, SEL selector) {
    return WTHasCustomKeyShadow(key) ? UIColor.clearColor : WTOriginalKeyShadowColor(key, selector);
}

static UIImage *WTForeground(id key, SEL selector) {
    UIColor *fill = WTKeyFillOverride(key);
    if (fill && CGColorGetAlpha(fill.CGColor) < 1.0) return nil;
    return WTOriginalForeground(key, selector);
}

static CGFloat WTItemRadius(id item, SEL selector) {
    return WTOn() ? [WTCurrent[WTRadius] doubleValue] : WTOriginalItemRadius(item, selector);
}

static UIColor *WTTextTint(id key, SEL selector) {
    UIView *source = WTOn() ? WTKeyColorSource(key) : key;
    UIColor *original = WTOriginalTint(source, selector);
    return WTOn() ? (WTKeySpecificColor(source, @"tint") ?: (original ? WTTintForView(key) : nil) ?: original) : original;
}

static UIColor *WTSubTextTint(id key, SEL selector) {
    UIView *source = WTOn() ? WTKeyColorSource(key) : key;
    return (WTOn() ? WTKeySpecificColor(source, @"tint") : nil) ?: WTOriginalSubTint(source, selector);
}

static NSString *WTNativeReturnState(id key) {
    SEL title = NSSelectorFromString(@"mainTextForCurrentState");
    return WTReturnKeyClass && [key isKindOfClass:WTReturnKeyClass] && WTOriginalReturnText ?
        WTReturnStateForTitle(WTOriginalReturnText(key, title)) : nil;
}

static void WTStylePlainLabel(UILabel *label, NSDictionary *fontPrefs, BOOL fontActive, NSNumber *size, UIColor *tint) {
    UIFont *current = label.font;
    UIFont *applied = objc_getAssociatedObject(label, &WTPlainAppliedFontKey);
    UIFont *original = [current isEqual:applied] ? objc_getAssociatedObject(label, &WTPlainOriginalFontKey) : current;
    UIFont *font = fontActive ? WTThemeFont(fontPrefs, original) : original;
    if (size) font = [font fontWithSize:size.doubleValue];
    if (font && ![current isEqual:font]) label.font = font;
    BOOL styled = font && ![font isEqual:original];
    objc_setAssociatedObject(label, &WTPlainOriginalFontKey, styled ? original : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &WTPlainAppliedFontKey, styled ? font : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (tint) label.textColor = tint;
}

static void WTStyleLabel(id label, NSDictionary *fontPrefs, NSNumber *pointSize, UIColor *tint) {
    SEL setText = @selector(setAttributedText:);
    if (![label respondsToSelector:setText]) return;
    NSAttributedString *displayed = WTObject(label, @selector(attributedText));
    BOOL fontActive = WTOn() && ([fontPrefs[WTFont] integerValue] != 0 || [fontPrefs[WTFontAsset] count] > 0);
    if (![displayed isKindOfClass:NSAttributedString.class] || !displayed.length) {
        if ([label isKindOfClass:UILabel.class]) WTStylePlainLabel(label, fontPrefs, fontActive, pointSize, tint);
        return;
    }

    NSAttributedString *previous = objc_getAssociatedObject(label, &WTLabelStyledTextKey);
    BOOL previouslyStyled = [previous isEqualToAttributedString:displayed];
    BOOL enabled = fontActive || pointSize || tint;
    NSArray *options = enabled ? @[fontPrefs[WTFont] ?: @0, fontPrefs[WTFontAsset] ?: @{},
                                   pointSize ?: @0, tint ?: NSNull.null, fontPrefs[WTRevision] ?: @"",
                                   @([fontPrefs[WTFontAsset] count] ? WTThemeFontGeneration() : 0)] : nil;
    if (previouslyStyled && [options isEqual:objc_getAssociatedObject(label, &WTLabelFontSettingsKey)]) return;
    if (!enabled && !previouslyStyled) return;
    NSAttributedString *original = previouslyStyled ? objc_getAssociatedObject(label, &WTLabelOriginalTextKey) : displayed;
    original = original ?: displayed;
    NSMutableAttributedString *styled = enabled ? [original mutableCopy] : nil;
    NSRange all = NSMakeRange(0, original.length);
    if (fontActive || pointSize) {
        UIFont *labelFont = WTObject(label, @selector(font));
        [original enumerateAttribute:NSFontAttributeName inRange:all options:0
                         usingBlock:^(id value, NSRange range, __unused BOOL *stop) {
            UIFont *base = [value isKindOfClass:UIFont.class] ? value : labelFont;
            if (![base isKindOfClass:UIFont.class]) return;
            UIFont *font = fontActive ? WTThemeFont(fontPrefs, base) : base;
            if (pointSize) font = [font fontWithSize:pointSize.doubleValue];
            if (font && ![font isEqual:value]) [styled addAttribute:NSFontAttributeName value:font range:range];
        }];
    }
    if (tint) [styled addAttribute:NSForegroundColorAttributeName value:tint range:all];
    NSAttributedString *result = styled ?: original;
    if (![result isEqualToAttributedString:displayed])
        ((void (*)(id, SEL, NSAttributedString *))objc_msgSend)(label, setText, result);

    BOOL changed = styled && ![styled isEqualToAttributedString:original];
    objc_setAssociatedObject(label, &WTLabelOriginalTextKey, changed ? original : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(label, &WTLabelStyledTextKey, changed ? result : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(label, &WTLabelFontSettingsKey, changed ? options : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTSizeLabelCore(UIView *label, UIView *key, NSNumber *pointSize, BOOL hint);

// 双拼角标会把主字母用 transform 上移；transform 非 identity 时 label.frame
// 是"变换后的包围盒"，若被字号逻辑当作原始 frame 缓存，字母会漂移回原位与角标重合。
// 计算前后 suspend/restore 归位 transform，保证这里始终基于干净的 frame 工作。
static void WTSizeLabel(UIView *label, UIView *key, NSNumber *pointSize, BOOL hint) {
    CGAffineTransform raised = WTShuangpinSuspendLabelTransform(label);
    WTSizeLabelCore(label, key, pointSize, hint);
    WTShuangpinRestoreLabelTransform(label, raised);
}

static void WTSizeLabelCore(UIView *label, UIView *key, NSNumber *pointSize, BOOL hint) {
    if (![label isKindOfClass:UIView.class] || !label.superview) return;
    NSArray<NSValue *> *frames = objc_getAssociatedObject(label, &WTLabelSizeFrameKey);
    CGRect current = label.frame;
    CGRect native = frames && CGRectEqualToRect(current, frames[1].CGRectValue) ? frames[0].CGRectValue : current;
    if (!pointSize) {
        if (frames) label.frame = native;
        objc_setAssociatedObject(label, &WTLabelSizeFrameKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSAttributedString *text = WTObject(label, @selector(attributedText));
    CGSize fit = [text isKindOfClass:NSAttributedString.class] && text.length ? text.size : label.intrinsicContentSize;
    if (fit.width <= 0 || fit.height <= 0) return;
    CGFloat maximum = MAX(0, CGRectGetWidth(key.bounds) - 4);
    CGFloat width = MIN(maximum, MAX(CGRectGetWidth(native), ceil(fit.width) + 2));
    CGFloat height = MIN(CGRectGetHeight(key.bounds), MAX(CGRectGetHeight(native), ceil(fit.height) + 2));
    CGPoint center = CGPointMake(CGRectGetMidX(native), CGRectGetMidY(native));
    if (!hint && !CGRectGetWidth(native)) center = [key convertPoint:CGPointMake(
        CGRectGetMidX(key.bounds), CGRectGetMidY(key.bounds)) toView:label.superview];
    CGRect drawn = CGRectMake(center.x - width / 2, center.y - height / 2, width, height);
    label.frame = drawn;
    objc_setAssociatedObject(label, &WTLabelSizeFrameKey,
                             @[[NSValue valueWithCGRect:native], [NSValue valueWithCGRect:drawn]],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTObserveLabelFont(id label, NSString *slot) {
    if (!slot) return;
    NSAttributedString *native = objc_getAssociatedObject(label, &WTLabelOriginalTextKey) ?:
        WTObject(label, @selector(attributedText));
    UIFont *font = native.length ? [native attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
    if (![font isKindOfClass:UIFont.class]) font = WTObject(label, @selector(font));
    if ([font isKindOfClass:UIFont.class]) WTObserveAppearance(slot, @{@"textSize":@(font.pointSize)}, nil);
}

static void WTStyleKeyLabels(UIView *key) {
    BOOL enabled = WTOn();
    BOOL wasStyled = objc_getAssociatedObject(key, &WTKeyFontActiveKey) != nil;
    NSString *state = WTNativeReturnState(key);
    NSString *name = WTKeyName(key);
    NSString *returnSlot = state.length ? [@"return." stringByAppendingString:state] : nil;
    if (returnSlot) {
        WTObserveLabelFont(WTObject(key, NSSelectorFromString(@"label")), returnSlot);
    } else if ([name isEqual:@"A"]) {
        WTObserveLabelFont(WTObject(key, NSSelectorFromString(@"label")), @"glyph.letter");
        WTObserveLabelFont(WTObject(key, NSSelectorFromString(@"subLabel")), @"glyph.hint");
    } else if ([name isEqual:@"1"]) {
        WTObserveLabelFont(WTObject(key, NSSelectorFromString(@"label")), @"glyph.symbol");
    }
    if (!enabled && !wasStyled) return;

    NSDictionary *fontPrefs = WTCurrent;
    if (enabled && state.length) {
        NSInteger font = [WTReturnPreferences(WTCurrent, state)[@"font"] integerValue];
        if (font >= 1 && font <= 3) fontPrefs = @{WTFont:@(font - 1)};
    }
    NSNumber *mainSize = nil;
    NSNumber *hintSize = nil;
    if (enabled) {
        NSString *slot = WTFunctionSlot(key);
        if (state.length) {
            mainSize = WTElementMetric(WTCurrent, returnSlot, @"textSize");
        } else if (!slot || [slot isEqual:@"comma"]) {
            BOOL letter = name.length == 1 && [name characterAtIndex:0] >= 'A' && [name characterAtIndex:0] <= 'Z';
            mainSize = WTElementMetric(WTCurrent, letter ? @"glyph.letter" : @"glyph.symbol", @"textSize");
        }
        hintSize = WTElementMetric(WTCurrent, @"glyph.hint", @"textSize");
    }
    BOOL style = enabled && (mainSize || hintSize || [fontPrefs[WTFont] integerValue] ||
                             [fontPrefs[WTFontAsset] count] || [WTCurrent[WTFont] integerValue] ||
                             [WTCurrent[WTFontAsset] count]);
    if (!style && !wasStyled) return;
    UIView *main = WTObject(key, NSSelectorFromString(@"label"));
    UIView *hint = WTObject(key, NSSelectorFromString(@"subLabel"));
    WTStyleLabel(main, fontPrefs, mainSize, nil);
    WTStyleLabel(hint, WTCurrent, hintSize, nil);
    WTSizeLabel(main, key, mainSize, NO);
    WTSizeLabel(hint, key, hintSize, YES);
    objc_setAssociatedObject(key, &WTKeyFontActiveKey, style ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTSetTitle(id key, SEL selector, NSString *title) {
    WTOriginalSetTitle(key, selector, title);
    WTStyleKeyLabels(key);
    // 收起/唤醒走视图复用：微信重排字母、重置 transform，但不触发按键 layoutSubviews。
    // 保守版 reassert 仅在角标正显示时恢复上移，角标未创建时绝不干预（避免开局误清）。
    WTReassertShuangpinHint(key, WTCurrent);
}

static void WTSetUpTitle(id key, SEL selector, NSString *title) {
    WTOriginalSetUpTitle(key, selector, title);
    WTStyleKeyLabels(key);
    WTReassertShuangpinHint(key, WTCurrent);
}

static UIFont *WTCandidateFont(id view, SEL selector) {
    UIFont *original = WTOriginalCandidateFont(view, selector);
    return WTOn() ? WTThemeFont(WTCurrent, original) : original;
}

static UIImage *WTFitIcon(UIImage *image, CGSize size, CGFloat fraction, CGFloat limit) {
    if (!image || size.width < 4 || size.height < 4 || size.width > 120 || size.height > 120) return nil;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        CGFloat width = MIN(size.width * fraction, limit);
        CGFloat height = MIN(size.height * fraction, limit);
        CGFloat scale = MIN(width / image.size.width, height / image.size.height);
        CGSize fit = CGSizeMake(image.size.width * scale, image.size.height * scale);
        [image drawInRect:CGRectMake((size.width - fit.width) / 2, (size.height - fit.height) / 2,
                                     fit.width, fit.height)];
    }];
}

static NSCache<NSArray *, UIImage *> *WTKeyboardRenderedIcons(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        WTRenderedIconCache = [NSCache new];
        WTRenderedIconCache.countLimit = 32;
        WTRenderedIconCache.totalCostLimit = 2 * 1024 * 1024;
    });
    return WTRenderedIconCache;
}

static UIImage *WTKeyIcon(id key, SEL selector) {
    UIImage *original = WTOriginalIcon(key, selector);
    if (!WTOn() || ![original isKindOfClass:UIImage.class]) return original;
    NSString *name = WTKeyName(key);
    NSString *slot = nil;
    if ([name isEqualToString:@"DEL"]) {
        slot = WTHighlighted(key) ? @"deletePressed" : @"delete";
    } else if ([name isEqualToString:@"EMOTION"]) {
        slot = @"emoji";
    } else if ([name isEqualToString:@"CHANGE"]) {
        slot = @"language";
    } else if ([name isEqualToString:@"SWITCH"]) {
        slot = @"globe";
    } else if ([name isEqualToString:@"SHIFT"]) {
        NSInteger index = WTShiftIndex(key);
        if (index >= 0 && index < 3) {
            slot = @[@"shiftOff", @"shiftOn", @"capsLock"][index];
        }
    }
    UIImage *custom = WTThemeImage(WTCurrent, slot);
    if (!custom && [slot isEqualToString:@"deletePressed"]) custom = WTThemeImage(WTCurrent, @"delete");
    NSNumber *size = slot ? WTElementMetric(WTCurrent, slot, @"iconSize") : nil;
    CGFloat limit = size ? MIN(size.doubleValue, MIN(CGRectGetWidth([key bounds]), CGRectGetHeight([key bounds])) - 2) : 18;
    BOOL explicitSize = limit >= 4 && size != nil;
    UIColor *specific = WTKeySpecificTint(key);
    if (!custom && !explicitSize && !specific) return original;

    CGSize canvas = explicitSize ? CGSizeMake(limit, limit) : original.size;
    NSArray *cacheKey = @[original, custom ?: NSNull.null, @(original.renderingMode), @(explicitSize),
                          @(canvas.width), @(canvas.height), @(limit), specific ?: NSNull.null,
                          UITraitCollection.currentTraitCollection];
    NSCache<NSArray *, UIImage *> *cache = WTKeyboardRenderedIcons();
    UIImage *result = [cache objectForKey:cacheKey];
    if (result) return result;

    UIImage *rendered = WTFitIcon(custom, canvas, explicitSize ? 1 : 0.82, limit);
    result = rendered ?: (explicitSize ?
        [WTFitIcon(original, canvas, 1, limit) imageWithRenderingMode:original.renderingMode] : original) ?: original;
    if (specific) result = [result imageWithTintColor:specific renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (result && result != original) {
        [cache setObject:result forKey:cacheKey
                    cost:WTImageByteCost(result) + WTImageByteCost(original) + WTImageByteCost(custom)];
    }
    return result;
}

static NSString *WTCustomReturnText(id key, SEL selector) {
    NSString *original = WTOriginalReturnText(key, selector);
    if (!WTOn()) return original;
    NSDictionary *prefs = WTReturnPreferences(WTCurrent, WTReturnStateForTitle(original));
    NSString *text = prefs[@"text"];
    return [prefs[@"mode"] integerValue] == WTReturnCustomText && WTValidCaption(text) ? text : original;
}

static void WTUpdateReturnIcon(UIView *key) {
    UIImageView *overlay = objc_getAssociatedObject(key, &WTReturnImageKey);
    NSString *state = WTOn() ? WTNativeReturnState(key) : nil;
    BOOL imageMode = [WTReturnPreferences(WTCurrent, state)[@"mode"] integerValue] == WTReturnCustomImage;
    UIImage *custom = imageMode ? WTThemeImage(WTCurrent, WTReturnIconSlot(WTCurrent, state)) : nil;
    if (!overlay && !custom) return;
    UIView *label = WTObject(key, NSSelectorFromString(@"label"));
    if (![label isKindOfClass:UIView.class]) return;

    NSNumber *size = state.length ? WTElementMetric(WTCurrent, [@"return." stringByAppendingString:state], @"iconSize") : nil;
    CGFloat width = CGRectGetWidth(key.bounds) - 10;
    CGFloat height = MIN(size ? size.doubleValue : 22, CGRectGetHeight(key.bounds) - 4);
    if (!custom || width < 10 || height < 8) {
        if (overlay) {
            NSNumber *wasHidden = objc_getAssociatedObject(key, &WTNativeReturnHiddenKey);
            if (wasHidden) label.hidden = wasHidden.boolValue;
            [overlay removeFromSuperview];
            objc_setAssociatedObject(key, &WTReturnImageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(key, &WTNativeReturnHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    if (!overlay) {
        overlay = [UIImageView new];
        overlay.contentMode = UIViewContentModeScaleAspectFit;
        overlay.userInteractionEnabled = NO;
        overlay.accessibilityElementsHidden = YES;
        [key addSubview:overlay];
        objc_setAssociatedObject(key, &WTReturnImageKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(key, &WTNativeReturnHiddenKey, @(label.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    overlay.frame = CGRectMake(CGRectGetMidX(key.bounds) - width / 2,
                               CGRectGetMidY(key.bounds) - height / 2, width, height);
    UIColor *tint = WTKeySpecificTint(key);
    overlay.image = tint ? [custom imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal] : custom;
    overlay.alpha = label.alpha;
    label.hidden = YES;
}

static void WTReturnStyleChanged(UIView *key, SEL selector) {
    WTOriginalReturnStyle(key, selector);
    if (objc_getAssociatedObject(key, &WTReturnImageKey) || WTOn())
        [key setNeedsLayout];
}

static void WTKeyLayout(id key, SEL selector) {
    WTOriginalKeyLayout(key, selector);
    WTStyleKeyLabels(key);
    WTApplyShuangpinHint(key, WTCurrent);
    if (WTReturnKeyClass && [key isKindOfClass:WTReturnKeyClass]) WTUpdateReturnIcon(key);
    WTLayoutSpace(key);
    id candidate = WTObject(key, NSSelectorFromString(@"backgroundLayer"));
    if (![candidate isKindOfClass:CALayer.class]) return;
    CALayer *layer = candidate;
    NSNumber *nativeRadius = objc_getAssociatedObject(layer, &WTNativeRadiusKey);
    if (WTOn()) {
        if (!nativeRadius) objc_setAssociatedObject(layer, &WTNativeRadiusKey, @(layer.cornerRadius),
                                                    OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.cornerRadius = [WTCurrent[WTRadius] doubleValue];
    } else if (nativeRadius) {
        layer.cornerRadius = nativeRadius.doubleValue;
        objc_setAssociatedObject(layer, &WTNativeRadiusKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CAShapeLayer *mask = objc_getAssociatedObject(layer, &WTMaskKey);
    CGFloat gap = WTOn() ? [WTCurrent[WTGap] doubleValue] : 0;
    if (gap == 0) {
        if (mask && layer.mask == mask) layer.mask = nil;
        WTDecorateLayoutKey(key);
        return;
    }
    if ((layer.mask && layer.mask != mask) || CGRectGetWidth(layer.bounds) < 12 ||
        CGRectGetHeight(layer.bounds) < 12) {
        WTDecorateLayoutKey(key);
        return;
    }
    if (!mask) {
        mask = [CAShapeLayer layer];
        objc_setAssociatedObject(layer, &WTMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect visible = CGRectInset((CGRect){CGPointZero, layer.bounds.size}, gap, gap);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = layer.bounds;
    mask.path = [UIBezierPath bezierPathWithRoundedRect:visible
                           cornerRadius:[WTCurrent[WTRadius] doubleValue]].CGPath;
    layer.mask = mask;
    [CATransaction commit];
    WTDecorateLayoutKey(key);
}

static NSString *WTToolbarSlot(UIButton *button) {
    NSString *slot = objc_getAssociatedObject(button, &WTToolbarSlotKey);
    if (slot) return slot;
    if (!WTToolBarButtonClass || ![button isKindOfClass:WTToolBarButtonClass]) return nil;
    SEL selector = NSSelectorFromString(@"func");
    Method method = class_getInstanceMethod(object_getClass(button), selector);
    if (!method || strcmp(method_getTypeEncoding(method), "Q16@0:8") != 0) return nil;
    // Build 755 maps function 23 to icon_keybar_clipboard_24.
    NSUInteger function = ((NSUInteger (*)(id, SEL))objc_msgSend)(button, selector);
    return function == 23 ? @"clipboard" : [NSString stringWithFormat:@"toolbar.%lu", (unsigned long)function];
}

static BOOL WTIsLogoSlot(NSString *slot) {
    return [slot isEqual:@"brand"] || [slot isEqual:@"brandBack"];
}

static BOOL WTLogoUsesCaption(UIButton *button) {
    UIView *caption = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    return WTOn() && caption.superview != nil;
}

static BOOL WTToolbarState(NSString *slot, UIControlState state) {
    if ([slot isEqual:@"clipboard"] || WTIsLogoSlot(slot))
        return (state & ~(UIControlStateHighlighted | UIControlStateSelected)) == 0;
    return slot && (state == UIControlStateNormal || state == UIControlStateHighlighted);
}

static NSInteger WTLogoMode(void) {
    NSDictionary *style = WTCurrent[WTLogoKey];
    if (!style[@"mode"] && [WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) return 3;
    return [style[@"mode"] integerValue];
}

static UIImage *WTInvisibleToolbarImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)];
        image = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {}];
    });
    return image;
}

static UIImage *WTToolbarReplacement(UIButton *control, NSString *slot, UIImage *base, UIControlState state) {
    if (!WTOn() || !base) return nil;
    if (WTIsLogoSlot(slot) && WTLogoUsesCaption(control)) return WTInvisibleToolbarImage();
    if ([slot isEqual:@"brandBack"]) return nil;
    NSNumber *size = WTElementMetric(WTCurrent, slot, @"iconSize");
    UIImage *custom = WTThemeImage(WTCurrent, slot);
    UIColor *tint = nil;
    if ([slot isEqual:@"brand"]) {
        if (state & UIControlStateSelected) return nil;
        if (WTLogoMode() == 3) return WTInvisibleToolbarImage();
        if ([WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) custom = nil;
        tint = WTElementColor(WTCurrent, WTDark(control), slot, @"tint");
    }
    if (!custom && !size && !tint) return nil;

    NSCache<NSArray *, UIImage *> *cache = WTKeyboardRenderedIcons();
    CGFloat limit = size ? MIN(size.doubleValue, CGRectGetWidth(control.bounds) > 4 ?
                                            CGRectGetWidth(control.bounds) : 36) : 18;
    CGSize canvas = size ? CGSizeMake(limit, limit) : base.size;
    NSArray *dimensions = @[@(canvas.width), @(canvas.height), size ?: @0];
    NSArray *key = @[custom ?: base, dimensions, tint ?: NSNull.null];
    UIImage *image = [cache objectForKey:key];
    if (!image) {
        image = tint && !custom && !size ? base : WTFitIcon(custom ?: base, canvas, size ? 1 : 0.81, limit);
        if (tint) image = [image imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
        else if (!custom) image = [image imageWithRenderingMode:base.renderingMode];
        if (image) [cache setObject:image forKey:key cost:WTImageByteCost(image)];
    }
    return image;
}

void WTPurgeKeyboardThemeCaches(void) {
    [WTRenderedIconCache removeAllObjects];
    WTPurgeAssetCaches();
}

static void WTApplyToolbarImage(UIButton *button, SEL selector, UIImage *base, UIControlState state) {
    NSString *slot = WTToolbarSlot(button);
    NSMutableDictionary *originals = objc_getAssociatedObject(button, &WTToolbarOriginalImagesKey);
    NSMutableDictionary *replacements = objc_getAssociatedObject(button, &WTToolbarReplacementsKey);
    NSNumber *stateKey = @(state);
    UIImage *replacement = WTToolbarState(slot, state) ? WTToolbarReplacement(button, slot, base, state) : nil;
    if (replacement && !replacements) {
        originals = [NSMutableDictionary new];
        replacements = [NSMutableDictionary new];
        objc_setAssociatedObject(button, &WTToolbarOriginalImagesKey, originals, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, &WTToolbarReplacementsKey, replacements, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    originals[stateKey] = replacement ? base : nil;
    replacements[stateKey] = replacement;
    WTOriginalSetButtonImage(button, selector, replacement ?: base, state);
}

static void WTSetButtonImage(UIButton *control, SEL selector, UIImage *image, UIControlState state) {
    NSString *slot = WTToolbarSlot(control);
    if (slot) WTApplyToolbarImage(control, selector, image, state);
    else WTOriginalSetButtonImage(control, selector, image, state);
    if (WTIsLogoSlot(slot)) [control setNeedsLayout];
}

static void WTRoundedBackdrop(UIView *view, const void *key, UIColor *color, CGRect rect, CGFloat radius) {
    CALayer *layer = objc_getAssociatedObject(view, key);
    if (!color) {
        if (layer) {
            [layer removeFromSuperlayer];
            objc_setAssociatedObject(view, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!layer) {
        layer = [CALayer layer];
        layer.cornerCurve = kCACornerCurveContinuous;
        [view.layer insertSublayer:layer atIndex:0];
        objc_setAssociatedObject(view, key, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.frame = rect;
    layer.cornerRadius = MIN(MAX(0, radius), MIN(CGRectGetWidth(rect), CGRectGetHeight(rect)) / 2);
    layer.backgroundColor = color.CGColor;
    [CATransaction commit];
}

static NSNumber *WTToolbarMetric(NSString *slot, NSString *metric) {
    NSNumber *specific = WTElementMetric(WTCurrent, slot, metric);
    if (!specific && [@[@"backgroundWidth", @"backgroundHeight"] containsObject:metric])
        specific = WTElementMetric(WTCurrent, slot, @"size");
    return specific ?: WTElementMetric(WTCurrent, @"toolbarAll", metric);
}

static UIColor *WTToolbarFill(UIButton *button, NSString *slot) {
    BOOL dark = WTDark(button);
    return WTElementColor(WTCurrent, dark, slot, @"fill") ?: WTElementColor(WTCurrent, dark, @"toolbarAll", @"fill");
}

static BOOL WTHideToolbarBackground(void) {
    return WTOn() && ![WTCurrent[WTToolbarBackgroundVisible] boolValue];
}

static BOOL WTHideLogoBackdrop(UIButton *button, NSString *slot) {
    return WTLogoUsesCaption(button) || ([slot isEqual:@"brand"] && !button.selected && WTLogoMode() == 3);
}

static BOOL WTToolbarUsesBackdrop(UIButton *button, NSString *slot) {
    if (!WTOn() || !slot || [slot isEqual:@"candidateExpand"]) return NO;
    if (WTHideToolbarBackground() || WTHideLogoBackdrop(button, slot)) return YES;
    if ([slot isEqual:@"brandBack"]) return NO;
    return WTToolbarFill(button, slot) || WTToolbarMetric(slot, @"size") ||
           WTToolbarMetric(slot, @"backgroundWidth") || WTToolbarMetric(slot, @"backgroundHeight") ||
           WTToolbarMetric(slot, @"radius");
}

static void WTSetToolbarBackground(UIButton *button, SEL selector, UIColor *color) {
    if (WTToolbarUsesBackdrop(button, WTToolbarSlot(button))) {
        id baseline = color ?: NSNull.null;
        if (![objc_getAssociatedObject(button, &WTToolbarDiskBaseKey) isEqual:baseline]) {
            objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, baseline, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [button setNeedsLayout];
        }
        if (![button.backgroundColor isEqual:UIColor.clearColor])
            WTOriginalButtonBackground(button, selector, UIColor.clearColor);
        return;
    }
    objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WTOriginalButtonBackground(button, selector, color);
}

static void WTToolbarBackgroundImages(UIButton *button, BOOL hidden) {
    NSDictionary *saved = objc_getAssociatedObject(button, &WTToolbarBackgroundImagesKey);
    if (!hidden) {
        for (NSNumber *state in saved)
            if (![button backgroundImageForState:state.unsignedIntegerValue])
                [button setBackgroundImage:saved[state] forState:state.unsignedIntegerValue];
        if (saved) objc_setAssociatedObject(button, &WTToolbarBackgroundImagesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSMutableDictionary *images = [saved mutableCopy] ?: [NSMutableDictionary new];
    const UIControlState states[] = {UIControlStateNormal, UIControlStateHighlighted, UIControlStateSelected, UIControlStateDisabled};
    for (NSUInteger i = 0; i < sizeof(states) / sizeof(states[0]); i++) {
        UIImage *image = [button backgroundImageForState:states[i]];
        if (image) images[@(states[i])] = image;
    }
    if (images.count) {
        objc_setAssociatedObject(button, &WTToolbarBackgroundImagesKey, images, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (NSNumber *state in images)
            if ([button backgroundImageForState:state.unsignedIntegerValue])
                [button setBackgroundImage:nil forState:state.unsignedIntegerValue];
    }
}

static void WTToolbarDisk(UIButton *button, NSString *slot) {
    if (!slot || [slot isEqual:@"candidateExpand"] || !WTOriginalButtonBackground) return;
    CGRect bounds = button.bounds;
    if (CGRectIsEmpty(bounds)) return;
    CGFloat baseDiameter = MIN(CGRectGetWidth(bounds), CGRectGetHeight(bounds));
    UIImage *nativeImage = objc_getAssociatedObject(button, &WTToolbarOriginalImagesKey)[@(UIControlStateNormal)] ?:
        [button imageForState:UIControlStateNormal];
    NSMutableDictionary *metrics = [@{@"backgroundWidth":@(baseDiameter), @"backgroundHeight":@(baseDiameter),
        @"radius":@(button.layer.cornerRadius > 0 ? button.layer.cornerRadius : baseDiameter / 2)} mutableCopy];
    if (nativeImage && nativeImage.size.width > 0)
        metrics[@"iconSize"] = @(MAX(nativeImage.size.width, nativeImage.size.height));
    NSString *name = [slot hasPrefix:@"toolbar."] ? WTObject(button, NSSelectorFromString(@"desc")) : nil;
    WTObserveAppearance(slot, metrics, [name isKindOfClass:NSString.class] ? name : nil);

    SEL setter = @selector(setBackgroundColor:);
    id base = objc_getAssociatedObject(button, &WTToolbarDiskBaseKey);
    BOOL replace = WTToolbarUsesBackdrop(button, slot);
    WTToolbarBackgroundImages(button, replace);
    if (!replace) {
        if (base) {
            WTOriginalButtonBackground(button, setter, base == NSNull.null ? nil : base);
            objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        WTRoundedBackdrop(button, &WTToolbarDiskKey, nil, CGRectZero, 0);
        return;
    }
    UIColor *incoming = button.backgroundColor;
    if (!base || (incoming && ![incoming isEqual:UIColor.clearColor])) {
        base = incoming ?: NSNull.null;
        objc_setAssociatedObject(button, &WTToolbarDiskBaseKey, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![incoming isEqual:UIColor.clearColor]) WTOriginalButtonBackground(button, setter, UIColor.clearColor);
    if (WTHideToolbarBackground() || WTHideLogoBackdrop(button, slot)) {
        WTRoundedBackdrop(button, &WTToolbarDiskKey, nil, CGRectZero, 0);
        return;
    }

    NSNumber *legacy = WTToolbarMetric(slot, @"size");
    NSNumber *width = WTToolbarMetric(slot, @"backgroundWidth") ?: legacy;
    NSNumber *height = WTToolbarMetric(slot, @"backgroundHeight") ?: legacy;
    NSNumber *radius = WTToolbarMetric(slot, @"radius");
    CGFloat w = width ? MIN(CGRectGetWidth(bounds), width.doubleValue) : baseDiameter;
    CGFloat h = height ? MIN(CGRectGetHeight(bounds), height.doubleValue) : baseDiameter;
    CGRect rect = CGRectMake(CGRectGetMidX(bounds) - w / 2, CGRectGetMidY(bounds) - h / 2, w, h);
    UIColor *nativeFill = base == NSNull.null ? nil : base;
    if (!CGColorGetAlpha((nativeFill ?: UIColor.clearColor).CGColor)) nativeFill = nil;
    UIColor *fill = WTToolbarFill(button, slot) ?: nativeFill ?: UIColor.tertiarySystemFillColor;
    WTRoundedBackdrop(button, &WTToolbarDiskKey, fill, rect, radius ? radius.doubleValue : MIN(w, h) / 2);
}

static void WTStyleLaidOutToolbarButton(UIButton *button) {
    NSString *slot = WTToolbarSlot(button);
    if (WTIsLogoSlot(slot)) WTToolbarButton(button, slot);
    else WTToolbarDisk(button, slot);
}

static void WTButtonLayout(UIView *view, SEL selector) {
    WTOriginalButtonLayout(view, selector);
    if ([view isKindOfClass:UIButton.class] && ![view isKindOfClass:WTToolBarButtonClass])
        WTStyleLaidOutToolbarButton((UIButton *)view);
}

static void WTToolLayout(UIView *view, SEL selector) {
    WTOriginalToolLayout(view, selector);
    WTStyleLaidOutToolbarButton((UIButton *)view);
}

static CGFloat WTNextLogoControlX(UIView *view, UIView *host, UIButton *logo, CGRect anchor, CGFloat right) {
    for (UIView *child in view.subviews) {
        if (child == logo || child.hidden || child.alpha < 0.01 || !child.userInteractionEnabled) continue;
        if ([child isKindOfClass:UIControl.class]) {
            CGRect rect = [host convertRect:child.bounds fromView:child];
            CGFloat x = CGRectGetMinX(rect);
            CGFloat centerOffset = fabs(CGRectGetMidY(rect) - CGRectGetMidY(anchor));
            if (CGRectGetWidth(rect) >= 10 && x > CGRectGetMaxX(anchor) - 2 &&
                centerOffset <= CGRectGetHeight(anchor) * 0.5) right = MIN(right, x - 5);
        } else if (child.subviews.count) {
            right = WTNextLogoControlX(child, host, logo, anchor, right);
        }
    }
    return right;
}

static void WTShowNativeCaption(UIView *view, const void *key, BOOL visible) {
    if (![view isKindOfClass:UIView.class]) return;
    NSNumber *saved = objc_getAssociatedObject(view, key);
    if (!visible) {
        if (!saved) objc_setAssociatedObject(view, key, @(view.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view.alpha != 0) view.alpha = 0;
    } else if (saved) {
        if (view.alpha == 0) view.alpha = saved.doubleValue;
        objc_setAssociatedObject(view, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static CGFloat WTCaptionMetric(NSString *element, NSString *metric, CGFloat fallback) {
    NSNumber *value = WTElementMetric(WTCurrent, element, metric);
    return value ? value.doubleValue : fallback;
}

static UIView *WTCaptionOverlay(UIView *owner, const void *key) {
    UIView *overlay = objc_getAssociatedObject(owner, key);
    if (overlay) return overlay;
    overlay = [UIView new];
    overlay.userInteractionEnabled = NO;
    overlay.accessibilityElementsHidden = YES;
    UIImageView *image = [UIImageView new];
    image.tag = 1;
    image.contentMode = UIViewContentModeScaleAspectFit;
    [overlay addSubview:image];
    UILabel *label = [UILabel new];
    label.tag = 2;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.6;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [overlay addSubview:label];
    objc_setAssociatedObject(owner, key, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return overlay;
}

static CGFloat WTCaptionContentWidth(NSString *text, UIFont *font, UIImage *glyph, CGFloat iconSize, CGFloat gap) {
    return (glyph ? iconSize : 0) + (glyph && text.length ? gap : 0) +
           (text.length ? ceil([text sizeWithAttributes:@{NSFontAttributeName:font}].width) : 0);
}

static void WTDrawCaptionInColumn(UIView *overlay, NSString *text, UIFont *font, UIImage *glyph,
                                 UIColor *textColor, UIColor *iconColor, CGFloat iconSize, CGFloat column, CGFloat gap) {
    static char sourceKey, tintKey;
    CGSize bounds = overlay.bounds.size;
    UIImageView *image = (UIImageView *)[overlay viewWithTag:1];
    if (image.hidden != (glyph == nil)) image.hidden = glyph == nil;
    CGFloat shownIcon = glyph ? MIN(iconSize, MIN(column, bounds.width)) : 0;
    CGRect imageFrame = CGRectMake((column - shownIcon) / 2, (bounds.height - shownIcon) / 2, shownIcon, shownIcon);
    if (!CGRectEqualToRect(image.frame, imageFrame)) image.frame = imageFrame;
    UIImage *previous = objc_getAssociatedObject(image, &sourceKey);
    UIColor *previousTint = objc_getAssociatedObject(image, &tintKey);
    if (previous != glyph || (previousTint != iconColor && ![previousTint isEqual:iconColor])) {
        image.image = iconColor ? [glyph imageWithTintColor:iconColor renderingMode:UIImageRenderingModeAlwaysOriginal] :
                                 [glyph imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        objc_setAssociatedObject(image, &sourceKey, glyph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(image, &tintKey, iconColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UILabel *label = (UILabel *)[overlay viewWithTag:2];
    if (label.text != text && ![label.text isEqual:text]) label.text = text;
    if (![label.font isEqual:font]) label.font = font;
    if (![label.textColor isEqual:textColor]) label.textColor = textColor;
    CGFloat left = MIN(bounds.width, column + (column && text.length ? gap : 0));
    CGRect textFrame = CGRectMake(left, 0, bounds.width - left, bounds.height);
    if (!CGRectEqualToRect(label.frame, textFrame)) label.frame = textFrame;
}

static void WTDrawCaption(UIView *overlay, NSString *text, UIFont *font, UIImage *glyph,
                          UIColor *textColor, UIColor *iconColor, CGFloat iconSize, CGFloat gap) {
    WTDrawCaptionInColumn(overlay, text, font, glyph, textColor, iconColor, iconSize, glyph ? iconSize : 0, gap);
}

static void WTLayoutSpace(UIView *key) {
    static char labelOpacity;
    UIView *overlay = objc_getAssociatedObject(key, &WTSpaceOverlayKey);
    if (!overlay && (!WTOn() || ![WTCurrent[WTSpaceKey][@"mode"] integerValue])) return;
    if (!overlay && ![WTFunctionSlot(key) isEqual:@"space"]) return;

    NSDictionary *style = WTCurrent[WTSpaceKey];
    NSInteger mode = [style[@"mode"] integerValue];
    BOOL active = WTOn() && mode && [WTFunctionSlot(key) isEqual:@"space"];
    NSString *text = active && (mode == 1 || mode == 2) && WTValidCaption(style[@"text"]) ? style[@"text"] : nil;
    UIImage *glyph = active && (mode == 2 || mode == 3) ? WTThemeImage(WTCurrent, @"spaceContent") : nil;
    UIView *native = WTObject(key, NSSelectorFromString(@"label"));
    if ((!text.length && !glyph) || CGRectIsEmpty(key.bounds)) {
        [overlay removeFromSuperview];
        WTShowNativeCaption(native, &labelOpacity, YES);
        return;
    }

    CGRect bounds = CGRectInset(key.bounds, 4, 2);
    if (CGRectIsEmpty(bounds)) return;
    CGFloat size = MIN(WTCaptionMetric(@"space", @"textSize", 12), CGRectGetHeight(bounds) / 1.2);
    UIFont *font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    if (text.length) font = WTThemeCaptionFont(WTCurrent, WTSpaceKey, font);
    CGFloat iconSize = MIN(WTCaptionMetric(@"space", @"iconSize", 18), CGRectGetHeight(bounds));
    CGFloat gap = WTCaptionMetric(@"space", @"gap", 4);
    CGFloat width = MIN(CGRectGetWidth(bounds), WTCaptionContentWidth(text, font, glyph, iconSize, gap));
    CGFloat height = MIN(CGRectGetHeight(bounds), MAX(glyph ? iconSize : 0, text.length ? ceil(font.lineHeight) : 0));
    CGFloat x = CGRectGetMidX(bounds) - width / 2 + WTCaptionMetric(@"space", @"offsetX", 0);
    CGFloat y = CGRectGetMidY(bounds) - height / 2 + WTCaptionMetric(@"space", @"offsetY", 0);
    x = MIN(MAX(CGRectGetMinX(bounds), x), CGRectGetMaxX(bounds) - width);
    y = MIN(MAX(CGRectGetMinY(bounds), y), CGRectGetMaxY(bounds) - height);
    overlay = WTCaptionOverlay(key, &WTSpaceOverlayKey);
    if (overlay.superview != key) [key addSubview:overlay];
    overlay.frame = CGRectMake(x, y, width, height);
    BOOL dark = WTDark(key);
    UIColor *tint = WTElementColor(WTCurrent, dark, @"spaceContent", @"textTint") ?: WTKeySpecificTint(key) ?:
                    WTTintForView(key) ?: UIColor.labelColor;
    UIColor *icon = WTElementColor(WTCurrent, dark, @"spaceContent", @"tint");
    WTDrawCaption(overlay, text, font, glyph, tint, icon, iconSize, gap);
    WTShowNativeCaption(native, &labelOpacity, NO);
}

static void WTSetLogoHighlightHidden(UIButton *button, BOOL hidden) {
    CALayer *layer = WTObject(button, NSSelectorFromString(@"highlightedBackgroundLayer"));
    if (![layer isKindOfClass:CALayer.class]) return;
    NSNumber *prior = objc_getAssociatedObject(layer, &WTLogoHighlightKey);
    if (hidden) {
        if (!prior) objc_setAssociatedObject(layer, &WTLogoHighlightKey, @(layer.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.hidden = YES;
    } else if (prior) {
        layer.hidden = prior.boolValue;
        objc_setAssociatedObject(layer, &WTLogoHighlightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void WTRemoveLogoCaption(UIButton *button) {
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    UIView *host = overlay.superview;
    if (host && objc_getAssociatedObject(host, &WTLogoHostOverlayKey) == overlay)
        objc_setAssociatedObject(host, &WTLogoHostOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [overlay removeFromSuperview];
    WTSetLogoHighlightHidden(button, WTHideToolbarBackground());
}

static UIView *WTLogoAncestor(UIButton *button, NSString *name) {
    Class type = NSClassFromString(name);
    for (UIView *ancestor = button.superview; ancestor; ancestor = ancestor.superview)
        if ([ancestor isKindOfClass:type]) return ancestor;
    return nil;
}

static void WTUpdateLogoVisibility(UIButton *button) {
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    UIView *host = overlay.superview;
    if (!host) return;
    CGFloat alpha = 1;
    BOOL hidden = NO;
    for (UIView *view = button; view && view != host; view = view.superview) {
        hidden = hidden || view.hidden;
        alpha *= view.alpha;
    }
    if (overlay.hidden != hidden) overlay.hidden = hidden;
    if (overlay.alpha != alpha) overlay.alpha = alpha;
}

static void WTLogoSetHidden(UIButton *button, SEL selector, BOOL hidden) {
    WTOriginalLogoHidden(button, selector, hidden);
    if (WTIsLogoSlot(WTToolbarSlot(button))) WTUpdateLogoVisibility(button);
}

static void WTLogoSetAlpha(UIButton *button, SEL selector, CGFloat alpha) {
    WTOriginalLogoAlpha(button, selector, alpha);
    if (WTIsLogoSlot(WTToolbarSlot(button))) WTUpdateLogoVisibility(button);
}

static void WTAttachLogoCaption(UIView *overlay, UIView *host, UIButton *button, UIView *main) {
    if (overlay.superview == host) return;
    UIView *formerHost = overlay.superview;
    if (formerHost && objc_getAssociatedObject(formerHost, &WTLogoHostOverlayKey) == overlay)
        objc_setAssociatedObject(formerHost, &WTLogoHostOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *previous = objc_getAssociatedObject(host, &WTLogoHostOverlayKey);
    if (previous != overlay) [previous removeFromSuperview];
    objc_setAssociatedObject(host, &WTLogoHostOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *anchor = main ?: button;
    while (anchor.superview && anchor.superview != host) anchor = anchor.superview;
    if (anchor.superview == host) [host insertSubview:overlay aboveSubview:anchor];
    else [host addSubview:overlay];
}

static UIImage *WTLogoGlyph(UIButton *source) {
    UIImage *custom = WTThemeImage(WTCurrent, @"brand");
    if (custom && ![WTCurrent[WTIconAssets][@"brand"][@"hidden"] boolValue]) return custom;
    if (!source) return nil;
    return objc_getAssociatedObject(source, &WTToolbarOriginalImagesKey)[@(UIControlStateNormal)] ?:
           objc_getAssociatedObject(source, &WTNativeLogoImageKey) ?: [source imageForState:UIControlStateNormal];
}

static void WTUpdateLogoCaption(UIButton *button, NSString *slot) {
    if (!WTOn() || WTLogoMode() == 3) {
        WTRemoveLogoCaption(button);
        return;
    }

    NSInteger mode = WTLogoMode();
    BOOL controlCenter = [slot isEqual:@"brandBack"];
    NSDictionary *style = WTCurrent[WTLogoKey];
    NSString *caption = (mode == 1 || mode == 2) && WTValidCaption(style[@"text"]) ? style[@"text"] : nil;
    if (!controlCenter) WTMainLogoButton = button;
    UIImage *glyph = mode != 1 ? WTLogoGlyph(controlCenter ? WTMainLogoButton : button) : nil;
    if (!caption.length && !glyph) {
        WTRemoveLogoCaption(button);
        return;
    }

    UIView *main = controlCenter ? nil : WTLogoAncestor(button, @"WBMainInputView");
    UIView *host = WTLogoAncestor(button, controlCenter ? @"WBControlCenterView" : @"WBRootInputView");
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    WTUpdateLogoVisibility(button);
    if (!host || CGRectIsEmpty(button.bounds) || button.hidden || button.alpha < 0.01) return;

    // The native panel animation reparents the Logo and temporarily clips its containers.
    // The caption stays in the outer keyboard view until the native animation is complete.
    BOOL transitioning = main && WTKeyboardViewFlag(main, NSSelectorFromString(@"animatingBottomPanel"));
    if (transitioning && overlay.superview == host && !CGRectIsEmpty(overlay.bounds)) return;

    CGRect anchor = [host convertRect:button.bounds fromView:button];
    CGFloat height = CGRectGetHeight(anchor);
    if (CGRectIsEmpty(anchor) || height < 12) return;
    CGFloat right = WTNextLogoControlX(main ?: host, host, button, anchor, CGRectGetMaxX(host.bounds) - 5);
    CGFloat size = MIN(WTCaptionMetric(@"brand", @"textSize", 12), height / 1.2);
    UIFont *font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    if (caption.length) font = WTThemeCaptionFont(WTCurrent, WTLogoKey, font);
    CGFloat stockSize = glyph ? MAX(glyph.size.width, glyph.size.height) : 0;
    CGFloat defaultSize = mode == 0 && stockSize >= 8 && stockSize <= height && !WTThemeImage(WTCurrent, @"brand") ? stockSize : 18;
    CGFloat iconSize = glyph ? MIN(height, WTCaptionMetric(@"brand", @"iconSize", defaultSize)) : 0;
    CGFloat column = glyph ? (caption.length ? MAX(iconSize, height) : iconSize) : 0;
    CGFloat gap = WTCaptionMetric(@"brand", @"gap", 4);
    CGFloat contentWidth = WTCaptionContentWidth(caption, font, glyph, column, gap);
    BOOL backdrop = caption.length && [style[@"background"] boolValue] && !WTHideToolbarBackground();
    CGFloat backdropWidth = backdrop ? WTCaptionMetric(@"logoText", @"backgroundWidth", 92) : 0;
    CGFloat minX = CGRectGetMinX(host.bounds);
    CGFloat maxX = MAX(CGRectGetMaxX(anchor), right);
    CGFloat width = MIN(MAX(contentWidth + 8, backdropWidth), maxX - minX);
    if (width < 12) return;

    CGFloat offsetX = WTCaptionMetric(@"brand", @"offsetX", 0);
    CGFloat offsetY = WTCaptionMetric(@"brand", @"offsetY", 0);
    CGFloat alignment = caption.length ? CGRectGetMinX(anchor) : CGRectGetMidX(anchor) - width / 2;
    CGFloat x = MIN(MAX(minX, alignment + offsetX), maxX - width);
    CGFloat inkHeight = MAX(iconSize, caption.length ? ceil(font.lineHeight) : 0);
    CGFloat paddingY = MAX(0, (height - inkHeight) / 2);
    CGFloat y = MIN(paddingY, MAX(-paddingY, offsetY));
    overlay = WTCaptionOverlay(button, &WTLogoOverlayKey);
    WTAttachLogoCaption(overlay, host, button, main);
    CGRect frame = CGRectMake(x + 4, CGRectGetMinY(anchor) + y, width - 8, height);
    if (!CGRectEqualToRect(overlay.frame, frame)) overlay.frame = frame;
    BOOL dark = WTDark(button);
    UIColor *textColor = WTElementColor(WTCurrent, dark, @"brand", @"textTint") ?: WTTintForView(button) ?: UIColor.labelColor;
    UIColor *iconColor = WTElementColor(WTCurrent, dark, @"brand", @"tint");
    WTDrawCaptionInColumn(overlay, caption, font, glyph, textColor, iconColor, iconSize, column, gap);
    CGFloat w = MIN(width, backdropWidth);
    CGFloat h = MIN(height, WTCaptionMetric(@"logoText", @"backgroundHeight", 30));
    CGFloat radius = WTCaptionMetric(@"logoText", @"radius", 10);
    UIColor *fill = WTElementColor(WTCurrent, dark, @"logoText", @"fill") ?: UIColor.tertiarySystemFillColor;
    WTRoundedBackdrop(overlay, &WTToolbarDiskKey, backdrop ? fill : nil, CGRectMake(-4, (height - h) / 2, w, h), radius);
    WTUpdateLogoVisibility(button);
    WTSetLogoHighlightHidden(button, YES);
}

static void WTLayoutLogo(UIButton *button, NSString *slot) {
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        WTUpdateLogoCaption(button, slot);
        [CATransaction commit];
    }];
}

static void WTBottomPanelAnimating(UIView *view, SEL selector, BOOL animating) {
    WTOriginalBottomPanelAnimating(view, selector, animating);
    if (!animating) [WTObject(view, NSSelectorFromString(@"logoButton")) setNeedsLayout];
}

static BOOL WTLogoPointInside(UIButton *button, SEL selector, CGPoint point, UIEvent *event) {
    if (WTOriginalButtonPointInside(button, selector, point, event)) return YES;
    if (!WTLogoUsesCaption(button) || button.hidden || button.alpha < 0.01 || !button.enabled) return NO;
    UIView *overlay = objc_getAssociatedObject(button, &WTLogoOverlayKey);
    if (overlay.hidden || overlay.alpha < 0.01 || !overlay.window || overlay.window != button.window) return NO;
    return CGRectContainsPoint(CGRectInset(overlay.bounds, -4, 0), [overlay convertPoint:point fromView:button]);
}

static void WTControlCenterLayout(UIView *view, SEL selector) {
    WTOriginalControlCenterLayout(view, selector);
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"backButton")), @"brandBack");
}

static BOOL WTSameToolbarImage(UIImage *first, UIImage *second) {
    return first == second || (first.CGImage && first.CGImage == second.CGImage &&
                               first.scale == second.scale && first.imageOrientation == second.imageOrientation);
}

static void WTToolbarButton(id view, NSString *slot) {
    Class buttonClass = NSClassFromString(@"WBButton");
    if (!buttonClass || ![view isKindOfClass:buttonClass] || !WTOriginalSetButtonImage) return;
    UIButton *control = view;
    if (slot)
        objc_setAssociatedObject(control, &WTToolbarSlotKey, slot, OBJC_ASSOCIATION_COPY_NONATOMIC);
    slot = slot ?: WTToolbarSlot(control);
    if (!slot) return;

    UIColor *baseTint = objc_getAssociatedObject(control, &WTBaseTintKey);
    UIColor *themeTint = WTOn() ? WTTintForView(control) : nil;
    if (themeTint) {
        if (!baseTint) objc_setAssociatedObject(control, &WTBaseTintKey, control.tintColor,
                                               OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (![control.tintColor isEqual:themeTint]) control.tintColor = themeTint;
    } else if (baseTint) {
        control.tintColor = baseTint;
        objc_setAssociatedObject(control, &WTBaseTintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    NSDictionary *originals = objc_getAssociatedObject(control, &WTToolbarOriginalImagesKey);
    NSDictionary *replacements = objc_getAssociatedObject(control, &WTToolbarReplacementsKey);
    if (WTIsLogoSlot(slot)) WTLayoutLogo(control, slot);
    const UIControlState states[] = { UIControlStateNormal, UIControlStateSelected,
                                    UIControlStateHighlighted, UIControlStateSelected | UIControlStateHighlighted };
    NSUInteger count = WTIsLogoSlot(slot) ? sizeof(states) / sizeof(states[0]) : 2;
    for (NSUInteger i = 0; i < count; i++) {
        UIControlState state = states[i];
        if (!WTToolbarState(slot, state)) continue;
        UIImage *current = [control imageForState:state];
        UIImage *oldReplacement = replacements[@(state)];
        BOOL wasReplaced = oldReplacement && WTSameToolbarImage(current, oldReplacement);
        UIImage *base = wasReplaced ? originals[@(state)] : current;
        UIImage *replacement = WTToolbarReplacement(control, slot, base, state);
        if ((wasReplaced && replacement != oldReplacement) ||
            (!wasReplaced && !WTSameToolbarImage(current, replacement ?: base)))
            WTApplyToolbarImage(control, @selector(setImage:forState:), base, state);
    }

    // Native code also sets these two states on some toolbar buttons.
    for (NSNumber *number in WTIsLogoSlot(slot) ? @[] : [originals.allKeys copy]) {
        UIControlState state = number.unsignedIntegerValue;
        if (!(state & UIControlStateHighlighted)) continue;
        UIImage *base = originals[number];
        UIImage *replacement = WTToolbarReplacement(control, slot, base, state);
        if (replacements[number] != replacement)
            WTApplyToolbarImage(control, @selector(setImage:forState:), base, state);
    }
    WTToolbarDisk(control, slot);
}

static UIButton *WTLogoFactory(id factory, SEL selector) {
    UIButton *button = WTOriginalLogoFactory(factory, selector);
    if (button) {
        WTMainLogoButton = button;
        objc_setAssociatedObject(button, &WTNativeLogoImageKey, [button imageForState:UIControlStateNormal],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    WTToolbarButton(button, @"brand");
    return button;
}

static void WTToolbarAppearance(id bar, SEL selector) {
    WTOriginalToolbarAppearance(bar, selector);
    SEL voiceSelector = NSSelectorFromString(@"voiceInputButton");
    id voice = WTObject(bar, voiceSelector);
    if (![bar respondsToSelector:voiceSelector]) {
        // Build 759 removed the getter. Build 755 queried functions 41 then 1.
        SEL lookup = NSSelectorFromString(@"buttonWithFunc:");
        Method method = class_getInstanceMethod(object_getClass(bar), lookup);
        if (method && !strcmp(method_getTypeEncoding(method), "@24@0:8Q16")) {
            id (*button)(id, SEL, NSUInteger) = (void *)objc_msgSend;
            voice = button(bar, lookup, 41) ?: button(bar, lookup, 1);
        }
    }
    WTToolbarButton(voice, @"voice");
    WTToolbarButton(WTObject(bar, NSSelectorFromString(@"pasteboardStayButton")), @"clipboard");
    id items = WTObject(bar, NSSelectorFromString(@"funcButtons"));
    if ([items isKindOfClass:NSDictionary.class]) items = [items allValues];
    if ([items isKindOfClass:NSArray.class])
        for (id control in items) WTToolbarButton(control, nil);
}

static void WTUpdatePanelColor(UIView *view) {
    UIColor *background = WTOn() ? WTThemeColor(WTCurrent, WTDark(view), @"background") : nil;
    WTRoundedBackdrop(view, &WTPanelColorLayerKey, background, view.bounds, 24);
}

static BOOL WTKeyboardViewFlag(id view, SEL selector) {
    Method method = view ? class_getInstanceMethod(object_getClass(view), selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char type[8] = {0};
    method_getReturnType(method, type, sizeof(type));
    return (type[0] == 'B' || type[0] == 'c') && ((BOOL (*)(id, SEL))objc_msgSend)(view, selector);
}

static void WTInputLayout(UIView *view, SEL selector) {
    WTOriginalInputLayout(view, selector);
    if (view.window && WTInputRoot != view) {
        WTInputRoot = view;
        WTObserveVisibleSettings();
        dispatch_async(dispatch_get_main_queue(), ^{ WTReloadKeyboard(@"input-layout", NO); });
    }
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"logoButton")), @"brand");
    WTUpdatePanelColor(view);
    WTUpdateKeyLayoutEditor(WTKeyboardController, view, WTCurrent, WTLayoutEditing);

}

static void WTUpdateAppearance(UIView *view, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if ([view respondsToSelector:selector]) {
        ((void (*)(id, SEL))[view methodForSelector:selector])(view, selector);
    }
}

static BOOL WTCandidateIsFocused(UIView *cell) {
    SEL selector = NSSelectorFromString(@"focusedStyle");
    Method method = class_getInstanceMethod(object_getClass(cell), selector);
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char type[4] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'B' && type[0] != 'c') return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(cell, selector);
}

static NSNumber *WTCandidateSize(void) {
    return WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"textSize") : nil;
}

static CGFloat WTCandidateWidth(id item, SEL selector, id arrange, NSDictionary *attributes,
                                CGFloat edges, CGFloat limit) {
    UIFont *font = [attributes isKindOfClass:NSDictionary.class] ? attributes[NSFontAttributeName] : nil;
    if (WTOn() && [font isKindOfClass:UIFont.class]) {
        UIFont *styled = WTThemeFont(WTCurrent, font);
        NSNumber *size = WTCandidateSize();
        if (size) styled = [styled fontWithSize:size.doubleValue];
        if (styled && ![styled isEqual:font]) {
            NSMutableDictionary *updated = [attributes mutableCopy];
            updated[NSFontAttributeName] = styled;
            attributes = updated;
        }
    }
    return WTOriginalCandidateWidth(item, selector, arrange, attributes, edges, limit);
}

static void WTCandidateText(UIView *cell, SEL selector) {
    WTOriginalCandidateText(cell, selector);
    UILabel *label = WTObject(cell, @selector(textLabel));
    NSNumber *size = WTCandidateSize();
    if (!size) WTObserveLabelFont(label, @"candidateBar");
    UIColor *tint = WTOn() && WTCandidateIsFocused(cell) ?
        WTElementColor(WTCurrent, WTDark(cell), @"candidateFocus", @"tint") : nil;
    if (WTOn() && !tint) tint = WTElementColor(WTCurrent, WTDark(cell), @"candidateBar", @"tint");
    WTStyleLabel(label, WTCurrent, size, tint);
    if (size) [cell setNeedsLayout];
}

static void WTRestoreCandidateFocus(CALayer *layer) {
    NSNumber *hidden = objc_getAssociatedObject(layer, &WTCandidateNativeFocusKey);
    if (!hidden) return;
    layer.hidden = hidden.boolValue;
    objc_setAssociatedObject(layer, &WTCandidateNativeFocusKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WTDrawCandidateFocus(UIView *cell) {
    BOOL focused = WTOn() && WTCandidateIsFocused(cell);
    UIColor *color = focused ? WTElementColor(WTCurrent, WTDark(cell), @"candidateFocus", @"fill") : nil;
    NSNumber *radius = focused ? WTElementMetric(WTCurrent, @"candidateFocus", @"radius") : nil;
    NSNumber *size = focused ? WTCandidateSize() : nil;
    CALayer *native = WTObject(cell, NSSelectorFromString(@"backgroundLayer"));
    if (![native isKindOfClass:CALayer.class]) native = nil;
    if ((!color && !radius && !size) || CGRectIsEmpty(cell.bounds)) {
        WTRestoreCandidateFocus(native);
        WTRoundedBackdrop(cell, &WTCandidateFocusKey, nil, CGRectZero, 0);
        return;
    }

    CGRect rect = native ? CGRectIntersection(cell.bounds, native.frame) : cell.bounds;
    if (CGRectIsEmpty(rect) || CGRectIsNull(rect)) rect = cell.bounds;
    UILabel *label = WTObject(cell, @selector(textLabel));
    NSAttributedString *text = label.attributedText;
    if (text.length && label.superview) {
        CGRect frame = [cell convertRect:label.bounds fromView:label];
        CGSize ink = text.size;
        CGFloat width = MIN(CGRectGetWidth(frame), ceil(ink.width)) + 14;
        CGFloat height = MIN(CGRectGetHeight(frame), ceil(ink.height)) + 10;
        CGRect padded = CGRectMake(CGRectGetMidX(frame) - width / 2, CGRectGetMidY(frame) - height / 2, width, height);
        rect = CGRectIntersection(cell.bounds, CGRectUnion(rect, padded));
    }
    if (native && !objc_getAssociatedObject(native, &WTCandidateNativeFocusKey)) {
        objc_setAssociatedObject(native, &WTCandidateNativeFocusKey, @(native.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        native.hidden = YES;
    }
    UIColor *nativeColor = native.backgroundColor ? [UIColor colorWithCGColor:native.backgroundColor] : nil;
    CGFloat corner = radius ? radius.doubleValue : native ? native.cornerRadius : 8;
    WTRoundedBackdrop(cell, &WTCandidateFocusKey, color ?: nativeColor ?: UIColor.tertiarySystemFillColor, rect, corner);
}

static void WTCandidateFocus(UIView *cell, SEL selector) {
    CALayer *native = WTObject(cell, NSSelectorFromString(@"backgroundLayer"));
    if ([native isKindOfClass:CALayer.class]) WTRestoreCandidateFocus(native);
    WTOriginalCandidateFocus(cell, selector);
    native = WTObject(cell, NSSelectorFromString(@"backgroundLayer"));
    if ([native isKindOfClass:CALayer.class] && WTCandidateIsFocused(cell) && !native.hidden)
        WTObserveAppearance(@"candidateFocus", @{@"radius":@(native.cornerRadius)}, nil);
    WTDrawCandidateFocus(cell);
}

static void WTCandidateCellLayout(UIView *cell, SEL selector) {
    WTOriginalCandidateCellLayout(cell, selector);
    WTSizeLabel(WTObject(cell, @selector(textLabel)), cell, WTCandidateSize(), NO);
    WTDrawCandidateFocus(cell);
}

static BOOL WTHideCandidateBackground(void) {
    return WTOn() && ![WTCurrent[WTCandidateBackgroundVisible] boolValue];
}

static void WTSetCandidateDecorationHidden(CALayer *layer, BOOL hidden) {
    if (![layer isKindOfClass:CALayer.class]) return;
    NSNumber *native = objc_getAssociatedObject(layer, &WTCandidateDecorationHiddenKey);
    if (hidden) {
        if (!native) objc_setAssociatedObject(layer, &WTCandidateDecorationHiddenKey, @(layer.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.hidden = YES;
    } else if (native) {
        layer.hidden = native.boolValue;
        objc_setAssociatedObject(layer, &WTCandidateDecorationHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void WTSplitCandidateLayout(UIView *view, SEL selector) {
    WTOriginalSplitCandidateLayout(view, selector);
    BOOL dark = WTDark(view);
    BOOL hide = WTHideCandidateBackground() || (WTOn() &&
        (WTElementColor(WTCurrent, dark, @"candidateBar", @"fill") ||
         WTElementMetric(WTCurrent, @"candidateBar", @"width") ||
         WTElementMetric(WTCurrent, @"candidateBar", @"height") ||
         WTElementMetric(WTCurrent, @"candidateBar", @"radius")));
    WTSetCandidateDecorationHidden(WTObject(view, NSSelectorFromString(@"backgroundLayer")), hide);
    WTSetCandidateDecorationHidden(WTObject(view, NSSelectorFromString(@"foregroundLayer")), hide);
}

static void WTCandidateLayout(UIView *view, SEL selector) {
    WTOriginalCandidateLayout(view, selector);
    if (view.hidden || CGRectIsEmpty(view.bounds)) return;

    CGRect bounds = view.bounds;
    WTObserveAppearance(@"candidateBar", @{@"width":@(CGRectGetWidth(bounds)), @"height":@(CGRectGetHeight(bounds)),
                                          @"radius":@8}, nil);
    NSNumber *width = WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"width") : nil;
    NSNumber *height = WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"height") : nil;
    CGFloat dx = width ? MAX(0, (CGRectGetWidth(bounds) - width.doubleValue) / 2) : 0;
    CGFloat dy = height ? MAX(0, (CGRectGetHeight(bounds) - height.doubleValue) / 2) : 0;
    CGRect region = CGRectInset(bounds, dx, dy);
    UIColor *color = WTOn() ? WTElementColor(WTCurrent, WTDark(view), @"candidateBar", @"fill") : nil;
    NSNumber *radius = WTOn() ? WTElementMetric(WTCurrent, @"candidateBar", @"radius") : nil;
    id base = objc_getAssociatedObject(view, &WTCandidateBarBaseKey);
    BOOL hide = WTHideCandidateBackground();
    if (hide || color || radius || dx || dy) {
        UIColor *incoming = view.backgroundColor;
        if (!base || (incoming && ![incoming isEqual:UIColor.clearColor])) {
            base = incoming ?: NSNull.null;
            objc_setAssociatedObject(view, &WTCandidateBarBaseKey, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (![incoming isEqual:UIColor.clearColor]) view.backgroundColor = UIColor.clearColor;
        UIColor *underlying = base == NSNull.null ? nil : base;
        if (underlying && CGColorGetAlpha(underlying.CGColor) == 0) underlying = nil;
        color = hide ? nil : color ?: underlying ?: UIColor.tertiarySystemFillColor;
    } else if (base) {
        view.backgroundColor = base == NSNull.null ? nil : base;
        objc_setAssociatedObject(view, &WTCandidateBarBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    WTRoundedBackdrop(view, &WTCandidateBarKey, color, region, radius ? radius.doubleValue : 8);
    WTToolbarButton(WTObject(view, NSSelectorFromString(@"expandButton")), @"candidateExpand");
}

static void WTCandidateRefresh(UIView *view) {
    NSArray *stamp = WTOn() ? @[WTCurrent[WTFont], WTCurrent[WTFontAsset], WTCandidateSize() ?: @0,
                               @([WTCurrent[WTFontAsset] count] ? WTThemeFontGeneration() : 0)] : @[];
    NSArray *previous = objc_getAssociatedObject(view, &WTCandidateFontStampKey);
    if ([previous isEqual:stamp]) return;
    objc_setAssociatedObject(view, &WTCandidateFontStampKey, stamp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!previous && (!WTOn() || (![WTCurrent[WTFont] integerValue] && ![WTCurrent[WTFontAsset] count] && !WTCandidateSize()))) return;
    Ivar ivar = class_getInstanceVariable(WTCandidateViewClass, "_arrangeView");
    UIView *arrange = ivar ? object_getIvar(view, ivar) : nil;
    if ([arrange isKindOfClass:NSClassFromString(@"WBArrangeView")])
        WTUpdateAppearance(arrange, @"reloadData");
}

typedef NS_ENUM(NSInteger, WTRefreshableView) {
    WTRefreshNone, WTRefreshKey, WTRefreshCandidate, WTRefreshCandidateCell, WTRefreshToolbar, WTRefreshToolbarButton
};

static WTRefreshableView WTRefreshableViewKind(UIView *view) {
    if ([view isKindOfClass:WTKeyboardKeyClass]) return WTRefreshKey;
    if ([view isKindOfClass:WTCandidateViewClass]) return WTRefreshCandidate;
    if ([view isKindOfClass:WTCandidateCellClass]) return WTRefreshCandidateCell;
    if ([view isKindOfClass:WTFunctionToolbarClass]) return WTRefreshToolbar;
    if ([view isKindOfClass:WTToolBarButtonClass]) return WTRefreshToolbarButton;
    return WTRefreshNone;
}

static NSValue *WTViewIdentity(UIView *view) {
    return [NSValue valueWithPointer:(__bridge const void *)view];
}

static NSArray *WTViewRefreshState(UIView *view, WTRefreshableView kind) {
    id item = kind == WTRefreshKey ? WTObject(view, NSSelectorFromString(@"item")) : nil;
    id title = kind == WTRefreshKey ? WTObject(view, NSSelectorFromString(@"mainTextForCurrentState")) : nil;
    if (kind == WTRefreshCandidateCell) title = WTObject(WTObject(view, @selector(textLabel)), @selector(text));
    BOOL highlighted = kind == WTRefreshKey || kind == WTRefreshToolbarButton ? WTHighlighted(view) :
                       kind == WTRefreshCandidateCell && WTCandidateIsFocused(view);
    return @[view, view.superview ?: NSNull.null, [NSValue valueWithCGRect:view.bounds],
             @(view.traitCollection.userInterfaceStyle), @(view.hidden), @(highlighted), item ?: NSNull.null,
             [title isKindOfClass:NSString.class] ? [title copy] : NSNull.null];
}

static void WTRefreshThemedView(UIView *view, WTRefreshableView kind) {
    switch (kind) {
        case WTRefreshKey:
            WTUpdateAppearance(view, @"setNeedsUpdateAppearance");
            if (WTReturnKeyClass && [view isKindOfClass:WTReturnKeyClass])
                WTUpdateAppearance(view, @"setNeedsUpdateMainTitle");
            WTUpdateAppearance(view, @"setNeedsUpdateTitleFont");
            WTUpdateAppearance(view, @"setNeedsUpdateImage");
            WTStyleKeyLabels(view);
            [view setNeedsLayout];
            break;
        case WTRefreshCandidate:
            WTCandidateRefresh(view);
            break;
        case WTRefreshCandidateCell:
            WTUpdateAppearance(view, @"applyLabelAttributedText");
            WTUpdateAppearance(view, @"updateHighlightedBg");
            break;
        case WTRefreshToolbar:
            WTUpdateAppearance(view, @"updateButtonsAppearance");
            break;
        case WTRefreshToolbarButton:
            WTToolbarButton(view, nil);
            break;
        case WTRefreshNone:
            break;
    }
}

static NSUInteger WTRefreshView(UIView *view, NSDictionary<NSValue *, NSArray *> *previous, NSUInteger *updated) {
    WTRefreshableView kind = WTRefreshableViewKind(view);
    if (kind != WTRefreshNone) {
        NSArray *prior = previous ? previous[WTViewIdentity(view)] : nil;
        if (!prior || ![prior isEqualToArray:WTViewRefreshState(view, kind)]) {
            WTRefreshThemedView(view, kind);
            (*updated)++;
        }
    }
    NSUInteger keys = kind == WTRefreshKey ? 1 : 0;
    for (UIView *child in view.subviews) keys += WTRefreshView(child, previous, updated);
    return keys;
}

static void WTCollectAppearanceViews(UIView *view, NSMutableDictionary<NSValue *, NSArray *> *states) {
    WTRefreshableView kind = WTRefreshableViewKind(view);
    if (kind != WTRefreshNone) states[WTViewIdentity(view)] = WTViewRefreshState(view, kind);
    for (UIView *child in view.subviews) WTCollectAppearanceViews(child, states);
}

static UIView *WTVisibleKeyboardRoot(void) {
    UIView *controllerView = WTKeyboardController.viewIfLoaded;
    return controllerView.window ? controllerView : (WTInputRoot.window ? WTInputRoot : nil);
}

static void WTUpdateLayoutSession(void) {
    id context = WTObject(WTKeyboardController, NSSelectorFromString(@"inputViewContext"));
    id host = WTObject(context, NSSelectorFromString(@"hostBundleID"));
    WTLayoutEditing = [host isKindOfClass:NSString.class] && WTKeyLayoutIsEditing(host);
    WTUpdateKeyLayoutEditor(WTKeyboardController, WTInputRoot, WTCurrent, WTLayoutEditing);
}

static BOOL WTSameSettingsFile(const struct stat *left, const struct stat *right) {
    return left->st_dev == right->st_dev && left->st_ino == right->st_ino &&
        left->st_size == right->st_size &&
        left->st_mtimespec.tv_sec == right->st_mtimespec.tv_sec &&
        left->st_mtimespec.tv_nsec == right->st_mtimespec.tv_nsec &&
        left->st_ctimespec.tv_sec == right->st_ctimespec.tv_sec &&
        left->st_ctimespec.tv_nsec == right->st_ctimespec.tv_nsec;
}

static NSDictionary *WTReadKeyboardSettings(NSString **status) {
    NSURL *url = WTSettingsURL();
    struct stat before, after;
    BOOL identified = url && stat(url.fileSystemRepresentation, &before) == 0;
    if (identified && WTLastReadSettings && WTSameSettingsFile(&before, &WTLastReadSettingsFile)) {
        if (status) *status = @"ok";
        return WTLastReadSettings;
    }

    NSString *readStatus = nil;
    NSMutableDictionary *renderSettings = [WTReadSettingsWithStatus(&readStatus) mutableCopy];
    [renderSettings removeObjectsForKeys:@[WTFontLibrary, WTAudioLibrary, @"favoriteColors", @"colorHistory"]];
    NSDictionary *settings = [renderSettings copy];
    if (status) *status = readStatus;
    // A concurrent atomic replacement must be read again on the next notification.
    if (identified && [readStatus isEqual:@"ok"] && stat(url.fileSystemRepresentation, &after) == 0 &&
        WTSameSettingsFile(&before, &after)) {
        WTLastReadSettingsFile = after;
        WTLastReadSettings = settings;
    } else {
        WTLastReadSettings = nil;
    }
    return settings;
}

static void WTReloadKeyboard(NSString *trigger, BOOL liveOnly) {
    NSString *readStatus = nil;
    NSDictionary *snapshot = WTReadKeyboardSettings(&readStatus);
    NSString *revision = snapshot[WTRevision];
    if (liveOnly && ![snapshot[WTLiveApply] boolValue]) {
        if ([trigger isEqual:@"notification"]) {
            WTLog(@"%@ 跳过自动重载 读取=%@ 版本=%@", trigger, readStatus, revision ?: @"none");
        }
        return;
    }

    if (![readStatus isEqual:@"ok"] && WTCurrent[WTRevision]) return;
    if ([trigger isEqual:@"settings-file"] && revision && [WTLastAppliedSettings[WTRevision] isEqual:revision]
        && WTLastAppliedRoot && WTLastAppliedRoot == WTVisibleKeyboardRoot()) return;
    WTCurrent = snapshot;
    WTUpdateKeyLayoutEditor(WTKeyboardController, WTInputRoot, snapshot, WTLayoutEditing);
    UIView *root = WTVisibleKeyboardRoot();
    if (!root) {
        WTLog(@"%@ 读取=%@ 版本=%@ 键盘已隐藏", trigger, readStatus, revision ?: @"none");
        return;
    }
    if (WTOn() && [snapshot[WTFontAsset] count]) {
        WTThemeFont(snapshot, [UIFont systemFontOfSize:16]);
    } else if (WTOn() && revision && ![revision isEqual:WTLastAppliedSettings[WTRevision]]) {
        WTLog(@"使用内置字体 选项=%@ 配置状态=%@", snapshot[WTFont], readStatus);
    }

    UIViewController *controller = WTKeyboardController;
    BOOL fullAccess = [controller isKindOfClass:UIInputViewController.class] &&
                      ((UIInputViewController *)controller).hasFullAccess;
    WTPrepareClickSound(fullAccess && WTOn() ? snapshot[WTAudioAsset] : nil);
    BOOL appeared = [trigger isEqual:@"appear"];
    BOOL sameAppearance = controller && controller == WTAppearingController;
    BOOL sameSettings = [WTLastAppliedSettings isEqual:snapshot];
    NSDictionary<NSValue *, NSArray *> *previous = nil;
    if (appeared && sameAppearance && sameSettings && WTPreAppearanceEditing == WTLayoutEditing)
        previous = WTPreAppearanceViews;

    BOOL reused = !appeared && WTLastAppliedRoot == root && sameSettings;
    NSUInteger keys = WTLastAppliedKeyCount;
    if (!reused) {
        BOOL measure = WTDetailedDiagnosticsEnabled();
        NSTimeInterval started = measure ? NSProcessInfo.processInfo.systemUptime : 0;
        [root layoutIfNeeded];
        if (appeared) root = WTVisibleKeyboardRoot() ?: root;
        NSUInteger updated = 0;
        keys = WTRefreshView(root, previous, &updated);
        if (updated) [root layoutIfNeeded];
        reused = previous && !updated && keys;
        if (measure) {
            double duration = (NSProcessInfo.processInfo.systemUptime - started) * 1000;
            if (previous) {
                WTTrace(@"主题显示复核 键数=%lu 补刷视图=%lu 耗时=%.2f 毫秒",
                        (unsigned long)keys, (unsigned long)updated, duration);
            } else {
                WTTrace(@"主题完整刷新 触发=%@ 键数=%lu 耗时=%.2f 毫秒",
                        trigger, (unsigned long)keys, duration);
            }
        }
        if (keys) {
            WTLastAppliedRoot = root;
            WTLastAppliedSettings = snapshot;
            WTLastAppliedKeyCount = keys;
            if (sameAppearance && !appeared) {
                NSMutableDictionary<NSValue *, NSArray *> *views = [NSMutableDictionary new];
                WTCollectAppearanceViews(root, views);
                WTPreAppearanceViews = views;
                WTPreAppearanceEditing = WTLayoutEditing;
            }
        } else if (appeared) {
            WTLastAppliedRoot = nil;
        }
    }
    NSString *confirmation = keys && revision ? WTAcknowledgementName(revision) : nil;
    uint32_t acknowledgement = confirmation ? notify_post(confirmation.UTF8String) : 0;
    if (!reused || acknowledgement != NOTIFY_STATUS_OK) {
        WTLog(@"%@ 读取=%@ 键盘可见 完全访问=%d 键数=%lu 启用=%d 圆角=%@ 间距=%@ 版本=%@ 回执=%@",
              trigger, readStatus, fullAccess, (unsigned long)keys, WTOn(), snapshot[WTRadius],
              snapshot[WTGap], revision ?: @"none",
              keys && revision ? @(acknowledgement).description : @"skipped");
    }
}

static void WTStopObservingSettings(void) {
    if (!WTSettingsObserver) return;
    dispatch_source_cancel(WTSettingsObserver);
    WTSettingsObserver = nil;
}

// Atomic writes replace the plist, so watch its containing directory while the keyboard is open.
static void WTObserveVisibleSettings(void) {
    if (WTSettingsObserver) return;
    NSURL *directory = WTContainerURL();
    if (!directory) return;
    int fd = open(directory.fileSystemRepresentation, O_EVTONLY | O_CLOEXEC);
    if (fd < 0) {
        WTLog(@"监听主题配置失败 系统错误码=%d", errno);
        return;
    }
    WTSettingsObserver = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd,
                                                DISPATCH_VNODE_WRITE, dispatch_get_main_queue());
    if (!WTSettingsObserver) {
        close(fd);
        return;
    }
    dispatch_source_set_cancel_handler(WTSettingsObserver, ^{ close(fd); });
    NSURL *settingsURL = WTSettingsURL();
    __block struct stat last = {0};
    if (settingsURL) stat(settingsURL.fileSystemRepresentation, &last);
    dispatch_source_set_event_handler(WTSettingsObserver, ^{
        if (!WTVisibleKeyboardRoot()) {
            WTStopObservingSettings();
            return;
        }
        struct stat current;
        if (!settingsURL || stat(settingsURL.fileSystemRepresentation, &current) != 0) return;
        if (WTSameSettingsFile(&last, &current)) return;
        last = current;
        WTReloadKeyboard(@"settings-file", YES);
    });
    dispatch_resume(WTSettingsObserver);
}

static void WTKeyboardAppear(id controller, SEL selector, BOOL animated) {
    WTTrace(@"键盘即将显示");
    WTKeyboardController = controller;
    WTAppearingController = controller;
    WTLastAppliedRoot = nil;
    WTPreAppearanceViews = nil;
    NSString *status = nil;
    NSDictionary *settings = WTReadKeyboardSettings(&status);
    if ([status isEqual:@"ok"] || !WTCurrent) WTCurrent = settings;
    WTOriginalKeyboardAppear(controller, selector, animated);
}

static void WTKeyboardDidAppear(id controller, SEL selector, BOOL animated) {
    WTOriginalDidAppear(controller, selector, animated);
    WTKeyboardController = controller;
    WTUpdateLayoutSession();
    WTLog(@"键盘已显示");
    WTTraceNativeSettings(@"键盘已显示");
    WTObserveVisibleSettings();
    WTReloadKeyboard(@"appear", NO);
    WTAppearingController = nil;
    WTPreAppearanceViews = nil;
}

static void WTKeyboardDidDisappear(id controller, SEL selector, BOOL animated) {
    WTOriginalDidDisappear(controller, selector, animated);
    if (WTKeyboardController != controller) return;
    WTStopObservingSettings();
    WTLayoutEditing = NO;
    WTCloseKeyLayoutEditor();
    WTPrepareClickSound(nil);
    WTLastAppliedRoot = nil;
    WTAppearingController = nil;
    WTPreAppearanceViews = nil;
    WTInputRoot = nil;
    WTLog(@"键盘已收起");
    WTFlushDiagnostics();
}

void WTInstallKeyboardTheme(void) {
    WTInstallKeyLayoutEditor();
    WTOriginalKeyboardAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewWillAppear:),
        (IMP)WTKeyboardAppear, 'v', 3);
    WTOriginalDidAppear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewDidAppear:),
        (IMP)WTKeyboardDidAppear, 'v', 3);
    WTOriginalDidDisappear = (void (*)(id, SEL, BOOL))WTReplaceMethod(
        NSClassFromString(@"WBInputViewController"), @selector(viewDidDisappear:),
        (IMP)WTKeyboardDidDisappear, 'v', 3);
    WTCurrent = WTReadKeyboardSettings(NULL);
    Class key = NSClassFromString(@"WBKeyView");
    WTKeyboardKeyClass = key;
    WTFunctionToolbarClass = NSClassFromString(@"WBFunctionToolBar");
    WTReturnKeyClass = NSClassFromString(@"WBReturnKeyView");
    WTOriginalReturnText = (NSString *(*)(id, SEL))WTReplaceMethod(WTReturnKeyClass,
        NSSelectorFromString(@"mainTextForCurrentState"), (IMP)WTCustomReturnText, '@', 2);
    WTOriginalReturnStyle = (void (*)(id, SEL))WTReplaceMethod(WTReturnKeyClass,
        NSSelectorFromString(@"updateReturnStyle"), (IMP)WTReturnStyleChanged, 'v', 2);
    WTOriginalKeyLayout = (void (*)(id, SEL))WTReplaceMethod(key, @selector(layoutSubviews),
                                                            (IMP)WTKeyLayout, 'v', 2);
    WTOriginalBackground = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"backgroundColorForCurrentState"),
                                                           (IMP)WTBackground, '@', 2);
    WTOriginalKeyShadowColor = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"shadowColorForCurrentState"),
                                                              (IMP)WTKeyShadowColor, '@', 2);
    WTOriginalTint = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"tintColorForCurrentState"),
                                                     (IMP)WTTextTint, '@', 2);
    WTOriginalSubTint = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"subTintColorForCurrentState"),
                                                       (IMP)WTSubTextTint, '@', 2);
    WTOriginalForeground = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"foregroundImageForCurrentState"),
                                                           (IMP)WTForeground, '@', 2);
    WTOriginalItemRadius = (CGFloat (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBKeyViewItem"),
        @selector(cornerRadius), (IMP)WTItemRadius, 'd', 2);
    SEL titleSetter = NSSelectorFromString(@"setTitle:");
    SEL upTitleSetter = NSSelectorFromString(@"setUpTitle:");
    Method title = key ? class_getInstanceMethod(key, titleSetter) : NULL;
    Method upTitle = key ? class_getInstanceMethod(key, upTitleSetter) : NULL;
    if (title && strcmp(method_getTypeEncoding(title), "v24@0:8@16") == 0)
        WTOriginalSetTitle = (void (*)(id, SEL, NSString *))method_setImplementation(title, (IMP)WTSetTitle);
    if (upTitle && strcmp(method_getTypeEncoding(upTitle), "v24@0:8@16") == 0)
        WTOriginalSetUpTitle = (void (*)(id, SEL, NSString *))method_setImplementation(upTitle, (IMP)WTSetUpTitle);
    WTOriginalIcon = (id (*)(id, SEL))WTReplaceMethod(key, NSSelectorFromString(@"imageForCurrentState"),
                                                     (IMP)WTKeyIcon, '@', 2);
    WTOriginalCandidateFont = (id (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBSplitCandidateView"),
        NSSelectorFromString(@"syllablesViewItemFont"), (IMP)WTCandidateFont, '@', 2);

    WTToolBarButtonClass = NSClassFromString(@"WBToolBarButton");
    Class button = NSClassFromString(@"WBButton");
    Method buttonImage = button ? class_getInstanceMethod(button, @selector(setImage:forState:)) : NULL;
    if (buttonImage && strcmp(method_getTypeEncoding(buttonImage), "v32@0:8@16Q24") == 0)
        WTOriginalSetButtonImage = (void (*)(UIButton *, SEL, UIImage *, UIControlState))WTReplaceMethod(
            button, @selector(setImage:forState:), (IMP)WTSetButtonImage, 'v', 4);
    SEL backgroundSetter = @selector(setBackgroundColor:);
    Method buttonBackground = class_getInstanceMethod(button, backgroundSetter);
    char backgroundReturn[8] = {0}, backgroundArgument[16] = {0};
    if (buttonBackground && method_getNumberOfArguments(buttonBackground) == 3) {
        method_getReturnType(buttonBackground, backgroundReturn, sizeof(backgroundReturn));
        method_getArgumentType(buttonBackground, 2, backgroundArgument, sizeof(backgroundArgument));
    }
    if (backgroundReturn[0] == 'v' && backgroundArgument[0] == '@') {
        WTOriginalButtonBackground = (void (*)(UIButton *, SEL, UIColor *))method_getImplementation(buttonBackground);
        class_replaceMethod(button, backgroundSetter, (IMP)WTSetToolbarBackground, method_getTypeEncoding(buttonBackground));
    }
    Method pointInside = class_getInstanceMethod(button, @selector(pointInside:withEvent:));
    char pointArgument[32] = {0}, eventArgument[8] = {0};
    if (pointInside && method_getNumberOfArguments(pointInside) == 4) {
        method_getArgumentType(pointInside, 2, pointArgument, sizeof(pointArgument));
        method_getArgumentType(pointInside, 3, eventArgument, sizeof(eventArgument));
    }
    if (strncmp(pointArgument, "{CGPoint=dd}", 12) == 0 && eventArgument[0] == '@')
        WTOriginalButtonPointInside = (BOOL (*)(UIButton *, SEL, CGPoint, UIEvent *))
            WTReplaceMethod(button, @selector(pointInside:withEvent:), (IMP)WTLogoPointInside, 'B', 4);
    WTOriginalLogoHidden = (void (*)(UIButton *, SEL, BOOL))WTReplaceMethod(button,
        @selector(setHidden:), (IMP)WTLogoSetHidden, 'v', 3);
    Method logoAlpha = class_getInstanceMethod(button, @selector(setAlpha:));
    char alphaArgument[8] = {0}, alphaReturn[8] = {0};
    if (logoAlpha && method_getNumberOfArguments(logoAlpha) == 3) {
        method_getArgumentType(logoAlpha, 2, alphaArgument, sizeof(alphaArgument));
        method_getReturnType(logoAlpha, alphaReturn, sizeof(alphaReturn));
    }
    if (alphaArgument[0] == 'd' && alphaReturn[0] == 'v') {
        WTOriginalLogoAlpha = (void (*)(UIButton *, SEL, CGFloat))method_getImplementation(logoAlpha);
        class_replaceMethod(button, @selector(setAlpha:), (IMP)WTLogoSetAlpha, method_getTypeEncoding(logoAlpha));
    }
    WTOriginalControlCenterLayout = (void (*)(UIView *, SEL))WTReplaceMethod(NSClassFromString(@"WBControlCenterView"),
        @selector(layoutSubviews), (IMP)WTControlCenterLayout, 'v', 2);
    WTOriginalButtonLayout = (void (*)(UIView *, SEL))WTReplaceMethod(button, @selector(layoutSubviews),
                                                      (IMP)WTButtonLayout, 'v', 2);
    WTOriginalToolLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTToolBarButtonClass, @selector(layoutSubviews),
                                                      (IMP)WTToolLayout, 'v', 2);
    WTCandidateViewClass = NSClassFromString(@"WBCandidateView");
    WTCandidateCellClass = NSClassFromString(@"WBCandidateCell");
    WTOriginalSplitCandidateLayout = (void (*)(UIView *, SEL))WTReplaceMethod(NSClassFromString(@"WBSplitCandidateView"),
        @selector(layoutSubviews), (IMP)WTSplitCandidateLayout, 'v', 2);
    WTOriginalCandidateCellLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTCandidateCellClass,
        @selector(layoutSubviews), (IMP)WTCandidateCellLayout, 'v', 2);
    Class candidateWord = NSClassFromString(@"KBIMECandidateWord");
    SEL width = NSSelectorFromString(@"widthForArrangeView:attributes:horizontalEdges:limitedWidth:");
    Method candidateWidth = class_getInstanceMethod(candidateWord, width);
    if (candidateWidth && strcmp(method_getTypeEncoding(candidateWidth), "d48@0:8@16@24d32d40") == 0)
        WTOriginalCandidateWidth = (CGFloat (*)(id, SEL, id, NSDictionary *, CGFloat, CGFloat))
            WTReplaceMethod(candidateWord, width, (IMP)WTCandidateWidth, 'd', 6);
    WTOriginalCandidateLayout = (void (*)(UIView *, SEL))WTReplaceMethod(WTCandidateViewClass,
        @selector(layoutSubviews), (IMP)WTCandidateLayout, 'v', 2);
    WTOriginalCandidateText = (void (*)(UIView *, SEL))WTReplaceMethod(WTCandidateCellClass,
        NSSelectorFromString(@"applyLabelAttributedText"), (IMP)WTCandidateText, 'v', 2);
    WTOriginalCandidateFocus = (void (*)(UIView *, SEL))WTReplaceMethod(WTCandidateCellClass,
        NSSelectorFromString(@"updateHighlightedBg"), (IMP)WTCandidateFocus, 'v', 2);
    Class factory = NSClassFromString(@"WBUIFactory");
    WTOriginalLogoFactory = (UIButton *(*)(id, SEL))WTReplaceMethod(factory ? object_getClass(factory) : Nil,
        NSSelectorFromString(@"logoButton"), (IMP)WTLogoFactory, '@', 2);
    WTOriginalToolbarAppearance = (void (*)(id, SEL))WTReplaceMethod(NSClassFromString(@"WBFunctionToolBar"),
        NSSelectorFromString(@"updateButtonsAppearance"), (IMP)WTToolbarAppearance, 'v', 2);
    Class mainInput = NSClassFromString(@"WBMainInputView");
    WTOriginalInputLayout = (void (*)(id, SEL))WTReplaceMethod(mainInput,
        @selector(layoutSubviews), (IMP)WTInputLayout, 'v', 2);
    WTOriginalBottomPanelAnimating = (void (*)(UIView *, SEL, BOOL))WTReplaceMethod(mainInput,
        NSSelectorFromString(@"setAnimatingBottomPanel:"), (IMP)WTBottomPanelAnimating, 'v', 3);
    WTInstallClickSound();
    static int reloadToken;
    NSString *notification = WTReloadNotificationName();
    uint32_t status = NOTIFY_STATUS_INVALID_NAME;
    if (notification) {
        status = notify_register_dispatch(notification.UTF8String, &reloadToken, dispatch_get_main_queue(),
            ^(__unused int token) { WTReloadKeyboard(@"notification", YES); });
    }
    NSString *editNotification = WTKeyLayoutNotification();
    if (editNotification) {
        static int editorToken;
        notify_register_dispatch(editNotification.UTF8String, &editorToken, dispatch_get_main_queue(),
            ^(__unused int token) { WTUpdateLayoutSession(); });
    }
    WTLog(@"外观回调 显示=%d/%d 收起=%d 布局=%d 按键=%d 填充=%d 边缘=%d 字体=%d/%d 图标=%d 回车=%d 工具栏=%d/%d 标识=%d 候选栏=%d/%d/%d 通知=%u",
          WTOriginalKeyboardAppear != NULL, WTOriginalDidAppear != NULL, WTOriginalDidDisappear != NULL,
          WTOriginalInputLayout != NULL, WTOriginalKeyLayout != NULL, WTOriginalBackground != NULL,
          WTOriginalForeground != NULL, WTOriginalSetTitle != NULL, WTOriginalSetUpTitle != NULL,
          WTOriginalIcon != NULL, WTOriginalReturnStyle != NULL, WTOriginalToolbarAppearance != NULL,
          WTOriginalSetButtonImage != NULL, WTOriginalLogoFactory != NULL, WTOriginalCandidateLayout != NULL,
          WTOriginalCandidateText != NULL, WTOriginalCandidateFocus != NULL, status);
}
