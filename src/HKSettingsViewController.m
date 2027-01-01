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
    // Diagnostic ciblé : seulement les classes avec sélecteurs utiles ou
    // méthodes contenant un mot-clé suppression/expiration/vue unique/
    // capture. Avant : liste triée plafonnée à 120, presque tout en
    // lignes inutiles, les classes utiles hors liste.
    NSArray<NSString *> *keywords = @[
        @"remove", @"delete", @"ephemeral", @"vanish", @"viewonce",
        @"replay", @"screenshot", @"expire", @"disappear", @"viewmode",
        @"applythread", @"didendplayback", @"didbeginplayback",
        @"seen", @"afterseen", @"afterread", @"timetolive",
        @"retention", @"lifetime", @"countdown", @"messagetimer",
        @"timedmessage"];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    for (unsigned int i = 0; classes && i < count; i++) {
        const char *raw = class_getName(classes[i]);
        if (!raw) continue;
        if (!strstr(raw, "Direct") && strcmp(raw, "MDCoreDelta") != 0 &&
            !strstr(raw, "MDCore")) continue;
        NSMutableArray<NSString *> *useful = [NSMutableArray array];
        for (int pass = 0; pass < 2; pass++) {
            Class target = pass ? object_getClass(classes[i]) : classes[i];
            unsigned int methodCount = 0;
            Method *methods = class_copyMethodList(target, &methodCount);
            for (unsigned int j = 0; methods && j < methodCount; j++) {
                NSString *name = NSStringFromSelector(method_getName(methods[j]));
                NSString *lower = [name lowercaseString];
                for (NSString *keyword in keywords) {
                    if ([lower containsString:keyword]) {
                        [useful addObject:(pass
                            ? [NSString stringWithFormat:@"+%@", name] : name)];
                        break;
                    }
                }
            }
            if (methods) free(methods);
        }
        NSString *className = [NSString stringWithUTF8String:raw];
        NSString *classLower = [className lowercaseString];
        BOOL keyClass = [classLower containsString:@"disappearing"] ||
            [classLower containsString:@"ephemeral"] ||
            [classLower containsString:@"vanish"] ||
            [classLower containsString:@"viewonce"] ||
            [classLower containsString:@"expir"] ||
            [classLower containsString:@"retention"] ||
            [classLower containsString:@"lifetime"];
        if (!useful.count && !keyClass) continue;
        [lines addObject:[NSString stringWithFormat:@"%@\n%@",
            className,
            useful.count ? [useful componentsJoinedByString:@", "]
                         : @"(classe clé, aucune méthode mot-clé)"]];
    }
    if (classes) free(classes);
    NSArray<NSString *> *sorted = [lines sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    // État des hooks d'abord : classes clés présentes et appels
    // réellement interceptés, sans donnée de conversation.
    [result addObject:HKHookActivitySummary()];
    [result addObject:[NSString stringWithFormat:
        @"%lu classes utiles — bouton Copier en haut à gauche, colle le texte dans le chat",
        (unsigned long)sorted.count]];
    NSUInteger limit = sorted.count < 400 ? sorted.count : 400;
    for (NSUInteger i = 0; i < limit; i++) [result addObject:sorted[i]];
    if (!sorted.count) {
        [result addObject:@"Aucune classe utile chargée\nOuvre tes messages, reviens ici, copie"];
    }
    return result;
}

- (void)copyDiagnostic:(UIBarButtonItem *)sender {
    [UIPasteboard generalPasteboard].string =
        [self.diagnosticLines componentsJoinedByString:@"\n\n"];
    sender.title = @"Copié ✓";
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"HositKeep";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self
                                                      action:@selector(closeTapped)];
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"Copier"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(copyDiagnostic:)];

    self.rows = @[
        [HKSettingRow rowWithTitle:@"Garder les messages éphémères"
                          subtitle:@"Éphémères, supprimés et tous minuteurs de disparition (après lecture, 24 h et autres durées) : ils restent affichés pour toi"
                               key:HKPrefKeepEphemeralMessages],
        [HKSettingRow rowWithTitle:@"Garder photos et vidéos vue unique"
                          subtitle:@"Tu peux les revoir, elles ne disparaissent pas après ouverture"
                               key:HKPrefKeepViewOnceMedia],
        [HKSettingRow rowWithTitle:@"Sans alerte capture d'écran"
                          subtitle:@"Instagram n'envoie pas d'alerte quand tu fais une capture"
                               key:HKPrefDisableScreenshotAlert],
        [HKSettingRow rowWithTitle:@"Mode sûr"
                          subtitle:@"Activé (conseillé) : hooks seulement après connexion, classes connues seulement. Désactivé : balayage large, risque de fermeture"
                               key:HKPrefSafeMode],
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
        return @"Ouvre d'abord tes messages Instagram, puis reviens ici, "
               @"touche Copier en haut à gauche et colle le texte dans le "
               @"chat. Aucune donnée envoyée par l'application.";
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
