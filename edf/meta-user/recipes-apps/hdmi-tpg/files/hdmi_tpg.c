/*
 * hdmi_tpg - start, stop or query the Video Test Pattern Generator on HDMI
 *
 * Lawrence Wilkinson lawrence@ljw.me.uk http://www.ljw.me.uk/ibm360
 *
 * The zybo2030 block design has a fixed 1080p60 video path:
 *
 *   v_tpg_0 -> axis_subset_converter_0 -> v_axi4s_vid_out_0 -> rgb2dvi_0 -> HDMI TX
 *                                            ^
 *                          v_tc_0 (1080p60 timing, no AXI-Lite, runs from reset)
 *
 * All of it runs on the 148.5 MHz pixel clock from clk_wiz_1. The timing
 * controller needs no setup, but the TPG (an HLS core) produces nothing until
 * its size, colour format and pattern are set and ap_start is written. This
 * program does that through /dev/mem, so run it as root (sudo hdmi_tpg ...).
 *
 * TPG register map (embeddedsw v_tpg xv_tpg_hw.h), base 0x43C10000:
 *   00 AP_CTRL      bit 0 ap_start, 1 ap_done, 2 ap_idle, 3 ap_ready,
 *                   7 auto_restart
 *   10 height       18 width
 *   20 bckgndId     28 ovrlayId (0 = none)   38 motionSpeed
 *   40 colorFormat  (0 = RGB)
 *   d8 bck_motion_en
 *
 * Usage:
 *   hdmi_tpg                 colour bars, 1920x1080
 *   hdmi_tpg <pattern>       pattern by number (1-19) or name (see -l)
 *   hdmi_tpg -m <speed> ...  move the pattern (temporal ramp, zone plate, ...)
 *   hdmi_tpg -W <w> -H <h>   frame size (must match the v_tc_0 timing)
 *   hdmi_tpg -s              stop (clear auto_restart; it stops after this frame)
 *   hdmi_tpg -q              show the registers
 *   hdmi_tpg -l              list the patterns
 */

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <unistd.h>

#define TPG_BASE	0x43C10000UL
#define TPG_SPAN	0x10000UL

#define TPG_AP_CTRL	0x00
#define TPG_HEIGHT	0x10
#define TPG_WIDTH	0x18
#define TPG_BCKGNDID	0x20
#define TPG_OVRLAYID	0x28
#define TPG_MOTIONSPEED	0x38
#define TPG_COLORFORMAT	0x40
#define TPG_BCK_MOTION_EN 0xd8

#define AP_START	0x01
#define AP_DONE		0x02
#define AP_IDLE		0x04
#define AP_READY	0x08
#define AP_AUTO_RESTART	0x80

#define FMT_RGB		0

/* XTpg_PatternId from xv_tpg.h; index = pattern number */
static const char *const patterns[] = {
	NULL,
	"h_ramp",		/*  1 */
	"v_ramp",		/*  2 */
	"temporal_ramp",	/*  3 */
	"red",			/*  4 */
	"green",		/*  5 */
	"blue",			/*  6 */
	"black",		/*  7 */
	"white",		/*  8 */
	"color_bars",		/*  9 */
	"zone_plate",		/* 10 */
	"tartan_bars",		/* 11 */
	"cross_hatch",		/* 12 */
	"rainbow",		/* 13 */
	"hv_ramp",		/* 14 */
	"checker_board",	/* 15 */
	"prbs",			/* 16 */
	"dp_color_ramp",	/* 17 */
	"dp_bw_vertical_line",	/* 18 */
	"dp_color_square",	/* 19 */
};
#define NPATTERNS ((int)(sizeof patterns / sizeof patterns[0]))

static volatile uint32_t *tpg;

static uint32_t rd(unsigned off)
{
	return tpg[off / 4];
}

static void wr(unsigned off, uint32_t val)
{
	tpg[off / 4] = val;
}

static void usage(const char *prog)
{
	fprintf(stderr,
		"usage: %s [-W width] [-H height] [-m speed] [pattern]\n"
		"       %s -s | -q | -l\n"
		"  pattern  number 1-%d or name (default color_bars)\n"
		"  -W, -H   frame size (default 1920x1080, must match v_tc_0)\n"
		"  -m       motion speed (0 = still)\n"
		"  -s       stop the TPG\n"
		"  -q       show the TPG registers\n"
		"  -l       list the patterns\n",
		prog, prog, NPATTERNS - 1);
	exit(2);
}

