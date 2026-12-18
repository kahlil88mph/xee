#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

// A reference to a file that keeps pointing at the same file when it is renamed
// or moved on its volume, like the Carbon FSRef this class used to wrap. It is now
// built on NSURL file reference URLs. Every accessor reads the file system again,
// so values are never stale.
@interface XeeFSRef : NSObject <NSCopying> {
	NSURL *url;           // a file reference URL when the volume supports them, else a path URL
	id<NSObject> identity; // NSURLFileResourceIdentifierKey, used for equality and hashing
	NSDirectoryEnumerator<NSURL *> *enumerator;
}

+ (nullable instancetype)refForPath:(NSString *)path NS_SWIFT_UNAVAILABLE("Use `init(path:)` instead");
+ (nullable instancetype)refWithFileURL:(NSURL *)path;

- (nullable instancetype)initWithPath:(NSString *)path;
- (nullable instancetype)initWithFileURL:(NSURL *)path NS_DESIGNATED_INITIALIZER;
- (instancetype)init UNAVAILABLE_ATTRIBUTE;

@property (readonly, getter=isValid) BOOL valid;
@property (readonly, getter=isDirectory) BOOL directory;
@property (readonly, getter=isRemote) BOOL remote;

@property (readonly, nullable) NSString *name;
@property (readonly, nullable) NSString *path;
@property (readonly, nullable) NSURL *URL;
@property (readonly, nullable) const char *fileSystemRepresentation NS_RETURNS_INNER_POINTER;
- (nullable XeeFSRef *)parent;

@property (readonly) off_t dataSize;
@property (readonly) CFAbsoluteTime creationTime;
@property (readonly) CFAbsoluteTime modificationTime;

// The classic Mac OS type code in NSFileTypeForHFSTypeCode() form ('JPEG' with
// the quotes), or nil if the file has none.
@property (readonly, nullable) NSString *HFSTypeCode;

- (BOOL)startReadingDirectoryWithRecursion:(BOOL)recursive NS_SWIFT_UNAVAILABLE("Use the throwing version instead");
- (BOOL)startReadingDirectoryWithRecursion:(BOOL)recursive error:(NSError **)error;
- (void)stopReadingDirectory;
- (nullable XeeFSRef *)nextDirectoryEntry;
// The same, also giving the name the entry was listed under, which costs no extra lookup.
- (nullable XeeFSRef *)nextDirectoryEntryWithName:(NSString *_Nullable __autoreleasing *_Nullable)name;
- (nullable NSArray<XeeFSRef *> *)directoryContents;

- (NSComparisonResult)compare:(XeeFSRef *)other;
- (NSComparisonResult)compare:(XeeFSRef *)other options:(NSStringCompareOptions)options;

@end

NS_ASSUME_NONNULL_END
