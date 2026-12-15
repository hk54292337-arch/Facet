#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface UIViewController (WCRenewThrottle)
- (void)wc_presentViewController:(UIViewController *)vc animated:(BOOL)flag completion:(void (^)(void))completion;
@end

@implementation UIViewController (WCRenewThrottle)

+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = [UIViewController class];
        Method original = class_getInstanceMethod(cls, @selector(presentViewController:animated:completion:));
        Method swizzled = class_getInstanceMethod(cls, @selector(wc_presentViewController:animated:completion:));
        if (original && swizzled) {
            method_exchangeImplementations(original, swizzled);
        }
    });
}

- (void)wc_presentViewController:(UIViewController *)vc animated:(BOOL)flag completion:(void (^)(void))completion {
    BOOL suppress = NO;

    if ([vc isKindOfClass:[UIAlertController class]]) {
        UIAlertController *alert = (UIAlertController *)vc;
        if ([alert.title isEqualToString:@"授权即将到期"]) {
            for (UIAlertAction *action in alert.actions) {
                if ([action.title isEqualToString:@"购卡点我"]) {
                    @try {
                        [action setValue:@"查看价格" forKey:@"title"];
                    } @catch (__unused NSException *e) {}
                }
            }

            NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
            NSTimeInterval now = [NSDate date].timeIntervalSince1970 + [d doubleForKey:@"license.clockOffset"];
            NSTimeInterval expiry = [d doubleForKey:@"license.expires"];
            NSString *key = [NSString stringWithFormat:@"license.renewReminder.nativeDay.v1.%.0f", expiry];
            NSTimeInterval last = [d doubleForKey:key];

            if (last > 0 && now - last < 24 * 3600) {
                suppress = YES;
            } else {
                [d setDouble:now forKey:key];
            }
        }
    }

    if (suppress) {
        if (completion) completion();
        return;
    }

    [self wc_presentViewController:vc animated:flag completion:completion];
}

@end
