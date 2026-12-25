//
//  MPAutotypeDoctor.h
//  MacPass
//
//  Created by Michael Starke on 03.07.19.
//  Copyright © 2019 HicknHack Software GmbH. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MPAutotypeDoctor : NSObject


@property (class, readonly, strong) MPAutotypeDoctor *defaultDoctor;
@property (nonatomic, readonly) BOOL hasNecessaryAutotypePermissions; // MacPass has all the permissions it needs to run autotype on the current system

- (BOOL)hasScreenRecordingPermissions:(NSError *__autoreleasing*)error;
- (BOOL)hasAccessibiltyPermissions:(NSError *__autoreleasing*)error;

- (void)runChecksAndPresentResults;
- (void)openScreenRecordingPreferences;
- (void)requestScreenRecordingPermission;
/// Ask macOS for accessibility access. Shows the system dialog and registers MacPass in System Settings > Privacy & Security > Accessibility.
/// Without this request MacPass never shows up in that list, AXIsProcessTrusted() only checks.
- (void)requestAccessibilityPermission;
/// Ask macOS for every permission autotype needs and does not have yet. Does nothing if all are granted.
- (void)requestMissingAutotypePermissions;
- (void)openAccessibiltyPreferences;
- (void)openAutomationPreferences;

@end

NS_ASSUME_NONNULL_END
