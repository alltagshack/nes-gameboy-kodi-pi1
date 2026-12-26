/*
 * dispmanx-test - what does the firmware display API actually offer?
 *
 * fbcp-ili9341 fails with "vc_dispmanx_display_open failed" on the fkms
 * stack.  That can mean the display id is a different one, that /dev/vchiq is
 * missing, or that DispmanX is not available at all - this prints each of
 * them separately, so a single run tells which.  It works under fkms as well
 * as under the full legacy stack, so config.txt can be changed between runs
 * without rebuilding anything.
 */
#include <stdio.h>
#include <unistd.h>

#include <bcm_host.h>

int main(void)
{
    printf("/dev/vchiq: %s\n", access("/dev/vchiq", F_OK) == 0 ? "yes" : "NO");
    printf("/dev/vcio:  %s\n", access("/dev/vcio", F_OK) == 0 ? "yes" : "NO");

    bcm_host_init();

    for (int d = 0; d <= 4; d++)
    {
        DISPMANX_DISPLAY_HANDLE_T display = vc_dispmanx_display_open(d);
        if (!display)
        {
            printf("display %d: open FAILED\n", d);
            continue;
        }
        DISPMANX_MODEINFO_T info;
        if (vc_dispmanx_display_get_info(display, &info) == 0)
            printf("display %d: ok, %ux%u\n", d, info.width, info.height);
        else
            printf("display %d: opened, but get_info failed\n", d);
        vc_dispmanx_display_close(display);
    }

    bcm_host_deinit();
    return 0;
}
