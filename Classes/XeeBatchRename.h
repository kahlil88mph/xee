#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

// Names for renaming many files from one pattern: a run of # becomes a counter, padded to
// the run's length (### gives 001), and * the file's old name. Extensions are kept.
@interface XeeBatchRename : NSObject

+ (NSString *)defaultPatternForFolder:(NSString *)folder count:(NSUInteger)count;
+ (NSArray<NSString *> *)newPathsForPaths:(NSArray<NSString *> *)paths pattern:(NSString *)pattern start:(NSInteger)start;
// Why the renaming can't be done (names repeat, or clash with other files), or nil.
+ (nullable NSString *)problemRenamingPaths:(NSArray<NSString *> *)paths toPaths:(NSArray<NSString *> *)newpaths;

@end

// The sheet asking for the pattern, with a preview of what it gives.
@interface XeeBatchRenamePanel : NSObject <NSTextFieldDelegate>

- (instancetype)initWithPaths:(NSArray<NSString *> *)paths;
- (void)beginSheetForWindow:(NSWindow *)window completion:(void (^)(NSArray<NSString *> *_Nullable newpaths))completion;

// For tests: the controls, and what the preview and button show.
@property (readonly) NSTextField *patternField, *startField;
@property (readonly) NSString *previewText;
@property (readonly) BOOL canRename;
- (void)updatePreview;
- (NSArray<NSString *> *)newPaths;

@end

NS_ASSUME_NONNULL_END
