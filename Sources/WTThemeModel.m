#import "WTThemeModel.h"
#import "WTCaptionFont.h"
#import "WTKeyLayout.h"
#import <math.h>

NSString *const WTEnabled = @"enabled";
NSString *const WTPalette = @"palette";
NSString *const WTRadius = @"radius";
NSString *const WTGap = @"gap";
NSString *const WTFont = @"font";
NSString *const WTAutoReload = @"autoReload";
NSString *const WTCustomColors = @"customColors";
NSString *const WTFontAsset = @"fontAsset";
NSString *const WTIconAssets = @"iconAssets";
NSString *const WTAudioAsset = @"audioAsset";
NSString *const WTReturnMode = @"returnMode";
NSString *const WTReturnText = @"returnText";
NSString *const WTReturnStatesKey = @"returnStates";
NSString *const WTCandidateBackgroundVisible = @"candidateVisible";
NSString *const WTToolbarBackgroundVisible = @"toolbarBackgroundVisible";
NSString *const WTFontLibrary = @"fontLibrary";
NSString *const WTAudioLibrary = @"audioLibrary";
NSString *const WTRevision = @"revision";
NSString *const WTLiveApply = @"applyWhileVisible";
NSString *const WTShuangpinEnabled = @"shuangpinEnabled";
NSString *const WTShuangpinScheme = @"shuangpinScheme";
NSString *const WTShuangpinFullLabel = @"shuangpinFullLabel";
NSString *const WTShuangpinHintSize = @"shuangpinHintSize";

NSDictionary *WTDefaults(void) {
    return @{WTEnabled:@NO, WTPalette:@(WTPaletteOriginal), WTRadius:@9, WTGap:@0, WTFont:@0,
             WTAutoReload:@YES, WTCustomColors:@{}, WTFontAsset:@{}, WTIconAssets:@{}, WTAudioAsset:@{}, WTReturnMode:@(WTReturnOriginal), WTReturnText:@"", @"elementMetrics":@{}, WTReturnStatesKey:@{}, WTLogoKey:@{}, WTCandidateBackgroundVisible:@YES, WTToolbarBackgroundVisible:@YES, WTSpaceKey:@{}, WTFontLibrary:@[], WTAudioLibrary:@[], @"colorHistory":@{}, @"favoriteColors":@[], WTKeyLayouts:@{}, WTKeyReplacementText:@{}, WTLinkedKeyLayouts:@{}, WTKeyAppearance:@{},
             WTKeySwaps:@[], WTKeyColorMode:@YES, WTKeyShadowMode:@YES, WTGlobalKeyShadow:@{},
             WTShuangpinEnabled:@NO, WTShuangpinScheme:@"xiaohe", WTShuangpinFullLabel:@NO, WTShuangpinHintSize:@11};
}

NSDictionary *WTValidatedSettings(NSDictionary *saved) {
    NSMutableDictionary *valid = [WTDefaults() mutableCopy];
    valid[WTKeyLayouts] = WTValidatedKeyLayouts(saved[WTKeyLayouts]);
    valid[WTKeyReplacementText] = WTValidatedKeyReplacementText(saved[WTKeyReplacementText]);
    valid[WTLinkedKeyLayouts] = WTValidatedLinkedKeyLayouts(saved[WTLinkedKeyLayouts]);
    valid[WTKeyAppearance] = WTValidatedKeyAppearance(saved[WTKeyAppearance]);
    valid[WTKeySwaps] = WTValidatedKeySwaps(saved[WTKeySwaps]);
    valid[WTGlobalKeyShadow] = WTValidatedShadow(saved[WTGlobalKeyShadow]);
    for (NSString *key in @[WTKeyColorMode, WTKeyShadowMode, WTShuangpinEnabled, WTShuangpinFullLabel]) {
        if ([saved[key] isEqual:@YES] || [saved[key] isEqual:@NO]) valid[key] = saved[key];
    }
    NSString *scheme = saved[WTShuangpinScheme];
    if ([scheme isKindOfClass:NSString.class] && [scheme length] <= 32) valid[WTShuangpinScheme] = scheme;
    NSDictionary *maximum = @{WTEnabled:@1, WTPalette:@(WTPaletteMatte), WTRadius:@14, WTGap:@3, WTFont:@2,
                              WTAutoReload:@1, WTLiveApply:@1, WTReturnMode:@(WTReturnCustomImage), WTCandidateBackgroundVisible:@1, WTToolbarBackgroundVisible:@1,
                              WTShuangpinHintSize:@16};
    for (NSString *key in maximum) {
        NSNumber *number = saved[key];
        if ([number isKindOfClass:NSNumber.class] && isfinite(number.doubleValue) &&
            number.doubleValue >= 0 && number.doubleValue <= [maximum[key] doubleValue]) {
            valid[key] = number;
        }
    }
    for (NSString *key in @[WTCustomColors, WTFontAsset, WTIconAssets, WTAudioAsset, @"elementMetrics", WTReturnStatesKey, WTLogoKey, WTSpaceKey, @"colorHistory"]) {
        if ([saved[key] isKindOfClass:NSDictionary.class]) valid[key] = saved[key];
    }
    WTRewriteCaptionFontReferences(valid, ^NSString *(__unused NSString *styleKey, NSString *filename) {
        return filename;
    });
    WTSetLogoSystemFont(valid, WTLogoUsesSystemFont(valid[WTLogoKey]));
    for (NSString *key in @[@"favoriteColors", WTFontLibrary, WTAudioLibrary]) {
        if ([saved[key] isKindOfClass:NSArray.class]) valid[key] = saved[key];
    }
    NSString *returnText = saved[WTReturnText];
    if (WTValidCaption(returnText)) {
        valid[WTReturnText] = returnText;
    }
    NSString *revision = saved[WTRevision];
    if ([revision isKindOfClass:NSString.class] && [[NSUUID alloc] initWithUUIDString:revision]) {
        valid[WTRevision] = revision;
    }
    return [valid copy];
}

BOOL WTValidCaption(id text) {
    return [text isKindOfClass:NSString.class] && [text length] > 0 && [text length] <= 64 &&
           [(NSString *)text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location == NSNotFound;
}

BOOL WTValidColorComponents(id value) {
    if (![value isKindOfClass:NSArray.class] || [value count] != 4) return NO;
    for (id component in value) {
        if (![component isKindOfClass:NSNumber.class]) return NO;
        double number = [component doubleValue];
        if (!isfinite(number) || number < 0 || number > 1) return NO;
    }
    return YES;
}
