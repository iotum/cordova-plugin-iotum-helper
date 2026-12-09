#import "IotumHelperPlugin.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Intents/Intents.h>
#import <math.h>
#import <objc/runtime.h>

static void *AudioPlayerObservation = &AudioPlayerObservation;

static BOOL isAudioVolumeValid(NSNumber *volume)
{
    double value = volume.doubleValue;
    return volume != nil && isfinite(value) && value >= 0 && value <= 1;
}

@interface IotumHelperPlugin ()

@property (nonatomic, strong) AVPlayer *audioPlayer;
@property (nonatomic, copy) NSString *audioId;
@property (nonatomic, copy) NSString *audioCallbackId;

@end

@implementation IotumHelperPlugin

#pragma mark Initialize

NSString* WKClassString;
static IMP WKOriginalImp;

- (void)pluginInitialize
{
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

    [nc addObserver:self selector:@selector(keyboardDidShow:) name:UIKeyboardDidShowNotification object:nil];
    [nc addObserver:self selector:@selector(keyboardDidHide:) name:UIKeyboardDidHideNotification object:nil];

    [nc addObserver:self selector:@selector(keyboardWillShow:) name:UIKeyboardWillShowNotification object:nil];
    [nc addObserver:self selector:@selector(keyboardWillHide:) name:UIKeyboardWillHideNotification object:nil];

    // Prevent WKWebView from adding the adjustedContentInset
    // (https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/ios/WKWebViewIOS.mm)
    [nc removeObserver:self.webView name:UIKeyboardWillHideNotification object:nil];
    [nc removeObserver:self.webView name:UIKeyboardWillShowNotification object:nil];
    [nc removeObserver:self.webView name:UIKeyboardWillChangeFrameNotification object:nil];
    // [nc removeObserver:self.webView name:UIKeyboardDidChangeFrameNotification object:nil];

    WKClassString = [@[@"WK", @"Content", @"View"] componentsJoinedByString:@""];
}

#pragma mark Audio playback

- (void)startAudio:(CDVInvokedUrlCommand *)command
{
    NSString *audioId = [command argumentAtIndex:0 withDefault:nil andClass:[NSString class]];
    NSString *source = [command argumentAtIndex:1 withDefault:nil andClass:[NSString class]];
    NSNumber *volume = [command argumentAtIndex:2 withDefault:nil andClass:[NSNumber class]];
    NSURL *url = source ? [NSURL URLWithString:source] : nil;
    if (audioId.length == 0 || ![url.scheme.lowercaseString isEqualToString:@"https"] ||
        url.host.length == 0 || url.user != nil || url.password != nil || !isAudioVolumeValid(volume)) {
        CDVPluginResult *result = [CDVPluginResult resultWithStatus:CDVCommandStatus_ERROR
                                                   messageAsString:@"Audio requires an HTTPS URL and a volume between 0 and 1"];
        [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
        return;
    }

    [self finishAudioWithStatus:CDVCommandStatus_OK message:@"replaced"];

    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
    AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
    player.volume = volume.floatValue;
    self.audioPlayer = player;
    self.audioId = audioId;
    self.audioCallbackId = command.callbackId;

    // Install observers before starting (including for cached or invalid media).
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(audioItemFinished:) name:AVPlayerItemDidPlayToEndTimeNotification object:item];
    [center addObserver:self selector:@selector(audioItemFinished:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
    [player addObserver:self forKeyPath:@"timeControlStatus" options:NSKeyValueObservingOptionNew context:AudioPlayerObservation];
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial | NSKeyValueObservingOptionNew context:AudioPlayerObservation];

    [player play];
}

- (BOOL)ownsAudio:(CDVInvokedUrlCommand *)command
{
    NSString *audioId = [command argumentAtIndex:0 withDefault:nil andClass:[NSString class]];
    return [self.audioId isEqualToString:audioId];
}

- (void)pauseAudio:(CDVInvokedUrlCommand *)command
{
    if ([self ownsAudio:command]) {
        [self.audioPlayer pause];
    }
}

- (void)resumeAudio:(CDVInvokedUrlCommand *)command
{
    if ([self ownsAudio:command]) {
        [self.audioPlayer play];
    }
}

- (void)setAudioVolume:(CDVInvokedUrlCommand *)command
{
    if (![self ownsAudio:command]) {
        return;
    }
    NSNumber *volume = [command argumentAtIndex:1 withDefault:nil andClass:[NSNumber class]];
    if (!isAudioVolumeValid(volume)) {
        [self logMessage:@"Audio volume must be between 0 and 1"];
        return;
    }
    self.audioPlayer.volume = volume.floatValue;
}

- (void)releaseAudio:(CDVInvokedUrlCommand *)command
{
    if ([self ownsAudio:command]) {
        [self finishAudioWithStatus:CDVCommandStatus_NO_RESULT message:nil];
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context
{
    if (context != AudioPlayerObservation) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }

    NSInteger value = [change[NSKeyValueChangeNewKey] integerValue];
    // AVFoundation notifications may arrive off the main thread, after a track has changed.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (object == self.audioPlayer && value == AVPlayerTimeControlStatusPlaying &&
            self.audioPlayer.timeControlStatus == AVPlayerTimeControlStatusPlaying) {
            CDVPluginResult *result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK
                                                       messageAsString:@"playing"];
            [result setKeepCallbackAsBool:YES];
            [self.commandDelegate sendPluginResult:result callbackId:self.audioCallbackId];
        } else if (object == self.audioPlayer.currentItem && value == AVPlayerItemStatusFailed) {
            [self finishAudioWithStatus:CDVCommandStatus_ERROR message:@"Unable to load audio"];
        }
    });
}

