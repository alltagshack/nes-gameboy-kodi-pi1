/*
 * hdmi-audio-supported - exit 0 if the connected HDMI display advertises
 * PCM audio (EDID), exit 1 otherwise.
 *
 * Used by kodi-audio-device.py to decide whether Kodi should output sound on
 * HDMI (PI:HDMI) or on the HiFiBerry DAC (ALSA:default).  On the legacy
 * firmware stack the EDID/audio capability is queried through the TV service,
 * so bcm_host_init() (which also initialises the VCHIQ TV service) is needed.
 */
#include <stdio.h>
#include <string.h>

#include <bcm_host.h>
#include "interface/vmcs_host/vc_tvservice.h"

int main(void)
{
    bcm_host_init();

    TV_DISPLAY_STATE_T state;
    memset(&state, 0, sizeof(state));

    int ret = vc_tv_get_display_state(&state);
    int hdmi = (ret == 0) &&
               ((state.state & (VC_HDMI_HDMI | VC_HDMI_DVI)) != 0) &&
               state.display.hdmi.width != 0 && state.display.hdmi.height != 0;

    int audio = -1;
    if (hdmi)
        audio = vc_tv_hdmi_audio_supported(EDID_AudioFormat_ePCM, 2,
                                           EDID_AudioSampleRate_e48KHz,
                                           EDID_AudioSampleSize_16bit);

    int supported = (hdmi && audio == 0);
    printf("hdmi=%d audio=%d supported=%d\n", hdmi, audio, supported);

    bcm_host_deinit();
    return supported ? 0 : 1;
}
