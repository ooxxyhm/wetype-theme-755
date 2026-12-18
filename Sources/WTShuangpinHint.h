#import <UIKit/UIKit.h>

// 设置项 key（存入共享 plist）
FOUNDATION_EXPORT NSString *const WTShuangpinEnabled;    // 是否启用角标
FOUNDATION_EXPORT NSString *const WTShuangpinScheme;     // 方案标识，目前支持 xiaohe
FOUNDATION_EXPORT NSString *const WTShuangpinFullLabel;   // 完整模式：连单声母也写出
FOUNDATION_EXPORT NSString *const WTShuangpinHintSize;    // 角标字号 pt

// 小鹤双拼 26 键映射：@{字母: @{@"s":声母, @"y":韵母}}
FOUNDATION_EXPORT NSDictionary<NSString *, NSDictionary *> *WTShuangpinXiaoheMap(void);
FOUNDATION_EXPORT NSArray<NSArray<NSString *> *> *WTShuangpinSchemes(void);

// 根据设置生成某个键的角标文字（智能省略单声母 / 完整模式）
FOUNDATION_EXPORT NSString *WTShuangpinHintText(NSDictionary *settings, NSString *letter);

// 在 WBKeyView 的 layoutSubviews 中调用；内部自行读取设置、创建/移除角标
FOUNDATION_EXPORT void WTApplyShuangpinHint(UIView *key, NSDictionary *settings);

// 供原按键字号布局（WTSizeLabel）在读写 label.frame 前后调用：
// 角标显示时主字母被 transform 上移，frame 语义会变成"变换后包围盒"，
// 若被字号逻辑当作原始 frame 缓存会导致字母漂移回位。
// 计算前 suspend 归位并返回原 transform，计算后 restore 还原。
FOUNDATION_EXPORT CGAffineTransform WTShuangpinSuspendLabelTransform(UIView *label);
FOUNDATION_EXPORT void WTShuangpinRestoreLabelTransform(UIView *label, CGAffineTransform transform);
