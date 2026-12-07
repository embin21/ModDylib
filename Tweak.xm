#import <Foundation/Foundation.h>

// Minimal load-only diagnostic.
// Deliberately excludes UIKit, Substrate hooks, IL2CPP calls, Core startup,
// timers, background threads, and menu construction.
%ctor {
    @autoreleasepool {
        NSLog(@"[ZakaDiag] dylib constructor reached");
    }
}
