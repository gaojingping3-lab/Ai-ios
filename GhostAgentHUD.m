#import "GhostAgentHUD.h"
#import "GhostAgentClient.h"
#import "GhostAgentConfig.h"
#import "GhostAgentTouch.h"
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>

typedef CFTypeRef GhostCFUserNotificationRef;
typedef GhostCFUserNotificationRef (*CFUNCreateFn)(CFAllocatorRef, CFTimeInterval, CFOptionFlags, SInt32 *, CFDictionaryRef);
typedef SInt32 (*CFUNReceiveFn)(GhostCFUserNotificationRef, CFTimeInterval, CFOptionFlags *);
typedef CFTypeRef (*CFUNGetRespValFn)(GhostCFUserNotificationRef, CFStringRef, CFIndex);

@interface GhostAgentPassThroughWindow : UIWindow
@property (nonatomic, weak) UIView *interactivePill;
@property (nonatomic, weak) UIView *interactivePanel;
@end

@implementation GhostAgentPassThroughWindow

- (BOOL)canBecomeKeyWindow {
    return YES;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.interactivePanel && !self.interactivePanel.hidden) {
        CGPoint p = [self convertPoint:point toView:self.interactivePanel];
        if ([self.interactivePanel pointInside:p withEvent:event]) {
            return [self.interactivePanel hitTest:p withEvent:event];
        }
    }
    if (self.interactivePill && !self.interactivePill.hidden) {
        CGPoint p = [self convertPoint:point toView:self.interactivePill];
        if ([self.interactivePill pointInside:p withEvent:event]) {
            return [self.interactivePill hitTest:p withEvent:event];
        }
    }
    return nil;
}

@end

@interface GhostAgentHUD ()
@property (nonatomic, strong) GhostAgentPassThroughWindow *window;
@property (nonatomic, strong) UIButton *pillButton;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UIButton *goalInputButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *runButton;

@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) BOOL promptShowing;
@property (nonatomic, assign) NSInteger currentStep;
@property (nonatomic, copy) NSString *currentGoal;
@property (nonatomic, strong) NSMutableArray<NSString *> *history;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *recordedMacro;
@property (nonatomic, strong) dispatch_queue_t workerQueue;
@end

@implementation GhostAgentHUD

+ (instancetype)sharedHUD {
    static GhostAgentHUD *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _workerQueue = dispatch_queue_create("com.axs.ghostagent.worker", DISPATCH_QUEUE_SERIAL);
        _history = [NSMutableArray array];
        _recordedMacro = [NSMutableArray array];
        _currentGoal = @"";
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshVisibility)
                                                     name:GhostAgentPrefsChangedNotification
                                                   object:nil];
    }
    return self;
}

- (UIWindowScene *)activeWindowScene {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] &&
            scene.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)scene;
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            return (UIWindowScene *)scene;
        }
    }
    return nil;
}

