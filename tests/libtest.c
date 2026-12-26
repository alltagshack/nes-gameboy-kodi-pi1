/*
 * libtest - minimaler libretro-Test-Harness, laeuft unter qemu-arm.
 *
 * Baut (einmalig, auf dem Host):
 *   INC=$(ls -d buildroot/output/build/retroarch-<rev>/libretro-common/include)
 *   buildroot/output/host/bin/arm-linux-gcc -O2 -I"$INC" \
 *       tests/libtest.c -ldl -o /tmp/libtest
 *
 * Aufruf:
 *   SYS=buildroot/output/host/arm-buildroot-linux-gnueabihf/sysroot
 *   qemu-arm -L "$SYS" /tmp/libtest <core.so> <rom> [frames]
 *
 * Es wird KEIN Display gebraucht: Video/Audio/Input sind Stubs.  Gemessen
 * wird, ob retro_load_game() ueberhaupt erfolgreich ist und mit welcher
 * Bildrate retro_run() liefert - damit lassen sich Core-Bugs finden, ohne
 * die Karte zu brennen.
 *
 * Mit FRAME_TAG=<tag> wird zusaetzlich das letzte Videoframe als
 * /tmp/opencode/frame_<tag>_<frames>.ppm geschrieben.  Das ist der einzige
 * Weg, ohne Hardware zu sehen, was ein Core auf den Schirm bringt (z.B. ob
 * Frodo nach dem Autostart wirklich LOAD/RUN tippt oder am BASIC-Prompt
 * stehen bleibt).
 *
 * Pixelformate: RETRO_PIXEL_FORMAT_0RGB1555 (1), XRGB8888 (2), RGB565 (3).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <dlfcn.h>
#include <sys/time.h>

#include "libretro.h"

/* Function pointers resolved with dlsym(); the libretro.h prototypes are
 * deliberately *not* used as identifiers, otherwise the compiler emits
 * direct calls and the link fails with undefined references. */
static void (*p_set_environment)(retro_environment_t);
static void (*p_set_video_refresh)(retro_video_refresh_t);
static void (*p_set_audio_sample)(retro_audio_sample_t);
static void (*p_set_audio_sample_batch)(retro_audio_sample_batch_t);
static void (*p_set_input_poll)(retro_input_poll_t);
static void (*p_set_input_state)(retro_input_state_t);
static void (*p_init)(void);
static void (*p_deinit)(void);
static void (*p_get_system_info)(struct retro_system_info *);
static void (*p_get_system_av_info)(struct retro_system_av_info *);
static bool (*p_load_game)(const struct retro_game_info *);
static void (*p_unload_game)(void);
static void (*p_run)(void);
static void (*p_reset)(void);

#define ROM_MAX (64 * 1024 * 1024)

static unsigned long video_frames;
static unsigned long audio_frames;
static int shutdown_req;
static char basedir[512] = "/tmp/libtest";

static unsigned pixfmt;                 /* retro_pixel_format, 0 = unbekannt */
static unsigned fw, fh, fpitch;
static unsigned char frame[1024 * 1024 * 4];
static int have_frame;

static void log_cb(enum retro_log_level level, const char *fmt, ...)
{
	va_list ap;
	static const char *tag[] = { "DEBUG", "INFO ", "WARN ", "ERROR" };
	fprintf(stderr, "  [core %s] ", tag[level <= 3 ? level : 1]);
	va_start(ap, fmt);
	vfprintf(stderr, fmt, ap);
	va_end(ap);
}

static void video_refresh_cb(const void *data, unsigned width, unsigned height,
                             size_t pitch)
{
	video_frames++;
	if (!data || !width || !height || width > 1024 || height > 1024)
		return;
	size_t row = width * 2;                 /* 16 bit je Pixel */
	size_t n = row < pitch ? row : pitch;
	if (pixfmt == 2)
		row = width * 4;                    /* XRGB8888 */
	n = (row < pitch ? row : pitch);
	for (unsigned y = 0; y < height; y++)
		memcpy(frame + y * row, (const char *)data + y * pitch, n);
	fw = width; fh = height; fpitch = row; have_frame = 1;
}

static void audio_sample_cb(int16_t left, int16_t right)
{
	(void)left; (void)right;
	audio_frames++;
}

