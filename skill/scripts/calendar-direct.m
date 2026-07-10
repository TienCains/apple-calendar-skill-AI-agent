#import <EventKit/EventKit.h>
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <math.h>
#import <unistd.h>

static NSString *const HelpText =
@"Usage:\n"
 "  cal-direct.sh list\n"
 "  cal-direct.sh create --title TITLE --start \"YYYY-MM-DD HH:mm\" --end \"YYYY-MM-DD HH:mm\" [options]\n"
 "  cal-direct.sh search --from \"YYYY-MM-DD HH:mm\" --to \"YYYY-MM-DD HH:mm\" [options]\n\n"
 "Options:\n"
 "  --source NAME            Calendar source; default: iCloud\n"
 "  --calendar NAME          Calendar name; auto-selected when omitted\n"
 "  --timezone IANA          IANA timezone; default: system timezone\n"
 "  --location TEXT\n"
 "  --notes TEXT\n"
 "  --url URL\n"
 "  --alarm-minutes NUMBER\n"
 "  --all-day\n"
 "  --allow-duplicate\n"
 "  --query TEXT             Search title, location, and notes\n";

static void WriteJSON(id object, NSFileHandle *handle) {
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object
                                                   options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                                                     error:&error];
    if (!data) {
        NSString *fallback = [NSString stringWithFormat:@"{\"status\":\"error\",\"error\":\"JSON failure: %@\"}\n", error.localizedDescription];
        [handle writeData:[fallback dataUsingEncoding:NSUTF8StringEncoding]];
        return;
    }
    [handle writeData:data];
    [handle writeData:[@"\n" dataUsingEncoding:NSUTF8StringEncoding]];
}

__attribute__((noreturn)) static void Fail(NSString *message) {
    WriteJSON(@{@"status": @"error", @"error": message}, [NSFileHandle fileHandleWithStandardError]);
    exit(1);
}

static NSString *Required(NSDictionary<NSString *, NSString *> *values, NSString *key) {
    NSString *value = values[key];
    if (value.length == 0) {
        Fail([NSString stringWithFormat:@"Missing required argument --%@", key]);
    }
    return value;
}

static NSDictionary<NSString *, id> *ParseArguments(
    NSArray<NSString *> *arguments,
    NSString **commandOut
) {
    if (arguments.count == 0) {
        Fail(HelpText);
    }

    *commandOut = arguments.firstObject;
    NSMutableDictionary<NSString *, NSString *> *values = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *flags = [NSMutableSet set];
    NSSet<NSString *> *knownFlags = [NSSet setWithArray:@[@"all-day", @"allow-duplicate", @"help"]];

    NSUInteger index = 1;
    while (index < arguments.count) {
        NSString *token = arguments[index];
        if (![token hasPrefix:@"--"]) {
            Fail([NSString stringWithFormat:@"Unexpected argument: %@\n\n%@", token, HelpText]);
        }
        NSString *key = [token substringFromIndex:2];
        if ([knownFlags containsObject:key]) {
            [flags addObject:key];
            index += 1;
            continue;
        }
        if (index + 1 >= arguments.count) {
            Fail([NSString stringWithFormat:@"Missing value for --%@", key]);
        }
        values[key] = arguments[index + 1];
        index += 2;
    }

    return @{@"values": values, @"flags": flags};
}

static void EnsureFullAccess(EKEventStore *store) {
    EKAuthorizationStatus status = [EKEventStore authorizationStatusForEntityType:EKEntityTypeEvent];
    if (status == EKAuthorizationStatusNotDetermined) {
        __block BOOL finished = NO;
        __block BOOL granted = NO;
        __block NSError *requestError = nil;

        [store requestFullAccessToEventsWithCompletion:^(BOOL accessGranted, NSError *error) {
            granted = accessGranted;
            requestError = error;
            finished = YES;
        }];

        while (!finished) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                    beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        if (!granted) {
            NSString *detail = requestError.localizedDescription ?: @"macOS did not grant full Calendar access";
            Fail([NSString stringWithFormat:@"calendar_access_denied: %@", detail]);
        }
        status = [EKEventStore authorizationStatusForEntityType:EKEntityTypeEvent];
    }

    if (status != EKAuthorizationStatusFullAccess) {
        NSString *label = @"unknown";
        switch (status) {
            case EKAuthorizationStatusDenied: label = @"denied"; break;
            case EKAuthorizationStatusRestricted: label = @"restricted"; break;
            case EKAuthorizationStatusWriteOnly: label = @"write-only"; break;
            case EKAuthorizationStatusNotDetermined: label = @"not-determined"; break;
            case EKAuthorizationStatusFullAccess: label = @"full-access"; break;
        }
        Fail([NSString stringWithFormat:
            @"calendar_access_denied: full Calendar access is required; current status=%@", label]);
    }
}