- (void)install {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.window) {
            [self refreshVisibility];
            return;
        }
        UIWindowScene *scene = [self activeWindowScene];
        GhostAgentPassThroughWindow *win = scene
            ? [[GhostAgentPassThroughWindow alloc] initWithWindowScene:scene]
            : [[GhostAgentPassThroughWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        win.backgroundColor = [UIColor clearColor];
        win.windowLevel = UIWindowLevelAlert - 1.0;
        UIViewController *vc = [[UIViewController alloc] init];
        vc.view.backgroundColor = [UIColor clearColor];
        win.rootViewController = vc;

        UIButton *pill = [UIButton buttonWithType:UIButtonTypeSystem];
        pill.frame = CGRectMake([UIScreen mainScreen].bounds.size.width - 66.0, 140.0, 54.0, 34.0);
        pill.backgroundColor = [UIColor colorWithRed:0.10 green:0.12 blue:0.16 alpha:0.88];
        pill.layer.cornerRadius = 17.0;
        pill.layer.borderWidth = 1.0;
        pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
        [pill setTitle:@"AI" forState:UIControlStateNormal];
        [pill setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        pill.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        [pill addTarget:self action:@selector(onPillTapped) forControlEvents:UIControlEventTouchUpInside];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPillDragged:)];
        [pill addGestureRecognizer:pan];
        [vc.view addSubview:pill];

        CGFloat panelW = MIN([UIScreen mainScreen].bounds.size.width - 32.0, 320.0);
        UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(([UIScreen mainScreen].bounds.size.width - panelW) / 2.0, 110.0, panelW, 188.0)];
        panel.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:0.95];
        panel.layer.cornerRadius = 16.0;
        panel.layer.borderWidth = 1.0;
        panel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        panel.hidden = YES;

        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14.0, 12.0, panelW - 115.0, 22.0)];
        title.text = @"GhostAgent AI";
        title.textColor = [UIColor whiteColor];
        title.font = [UIFont boldSystemFontOfSize:15.0];
        [panel addSubview:title];

        UIButton *clearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        clearBtn.frame = CGRectMake(panelW - 96.0, 8.0, 44.0, 28.0);
        [clearBtn setTitle:@"清宏" forState:UIControlStateNormal];
        [clearBtn setTitleColor:[UIColor colorWithRed:1.0 green:0.65 blue:0.35 alpha:1.0] forState:UIControlStateNormal];
        clearBtn.titleLabel.font = [UIFont systemFontOfSize:13.0];
        [clearBtn addTarget:self action:@selector(onClearMacros) forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:clearBtn];

        UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        closeBtn.frame = CGRectMake(panelW - 48.0, 8.0, 40.0, 28.0);
        [closeBtn setTitle:@"收起" forState:UIControlStateNormal];
        [closeBtn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
        closeBtn.titleLabel.font = [UIFont systemFontOfSize:13.0];
        [closeBtn addTarget:self action:@selector(onClosePanel) forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:closeBtn];

        // Tapping this box invokes iOS native SpringBoard CFUserNotification dialog (guaranteed system keyboard!)
        UIButton *inputBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        inputBtn.frame = CGRectMake(14.0, 44.0, panelW - 84.0, 38.0);
        inputBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        inputBtn.layer.cornerRadius = 8.0;
        inputBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        inputBtn.titleEdgeInsets = UIEdgeInsetsMake(0, 10.0, 0, 10.0);
        inputBtn.titleLabel.font = [UIFont systemFontOfSize:14.0];
        inputBtn.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [inputBtn setTitle:@"点此输入指令..." forState:UIControlStateNormal];
        [inputBtn setTitleColor:[UIColor colorWithWhite:1.0 alpha:0.55] forState:UIControlStateNormal];
        [inputBtn addTarget:self action:@selector(onInputBoxTapped) forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:inputBtn];

        UIButton *pasteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        pasteBtn.frame = CGRectMake(panelW - 64.0, 44.0, 50.0, 38.0);
        pasteBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
        pasteBtn.layer.cornerRadius = 8.0;
        [pasteBtn setTitle:@"粘贴" forState:UIControlStateNormal];
        [pasteBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        pasteBtn.titleLabel.font = [UIFont systemFontOfSize:13.0];
        [pasteBtn addTarget:self action:@selector(onPasteGoal) forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:pasteBtn];

        UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(14.0, 90.0, panelW - 28.0, 38.0)];
        status.text = @"极速多步 + 本地宏缓存已就绪";
        status.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
        status.font = [UIFont systemFontOfSize:12.0];
        status.numberOfLines = 2;
        [panel addSubview:status];

        UIButton *runBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        runBtn.frame = CGRectMake(14.0, 136.0, panelW - 28.0, 38.0);
        runBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.52 blue:0.96 alpha:1.0];
        runBtn.layer.cornerRadius = 10.0;
        [runBtn setTitle:@"开始执行" forState:UIControlStateNormal];
        [runBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        runBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
        [runBtn addTarget:self action:@selector(onRunOrStop) forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:runBtn];

        [vc.view addSubview:panel];

        win.interactivePill = pill;
        win.interactivePanel = panel;
        self.window = win;
        self.pillButton = pill;
        self.panelView = panel;
        self.goalInputButton = inputBtn;
        self.statusLabel = status;
        self.runButton = runBtn;

        [self refreshVisibility];
    });
}

