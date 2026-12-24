//
//  MPTestAutotypePermissionRequest.m
//  MacPassTests
//
//  MacPass asks macOS for the permissions autotype needs, but only for the missing ones.
//  A recording doctor replaces the shared one, so no test triggers a system dialog.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>

#import "MPAutotypeDaemon.h"
#import "MPAutotypeDoctor.h"
#import "MPAutotypeDoctorReportViewController.h"

@interface MPAutotypeDaemon (MPTestPrivate)
@property (nonatomic, assign) BOOL enabled;
@end

@interface MPTestRecordingDoctor : MPAutotypeDoctor
@property (assign) BOOL accessibilityGranted;
@property (assign) BOOL screenRecordingGranted;
@property (strong) NSMutableArray<NSString *> *calls;
@end

@implementation MPTestRecordingDoctor

- (instancetype)init {
  self = [super init];
  if(self) {
    _calls = [[NSMutableArray alloc] init];
  }
  return self;
}
- (BOOL)hasAccessibiltyPermissions:(NSError *__autoreleasing *)error { return self.accessibilityGranted; }
- (BOOL)hasScreenRecordingPermissions:(NSError *__autoreleasing *)error { return self.screenRecordingGranted; }
- (void)requestAccessibilityPermission { [self.calls addObject:@"request accessibility"]; }
- (void)requestScreenRecordingPermission { [self.calls addObject:@"request screen recording"]; }
- (void)openAccessibiltyPreferences { [self.calls addObject:@"open accessibility settings"]; }

@end

/* a doctor without a window server */
@interface MPTestBlindDoctor : MPAutotypeDoctor
@property (assign) NSUInteger screenshotCount;
@end

@implementation MPTestBlindDoctor
- (CFArrayRef)copyOnScreenWindowList { return NULL; }
- (CGImageRef)createPermissionScreenshot { self.screenshotCount += 1; return NULL; }
@end

@interface MPTestAutotypePermissionRequest : XCTestCase

@property (strong) MPTestRecordingDoctor *doctor;
@property (assign) IMP originalDefaultDoctor;

@end

@implementation MPTestAutotypePermissionRequest

- (void)setUp {
  [super setUp];
  self.doctor = [[MPTestRecordingDoctor alloc] init];
  MPTestRecordingDoctor *doctor = self.doctor;
  Method method = class_getClassMethod(MPAutotypeDoctor.class, @selector(defaultDoctor));
  self.originalDefaultDoctor = method_setImplementation(method, imp_implementationWithBlock(^MPAutotypeDoctor *(id receiver) {
    return doctor;
  }));
}

- (void)tearDown {
  Method method = class_getClassMethod(MPAutotypeDoctor.class, @selector(defaultDoctor));
  IMP replacement = method_setImplementation(method, self.originalDefaultDoctor);
  imp_removeBlock(replacement);
  self.doctor = nil;
  [super tearDown];
}

- (void)_drainMainQueue {
  XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
  dispatch_async(dispatch_get_main_queue(), ^{
    [drained fulfill];
  });
  [self waitForExpectations:@[drained] timeout:5];
}

#pragma mark Doctor

- (void)testRequestsBothMissingPermissions {
  [self.doctor requestMissingAutotypePermissions];
  XCTAssertEqualObjects(self.doctor.calls, (@[@"request accessibility", @"request screen recording"]));
}

- (void)testRequestsOnlyTheMissingPermission {
  self.doctor.accessibilityGranted = YES;
  [self.doctor requestMissingAutotypePermissions];
  XCTAssertEqualObjects(self.doctor.calls, @[@"request screen recording"]);

  [self.doctor.calls removeAllObjects];
  self.doctor.accessibilityGranted = NO;
  self.doctor.screenRecordingGranted = YES;
  [self.doctor requestMissingAutotypePermissions];
  XCTAssertEqualObjects(self.doctor.calls, @[@"request accessibility"]);
}

- (void)testRequestsNothingIfAllPermissionsAreGranted {
  self.doctor.accessibilityGranted = YES;
  self.doctor.screenRecordingGranted = YES;
  [self.doctor requestMissingAutotypePermissions];
  XCTAssertEqualObjects(self.doctor.calls, @[]);
}

- (void)testMissingWindowListCountsAsMissingPermission {
  if(@available(macOS 10.15, *)) {
    NSError *error;
    XCTAssertFalse([[[MPTestBlindDoctor alloc] init] hasScreenRecordingPermissions:&error]);
    XCTAssertNotNil(error);
  }
}

- (void)testMissingScreenshotDoesNotCrash {
  if(@available(macOS 10.15, *)) {
    MPTestBlindDoctor *doctor = [[MPTestBlindDoctor alloc] init];
    [doctor requestScreenRecordingPermission];
    XCTAssertEqual(doctor.screenshotCount, 1);
  }
}

#pragma mark Daemon

- (void)testEnablingGlobalAutotypeRequestsMissingPermissions {
  MPAutotypeDaemon *daemon = MPAutotypeDaemon.defaultDaemon;
  BOOL wasEnabled = daemon.enabled;

  daemon.enabled = NO;
  [self _drainMainQueue];
  XCTAssertEqualObjects(self.doctor.calls, @[], @"Disabling should not request anything");

  daemon.enabled = YES;
  [self _drainMainQueue];
  XCTAssertEqualObjects(self.doctor.calls, (@[@"request accessibility", @"request screen recording"]));

  daemon.enabled = wasEnabled;
}

#pragma mark Report

- (void)testAccessibilityButtonAlwaysOpensSettingsAndRequestsWhileMissing {
  MPAutotypeDoctorReportViewController *report = [[MPAutotypeDoctorReportViewController alloc] init];
  [report openAccessibiltyPreferences:nil];
  XCTAssertEqualObjects(self.doctor.calls, (@[@"request accessibility", @"open accessibility settings"]));

  [self.doctor.calls removeAllObjects];
  self.doctor.accessibilityGranted = YES;
  [report openAccessibiltyPreferences:nil];
  XCTAssertEqualObjects(self.doctor.calls, @[@"open accessibility settings"]);
}

@end