static NSTimeZone *ResolveTimeZone(NSDictionary<NSString *, NSString *> *values) {
    NSString *identifier = values[@"timezone"];
    if (identifier.length == 0) {
        return NSTimeZone.localTimeZone;
    }
    NSTimeZone *timeZone = [NSTimeZone timeZoneWithName:identifier];
    if (!timeZone) {
        Fail([NSString stringWithFormat:@"Unknown IANA timezone: %@", identifier]);
    }
    return timeZone;
}

static NSDateFormatter *DateFormatterForTimeZone(NSTimeZone *timeZone, NSString *format) {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    formatter.timeZone = timeZone;
    formatter.dateFormat = format;
    formatter.lenient = NO;
    return formatter;
}

static NSDate *ParseDate(NSString *text, NSTimeZone *timeZone) {
    NSDate *date = [DateFormatterForTimeZone(timeZone, @"yyyy-MM-dd HH:mm") dateFromString:text];
    if (!date) {
        Fail([NSString stringWithFormat:
            @"Invalid date '%@'; expected YYYY-MM-DD HH:mm in %@", text, timeZone.name]);
    }
    return date;
}

static NSString *FormatDate(NSDate *date, NSTimeZone *timeZone) {
    return [DateFormatterForTimeZone(timeZone, @"yyyy-MM-dd'T'HH:mm:ssXXX") stringFromDate:date];
}

static NSString *SourceTypeName(EKSourceType type) {
    switch (type) {
        case EKSourceTypeLocal: return @"local";
        case EKSourceTypeExchange: return @"exchange";
        case EKSourceTypeCalDAV: return @"caldav";
        case EKSourceTypeMobileMe: return @"mobileme";
        case EKSourceTypeSubscribed: return @"subscribed";
        case EKSourceTypeBirthdays: return @"birthdays";
    }
}

static EKCalendar *ResolveCalendar(
    EKEventStore *store,
    NSDictionary<NSString *, NSString *> *values
) {
    NSString *sourceName = values[@"source"] ?: @"iCloud";
    NSString *calendarName = values[@"calendar"];

    if (calendarName.length == 0) {
        EKCalendar *defaultCalendar = store.defaultCalendarForNewEvents;
        if (defaultCalendar.allowsContentModifications &&
            [defaultCalendar.source.title caseInsensitiveCompare:sourceName] == NSOrderedSame) {
            return defaultCalendar;
        }

        NSMutableArray<EKCalendar *> *writableSourceCalendars = [NSMutableArray array];
        for (EKCalendar *calendar in [store calendarsForEntityType:EKEntityTypeEvent]) {
            if (calendar.allowsContentModifications &&
                [calendar.source.title caseInsensitiveCompare:sourceName] == NSOrderedSame) {
                [writableSourceCalendars addObject:calendar];
            }
        }
        for (NSString *preferredTitle in @[@"Calendar", @"\u65E5\u5386"]) {
            for (EKCalendar *calendar in writableSourceCalendars) {
                if ([calendar.title caseInsensitiveCompare:preferredTitle] == NSOrderedSame) {
                    return calendar;
                }
            }
        }
        if (writableSourceCalendars.count == 1) {
            return writableSourceCalendars.firstObject;
        }
    }

    for (EKCalendar *calendar in [store calendarsForEntityType:EKEntityTypeEvent]) {
        BOOL sourceMatches = [calendar.source.title caseInsensitiveCompare:sourceName] == NSOrderedSame;
        BOOL calendarMatches = calendarName.length > 0 &&
            [calendar.title caseInsensitiveCompare:calendarName] == NSOrderedSame;
        if (sourceMatches && calendarMatches) {
            if (!calendar.allowsContentModifications) {
                Fail([NSString stringWithFormat:@"Calendar '%@ / %@' is read-only", sourceName, calendarName]);
            }
            return calendar;
        }
    }

    NSMutableArray<NSString *> *available = [NSMutableArray array];
    for (EKCalendar *calendar in [store calendarsForEntityType:EKEntityTypeEvent]) {
        if (calendar.allowsContentModifications) {
            [available addObject:[NSString stringWithFormat:@"%@ / %@", calendar.source.title, calendar.title]];
        }
    }
    [available sortUsingSelector:@selector(localizedStandardCompare:)];
    NSString *requested = calendarName.length > 0
        ? [NSString stringWithFormat:@"%@ / %@", sourceName, calendarName]
        : [NSString stringWithFormat:@"an unambiguous writable calendar in %@", sourceName];
    Fail([NSString stringWithFormat:
        @"Calendar '%@' not found. Writable calendars: %@",
        requested, [available componentsJoinedByString:@", "]]);
}

