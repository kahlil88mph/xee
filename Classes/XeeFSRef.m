#import "XeeFSRef.h"

@implementation XeeFSRef

+ (instancetype)refForPath:(NSString *)path
{
	return [[self alloc] initWithPath:path];
}

+ (instancetype)refWithFileURL:(NSURL *)path
{
	return [[self alloc] initWithFileURL:path];
}

- (instancetype)initWithPath:(NSString *)path
{
	if (!path)
		return nil;
	return [self initWithFileURL:[NSURL fileURLWithPath:path]];
}

- (instancetype)initWithFileURL:(NSURL *)path
{
	if (!(self = [super init]))
		return nil;

	if (![path isFileURL])
		return nil;

	// Like FSPathMakeRef, fail for files that don't exist.
	id<NSObject> fileidentity = nil;
	if (![path getResourceValue:&fileidentity forKey:NSURLFileResourceIdentifierKey error:NULL] || !fileidentity)
		return nil;

	// A file reference URL follows the file through renames and moves. Some
	// network volumes can't make one; a path URL is the best we can do there.
	url = [path fileReferenceURL] ?: [path absoluteURL];
	identity = fileidentity;
	return self;
}

- (id)resourceValueForKey:(NSURLResourceKey)key
{
	[url removeCachedResourceValueForKey:key];
	id value = nil;
	if (![url getResourceValue:&value forKey:key error:NULL])
		return nil;
	return value;
}

- (BOOL)isValid
{
	[url removeAllCachedResourceValues];
	return [url checkResourceIsReachableAndReturnError:NULL];
}

- (BOOL)isDirectory
{
	return [[self resourceValueForKey:NSURLIsDirectoryKey] boolValue];
}

- (BOOL)isRemote
{
	NSNumber *local = [self resourceValueForKey:NSURLVolumeIsLocalKey];
	return local && ![local boolValue];
}

- (NSString *)name
{
	return [self resourceValueForKey:NSURLNameKey];
}

- (NSURL *)URL
{
	return [url filePathURL];
}

- (NSString *)path
{
	return [[self URL] path];
}

- (const char *)fileSystemRepresentation
{
	return [[self URL] fileSystemRepresentation];
}

- (XeeFSRef *)parent
{
	NSURL *parent = [self resourceValueForKey:NSURLParentDirectoryURLKey];
	return parent ? [[XeeFSRef alloc] initWithFileURL:parent] : nil;
}

- (off_t)dataSize
{
	return [[self resourceValueForKey:NSURLFileSizeKey] longLongValue];
}

- (CFAbsoluteTime)creationTime
{
	return [[self resourceValueForKey:NSURLCreationDateKey] timeIntervalSinceReferenceDate];
}

- (CFAbsoluteTime)modificationTime
{
	return [[self resourceValueForKey:NSURLContentModificationDateKey] timeIntervalSinceReferenceDate];
}

- (NSString *)HFSTypeCode
{
	NSString *path = [self path];
	if (!path)
		return nil;
	OSType type = [[[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL] fileHFSTypeCode];
	return type ? NSFileTypeForHFSTypeCode(type) : nil;
}

- (BOOL)startReadingDirectoryWithRecursion:(BOOL)recursive
{
	return [self startReadingDirectoryWithRecursion:recursive error:NULL];
}

- (BOOL)startReadingDirectoryWithRecursion:(BOOL)recursive error:(NSError **)error
{
	enumerator = nil;

	NSURL *dir = [self URL];
	if (!dir || ![self isDirectory]) {
		if (error)
			*error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError
									 userInfo:dir ? @{NSURLErrorKey : dir} : nil];
		return NO;
	}

	NSDirectoryEnumerationOptions options = recursive ? 0 : NSDirectoryEnumerationSkipsSubdirectoryDescendants;
	enumerator = [[NSFileManager defaultManager] enumeratorAtURL:dir
									  includingPropertiesForKeys:@[ NSURLFileResourceIdentifierKey ]
														 options:options
													errorHandler:nil];
	return enumerator != nil;
}

- (void)stopReadingDirectory
{
	enumerator = nil;
}

- (XeeFSRef *)nextDirectoryEntry
{
	return [self nextDirectoryEntryWithName:NULL];
}

- (XeeFSRef *)nextDirectoryEntryWithName:(NSString *__autoreleasing *)name
{
	NSURL *entry;
	while ((entry = [enumerator nextObject])) {
		XeeFSRef *ref = [[XeeFSRef alloc] initWithFileURL:entry];
		if (ref) {
			if (name)
				*name = [entry lastPathComponent];
			return ref; // skip entries that vanished while we were listing
		}
	}
	enumerator = nil;
	return nil;
}

- (NSArray *)directoryContents
{
	if (![self startReadingDirectoryWithRecursion:NO])
		return nil;

	NSMutableArray *array = [NSMutableArray array];
	XeeFSRef *entry;
	while ((entry = [self nextDirectoryEntry]))
		[array addObject:entry];

	return [array copy];
}

- (BOOL)isEqual:(id)other
{
	if (![other isKindOfClass:[XeeFSRef class]])
		return NO;
	return [identity isEqual:((XeeFSRef *)other)->identity];
}

- (NSUInteger)hash
{
	return [identity hash];
}

- (NSComparisonResult)compare:(XeeFSRef *)other
{
	return [[self path] compare:[other path] options:NSCaseInsensitiveSearch | NSNumericSearch];
}

- (NSComparisonResult)compare:(XeeFSRef *)other options:(NSStringCompareOptions)options
{
	return [[self path] compare:[other path] options:options];
}

- (NSString *)description
{
	return [self path];
}

- (id)copyWithZone:(NSZone *)zone
{
	return self; // immutable
}

@end
