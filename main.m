#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>

static NSString *const kMBUserAgent = @"Mozilla/5.0 (iPad; CPU OS 10_3_3 like Mac OS X) AppleWebKit/603.3.8 (KHTML, like Gecko) Version/10.0 Mobile/14G60 Safari/602.1";
static NSString *const kKeySubs = @"MB_Subs";
static NSString *const kKeyVodSites = @"MB_VodSites";
static NSString *const kKeyLives = @"MB_Lives";
static NSString *const kKeyHistory = @"MB_History";

#pragma mark - Helpers

static NSString *MBSafeStr(id val) {
    if (!val || val == [NSNull null]) return @"";
    if ([val isKindOfClass:[NSString class]]) return (NSString *)val;
    if ([val isKindOfClass:[NSNumber class]]) return [(NSNumber *)val stringValue];
    return @"";
}

static NSString *MBTrim(NSString *s) {
    if (!s) return @"";
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static BOOL MBIsDict(id v) {
    return [v isKindOfClass:[NSDictionary class]];
}

static BOOL MBIsArr(id v) {
    return [v isKindOfClass:[NSArray class]];
}

static NSString *MBURLEncodeQuery(NSString *str) {
    if (!str) return @"";
    NSMutableCharacterSet *allowed = [[NSCharacterSet URLQueryAllowedCharacterSet] mutableCopy];
    [allowed removeCharactersInString:@":/?#[]@!$&'()*+,;="];
    return [str stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

static NSURL *MBMakeSafeURL(NSString *raw) {
    NSString *trimmed = MBTrim(raw);
    if (trimmed.length == 0) return nil;
    NSURL *url = [NSURL URLWithString:trimmed];
    if (!url) {
        NSString *encoded = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLFragmentAllowedCharacterSet]];
        url = encoded ? [NSURL URLWithString:encoded] : nil;
    }
    return url;
}

static NSString *MBAppendQuery(NSString *baseURL, NSString *query) {
    NSString *clean = MBTrim(baseURL);
    if ([clean containsString:@"?"]) {
        if ([clean hasSuffix:@"?"] || [clean hasSuffix:@"&"]) {
            return [clean stringByAppendingString:query];
        }
        return [NSString stringWithFormat:@"%@&%@", clean, query];
    }
    return [NSString stringWithFormat:@"%@?%@", clean, query];
}

static NSString *MBDecodeDataToString(NSData *data) {
    if (!data || data.length == 0) return nil;
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!s) {
        NSStringEncoding gbk = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
        s = [[NSString alloc] initWithData:data encoding:gbk];
    }
    if (s && [s hasPrefix:@"\uFEFF"]) {
        s = [s substringFromIndex:1];
    }
    return s;
}

static NSString *MBStripJSONComments(NSString *input) {
    if (!input) return @"";
    NSUInteger len = input.length;
    NSMutableString *out = [NSMutableString stringWithCapacity:len];
    BOOL inString = NO;
    BOOL escaped = NO;
    NSUInteger i = 0;

    while (i < len) {
        unichar c = [input characterAtIndex:i];
        if (inString) {
            [out appendFormat:@"%C", c];
            if (escaped) {
                escaped = NO;
            } else if (c == '\\') {
                escaped = YES;
            } else if (c == '"') {
                inString = NO;
            }
            i++;
            continue;
        }

        if (c == '"') {
            inString = YES;
            [out appendFormat:@"%C", c];
            i++;
            continue;
        }

        if (c == '/' && i + 1 < len) {
            unichar next = [input characterAtIndex:i + 1];
            if (next == '/') {
                i += 2;
                while (i < len) {
                    unichar nc = [input characterAtIndex:i];
                    if (nc == '\n' || nc == '\r') break;
                    i++;
                }
                continue;
            }
            if (next == '*') {
                i += 2;
                while (i + 1 < len && !([input characterAtIndex:i] == '*' && [input characterAtIndex:i + 1] == '/')) {
                    i++;
                }
                i = (i + 1 < len) ? (i + 2) : len;
                continue;
            }
        }

        [out appendFormat:@"%C", c];
        i++;
    }
    return out;
}

static id MBParseJSONString(NSString *raw, NSError **outError) {
    if (!raw || raw.length == 0) return nil;
    NSString *cleaned = MBStripJSONComments(raw);
    if ([cleaned hasPrefix:@"\uFEFF"]) {
        cleaned = [cleaned substringFromIndex:1];
    }
    NSData *data = [cleaned dataUsingEncoding:NSUTF8StringEncoding];
    NSError *err = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (obj) return obj;

    // 兼容末尾多余逗号（例如 ,] 或 ,}）
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@",\\s*([}\\]])" options:0 error:nil];
    NSString *fixed = [re stringByReplacingMatchesInString:cleaned options:0 range:NSMakeRange(0, cleaned.length) withTemplate:@"$1"];
    data = [fixed dataUsingEncoding:NSUTF8StringEncoding];
    err = nil;
    obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (!obj && outError) *outError = err;
    return obj;
}

static NSString *MBStripHTML(NSString *html) {
    if (!html || html.length == 0) return @"";
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"<[^>]+>" options:0 error:nil];
    NSString *s = [re stringByReplacingMatchesInString:html options:0 range:NSMakeRange(0, html.length) withTemplate:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"&nbsp;" withString:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    s = [s stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"];
    s = [s stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"];
    s = [s stringByReplacingOccurrencesOfString:@"&quot;" withString:@"\""];
    return MBTrim(s);
}

static void MBShowAlert(UIViewController *vc, NSString *title, NSString *message) {
    if (!vc) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:ac animated:YES completion:nil];
    });
}

