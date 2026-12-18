#import "XeeFileSource.h"

#import <XADMaster/XADArchive.h>

@interface XeeArchiveSource : XeeFileSource {
	NSString *filename;
	XADArchiveParser *parser;
	NSMutableArray<NSDictionary *> *subarchives;
	NSString *tmpdir;
	NSLock *extractlock; // the archive's entries share one file handle: extract one at a time
	int n;
}

+ (NSArray *)fileTypes;

- (instancetype)initWithArchive:(NSString *)archivename;

- (void)start;

- (NSString *)windowTitle;
- (NSString *)windowRepresentedFilename;

- (BOOL)canBrowse;
- (BOOL)canSort;
- (BOOL)canCopyCurrentImage;

@end

@interface XeeArchiveEntry : XeeFileEntry {
	XADArchiveParser *parser;
	NSLock *extractlock;
	NSDictionary *dict;
	XeeFSRef *ref;
	NSString *path;
	uint64_t size;
	double time;
}

- (instancetype)initWithArchiveParser:(XADArchiveParser *)parent
								entry:(NSDictionary *)entry
							 realPath:(NSString *)realpath;
- (instancetype)initWithArchiveParser:(XADArchiveParser *)parent
								entry:(NSDictionary *)entry
							 realPath:(NSString *)realpath
						  extractLock:(NSLock *)lock;
- (instancetype)initAsCopyOf:(XeeArchiveEntry *)other;

- (NSString *)descriptiveName;
@property (readonly, retain) XeeFSRef *ref;
@property (readonly, copy) NSString *path;
@property (readonly, copy) NSString *filename;
@property (readonly) uint64_t size;
@property (readonly) double time;

- (BOOL)isEqual:(XeeArchiveEntry *)other;
- (NSUInteger)hash;

@end
