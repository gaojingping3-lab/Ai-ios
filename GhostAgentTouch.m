#import "GhostAgentTouch.h"
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <objc/message.h>
#import <objc/runtime.h>

typedef double IOHIDFloat;
typedef CFTypeRef IOHIDEventRef;
typedef CFTypeRef IOHIDEventSystemClientRef;

typedef IOHIDEventSystemClientRef (*CreateClientFn)(CFAllocatorRef);
typedef void (*DispatchEventFn)(IOHIDEventSystemClientRef, IOHIDEventRef);
typedef IOHIDEventRef (*CreateDigitizerFn)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t,
                                           IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat,
                                           Boolean, Boolean, uint32_t);
typedef IOHIDEventRef (*CreateFingerFn)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t,
                                        IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat,
                                        Boolean, Boolean, uint32_t);
typedef void (*AppendEventFn)(IOHIDEventRef, IOHIDEventRef, uint32_t);
typedef void (*SetIntegerValueFn)(IOHIDEventRef, uint32_t, CFIndex);
typedef void (*SetSenderIDFn)(IOHIDEventRef, uint64_t);
typedef CFTypeRef (*CreateScreenImageFn)(void);

static const uint32_t kGhostDigitizerTransducerHand = 3;
static const uint32_t kGhostDigitizerEventRange = (1 << 0);
static const uint32_t kGhostDigitizerEventTouch = (1 << 1);
static const uint32_t kGhostDigitizerEventPosition = (1 << 2);
static const uint32_t kGhostDigitizerFieldDisplayIntegrated = (11 << 16) | 25;

@interface GhostAgentTouch () {
    void *_iokitHandle;
    IOHIDEventSystemClientRef _hidClient;
    CreateClientFn _createClient;
    DispatchEventFn _dispatchEvent;
    CreateDigitizerFn _createDigitizer;
    CreateFingerFn _createFinger;
    AppendEventFn _appendEvent;
    SetIntegerValueFn _setIntValue;
    SetSenderIDFn _setSenderID;
    CreateScreenImageFn _createScreenImage;
}
@end

@implementation GhostAgentTouch

+ (instancetype)sharedTouch {
    static GhostAgentTouch *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self loadDynamicSymbols];
    }
    return self;
}

- (void)loadDynamicSymbols {
    _iokitHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (_iokitHandle) {
        _createClient = (CreateClientFn)dlsym(_iokitHandle, "IOHIDEventSystemClientCreate");
        _dispatchEvent = (DispatchEventFn)dlsym(_iokitHandle, "IOHIDEventSystemClientDispatchEvent");
        _createDigitizer = (CreateDigitizerFn)dlsym(_iokitHandle, "IOHIDEventCreateDigitizerEvent");
        _createFinger = (CreateFingerFn)dlsym(_iokitHandle, "IOHIDEventCreateDigitizerFingerEvent");
        _appendEvent = (AppendEventFn)dlsym(_iokitHandle, "IOHIDEventAppendEvent");
        _setIntValue = (SetIntegerValueFn)dlsym(_iokitHandle, "IOHIDEventSetIntegerValue");
        _setSenderID = (SetSenderIDFn)dlsym(_iokitHandle, "IOHIDEventSetSenderID");
        if (_createClient) {
            _hidClient = _createClient(kCFAllocatorDefault);
        }
    }
    _createScreenImage = (CreateScreenImageFn)dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage");
}

#pragma mark - Screen capture

- (nullable NSData *)captureScreenJPEGWithMaxSide:(CGFloat)maxSide quality:(CGFloat)quality {
    __block UIImage *image = nil;
    void (^captureBlock)(void) = ^{
        if (self->_createScreenImage) {
            CFTypeRef raw = self->_createScreenImage();
            if (raw) {
                id obj = CFBridgingRelease(raw);
                if ([obj isKindOfClass:[UIImage class]]) {
                    image = (UIImage *)obj;
                }
            }
        }
    };
    if ([NSThread isMainThread]) {
        captureBlock();
    } else {
        dispatch_sync(dispatch_get_main_queue(), captureBlock);
    }

    if (!image) {
        return nil;
    }

    CGSize origSize = image.size;
    if (origSize.width <= 0 || origSize.height <= 0) {
        return nil;
    }

    CGFloat longest = MAX(origSize.width, origSize.height);
    CGSize targetSize = origSize;
    if (maxSide > 0 && longest > maxSide) {
        CGFloat ratio = maxSide / longest;
        targetSize = CGSizeMake(floor(origSize.width * ratio), floor(origSize.height * ratio));
    }

    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:targetSize format:fmt];
    UIImage *resized = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
    }];

    return UIImageJPEGRepresentation(resized, quality);
}

