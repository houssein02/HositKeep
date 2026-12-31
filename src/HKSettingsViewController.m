#import "HKSettingsViewController.h"
#import "HKPreferences.h"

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

    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64.0;
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Table view

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.rows.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @"Fonctions";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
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
