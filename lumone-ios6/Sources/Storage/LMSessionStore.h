#import <Foundation/Foundation.h>

extern NSString *const kLMSessionDidExpireNotification;

// Persists eapi cookies, device_id, and user profile in the App sandbox
// (Library/Application Support/lumone/lumone_session.json, chmod 0600).
// Keychain is intentionally avoided because ldid -S pseudo-signing causes
// errSecMissingEntitlement (-25243) on iOS 6.
//
// Path policy (P2-0): the session file path is owned exclusively by
// LMStoragePaths. This class never builds a path string itself.
@interface LMSessionStore : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly, copy) NSString *sessionFilePath;
@property (nonatomic, readonly, copy) NSString *deviceId;
@property (nonatomic, readonly, copy) NSString *uid;
@property (nonatomic, readonly, copy) NSString *nickname;
@property (nonatomic, readonly, copy) NSString *avatarUrl;
@property (nonatomic, readonly) BOOL loggedIn;
@property (nonatomic, readonly) BOOL sessionExpired;
// Schema version persisted alongside the payload (currently 1).
@property (nonatomic, readonly) NSInteger schemaVersion;

- (NSDictionary *)cookiesSnapshot;
- (NSString *)cookieHeaderWithExtra:(NSDictionary *)extra;

- (void)absorbSetCookieHeadersFromResponse:(NSHTTPURLResponse *)response forURL:(NSURL *)url;
// Multi-value variant for LNKResponse.setCookieHeaders: preserves duplicate
// cookie names (the headers dictionary cannot).
- (void)absorbSetCookieValues:(NSArray *)values forURL:(NSURL *)url;
- (void)ingestCookies:(NSDictionary *)cookies;
- (void)setProfileDictionary:(NSDictionary *)profile;
- (void)markSessionExpired;
- (void)clearSessionExpired;
- (void)clearAuthentication;
// Alias used by the auth/provider layer to drop the session on logout.
- (void)invalidate;

// Reloads from disk (useful if an external test harness updates session.json).
- (void)reloadFromDisk;

#pragma mark - Legacy (pre-P2 Lumone v1.0.0) session migration
// The old build wrote to the bare Application Support directory. These helpers
// let P2-3 probe that cookie set over a real HTTPS call before deciding to
// import it. Nothing here auto-imports: the caller must invoke an action
// explicitly after probing. The legacy file is never deleted, only renamed to
// "<name>.legacy.bak".
- (NSString *)legacySessionFilePath;
- (BOOL)hasLegacySession;
// Imports cookies/device/profile from the legacy file into the new path
// (schemaVersion=1), then renames the legacy file to *.legacy.bak.
- (BOOL)migrateLegacySession:(NSError **)error;
// Renames the legacy file to *.legacy.bak without importing anything.
- (BOOL)archiveLegacySessionWithoutImporting:(NSError **)error;

#pragma mark - Test-only (in-memory, never persisted)
// Swaps the live cookie set in memory only (no disk write) and returns the
// previous snapshot, for constructing an invalid-cookie 301 probe. Restore with
// -restoreCookiesSnapshot: afterwards.
- (NSDictionary *)temporarilyReplaceCookies:(NSDictionary *)replacement;
- (void)restoreCookiesSnapshot:(NSDictionary *)snapshot;
// Removes cookies written by P2-0 autotest (lumone_a/lumone_b) so they never
// pollute a real user session.
- (void)purgeTestCookies;

@end
