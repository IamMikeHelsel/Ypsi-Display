#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "Ypsi-Swift.h"

// These protocols describe only the messages Ypsi sends. No private class is linked
// into the binary. Verify signatures before sending messages, including struct and
// integer widths, so incompatible OS revisions can decline the entire operation.
@protocol YPDescriptor
- (void)setName:(NSString *)name;
- (void)setQueue:(dispatch_queue_t)queue;
- (void)setMaxPixelsWide:(uint32_t)width;
- (void)setMaxPixelsHigh:(uint32_t)height;
- (void)setSizeInMillimeters:(CGSize)size;
- (void)setVendorID:(uint32_t)vendor;
- (void)setProductID:(uint32_t)product;
- (void)setSerialNumber:(uint32_t)serial;
- (void)setWhitePoint:(CGPoint)point;
- (void)setRedPrimary:(CGPoint)point;
- (void)setGreenPrimary:(CGPoint)point;
- (void)setBluePrimary:(CGPoint)point;
@end

@protocol YPMode
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end

@protocol YPSettings
- (void)setHiDPI:(uint32_t)hiDPI;
- (void)setModes:(NSArray *)modes;
@end

@protocol YPScreen
- (instancetype)initWithDescriptor:(id<YPDescriptor>)descriptor;
- (bool)applySettings:(id<YPSettings>)settings;
- (CGDirectDisplayID)displayID;
@end

static BOOL Supports(Class implementation, Protocol *contract) {
    if (!implementation || ![implementation isSubclassOfClass:NSObject.class]) return NO;
    unsigned count = 0;
    struct objc_method_description *methods =
        protocol_copyMethodDescriptionList(contract, YES, YES, &count);
    BOOL supported = count > 0;
    for (unsigned i = 0; i < count; i++) {
        Method method = class_getInstanceMethod(implementation, methods[i].name);
        if (!method || strcmp(method_getTypeEncoding(method), methods[i].types) != 0) {
            supported = NO;
            break;
        }
    }
    free(methods);
    return supported;
}

@interface YPVirtualDisplayDriver : NSObject <YPNativeScreen>
@end

@implementation YPVirtualDisplayDriver {
    id<YPScreen> _handle;
    CGDirectDisplayID _displayID;
    uint32_t _serial;
}

+ (BOOL)isAvailable {
    return Supports(NSClassFromString(@"CGVirtualDisplayDescriptor"), @protocol(YPDescriptor))
        && Supports(NSClassFromString(@"CGVirtualDisplayMode"), @protocol(YPMode))
        && Supports(NSClassFromString(@"CGVirtualDisplaySettings"), @protocol(YPSettings))
        && Supports(NSClassFromString(@"CGVirtualDisplay"), @protocol(YPScreen));
}

+ (instancetype)screenNamed:(NSString *)name
                       width:(uint32_t)width
                      height:(uint32_t)height
                 refreshRate:(uint32_t)refreshRate {
    if ((refreshRate != 30 && refreshRate != 60) || ![self isAvailable]) return nil;
    YPVirtualDisplayDriver *driver = [self new];
    @try {
        id<YPDescriptor> descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        id<YPSettings> settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        id<YPMode> mode = [(id<YPMode>)[NSClassFromString(@"CGVirtualDisplayMode") alloc]
                          initWithWidth:width height:height refreshRate:(double)refreshRate];
        if (!descriptor || !settings || !mode) return nil;
        // One random serial per transient screen avoids reviving old mirror groups.
        uint32_t serial = 1 + arc4random_uniform(INT32_MAX);
        [descriptor setName:name];
        [descriptor setQueue:dispatch_get_main_queue()];
        [descriptor setVendorID:0x6653];
        [descriptor setProductID:0x5950];
        [descriptor setSerialNumber:serial];
        [descriptor setMaxPixelsWide:width * 2];
        [descriptor setMaxPixelsHigh:height * 2];
        [descriptor setSizeInMillimeters:CGSizeMake(width * 25.4 / 110, height * 25.4 / 110)];
        // sRGB primaries and D65 white point for this software-only display.
        [descriptor setRedPrimary:CGPointMake(0.64, 0.33)];
        [descriptor setGreenPrimary:CGPointMake(0.30, 0.60)];
        [descriptor setBluePrimary:CGPointMake(0.15, 0.06)];
        [descriptor setWhitePoint:CGPointMake(0.3127, 0.3290)];
        [settings setHiDPI:1];
        [settings setModes:@[mode]];

        driver->_serial = serial;
        driver->_handle = [(id<YPScreen>)[NSClassFromString(@"CGVirtualDisplay") alloc]
                            initWithDescriptor:descriptor];
        if (![driver->_handle applySettings:settings]) return nil;
        driver->_displayID = [driver->_handle displayID];
        return driver->_displayID == kCGNullDirectDisplay ? nil : driver;
    } @catch (NSException *exception) {
        [driver invalidate];
        return nil;
    }
}

- (CGDirectDisplayID)displayID { return _displayID; }

- (BOOL)isOnline {
    return _handle && CGDisplayIsOnline(_displayID)
        && CGDisplaySerialNumber(_displayID) == _serial
        && CGDisplayVendorNumber(_displayID) == 0x6653
        && CGDisplayModelNumber(_displayID) == 0x5950;
}

- (void)invalidate { _handle = nil; }
@end
