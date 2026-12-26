################################################################################
#
# fbcp-ili9341
#
################################################################################

FBCP_ILI9341_VERSION = d0ebacf7c1f30b19b50997ebb67ba4f70ab95368
FBCP_ILI9341_SITE = $(call github,juj,fbcp-ili9341,$(FBCP_ILI9341_VERSION))
FBCP_ILI9341_LICENSE = MIT
FBCP_ILI9341_DEPENDENCIES = vc-userland
FBCP_ILI9341_INSTALL_STAGING = NO

# cmake_minimum_required(2.8) is older than CMake 4 accepts.
#
# SINGLE_CORE_BOARD is ON: the Pi 1 has exactly one core, and upstream tunes
# that case specifically (config.h): USE_GPU_VSYNC, ALL_TASKS_SHOULD_DMA,
# NO_INTERLACING and UPDATE_FRAMES_IN_SINGLE_RECTANGULAR_DIFF.  That is what
# makes the panel fast on a Pi - the SPI bus is usually not the bottleneck
# (a full frame at 20.8 MHz takes ~120 ms, but preparing it takes the CPU).
# The single-rect diff comes with hand-written ARMv6 assembly in diff.cpp
# that GCC 14 cannot compile ("asm operand has impossible constraints" - it
# clobbers r0-r10 and needs four operand registers), so
# FBCP_ILI9341_COARSE_DIFF_IN_C swaps in a C implementation below.
FBCP_ILI9341_CONF_OPTS = \
	-DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
	-DWAVESHARE35B_ILI9486=ON \
	-DARMV6Z=ON \
	-DSINGLE_CORE_BOARD=ON \
	-DUSE_DMA_TRANSFERS=ON \
	-DGPIO_TFT_DATA_CONTROL=24 \
	-DGPIO_TFT_RESET_PIN=25 \
	-DSPI_BUS_CLOCK_DIVISOR=12 \
	-DDISPLAY_ROTATE_180_DEGREES=ON \
	-DSTATISTICS=0

# Orientation: the ILI9486 is 320x480 portrait natively, DISPLAY_OUTPUT_LANDSCAPE
# makes fbcp use 480x320 and set MADCTL MV (0x20).  With the 180 degree rotation
# the MADCTL becomes 0x08|0x20 ^ 0xC0 = 0xE8 - exactly the value the panel was
# driven with in the working /dev/fb1 path (fb_ili9486 set_var for rotate=270
# plus bgr).  Without it the picture appeared rotated on the panel.

# bcm_host and the DispmanX headers live in /opt/vc on the staging side.
FBCP_ILI9341_CONF_OPTS += \
	-DCMAKE_CXX_FLAGS="-I$(STAGING_DIR)/opt/vc/include -I$(STAGING_DIR)/opt/vc/include/interface/vcos/pthreads -I$(STAGING_DIR)/opt/vc/include/interface/vmcs_host/linux" \
	-DCMAKE_EXE_LINKER_FLAGS="-L$(STAGING_DIR)/opt/vc/lib" \
	-DCMAKE_CXX_STANDARD_LIBRARIES="-lvchostif"

# Display id: 0 is the main display in the legacy stack, but under fkms the
# HDMI output can be a different id.  Try 0, then 1, and log which one was
# used (the first boot with fkms showed "vc_dispmanx_display_open failed").
# Done with sed instead of a patch because the sources use CRLF line endings.
# The default config.h flips the orientation in software: it grabs the
# display in portrait and transposes every pixel on the CPU.  The ILI9486 can
# do the same flip in hardware with MADCTL (MV bit), which display.h selects
# when this define is absent - far cheaper.
define FBCP_ILI9341_HARDWARE_FLIP
	sed -i 's|^#define DISPLAY_FLIP_ORIENTATION_IN_SOFTWARE|//& (disabled: hardware flip via MADCTL)|' $(@D)/config.h
	! grep -q '^#define DISPLAY_FLIP_ORIENTATION_IN_SOFTWARE' $(@D)/config.h || { echo "orientation flip patch did not apply"; exit 1; }