static void MBConfigurePopover(UIAlertController *ac, UIViewController *vc, UIBarButtonItem *barItem, UIView *sourceView, CGRect sourceRect) {
    UIPopoverPresentationController *pop = ac.popoverPresentationController;
    if (!pop) return;
    if (barItem) {
        pop.barButtonItem = barItem;
    } else if (sourceView) {
        pop.sourceView = sourceView;
        pop.sourceRect = sourceRect;
    } else {
        pop.sourceView = vc.view;
        pop.sourceRect = CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMidY(vc.view.bounds), 1, 1);
        pop.permittedArrowDirections = 0;
    }
}

static NSString *MBFriendlyNetError(NSError *error) {
    if (!error) return @"未知网络错误";
    if (error.code == -1200 || error.code == -1202) {
        return [NSString stringWithFormat:@"SSL/TLS 连接失败（%ld）。请确认已安装最新根证书，且目标网站未强制 TLS 1.3。", (long)error.code];
    }
    return error.localizedDescription ?: @"请求失败";
}

static void MBHTTPGet(NSString *urlString, NSString *userAgent, void(^completion)(NSData *data, NSError *error)) {
    NSURL *url = MBMakeSafeURL(urlString);
    if (!url) {
        NSError *e = [NSError errorWithDomain:@"MiniBox" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"链接格式不正确"}];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, e); });
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15.0];
    [req setValue:(userAgent.length > 0 ? userAgent : kMBUserAgent) forHTTPHeaderField:@"User-Agent"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                completion(nil, error);
                return;
            }
            NSHTTPURLResponse *httpResp = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            if (httpResp && httpResp.statusCode >= 400) {
                NSString *msg = [NSString stringWithFormat:@"服务器返回错误状态码：%ld", (long)httpResp.statusCode];
                NSError *e = [NSError errorWithDomain:@"MiniBox" code:httpResp.statusCode userInfo:@{NSLocalizedDescriptionKey: msg}];
                completion(nil, e);
                return;
            }
            completion(data, nil);
        });
    }] resume];
}

static NSArray<NSDictionary *> *MBLoadArray(NSString *key) {
    NSArray *arr = [[NSUserDefaults standardUserDefaults] arrayForKey:key];
    return arr ?: @[];
}

static void MBSaveArray(NSString *key, NSArray<NSDictionary *> *arr) {
    [[NSUserDefaults standardUserDefaults] setObject:(arr ?: @[]) forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static void MBAddHistory(NSString *title, NSString *subtitle, NSString *urlString, NSString *ua) {
    if (urlString.length == 0) return;
    NSMutableArray *list = [MBLoadArray(kKeyHistory) mutableCopy];
    for (NSInteger i = (NSInteger)list.count - 1; i >= 0; i--) {
        if ([MBSafeStr(list[i][@"url"]) isEqualToString:urlString]) {
            [list removeObjectAtIndex:i];
        }
    }
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"MM-dd HH:mm";
    NSDictionary *entry = @{
        @"title": title ?: @"未命名",
        @"subtitle": [NSString stringWithFormat:@"%@  %@", subtitle ?: @"", [df stringFromDate:[NSDate date]]],
        @"url": urlString,
        @"ua": ua ?: @""
    };
    [list insertObject:entry atIndex:0];
    while (list.count > 50) {
        [list removeLastObject];
    }
    MBSaveArray(kKeyHistory, list);
}

static void MBPlayStream(UIViewController *vc, NSString *title, NSString *subtitle, NSString *urlString, NSString *ua, BOOL saveHistory) {
    NSURL *url = MBMakeSafeURL(urlString);
    if (!url) {
        MBShowAlert(vc, @"无法播放", @"视频地址无效。");
        return;
    }
    if (saveHistory) {
        MBAddHistory(title, subtitle, urlString, ua);
    }
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    headers[@"User-Agent"] = (ua.length > 0 ? ua : kMBUserAgent);
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:@{@"AVURLAssetHTTPHeaderFieldsKey": headers}];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
    AVPlayerViewController *playerVC = [[AVPlayerViewController alloc] init];
    playerVC.player = player;
    [vc presentViewController:playerVC animated:YES completion:^{
        [player play];
    }];
}

static void MBShowStreamActions(UIViewController *vc, NSString *title, NSString *urlString, UIView *sourceView, CGRect sourceRect) {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:urlString preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"复制播放直链" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [UIPasteboard generalPasteboard].string = urlString;
        MBShowAlert(vc, @"已复制", @"直链已复制到剪贴板，可粘贴到 nPlayer / VLC 中播放。");
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"尝试用 nPlayer 打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSURL *npURL = MBMakeSafeURL([@"nplayer-" stringByAppendingString:MBTrim(urlString)]);
        if (!npURL) {
            MBShowAlert(vc, @"打开失败", @"无法构造 nPlayer 链接。");
            return;
        }
        [[UIApplication sharedApplication] openURL:npURL options:@{} completionHandler:^(BOOL success) {
            if (!success) {
                MBShowAlert(vc, @"未能拉起 nPlayer", @"请确认设备已安装 nPlayer，或改用“复制播放直链”。");
            }
        }];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    MBConfigurePopover(ac, vc, nil, sourceView, sourceRect);
    [vc presentViewController:ac animated:YES completion:nil];
}

static NSArray<NSDictionary *> *MBParseLiveText(NSString *text) {
    if (!text || text.length == 0) return @[];
    NSMutableArray *channels = [NSMutableArray array];
    NSArray<NSString *> *lines = [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSString *currentGroup = @"默认";
    NSString *pendingName = nil;

    for (NSString *rawLine in lines) {
        NSString *line = MBTrim(rawLine);
        if (line.length == 0) continue;

        if ([line hasPrefix:@"#EXTM3U"]) {
            continue;
        }
        if ([line hasPrefix:@"#EXTINF"]) {
            NSRange gRange = [line rangeOfString:@"group-title=\""];
            if (gRange.location != NSNotFound) {
                NSUInteger start = NSMaxRange(gRange);
                NSRange endRange = [line rangeOfString:@"\"" options:0 range:NSMakeRange(start, line.length - start)];
                if (endRange.location != NSNotFound) {
                    NSString *grp = MBTrim([line substringWithRange:NSMakeRange(start, endRange.location - start)]);
                    if (grp.length > 0) currentGroup = grp;
                }
            }
            NSRange comma = [line rangeOfString:@"," options:NSBackwardsSearch];
            if (comma.location != NSNotFound) {
                pendingName = MBTrim([line substringFromIndex:comma.location + 1]);
            }
            continue;
        }
        if ([line hasPrefix:@"#"]) {
            continue;
        }
        if ([line containsString:@",#genre#"]) {
            NSRange gr = [line rangeOfString:@",#genre#"];
            NSString *grp = MBTrim([line substringToIndex:gr.location]);
            if (grp.length > 0) currentGroup = grp;
            pendingName = nil;
            continue;
        }
        if ([line hasPrefix:@"http://"] || [line hasPrefix:@"https://"]) {
            [channels addObject:@{
                @"name": pendingName.length > 0 ? pendingName : @"未命名频道",
                @"group": currentGroup,
                @"url": line
            }];
            pendingName = nil;
            continue;
        }
        NSRange httpSep = [line rangeOfString:@",http://"];
        if (httpSep.location == NSNotFound) {
            httpSep = [line rangeOfString:@",https://"];
        }
        if (httpSep.location != NSNotFound) {
            NSString *chName = MBTrim([line substringToIndex:httpSep.location]);
            NSString *rhs = MBTrim([line substringFromIndex:httpSep.location + 1]);
            NSArray<NSString *> *urls = [rhs componentsSeparatedByString:@"#"];
            NSInteger idx = 0;
            for (NSString *u in urls) {
                NSString *cleanURL = MBTrim(u);
                if ([cleanURL hasPrefix:@"http://"] || [cleanURL hasPrefix:@"https://"]) {
                    NSString *display = (idx == 0) ? chName : [NSString stringWithFormat:@"%@ (备用%ld)", chName, (long)idx];
                    [channels addObject:@{
                        @"name": display.length > 0 ? display : @"未命名频道",
                        @"group": currentGroup,
                        @"url": cleanURL
                    }];
                    idx++;
                }
            }
            pendingName = nil;
        }
    }
    return channels;
}

#pragma mark - HistoryVC

@interface HistoryVC : UITableViewController
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *items;
@end

@implementation HistoryVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"观看历史";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain target:self action:@selector(clearAll)];
    self.items = [MBLoadArray(kKeyHistory) mutableCopy];
}

