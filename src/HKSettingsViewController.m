#import "HKSettingsViewController.h"
#import "HKPreferences.h"
#import <objc/runtime.h>
#import <stdlib.h>
#import <string.h>

@interface HKSettingRow : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *defaultsKey;
+ (instancetype)rowWithTitle:(NSString *)title
                    subtitle:(NSString *)subtitle
                         key:(NSString *)key;
@end

@implementation HKSettingRow
+ (instancetype)rowWithTitle:(NSString *)title
                    subtitle:(NSString *)subtitle
                         key:(NSString *)key {
    HKSettingRow *row = [[HKSettingRow alloc] init];
    row.title = title;
    row.subtitle = subtitle;
    row.defaultsKey = key;
    return row;
}
@end

@interface HKSettingsViewController ()
@property (nonatomic, strong) NSArray<HKSettingRow *> *rows;
@property (nonatomic, strong) NSArray<NSString *> *diagnosticLines;
@end

@implementation HKSettingsViewController

+ (void)presentFromWindow:(UIWindow *)window {
    UIWindow *targetWindow = window;
    if (!targetWindow) {
        for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *candidate in ((UIWindowScene *)scene).windows) {
                if (candidate.isKeyWindow) { targetWindow = candidate; break; }
            }
            if (targetWindow) break;
        }
    }

    UIViewController *presenter = targetWindow.rootViewController;
    while (presenter.presentedViewController) {
        presenter = presenter.presentedViewController;
    }
    if (!presenter) {
        NSLog(@"[HositKeep] Settings: no presenter found, ignoring long press");
        return;
    }
    if ([presenter isKindOfClass:[UINavigationController class]] &&
        [((UINavigationController *)presenter).topViewController
            isKindOfClass:[HKSettingsViewController class]]) {
        return; // already open
    }

    HKSettingsViewController *settings =
        [[HKSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav =
        [[UINavigationController alloc] initWithRootViewController:settings];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:nav animated:YES completion:nil];
}


