#import "GhostAgentHUD.h"
#import "GhostAgentClient.h"
#import "GhostAgentConfig.h"
#import "GhostAgentTouch.h"

@interface GhostAgentPassThroughWindow : UIWindow
@property (nonatomic, weak) UIView *interactivePill;
@property (nonatomic, weak) UIView *interactivePanel;
@end

@implementation GhostAgentPassThroughWindow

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

@interface GhostAgentHUD () <UITextFieldDelegate>
@property (nonatomic, strong) GhostAgentPassThroughWindow *window;
@property (nonatomic, strong) UIButton *pillButton;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UITextField *goalField;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *runButton;

@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) NSInteger currentStep;
@property (nonatomic, copy) NSString *currentGoal;
@property (nonatomic, strong) NSMutableArray<NSString *> *history;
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
        win.windowLevel = UIWindowLevelAlert + 50.0;
        UIViewController *vc = [[UIViewController alloc] init];
        vc.view.backgroundColor = [UIColor clearColor];
        win.rootViewController = vc;

        // Floating pill button
        UIButton *pill = [UIButton buttonWithType:UIButtonTypeSystem];
        pill.frame = CGRectMake([UIScreen mainScreen].bounds.size.width - 66.0, 140.0, 54.0, 34.0);
        pill.backgroundColor = [[UIColor colorWithRed:0.10 green:0.12 blue:0.16 alpha:0.88] colorWithAlphaComponent:0.88];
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

        // Control panel
        CGFloat panelW = MIN([UIScreen mainScreen].bounds.size.width - 32.0, 320.0);
        UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(([UIScreen mainScreen].bounds.size.width - panelW) / 2.0, 110.0, panelW, 184.0)];
        panel.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:0.95];
        panel.layer.cornerRadius = 16.0;
        panel.layer.borderWidth = 1.0;
        panel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        panel.hidden = YES;

        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14.0, 12.0, panelW - 70.0, 22.0)];
        title.text = @"GhostAgent AI";
        title.textColor = [UIColor whiteColor];
        title.font = [UIFont boldSystemFontOfSize:15.0];
        [panel addSubview:title];

        UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        closeBtn.frame = CGRectMake(panelW - 50.0, 8.0, 40.0, 28.0);
        [closeBtn setTitle:@"收起" forState:UIControlStateNormal];
        [closeBtn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
        closeBtn.titleLabel.font = [UIFont systemFontOfSize:13.0];
        [closeBtn addTarget:self action:@selector(onClosePanel) forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:closeBtn];

        UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(14.0, 44.0, panelW - 28.0, 38.0)];
        field.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        field.textColor = [UIColor whiteColor];
        field.font = [UIFont systemFontOfSize:14.0];
        field.layer.cornerRadius = 8.0;
        field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10.0, 38.0)];
        field.leftViewMode = UITextFieldViewModeAlways;
        field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"输入指令，例如：打开设置"
                                                                      attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.45]}];
        field.returnKeyType = UIReturnKeyGo;
        field.delegate = self;
        [panel addSubview:field];

        UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(14.0, 90.0, panelW - 28.0, 36.0)];
        status.text = @"就绪（需在设置填写 DeepSeek API Key）";
        status.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
        status.font = [UIFont systemFontOfSize:12.0];
        status.numberOfLines = 2;
        [panel addSubview:status];

        UIButton *runBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        runBtn.frame = CGRectMake(14.0, 134.0, panelW - 28.0, 38.0);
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
        self.goalField = field;
        self.statusLabel = status;
        self.runButton = runBtn;

        [self refreshVisibility];
    });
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
    if (!self.panelView.hidden) {
        [self.window makeKeyAndVisible];
    }
}

- (void)onClosePanel {
    [self.goalField resignFirstResponder];
    self.panelView.hidden = YES;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self onRunOrStop];
    return YES;
}

- (void)onRunOrStop {
    if (self.running) {
        [self stopWithStatus:@"已手动停止"];
        return;
    }
    NSString *goal = [self.goalField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (goal.length == 0) {
        self.statusLabel.text = @"请先输入要执行的指令";
        return;
    }
    [self.goalField resignFirstResponder];
    self.panelView.hidden = YES;
    self.running = YES;
    self.currentStep = 0;
    self.currentGoal = goal;
    [self.history removeAllObjects];

    [self.pillButton setTitle:@"停止" forState:UIControlStateNormal];
    self.pillButton.backgroundColor = [UIColor colorWithRed:0.86 green:0.18 blue:0.20 alpha:0.92];
    [self.runButton setTitle:@"停止执行" forState:UIControlStateNormal];
    self.statusLabel.text = @"正在启动...";

    [self scheduleNextStepAfter:0.4];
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

    // Briefly hide HUD while capturing screenshot so AI sees clean UI
    dispatch_sync(dispatch_get_main_queue(), ^{
        self.window.hidden = YES;
    });
    usleep(40000);
    NSData *jpeg = [[GhostAgentTouch sharedTouch] captureScreenJPEGWithMaxSide:800.0 quality:0.65];
    dispatch_sync(dispatch_get_main_queue(), ^{
        if ([[GhostAgentConfig sharedConfig] isEnabled]) {
            self.window.hidden = NO;
        }
        self.statusLabel.text = [NSString stringWithFormat:@"步骤 %ld/%ld：思考中...", (long)stepNo, (long)maxSteps];
    });

    if (!jpeg) {
        [self stopWithStatus:@"截屏失败，请检查 SpringBoard 环境"];
        return;
    }

    NSArray<NSString *> *histSnapshot = [self.history copy];
    [[GhostAgentClient sharedClient] requestNextActionForGoal:self.currentGoal
                                                      history:histSnapshot
                                               screenshotJPEG:jpeg
                                                   completion:^(GhostAgentAction *action, NSError *error) {
        dispatch_async(self.workerQueue, ^{
            if (!self.running) {
                return;
            }
            if (error || !action) {
                [self stopWithStatus:[NSString stringWithFormat:@"出错：%@", error.localizedDescription ?: @"未知错误"]];
                return;
            }

            NSString *summary = [NSString stringWithFormat:@"#%ld %@ (%@)",
                                 (long)stepNo, action.action, action.reason.length > 0 ? action.reason : @"-"];
            [self.history addObject:summary];
            if (self.history.count > 8) {
                [self.history removeObjectAtIndex:0];
            }

            dispatch_async(dispatch_get_main_queue(), ^{
                self.statusLabel.text = summary;
            });

            if ([action.action isEqualToString:@"done"]) {
                [self stopWithStatus:[NSString stringWithFormat:@"完成：%@", action.reason.length > 0 ? action.reason : @"任务结束"]];
                return;
            }

            GhostAgentTouch *touch = [GhostAgentTouch sharedTouch];
            if ([action.action isEqualToString:@"tap"]) {
                [touch tapAtNormalizedX:action.x y:action.y];
            } else if ([action.action isEqualToString:@"swipe"]) {
                [touch swipeFromX:action.x y:action.y toX:action.x2 y:action.y2 duration:0.35];
            } else if ([action.action isEqualToString:@"type"]) {
                [touch typeText:action.text];
            } else if ([action.action isEqualToString:@"home"]) {
                [touch pressHome];
            }

            [self scheduleNextStepAfter:[[GhostAgentConfig sharedConfig] stepDelay]];
        });
    }];
}

@end