static size_t audio_batch_cb_(const int16_t *data, size_t frames)
{
	(void)data;
	audio_frames += frames;
	return frames;
}

static void input_poll_cb_(void) {}

static int16_t input_state_cb_(unsigned port, unsigned device, unsigned index,
                               unsigned index2)
{
	(void)port; (void)device; (void)index; (void)index2;
	return 0;
}

static bool env_cb(unsigned cmd, void *data)
{
	switch (cmd)
	{
	case RETRO_ENVIRONMENT_GET_CAN_DUPE:
		*(bool *)data = true;
		return true;

	case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
		pixfmt = (unsigned)*(const enum retro_pixel_format *)data;
		return true;

	case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
	case RETRO_ENVIRONMENT_SET_VARIABLES:
	case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
	case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
	case RETRO_ENVIRONMENT_SET_GEOMETRY:
	case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO:
		return true;

	case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
	case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
	case RETRO_ENVIRONMENT_GET_CONTENT_DIRECTORY:
		*(const char **)data = basedir;
		return true;

	case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
		((struct retro_log_callback *)data)->log = log_cb;
		return true;

	case RETRO_ENVIRONMENT_GET_VARIABLE:
		*(const char **)data = NULL;
		return false;

	case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
		*(bool *)data = false;
		return true;

	case RETRO_ENVIRONMENT_GET_LANGUAGE:
		*(unsigned *)data = RETRO_LANGUAGE_ENGLISH;
		return true;

	case RETRO_ENVIRONMENT_SHUTDOWN:
		shutdown_req = 1;
		return true;

	default:
		/* Alles andere (Keyboard/FrameTime/Audio-Callbacks, HW-Render,
		 * Disk-Control, ...) wird abgelehnt, damit der Core auf seine
		 * eigenen Defaults zurueckfaellt statt NULL aufzurufen. */
		return false;
	}
}

static double now_ms(void)
{
	struct timeval tv;
	gettimeofday(&tv, NULL);
	return tv.tv_sec * 1000.0 + tv.tv_usec / 1000.0;
}

static void write_frame(int frames)
{
	if (!have_frame)
		return;
	char out[512];
	const char *tag = getenv("FRAME_TAG");
	snprintf(out, sizeof(out), "/tmp/opencode/frame_%s_%d.ppm",
	         tag ? tag : "x", frames);
	FILE *f = fopen(out, "wb");
	if (!f)
		return;
	fprintf(f, "P6\n%u %u\n255\n", fw, fh);
	for (unsigned y = 0; y < fh; y++) {
		for (unsigned x = 0; x < fw; x++) {
			unsigned r, g, b;
			if (pixfmt == 2) {                 /* XRGB8888 */
				const unsigned char *q = frame + y * fpitch + x * 4;
				r = q[2]; g = q[1]; b = q[0];
			} else {
				const unsigned char *p = frame + y * fpitch + x * 2;
				unsigned v = p[0] | (p[1] << 8);
				if (pixfmt == 3) {              /* RGB565 */
					r = (v >> 11) & 0x1F; g = (v >> 5) & 0x3F; b = v & 0x1F;
					r = (r << 3) | (r >> 2); g = (g << 2) | (g >> 4); b = (b << 3) | (b >> 2);
				} else {                         /* 0RGB1555 */
					r = (v >> 10) & 0x1F; g = (v >> 5) & 0x1F; b = v & 0x1F;
					r = (r << 3) | (r >> 2); g = (g << 3) | (g >> 2); b = (b << 3) | (b >> 2);
				}
			}
			fputc(r, f); fputc(g, f); fputc(b, f);
		}
	}
	fclose(f);
	printf("  frame      : %s (fmt=%u, %ux%u)\n", out, pixfmt, fw, fh);
}

