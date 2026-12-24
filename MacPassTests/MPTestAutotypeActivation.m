//
//  MPTestAutotypeActivation.m
//  MacPassTests
//
//  Autotype brings the target application to front before it types. Every request has to finish exactly once:
//  when the target is activated, when it cannot be activated, or when it does not come to front in time.
//  A request that stays pending types into the target whenever the user activates it later.
//
//  The Dock is the target: it is always running and never front most. -activateWithOptions: is disabled and the
//  activation notifications are posted by the tests, so no application is really activated.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>

#import "MPAutotypeContext.h"
#import "MPAutotypeDaemon.h"
#import "MPAutotypeEnvironment.h"

@interface MPAutotypeDaemon (MPTestPrivate)
- (BOOL)_orderApplicationToFront:(pid_t)processIdentifier completionHandler:(void (^)(BOOL success))completionHandler;
@end

@interface MPTestAutotypeActivation : XCTestCase

@property (strong) NSRunningApplication *target;
@property (strong) NSRunningApplication *otherApplication;
@property (assign) IMP originalActivate;
@property (assign) NSUInteger activateCount;

@end

@implementation MPTestAutotypeActivation

- (void)setUp {
  [super setUp];
  self.target = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"].firstObject;
  XCTAssertNotNil(self.target);
  self.otherApplication = NSRunningApplication.currentApplication;

  __weak MPTestAutotypeActivation *welf = self;
  Method method = class_getInstanceMethod(NSRunningApplication.class, @selector(activateWithOptions:));
  self.originalActivate = method_setImplementation(method, imp_implementationWithBlock(^BOOL(id receiver, NSApplicationActivationOptions options) {
    welf.activateCount += 1;
    return YES;
  }));
}

- (void)tearDown {
  Method method = class_getInstanceMethod(NSRunningApplication.class, @selector(activateWithOptions:));
  imp_removeBlock(method_setImplementation(method, self.originalActivate));
  [super tearDown];
}

- (void)_postActivationOf:(NSRunningApplication *)application {
  [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceDidActivateApplicationNotification
                                                                object:NSWorkspace.sharedWorkspace
                                                              userInfo:@{ NSWorkspaceApplicationKey: application }];
}

- (void)_runMainLoopFor:(NSTimeInterval)seconds {
  XCTestExpectation *elapsed = [self expectationWithDescription:@"time elapsed"];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    [elapsed fulfill];
  });
  [self waitForExpectations:@[elapsed] timeout:seconds + 5];
}

- (void)testActivationOfTargetFinishesOnce {
  NSMutableArray<NSNumber *> *results = [[NSMutableArray alloc] init];
  BOOL isFrontmost = [MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:self.target.processIdentifier completionHandler:^(BOOL success) {
    [results addObject:@(success)];
  }];
  XCTAssertFalse(isFrontmost);
  XCTAssertEqual(self.activateCount, 1);
  XCTAssertEqualObjects(results, @[], @"Nothing should happen before the target is activated");

  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(results, @[@YES]);

  /* neither another activation nor the timeout may finish the request again */
  [self _postActivationOf:self.target];
  [self _runMainLoopFor:2.5];
  XCTAssertEqualObjects(results, @[@YES]);
}

- (void)testEveryRequestHasItsOwnRetry {
  for(NSUInteger request = 1; request <= 3; request++) {
    NSMutableArray<NSNumber *> *results = [[NSMutableArray alloc] init];
    self.activateCount = 0;
    [MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:self.target.processIdentifier completionHandler:^(BOOL success) {
      [results addObject:@(success)];
    }];
    [self _postActivationOf:self.otherApplication];
    XCTAssertEqualObjects(results, @[], @"Request %lu should retry once", request);
    XCTAssertEqual(self.activateCount, 2, @"Request %lu should activate the target again", request);
    [self _postActivationOf:self.target];
    XCTAssertEqualObjects(results, @[@YES], @"Request %lu", request);
  }
}

- (void)testRequestFailsAfterTheRetry {
  NSMutableArray<NSNumber *> *results = [[NSMutableArray alloc] init];
  [MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:self.target.processIdentifier completionHandler:^(BOOL success) {
    [results addObject:@(success)];
  }];
  [self _postActivationOf:self.otherApplication];
  [self _postActivationOf:self.otherApplication];
  XCTAssertEqualObjects(results, @[@NO]);
  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(results, @[@NO], @"A failed request must not type later");
}

- (void)testRequestIsCanceledIfTheTargetDoesNotComeToFrontInTime {
  NSMutableArray<NSNumber *> *results = [[NSMutableArray alloc] init];
  [MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:self.target.processIdentifier completionHandler:^(BOOL success) {
    [results addObject:@(success)];
  }];
  [self _runMainLoopFor:2.5];
  XCTAssertEqualObjects(results, @[@NO]);
  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(results, @[@NO], @"A canceled request must not type later");
}

- (void)testTargetThatIsNotRunningFailsAtOnce {
  /* a process that has already exited */
  NSTask *task = [[NSTask alloc] init];
  task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/true"];
  XCTAssertTrue([task launchAndReturnError:nil]);
  [task waitUntilExit];

  NSMutableArray<NSNumber *> *results = [[NSMutableArray alloc] init];
  BOOL isFrontmost = [MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:task.processIdentifier completionHandler:^(BOOL success) {
    [results addObject:@(success)];
  }];
  XCTAssertFalse(isFrontmost);
  XCTAssertEqualObjects(results, @[@NO]);
}

/*
 The activation notification can arrive before NSWorkspace.frontmostApplication is updated. The commands have to run
 on the notification, and no second activation may be requested. Here frontmostApplication is never the Dock.
 */
- (void)testActivationRunsTheCommandsWithoutASecondRequest {
  MPAutotypeEnvironment *environment = [MPAutotypeEnvironment environmentWithTargetApplication:self.target entry:nil overrideSequence:nil];
  /* the Dock has no regular window, so the environment does not pick up its pid */
  [environment setValue:@(self.target.processIdentifier) forKey:@"pid"];
  XCTAssertEqual(environment.pid, self.target.processIdentifier);
  MPAutotypeContext *context = [[MPAutotypeContext alloc] init];

  __block NSUInteger executed = 0;
  SEL execute = NSSelectorFromString(@"_executeCommandsForContext:environment:");
  Method method = class_getInstanceMethod(MPAutotypeDaemon.class, execute);
  XCTAssertTrue(method != NULL);
  if(method == NULL) {
    return;
  }
  IMP original = method_setImplementation(method, imp_implementationWithBlock(^(id receiver, MPAutotypeContext *c, MPAutotypeEnvironment *e) {
    executed += 1;
  }));

  SEL run = NSSelectorFromString(@"_runAutotypeWithEnvironment:forContext:");
  void (*runAutotype)(id, SEL, id, id) = (void (*)(id, SEL, id, id))[MPAutotypeDaemon.defaultDaemon methodForSelector:run];
  runAutotype(MPAutotypeDaemon.defaultDaemon, run, environment, context);
  XCTAssertEqual(executed, 0, @"Nothing should be typed before the target is activated");
  [self _postActivationOf:self.target];
  XCTAssertEqual(executed, 1);
  XCTAssertEqual(self.activateCount, 1, @"The target should not be activated a second time");
  [self _postActivationOf:self.target];
  XCTAssertEqual(executed, 1, @"A later activation must not type again");

  imp_removeBlock(method_setImplementation(method, original));
}

@end
