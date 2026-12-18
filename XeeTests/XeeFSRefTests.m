//
//  XeeFSRefTests.m
//  XeeTests
//
//  XeeFSRef is built on NSURL file reference URLs. These tests check the
//  behavior Xee relies on from the old FSRef version: references follow files
//  through renames and moves, compare equal by file identity, and list
//  directories.
//
//  This file is compiled without ARC.
//

#import <XCTest/XCTest.h>
#import "XeeFSRef.h"

@interface XeeFSRefTests : XCTestCase {
	NSString *folder;
}
@end

@implementation XeeFSRefTests

- (void)setUp
{
	NSString *temp = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
	[[NSFileManager defaultManager] createDirectoryAtPath:temp withIntermediateDirectories:YES attributes:nil error:NULL];
	// The canonical path (/private/var/... rather than /var/...), which is what file
	// references report, as FSRefs did.
	char canonical[PATH_MAX];
	folder = [[NSString stringWithUTF8String:realpath([temp fileSystemRepresentation], canonical)] retain];
}

- (void)tearDown
{
	[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
	[folder release];
}

- (NSString *)makeFile:(NSString *)name size:(NSUInteger)size
{
	NSString *path = [folder stringByAppendingPathComponent:name];
	[[NSMutableData dataWithLength:size] writeToFile:path atomically:NO];
	return path;
}

- (void)testBasicProperties
{
	NSString *path = [self makeFile:@"photo.jpg" size:1234];
	XeeFSRef *ref = [XeeFSRef refForPath:path];
	XCTAssertNotNil(ref);
	XCTAssertTrue([ref isValid]);
	XCTAssertFalse([ref isDirectory]);
	XCTAssertFalse([ref isRemote]);
	XCTAssertEqualObjects([ref name], @"photo.jpg");
	XCTAssertEqualObjects([ref path], path);
	XCTAssertEqual([ref dataSize], 1234);
	XCTAssertEqualWithAccuracy([ref modificationTime], CFAbsoluteTimeGetCurrent(), 60);
	XCTAssertEqualObjects([[ref parent] path], folder);
	XCTAssertTrue([[ref parent] isDirectory]);
	XCTAssertTrue(strcmp([ref fileSystemRepresentation], [path fileSystemRepresentation]) == 0);

	XCTAssertNil([XeeFSRef refForPath:[folder stringByAppendingPathComponent:@"missing.jpg"]]);
}

- (void)testFollowsRenamesAndMoves
{
	NSString *path = [self makeFile:@"before.png" size:10];
	XeeFSRef *ref = [XeeFSRef refForPath:path];

	NSString *renamed = [folder stringByAppendingPathComponent:@"after.png"];
	XCTAssertTrue([[NSFileManager defaultManager] moveItemAtPath:path toPath:renamed error:NULL]);
	XCTAssertEqualObjects([ref name], @"after.png");
	XCTAssertEqualObjects([ref path], renamed);

	NSString *subfolder = [folder stringByAppendingPathComponent:@"sub"];
	[[NSFileManager defaultManager] createDirectoryAtPath:subfolder withIntermediateDirectories:NO attributes:nil error:NULL];
	NSString *moved = [subfolder stringByAppendingPathComponent:@"after.png"];
	XCTAssertTrue([[NSFileManager defaultManager] moveItemAtPath:renamed toPath:moved error:NULL]);
	XCTAssertEqualObjects([ref path], moved);
	XCTAssertEqualObjects([[ref parent] path], subfolder);

	[[NSFileManager defaultManager] removeItemAtPath:moved error:NULL];
	XCTAssertFalse([ref isValid]);
}

- (void)testEqualityIsByFile
{
	NSString *a = [self makeFile:@"a.gif" size:1];
	NSString *b = [self makeFile:@"b.gif" size:1];
	XeeFSRef *ref1 = [XeeFSRef refForPath:a];
	XeeFSRef *ref2 = [XeeFSRef refForPath:[[folder stringByAppendingPathComponent:@"."] stringByAppendingPathComponent:@"a.gif"]];
	XeeFSRef *other = [XeeFSRef refForPath:b];

	XCTAssertEqualObjects(ref1, ref2);
	XCTAssertEqual([ref1 hash], [ref2 hash]);
	XCTAssertNotEqualObjects(ref1, other);
	XCTAssertEqualObjects([[ref1 copy] autorelease], ref1);

	// Used as dictionary keys when rescanning a folder.
	NSDictionary *dict = @{ ref1 : @"first" };
	XCTAssertEqualObjects(dict[ref2], @"first");
	XCTAssertNil(dict[other]);
}

- (void)testDirectoryListing
{
	[self makeFile:@"one.png" size:1];
	[self makeFile:@"two.jpg" size:1];
	[self makeFile:@".hidden" size:1];
	NSString *subfolder = [folder stringByAppendingPathComponent:@"sub"];
	[[NSFileManager defaultManager] createDirectoryAtPath:subfolder withIntermediateDirectories:NO attributes:nil error:NULL];
	[self makeFile:@"sub/nested.png" size:1];

	XeeFSRef *dir = [XeeFSRef refForPath:folder];
	NSMutableArray *names = [NSMutableArray array];
	for (XeeFSRef *entry in [dir directoryContents])
		[names addObject:[entry name]];
	[names sortUsingSelector:@selector(compare:)];
	NSArray *expected = @[ @".hidden", @"one.png", @"sub", @"two.jpg" ];
	XCTAssertEqualObjects(names, expected);

	XCTAssertTrue([dir startReadingDirectoryWithRecursion:YES error:NULL]);
	NSMutableArray *all = [NSMutableArray array];
	XeeFSRef *entry;
	while ((entry = [dir nextDirectoryEntry]))
		[all addObject:[entry name]];
	XCTAssertTrue([all containsObject:@"nested.png"]);

	NSError *error = nil;
	XeeFSRef *file = [XeeFSRef refForPath:[folder stringByAppendingPathComponent:@"one.png"]];
	XCTAssertFalse([file startReadingDirectoryWithRecursion:NO error:&error]);
	XCTAssertNotNil(error);
	XCTAssertNil([file nextDirectoryEntry]);
}

- (void)testHFSTypeCode
{
	NSString *path = [self makeFile:@"noextension" size:1];
	XCTAssertNil([[XeeFSRef refForPath:path] HFSTypeCode]);

	[[NSFileManager defaultManager] setAttributes:@{NSFileHFSTypeCode : @((OSType)'GIFf')} ofItemAtPath:path error:NULL];
	XCTAssertEqualObjects([[XeeFSRef refForPath:path] HFSTypeCode], NSFileTypeForHFSTypeCode('GIFf'));
}

@end
