//
//  main.m
//  MacPass
//
//  Created by Michael Starke on 19.07.12.
//  Copyright (c) 2012 HicknHack Software GmbH. All rights reserved.
//

#import <Cocoa/Cocoa.h>

#import "MPEnglishFallbackBundle.h"

int main(int argc, char *argv[])
{
  /* show English instead of the raw key for untranslated strings */
  [MPEnglishFallbackBundle installAsMainBundle];
  return NSApplicationMain(argc, (const char **)argv);
}