- (void)updateGoalDisplay:(NSString *)goal {
    self.currentGoal = goal ?: @"";
    if (self.currentGoal.length > 0) {
        [self.goalInputButton setTitle:self.currentGoal forState:UIControlStateNormal];
        [self.goalInputButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    } else {
        [self.goalInputButton setTitle:@"点此输入指令..." forState:UIControlStateNormal];
        [self.goalInputButton setTitleColor:[UIColor colorWithWhite:1.0 alpha:0.55] forState:UIControlStateNormal];
    }
}

- (void)refreshVisibility {
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL enabled = [[GhostAgentConfig sharedConfig] isEnabled];
        self.window.hidden = !enabled;
    });
}

- (void)onPillDragged:(UIPanGestureRecognizer *)pan {
    CGPoint delta = [pan translationInView:self.window];
    CGPoint center = self.pillButton.center;
    center.x += delta.x;
    center.y += delta.y;
    CGRect bounds = self.window.bounds;
    center.x = MAX(32.0, MIN(bounds.size.width - 32.0, center.x));
    center.y = MAX(60.0, MIN(bounds.size.height - 60.0, center.y));
    self.pillButton.center = center;
    [pan setTranslation:CGPointZero inView:self.window];
}

- (void)onPillTapped {
    if (self.running) {
        [self stopWithStatus:@"已手动急停"];
        return;
    }
    self.panelView.hidden = !self.panelView.hidden;
}

- (void)onClearMacros {
    [[GhostAgentConfig sharedConfig] clearMacroCache];
    self.statusLabel.text = @"已清空本地宏缓存";
}

- (void)onClosePanel {
    self.panelView.hidden = YES;
}

- (void)onPasteGoal {
    NSString *clip = [UIPasteboard generalPasteboard].string;
    NSString *trimmed = [clip stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length > 0) {
        [self updateGoalDisplay:trimmed];
        self.statusLabel.text = @"已粘贴剪贴板指令，点「开始执行」即可";
    } else {
        self.statusLabel.text = @"剪贴板为空";
    }
}

- (void)onInputBoxTapped {
    if (self.promptShowing) {
        return;
    }
    self.promptShowing = YES;
    self.panelView.hidden = YES;

    NSString *existing = self.currentGoal ?: @"";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CFUNCreateFn createFn = (CFUNCreateFn)dlsym(RTLD_DEFAULT, "CFUserNotificationCreate");
        CFUNReceiveFn receiveFn = (CFUNReceiveFn)dlsym(RTLD_DEFAULT, "CFUserNotificationReceiveResponse");
        CFUNGetRespValFn getValFn = (CFUNGetRespValFn)dlsym(RTLD_DEFAULT, "CFUserNotificationGetResponseValue");

        if (!createFn || !receiveFn || !getValFn) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self.promptShowing = NO;
                self.panelView.hidden = NO;
                self.statusLabel.text = @"系统输入框不可用，请使用右侧「粘贴」按钮";
            });
            return;
        }

        NSDictionary *dict = @{
            @"AlertHeader": @"GhostAgent AI",
            @"AlertMessage": @"输入要执行的中文指令：",
            @"DefaultButtonTitle": @"开始执行",
            @"AlternateButtonTitle": @"取消",
            @"TextFieldTitles": @[@"例如：打开设置关闭蓝牙"],
            @"TextFieldValues": @[existing]
        };

        SInt32 err = 0;
        GhostCFUserNotificationRef notif = createFn(kCFAllocatorDefault, 0, 0, &err, (__bridge CFDictionaryRef)dict);
        if (!notif || err != 0) {
            if (notif) CFRelease(notif);
            dispatch_async(dispatch_get_main_queue(), ^{
                self.promptShowing = NO;
                self.panelView.hidden = NO;
                self.statusLabel.text = @"弹窗创建失败，请使用「粘贴」按钮";
            });
            return;
        }

        CFOptionFlags flags = 0;
        receiveFn(notif, 0, &flags);
        CFOptionFlags button = flags & 0x3;
        NSString *entered = nil;
        if (button == 0) {
            CFTypeRef val = getValFn(notif, CFSTR("TextFieldValues"), 0);
            if (val && CFGetTypeID(val) == CFStringGetTypeID()) {
                entered = [(__bridge NSString *)val copy];
            }
        }
        CFRelease(notif);

        dispatch_async(dispatch_get_main_queue(), ^{
            self.promptShowing = NO;
            if (button == 0) {
                NSString *trimmed = [entered stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (trimmed.length > 0) {
                    [self updateGoalDisplay:trimmed];
                    [self startGoalExecution:trimmed];
                } else {
                    self.panelView.hidden = NO;
                    self.statusLabel.text = @"未输入指令";
                }
            } else {
                self.panelView.hidden = NO;
            }
        });
    });
}

