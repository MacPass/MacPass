//
//  MPTestLocalization.m
//  MacPassTests
//
//  Checks that the German Localizable.strings contains every key of the English one.
//  A missing key is shown as the raw key in the UI (e.g. TOUCHID_PERSISTENT_KEY_STORAGE in the lock screen menu).
//

#import <XCTest/XCTest.h>

#import "MPDocument.h"

@interface MPTestLocalization : XCTestCase

@end

@implementation MPTestLocalization

- (NSDictionary<NSString *, NSString *> *)_localizableStringsForLocalization:(NSString *)localization {
  NSBundle *appBundle = [NSBundle bundleForClass:MPDocument.class];
  NSURL *url = [appBundle URLForResource:@"Localizable" withExtension:@"strings" subdirectory:nil localization:localization];
  XCTAssertNotNil(url, @"Localizable.strings for %@ should be in the app bundle", localization);
  if(!url) {
    return @{};
  }
  NSDictionary *strings = [NSDictionary dictionaryWithContentsOfURL:url];
  XCTAssertNotNil(strings, @"Localizable.strings for %@ should be readable", localization);
  return strings ?: @{};
}

- (void)testGermanContainsAllEnglishKeys {
  NSDictionary *english = [self _localizableStringsForLocalization:@"en"];
  NSDictionary *german = [self _localizableStringsForLocalization:@"de"];
  XCTAssertGreaterThan(english.count, 0);

  NSMutableSet *missing = [NSMutableSet setWithArray:english.allKeys];
  [missing minusSet:[NSSet setWithArray:german.allKeys]];
  NSArray *sortedMissing = [missing.allObjects sortedArrayUsingSelector:@selector(compare:)];
  XCTAssertEqual(sortedMissing.count, 0, @"German Localizable.strings is missing: %@", [sortedMissing componentsJoinedByString:@", "]);
}

- (void)testGermanTouchIdStorageModes {
  /* the Touch ID popup button of the lock screen shows these three, see -[MPPasswordInputController viewDidLoad] */
  NSDictionary *german = [self _localizableStringsForLocalization:@"de"];
  for(NSString *key in @[@"TOUCHID_DISABLED", @"TOUCHID_TRANSIENT_KEY_STORAGE", @"TOUCHID_PERSISTENT_KEY_STORAGE"]) {
    NSString *value = german[key];
    XCTAssertNotNil(value, @"%@ should be translated", key);
    XCTAssertNotEqualObjects(value, key, @"%@ should not be the raw key", key);
    XCTAssertTrue([value containsString:@"Touch ID"], @"%@ should name Touch ID: %@", key, value);
  }
}

@end
