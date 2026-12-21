#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Called after undoing puts a file back where it was, so a window can show it again.
typedef void (^XeeFileRestoredBlock)(NSString *path);

// File operations that can be undone and redone. A file they would overwrite goes to the
// Trash instead, and comes back on undo. Pass a nil undo manager for no undo.
@interface XeeFileOperations : NSObject

+ (BOOL)trashPath:(NSString *)path
			 undo:(nullable NSUndoManager *)undo
		 restored:(nullable XeeFileRestoredBlock)restored
			error:(NSError **)error;

// Also renames: actionName is what Edit > Undo calls it.
+ (BOOL)movePath:(NSString *)from
		  toPath:(NSString *)to
	  actionName:(NSString *)name
			undo:(nullable NSUndoManager *)undo
		restored:(nullable XeeFileRestoredBlock)restored
		   error:(NSError **)error;

+ (BOOL)copyPath:(NSString *)from
		  toPath:(NSString *)to
			undo:(nullable NSUndoManager *)undo
		   error:(NSError **)error;

// Renames many files as one action: from[i] becomes to[i]. Names may be swapped or shuffled
// among the files; anything else at a new path makes it fail, putting everything back.
+ (BOOL)renamePaths:(NSArray<NSString *> *)from
			toPaths:(NSArray<NSString *> *)to
		 actionName:(NSString *)name
			   undo:(nullable NSUndoManager *)undo
			  error:(NSError **)error;

// Whether two paths name the same file, as on a case-insensitive volume.
+ (BOOL)path:(NSString *)a isSameFileAsPath:(NSString *)b;

@end

// Puts the bytes of the file at source into the file at path and removes source. The file
// at path stays the same file (aliases and Xee's own tracking still find it) with its
// attributes; if the write fails part way, the old bytes go back. A new path just moves.
BOOL XeeReplaceFileContents(NSString *path, NSString *source);

NS_ASSUME_NONNULL_END