endef
FBCP_ILI9341_POST_EXTRACT_HOOKS += FBCP_ILI9341_HARDWARE_FLIP

# Runtime SPI clock: /roms/spi-cdiv (read by S15fbcp, exported as spi_cdiv)
# overrides the compile-time divisor, so the clock can be swept without
# rebuilding - each build/test cycle costs a flash otherwise.  Only even
# divisors are valid on the BCM2835.
define FBCP_ILI9341_TUNE_CDIV
	sed -i 's|^\(  uint32_t maxBcmCoreTurboSpeed = MailboxRet2.*\)$$|\1\n  int spiClockDivisor = SPI_BUS_CLOCK_DIVISOR;\n  { const char *e = getenv("spi_cdiv"); if (e) { int v = atoi(e); if (v >= 4 \&\& v <= 1024) spiClockDivisor = v + (v \& 1); } }|' $(@D)/spi.cpp
	sed -i 's|bits/byte\*/ \* SPI_BUS_CLOCK_DIVISOR / maxBcmCoreTurboSpeed|bits/byte*/ * spiClockDivisor / maxBcmCoreTurboSpeed|' $(@D)/spi.cpp
	sed -i 's|maxBcmCoreTurboSpeed, SPI_BUS_CLOCK_DIVISOR,|maxBcmCoreTurboSpeed, spiClockDivisor,|' $(@D)/spi.cpp
	sed -i 's|(double)maxBcmCoreTurboSpeed / SPI_BUS_CLOCK_DIVISOR|(double)maxBcmCoreTurboSpeed / spiClockDivisor|' $(@D)/spi.cpp
	sed -i 's|spi->clk = SPI_BUS_CLOCK_DIVISOR;|spi->clk = spiClockDivisor;|' $(@D)/spi.cpp
	grep -q 'getenv("spi_cdiv")' $(@D)/spi.cpp || { echo "cdiv patch did not apply"; exit 1; }
endef
FBCP_ILI9341_POST_EXTRACT_HOOKS += FBCP_ILI9341_TUNE_CDIV