int main(int argc, char **argv)
{
	if (argc < 3)
	{
		fprintf(stderr, "usage: %s <core.so> <rom> [frames]\n", argv[0]);
		return 64;
	}
	const char *core_path = argv[1];
	const char *rom_path  = argv[2];
	int frames = (argc > 3) ? atoi(argv[3]) : 300;

	void *h = dlopen(core_path, RTLD_NOW);
	if (!h)
	{
		fprintf(stderr, "FATAL: dlopen(%s): %s\n", core_path, dlerror());
		return 2;
	}

#define LOAD(ptr, name) do { \
	*(void **)(&(ptr)) = dlsym(h, (name)); \
	if (!(ptr)) { fprintf(stderr, "FATAL: missing symbol %s\n", (name)); return 3; } \
} while (0)

	LOAD(p_set_environment,        "retro_set_environment");
	LOAD(p_set_video_refresh,      "retro_set_video_refresh");
	LOAD(p_set_audio_sample,       "retro_set_audio_sample");
	LOAD(p_set_audio_sample_batch, "retro_set_audio_sample_batch");
	LOAD(p_set_input_poll,         "retro_set_input_poll");
	LOAD(p_set_input_state,        "retro_set_input_state");
	LOAD(p_init,                   "retro_init");
	LOAD(p_deinit,                 "retro_deinit");
	LOAD(p_get_system_info,        "retro_get_system_info");
	LOAD(p_get_system_av_info,     "retro_get_system_av_info");
	LOAD(p_load_game,              "retro_load_game");
	LOAD(p_unload_game,            "retro_unload_game");
	LOAD(p_run,                    "retro_run");
	LOAD(p_reset,                  "retro_reset");

	p_set_environment(env_cb);
	p_set_video_refresh(video_refresh_cb);
	p_set_audio_sample(audio_sample_cb);
	p_set_audio_sample_batch(audio_batch_cb_);
	p_set_input_poll(input_poll_cb_);
	p_set_input_state(input_state_cb_);

	p_init();

	struct retro_system_info si;
	memset(&si, 0, sizeof(si));
	p_get_system_info(&si);
	printf("  core       : %s\n", si.library_name ? si.library_name : "?");
	printf("  version    : %s\n", si.library_version ? si.library_version : "?");
	printf("  need_full  : %s\n", si.need_fullpath ? "yes" : "no");
	printf("  extensions : %s\n", si.valid_extensions ? si.valid_extensions : "-");

	struct retro_game_info gi;
	memset(&gi, 0, sizeof(gi));
	gi.path = rom_path;

	/* Seitenweise Ausrichtung zur Laufzeit: schliesst jede Diskussion
	 * darum ab, ob der Puffer des Harness selbst die Ursache ist. */
	static char *buf;
	if (posix_memalign((void **)&buf, 4096, ROM_MAX) != 0 || !buf) {
		fprintf(stderr, "FATAL: out of memory\n");
		return 5;
	}
	if (!si.need_fullpath)
	{
		FILE *f = fopen(rom_path, "rb");
		if (!f) { fprintf(stderr, "FATAL: cannot open %s\n", rom_path); return 4; }
		gi.size = fread(buf, 1, ROM_MAX, f);
		fclose(f);
		gi.data = buf;
		printf("  loaded     : %zu bytes\n", gi.size);
	}

	printf("  retro_load_game ... ");
	fflush(stdout);
	bool ok = p_load_game(&gi);
	printf("%s\n", ok ? "OK" : "FAILED");
	if (!ok)
	{
		fprintf(stderr, "RESULT: LOAD FAILED\n");
		p_deinit();
		return 1;
	}

	struct retro_system_av_info av;
	memset(&av, 0, sizeof(av));
	p_get_system_av_info(&av);
	printf("  geometry   : %ux%u max %ux%u, aspect %.3f\n",
	       av.geometry.base_width, av.geometry.base_height,
	       av.geometry.max_width, av.geometry.max_height,
	       av.geometry.aspect_ratio);
	printf("  timing     : fps %.3f, sample rate %.0f\n",
	       av.timing.fps, av.timing.sample_rate);

	video_frames = 0;
	audio_frames = 0;
	double t0 = now_ms();
	for (int i = 0; i < frames && !shutdown_req; i++)
		p_run();
	double t1 = now_ms();

	double secs = (t1 - t0) / 1000.0;
	printf("  ran        : %d frames in %.2f s\n", frames, secs);
	printf("  RESULT     : video_callbacks=%lu  => %.1f fps (target %.2f)\n",
	       video_frames, secs > 0 ? video_frames / secs : 0.0, av.timing.fps);
	printf("  audio      : %lu samples\n", audio_frames);

	write_frame(frames);

	p_unload_game();
	p_deinit();
	printf("RESULT: OK\n");
	return 0;
}