// Diagnostic intégré, sans réseau : classes Direct déjà chargées et
// sélecteurs connus présents, pour capture d'écran de Hosit (Instagram 460,
// aucune source publique ne donne ses classes fermées RyukGram/Regram).
- (NSArray<NSString *> *)buildDiagnosticLines {
    NSArray<NSString *> *selectors = @[
        @"removeItemWithMessageId:", @"removeMessageWithMessageId:",
        @"viewMode", @"_applyThreadUpdates:",
        @"_applyThreadUpdates:appliedInMemoryBlock:",
        @"_applyThreadUpdates:completion:",
        @"_applyThreadUpdates:completion:userAccess:",
        @"matchAddMessageDelta:deleteThreadDelta:createReactionDelta:deleteMessageDelta:deleteReactionDelta:",
        @"removeMessageWithClientContext:", @"removeMessageWithServerId:",
        @"removeMessage:", @"removeMessageWithId:",
        @"removeMessageWithId:fromThreadId:",
        @"removeMessageWithServerId:fromThreadId:",
        @"visualMessageViewerController:didDetectScreenshotForVisualMessage:atIndex:",
        @"visualMessageViewerController:didBeginPlaybackForVisualMessage:atIndex:",
        @"visualMessageViewerController:didEndPlaybackForVisualMessage:atIndex:mediaCurrentTime:forNavType:"];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    for (unsigned int i = 0; classes && i < count; i++) {
        const char *raw = class_getName(classes[i]);
        if (!raw) continue;
        BOOL relevant = strstr(raw, "Direct") || strcmp(raw, "MDCoreDelta") == 0;
        if (!relevant) continue;
        NSMutableArray<NSString *> *present = [NSMutableArray array];
        for (NSString *name in selectors) {
            SEL sel = NSSelectorFromString(name);
            if (class_getInstanceMethod(classes[i], sel) ||
                class_getClassMethod(classes[i], sel)) {
                [present addObject:name];
            }
        }
        BOOL keyClass = strstr(raw, "Applicator") || strstr(raw, "VisualMessage") ||
            strstr(raw, "MessageUpdate") || strstr(raw, "Iris") ||
            strstr(raw, "PublishedMessage") || strstr(raw, "DirectCache") ||
            strstr(raw, "ThreadDelta") || strcmp(raw, "MDCoreDelta") == 0;
        if (!present.count && !keyClass) continue;
        [lines addObject:[NSString stringWithFormat:@"%@\n%@",
            [NSString stringWithUTF8String:raw],
            present.count ? [present componentsJoinedByString:@", "]
                          : @"aucun sélecteur connu"]];
        if (lines.count >= 120) break;
    }
    if (classes) free(classes);
    if (!lines.count) {
        [lines addObject:@"Aucune classe Direct chargée\nOuvre tes messages, reviens ici, capture"];
    }
    return [lines sortedArrayUsingSelector:@selector(compare:)];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"HositKeep";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self
                                                      action:@selector(closeTapped)];

    self.rows = @[
        [HKSettingRow rowWithTitle:@"Garder les messages éphémères"
                          subtitle:@"Les messages éphémères et supprimés restent affichés pour toi"
                               key:HKPrefKeepEphemeralMessages],
        [HKSettingRow rowWithTitle:@"Garder photos et vidéos vue unique"
                          subtitle:@"Tu peux les revoir, elles ne disparaissent pas après ouverture"
                               key:HKPrefKeepViewOnceMedia],
        [HKSettingRow rowWithTitle:@"Sans alerte capture d'écran"
                          subtitle:@"Instagram n'envoie pas d'alerte quand tu fais une capture"
                               key:HKPrefDisableScreenshotAlert],
    ];

    self.diagnosticLines = [self buildDiagnosticLines];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64.0;
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Table view

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)self.rows.count
                        : (NSInteger)self.diagnosticLines.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"Fonctions" : @"Diagnostic Instagram (capture à envoyer)";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) {
        return @"Ouvre d'abord tes messages Instagram, puis reviens ici et "
               @"envoie une capture de cette liste. Aucune donnée envoyée "
               @"par l'application.";
    }
    return @"Active ou désactive chaque fonction. Le changement est immédiat, "
           @"sans redémarrer Instagram. Réglages : appui long sur le bouton "
           @"profil en bas à droite.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const reuseID = @"HKSettingCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                      reuseIdentifier:reuseID];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
        [toggle addTarget:self
                   action:@selector(switchChanged:)
         forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }

    if (indexPath.section == 1) {
        cell.accessoryView = nil;
        cell.textLabel.text = self.diagnosticLines[(NSUInteger)indexPath.row];
        cell.textLabel.numberOfLines = 0;
        cell.detailTextLabel.text = nil;
        return cell;
    }
    if (![cell.accessoryView isKindOfClass:[UISwitch class]]) {
        UISwitch *toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
        [toggle addTarget:self action:@selector(switchChanged:)
         forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }
    HKSettingRow *row = self.rows[(NSUInteger)indexPath.row];
    cell.textLabel.text = row.title;
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.text = row.subtitle;
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];

    UISwitch *toggle = (UISwitch *)cell.accessoryView;
    toggle.tag = indexPath.row;
    toggle.accessibilityLabel = row.title;
    [toggle setOn:[[HKPreferences sharedPreferences] boolForKey:row.defaultsKey]
         animated:NO];
    return cell;
}

- (void)switchChanged:(UISwitch *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)self.rows.count) return;
    HKSettingRow *row = self.rows[(NSUInteger)sender.tag];
    [[HKPreferences sharedPreferences] setBool:sender.isOn forKey:row.defaultsKey];
    NSLog(@"[HositKeep] %@ = %@", row.defaultsKey, sender.isOn ? @"ON" : @"OFF");
}

@end
