//
//  MPEnglishFallbackBundle.m
//  MacPass
//

#import "MPEnglishFallbackBundle.h"

#import <objc/runtime.h>

/* must not have instance variables, the class of an existing NSBundle is changed to it */
@implementation MPEnglishFallbackBundle

+ (void)installAsMainBundle {
  NSBundle *mainBundle = NSBundle.mainBundle;
  if(object_getClass(mainBundle) == NSBundle.class) {
    object_setClass(mainBundle, self);
  }
}

+ (NSBundle *)_englishBundle {
  static NSBundle *englishBundle;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSString *path = [NSBundle.mainBundle pathForResource:@"en" ofType:@"lproj"];
    englishBundle = path ? [NSBundle bundleWithPath:path] : nil;
  });
  return englishBundle;
}

+ (NSString *)localizedStringForKey:(NSString *)key table:(NSString *)table inBundle:(NSBundle *)bundle fallbackBundle:(NSBundle *)fallbackBundle {
  /* NSBundle returns value if it does not contain the key, and the key if value is empty */
  NSString *fallback = [fallbackBundle localizedStringForKey:key value:nil table:table];
  return [bundle localizedStringForKey:key value:fallback table:table];
}

- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)tableName {
  /* NSLocalizedString() passes an empty value. Leave callers alone that bring a default of their own */
  if(key && value.length == 0) {
    value = [[MPEnglishFallbackBundle _englishBundle] localizedStringForKey:key value:nil table:tableName];
  }
  return [super localizedStringForKey:key value:value table:tableName];
}

@end