static int pattern_id(const char *s)
{
	char *end;
	long n = strtol(s, &end, 0);

	if (*s && !*end)
		return (n >= 1 && n < NPATTERNS) ? (int)n : -1;
	for (int i = 1; i < NPATTERNS; i++)
		if (!strcasecmp(s, patterns[i]))
			return i;
	return -1;
}

static void show(void)
{
	uint32_t ctrl = rd(TPG_AP_CTRL);
	uint32_t id = rd(TPG_BCKGNDID);

	printf("ap_ctrl   0x%02x %s%s%s%s%s\n", ctrl,
	       ctrl & AP_START ? " start" : "",
	       ctrl & AP_DONE ? " done" : "",
	       ctrl & AP_IDLE ? " idle" : "",
	       ctrl & AP_READY ? " ready" : "",
	       ctrl & AP_AUTO_RESTART ? " auto_restart" : "");
	printf("size      %ux%u\n", rd(TPG_WIDTH), rd(TPG_HEIGHT));
	printf("pattern   %u %s\n", id,
	       id >= 1 && id < (uint32_t)NPATTERNS ? patterns[id] : "?");
	printf("format    %u%s\n", rd(TPG_COLORFORMAT),
	       rd(TPG_COLORFORMAT) == FMT_RGB ? " RGB" : "");
	printf("overlay   %u\n", rd(TPG_OVRLAYID));
	printf("motion    %u (enable %u)\n", rd(TPG_MOTIONSPEED),
	       rd(TPG_BCK_MOTION_EN));
}

int main(int argc, char **argv)
{
	unsigned width = 1920, height = 1080, speed = 0;
	int id = 9, stop = 0, query = 0, opt, fd;

	while ((opt = getopt(argc, argv, "W:H:m:sqlh")) != -1) {
		switch (opt) {
		case 'W': width = strtoul(optarg, NULL, 0); break;
		case 'H': height = strtoul(optarg, NULL, 0); break;
		case 'm': speed = strtoul(optarg, NULL, 0); break;
		case 's': stop = 1; break;
		case 'q': query = 1; break;
		case 'l':
			for (int i = 1; i < NPATTERNS; i++)
				printf("%2d %s\n", i, patterns[i]);
			return 0;
		default: usage(argv[0]);
		}
	}
	if (optind < argc) {
		if (optind + 1 < argc || (id = pattern_id(argv[optind])) < 0)
			usage(argv[0]);
	}
	if (!width || !height || width > 4096 || height > 2160) {
		fprintf(stderr, "%s: size %ux%u out of range (max 4096x2160)\n",
			argv[0], width, height);
		return 2;
	}

	fd = open("/dev/mem", O_RDWR | O_SYNC);
	if (fd < 0) {
		fprintf(stderr, "%s: /dev/mem: %s%s\n", argv[0], strerror(errno),
			errno == EACCES ? " (run with sudo)" : "");
		return 1;
	}
	tpg = mmap(NULL, TPG_SPAN, PROT_READ | PROT_WRITE, MAP_SHARED, fd,
		   TPG_BASE);
	if (tpg == MAP_FAILED) {
		fprintf(stderr, "%s: mmap 0x%lx: %s\n", argv[0], TPG_BASE,
			strerror(errno));
		return 1;
	}
	close(fd);

	if (query) {
		show();
		return 0;
	}

	/* Clear auto_restart; the TPG finishes the current frame and goes idle. */
	wr(TPG_AP_CTRL, 0);
	if (stop) {
		printf("TPG stopped\n");
		return 0;
	}
	for (int i = 0; i < 100 && !(rd(TPG_AP_CTRL) & AP_IDLE); i++)
		usleep(1000);	/* a 1080p60 frame takes 16.7 ms */
	if (!(rd(TPG_AP_CTRL) & AP_IDLE))
		fprintf(stderr, "%s: warning: TPG not idle (ap_ctrl 0x%02x); "
			"is the 148.5 MHz video clock running?\n",
			argv[0], rd(TPG_AP_CTRL));

	wr(TPG_WIDTH, width);
	wr(TPG_HEIGHT, height);
	wr(TPG_COLORFORMAT, FMT_RGB);
	wr(TPG_BCKGNDID, id);
	wr(TPG_OVRLAYID, 0);
	wr(TPG_MOTIONSPEED, speed);
	wr(TPG_BCK_MOTION_EN, speed != 0);
	wr(TPG_AP_CTRL, AP_AUTO_RESTART | AP_START);

	printf("TPG %ux%u %s (%d)%s\n", width, height, patterns[id], id,
	       speed ? ", moving" : "");
	return 0;
}