- (void)audioItemFinished:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (notification.object == self.audioPlayer.currentItem) {
            BOOL ended = [notification.name isEqualToString:AVPlayerItemDidPlayToEndTimeNotification];
            [self finishAudioWithStatus:ended ? CDVCommandStatus_OK : CDVCommandStatus_ERROR
                                message:ended ? @"ended" : @"Audio playback failed"];
        }
    });
}

- (void)finishAudioWithStatus:(CDVCommandStatus)status message:(NSString *)message
{
    NSString *callbackId = self.audioCallbackId;
    [self clearAudio];

    if (callbackId != nil) {
        CDVPluginResult *result = message ? [CDVPluginResult resultWithStatus:status messageAsString:message]
                                          : [CDVPluginResult resultWithStatus:status];
        [self.commandDelegate sendPluginResult:result callbackId:callbackId];
    }
}

- (void)clearAudio
{
    AVPlayer *player = self.audioPlayer;
    AVPlayerItem *item = player.currentItem;
    self.audioPlayer = nil;
    self.audioId = nil;
    self.audioCallbackId = nil;

    [player removeObserver:self forKeyPath:@"timeControlStatus" context:AudioPlayerObservation];
    [item removeObserver:self forKeyPath:@"status" context:AudioPlayerObservation];
    if (item != nil) {
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:item];
        [center removeObserver:self name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
    }
    [player pause];
    [player replaceCurrentItemWithPlayerItem:nil];
}

- (void)onReset
{
    [self clearAudio];
    [super onReset];
}

- (void)dispose
{
    [self clearAudio];
    [super dispose];
}

#pragma mark Focus status

- (void)getFocusStatus:(CDVInvokedUrlCommand *)command
{
    NSMutableDictionary *status = [@{
        @"supported": @NO,
        @"authorizationStatus": @"unavailable",
        @"isFocused": [NSNull null]
    } mutableCopy];

    if (@available(iOS 15.0, *)) {
        INFocusStatusCenter *center = [INFocusStatusCenter defaultCenter];
        status[@"supported"] = @YES;

        switch (center.authorizationStatus) {
            case INFocusStatusAuthorizationStatusNotDetermined:
                status[@"authorizationStatus"] = @"notDetermined";
                break;
            case INFocusStatusAuthorizationStatusRestricted:
                status[@"authorizationStatus"] = @"restricted";
                break;
            case INFocusStatusAuthorizationStatusDenied:
                status[@"authorizationStatus"] = @"denied";
                break;
            case INFocusStatusAuthorizationStatusAuthorized:
                status[@"authorizationStatus"] = @"authorized";
                status[@"isFocused"] = center.focusStatus.isFocused ?: [NSNull null];
                break;
            default:
                break;
        }
    }

    CDVPluginResult *result = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK messageAsDictionary:status];
    [self.commandDelegate sendPluginResult:result callbackId:command.callbackId];
}

- (void)requestFocusStatusAuthorization:(CDVInvokedUrlCommand *)command
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (@available(iOS 15.0, *)) {
            INFocusStatusCenter *center = [INFocusStatusCenter defaultCenter];
            if (center.authorizationStatus == INFocusStatusAuthorizationStatusNotDetermined) {
                [center requestAuthorizationWithCompletionHandler:^(INFocusStatusAuthorizationStatus authorizationStatus) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self getFocusStatus:command];
                    });
                }];
                return;
            }
        }

        [self getFocusStatus:command];
    });
}

- (void)setAppBackgroundColor:(CDVInvokedUrlCommand *)command
{
    NSString* color = [[NSString stringWithFormat:@"%@", [command.arguments objectAtIndex:0]] lowercaseString];

    if ([color hasPrefix:@"#"]) {
        // Set main view color (the parent of webView)
        self.webView.superview.backgroundColor = [self colorFromHexString:color];
    }
}