# Two things the runtime /roms/spi-cdiv value did not do before:
#
#  1) The BCM2835 SPI0 clock is core/cdiv.  /roms/spi-cdiv is documented as
#     "250 MHz core / Teiler", so scale it to the core clock the firmware
#     actually reports.  At the stock 250 MHz this is a no-op; the log line
#     makes the effective Hz visible.
#  2) InitILI9486() ends with "spi->clk = SPI_BUS_CLOCK_DIVISOR" (the
#     compile-time constant), i.e. it *overwrote* the runtime divisor after
#     InitSPI() had set it - the file only ever reached the log and the DMA
#     pacing, never the hardware.  Re-apply the runtime value right after the
#     display init, before the SPI thread starts.
# spiUsecsPerByte must be derived from the clock the SPI divider actually
# divides - the *current* core clock - and not from the max turbo rate: with
# core_freq=500 the firmware reports current=250MHz / max=500MHz, so dividing
# by the max halved every timing estimate and fbcp pushed frames at twice the
# rate the bus could drain (choppy picture).  At max==current this is a no-op.
define FBCP_ILI9341_RUNTIME_SPI_CLOCK
	sed -i 's|^\(  { const char \*e = getenv("spi_cdiv"); if (e) { int v = atoi(e); if (v >= 4 && v <= 1024) spiClockDivisor = v + (v & 1); } }\)|\1\n  const int spiClockDivisorFile = spiClockDivisor;\n  const uint32_t spiCoreHz = currentBcmCoreSpeed ? currentBcmCoreSpeed : (maxBcmCoreTurboSpeed ? maxBcmCoreTurboSpeed : 250000000u);\n  if (spiCoreHz \&\& spiCoreHz != 250000000u) { int s = (int)((double)spiClockDivisor * (double)spiCoreHz / 250000000.0 + 0.5); if (s < 4) s = 4; if (s > 1024) s = 1024; spiClockDivisor = s + (s \& 1); }\n  printf("SPI clock: spi-cdiv %d (250MHz base) at %u Hz core -> CDIV %d = %.0f Hz\\n", spiClockDivisorFile, spiCoreHz, spiClockDivisor, (double)spiCoreHz / spiClockDivisor);|' $(@D)/spi.cpp
	grep -q 'spiClockDivisorFile' $(@D)/spi.cpp || { echo "core_freq SPI scaling patch did not apply"; exit 1; }
	sed -i 's|^  InitSPIDisplay();|  InitSPIDisplay();\n  spi->clk = spiClockDivisor; /* the runtime divisor wins: InitILI9486() reset spi->clk to SPI_BUS_CLOCK_DIVISOR */|' $(@D)/spi.cpp
	grep -q 'the runtime divisor wins' $(@D)/spi.cpp || { echo "post-init SPI clock patch did not apply"; exit 1; }
	sed -i 's|const uint32_t spiCoreHz = currentBcmCoreSpeed ? currentBcmCoreSpeed : maxBcmCoreTurboSpeed;|const uint32_t spiCoreHz = currentBcmCoreSpeed ? currentBcmCoreSpeed : (maxBcmCoreTurboSpeed ? maxBcmCoreTurboSpeed : 250000000u);|' $(@D)/spi.cpp
	grep -q 'maxBcmCoreTurboSpeed : 250000000u' $(@D)/spi.cpp || { echo "spiCoreHz guard patch did not apply"; exit 1; }
	sed -i 's| \* spiClockDivisor / maxBcmCoreTurboSpeed;| * spiClockDivisor / spiCoreHz;|' $(@D)/spi.cpp
	grep -q 'spiClockDivisor / spiCoreHz' $(@D)/spi.cpp || { echo "spiUsecsPerByte clock patch did not apply"; exit 1; }
	sed -i 's|(double)maxBcmCoreTurboSpeed / spiClockDivisor|(double)spiCoreHz / spiClockDivisor|' $(@D)/spi.cpp
	grep -q 'spiCoreHz / spiClockDivisor' $(@D)/spi.cpp || { echo "SPI frequency print patch did not apply"; exit 1; }
	sed -i 's|SPI max frequency: %.0fhz|SPI frequency: %.0fhz|' $(@D)/spi.cpp
	grep -q 'SPI frequency: %.0fhz' $(@D)/spi.cpp || { echo "SPI frequency label patch did not apply"; exit 1; }
endef
FBCP_ILI9341_POST_EXTRACT_HOOKS += FBCP_ILI9341_RUNTIME_SPI_CLOCK

# The ARMv6 assembly of the single-rectangular diff cannot be compiled with
# GCC 14 (see the comment at the top).  Wrap it in "#if 0" and include the C
# replacement instead - same contract, but bounds-safe.
define FBCP_ILI9341_COARSE_DIFF_IN_C
	cp $(FBCP_ILI9341_PKGDIR)/coarse-diff-c.h $(@D)/coarse-diff-c.h
	sed -i 's|^static int coarse_linear_diff(|#if 0 // GCC 14 rejects the ARMv6 asm below, coarse-diff-c.h has the C version\nstatic int coarse_linear_diff(|' $(@D)/diff.cpp
	sed -i 's|^void DiffFramebuffersToSingleChangedRectangle|#else\n#include "coarse-diff-c.h"\n#endif\nvoid DiffFramebuffersToSingleChangedRectangle|' $(@D)/diff.cpp
	grep -q 'coarse-diff-c.h' $(@D)/diff.cpp || { echo "C diff fallback patch did not apply"; exit 1; }
endef
FBCP_ILI9341_POST_EXTRACT_HOOKS += FBCP_ILI9341_COARSE_DIFF_IN_C

