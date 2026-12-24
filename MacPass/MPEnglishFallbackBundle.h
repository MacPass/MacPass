//
//  MPEnglishFallbackBundle.h
//  MacPass
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Bundle that returns the English string if the current language does not contain a key.
/// NSBundle returns the raw key in this case, e.g. TOUCHID_DISABLED, because every language has a table of its own.
@interface MPEnglishFallbackBundle : NSBundle

/// Turns the main bundle into a fallback bundle, so every NSLocalizedString() in MacPass falls back to English.
/// Call it once at launch, before any string is used.
+ (void)installAsMainBundle;

/// The string of bundle, else the string of fallbackBundle, else the key.
+ (NSString *)localizedStringForKey:(NSString *)key table:(NSString * _Nullable)table inBundle:(NSBundle *)bundle fallbackBundle:(NSBundle * _Nullable)fallbackBundle;

@end

NS_ASSUME_NONNULL_END
