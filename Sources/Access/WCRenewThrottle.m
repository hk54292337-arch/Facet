#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface UIViewController (WCRenewThrottle)
- (void)wc_presentViewController:(UIViewController *)vc animated:(BOOL)flag completion:(void (^)(void))completion;
@end

@implementation UIViewController (WCRenewThrottle)

+ (NSDictionary *)wc_reminderConfig {
    NSData *data = [[NSUserDefaults standardUserDefaults] dataForKey:@"trial.cloud.config.v1"];
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return nil;
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![root isKindOfClass:[NSDictionary class]]) return nil;
    id cfg = root[@"renewReminder"];
    if (![cfg isKindOfClass:[NSDictionary class]]) cfg = root[@"licenseReminder"];
    return [cfg isKindOfClass:[NSDictionary class]] ? cfg : nil;
}

+ (double)wc_number:(NSDictionary *)cfg key:(NSString *)key fallback:(double)fallback {
    id value = cfg[key];
    return [value isKindOfClass:[NSNumber class]] ? [(NSNumber *)value doubleValue] : fallback;
}

+ (BOOL)wc_bool:(NSDictionary *)cfg key:(NSString *)key fallback:(BOOL)fallback {
    id value = cfg[key];
    return [value isKindOfClass:[NSNumber class]] ? [(NSNumber *)value boolValue] : fallback;
}

+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = [UIViewController class];
        Method original = class_getInstanceMethod(cls, @selector(presentViewController:animated:completion:));
        Method swizzled = class_getInstanceMethod(cls, @selector(wc_presentViewController:animated:completion:));
        if (original && swizzled) method_exchangeImplementations(original, swizzled);
    });
}

- (void)wc_presentViewController:(UIViewController *)vc animated:(BOOL)flag completion:(void (^)(void))completion {
    BOOL suppress = NO;

    if ([vc isKindOfClass:[UIAlertController class]]) {
        UIAlertController *alert = (UIAlertController *)vc;
        if ([alert.title isEqualToString:@"授权即将到期"]) {
            for (UIAlertAction *action in alert.actions) {
                if ([action.title isEqualToString:@"购卡点我"]) {
                    @try { [action setValue:@"查看价格" forKey:@"title"]; }
                    @catch (__unused NSException *e) {}
                }
            }

            NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
            NSDictionary *cfg = [UIViewController wc_reminderConfig];
            BOOL enabled = [UIViewController wc_bool:cfg key:@"enabled" fallback:YES];
            double threshold = [UIViewController wc_number:cfg key:@"thresholdHours" fallback:48.0];
            double interval = [UIViewController wc_number:cfg key:@"intervalHours" fallback:24.0];
            threshold = MIN(MAX(threshold, 1.0), 720.0);
            interval = MIN(MAX(interval, 0.0), 168.0);

            NSTimeInterval now = [NSDate date].timeIntervalSince1970 + [d doubleForKey:@"license.clockOffset"];
            NSTimeInterval expiry = [d doubleForKey:@"license.expires"];

            if (!enabled) {
                suppress = YES;
            } else if (expiry > 0) {
                NSTimeInterval remaining = expiry - now;
                if (remaining <= 0 || remaining > threshold * 3600.0) suppress = YES;
            }

            if (!suppress) {
                NSString *key = [NSString stringWithFormat:@"license.renewReminder.native.v1.%.0f", expiry];
                NSTimeInterval last = [d doubleForKey:key];
                if (interval > 0 && last > 0 && now - last < interval * 3600.0) {
                    suppress = YES;
                } else {
                    [d setDouble:now forKey:key];
                }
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
