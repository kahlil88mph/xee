#import "CSCoroutine.h"
#include <pthread.h>
#include <unistd.h>

// This file is compiled without ARC (-fno-objc-arc): it keeps retained objects in
// pthread storage and hands dispatch semaphores between threads, with lifetimes
// managed by hand.

static NSString *const CSCoroutineCancelledException = @"CSCoroutineCancelledException";

static pthread_key_t currkey, mainkey;

static void CSCoroutineFreeMain(void *main)
{
	[(CSCoroutine *)main release];
}

static CSCoroutine *CSMainCoroutine(void)
{
	CSCoroutine *main = (CSCoroutine *)pthread_getspecific(mainkey);
	if (!main) {
		main = [[CSCoroutine alloc] initWithTarget:nil stackSize:0];
		pthread_setspecific(mainkey, main);
	}
	return main;
}

static CSCoroutine *CSCurrentCoroutine(void)
{
	CSCoroutine *curr = (CSCoroutine *)pthread_getspecific(currkey);
	if (curr) {
		return curr;
	} else {
		return CSMainCoroutine();
	}
}

@interface CSCoroutine ()
- (void)runOnThread;
@end

static void *CSCoroutineThreadMain(void *arg)
{
	[(CSCoroutine *)arg runOnThread];
	return NULL;
}

@implementation CSCoroutine

+ (void)initialize
{
	if (self != [CSCoroutine class]) {
		return;
	}
	pthread_key_create(&currkey, NULL);
	pthread_key_create(&mainkey, CSCoroutineFreeMain);

	// Coroutine threads are plain pthreads; make sure Cocoa is in
	// multithreaded mode before any of them call into it.
	if (![NSThread isMultiThreaded]) {
		[NSThread detachNewThreadSelector:@selector(class) toTarget:[NSObject class] withObject:nil];
	}
}

+ (CSCoroutine *)mainCoroutine
{
	return CSMainCoroutine();
}

+ (CSCoroutine *)currentCoroutine
{
	return CSCurrentCoroutine();
}

+ (void)setCurrentCoroutine:(CSCoroutine *)curr
{
	// Each coroutine runs on its own thread, so the current coroutine of a
	// thread never changes; this is kept for API compatibility.
	if (curr != CSMainCoroutine()) {
		pthread_setspecific(currkey, curr);
	} else {
		pthread_setspecific(currkey, NULL);
	}
}

+ (void)returnFromCurrent
{
	[CSCurrentCoroutine() returnFrom];
}

- (id)initWithTarget:(id)targetobj stackSize:(size_t)stackbytes
{
	target = targetobj;
	stacksize = stackbytes;
	fired = target ? NO : YES;
	started = ended = cancelled = NO;

	caller = nil;
	inv = nil;
	pending = nil;

	resume = dispatch_semaphore_create(0);
	exited = dispatch_semaphore_create(0);

	return self;
}

- (void)dealloc
{
	if (started && !ended) {
		// The coroutine is suspended inside -returnFrom. Wake it up with the
		// cancelled flag set so it unwinds and its thread exits, and wait for
		// that to finish before freeing anything it might still touch.
		cancelled = YES;
		dispatch_semaphore_signal(resume);
		dispatch_semaphore_wait(exited, DISPATCH_TIME_FOREVER);
	}

	[pending release];
	[inv release];
	dispatch_release(resume);
	dispatch_release(exited);
	[super dealloc];
}

- (void)runOnThread
{
	pthread_setspecific(currkey, self);

	dispatch_semaphore_wait(resume, DISPATCH_TIME_FOREVER);

	@autoreleasepool {
		@try {
			if (!cancelled) {
				[inv invoke];
			}
		}
		@catch (NSException *e) {
			if (![[e name] isEqualToString:CSCoroutineCancelledException]) {
				pending = [e retain];
			}
		}
	}

	pthread_setspecific(currkey, NULL);

	// Nothing may touch self after the last signal below: as soon as the
	// waiting side wakes up it may release this coroutine.
	dispatch_semaphore_t done = exited;
	dispatch_retain(done);
	BOOL wascancelled = cancelled;
	CSCoroutine *returnto = caller;
	ended = YES;

	if (wascancelled) {
		dispatch_semaphore_signal(done);
	} else {
		dispatch_semaphore_t callersem = returnto->resume;
		dispatch_retain(callersem);
		dispatch_semaphore_signal(done);
		dispatch_semaphore_signal(callersem);
		dispatch_release(callersem);
	}
	dispatch_release(done);
}

- (void)switchTo
{
	if (ended) {
		[NSException raise:@"CSCoroutineException" format:@"Attempted to switch to a coroutine that has ended"];
	}

	CSCoroutine *curr = CSCurrentCoroutine();
	caller = curr;

	dispatch_semaphore_signal(resume);
	dispatch_semaphore_wait(curr->resume, DISPATCH_TIME_FOREVER);

	if (pending) {
		NSException *e = [pending autorelease];
		pending = nil;
		@throw e;
	}
}

- (void)returnFrom
{
	if (cancelled) {
		@throw [NSException exceptionWithName:CSCoroutineCancelledException reason:@"Coroutine was released while suspended" userInfo:nil];
	}

	dispatch_semaphore_signal(caller->resume);
	dispatch_semaphore_wait(resume, DISPATCH_TIME_FOREVER);

	if (cancelled) {
		@throw [NSException exceptionWithName:CSCoroutineCancelledException reason:@"Coroutine was released while suspended" userInfo:nil];
	}
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel
{
	return [target methodSignatureForSelector:sel];
}

- (void)forwardInvocation:(NSInvocation *)invocation
{
	if (fired) {
		[NSException raise:@"CSCoroutineException" format:@"Attempted to start a coroutine that is already running"];
	}
	fired = YES;

	// Don't call -retainArguments: it would also retain the target, and the
	// target usually owns this coroutine, making a retain cycle.
	inv = [invocation retain];
	[inv setTarget:target];

	pthread_attr_t attr;
	pthread_attr_init(&attr);
	pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);

	size_t size = stacksize;
	if (size < 512 * 1024) {
		size = 512 * 1024;
	}
	size_t pagesize = (size_t)getpagesize();
	size = (size + pagesize - 1) & ~(pagesize - 1);
	pthread_attr_setstacksize(&attr, size);

	pthread_t thread;
	int err = pthread_create(&thread, &attr, CSCoroutineThreadMain, self);
	pthread_attr_destroy(&attr);
	if (err != 0) {
		[NSException raise:@"CSCoroutineException" format:@"Could not create coroutine thread (error %d)", err];
	}
	started = YES;

	[self switchTo];
}

@end

@implementation NSObject (CSCoroutine)

- (CSCoroutine *)newCoroutine
{
	return [[CSCoroutine alloc] initWithTarget:self stackSize:1024 * 1024];
}

- (CSCoroutine *)newCoroutineWithStackSize:(size_t)stacksize
{
	return [[CSCoroutine alloc] initWithTarget:self stackSize:stacksize];
}

@end
