#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface GhostAgentHUD : NSObject

+ (instancetype)sharedHUD;
- (void)install;
- (void)refreshVisibility;

@end

NS_ASSUME_NONNULL_END