- (void)clearAll {
    if (self.items.count == 0) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"清空历史" message:@"确定要删除所有观看记录吗？" preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [self.items removeAllObjects];
        MBSaveArray(kKeyHistory, self.items);
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"HistCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.accessoryType = UITableViewCellAccessoryDetailButton;
    }
    NSDictionary *item = self.items[indexPath.row];
    cell.textLabel.text = MBSafeStr(item[@"title"]);
    cell.detailTextLabel.text = MBSafeStr(item[@"subtitle"]);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *item = self.items[indexPath.row];
    MBPlayStream(self, MBSafeStr(item[@"title"]), MBSafeStr(item[@"subtitle"]), MBSafeStr(item[@"url"]), MBSafeStr(item[@"ua"]), YES);
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *item = self.items[indexPath.row];
    CGRect rect = [tableView rectForRowAtIndexPath:indexPath];
    MBShowStreamActions(self, MBSafeStr(item[@"title"]), MBSafeStr(item[@"url"]), tableView, rect);
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        [self.items removeObjectAtIndex:indexPath.row];
        MBSaveArray(kKeyHistory, self.items);
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    }
}

@end

#pragma mark - LiveListVC

@interface LiveListVC : UITableViewController <UISearchBarDelegate>
@property (nonatomic, copy) NSString *sourceName;
@property (nonatomic, copy) NSString *sourceURL;
@property (nonatomic, copy) NSString *userAgent;
@property (nonatomic, strong) NSArray<NSDictionary *> *allChannels;
@property (nonatomic, strong) NSArray<NSDictionary *> *filteredChannels;
@property (nonatomic, strong) UISearchBar *searchBar;
@end

@implementation LiveListVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.sourceName ?: @"电视直播";
    self.allChannels = @[];
    self.filteredChannels = @[];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44)];
    self.searchBar.placeholder = @"筛选频道或分组";
    self.searchBar.delegate = self;
    self.tableView.tableHeaderView = self.searchBar;

    self.refreshControl = [[UIRefreshControl alloc] init];
    [self.refreshControl addTarget:self action:@selector(loadPlaylist) forControlEvents:UIControlEventValueChanged];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(loadPlaylist)];
    [self loadPlaylist];
}

- (void)loadPlaylist {
    [self.refreshControl beginRefreshing];
    __weak typeof(self) weakSelf = self;
    MBHTTPGet(self.sourceURL, self.userAgent, ^(NSData *data, NSError *error) {
        [weakSelf.refreshControl endRefreshing];
        if (error) {
            MBShowAlert(weakSelf, @"加载直播源失败", MBFriendlyNetError(error));
            return;
        }
        NSString *text = MBDecodeDataToString(data);
        NSArray *channels = MBParseLiveText(text);
        weakSelf.allChannels = channels;
        [weakSelf applyFilter:weakSelf.searchBar.text];
        if (channels.count == 0) {
            MBShowAlert(weakSelf, @"未解析到频道", @"请确认该地址是有效的 M3U 或 TVBox TXT 直播列表。");
        }
    });
}

