#import "XeeFileOperations.h"
#import <AppKit/AppKit.h>

// Undo can't return an error, so show it on the front window.
static void XeeReportUndoError(NSError *error)
{
	if (!error)
		return;
	NSWindow *window = [NSApp mainWindow];
	if (window && ![window attachedSheet])
		[window presentError:error modalForWindow:window delegate:nil didPresentSelector:NULL contextInfo:NULL];
	else {
		NSLog(@"Couldn't undo or redo a file operation: %@", error);
		NSBeep();
	}
}

@implementation XeeFileOperations

+ (BOOL)path:(NSString *)a isSameFileAsPath:(NSString *)b
{
	id ida = nil, idb = nil;
	[[NSURL fileURLWithPath:a] getResourceValue:&ida forKey:NSURLFileResourceIdentifierKey error:NULL];
	[[NSURL fileURLWithPath:b] getResourceValue:&idb forKey:NSURLFileResourceIdentifierKey error:NULL];
	return ida && idb && [ida isEqual:idb];
}

// Moves whatever is at path to the Trash, unless it is the file at source itself.
+ (BOOL)trashAnythingAt:(NSString *)path except:(NSString *)source resultingURL:(NSURL **)trashed error:(NSError **)error
{
	*trashed = nil;
	NSFileManager *fm = [NSFileManager defaultManager];
	if (![fm fileExistsAtPath:path] || [self path:path isSameFileAsPath:source])
		return YES;
	NSURL *result = nil;
	if (![fm trashItemAtURL:[NSURL fileURLWithPath:path] resultingItemURL:&result error:error])
		return NO;
	*trashed = result;
	return YES;
}

+ (void)putBack:(NSURL *)trashed at:(NSString *)path
{
	if (trashed)
		[[NSFileManager defaultManager] moveItemAtURL:trashed toURL:[NSURL fileURLWithPath:path] error:NULL];
}

+ (BOOL)trashPath:(NSString *)path undo:(NSUndoManager *)undo restored:(XeeFileRestoredBlock)restored error:(NSError **)error
{
	NSURL *trashed = nil;
	if (![[NSFileManager defaultManager] trashItemAtURL:[NSURL fileURLWithPath:path] resultingItemURL:&trashed error:error])
		return NO;
	if (!undo || !trashed)
		return YES; // some volumes don't say where it went

	__weak NSUndoManager *weakundo = undo;
	NSString *name = NSLocalizedString(@"Move to Trash", @"Name of the move to trash action in the undo list");
	[undo registerUndoWithTarget:self
						 handler:^(id target) {
							 NSError *err = nil;
							 if (![[NSFileManager defaultManager] moveItemAtURL:trashed toURL:[NSURL fileURLWithPath:path] error:&err]) {
								 XeeReportUndoError(err);
								 return;
							 }
							 [weakundo registerUndoWithTarget:target
													  handler:^(id target2) {
														  NSError *err2 = nil;
														  if (![target2 trashPath:path undo:weakundo restored:restored error:&err2])
															  XeeReportUndoError(err2);
													  }];
							 [weakundo setActionName:name];
							 if (restored)
								 restored(path);
						 }];
	[undo setActionName:name];
	return YES;
}

+ (BOOL)movePath:(NSString *)from toPath:(NSString *)to actionName:(NSString *)name undo:(NSUndoManager *)undo restored:(XeeFileRestoredBlock)restored error:(NSError **)error
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSURL *replaced;
	if (![self trashAnythingAt:to except:from resultingURL:&replaced error:error])
		return NO;
	if (![fm moveItemAtPath:from toPath:to error:error]) {
		[self putBack:replaced at:to];
		return NO;
	}
	if (!undo)
		return YES;

	__weak NSUndoManager *weakundo = undo;
	[undo registerUndoWithTarget:self
						 handler:^(id target) {
							 NSError *err = nil;
							 // Moving back fails rather than overwrite something new at the old path.
							 if (![[NSFileManager defaultManager] moveItemAtPath:to toPath:from error:&err]) {
								 XeeReportUndoError(err);
								 return;
							 }
							 [target putBack:replaced at:to];
							 [weakundo registerUndoWithTarget:target
													  handler:^(id target2) {
														  NSError *err2 = nil;
														  if (![target2 movePath:from toPath:to actionName:name undo:weakundo restored:restored error:&err2])
															  XeeReportUndoError(err2);
													  }];
							 [weakundo setActionName:name];
							 if (restored)
								 restored(from);
						 }];
	[undo setActionName:name];
	return YES;
}

