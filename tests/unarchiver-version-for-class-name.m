// Guest test: -[NSKeyedUnarchiver versionForClassName:] returns the version of the class with that
// name, whatever the unarchiver maps the name to, or NSNotFound for nil and unknown classes.
// CFLAGS: -fno-objc-arc -framework Foundation
#import <Foundation/Foundation.h>
#include <stdio.h>

@interface KeyedVerTestA : NSObject
@end
@implementation KeyedVerTestA
@end

@interface KeyedVerTestB : NSObject
@end
@implementation KeyedVerTestB
@end

static int failures = 0;

static void check(const char *name, int cond)
{
    if (cond)
    {
        printf("PASS: %s\n", name);
    }
    else
    {
        printf("FAIL: %s\n", name);
        failures++;
    }
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool
    {
        [KeyedVerTestA setVersion:5];
        [KeyedVerTestB setVersion:12];

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:@"hello"
                                             requiringSecureCoding:YES
                                                             error:NULL];
        NSError *err = nil;
        NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingFromData:data error:&err] autorelease];
        check("unarchiver created", unarchiver != nil && err == nil);

        check("known class returns its version",
              [unarchiver versionForClassName:@"KeyedVerTestA"] == 5);
        check("unmapped unknown class returns NSNotFound",
              [unarchiver versionForClassName:@"NoSuchKeyedVerClass"] == NSNotFound);
        NSString *nilName = nil;
        check("nil className returns NSNotFound",
              [unarchiver versionForClassName:nilName] == NSNotFound);

        [unarchiver setClass:[KeyedVerTestB class] forClassName:@"MappedAliasName"];
        check("a name mapped with setClass:forClassName: has no version",
              [unarchiver versionForClassName:@"MappedAliasName"] == NSNotFound);

        [unarchiver finishDecoding];
    }

    printf("%s\n", failures == 0 ? "ALL PASSED" : "FAILED");
    return failures != 0;
}
