# SPDX-License-Identifier: GPL-3.0-or-later
# Cross-compile vdminipanel for ARMv7 Kindle (Cortex-A9, zero hardware SDIV/UDIV).
# Expected build environment: vdcross-legacy:gcc5-glibc219 on build host.

CROSS ?= arm-linux-gnueabihf-
CC := $(CROSS)gcc
OBJDUMP := $(CROSS)objdump
STRIP := $(CROSS)strip

FBINK_DIR ?= $WORK/rel-2025-build/fbink-build
FBINK_LIB ?= $(FBINK_DIR)/Release/libfbink.a

CFLAGS := -O2 -static -mcpu=cortex-a9 -std=gnu99 -Wall -Wextra -Werror \
          -I$(FBINK_DIR) -I$(FBINK_DIR)/stb -ffunction-sections -fdata-sections
LDFLAGS := -static -Wl,--gc-sections
LDLIBS := $(FBINK_LIB) -lm

TARGET := vdminipanel
SRC := vdminipanel.c

.PHONY: all clean check-idiv

all: $(TARGET)

$(TARGET): $(SRC)
	$(CC) $(CFLAGS) -o $@ $(SRC) $(LDFLAGS) $(LDLIBS)
	$(STRIP) --strip-debug $@

check-idiv: $(TARGET)
	@cnt=$$($(OBJDUMP) -d $(TARGET) | grep -cE '\b[su]div\b' || true); \
	echo "IDIV_COUNT=$$cnt"; \
	test "$$cnt" -eq 0

clean:
	rm -f $(TARGET)