+ (BOOL)renamePaths:(NSArray<NSString *> *)from toPaths:(NSArray<NSString *> *)to actionName:(NSString *)name undo:(NSUndoManager *)undo error:(NSError **)error
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSMutableArray *sources = [NSMutableArray array], *targets = [NSMutableArray array], *temps = [NSMutableArray array];
	NSString *tag = [[NSUUID UUID] UUIDString];
	for (NSUInteger i = 0; i < [from count]; i++) {
		NSString *source = [from objectAtIndex:i], *target = [to objectAtIndex:i];
		if ([source isEqual:target])
			continue;
		[sources addObject:source];
		[targets addObject:target];
		[temps addObject:[[source stringByDeletingLastPathComponent] stringByAppendingPathComponent:
																		 [NSString stringWithFormat:@".xee-rename-%@-%lu", tag, (unsigned long)i]]];
	}

	// Through temporary names first, so files can trade names (and change only their case).
	NSUInteger moved = 0, placed = 0;
	BOOL ok = YES;
	for (; moved < [sources count]; moved++)
		if (![fm moveItemAtPath:[sources objectAtIndex:moved] toPath:[temps objectAtIndex:moved] error:error]) {
			ok = NO;
			break;
		}
	if (ok)
		for (; placed < [sources count]; placed++)
			if (![fm moveItemAtPath:[temps objectAtIndex:placed] toPath:[targets objectAtIndex:placed] error:error]) {
				ok = NO;
				break;
			}
	if (!ok) {
		for (NSUInteger i = 0; i < placed; i++)
			[fm moveItemAtPath:[targets objectAtIndex:i] toPath:[temps objectAtIndex:i] error:NULL];
		for (NSUInteger i = 0; i < moved; i++)
			[fm moveItemAtPath:[temps objectAtIndex:i] toPath:[sources objectAtIndex:i] error:NULL];
		return NO;
	}

	if (undo && [sources count]) {
		__weak NSUndoManager *weakundo = undo;
		// Undoing renames them back, which puts the redo on the other stack.
		[undo registerUndoWithTarget:self
							 handler:^(id target) {
								 NSError *err = nil;
								 if (![target renamePaths:targets toPaths:sources actionName:name undo:weakundo error:&err])
									 XeeReportUndoError(err);
							 }];
		[undo setActionName:name];
	}
	return YES;
}

+ (BOOL)copyPath:(NSString *)from toPath:(NSString *)to undo:(NSUndoManager *)undo error:(NSError **)error
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSURL *replaced;
	if ([self path:from isSameFileAsPath:to])
		return YES; // copying a file onto itself
	if (![self trashAnythingAt:to except:from resultingURL:&replaced error:error])
		return NO;
	if (![fm copyItemAtPath:from toPath:to error:error]) {
		[self putBack:replaced at:to];
		return NO;
	}
	if (!undo)
		return YES;

	__weak NSUndoManager *weakundo = undo;
	NSString *name = NSLocalizedString(@"Copy", @"Name of the copy file action in the undo list");
	[undo registerUndoWithTarget:self
						 handler:^(id target) {
							 NSError *err = nil;
							 // The copy goes to the Trash rather than being deleted, in case it was changed since.
							 if (![[NSFileManager defaultManager] trashItemAtURL:[NSURL fileURLWithPath:to] resultingItemURL:NULL error:&err]) {
								 XeeReportUndoError(err);
								 return;
							 }
							 [target putBack:replaced at:to];
							 [weakundo registerUndoWithTarget:target
													  handler:^(id target2) {
														  NSError *err2 = nil;
														  if (![target2 copyPath:from toPath:to undo:weakundo error:&err2])
															  XeeReportUndoError(err2);
													  }];
							 [weakundo setActionName:name];
						 }];
	[undo setActionName:name];
	return YES;
}

@end

// Puts the bytes of the file at source into the file at path, keeping path's file (its
// identity, so aliases and Xee's own tracking still find it, and its attributes). If the
// write fails part way, the old bytes go back.
BOOL XeeReplaceFileContents(NSString *path, NSString *source)
{
	NSFileManager *fm = [NSFileManager defaultManager];
	if (![fm fileExistsAtPath:path])
		return [fm moveItemAtPath:source toPath:path error:NULL];

	NSData *newdata = [NSData dataWithContentsOfFile:source];
	NSData *olddata = [NSData dataWithContentsOfFile:path];
	NSFileHandle *fh = [NSFileHandle fileHandleForUpdatingAtPath:path];
	if (!newdata || !olddata || !fh)
		return NO;

	BOOL ok = NO;
	@try {
		[fh writeData:newdata];
		[fh truncateFileAtOffset:[newdata length]];
		[fh synchronizeFile];
		ok = YES;
	}
	@catch (id e) {
		@try {
			[fh seekToFileOffset:0];
			[fh writeData:olddata];
			[fh truncateFileAtOffset:[olddata length]];
		}
		@catch (id e2) {
			NSLog(@"Couldn't put back %@ after a failed save: %@", path, e2);
		}
	}
	[fh closeFile];
	if (ok)
		[fm removeItemAtPath:source error:NULL];
	return ok;
}
