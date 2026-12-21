#import "GhostAgentRootListController.h"
#import <CoreFoundation/CoreFoundation.h>
#import <Preferences/PSSpecifier.h>

static NSString *const kPrefsPath = @"/var/mobile/Library/Preferences/com.axs.ghostagent.plist";
static NSString *const kPrefsDomain = @"com.axs.ghostagent";
static NSString *const kPrefsNotify = @"com.axs.ghostagent.prefs-changed";

@implementation GhostAgentRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"GhostAgentRoot" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"GhostAgent AI";
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath] ?: @{};
    NSString *key = [specifier propertyForKey:@"key"];
    if (key && prefs[key] != nil) {
        return prefs[key];
    }
    return [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length == 0) {
        return;
    }
    NSMutableDictionary *prefs = [[NSDictionary dictionaryWithContentsOfFile:kPrefsPath] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (value != nil) {
        prefs[key] = value;
    } else {
        [prefs removeObjectForKey:key];
    }
    [prefs writeToFile:kPrefsPath atomically:YES];

    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kPrefsDomain];
    [defaults setPersistentDomain:prefs forName:kPrefsDomain];
    [defaults synchronize];

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kPrefsNotify,
                                         NULL, NULL, true);
}

@end