# Panel scrub, opt-in via the marker /roms/panel-scrub (exported by S15fbcp as
# "panel_scrub"): every 500 ms one quarter of the panel is re-sent, round
# robin, so a stale fragment cannot stay on the panel forever.  The work is in
# panel-scrub.h; here only the include, the call in the main loop (before the
# diff, so it works with both diff strategies) and a matching periodic wake of
# the main thread are added.  Without the wake the main thread sleeps in its
# futex on a static screen and the scrub would never run.
define FBCP_ILI9341_PANEL_SCRUB
	cp $(FBCP_ILI9341_PKGDIR)/panel-scrub.h $(@D)/panel-scrub.h
	sed -i 's|^#include "diff.h"$$|#include "diff.h"\n#include "panel-scrub.h"|' $(@D)/fbcp-ili9341.cpp
	grep -q '^#include "panel-scrub.h"' $(@D)/fbcp-ili9341.cpp || { echo "panel scrub include did not apply"; exit 1; }
	sed -i 's|^#if defined(ALL_TASKS_SHOULD_DMA) && defined(UPDATE_FRAMES_WITHOUT_DIFFING)$$|    if (getenv("panel_scrub")) PanelScrubQuarter(framebuffer[0], framebuffer[1], gpuFrameWidth, gpuFrameHeight, gpuFramebufferScanlineStrideBytes>>1);\n&|' $(@D)/fbcp-ili9341.cpp
	grep -q 'PanelScrubQuarter(framebuffer' $(@D)/fbcp-ili9341.cpp || { echo "panel scrub call did not apply"; exit 1; }
	sed -i 's|      eagerFastTrackToSnapshottingFramesEarlierFactor /= 2;|      eagerFastTrackToSnapshottingFramesEarlierFactor /= 2;\n      // Wake the main thread every 500 ms while the opt-in panel scrub is\n      // active, so it also runs on a completely static picture.  Without this\n      // the main thread sleeps in the futex below until the next real content\n      // change and stale fragments would never be cleared.\n      if (getenv("panel_scrub"))\n      {\n        static uint64_t lastScrubWake = 0;\n        uint64_t scrubWakeNow = tick();\n        if (scrubWakeNow - lastScrubWake >= 500000ULL)\n        {\n          lastScrubWake = scrubWakeNow;\n          __atomic_fetch_add(\&numNewGpuFrames, 1, __ATOMIC_SEQ_CST);\n          syscall(SYS_futex, \&numNewGpuFrames, FUTEX_WAKE, 1, 0, 0, 0);\n        }\n      }|' $(@D)/gpu.cpp
	grep -q 'lastScrubWake' $(@D)/gpu.cpp || { echo "panel scrub wake patch did not apply"; exit 1; }
endef
FBCP_ILI9341_POST_EXTRACT_HOOKS += FBCP_ILI9341_PANEL_SCRUB

# The scaled framebuffer width must be a multiple of 16 pixels.  Two fast paths
# depend on it, both silently disabled otherwise:
#   - dma.cpp's asm pixel copy (task->width % 16 == 0), otherwise it prints
#     "Performance warning: using slow memcpy_to_dma_and_prev_framebuffer_in_c()"
#     and copies in C,
#   - the coarse single-rectangle diff: gpuFramebufferScanlineStrideBytes is
#     RoundUpToMultipleOf(width*2, 32), so it only equals width*2 when width is
#     a multiple of 16 (diff.cpp's framebufferSizeCompatibleWithCoarseDiff).
# 640x480 scaled to 320 height gives 427 (aspect ratio 4:3) -> stride 864
# instead of 854, so the coarse diff fell back to the per-row path.  432 is the
# next multiple of 16 and only 1.2% wider - invisible on the panel.
define FBCP_ILI9341_SCALED_WIDTH_ALIGN16
	sed -i 's|^  int scaledWidth = ROUND_TO_NEAREST_INT(relevantDisplayWidth \* scalingFactorWidth);|&\n  // Round the scaled width up to a multiple of 16 (without leaving the drawable area):\n  // the DMA pixel copy needs 16-pixel task widths, and the framebuffer stride is only\n  // tight (= width*2) for a 16-aligned width, which the coarse single-rect diff requires.\n  scaledWidth = MIN(DISPLAY_DRAWABLE_WIDTH, (scaledWidth + 15) \& ~15);|' $(@D)/gpu.cpp
	grep -q 'scaledWidth = MIN(DISPLAY_DRAWABLE_WIDTH' $(@D)/gpu.cpp || { echo "16-aligned scaled width patch did not apply"; exit 1; }