static NSMutableDictionary<NSString *, id> *EventPayload(
    EKEvent *event,
    NSString *status,
    NSTimeZone *timeZone
) {
    NSMutableDictionary<NSString *, id> *payload = [@{
        @"status": status,
        @"id": event.eventIdentifier ?: @"",
        @"source": event.calendar.source.title ?: @"",
        @"calendar": event.calendar.title ?: @"",
        @"title": event.title ?: @"",
        @"start": FormatDate(event.startDate, timeZone),
        @"end": FormatDate(event.endDate, timeZone),
        @"timezone": timeZone.name ?: @"",
        @"all_day": @(event.isAllDay)
    } mutableCopy];
    if (event.location.length > 0) payload[@"location"] = event.location;
    if (event.notes.length > 0) payload[@"notes"] = event.notes;
    if (event.URL) payload[@"url"] = event.URL.absoluteString;
    return payload;
}

static EKEvent *ExactDuplicate(
    EKEventStore *store,
    NSString *title,
    NSDate *start,
    NSDate *end,
    EKCalendar *calendar
) {
    NSPredicate *predicate = [store predicateForEventsWithStartDate:[start dateByAddingTimeInterval:-1]
                                                             endDate:[end dateByAddingTimeInterval:1]
                                                            calendars:@[calendar]];
    for (EKEvent *event in [store eventsMatchingPredicate:predicate]) {
        if ([event.title isEqualToString:title] &&
            fabs([event.startDate timeIntervalSinceDate:start]) < 1 &&
            fabs([event.endDate timeIntervalSinceDate:end]) < 1) {
            return event;
        }
    }
    return nil;
}

static void ListCalendars(EKEventStore *store, NSDictionary<NSString *, NSString *> *values) {
    NSString *sourceFilter = values[@"source"];
    NSMutableArray<EKCalendar *> *calendars = [NSMutableArray array];
    for (EKCalendar *calendar in [store calendarsForEntityType:EKEntityTypeEvent]) {
        if (!sourceFilter || [calendar.source.title caseInsensitiveCompare:sourceFilter] == NSOrderedSame) {
            [calendars addObject:calendar];
        }
    }
    [calendars sortUsingComparator:^NSComparisonResult(EKCalendar *left, EKCalendar *right) {
        NSString *leftKey = [NSString stringWithFormat:@"%@\n%@", left.source.title, left.title];
        NSString *rightKey = [NSString stringWithFormat:@"%@\n%@", right.source.title, right.title];
        return [leftKey localizedStandardCompare:rightKey];
    }];

    NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
    for (EKCalendar *calendar in calendars) {
        [rows addObject:@{
            @"id": calendar.calendarIdentifier ?: @"",
            @"source": calendar.source.title ?: @"",
            @"source_type": SourceTypeName(calendar.source.sourceType),
            @"calendar": calendar.title ?: @"",
            @"writable": @(calendar.allowsContentModifications)
        }];
    }
    WriteJSON(@{@"status": @"ok", @"calendars": rows}, [NSFileHandle fileHandleWithStandardOutput]);
}

