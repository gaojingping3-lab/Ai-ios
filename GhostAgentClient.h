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

+ (instancetype)actionFromDictionary:(NSDictionary *)dict;
- (NSDictionary *)toDictionary;
@end

@interface GhostAgentClient : NSObject

+ (instancetype)sharedClient;

- (void)requestNextActionsForGoal:(NSString *)goal
                          history:(NSArray<NSString *> *)history
                   screenshotJPEG:(NSData *)jpegData
                       completion:(void (^)(NSArray<GhostAgentAction *> * _Nullable actions, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
