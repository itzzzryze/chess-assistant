ARCHS = arm64
TARGET = iphone:clang:latest:15.0

THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Chess

Chess_FILES      = Tweak.xm GameReview.mm engine.mm maia.mm
Chess_FRAMEWORKS = UIKit Foundation QuartzCore CoreML WebKit
Chess_LIBRARIES  = substrate
Chess_CFLAGS     = -fobjc-arc -Wno-deprecated-declarations -Isf/src -std=c++17
Chess_LDFLAGS    = -Lsf/src -lstockfish -lc++

# Embed the offline review in the dylib so both IPA and rootless installs can load it.
Chess_LDFLAGS    += -Wl,-sectcreate,__TEXT,__review_html,review/index.html \
                    -Wl,-sectcreate,__TEXT,__review_chess,review/vendor/chess.js \
                    -Wl,-sectcreate,__TEXT,__review_js,review/review.js

# embed Maia model into the dylib (files staged at repo root by CI)
ifneq ($(wildcard maia_wghts.bin),)
Chess_LDFLAGS    += -Wl,-sectcreate,__TEXT,__maia_mfst,maia_mfst.json
Chess_LDFLAGS    += -Wl,-sectcreate,__TEXT,__maia_model,maia_model.bin
Chess_LDFLAGS    += -Wl,-sectcreate,__TEXT,__maia_wghts,maia_wghts.bin
endif

include $(THEOS)/makefiles/tweak.mk

# Relink the embedded sections when only the review UI has changed.
ifeq ($(THEOS_CURRENT_INSTANCE),Chess)
$(THEOS_OBJ_DIR)/GameReview.mm.$(_THEOS_OBJ_FILE_TAG).o: review/index.html review/vendor/chess.js review/review.js
endif
