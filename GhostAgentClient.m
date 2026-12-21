#import "GhostAgentClient.h"
#import "GhostAgentConfig.h"

@implementation GhostAgentAction
@end

@implementation GhostAgentClient

+ (instancetype)sharedClient {
    static GhostAgentClient *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (NSDictionary *)extractJSONFromString:(NSString *)raw {
    if (raw.length == 0) {
        return nil;
    }
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSRange start = [trimmed rangeOfString:@"{"];
    NSRange end = [trimmed rangeOfString:@"}" options:NSBackwardsSearch];
    if (start.location == NSNotFound || end.location == NSNotFound || end.location < start.location) {
        return nil;
    }
    NSString *jsonStr = [trimmed substringWithRange:NSMakeRange(start.location, end.location - start.location + 1)];
    NSData *data = [jsonStr dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        return nil;
    }
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:[NSDictionary class]] ? (NSDictionary *)obj : nil;
}

- (void)requestNextActionForGoal:(NSString *)goal
                         history:(NSArray<NSString *> *)history
                  screenshotJPEG:(NSData *)jpegData
                      completion:(void (^)(GhostAgentAction * _Nullable action, NSError * _Nullable error))completion {
    GhostAgentConfig *cfg = [GhostAgentConfig sharedConfig];
    NSString *apiKey = [cfg apiKey];
    if (apiKey.length == 0) {
        NSError *err = [NSError errorWithDomain:@"GhostAgent" code:401 userInfo:@{NSLocalizedDescriptionKey: @"请先在设置中填写 API Key"}];
        completion(nil, err);
        return;
    }

    NSString *endpoint = [NSString stringWithFormat:@"%@/chat/completions", [cfg apiBaseURL]];
    NSURL *url = [NSURL URLWithString:endpoint];
    if (!url) {
        NSError *err = [NSError errorWithDomain:@"GhostAgent" code:400 userInfo:@{NSLocalizedDescriptionKey: @"无效的 API Base URL"}];
        completion(nil, err);
        return;
    }

    NSString *b64 = [jpegData base64EncodedStringWithOptions:0];
    NSString *dataURL = [NSString stringWithFormat:@"data:image/jpeg;base64,%@", b64];

    NSString *sysPrompt =
        @"You are an iOS GUI automation agent. Look at the current iPhone screenshot and output ONLY one JSON object for the next single action.\n"
        @"Coordinate system: normalized integers 0..1000 where (0,0) is top-left and (1000,1000) is bottom-right.\n"
        @"Allowed actions:\n"
        @"- {\"action\":\"tap\",\"x\":500,\"y\":500,\"reason\":\"简短中文说明\"}\n"
        @"- {\"action\":\"swipe\",\"x\":500,\"y\":750,\"x2\":500,\"y2\":250,\"reason\":\"简短中文说明\"}\n"
        @"- {\"action\":\"type\",\"text\":\"要输入的文本\",\"reason\":\"简短中文说明\"}\n"
        @"- {\"action\":\"home\",\"reason\":\"返回主屏幕\"}\n"
        @"- {\"action\":\"wait\",\"reason\":\"等待页面加载\"}\n"
        @"- {\"action\":\"done\",\"reason\":\"任务已完成\"}\n"
        @"Return valid JSON only, no extra text.";

    NSString *histText = history.count > 0 ? [history componentsJoinedByString:@"\n"] : @"(无)";
    NSString *userText = [NSString stringWithFormat:@"用户目标：%@\n历史步骤：\n%@\n请给出下一步 JSON 动作。", goal, histText];

    NSDictionary *payload = @{
        @"model": [cfg modelName],
        @"temperature": @0.1,
        @"response_format": @{@"type": @"json_object"},
        @"messages": @[
            @{@"role": @"system", @"content": sysPrompt},
            @{@"role": @"user", @"content": @[
                @{@"type": @"text", @"text": userText},
                @{@"type": @"image_url", @"image_url": @{@"url": dataURL, @"detail": @"high"}}
            ]}
        ]
    };

    NSError *jsonErr = nil;
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&jsonErr];
    if (!body) {
        completion(nil, jsonErr);
        return;
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 35.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:[NSString stringWithFormat:@"Bearer %@", apiKey] forHTTPHeaderField:@"Authorization"];
    req.HTTPBody = body;

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }
        NSHTTPURLResponse *httpResp = (NSHTTPURLResponse *)response;
        if (httpResp.statusCode < 200 || httpResp.statusCode >= 300) {
            NSString *msg = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"HTTP Error";
            if (msg.length > 160) msg = [msg substringToIndex:160];
            NSError *httpErr = [NSError errorWithDomain:@"GhostAgent"
                                                   code:httpResp.statusCode
                                               userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"HTTP %ld: %@", (long)httpResp.statusCode, msg]}];
            completion(nil, httpErr);
            return;
        }

        NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSArray *choices = [root isKindOfClass:[NSDictionary class]] ? root[@"choices"] : nil;
        NSDictionary *first = (choices.count > 0 && [choices[0] isKindOfClass:[NSDictionary class]]) ? choices[0] : nil;
        NSDictionary *message = [first[@"message"] isKindOfClass:[NSDictionary class]] ? first[@"message"] : nil;
        NSString *content = [message[@"content"] isKindOfClass:[NSString class]] ? message[@"content"] : @"";

        NSDictionary *actDict = [self extractJSONFromString:content];
        if (!actDict) {
            NSError *parseErr = [NSError errorWithDomain:@"GhostAgent" code:500 userInfo:@{NSLocalizedDescriptionKey: @"模型未返回合法 JSON 动作"}];
            completion(nil, parseErr);
            return;
        }

        GhostAgentAction *act = [[GhostAgentAction alloc] init];
        act.action = [actDict[@"action"] isKindOfClass:[NSString class]] ? [actDict[@"action"] lowercaseString] : @"wait";
        act.x = [actDict[@"x"] respondsToSelector:@selector(doubleValue)] ? [actDict[@"x"] doubleValue] : 500.0;
        act.y = [actDict[@"y"] respondsToSelector:@selector(doubleValue)] ? [actDict[@"y"] doubleValue] : 500.0;
        act.x2 = [actDict[@"x2"] respondsToSelector:@selector(doubleValue)] ? [actDict[@"x2"] doubleValue] : 500.0;
        act.y2 = [actDict[@"y2"] respondsToSelector:@selector(doubleValue)] ? [actDict[@"y2"] doubleValue] : 300.0;
        act.text = [actDict[@"text"] isKindOfClass:[NSString class]] ? actDict[@"text"] : @"";
        act.reason = [actDict[@"reason"] isKindOfClass:[NSString class]] ? actDict[@"reason"] : @"";
        completion(act, nil);
    }];
    [task resume];
}

@end
