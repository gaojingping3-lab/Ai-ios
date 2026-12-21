#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const GhostAgentPrefsPath;
extern NSString *const GhostAgentPrefsDomain;
extern NSString *const GhostAgentPrefsChangedNotification;

@interface GhostAgentConfig : NSObject

+ (instancetype)sharedConfig;
- (void)reload;

- (BOOL)isEnabled;
- (NSString *)apiBaseURL;
- (NSString *)apiKey;
- (NSString *)modelName;
- (NSInteger)maxSteps;
- (NSTimeInterval)stepDelay;

@end

NS_ASSUME_NONNULL_END