- (void)hideKeyboardAccessoryBar:(CDVInvokedUrlCommand *)command
{
    BOOL hide = [[command.arguments objectAtIndex:0] boolValue];

    Method WKMethod = class_getInstanceMethod(NSClassFromString(WKClassString), @selector(inputAccessoryView));

    if (hide) {
        WKOriginalImp = method_getImplementation(WKMethod);

        IMP newImp = imp_implementationWithBlock(^(id _s) {
            return nil;
        });

        method_setImplementation(WKMethod, newImp);
    } else {
        method_setImplementation(WKMethod, WKOriginalImp);
    }
}

// Supports a four-byte hex value (ARGB)
// Note: this is different from the CSS color (RGBA)
- (UIColor *)colorFromHexString:(NSString*)hexString {
    // Validate format
    NSError* error = NULL;
    NSRegularExpression* regex = [NSRegularExpression regularExpressionWithPattern:@"^(#[0-9A-F]{3}|(0x|#)([0-9A-F]{2})?[0-9A-F]{6})$" options:NSRegularExpressionCaseInsensitive error:&error];
    NSUInteger countMatches = [regex numberOfMatchesInString:hexString options:0 range:NSMakeRange(0, [hexString length])];

    if (!countMatches) {
        return nil;
    }

    // #FAB to #FFAABB
    if ([hexString hasPrefix:@"#"] && [hexString length] == 4) {
        NSString* r = [hexString substringWithRange:NSMakeRange(1, 1)];
        NSString* g = [hexString substringWithRange:NSMakeRange(2, 1)];
        NSString* b = [hexString substringWithRange:NSMakeRange(3, 1)];
        hexString = [NSString stringWithFormat:@"#%@%@%@%@%@%@", r, r, g, g, b, b];
    }

    // #RRGGBB to 0xRRGGBB
    hexString = [hexString stringByReplacingOccurrencesOfString:@"#" withString:@"0x"];

    // 0xRRGGBB to 0xAARRGGBB
    if ([hexString hasPrefix:@"0x"] && [hexString length] == 8) {
        hexString = [@"0xFF" stringByAppendingString:[hexString substringFromIndex:2]];
    }

    // 0xAARRGGBB to int
    unsigned colorValue = 0;
    NSScanner *scanner = [NSScanner scannerWithString:hexString];
    if (![scanner scanHexInt:&colorValue]) {
        return nil;
    }

    // int to UIColor
    return [UIColor colorWithRed:((float)((colorValue & 0x00FF0000) >> 16)) / 255.0
                           green:((float)((colorValue & 0x0000FF00) >>  8)) / 255.0
                            blue:((float)((colorValue & 0x000000FF) >>  0)) / 255.0
                           alpha:((float)((colorValue & 0xFF000000) >> 24)) / 255.0];
}

- (void)keyboardDidShow: (NSNotification *) notif {
    NSLog(@"Keyboard: did show");

    int height = [self _getKeyboardHeight:notif];
    [self _updateFrame:height];
    NSString *js = [NSString stringWithFormat:@"cordova.plugins.iotumHelper.Keyboard.fireOnShow(%d);", height];
    [self.commandDelegate evalJs:js];
}

- (void)keyboardDidHide: (NSNotification *) notif {
    NSLog(@"Keyboard: did hide");

    [self.commandDelegate evalJs:@"cordova.plugins.iotumHelper.Keyboard.fireOnHide();"];
    [self _updateFrame:0];
}

- (void)keyboardWillShow: (NSNotification *) notif {
    NSLog(@"Keyboard: will show");
    [self _updateFrame:[self _getKeyboardHeight:notif]];
}

- (void)keyboardWillHide: (NSNotification *) notif {
    NSLog(@"Keyboard: will hide");
    [self _updateFrame:0];
}

- (int)_getKeyboardHeight: (NSNotification *) notif {
    NSValue *endFrameValue = [notif.userInfo objectForKey:UIKeyboardFrameEndUserInfoKey];
    if (!endFrameValue)
        return 0;

    CGSize rect = [endFrameValue CGRectValue].size;
    return rect.height;
}

- (void)_updateFrame: (int) height {
    NSLog(@"Keyboard: updating frame %d", height);
    UIWindow *currentWindow = self.viewController.view.window;
    CGSize size = currentWindow.bounds.size;
    CGPoint origin = self.webView.frame.origin;

    // Change the frame size to prevent the ScrollView from pushing the WebView up.
    [self.webView setFrame:CGRectMake(origin.x, origin.y, size.width - origin.x, size.height - origin.y - height)];
    if ([self.webView respondsToSelector:@selector(scrollView)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        UIScrollView *scrollView = [self.webView performSelector:@selector(scrollView)];
#pragma clang diagnostic pop
        [scrollView setContentInset:UIEdgeInsetsZero];
    }
}

- (void) log:(CDVInvokedUrlCommand*)command
{
    NSString* message = [command.arguments objectAtIndex:0];
    if (message != nil && [message length] > 0) {
        [self logMessage:message];
    }
}

- (void)logMessage:(NSString *)message
{
    NSLog(@"[IotumHelper]: %@", message);
}

@end