- (void)applyFilter:(NSString *)keyword {
    NSString *kw = MBTrim(keyword);
    if (kw.length == 0) {
        self.filteredChannels = self.allChannels;
    } else {
        NSMutableArray *res = [NSMutableArray array];
        for (NSDictionary *ch in self.allChannels) {
            NSString *n = MBSafeStr(ch[@"name"]);
            NSString *g = MBSafeStr(ch[@"group"]);
            if ([n rangeOfString:kw options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [g rangeOfString:kw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [res addObject:ch];
            }
        }
        self.filteredChannels = res;
    }
    [self.tableView reloadData];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    [self applyFilter:searchText];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredChannels.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"LiveCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.accessoryType = UITableViewCellAccessoryDetailButton;
    }
    NSDictionary *ch = self.filteredChannels[indexPath.row];
    cell.textLabel.text = MBSafeStr(ch[@"name"]);
    cell.detailTextLabel.text = MBSafeStr(ch[@"group"]);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *ch = self.filteredChannels[indexPath.row];
    MBPlayStream(self, MBSafeStr(ch[@"name"]), @"直播", MBSafeStr(ch[@"url"]), self.userAgent, YES);
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *ch = self.filteredChannels[indexPath.row];
    CGRect rect = [tableView rectForRowAtIndexPath:indexPath];
    MBShowStreamActions(self, MBSafeStr(ch[@"name"]), MBSafeStr(ch[@"url"]), tableView, rect);
}

@end

#pragma mark - VodDetailVC

@interface VodDetailVC : UITableViewController
@property (nonatomic, copy) NSString *apiURL;
@property (nonatomic, copy) NSString *vodID;
@property (nonatomic, copy) NSString *vodTitle;
@property (nonatomic, strong) NSDictionary *vodInfo;
@property (nonatomic, strong) NSArray<NSString *> *lineNames;
@property (nonatomic, strong) NSArray<NSArray<NSDictionary *> *> *lineEpisodes;
@property (nonatomic, assign) NSInteger currentLine;
@end

@implementation VodDetailVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.vodTitle ?: @"详情";
    self.lineNames = @[];
    self.lineEpisodes = @[];
    self.currentLine = 0;
    [self loadDetail];
}

- (void)loadDetail {
    NSString *q = [NSString stringWithFormat:@"ac=detail&ids=%@", MBURLEncodeQuery(self.vodID)];
    NSString *url = MBAppendQuery(self.apiURL, q);
    __weak typeof(self) weakSelf = self;
    MBHTTPGet(url, nil, ^(NSData *data, NSError *error) {
        if (error) {
            MBShowAlert(weakSelf, @"加载详情失败", MBFriendlyNetError(error));
            return;
        }
        NSError *jErr = nil;
        id obj = MBParseJSONString(MBDecodeDataToString(data), &jErr);
        if (!MBIsDict(obj) || !MBIsArr(obj[@"list"]) || [(NSArray *)obj[@"list"] count] == 0) {
            MBShowAlert(weakSelf, @"解析失败", @"接口未返回有效的影片详情。");
            return;
        }
        NSDictionary *vod = obj[@"list"][0];
        if (!MBIsDict(vod)) return;
        weakSelf.vodInfo = vod;
        weakSelf.title = MBSafeStr(vod[@"vod_name"]).length > 0 ? MBSafeStr(vod[@"vod_name"]) : weakSelf.vodTitle;
        [weakSelf parseEpisodesFromVod:vod];
        [weakSelf.tableView reloadData];
    });
}

- (void)parseEpisodesFromVod:(NSDictionary *)vod {
    NSString *fromStr = MBSafeStr(vod[@"vod_play_from"]);
    NSString *urlStr = MBSafeStr(vod[@"vod_play_url"]);
    if (urlStr.length == 0) {
        self.lineNames = @[];
        self.lineEpisodes = @[];
        return;
    }
    NSArray<NSString *> *rawFroms = fromStr.length > 0 ? [fromStr componentsSeparatedByString:@"$$$"] : @[];
    NSArray<NSString *> *rawGroups = [urlStr componentsSeparatedByString:@"$$$"];
    NSMutableArray *names = [NSMutableArray array];
    NSMutableArray *groups = [NSMutableArray array];

    for (NSUInteger i = 0; i < rawGroups.count; i++) {
        NSString *gName = (i < rawFroms.count && MBTrim(rawFroms[i]).length > 0)
            ? MBTrim(rawFroms[i])
            : [NSString stringWithFormat:@"线路%lu", (unsigned long)(i + 1)];
        NSArray<NSString *> *rawItems = [rawGroups[i] componentsSeparatedByString:@"#"];
        NSMutableArray *eps = [NSMutableArray array];
        NSInteger epIdx = 1;
        for (NSString *rawItem in rawItems) {
            NSString *item = MBTrim(rawItem);
            if (item.length == 0) continue;
            NSRange sep = [item rangeOfString:@"$"];
            NSString *epTitle = nil;
            NSString *epURL = nil;
            if (sep.location != NSNotFound) {
                epTitle = MBTrim([item substringToIndex:sep.location]);
                epURL = MBTrim([item substringFromIndex:sep.location + 1]);
            } else if ([item hasPrefix:@"http://"] || [item hasPrefix:@"https://"]) {
                epTitle = [NSString stringWithFormat:@"第%ld集", (long)epIdx];
                epURL = item;
            }
            if (epURL.length > 0 && ([epURL hasPrefix:@"http://"] || [epURL hasPrefix:@"https://"])) {
                if (epTitle.length == 0) epTitle = [NSString stringWithFormat:@"第%ld集", (long)epIdx];
                [eps addObject:@{@"title": epTitle, @"url": epURL}];
                epIdx++;
            }
        }
        if (eps.count > 0) {
            [names addObject:gName];
            [groups addObject:eps];
        }
    }
    self.lineNames = names;
    self.lineEpisodes = groups;
    self.currentLine = 0;
}

