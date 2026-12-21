#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface GhostAgentTouch : NSObject

+ (instancetype)sharedTouch;

/// Captures the current screen and returns a resized JPEG (max side <= maxSide px).
- (nullable NSData *)captureScreenJPEGWithMaxSide:(CGFloat)maxSide quality:(CGFloat)quality;

/// Tap at normalized coordinates (0..1000, 0..1000).
- (void)tapAtNormalizedX:(double)nx y:(double)ny;

/// Swipe from (nx1, ny1) to (nx2, ny2) in normalized 0..1000 coordinates.
- (void)swipeFromX:(double)nx1 y:(double)ny1 toX:(double)nx2 y:(double)ny2 duration:(NSTimeInterval)duration;

/// Copies text to UIPasteboard and attempts to trigger paste in the active responder.
- (void)typeText:(NSString *)text;

/// Simulates returning to the Home Screen.
- (void)pressHome;

@end

NS_ASSUME_NONNULL_END
