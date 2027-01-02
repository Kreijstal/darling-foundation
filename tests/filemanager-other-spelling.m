// Copyright (C) 2027 Lubos Dolezel
//
// NSFileManager finds, moves and removes a file whose name has its accented letters spelled the other way (composed or decomposed),
// without making a second file, and lists links as links. Passes on macOS 10.14.4 and 26.7.3 (APFS).
#import <Foundation/Foundation.h>
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define COMPOSED "\xC3\xA9"
#define DECOMPOSED "e\xCC\x81"

static int failures;

// Compared by UTF-16 units: -isEqualToString: tells the spellings apart.
static void same(const char *label, NSString *got, NSString *expected)
{
    BOOL ok = [got isEqualToString:expected];
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
    {
        NSCharacterSet *none = [NSCharacterSet characterSetWithRange:NSMakeRange(33, 94)];
        printf("  got %s, expected %s\n", [[got stringByAddingPercentEncodingWithAllowedCharacters:none] UTF8String],
            [[expected stringByAddingPercentEncodingWithAllowedCharacters:none] UTF8String]);
        failures++;
    }
}

static void yes(const char *label, BOOL ok)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

static NSString *string(const char *bytes)
{
    return [NSString stringWithUTF8String:bytes];
}

static NSString *join(NSString *folder, NSString *name)
{
    return [NSString stringWithFormat:@"%@/%@", folder, name];
}

static void touch(NSString *path)
{
    close(open([path UTF8String], O_CREAT | O_WRONLY, 0644));
}

// The names in a folder as the system calls give them
static NSString *onDisk(NSString *folder)
{
    NSMutableArray *names = [NSMutableArray array];
    DIR *dir = opendir([folder UTF8String]);
    struct dirent *entry;
    while (dir != NULL && (entry = readdir(dir)) != NULL)
    {
        if (entry->d_name[0] != '.')
            [names addObject:string(entry->d_name)];
    }
    if (dir != NULL)
        closedir(dir);
    return [[names sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}

static id value(NSURL *url, NSString *key)
{
    id result = nil;
    [url getResourceValue:&result forKey:key error:NULL];
    return result;
}

// The name shown is the stored one, whichever spelling was asked for
static void testDisplayName(NSString *root, NSString *made, NSString *asked)
{
    NSString *folder = join(root, [made length] == 1 ? @"sc" : @"sd");
    mkdir([folder UTF8String], 0755);
    touch(join(folder, made));
    same("displayNameAtPath:", [[NSFileManager defaultManager] displayNameAtPath:join(folder, asked)], made);
    same("displayNameAtPath: of a missing item", [[NSFileManager defaultManager] displayNameAtPath:join(root, asked)], asked);
}

// Every operation finds the file under the spelling it was not made with
static void testOperations(NSString *root, NSString *made, NSString *asked)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = join(root, [made length] == 1 ? @"opc" : @"opd"), *path = join(folder, made), *other = join(folder, asked);
    NSData *data = [@"data" dataUsingEncoding:NSUTF8StringEncoding];
    NSError *error = nil;
    mkdir([folder UTF8String], 0755);
    touch(path);
    printf("operations on a %s name\n", [made length] == 1 ? "composed" : "decomposed");

    yes("open", access([other UTF8String], R_OK) == 0 && [fm fileExistsAtPath:other] && [NSData dataWithContentsOfFile:other] != nil);
    yes("overwrite", [data writeToFile:other atomically:NO] && [data writeToFile:other atomically:YES] &&
        [fm createFileAtPath:other contents:data attributes:nil] && [[NSData dataWithContentsOfFile:path] isEqual:data]);
    same("there is one file afterwards", onDisk(folder), made);
    yes("a copy to the other spelling finds the name taken", ![fm copyItemAtPath:path toPath:other error:&error] && [error code] == NSFileWriteFileExistsError);
    yes("a move to it works", [fm moveItemAtPath:path toPath:other error:NULL]);
    same("and keeps the name", onDisk(folder), made);
    yes("copy away", [fm copyItemAtPath:other toPath:join(folder, @"copy") error:NULL] && [[NSData dataWithContentsOfFile:join(folder, @"copy")] isEqual:data]);
    yes("move away and back", [fm moveItemAtPath:other toPath:join(folder, @"moved") error:NULL] && [fm moveItemAtPath:join(folder, @"moved") toPath:path error:NULL]);
    yes("remove", [fm removeItemAtPath:other error:NULL] && [fm removeItemAtPath:join(folder, @"copy") error:NULL]);
    same("nothing is left", onDisk(folder), @"");

    touch(join(folder, @"name"));
    touch(join(folder, @"taken"));
    link([join(folder, @"name") UTF8String], [join(folder, @"link") UTF8String]);
    yes("a move that changes the letter case", [fm moveItemAtPath:join(folder, @"name") toPath:join(folder, @"Name") error:NULL]);
    same("changes the name", onDisk(folder), @"Name link taken");
    yes("a move to another item fails", ![fm moveItemAtPath:join(folder, @"Name") toPath:join(folder, @"taken") error:NULL]);
    yes("a move to another link of the file fails", ![fm moveItemAtPath:join(folder, @"Name") toPath:join(folder, @"link") error:NULL]);
}

// A link to a folder is an item of its own in a listing
static void testLinks(NSString *root)
{
    NSString *folder = join(root, @"links");
    mkdir([folder UTF8String], 0755);
    mkdir([join(folder, @"to") UTF8String], 0755);
    symlink("to", [join(folder, @"ln") UTF8String]);
    printf("links\n");
    NSArray *keys = [NSArray arrayWithObject:NSURLIsSymbolicLinkKey];
    for (NSURL *url in [[NSFileManager defaultManager] contentsOfDirectoryAtURL:[NSURL fileURLWithPath:folder] includingPropertiesForKeys:keys options:0 error:NULL])
    {
        BOOL isLink = [[url lastPathComponent] isEqual:@"ln"];
        yes(isLink ? "a link has no trailing slash" : "a folder has one", [[url absoluteString] hasSuffix:@"/"] == !isLink);
        yes(isLink ? "and is a link" : "and is not a link", [value(url, NSURLIsSymbolicLinkKey) boolValue] == isLink);
    }
}

int main(void)
{
    @autoreleasepool
    {
        char template[] = "/tmp/other-spelling-XXXXXX", real[PATH_MAX];
        if (mkdtemp(template) == NULL || realpath(template, real) == NULL)
            return 2;
        NSString *root = string(real), *composed = string(COMPOSED), *decomposed = string(DECOMPOSED);
        testDisplayName(root, composed, decomposed);
        testDisplayName(root, decomposed, composed);
        testOperations(root, composed, decomposed);
        testOperations(root, decomposed, composed);
        testLinks(root);
        [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
        printf("%s\n", failures == 0 ? "OK" : "FAILED");
    }
    return failures != 0;
}