- (void)switchLineFromRect:(CGRect)rect {
    if (self.lineNames.count <= 1) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"切换播放线路" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSUInteger i = 0; i < self.lineNames.count; i++) {
        NSString *label = [NSString stringWithFormat:@"%@（%lu集）%@", self.lineNames[i], (unsigned long)self.lineEpisodes[i].count, (i == (NSUInteger)self.currentLine ? @" ✓" : @"")];
        [ac addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            self.currentLine = (NSInteger)i;
            [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    MBConfigurePopover(ac, self, nil, self.tableView, rect);
    [self presentViewController:ac animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return self.vodInfo ? 2 : 0;
    if (self.currentLine < (NSInteger)self.lineEpisodes.count) {
        return self.lineEpisodes[self.currentLine].count;
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"影片信息";
    if (self.lineNames.count == 0) return @"剧集列表（未找到可直接播放的 HTTP 链接）";
    return [NSString stringWithFormat:@"剧集列表 - %@", self.lineNames[self.currentLine]];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0 && indexPath.row == 0) {
        return UITableViewAutomaticDimension;
    }
    return 44.0;
}

- (CGFloat)tableView:(UITableView *)tableView estimatedHeightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 80.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        static NSString *iid = @"InfoCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:iid];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:iid];
        }
        cell.accessoryType = UITableViewCellAccessoryNone;
        if (indexPath.row == 0) {
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.numberOfLines = 0;
            cell.textLabel.font = [UIFont systemFontOfSize:14];
            NSString *meta = [NSString stringWithFormat:@"%@ | %@ | %@", MBSafeStr(self.vodInfo[@"type_name"]), MBSafeStr(self.vodInfo[@"vod_year"]), MBSafeStr(self.vodInfo[@"vod_remarks"])];
            NSString *desc = MBStripHTML(MBSafeStr(self.vodInfo[@"vod_content"]));
            if (desc.length == 0) desc = @"暂无简介";
            cell.textLabel.text = [NSString stringWithFormat:@"%@\n\n%@", meta, desc];
        } else {
            cell.selectionStyle = (self.lineNames.count > 1) ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
            cell.textLabel.numberOfLines = 1;
            cell.textLabel.font = [UIFont boldSystemFontOfSize:15];
            if (self.lineNames.count == 0) {
                cell.textLabel.text = @"暂无可用线路";
            } else if (self.lineNames.count == 1) {
                cell.textLabel.text = [NSString stringWithFormat:@"当前线路：%@", self.lineNames[0]];
            } else {
                cell.textLabel.text = [NSString stringWithFormat:@"当前线路：%@（点此切换，共%lu条）", self.lineNames[self.currentLine], (unsigned long)self.lineNames.count];
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            }
        }
        return cell;
    }

    static NSString *eid = @"EpCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:eid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:eid];
        cell.accessoryType = UITableViewCellAccessoryDetailButton;
    }
    NSDictionary *ep = self.lineEpisodes[self.currentLine][indexPath.row];
    cell.textLabel.text = MBSafeStr(ep[@"title"]);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        if (indexPath.row == 1) {
            [self switchLineFromRect:[tableView rectForRowAtIndexPath:indexPath]];
        }
        return;
    }
    NSDictionary *ep = self.lineEpisodes[self.currentLine][indexPath.row];
    NSString *epTitle = MBSafeStr(ep[@"title"]);
    NSString *playTitle = [NSString stringWithFormat:@"%@ - %@", self.title ?: @"", epTitle];
    MBPlayStream(self, playTitle, self.lineNames[self.currentLine], MBSafeStr(ep[@"url"]), nil, YES);
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 1) return;
    NSDictionary *ep = self.lineEpisodes[self.currentLine][indexPath.row];
    CGRect rect = [tableView rectForRowAtIndexPath:indexPath];
    MBShowStreamActions(self, MBSafeStr(ep[@"title"]), MBSafeStr(ep[@"url"]), tableView, rect);
}

@end

#pragma mark - VodListVC

@interface VodListVC : UITableViewController <UISearchBarDelegate>
@property (nonatomic, copy) NSString *siteName;
@property (nonatomic, copy) NSString *apiURL;
@property (nonatomic, strong) NSArray<NSDictionary *> *categories;
@property (nonatomic, copy) NSString *currentTypeID;
@property (nonatomic, copy) NSString *currentKeyword;
@property (nonatomic, assign) NSInteger page;
@property (nonatomic, assign) NSInteger pageCount;
@property (nonatomic, assign) BOOL isLoading;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *items;
@property (nonatomic, strong) UISearchBar *searchBar;
@end

@implementation VodListVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.siteName ?: @"影视列表";
    self.categories = @[];
    self.currentTypeID = @"";
    self.currentKeyword = @"";
    self.page = 1;
    self.pageCount = 1;
    self.items = [NSMutableArray array];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44)];
    self.searchBar.placeholder = @"输入片名回车搜索";
    self.searchBar.delegate = self;
    self.searchBar.showsCancelButton = YES;
    self.tableView.tableHeaderView = self.searchBar;

    self.refreshControl = [[UIRefreshControl alloc] init];
    [self.refreshControl addTarget:self action:@selector(reloadFirstPage) forControlEvents:UIControlEventValueChanged];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"分类" style:UIBarButtonItemStylePlain target:self action:@selector(showCategories)];

    [self loadCategories];
    [self fetchPage:1 reset:YES];
}

