#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "GhostAgentConfig.h"
#import "GhostAgentHUD.h"

static BOOL GhostAgentIsSpringBoard(void) {
    NSString *name = [NSProcessInfo processInfo].processName;
    if ([name isEqualToString:@"SpringBoard"] || [name isEqualToString:@"com.apple.springboard"]) {
        return YES;
    }
    return NSClassFromString(@"SpringBoard") != nil;
}

__attribute__((constructor))
static void GhostAgentInit(void) {
    @autoreleasepool {
        if (!GhostAgentIsSpringBoard()) {
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            (void)[GhostAgentConfig sharedConfig];
            [[GhostAgentHUD sharedHUD] install];
        });
    }
}
