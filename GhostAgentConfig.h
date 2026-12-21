#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const GhostAgentPrefsPath;
extern NSString *const GhostAgentMacrosPath;
extern NSString *const GhostAgentPrefsDomain;
extern NSString *const GhostAgentPrefsChangedNotification;

@interface GhostAgentConfig : NSObject

+ (instancetype)sharedConfig;
- (void)reload;

- (BOOL)isEnabled;
- (BOOL)fastModeEnabled;
- (BOOL)macroCacheEnabled;
- (NSString *)apiBaseURL;
- (NSString *)apiKey;
- (NSString *)modelName;
- (NSInteger)maxSteps;
- (NSTimeInterval)stepDelay;

- (nullable NSArray<NSDictionary *> *)cachedMacroForGoal:(NSString *)goal;
- (void)saveMacro:(NSArray<NSDictionary *> *)actions forGoal:(NSString *)goal;
- (void)clearMacroCache;

@end

NS_ASSUME_NONNULL_END
