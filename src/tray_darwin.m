/**
 * @file src/tray_darwin.m
 * @brief System tray implementation for macOS.
 */
// standard includes
#include <string.h>

// lib includes
#include <Cocoa/Cocoa.h>
#include <UserNotifications/UserNotifications.h>

// local includes
#include "tray.h"

/**
 * @class AppDelegate
 * @brief The application delegate that handles menu actions.
 */
@interface AppDelegate: NSObject <NSApplicationDelegate>
/**
 * @brief Callback function for menu item actions.
 * @param sender The object that sent the action message.
 * @return void
 */
- (IBAction)menuCallback:(id)sender;
@end

@interface TrayNotificationDelegate: NSObject <UNUserNotificationCenterDelegate>
@end

@implementation AppDelegate {
}

- (IBAction)menuCallback:(id)sender {
  struct tray_menu *m = [[sender representedObject] pointerValue];
  if (m != NULL && m->cb != NULL) {
    m->cb(m);
  }
}

@end

static void (*notificationCallback)(void);

@implementation TrayNotificationDelegate

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions options))completionHandler {
  (void) center;
  (void) notification;
  if (completionHandler != nil) {
    completionHandler(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionSound);
  }
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {
  (void) center;
  (void) response;
  if (notificationCallback != NULL) {
    notificationCallback();
  }
  if (completionHandler != nil) {
    completionHandler();
  }
}

@end

static NSApplication *app;
static NSStatusBar *statusBar;
static NSStatusItem *statusItem;
static TrayNotificationDelegate *notificationDelegate;

static NSMenu *_tray_menu(struct tray_menu *m) {
  NSMenu *menu = [[NSMenu alloc] init];
  [menu setAutoenablesItems:FALSE];

  for (; m != NULL && m->text != NULL; m++) {
    if (strcmp(m->text, "-") == 0) {
      [menu addItem:[NSMenuItem separatorItem]];
    } else {
      NSMenuItem *menuItem = [[NSMenuItem alloc]
        initWithTitle:[NSString stringWithUTF8String:m->text]
               action:@selector(menuCallback:)
        keyEquivalent:@""];
      [menuItem setEnabled:(m->disabled ? FALSE : TRUE)];
      [menuItem setState:(m->checked ? 1 : 0)];
      [menuItem setRepresentedObject:[NSValue valueWithPointer:m]];
      [menu addItem:menuItem];
      if (m->submenu != NULL) {
        [menu setSubmenu:_tray_menu(m->submenu) forItem:menuItem];
      }
    }
  }
  return menu;
}

int tray_init(struct tray *tray) {
  AppDelegate *delegate = [[AppDelegate alloc] init];
  app = [NSApplication sharedApplication];
  [app setDelegate:delegate];
  [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
  notificationDelegate = [[TrayNotificationDelegate alloc] init];
  UNUserNotificationCenter *notificationCenter = [UNUserNotificationCenter currentNotificationCenter];
  [notificationCenter setDelegate:notificationDelegate];
  [notificationCenter requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound)
                                    completionHandler:^(__unused BOOL granted, __unused NSError *error) {
                                    }];
  statusBar = [NSStatusBar systemStatusBar];
  statusItem = [statusBar statusItemWithLength:NSVariableStatusItemLength];
  tray_update(tray);
  return 0;
}

int tray_loop(int blocking) {
  NSDate *until = (blocking ? [NSDate distantFuture] : [NSDate distantPast]);
  NSEvent *event = [app nextEventMatchingMask:ULONG_MAX
                                    untilDate:until
                                       inMode:[NSString stringWithUTF8String:"kCFRunLoopDefaultMode"]
                                      dequeue:TRUE];
  if (event) {
    [app sendEvent:event];
  }
  return 0;
}

void tray_update(struct tray *tray) {
  NSImage *image = [[NSImage alloc] initWithContentsOfFile:[NSString stringWithUTF8String:tray->icon]];
  if (image != nil) {
    NSSize size = NSMakeSize(16, 16);
    [image setSize:size];
    [image setTemplate:YES];
    statusItem.button.title = @"";
    statusItem.button.image = image;
  } else {
    statusItem.button.image = nil;
    statusItem.button.title = @"A";
  }
  [statusItem setMenu:_tray_menu(tray->menu)];

  if (tray->notification_title != NULL && tray->notification_text != NULL) {
    notificationCallback = tray->notification_cb;

    UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
    content.title = [NSString stringWithUTF8String:tray->notification_title];
    content.body = [NSString stringWithUTF8String:tray->notification_text];
    content.sound = [UNNotificationSound defaultSound];

    NSString *requestIdentifier = [[NSUUID UUID] UUIDString];
    UNNotificationRequest *request =
      [UNNotificationRequest requestWithIdentifier:requestIdentifier
                                           content:content
                                           trigger:nil];
    [[UNUserNotificationCenter currentNotificationCenter]
      addNotificationRequest:request
       withCompletionHandler:^(__unused NSError *error) {
       }];
  }
}

void tray_exit(void) {
  if (statusItem != nil) {
    [statusBar removeStatusItem:statusItem];
    statusItem = nil;
  }
  UNUserNotificationCenter *notificationCenter = [UNUserNotificationCenter currentNotificationCenter];
  [notificationCenter removeAllPendingNotificationRequests];
  [notificationCenter removeAllDeliveredNotifications];
  [notificationCenter setDelegate:nil];
  notificationDelegate = nil;
  notificationCallback = NULL;
}