- (void)executeSingleAction:(GhostAgentAction *)action {
    GhostAgentTouch *touch = [GhostAgentTouch sharedTouch];
    if ([action.action isEqualToString:@"tap"]) {
        [touch tapAtNormalizedX:action.x y:action.y];
    } else if ([action.action isEqualToString:@"swipe"]) {
        [touch swipeFromX:action.x y:action.y toX:action.x2 y:action.y2 duration:0.28];
    } else if ([action.action isEqualToString:@"type"]) {
        [touch typeText:action.text];
    } else if ([action.action isEqualToString:@"home"]) {
        [touch pressHome];
    } else if ([action.action isEqualToString:@"wait"]) {
        usleep(450000);
    }
}

- (void)onRunOrStop {
    if (self.running) {
        [self stopWithStatus:@"已手动停止"];
        return;
    }
    NSString *goal = [self.currentGoal stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (goal.length == 0) {
        [self onInputBoxTapped];
        return;
    }
    [self startGoalExecution:goal];
}

- (void)startGoalExecution:(NSString *)goal {
    self.panelView.hidden = YES;
    self.running = YES;
    self.currentStep = 0;
    self.currentGoal = goal;
    [self.history removeAllObjects];
    [self.recordedMacro removeAllObjects];

    [self.pillButton setTitle:@"停止" forState:UIControlStateNormal];
    self.pillButton.backgroundColor = [UIColor colorWithRed:0.86 green:0.18 blue:0.20 alpha:0.92];
    [self.runButton setTitle:@"停止执行" forState:UIControlStateNormal];

    GhostAgentConfig *cfg = [GhostAgentConfig sharedConfig];
    NSArray<NSDictionary *> *cached = [cfg macroCacheEnabled] ? [cfg cachedMacroForGoal:goal] : nil;
    if (cached.count > 0) {
        self.statusLabel.text = [NSString stringWithFormat:@"命中本地宏（%lu 步），秒速复放中...", (unsigned long)cached.count];
        [self replayMacro:cached];
        return;
    }

    self.statusLabel.text = @"正在启动...";
    [self scheduleNextStepAfter:0.25];
}

- (void)replayMacro:(NSArray<NSDictionary *> *)macroDicts {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), self.workerQueue, ^{
        NSUInteger total = macroDicts.count;
        for (NSUInteger idx = 0; idx < total; idx++) {
            if (!self.running) {
                return;
            }
            GhostAgentAction *act = [GhostAgentAction actionFromDictionary:macroDicts[idx]];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.statusLabel.text = [NSString stringWithFormat:@"宏复放 %lu/%lu: %@ (%@)",
                                         (unsigned long)(idx + 1), (unsigned long)total,
                                         act.action, act.reason.length > 0 ? act.reason : @"-"];
            });
            [self executeSingleAction:act];
            usleep(350000);
        }
        [self stopWithStatus:[NSString stringWithFormat:@"本地宏复放完成（共 %lu 步）", (unsigned long)total]];
    });
}

