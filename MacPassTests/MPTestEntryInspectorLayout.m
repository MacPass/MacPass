//
//  MPTestEntryInspectorLayout.m
//  MacPassTests
//
//  Layout of the password row in the entry inspector: the show and generate buttons share the row
//  with the "Password" label, the password field gets the full width like the other fields,
//  and label and field keep the same vertical rhythm as the other fields.
//

#import <XCTest/XCTest.h>

#import "MPEntryInspectorViewController.h"

@interface MPTestEntryInspectorLayout : XCTestCase

@property (strong) MPEntryInspectorViewController *viewController;
@property (strong) NSWindow *window;

@end

@implementation MPTestEntryInspectorLayout

- (void)setUp {
  [super setUp];
  self.viewController = [[MPEntryInspectorViewController alloc] init];
  self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 800)
                                            styleMask:NSWindowStyleMaskTitled
                                              backing:NSBackingStoreBuffered
                                                defer:YES];
  self.window.releasedWhenClosed = NO;
  self.window.contentView = self.viewController.view;
  [self.window layoutIfNeeded];
  [self.viewController.generalView layoutSubtreeIfNeeded];
}

- (void)tearDown {
  [self.window close];
  self.window = nil;
  self.viewController = nil;
  [super tearDown];
}

/* frame of a view in the coordinate system of the fields stack view */
- (NSRect)_frameOf:(NSView *)view {
  return [self.viewController.fieldsStackView convertRect:view.bounds fromView:view];
}

/* vertical distance from the bottom of the upper view to the top of the lower view */
- (CGFloat)_gapFrom:(NSView *)upper to:(NSView *)lower {
  NSRect upperFrame = [self _frameOf:upper];
  NSRect lowerFrame = [self _frameOf:lower];
  if(self.viewController.fieldsStackView.isFlipped) {
    return NSMinY(lowerFrame) - NSMaxY(upperFrame);
  }
  return NSMinY(upperFrame) - NSMaxY(lowerFrame);
}

/* the label is the arranged subview right before the field */
- (NSView *)_rowAbove:(NSView *)view {
  NSArray<NSView *> *rows = self.viewController.fieldsStackView.arrangedSubviews;
  NSUInteger index = [rows indexOfObject:view];
  XCTAssertNotEqual(index, NSNotFound, @"%@ should be a row of the fields stack view", view);
  XCTAssertGreaterThan(index, 0);
  if(index == NSNotFound || index == 0) {
    return nil;
  }
  return rows[index - 1];
}

- (void)testPasswordFieldIsARowOfItsOwn {
  MPEntryInspectorViewController *vc = self.viewController;
  XCTAssertNotNil(vc.passwordTextField);
  XCTAssertEqual(vc.passwordTextField.superview, vc.fieldsStackView, @"The password field should not share its row with the buttons");
}

- (void)testButtonsShareTheRowWithThePasswordLabel {
  MPEntryInspectorViewController *vc = self.viewController;
  NSView *header = [self _rowAbove:vc.passwordTextField];
  XCTAssertTrue([header isKindOfClass:NSStackView.class], @"The row above the password field should hold label and buttons");
  NSStackView *headerStack = (NSStackView *)header;
  XCTAssertEqual(vc.generatePasswordButton.superview, headerStack);
  XCTAssertEqual(vc.togglePassword.superview, headerStack);
  NSView *label = headerStack.arrangedSubviews.firstObject;
  XCTAssertTrue([label isKindOfClass:NSTextField.class] && !((NSTextField *)label).isEditable, @"The row should start with the password label");
}

- (void)testPasswordFieldHasTheFullWidth {
  MPEntryInspectorViewController *vc = self.viewController;
  NSRect username = [self _frameOf:vc.usernameTextField];
  NSRect password = [self _frameOf:vc.passwordTextField];
  XCTAssertGreaterThan(NSWidth(username), 0);
  XCTAssertEqualWithAccuracy(NSMinX(password), NSMinX(username), 0.5, @"Password and username field should start at the same edge");
  XCTAssertEqualWithAccuracy(NSMaxX(password), NSMaxX(username), 0.5, @"Password and username field should end at the same edge");
}

- (void)testPasswordRowKeepsTheVerticalRhythm {
  MPEntryInspectorViewController *vc = self.viewController;
  NSView *usernameLabel = [self _rowAbove:vc.usernameTextField];
  NSView *titleField = [self _rowAbove:usernameLabel];
  NSStackView *header = (NSStackView *)[self _rowAbove:vc.passwordTextField];
  XCTAssertTrue([header isKindOfClass:NSStackView.class]);
  NSView *passwordLabel = header.arrangedSubviews.firstObject;

  CGFloat fieldToLabel = [self _gapFrom:titleField to:usernameLabel];
  CGFloat labelToField = [self _gapFrom:usernameLabel to:vc.usernameTextField];
  XCTAssertEqualWithAccuracy([self _gapFrom:vc.usernameTextField to:passwordLabel], fieldToLabel, 1.0,
                             @"Gap above the password label should match the gap above the username label");
  XCTAssertEqualWithAccuracy([self _gapFrom:passwordLabel to:vc.passwordTextField], labelToField, 1.0,
                             @"Gap between password label and field should match the username label and field");
}

@end
