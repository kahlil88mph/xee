#import "XeeAnimatedImage.h"
#import "XeeCGImage.h"

CGImageRef XeeCreateImageFromARGB(const void *pixels, size_t width, size_t height, size_t bytesperrow, BOOL alpha, CGColorSpaceRef space)
{
	CFDataRef data = CFDataCreate(kCFAllocatorDefault, pixels, bytesperrow * height);
	if (!data)
		return NULL;
	CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
	CFRelease(data);

	CGColorSpaceRef srgb = NULL;
	if (!space || CGColorSpaceGetModel(space) != kCGColorSpaceModelRGB)
		space = srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);

	// XeeBitmapImage reads alpha-first pixels as A, R, G, B bytes (the default byte order).
	CGBitmapInfo info = kCGBitmapByteOrderDefault | (alpha ? kCGImageAlphaPremultipliedFirst : kCGImageAlphaNoneSkipFirst);
	CGImageRef image = CGImageCreate(width, height, 8, 32, bytesperrow, space, info, provider, NULL, false, kCGRenderingIntentDefault);
	CGDataProviderRelease(provider);
	CGColorSpaceRelease(srgb);
	return image;
}

CGImageRef XeeCreateDisplayableImage(CGImageRef cgimage)
{
	if (!cgimage)
		return NULL;

	// Indexed, CMYK, Lab and deeper images need drawing into RGB first.
	CGColorSpaceModel model = CGColorSpaceGetModel(CGImageGetColorSpace(cgimage));
	if ((model == kCGColorSpaceModelRGB || model == kCGColorSpaceModelMonochrome) && CGImageGetBitsPerComponent(cgimage) == 8)
		return CGImageRetain(cgimage);

	size_t pixelwidth = CGImageGetWidth(cgimage), pixelheight = CGImageGetHeight(cgimage);
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, pixelwidth, pixelheight, 8, 0, space,
												 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrderDefault);
	CGColorSpaceRelease(space);
	if (!context)
		return NULL;
	CGContextSetBlendMode(context, kCGBlendModeCopy);
	CGContextDrawImage(context, CGRectMake(0, 0, pixelwidth, pixelheight), cgimage);
	CGImageRef result = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	return result;
}

@implementation XeeAnimatedImage

+ (NSTimeInterval)normalizedDelay:(NSTimeInterval)delay
{
	return delay < 0.011 ? 0.1 : delay;
}

- (void)dealloc
{
	[animtimer invalidate];
}

- (void)setAnimationWithFirstFrame:(XeeCGImage *)first delays:(NSArray<NSNumber *> *)delays loopCount:(NSInteger)loops
{
	framedelays = [delays copy];
	loopcount = loops;
	animframe = 0;
	animimage = first;
	[self addSubImage:first];
	[first setCompleted];
}

- (CGImageRef)createImageForFrame:(NSInteger)frame
{
	return NULL;
}

- (BOOL)isAnimation
{
	return animimage != nil && [framedelays count] > 1;
}

- (NSInteger)frames
{
	return [self isAnimation] ? (NSInteger)[framedelays count] : [super frames];
}

- (NSInteger)frame
{
	return [self isAnimation] ? animframe : [super frame];
}

- (void)setFrame:(NSInteger)frame
{
	if (![self isAnimation]) {
		[super setFrame:frame];
		return;
	}

	NSInteger count = [framedelays count];
	if (frame < 0)
		frame = 0;
	if (frame >= count)
		frame = count - 1;
	if (frame == animframe)
		return;

	CGImageRef cgimage = [self createImageForFrame:frame];
	if (!cgimage)
		return;
	BOOL ok = [animimage setCGImage:cgimage];
	CGImageRelease(cgimage);
	if (!ok)
		return;

	animframe = frame;
	[animimage setCompleted];
	[animimage invalidate]; // tells the view, through us
}

- (BOOL)animated
{
	return [self isAnimation];
}

- (BOOL)animating
{
	return animtimer != nil;
}

- (void)setAnimatingDefault
{
	[self setAnimating:YES];
}

- (void)setAnimating:(BOOL)animating
{
	[animtimer invalidate];
	animtimer = nil;
	if (!animating)
		return;

	loopsdone = 0;
	// Until the image has loaded, check back shortly.
	NSTimeInterval delay = [self isAnimation] ? [[framedelays objectAtIndex:animframe] doubleValue] : 0.05;
	[self scheduleNextFrameAfter:delay];
}

- (void)scheduleNextFrameAfter:(NSTimeInterval)delay
{
	// The timer retains the image while it runs; the view stops it when it lets go.
	animtimer = [NSTimer timerWithTimeInterval:delay target:self selector:@selector(animate:) userInfo:nil repeats:NO];
	[[NSRunLoop currentRunLoop] addTimer:animtimer forMode:NSRunLoopCommonModes];
}

- (void)animate:(NSTimer *)timer
{
	animtimer = nil;

	if (![self isAnimation]) {
		if (![self failed] && ![self loaded])
			[self scheduleNextFrameAfter:0.05];
		return;
	}

	NSInteger count = [framedelays count];
	NSInteger next = animframe + 1;
	if (next >= count) {
		loopsdone++;
		if (loopcount > 0 && loopsdone >= loopcount)
			return; // played as many times as the file asks: stay on the last frame
		next = 0;
	}

	[self setFrame:next];
	[self scheduleNextFrameAfter:[[framedelays objectAtIndex:animframe] doubleValue]];
}

@end
