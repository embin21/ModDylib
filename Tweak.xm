#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

static UIWindow *testWindow = nil;

static void showTestWindow() {
    dispatch_async(dispatch_get_main_queue(), ^{
        // Tạo một cửa sổ nhỏ đè lên màn hình game
        testWindow = [[UIWindow alloc] initWithFrame:CGRectMake(50, 100, 150, 50)];
        testWindow.windowLevel = UIWindowLevelAlert + 1;
        testWindow.backgroundColor = [UIColor redColor];
        testWindow.layer.cornerRadius = 10;
        
        UILabel *lbl = [[UILabel alloc] initWithFrame:testWindow.bounds];
        lbl.text = @"MIN TEST OK";
        lbl.textColor = [UIColor whiteColor];
        lbl.textAlignment = NSTextAlignmentCenter;
        lbl.font = [UIFont boldSystemFontOfSize:16];
        [testWindow addSubview:lbl];
        
        testWindow.hidden = NO;
    });
}

%ctor {
    // Ghi log vào thẳng thư mục Documents của app game
    NSString *docDir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *logPath = [docDir stringByAppendingPathComponent:@"tweak_loaded.txt"];
    [@"Tweak da duoc load!" writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    
    // Đợi 2 giây rồi hiện cửa sổ đỏ
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        showTestWindow();
    });
}
