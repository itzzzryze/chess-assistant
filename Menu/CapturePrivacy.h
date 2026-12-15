#pragma once
#import <UIKit/UIKit.h>

// Main-thread only. Each slot contains exclusively assistant-owned UI.
enum class CHOverlaySlot { Board, Score, Launcher, Menu, Banner };
UIView *CHOverlayContent(UIView *parent, CHOverlaySlot slot, UIView *above = nil);
void CHRemoveSingleOverlay(UIView *view);
void CHSetCapturePrivacy(BOOL enabled);
BOOL CHCaptureUnavailable(void);
