#import "GhostAgentClient.h"
#import "GhostAgentConfig.h"

@implementation GhostAgentAction

+ (instancetype)actionFromDictionary:(NSDictionary *)dict {
    GhostAgentAction *act = [[GhostAgentAction alloc] init];
    act.action = [dict[@"action"] isKindOfClass:[NSString class]] ? [dict[@"action"] lowercaseString] : @"wait";
    act.x = [dict[@"x"] respondsToSelector:@selector(doubleValue)] ? [dict[@"x"] doubleValue] : 500.0;
    act.y = [dict[@"y"] respondsToSelector:@selector(doubleValue)] ? [dict[@"y"] doubleValue] : 500.0;
    act.x2 = [dict[@"x2"] respondsToSelector:@selector(doubleValue)] ? [dict[@"x2"] doubleValue] : 500.0;
    act.y2 = [dict[@"y2"] respondsToSelector:@selector(doubleValue)] ? [dict[@"y2"] doubleValue] : 300.0;
    act.text = [dict[@"text"] isKindOfClass:[NSString class]] ? dict[@"text"] : @"";
    act.reason = [dict[@"reason"] isKindOfClass:[NSString class]] ? dict[@"reason"] : @"";
    return act;
}

- (NSDictionary *)toDictionary {
    return @{
        @"action": self.action ?: @"wait",
        @"x": @(self.x),
        @"y": @(self.y),
        @"x2": @(self.x2),
        @"y2": @(self.y2),
        @"text": self.text ?: @"",
        @"reason": self.reason ?: @""
    };
}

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

- (void)requestNextActionsForGoal:(NSString *)goal
                          history:(NSArray<NSString *> *)history
                   screenshotJPEG:(NSData *)jpegData
                       completion:(void (^)(NSArray<GhostAgentAction *> * _Nullable actions, NSError * _Nullable error))completion {
    GhostAgentConfig *cfg = [GhostAgentConfig sharedConfig];
    NSString *apiKey = [cfg apiKey];
    if (apiKey.length == 0) {
        NSError *err = [NSError errorWithDomain:@"GhostAgent" code:401 userInfo:@{NSLocalizedDescriptionKey: @"请先在设置中填写 API Key"}];
        completion(nil, err);
        return;
    }

    NSString *baseURL = [cfg apiBaseURL];
    NSString *endpoint = [NSString stringWithFormat:@"%@/chat/completions", baseURL];
    NSURL *url = [NSURL URLWithString:endpoint];
    if (!url) {
        NSError *err = [NSError errorWithDomain:@"GhostAgent" code:400 userInfo:@{NSLocalizedDescriptionKey: @"无效的 API Base URL"}];
        completion(nil, err);
        return;
    }

    BOOL fastMode = [cfg fastModeEnabled];
    NSString *model = [cfg modelName];
    NSString *b64 = [jpegData base64EncodedStringWithOptions:0];
    NSString *dataURL = [NSString stringWithFormat:@"data:image/jpeg;base64,%@", b64];

    NSString *sysPrompt =
        @"You are a fast iOS GUI automation agent. Look at the iPhone screenshot and output ONLY valid JSON.\n"
        @"Coordinates: normalized 0..1000 ((0,0) top-left, (1000,1000) bottom-right).\n"
        @"Output format: {\"actions\":[ ... ]}\n"
        @"Speed rule: If 2 to 4 deterministic steps are clearly visible without needing a new screenshot (e.g. tap input box -> type text -> tap search), batch them together in \"actions\". Otherwise return 1 action.\n"
        @"Allowed items in actions:\n"
        @"- {\"action\":\"tap\",\"x\":500,\"y\":500,\"reason\":\"简短说明\"}\n"
        @"- {\"action\":\"swipe\",\"x\":500,\"y\":750,\"x2\":500,\"y2\":250,\"reason\":\"简短说明\"}\n"
        @"- {\"action\":\"type\",\"text\":\"输入内容\",\"reason\":\"简短说明\"}\n"
        @"- {\"action\":\"home\",\"reason\":\"回桌面\"}\n"
        @"- {\"action\":\"wait\",\"reason\":\"等待\"}\n"
        @"- {\"action\":\"done\",\"reason\":\"已完成\"}\n"
        @"Return JSON only.";

    NSString *histText = history.count > 0 ? [history componentsJoinedByString:@"\n"] : @"(无)";
    NSString *userText = [NSString stringWithFormat:@"目标：%@\n已执行：\n%@\n给出下一批 JSON 动作。", goal, histText];

    NSMutableDictionary *payload = [@{
        @"model": model,
        @"temperature": @0.1,
        @"max_tokens": @384,
        @"response_format": @{@"type": @"json_object"},
        @"messages": @[
            @{@"role": @"system", @"content": sysPrompt},
            @{@"role": @"user", @"content": @[
                @{@"type": @"text", @"text": userText},
                @{@"type": @"image_url", @"image_url": @{@"url": dataURL, @"detail": fastMode ? @"low" : @"high"}}
            ]}
        ]
    } mutableCopy];

    // DeepSeek deepseek-flash enables thinking by default; disable in fast mode for lowest latency
    BOOL isDeepSeek = [[baseURL lowercaseString] containsString:@"deepseek"] ||
                      [[model lowercaseString] hasPrefix:@"deepseek"];
    if (fastMode && isDeepSeek) {
        payload[@"thinking"] = @{@"type": @"disabled"};
    }

    NSError *jsonErr = nil;
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&jsonErr];
    if (!body) {
        completion(nil, jsonErr);
        return;
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 30.0;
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

        NSDictionary *parsed = [self extractJSONFromString:content];
        if (!parsed) {
            NSError *parseErr = [NSError errorWithDomain:@"GhostAgent" code:500 userInfo:@{NSLocalizedDescriptionKey: @"模型未返回合法 JSON 动作"}];
            completion(nil, parseErr);
            return;
        }

        NSMutableArray<GhostAgentAction *> *result = [NSMutableArray array];
        id rawList = parsed[@"actions"];
        if ([rawList isKindOfClass:[NSArray class]]) {
            for (id item in (NSArray *)rawList) {
                if ([item isKindOfClass:[NSDictionary class]]) {
                    [result addObject:[GhostAgentAction actionFromDictionary:(NSDictionary *)item]];
                    if (result.count >= 5) {
                        break;
                    }
                }
            }
        } else if (parsed[@"action"] != nil) {
            [result addObject:[GhostAgentAction actionFromDictionary:parsed]];
        }

        if (result.count == 0) {
            NSError *emptyErr = [NSError errorWithDomain:@"GhostAgent" code:500 userInfo:@{NSLocalizedDescriptionKey: @"模型返回了空动作列表"}];
            completion(nil, emptyErr);
            return;
        }

        completion([result copy], nil);
    }];
    [task resume];
}

@end