static void CreateEvent(
    EKEventStore *store,
    NSDictionary<NSString *, NSString *> *values,
    NSSet<NSString *> *flags
) {
    NSString *title = Required(values, @"title");
    NSTimeZone *timeZone = ResolveTimeZone(values);
    NSDate *start = ParseDate(Required(values, @"start"), timeZone);
    NSDate *end = ParseDate(Required(values, @"end"), timeZone);
    if ([end compare:start] != NSOrderedDescending) {
        Fail(@"Event end must be after start");
    }

    EKCalendar *calendar = ResolveCalendar(store, values);
    if (![flags containsObject:@"allow-duplicate"]) {
        EKEvent *duplicate = ExactDuplicate(store, title, start, end, calendar);
        if (duplicate) {
            WriteJSON(EventPayload(duplicate, @"exists", timeZone), [NSFileHandle fileHandleWithStandardOutput]);
            return;
        }
    }

    EKEvent *event = [EKEvent eventWithEventStore:store];
    event.calendar = calendar;
    event.title = title;
    event.startDate = start;
    event.endDate = end;
    event.timeZone = timeZone;
    event.allDay = [flags containsObject:@"all-day"];
    event.location = values[@"location"];
    event.notes = values[@"notes"];

    NSString *URLText = values[@"url"];
    if (URLText.length > 0) {
        NSURL *URL = [NSURL URLWithString:URLText];
        if (!URL || URL.scheme.length == 0) {
            Fail([NSString stringWithFormat:@"Invalid --url value: %@", URLText]);
        }
        event.URL = URL;
    }

    NSString *alarmText = values[@"alarm-minutes"];
    if (alarmText.length > 0) {
        NSScanner *scanner = [NSScanner scannerWithString:alarmText];
        double minutes = 0;
        if (![scanner scanDouble:&minutes] || !scanner.isAtEnd || minutes < 0) {
            Fail(@"--alarm-minutes must be a non-negative number");
        }
        [event addAlarm:[EKAlarm alarmWithRelativeOffset:-(minutes * 60)]];
    }

    NSError *saveError = nil;
    if (![store saveEvent:event span:EKSpanThisEvent commit:YES error:&saveError]) {
        Fail([NSString stringWithFormat:@"calendar_write_failed: %@", saveError.localizedDescription]);
    }

    EKEvent *saved = event.eventIdentifier ? [store eventWithIdentifier:event.eventIdentifier] : nil;
    if (!saved) {
        Fail(@"calendar_write_unverified: EventKit saved but could not read the event back");
    }
    WriteJSON(EventPayload(saved, @"created", timeZone), [NSFileHandle fileHandleWithStandardOutput]);
}

static void SearchEvents(EKEventStore *store, NSDictionary<NSString *, NSString *> *values) {
    NSTimeZone *timeZone = ResolveTimeZone(values);
    NSDate *start = ParseDate(Required(values, @"from"), timeZone);
    NSDate *end = ParseDate(Required(values, @"to"), timeZone);
    if ([end compare:start] != NSOrderedDescending) {
        Fail(@"Search end must be after start");
    }

    EKCalendar *calendar = ResolveCalendar(store, values);
    NSPredicate *predicate = [store predicateForEventsWithStartDate:start endDate:end calendars:@[calendar]];
    NSString *query = values[@"query"];
    NSMutableArray<EKEvent *> *events = [NSMutableArray array];
    for (EKEvent *event in [store eventsMatchingPredicate:predicate]) {
        if (query.length > 0) {
            NSString *haystack = [@[event.title ?: @"", event.location ?: @"", event.notes ?: @""]
                componentsJoinedByString:@"\n"];
            NSRange match = [haystack rangeOfString:query
                                           options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch];
            if (match.location == NSNotFound) continue;
        }
        [events addObject:event];
    }
    [events sortUsingComparator:^NSComparisonResult(EKEvent *left, EKEvent *right) {
        return [left.startDate compare:right.startDate];
    }];

    NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
    for (EKEvent *event in events) {
        [rows addObject:EventPayload(event, @"found", timeZone)];
    }
    WriteJSON(@{@"status": @"ok", @"count": @(rows.count), @"events": rows}, [NSFileHandle fileHandleWithStandardOutput]);
}

