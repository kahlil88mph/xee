#import <Cocoa/Cocoa.h>

CGShadingRef XeeMakeGradient(NSColor *startcol, NSColor *endcol, NSPoint start,
							 NSPoint end) CF_RETURNS_RETAINED;

void XeeDrawRoundedBar(NSRect rect);

// Whether the view is drawn in a dark appearance (Dark Mode, macOS 10.14 and later).
BOOL XeeIsDarkAppearance(NSView *view);

@interface NSColor (XeeGLAdditions)

- (void)glSet;
- (void)glSetWithAlpha:(float)alpha;
- (void)glSetForClear;

@end
