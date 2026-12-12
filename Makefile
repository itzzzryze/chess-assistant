ARCHS = arm64
TARGET = iphone:clang:latest:15.0

THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Chess

Chess_FILES      = Tweak.xm GameReview.mm engine.mm StockfishBridge.cpp maia.mm
Chess_FILES      += AutoPlay/AutoPlayer.mm AutoPlay/BoardInput.mm AutoPlay/Options.mm AutoPlay/Panel.mm AutoPlay/OpeningPicker.mm AutoPlay/PlayerClock.mm
Chess_FILES      += AutoPlay/NewGameQueue.mm AutoPlay/PromotionPicker.mm AutoPlay/BoardHUD.mm AutoPlay/ResultReader.mm
Chess_FRAMEWORKS = UIKit Foundation QuartzCore Vision CoreML JavaScriptCore SafariServices
Chess_LIBRARIES  = substrate
Chess_CFLAGS     = -fobjc-arc -Wno-deprecated-declarations -Isf/src -std=c++17
StockfishBridge.cpp_CFLAGS = -DUSE_PTHREADS -DIS_64BIT -DUSE_POPCNT -DUSE_NEON=8
Chess_LDFLAGS    = -Lsf/src -lstockfish -lc++

# Include the offline PGN exporter in both rootless and IPA builds.
Chess_LDFLAGS    += -Wl,-sectcreate,__TEXT,__review_chess,review/vendor/chess.js \
                    -Wl,-sectcreate,__TEXT,__review_pgn,review/pgn.js

# embed Maia model into the dylib (files staged at repo root by CI)
ifneq ($(wildcard maia_wghts.bin),)
Chess_LDFLAGS    += -Wl,-sectcreate,__TEXT,__maia_mfst,maia_mfst.json
Chess_LDFLAGS    += -Wl,-sectcreate,__TEXT,__maia_model,maia_model.bin
Chess_LDFLAGS    += -Wl,-sectcreate,__TEXT,__maia_wghts,maia_wghts.bin
endif

include $(THEOS)/makefiles/tweak.mk

# Relink the embedded sections when only the PGN exporter has changed.
ifeq ($(THEOS_CURRENT_INSTANCE),Chess)
$(THEOS_OBJ_DIR)/GameReview.mm.$(_THEOS_OBJ_FILE_TAG).o: review/vendor/chess.js review/pgn.js
endif
