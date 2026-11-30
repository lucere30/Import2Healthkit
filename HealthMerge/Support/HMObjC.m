#import "HMObjC.h"

@implementation HMObjC

+ (nullable NSString *)catchException:(void (NS_NOESCAPE ^)(void))block {
    @try {
        block();
        return nil;
    }
    @catch (NSException *exception) {
        return [NSString stringWithFormat:@"%@: %@", exception.name, exception.reason ?: @""];
    }
}

@end
