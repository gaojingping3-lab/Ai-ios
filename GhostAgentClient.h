#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface GhostAgentAction : NSObject
@property (nonatomic, copy) NSString *action; // tap, swipe, type, home, wait, done
@property (nonatomic, assign) double x;
@property (nonatomic, assign) double y;
@property (nonatomic, assign) double x2;
@property (nonatomic, assign) double y2;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *reason;
@end

@interface GhostAgentClient : NSObject

+ (instancetype)sharedClient;

- (void)requestNextActionForGoal:(NSString *)goal
                         history:(NSArray<NSString *> *)history
                  screenshotJPEG:(NSData *)jpegData
                      completion:(void (^)(GhostAgentAction * _Nullable action, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
