//
//  MPTestLocalizedStringFallback.m
//  MacPassTests
//
//  A key that is missing in the current language shows the English text, not the raw key.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>

#import "MPDocument.h"
#import "MPEnglishFallbackBundle.h"
#import "MPSecurityPreferencesController.h"

@interface MPTestLocalizedStringFallback : XCTestCase

@end

@implementation MPTestLocalizedStringFallback

- (NSBundle *)_bundleForLocalization:(NSString *)localization {
  NSString *path = [[NSBundle bundleForClass:MPDocument.class] pathForResource:localization ofType:@"lproj"];
  XCTAssertNotNil(path, @"%@", localization);
  return [NSBundle bundleWithPath:path];
}

- (NSDictionary<NSString *, NSString *> *)_stringsForLocalization:(NSString *)localization {
  NSURL *url = [[self _bundleForLocalization:localization] URLForResource:@"Localizable" withExtension:@"strings"];
  NSMutableDictionary *strings = [NSMutableDictionary dictionaryWithContentsOfURL:url];
  /* plural rules take precedence over the plain string */
  NSURL *pluralURL = [[self _bundleForLocalization:localization] URLForResource:@"Localizable" withExtension:@"stringsdict"];
  NSDictionary<NSString *, NSDictionary *> *plurals = pluralURL ? [NSDictionary dictionaryWithContentsOfURL:pluralURL] : @{};
  for(NSString *key in plurals) {
    strings[key] = plurals[key][@"NSStringLocalizedFormatKey"];
  }
  return strings;
}

- (void)testEveryLanguageShowsItsOwnOrTheEnglishText {
  NSBundle *english = [self _bundleForLocalization:@"en"];
  NSDictionary *englishStrings = [self _stringsForLocalization:@"en"];
  XCTAssertGreaterThan(englishStrings.count, 0);

  NSUInteger fallbackCount = 0;
  for(NSString *localization in [NSBundle bundleForClass:MPDocument.class].localizations) {
    if([localization isEqualToString:@"Base"]) {
      continue;
    }
    NSBundle *bundle = [self _bundleForLocalization:localization];
    NSDictionary *strings = [self _stringsForLocalization:localization];
    for(NSString *key in englishStrings) {
      NSString *own = strings[key];
      fallbackCount += own ? 0 : 1;
      XCTAssertEqualObjects([MPEnglishFallbackBundle localizedStringForKey:key table:nil inBundle:bundle fallbackBundle:english], own ?: englishStrings[key], @"%@ in %@", key, localization);
    }
  }
  NSLog(@"English fallback used %lu times", fallbackCount);
}

- (void)testMissingKeyFallsBackToEnglish {
  /* a folder without any strings is a language without translations */
  NSURL *folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
  XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]);
  NSBundle *empty = [NSBundle bundleWithURL:folder];
  XCTAssertNotNil(empty);
  NSString *expected = [self _stringsForLocalization:@"en"][@"SECURITY_PREFERENCES"];
  XCTAssertNotNil(expected);
  XCTAssertEqualObjects([MPEnglishFallbackBundle localizedStringForKey:@"SECURITY_PREFERENCES" table:nil inBundle:empty fallbackBundle:[self _bundleForLocalization:@"en"]], expected);
  XCTAssertEqualObjects([MPEnglishFallbackBundle localizedStringForKey:@"MP_TEST_UNKNOWN_KEY" table:nil inBundle:empty fallbackBundle:[self _bundleForLocalization:@"en"]], @"MP_TEST_UNKNOWN_KEY");
  [NSFileManager.defaultManager removeItemAtURL:folder error:nil];
}

- (void)testFallbackKeepsTheEnglishPluralRules {
  NSURL *folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
  XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]);
  NSBundle *english = [self _bundleForLocalization:@"en"];
  NSString *format = [MPEnglishFallbackBundle localizedStringForKey:@"PICKED_%ld_CHARACTERS" table:nil inBundle:[NSBundle bundleWithURL:folder] fallbackBundle:english];
  NSString *expected = [english localizedStringForKey:@"PICKED_%ld_CHARACTERS" value:nil table:nil];
  NSString *one = [NSString localizedStringWithFormat:format, 1L];
  NSString *three = [NSString localizedStringWithFormat:format, 3L];
  NSString *expectedOne = [NSString localizedStringWithFormat:expected, 1L];
  NSString *expectedThree = [NSString localizedStringWithFormat:expected, 3L];
  XCTAssertEqualObjects(one, expectedOne);
  XCTAssertEqualObjects(three, expectedThree);
  XCTAssertFalse([one containsString:@"%"], @"%@", one);
  XCTAssertTrue([three containsString:@"3"], @"%@", three);
  [NSFileManager.defaultManager removeItemAtURL:folder error:nil];
}

- (void)testMainBundleNeverReturnsARawKey {
  /* only covers the language the tests run in, use -testLanguage for another one */
  NSDictionary *english = [self _stringsForLocalization:@"en"];
  for(NSString *key in english) {
    if([english[key] isEqualToString:key]) {
      continue;
    }
    XCTAssertNotEqualObjects([NSBundle.mainBundle localizedStringForKey:key value:@"" table:nil], key);
  }
}

- (void)testOwnDefaultValueIsKept {
  XCTAssertEqualObjects([NSBundle.mainBundle localizedStringForKey:@"MP_TEST_UNKNOWN_KEY" value:@"default" table:nil], @"default");
  XCTAssertEqualObjects([NSBundle.mainBundle localizedStringForKey:@"MP_TEST_UNKNOWN_KEY" value:@"" table:nil], @"MP_TEST_UNKNOWN_KEY");
}

- (void)testApplicationCodeUsesTheFallback {
  /* simulate a main bundle without the key, NSBundle then returns the value it was given or the key */
  Method method = class_getInstanceMethod(NSBundle.class, @selector(localizedStringForKey:value:table:));
  typedef NSString *(*LookupFunction)(id, SEL, NSString *, NSString *, NSString *);
  SEL selector = @selector(localizedStringForKey:value:table:);
  LookupFunction original = (LookupFunction)method_getImplementation(method);
  IMP replacement = imp_implementationWithBlock(^NSString *(NSBundle *receiver, NSString *key, NSString *value, NSString *table) {
    if(receiver == NSBundle.mainBundle) {
      return value.length > 0 ? value : key;
    }
    return original(receiver, selector, key, value, table);
  });
  method_setImplementation(method, replacement);
  NSString *label = [[MPSecurityPreferencesController alloc] init].label;
  method_setImplementation(method, (IMP)original);
  imp_removeBlock(replacement);

  XCTAssertEqualObjects(label, [self _stringsForLocalization:@"en"][@"SECURITY_PREFERENCES"]);
}

@end