- (void)loadCategories {
    NSString *url = MBAppendQuery(self.apiURL, @"ac=list");
    __weak typeof(self) weakSelf = self;
    MBHTTPGet(url, nil, ^(NSData *data, NSError *error) {
        if (error) return;
        id obj = MBParseJSONString(MBDecodeDataToString(data), nil);
        if (MBIsDict(obj) && MBIsArr(obj[@"class"])) {
            weakSelf.categories = obj[@"class"];
        }
    });
}

- (void)reloadFirstPage {
    [self fetchPage:1 reset:YES];
}

- (void)fetchPage:(NSInteger)pg reset:(BOOL)reset {
    if (self.isLoading) return;
    self.isLoading = YES;
    if (reset) {
        [self.refreshControl beginRefreshing];
    }

    NSString *query = nil;
    if (self.currentKeyword.length > 0) {
        query = [NSString stringWithFormat:@"ac=detail&wd=%@&pg=%ld", MBURLEncodeQuery(self.currentKeyword), (long)pg];
    } else if (self.currentTypeID.length > 0) {
        query = [NSString stringWithFormat:@"ac=videolist&t=%@&pg=%ld", MBURLEncodeQuery(self.currentTypeID), (long)pg];
    } else {
        query = [NSString stringWithFormat:@"ac=videolist&pg=%ld", (long)pg];
    }

    NSString *url = MBAppendQuery(self.apiURL, query);
    __weak typeof(self) weakSelf = self;
    MBHTTPGet(url, nil, ^(NSData *data, NSError *error) {
        weakSelf.isLoading = NO;
        [weakSelf.refreshControl endRefreshing];
        if (error) {
            MBShowAlert(weakSelf, @"请求失败", MBFriendlyNetError(error));
            return;
        }
        NSError *jErr = nil;
        id obj = MBParseJSONString(MBDecodeDataToString(data), &jErr);
        if (!MBIsDict(obj)) {
            MBShowAlert(weakSelf, @"解析失败", @"接口返回的不是合法 JSON（可能被拦截或需要升级）。");
            return;
        }
        NSArray *list = MBIsArr(obj[@"list"]) ? obj[@"list"] : @[];
        if (reset) [weakSelf.items removeAllObjects];
        for (id it in list) {
            if (MBIsDict(it)) [weakSelf.items addObject:it];
        }
        weakSelf.page = pg;
        NSInteger pc = [MBSafeStr(obj[@"pagecount"]) integerValue];
        weakSelf.pageCount = pc > 0 ? pc : pg;
        [weakSelf.tableView reloadData];
    });
}

- (void)showCategories {
    if (self.categories.count == 0) {
        MBShowAlert(self, @"暂无分类", @"该接口没有返回分类信息，可直接搜索或下拉浏览最新片源。");
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"选择分类" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"全部最新" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        self.currentTypeID = @"";
        self.currentKeyword = @"";
        self.searchBar.text = @"";
        self.title = self.siteName;
        [self fetchPage:1 reset:YES];
    }]];
    for (NSDictionary *cls in self.categories) {
        if (!MBIsDict(cls)) continue;
        NSString *tid = MBSafeStr(cls[@"type_id"]);
        NSString *tname = MBSafeStr(cls[@"type_name"]);
        if (tid.length == 0 || tname.length == 0) continue;
        [ac addAction:[UIAlertAction actionWithTitle:tname style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            self.currentTypeID = tid;
            self.currentKeyword = @"";
            self.searchBar.text = @"";
            self.title = tname;
            [self fetchPage:1 reset:YES];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    MBConfigurePopover(ac, self, self.navigationItem.rightBarButtonItem, nil, CGRectZero);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    self.currentKeyword = MBTrim(searchBar.text);
    self.currentTypeID = @"";
    self.title = self.currentKeyword.length > 0 ? [NSString stringWithFormat:@"搜索：%@", self.currentKeyword] : self.siteName;
    [self fetchPage:1 reset:YES];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    if (self.currentKeyword.length > 0) {
        searchBar.text = @"";
        self.currentKeyword = @"";
        self.title = self.siteName;
        [self fetchPage:1 reset:YES];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    BOOL hasMore = (self.items.count > 0 && self.page < self.pageCount);
    return self.items.count + (hasMore ? 1 : 0);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.items.count) {
        static NSString *mid = @"MoreCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:mid];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:mid];
            cell.textLabel.textAlignment = NSTextAlignmentCenter;
            cell.textLabel.textColor = [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0];
        }
        cell.textLabel.text = [NSString stringWithFormat:@"点击加载下一页（%ld/%ld）", (long)self.page, (long)self.pageCount];
        return cell;
    }

    static NSString *vid = @"VodCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:vid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:vid];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    NSDictionary *vod = self.items[indexPath.row];
    cell.textLabel.text = MBSafeStr(vod[@"vod_name"]);
    NSString *sub = [NSString stringWithFormat:@"%@  %@  %@", MBSafeStr(vod[@"type_name"]), MBSafeStr(vod[@"vod_year"]), MBSafeStr(vod[@"vod_remarks"])];
    cell.detailTextLabel.text = MBTrim(sub);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.items.count) {
        [self fetchPage:self.page + 1 reset:NO];
        return;
    }
    NSDictionary *vod = self.items[indexPath.row];
    VodDetailVC *detail = [[VodDetailVC alloc] initWithStyle:UITableViewStyleGrouped];
    detail.apiURL = self.apiURL;
    detail.vodID = MBSafeStr(vod[@"vod_id"]);
    detail.vodTitle = MBSafeStr(vod[@"vod_name"]);
    [self.navigationController pushViewController:detail animated:YES];
}

