#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

// Hàm hiển thị Popup để test
static void showTestAlert() {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Min Test" message:@"Tweak da load thanh cong!" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        
        // Tìm cửa sổ hiện tại theo cách mới của iOS 15+
        UIWindow *window = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (w.isKeyWindow) { window = w; break; }
                }
            }
            if (window) break;
        }
        
        if (window) {
            [window.rootViewController presentViewController:alert animated:YES completion:nil];
        }
    });
}

%ctor {
    // Ghi log ra file ngoài cùng để dễ tìm
    NSString *logPath = @"/var/mobile/Documents/tweak_loaded.txt";
    [@"Tweak da duoc load!" writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    
    // Đợi 3 giây sau khi game mở lên thì bật Popup
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        showTestAlert();
    });
}
