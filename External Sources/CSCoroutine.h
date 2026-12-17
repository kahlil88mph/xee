#import <Foundation/Foundation.h>
#include <pthread.h>
#include <setjmp.h>
#include <objc/runtime.h>
#include <objc/message.h>

// CSCoroutine runs a method call as a coroutine: the caller and the coroutine
// hand control back and forth with -switchTo and -returnFrom, and only one of
// them runs at any moment.
//
// The original implementation switched stacks by patching jmp_buf contents,
// which only worked on i386 and PowerPC. This version gives each coroutine its
// own thread and hands control over with semaphores, so it works on every
// architecture while keeping the same strict hand-off semantics.
//
// Exceptions raised inside a coroutine are passed back to whoever switched to
// it. Releasing a coroutine that is suspended mid-run unwinds its thread with
// an internal exception before the release completes.

@interface CSCoroutine : NSProxy {
	id target;
	size_t stacksize;
	BOOL fired, started, ended, cancelled;

	CSCoroutine *caller;
	NSInvocation *inv;
	NSException *pending;

	dispatch_semaphore_t resume; // signalled to let this coroutine (or main context) run
	dispatch_semaphore_t exited; // signalled when this coroutine's thread is done
}
@property (class, readonly, retain) CSCoroutine *mainCoroutine;
@property (class, retain) CSCoroutine *currentCoroutine;
+ (void)returnFromCurrent;

- (instancetype)initWithTarget:(id)targetobj stackSize:(size_t)stackbytes;
- (void)dealloc;

- (void)switchTo;
- (void)returnFrom;
@end

@interface NSObject (CSCoroutine)
- (CSCoroutine *)newCoroutine;
- (CSCoroutine *)newCoroutineWithStackSize:(size_t)stacksize;
@end