@end

#pragma mark - HomeVC

@interface HomeVC : UITableViewController
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *vodSites;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *lives;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *subs;
@end

@implementation HomeVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"MiniBox";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"历史" style:UIBarButtonItemStylePlain target:self action:@selector(openHistory)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(showAddMenu)];
    [self reloadStore];
}

- (void)reloadStore {
    self.vodSites = [MBLoadArray(kKeyVodSites) mutableCopy];
    self.lives = [MBLoadArray(kKeyLives) mutableCopy];
    self.subs = [MBLoadArray(kKeySubs) mutableCopy];
    [self.tableView reloadData];
}

- (void)openHistory {
    HistoryVC *vc = [[HistoryVC alloc] initWithStyle:UITableViewStylePlain];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showAddMenu {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"添加源" message:@"支持 TVBox JSON 订阅（仅提取 type:1 与直播源）、单一苹果CMS接口或 M3U/TXT 直播源" preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"添加 TVBox 订阅链接 (JSON)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self promptAddSubscription];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"添加单一苹果CMS 接口 (type:1)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self promptAddSingleVod];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"添加直播源 (M3U / TXT)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self promptAddSingleLive];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    MBConfigurePopover(ac, self, self.navigationItem.rightBarButtonItem, nil, CGRectZero);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptAddSubscription {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"添加 TVBox 订阅" message:@"输入包含 sites[] / lives[] 的明文 JSON 地址" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"名称（可留空）";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"https://example.com/tvbox.json";
        tf.keyboardType = UIKeyboardTypeURL;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"导入" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *name = MBTrim(ac.textFields[0].text);
        NSString *url = MBTrim(ac.textFields[1].text);
        if (url.length == 0) return;
        if (name.length == 0) name = @"TVBox 订阅";
        [self fetchAndImportSubName:name url:url];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)fetchAndImportSubName:(NSString *)subName url:(NSString *)subURL {
    __weak typeof(self) weakSelf = self;
    MBHTTPGet(subURL, nil, ^(NSData *data, NSError *error) {
        if (error) {
            MBShowAlert(weakSelf, @"导入失败", MBFriendlyNetError(error));
            return;
        }
        NSString *text = MBDecodeDataToString(data);
        NSError *jErr = nil;
        id obj = MBParseJSONString(text, &jErr);
        if (!MBIsDict(obj)) {
            MBShowAlert(weakSelf, @"无法解析 JSON", @"该链接可能经过加密/图片伪装，或不是标准的 TVBox JSON 文件。");
            return;
        }

        // 先移除同一订阅之前导入的旧记录
        for (NSInteger i = (NSInteger)weakSelf.vodSites.count - 1; i >= 0; i--) {
            if ([MBSafeStr(weakSelf.vodSites[i][@"fromSub"]) isEqualToString:subURL]) {
                [weakSelf.vodSites removeObjectAtIndex:i];
            }
        }
        for (NSInteger i = (NSInteger)weakSelf.lives.count - 1; i >= 0; i--) {
            if ([MBSafeStr(weakSelf.lives[i][@"fromSub"]) isEqualToString:subURL]) {
                [weakSelf.lives removeObjectAtIndex:i];
            }
        }

        NSInteger vodAdded = 0;
        if (MBIsArr(obj[@"sites"])) {
            for (id s in obj[@"sites"]) {
                if (!MBIsDict(s)) continue;
                NSInteger type = [MBSafeStr(s[@"type"]) integerValue];
                NSString *api = MBTrim(MBSafeStr(s[@"api"]));
                NSString *sname = MBTrim(MBSafeStr(s[@"name"]));
                if (type == 1 && ([api hasPrefix:@"http://"] || [api hasPrefix:@"https://"])) {
                    [weakSelf.vodSites addObject:@{
                        @"name": sname.length > 0 ? sname : api,
                        @"api": api,
                        @"fromSub": subURL
                    }];
                    vodAdded++;
                }
            }
        }

        NSInteger liveAdded = 0;
        if (MBIsArr(obj[@"lives"])) {
            for (id l in obj[@"lives"]) {
                if (!MBIsDict(l)) continue;
                NSString *lurl = MBTrim(MBSafeStr(l[@"url"]));
                NSString *lname = MBTrim(MBSafeStr(l[@"name"]));
                NSString *ua = MBTrim(MBSafeStr(l[@"ua"]));
                if ([lurl hasPrefix:@"http://"] || [lurl hasPrefix:@"https://"]) {
                    [weakSelf.lives addObject:@{
                        @"name": lname.length > 0 ? lname : @"直播源",
                        @"url": lurl,
                        @"ua": ua,
                        @"fromSub": subURL
                    }];
                    liveAdded++;
                }
            }
        }

        BOOL subExists = NO;
        for (NSDictionary *sub in weakSelf.subs) {
            if ([MBSafeStr(sub[@"url"]) isEqualToString:subURL]) {
                subExists = YES;
                break;
            }
        }
        if (!subExists) {
            [weakSelf.subs addObject:@{@"title": subName, @"url": subURL}];
        }

        MBSaveArray(kKeyVodSites, weakSelf.vodSites);
        MBSaveArray(kKeyLives, weakSelf.lives);
        MBSaveArray(kKeySubs, weakSelf.subs);
        [weakSelf.tableView reloadData];

        NSString *msg = (vodAdded == 0 && liveAdded == 0)
            ? @"未找到可直接使用的 type:1 影视接口或直播源（可能该订阅只含安卓 type:3 爬虫源）。"
            : [NSString stringWithFormat:@"已导入 %ld 个影视接口（type:1）和 %ld 个直播源。", (long)vodAdded, (long)liveAdded];
        MBShowAlert(weakSelf, @"导入完成", msg);
    });
}