- (void)stopWithStatus:(NSString *)msg {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.running = NO;
        [self.pillButton setTitle:@"AI" forState:UIControlStateNormal];
        self.pillButton.backgroundColor = [UIColor colorWithRed:0.10 green:0.12 blue:0.16 alpha:0.88];
        [self.runButton setTitle:@"开始执行" forState:UIControlStateNormal];
        self.statusLabel.text = msg ?: @"已停止";
    });
}

- (void)scheduleNextStepAfter:(NSTimeInterval)delay {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), self.workerQueue, ^{
        [self runOneStep];
    });
}

- (void)runOneStep {
    if (!self.running) {
        return;
    }
    GhostAgentConfig *cfg = [GhostAgentConfig sharedConfig];
    NSInteger maxSteps = [cfg maxSteps];
    if (self.currentStep >= maxSteps) {
        [self stopWithStatus:[NSString stringWithFormat:@"已达最大步数上限 (%ld)", (long)maxSteps]];
        return;
    }
    self.currentStep += 1;
    NSInteger stepNo = self.currentStep;

    BOOL fastMode = [cfg fastModeEnabled];
    CGFloat maxSide = fastMode ? 560.0 : 800.0;
    CGFloat quality = fastMode ? 0.45 : 0.65;

    dispatch_sync(dispatch_get_main_queue(), ^{
        self.window.hidden = YES;
    });
    usleep(30000);
    NSData *jpeg = [[GhostAgentTouch sharedTouch] captureScreenJPEGWithMaxSide:maxSide quality:quality];
    dispatch_sync(dispatch_get_main_queue(), ^{
        if ([[GhostAgentConfig sharedConfig] isEnabled]) {
            self.window.hidden = NO;
        }
        self.statusLabel.text = [NSString stringWithFormat:@"轮次 %ld/%ld：极速推理中...", (long)stepNo, (long)maxSteps];
    });

    if (!jpeg) {
        [self stopWithStatus:@"截屏失败，请检查 SpringBoard 环境"];
        return;
    }

    NSArray<NSString *> *histSnapshot = [self.history copy];
    [[GhostAgentClient sharedClient] requestNextActionsForGoal:self.currentGoal
                                                       history:histSnapshot
                                                screenshotJPEG:jpeg
                                                    completion:^(NSArray<GhostAgentAction *> *actions, NSError *error) {
        dispatch_async(self.workerQueue, ^{
            if (!self.running) {
                return;
            }
            if (error || actions.count == 0) {
                [self stopWithStatus:[NSString stringWithFormat:@"出错：%@", error.localizedDescription ?: @"未知错误"]];
                return;
            }

            for (NSUInteger idx = 0; idx < actions.count; idx++) {
                if (!self.running) {
                    return;
                }
                GhostAgentAction *action = actions[idx];
                NSString *summary = [NSString stringWithFormat:@"#%ld.%lu %@ (%@)",
                                     (long)stepNo, (unsigned long)(idx + 1),
                                     action.action, action.reason.length > 0 ? action.reason : @"-"];
                [self.history addObject:summary];
                if (self.history.count > 10) {
                    [self.history removeObjectAtIndex:0];
                }

                dispatch_async(dispatch_get_main_queue(), ^{
                    self.statusLabel.text = summary;
                });

                if ([action.action isEqualToString:@"done"]) {
                    if ([cfg macroCacheEnabled] && self.recordedMacro.count > 0) {
                        [cfg saveMacro:self.recordedMacro forGoal:self.currentGoal];
                    }
                    [self stopWithStatus:[NSString stringWithFormat:@"完成：%@（已缓存为本地宏）",
                                          action.reason.length > 0 ? action.reason : @"任务结束"]];
                    return;
                }

                [self.recordedMacro addObject:[action toDictionary]];
                [self executeSingleAction:action];

                if (idx + 1 < actions.count) {
                    usleep(280000);
                }
            }

            [self scheduleNextStepAfter:[[GhostAgentConfig sharedConfig] stepDelay]];
        });
    }];
}

@end