endef
FBCP_ILI9341_POST_EXTRACT_HOOKS += FBCP_ILI9341_SCALED_WIDTH_ALIGN16

# stdout is line-buffered so /var/log/fbcp.log is complete while fbcp runs
# (it was block-buffered; a power-off left only a partial startup log and hid
# snapshot failures / statistics).
define FBCP_ILI9341_LINEBUF
	sed -i 's|^  signal(SIGINT, ProgramInterruptHandler);|  setvbuf(stdout, NULL, _IOLBF, 0);\n  signal(SIGINT, ProgramInterruptHandler);|' $(@D)/fbcp-ili9341.cpp
	grep -q 'setvbuf(stdout' $(@D)/fbcp-ili9341.cpp || { echo "line buffer patch did not apply"; exit 1; }
endef
FBCP_ILI9341_POST_EXTRACT_HOOKS += FBCP_ILI9341_LINEBUF

define FBCP_ILI9341_PATCH_DISPLAY_ID
	sed -i 's|display = vc_dispmanx_display_open(0);|display = vc_dispmanx_display_open(0); for (int d = 1; !display \&\& d <= 4; ++d) { display = vc_dispmanx_display_open(d); if (display) printf("DispmanX: display %d used\\n", d); }|' $(@D)/gpu.cpp
	grep -q 'display %d used' $(@D)/gpu.cpp || { echo "display id patch did not apply"; exit 1; }
endef
FBCP_ILI9341_POST_EXTRACT_HOOKS += FBCP_ILI9341_PATCH_DISPLAY_ID

# Small diagnostic: which DispmanX displays exist on this boot configuration.
define FBCP_ILI9341_BUILD_DISPLAY_TEST
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) \
		-I$(STAGING_DIR)/opt/vc/include \
		-I$(STAGING_DIR)/opt/vc/include/interface/vcos/pthreads \
		-I$(STAGING_DIR)/opt/vc/include/interface/vmcs_host/linux \
		-o $(@D)/dispmanx-test $(FBCP_ILI9341_PKGDIR)/dispmanx-test.c \
		-L$(STAGING_DIR)/opt/vc/lib -lbcm_host -lvchostif -lvcos -lvchiq_arm -lpthread -lrt
endef
FBCP_ILI9341_POST_BUILD_HOOKS += FBCP_ILI9341_BUILD_DISPLAY_TEST

define FBCP_ILI9341_BUILD_HDMI_AUDIO_TEST
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) \
		-I$(STAGING_DIR)/opt/vc/include \
		-I$(STAGING_DIR)/opt/vc/include/interface/vcos/pthreads \
		-I$(STAGING_DIR)/opt/vc/include/interface/vmcs_host/linux \
		-o $(@D)/hdmi-audio-supported $(FBCP_ILI9341_PKGDIR)/hdmi-audio-supported.c \
		-L$(STAGING_DIR)/opt/vc/lib -lbcm_host -lvchostif -lvcos -lvchiq_arm -lpthread -lrt
endef
FBCP_ILI9341_POST_BUILD_HOOKS += FBCP_ILI9341_BUILD_HDMI_AUDIO_TEST

define FBCP_ILI9341_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/fbcp-ili9341 $(TARGET_DIR)/usr/bin/fbcp-ili9341
	$(INSTALL) -D -m 0755 $(@D)/dispmanx-test $(TARGET_DIR)/usr/bin/dispmanx-test
	$(INSTALL) -D -m 0755 $(@D)/hdmi-audio-supported $(TARGET_DIR)/usr/bin/hdmi-audio-supported
endef

$(eval $(cmake-package))