- (void)promptAddSingleVod {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"添加苹果CMS接口" message:@"输入 type:1 的 API 地址（通常以 api.php/provide/vod 结尾）" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"名称";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"https://example.com/api.php/provide/vod/";
        tf.keyboardType = UIKeyboardTypeURL;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *name = MBTrim(ac.textFields[0].text);
        NSString *api = MBTrim(ac.textFields[1].text);
        if (api.length == 0) return;
        [self.vodSites addObject:@{
            @"name": name.length > 0 ? name : api,
            @"api": api,
            @"fromSub": @""
        }];
        MBSaveArray(kKeyVodSites, self.vodSites);
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptAddSingleLive {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"添加直播源" message:@"输入 M3U / TXT 直播列表链接" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"名称（如：央视卫视）";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"https://example.com/live.m3u";
        tf.keyboardType = UIKeyboardTypeURL;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *name = MBTrim(ac.textFields[0].text);
        NSString *url = MBTrim(ac.textFields[1].text);
        if (url.length == 0) return;
        [self.lives addObject:@{
            @"name": name.length > 0 ? name : @"直播源",
            @"url": url,
            @"ua": @"",
            @"fromSub": @""
        }];
        MBSaveArray(kKeyLives, self.lives);
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return [NSString stringWithFormat:@"影视接口 type:1（%lu）", (unsigned long)self.vodSites.count];
    if (section == 1) return [NSString stringWithFormat:@"电视直播源（%lu）", (unsigned long)self.lives.count];
    return [NSString stringWithFormat:@"已添加的订阅（点击可刷新，%lu）", (unsigned long)self.subs.count];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 2 && self.vodSites.count == 0 && self.lives.count == 0 && self.subs.count == 0) {
        return @"点击右上角「+」添加 TVBox 订阅、苹果CMS 接口或 M3U 直播源。左滑条目可删除。";
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return self.vodSites.count;
    if (section == 1) return self.lives.count;
    return self.subs.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"HomeCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    }
    if (indexPath.section == 0) {
        NSDictionary *s = self.vodSites[indexPath.row];
        cell.textLabel.text = MBSafeStr(s[@"name"]);
        cell.detailTextLabel.text = MBSafeStr(s[@"api"]);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 1) {
        NSDictionary *l = self.lives[indexPath.row];
        cell.textLabel.text = MBSafeStr(l[@"name"]);
        cell.detailTextLabel.text = MBSafeStr(l[@"url"]);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        NSDictionary *sub = self.subs[indexPath.row];
        cell.textLabel.text = MBSafeStr(sub[@"title"]);
        cell.detailTextLabel.text = MBSafeStr(sub[@"url"]);
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        NSDictionary *s = self.vodSites[indexPath.row];
        VodListVC *vc = [[VodListVC alloc] initWithStyle:UITableViewStylePlain];
        vc.siteName = MBSafeStr(s[@"name"]);
        vc.apiURL = MBSafeStr(s[@"api"]);
        [self.navigationController pushViewController:vc animated:YES];
    } else if (indexPath.section == 1) {
        NSDictionary *l = self.lives[indexPath.row];
        LiveListVC *vc = [[LiveListVC alloc] initWithStyle:UITableViewStylePlain];
        vc.sourceName = MBSafeStr(l[@"name"]);
        vc.sourceURL = MBSafeStr(l[@"url"]);
        vc.userAgent = MBSafeStr(l[@"ua"]);
        [self.navigationController pushViewController:vc animated:YES];
    } else {
        NSDictionary *sub = self.subs[indexPath.row];
        [self fetchAndImportSubName:MBSafeStr(sub[@"title"]) url:MBSafeStr(sub[@"url"])];
    }
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    if (indexPath.section == 0) {
        [self.vodSites removeObjectAtIndex:indexPath.row];
        MBSaveArray(kKeyVodSites, self.vodSites);
    } else if (indexPath.section == 1) {
        [self.lives removeObjectAtIndex:indexPath.row];
        MBSaveArray(kKeyLives, self.lives);
    } else {
        NSString *subURL = MBSafeStr(self.subs[indexPath.row][@"url"]);
        [self.subs removeObjectAtIndex:indexPath.row];
        for (NSInteger i = (NSInteger)self.vodSites.count - 1; i >= 0; i--) {
            if ([MBSafeStr(self.vodSites[i][@"fromSub"]) isEqualToString:subURL]) {
                [self.vodSites removeObjectAtIndex:i];
            }
        }
        for (NSInteger i = (NSInteger)self.lives.count - 1; i >= 0; i--) {
            if ([MBSafeStr(self.lives[i][@"fromSub"]) isEqualToString:subURL]) {
                [self.lives removeObjectAtIndex:i];
            }
        }
        MBSaveArray(kKeySubs, self.subs);
        MBSaveArray(kKeyVodSites, self.vodSites);
        MBSaveArray(kKeyLives, self.lives);
    }
    [self.tableView reloadData];
}

@end

#pragma mark - AppDelegate & main

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // 确保静音开关打开时播放视频仍有声音
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
    [[AVAudioSession sharedInstance] setActive:YES error:nil];

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    HomeVC *home = [[HomeVC alloc] initWithStyle:UITableViewStyleGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:home];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
