#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *const WTEnabled;
FOUNDATION_EXPORT NSString *const WTPalette;
enum { WTPaletteOriginal = 3, WTPaletteMatte = 4 };
FOUNDATION_EXPORT NSString *const WTRadius;
FOUNDATION_EXPORT NSString *const WTGap;
FOUNDATION_EXPORT NSString *const WTFont;
FOUNDATION_EXPORT NSString *const WTAutoReload;
FOUNDATION_EXPORT NSString *const WTCustomColors;
FOUNDATION_EXPORT NSString *const WTFontAsset;
FOUNDATION_EXPORT NSString *const WTIconAssets;
FOUNDATION_EXPORT NSString *const WTAudioAsset;
FOUNDATION_EXPORT NSString *const WTReturnMode;
FOUNDATION_EXPORT NSString *const WTReturnText;
typedef NS_ENUM(NSInteger, WTReturnStyle) {
    WTReturnOriginal, WTReturnCustomText, WTReturnCustomImage
};
FOUNDATION_EXPORT NSString *const WTReturnStatesKey;
FOUNDATION_EXPORT NSString *const WTCandidateBackgroundVisible;
FOUNDATION_EXPORT NSString *const WTToolbarBackgroundVisible;
FOUNDATION_EXPORT NSString *const WTFontLibrary;
FOUNDATION_EXPORT NSString *const WTAudioLibrary;
FOUNDATION_EXPORT NSString *const WTVersion;
FOUNDATION_EXPORT NSString *const WTRevision;
FOUNDATION_EXPORT NSString *const WTLiveApply;
FOUNDATION_EXPORT NSString *const WTShuangpinEnabled;
FOUNDATION_EXPORT NSString *const WTShuangpinScheme;
FOUNDATION_EXPORT NSString *const WTShuangpinFullLabel;
FOUNDATION_EXPORT NSString *const WTShuangpinHintSize;
FOUNDATION_EXPORT NSDictionary *WTDefaults(void);
FOUNDATION_EXPORT NSDictionary *WTValidatedSettings(NSDictionary *saved);
FOUNDATION_EXPORT BOOL WTValidCaption(id text);
FOUNDATION_EXPORT BOOL WTValidColorComponents(id value);
