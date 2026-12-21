#import "GhostAgentConfig.h"
#import <CoreFoundation/CoreFoundation.h>

NSString *const GhostAgentPrefsPath = @"/var/mobile/Library/Preferences/com.axs.ghostagent.plist";
NSString *const GhostAgentMacrosPath = @"/var/mobile/Library/Preferences/com.axs.ghostagent.macros.plist";
NSString *const GhostAgentPrefsDomain = @"com.axs.ghostagent";
NSString *const GhostAgentPrefsChangedNotification = @"com.axs.ghostagent.prefs-changed";

static void GhostAgentPrefsDarwinCallback(CFNotificationCenterRef center,
                                          void *observer,
                                          CFStringRef name,
                                          const void *object,
                                          CFDictionaryRef userInfo) {
    [[GhostAgentConfig sharedConfig] reload];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:GhostAgentPrefsChangedNotification object:nil];
    });
}

@interface GhostAgentConfig ()
@property (nonatomic, strong) NSDictionary *prefs;
@end

@implementation GhostAgentConfig

+ (instancetype)sharedConfig {
    static GhostAgentConfig *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        GhostAgentPrefsDarwinCallback,
                                        (__bridge CFStringRef)GhostAgentPrefsChangedNotification,
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}

- (void)reload {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:GhostAgentPrefsPath];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:GhostAgentPrefsDomain];
        [defaults synchronize];
        dict = [defaults persistentDomainForName:GhostAgentPrefsDomain] ?: @{};
    }
    @synchronized (self) {
        _prefs = [dict copy];
    }
}

- (id)valueForKey:(NSString *)key {
    @synchronized (self) {
        return self.prefs[key];
    }
}

- (BOOL)isEnabled {
    id v = [self valueForKey:@"enabled"];
    return v ? [v boolValue] : YES;
}

- (BOOL)fastModeEnabled {
    id v = [self valueForKey:@"fastMode"];
    return v ? [v boolValue] : YES;
}

- (BOOL)macroCacheEnabled {
    id v = [self valueForKey:@"useMacroCache"];
    return v ? [v boolValue] : YES;
}

- (NSString *)apiBaseURL {
    id v = [self valueForKey:@"apiBaseURL"];
    NSString *s = [v isKindOfClass:[NSString class]] ? [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
    if (s.length == 0) {
        return @"https://api.deepseek.com";
    }
    while ([s hasSuffix:@"/"]) {
        s = [s substringToIndex:s.length - 1];
    }
    return s;
}

- (NSString *)apiKey {
    id v = [self valueForKey:@"apiKey"];
    return [v isKindOfClass:[NSString class]] ? [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
}

- (NSString *)modelName {
    id v = [self valueForKey:@"model"];
    NSString *s = [v isKindOfClass:[NSString class]] ? [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
    return s.length > 0 ? s : @"deepseek-flash";
}

- (NSInteger)maxSteps {
    id v = [self valueForKey:@"maxSteps"];
    NSInteger n = v ? [v integerValue] : 15;
    if (n < 1) n = 1;
    if (n > 50) n = 50;
    return n;
}

- (NSTimeInterval)stepDelay {
    id v = [self valueForKey:@"stepDelay"];
    double d = v ? [v doubleValue] : 0.5;
    if (d < 0.2) d = 0.2;
    if (d > 10.0) d = 10.0;
    return d;
}

#pragma mark - Local macro cache

- (NSString *)normalizedGoalKey:(NSString *)goal {
    return [goal stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (nullable NSArray<NSDictionary *> *)cachedMacroForGoal:(NSString *)goal {
    NSString *key = [self normalizedGoalKey:goal];
    if (key.length == 0) {
        return nil;
    }
    @synchronized (self) {
        NSDictionary *macros = [NSDictionary dictionaryWithContentsOfFile:GhostAgentMacrosPath];
        id list = [macros isKindOfClass:[NSDictionary class]] ? macros[key] : nil;
        if ([list isKindOfClass:[NSArray class]] && [(NSArray *)list count] > 0) {
            return (NSArray<NSDictionary *> *)list;
        }
        return nil;
    }
}

- (void)saveMacro:(NSArray<NSDictionary *> *)actions forGoal:(NSString *)goal {
    NSString *key = [self normalizedGoalKey:goal];
    if (key.length == 0 || actions.count == 0) {
        return;
    }
    @synchronized (self) {
        NSMutableDictionary *macros = [[NSDictionary dictionaryWithContentsOfFile:GhostAgentMacrosPath] mutableCopy] ?: [NSMutableDictionary dictionary];
        macros[key] = [actions copy];
        [macros writeToFile:GhostAgentMacrosPath atomically:YES];
    }
}

- (void)clearMacroCache {
    @synchronized (self) {
        [[NSFileManager defaultManager] removeItemAtPath:GhostAgentMacrosPath error:nil];
    }
}

@end