#pragma mark - IOHID touch synthesis

- (void)sendFingerPhase:(int)phase normX:(double)nx normY:(double)ny {
    if (!_hidClient || !_dispatchEvent || !_createDigitizer || !_createFinger || !_appendEvent) {
        return;
    }

    double x = nx / 1000.0;
    double y = ny / 1000.0;
    if (x < 0.0) x = 0.0;
    if (x > 1.0) x = 1.0;
    if (y < 0.0) y = 0.0;
    if (y > 1.0) y = 1.0;

    uint64_t ts = mach_absolute_time();
    Boolean inRange = (phase != 2);
    Boolean touching = (phase != 2);
    uint32_t eventMask = 0;
    if (phase == 0) {
        eventMask = kGhostDigitizerEventRange | kGhostDigitizerEventTouch | kGhostDigitizerEventPosition;
    } else if (phase == 1) {
        eventMask = kGhostDigitizerEventPosition;
    } else {
        eventMask = kGhostDigitizerEventRange | kGhostDigitizerEventTouch;
    }

    IOHIDEventRef parent = _createDigitizer(kCFAllocatorDefault, ts,
                                            kGhostDigitizerTransducerHand,
                                            0, 0, eventMask, 0,
                                            x, y, 0.0, 0.0, 0.0,
                                            inRange, touching, 0);
    if (!parent) {
        return;
    }
    if (_setIntValue) {
        _setIntValue(parent, kGhostDigitizerFieldDisplayIntegrated, 1);
    }

    IOHIDEventRef child = _createFinger(kCFAllocatorDefault, ts,
                                        1, 2, eventMask,
                                        x, y, 0.0, touching ? 1.0 : 0.0, 0.0,
                                        inRange, touching, 0);
    if (child) {
        _appendEvent(parent, child, 0);
        CFRelease(child);
    }

    if (_setSenderID) {
        _setSenderID(parent, 0x8000000817319372ULL);
    }

    _dispatchEvent(_hidClient, parent);
    CFRelease(parent);
}

- (void)tapAtNormalizedX:(double)nx y:(double)ny {
    [self sendFingerPhase:0 normX:nx normY:ny];
    usleep(55000);
    [self sendFingerPhase:2 normX:nx normY:ny];
}

- (void)swipeFromX:(double)nx1 y:(double)ny1 toX:(double)nx2 y:(double)ny2 duration:(NSTimeInterval)duration {
    if (duration < 0.1) duration = 0.1;
    if (duration > 2.0) duration = 2.0;
    int steps = (int)(duration * 60.0);
    if (steps < 6) steps = 6;
    useconds_t stepSleep = (useconds_t)((duration * 1000000.0) / steps);

    [self sendFingerPhase:0 normX:nx1 normY:ny1];
    for (int i = 1; i <= steps; i++) {
        double t = (double)i / (double)steps;
        double cx = nx1 + (nx2 - nx1) * t;
        double cy = ny1 + (ny2 - ny1) * t;
        usleep(stepSleep);
        [self sendFingerPhase:1 normX:cx normY:cy];
    }
    usleep(20000);
    [self sendFingerPhase:2 normX:nx2 normY:ny2];
}

- (void)typeText:(NSString *)text {
    if (text.length == 0) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIPasteboard generalPasteboard].string = text;
        [[UIApplication sharedApplication] sendAction:@selector(paste:) to:nil from:nil forEvent:nil];
    });
}

- (void)pressHome {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            Class uiCtrlClass = NSClassFromString(@"SBUIController");
            SEL sharedSel = NSSelectorFromString(@"sharedInstanceIfExists");
            if (uiCtrlClass && [uiCtrlClass respondsToSelector:sharedSel]) {
                id ctrl = ((id (*)(id, SEL))objc_msgSend)(uiCtrlClass, sharedSel);
                SEL menuSel = NSSelectorFromString(@"clickedMenuButton");
                if (ctrl && [ctrl respondsToSelector:menuSel]) {
                    ((void (*)(id, SEL))objc_msgSend)(ctrl, menuSel);
                    return;
                }
            }
            id app = [UIApplication sharedApplication];
            SEL simSel = NSSelectorFromString(@"_simulateHomeButtonPress");
            if ([app respondsToSelector:simSel]) {
                ((void (*)(id, SEL))objc_msgSend)(app, simSel);
            }
        } @catch (NSException *exception) {
        }
    });
}

@end
