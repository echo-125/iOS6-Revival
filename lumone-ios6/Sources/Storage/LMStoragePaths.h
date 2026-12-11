#import <Foundation/Foundation.h>

// Single source of truth for every filesystem path the app uses. No other
// module may build a path string itself. Every path is namespaced with
// "lumone" so an accidental read of the legacy app's data is impossible to miss.
@interface LMStoragePaths : NSObject

+ (instancetype)shared;

- (NSString *)libraryDirectory;
- (NSString *)cachesDirectory;
- (NSString *)applicationSupportDirectory;

- (NSString *)sessionFilePath;
// Pre-P2 Lumone v1.0.0 wrote the session into the bare Application Support
// directory. Exposed only so LMSessionStore can probe/archive it; never used
// as the live session path.
- (NSString *)legacySessionFilePath;
// Optional data-partition CA bundle override; when present and non-empty it is
// preferred over the .app-embedded bundle (R12 hot-swap entry point).
- (NSString *)caBundleOverridePath;
- (NSString *)queueFilePath;
- (NSString *)playlistsCacheFilePath;
- (NSString *)cloudCacheFilePath;
- (NSString *)localMusicCacheFilePath;
- (NSString *)lyricsCacheDirectory;
- (NSString *)localLyricsDirectory;
- (NSString *)logFilePath;

// Creates every directory the app writes into. Safe to call repeatedly.
- (BOOL)ensureDirectories:(NSError **)error;

// True only when every path we expose contains "lumone" and none contains
// the legacy identifier. This is the coexistence guard, asserted at startup.
- (BOOL)verifyIsolation;

// Human-readable one-line-per-path report, for the log and the self-test.
- (NSString *)isolationReport;

@end