static void ServeRequests(NSDictionary<NSString *, NSString *> *values) {
    NSString *requestDirectory = Required(values, @"request-dir");
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSError *directoryError = nil;
    if (![fileManager createDirectoryAtPath:requestDirectory
                withIntermediateDirectories:YES
                                 attributes:@{NSFilePosixPermissions: @0700}
                                      error:&directoryError]) {
        Fail([NSString stringWithFormat:@"backend_start_failed: %@", directoryError.localizedDescription]);
    }

    NSString *readyPath = [requestDirectory stringByAppendingPathComponent:@"ready"];
    NSString *readyText = [NSString stringWithFormat:@"%d\n", getpid()];
    [readyText writeToFile:readyPath atomically:YES encoding:NSUTF8StringEncoding error:nil];

    NSString *executablePath = [NSProcessInfo processInfo].arguments.firstObject;
    while (YES) {
        @autoreleasepool {
            NSArray<NSString *> *names = [[fileManager contentsOfDirectoryAtPath:requestDirectory error:nil]
                sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
            for (NSString *name in names) {
                if (![name hasSuffix:@".request.json"]) continue;

                NSString *requestPath = [requestDirectory stringByAppendingPathComponent:name];
                NSString *responseName = [name stringByReplacingOccurrencesOfString:@".request.json"
                                                                           withString:@".response.json"];
                NSString *responsePath = [requestDirectory stringByAppendingPathComponent:responseName];
                NSString *temporaryResponse = [responsePath stringByAppendingString:@".tmp"];

                NSData *requestData = [NSData dataWithContentsOfFile:requestPath];
                NSError *jsonError = nil;
                NSDictionary *request = requestData
                    ? [NSJSONSerialization JSONObjectWithData:requestData options:0 error:&jsonError]
                    : nil;
                NSArray<NSString *> *childArguments = [request isKindOfClass:[NSDictionary class]]
                    ? request[@"arguments"]
                    : nil;

                if (![childArguments isKindOfClass:[NSArray class]] || childArguments.count == 0) {
                    NSString *message = jsonError.localizedDescription ?: @"invalid request payload";
                    NSData *errorData = [NSJSONSerialization dataWithJSONObject:@{
                        @"status": @"error",
                        @"error": [NSString stringWithFormat:@"invalid_backend_request: %@", message]
                    } options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
                    [errorData writeToFile:temporaryResponse options:NSDataWritingAtomic error:nil];
                } else {
                    [fileManager createFileAtPath:temporaryResponse contents:nil attributes:nil];
                    NSFileHandle *output = [NSFileHandle fileHandleForWritingAtPath:temporaryResponse];
                    NSTask *task = [[NSTask alloc] init];
                    task.executableURL = [NSURL fileURLWithPath:executablePath];
                    task.arguments = childArguments;
                    task.standardOutput = output;
                    task.standardError = output;
                    NSError *launchError = nil;
                    if ([task launchAndReturnError:&launchError]) {
                        [task waitUntilExit];
                    } else {
                        WriteJSON(@{
                            @"status": @"error",
                            @"error": [NSString stringWithFormat:@"backend_launch_failed: %@", launchError.localizedDescription]
                        }, output);
                    }
                    [output closeFile];

                    NSDictionary *attributes = [fileManager attributesOfItemAtPath:temporaryResponse error:nil];
                    if ([attributes fileSize] == 0) {
                        NSData *errorData = [NSJSONSerialization dataWithJSONObject:@{
                            @"status": @"error",
                            @"error": @"backend_child_failed_without_output"
                        } options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
                        [errorData writeToFile:temporaryResponse options:NSDataWritingAtomic error:nil];
                    }
                }

                [fileManager removeItemAtPath:responsePath error:nil];
                [fileManager moveItemAtPath:temporaryResponse toPath:responsePath error:nil];
                [fileManager removeItemAtPath:requestPath error:nil];
            }
        }
        [NSThread sleepForTimeInterval:0.05];
    }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSMutableArray<NSString *> *arguments = [NSMutableArray array];
        for (int index = 1; index < argc; index++) {
            [arguments addObject:[NSString stringWithUTF8String:argv[index]]];
        }

        NSString *command = nil;
        NSDictionary<NSString *, id> *parsed = ParseArguments(arguments, &command);
        NSDictionary<NSString *, NSString *> *values = parsed[@"values"];
        NSSet<NSString *> *flags = parsed[@"flags"];

        if ([command isEqualToString:@"help"] || [command isEqualToString:@"--help"] ||
            [command isEqualToString:@"-h"] || [flags containsObject:@"help"]) {
            WriteJSON(@{@"status": @"help", @"text": HelpText}, [NSFileHandle fileHandleWithStandardOutput]);
            return 0;
        }

        if ([command isEqualToString:@"serve"]) {
            ServeRequests(values);
            return 0;
        }

        EKEventStore *store = [[EKEventStore alloc] init];
        EnsureFullAccess(store);

        if ([command isEqualToString:@"list"]) {
            ListCalendars(store, values);
        } else if ([command isEqualToString:@"create"]) {
            CreateEvent(store, values, flags);
        } else if ([command isEqualToString:@"search"]) {
            SearchEvents(store, values);
        } else {
            Fail([NSString stringWithFormat:@"Unknown command: %@\n\n%@", command, HelpText]);
        }
    }
    return 0;
}
