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

// v9 架构（根治「字母与角标重合」）：
// 不再创建独立角标 view、也不再对主字母做 transform 上移。改为把「主字母 + 双拼提示」
// 合并进同一个 label 的富文本（第一行字母、其余行提示）。字母与提示同属一段文本，
// 微信无论用什么路径重置 label 的位置/transform/复用，都无法让两者分离重合。
// 在 WBKeyView 的 layoutSubviews / setTitle: / setUpTitle: 中调用即可。
FOUNDATION_EXPORT void WTApplyShuangpinHint(UIView *key, NSDictionary *settings);

// 视图复用/收起唤醒后重新注入富文本（内部就是再走一次 apply，天然幂等）。
// 仅当该键当前正显示双拼提示时生效，非字母键/英文面板/未启用时不会误伤 label。
FOUNDATION_EXPORT void WTReassertShuangpinHint(UIView *key, NSDictionary *settings);

// 兼容旧签名：v9 不再使用 transform，下列两函数为 no-op，保留以免改动 WTKeyboard.m。
FOUNDATION_EXPORT CGAffineTransform WTShuangpinSuspendLabelTransform(UIView *label);
FOUNDATION_EXPORT void WTShuangpinRestoreLabelTransform(UIView *label, CGAffineTransform transform);
