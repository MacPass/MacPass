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
#import "MPAutotypeDoctor.h"
#import "MPAutotypeEnvironment.h"
#import "MPDocument.h"

@interface MPAutotypeDaemon (MPTestPrivate)
- (BOOL)_orderApplicationToFront:(pid_t)processIdentifier completionHandler:(void (^)(BOOL success))completionHandler;
- (void)_runAutotypeWithEnvironment:(MPAutotypeEnvironment *)environment;
@end

/* stands in for an open document */
@interface MPTestAutotypeDocument : NSObject
@property (assign) BOOL encrypted;
@property (copy) NSArray *windowControllers;
- (void)showWindows;
@end

@implementation MPTestAutotypeDocument
- (void)showWindows {}
@end

@interface MPTestAutotypeActivation : XCTestCase

@property (strong) NSRunningApplication *target;
@property (strong) NSRunningApplication *otherApplication;
@property (assign) IMP originalActivate;
@property (assign) NSUInteger activateCount;
@property (strong) NSMutableArray<void (^)(void)> *restoreBlocks;
@property (copy) NSArray *openDocuments;
/* environments of the autotype runs that would have typed */
@property (strong) NSMutableArray<MPAutotypeEnvironment *> *typedEnvironments;

@end

@implementation MPTestAutotypeActivation

- (void)setUp {
  [super setUp];
  self.target = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"].firstObject;
  XCTAssertNotNil(self.target);
  self.otherApplication = NSRunningApplication.currentApplication;
  self.restoreBlocks = [[NSMutableArray alloc] init];

  __weak MPTestAutotypeActivation *welf = self;
  Method method = class_getInstanceMethod(NSRunningApplication.class, @selector(activateWithOptions:));
  self.originalActivate = method_setImplementation(method, imp_implementationWithBlock(^BOOL(id receiver, NSApplicationActivationOptions options) {
    welf.activateCount += 1;
    return YES;
  }));
}

