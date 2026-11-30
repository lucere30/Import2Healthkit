#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// HealthKit 在参数不合法时（例如单位与数据类型不匹配、结束时间早于开始时间、
/// 请求写入一个只读类型）会抛出 Objective-C 异常，Swift 无法直接捕获，
/// 不处理的话整个 App 会闪退。这里用 @try/@catch 包一层。
@interface I2HObjC : NSObject

/// 执行 block；如果抛出 NSException，返回 "名称: 原因"，否则返回 nil。
+ (nullable NSString *)catchException:(void (NS_NOESCAPE ^)(void))block;

@end

NS_ASSUME_NONNULL_END