- (void)tearDown {
  for(void (^restore)(void) in self.restoreBlocks.reverseObjectEnumerator) {
    restore();
  }
  self.restoreBlocks = nil;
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

- (void)_replace:(SEL)selector ofClass:(Class)class withBlock:(id)block {
  Method method = class_getInstanceMethod(class, selector);
  XCTAssertTrue(method != NULL, @"%@ is missing", NSStringFromSelector(selector));
  if(method == NULL) {
    return;
  }
  IMP original = method_setImplementation(method, imp_implementationWithBlock(block));
  [self.restoreBlocks addObject:^{
    imp_removeBlock(method_setImplementation(method, original));
  }];
}

/* everything around a request is replaced: no permissions needed, nothing is typed, shown or activated */
- (void)_prepareAutotypeRequests {
  self.typedEnvironments = [[NSMutableArray alloc] init];
  __weak MPTestAutotypeActivation *welf = self;
  [self _replace:@selector(hasNecessaryAutotypePermissions) ofClass:MPAutotypeDoctor.class withBlock:^BOOL(id receiver) {
    return YES;
  }];
  [self _replace:@selector(deliverNotification:) ofClass:NSUserNotificationCenter.class withBlock:^(id receiver, NSUserNotification *notification) {}];
  [self _replace:@selector(activateIgnoringOtherApps:) ofClass:NSApplication.class withBlock:^(id receiver, BOOL flag) {}];
  [self _replace:@selector(mainWindow) ofClass:NSApplication.class withBlock:^NSWindow *(id receiver) {
    return nil;
  }];
  [self _replace:@selector(orderedDocuments) ofClass:NSApplication.class withBlock:^NSArray *(id receiver) {
    return welf.openDocuments;
  }];
  [self _replace:NSSelectorFromString(@"_autotypeContextForDocuments:withEnvironment:") ofClass:MPAutotypeDaemon.class withBlock:^MPAutotypeContext *(id receiver, NSArray *documents, MPAutotypeEnvironment *environment) {
    return [[MPAutotypeContext alloc] init];
  }];
  [self _replace:NSSelectorFromString(@"_executeCommandsForContext:environment:") ofClass:MPAutotypeDaemon.class withBlock:^(id receiver, MPAutotypeContext *context, MPAutotypeEnvironment *environment) {
    [welf.typedEnvironments addObject:environment];
  }];
}

- (MPAutotypeEnvironment *)_requestAutotypeForPid:(pid_t)pid {
  MPAutotypeEnvironment *environment = [MPAutotypeEnvironment environmentWithTargetApplication:nil entry:nil overrideSequence:nil];
  [environment setValue:@(pid) forKey:@"pid"];
  [MPAutotypeDaemon.defaultDaemon _runAutotypeWithEnvironment:environment];
  return environment;
}

- (void)_unlock:(MPTestAutotypeDocument *)document {
  document.encrypted = NO;
  self.openDocuments = @[document];
  [NSNotificationCenter.defaultCenter postNotificationName:MPDocumentDidUnlockDatabaseNotification object:document];
}

/* documents: the open documents while the shortcut is pressed */
- (void)_checkRepeatedShortcutWithDocuments:(NSArray *)documents unlocking:(MPTestAutotypeDocument *)document {
  self.openDocuments = documents;
  [self _requestAutotypeForPid:self.target.processIdentifier];
  [self _requestAutotypeForPid:self.target.processIdentifier];
  MPAutotypeEnvironment *latest = [self _requestAutotypeForPid:self.target.processIdentifier];
  /* a shortcut pressed while MacPass is in front is ignored and must not drop the request */
  [self _requestAutotypeForPid:NSRunningApplication.currentApplication.processIdentifier];
  XCTAssertEqual(self.activateCount, 0, @"Nothing should happen before the database is unlocked");

  [self _unlock:document];
  XCTAssertEqual(self.activateCount, 1, @"One activation for all requests");
  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(self.typedEnvironments, @[latest]);

  /* neither another activation nor another unlock may type again */
  [self _postActivationOf:self.target];
  [self _unlock:document];
  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(self.typedEnvironments, @[latest]);

  /* the next request works as usual */
  document.encrypted = YES;
  self.openDocuments = documents;
  MPAutotypeEnvironment *next = [self _requestAutotypeForPid:self.target.processIdentifier];
  [self _unlock:document];
  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(self.typedEnvironments, (@[latest, next]));
}

- (void)testRepeatedShortcutOnALockedDatabaseTypesOnce {
  [self _prepareAutotypeRequests];
  MPTestAutotypeDocument *document = [[MPTestAutotypeDocument alloc] init];
  document.encrypted = YES;
  [self _checkRepeatedShortcutWithDocuments:@[document] unlocking:document];
}

- (void)testRepeatedShortcutWithoutADatabaseTypesOnce {
  [self _prepareAutotypeRequests];
  [self _checkRepeatedShortcutWithDocuments:@[] unlocking:[[MPTestAutotypeDocument alloc] init]];
}

- (void)testNewRequestCancelsThePendingOne {
  NSMutableArray<NSString *> *results = [[NSMutableArray alloc] init];
  for(NSString *name in @[@"first", @"second"]) {
    [MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:self.target.processIdentifier completionHandler:^(BOOL success) {
      [results addObject:[NSString stringWithFormat:@"%@ %@", name, success ? @"YES" : @"NO"]];
    }];
  }
  XCTAssertEqualObjects(results, @[@"first NO"]);
  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(results, (@[@"first NO", @"second YES"]));
}

- (void)testRequestForTheFrontmostApplicationCancelsThePendingOne {
  NSRunningApplication *frontmost = self.otherApplication;
  [self _replace:@selector(frontmostApplication) ofClass:NSWorkspace.class withBlock:^NSRunningApplication *(id receiver) {
    return frontmost;
  }];
  NSMutableArray<NSNumber *> *results = [[NSMutableArray alloc] init];
  [MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:self.target.processIdentifier completionHandler:^(BOOL success) {
    [results addObject:@(success)];
  }];
  XCTAssertTrue([MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:frontmost.processIdentifier completionHandler:nil]);
  XCTAssertEqualObjects(results, @[@NO]);
  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(results, @[@NO], @"The canceled request must not type later");
}

- (void)testNewRequestWorksAfterFinishedFailedAndTimedOutOnes {
  NSMutableArray<NSNumber *> *results = [[NSMutableArray alloc] init];
  void (^request)(void) = ^{
    [MPAutotypeDaemon.defaultDaemon _orderApplicationToFront:self.target.processIdentifier completionHandler:^(BOOL success) {
      [results addObject:@(success)];
    }];
  };
  request();
  [self _postActivationOf:self.target];
  request();
  [self _postActivationOf:self.otherApplication];
  [self _postActivationOf:self.otherApplication];
  request();
  [self _runMainLoopFor:2.5];
  XCTAssertEqualObjects(results, (@[@YES, @NO, @NO]));
  request();
  [self _postActivationOf:self.target];
  XCTAssertEqualObjects(results, (@[@YES, @NO, @NO, @YES]));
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
