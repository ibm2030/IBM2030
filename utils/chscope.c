/*
 * chscope - capture and show the multiplexor channel with channel_scope
 *
 * Lawrence Wilkinson lawrence@ljw.me.uk http://www.ljw.me.uk/ibm360
 *
 * channel_scope (IBM2030.srcs/sources_1/new/channel_scope.vhd) sits in the
 * channel chain between ibm2030_0 and the first device and records Bus Out,
 * Bus In and all the tags in block RAM each time any of them changes. This
 * program sets the trigger, arms it, waits for the capture and writes it out
 * as a VCD file (for GTKWave) or as a listing. It maps the scope through
 * /dev/chscope (the channel_scope driver, mode 0666), so any user can run it.
 * With -a, or without the driver, it uses /dev/mem instead, which needs root;
 * the address then comes from -a or from the device tree (a node named
 * channel-scope@<address> under /amba_pl).
 *
 * Usage:
 *   chscope [options] capture   arm, wait for the capture, write it out
 *   chscope [options] arm       set the trigger and arm, then return
 *   chscope [options] dump      write out the last capture (stops it first)
 *   chscope stop                stop capturing (keeps what was recorded)
 *   chscope force               trigger now
 *   chscope status              registers and the live channel signals
 *   chscope live                show the channel signals as they change
 *
 * Options:
 *   -a <address>   scope base address, through /dev/mem (default: /dev/chscope)
 *   -T <trigger>   trigger condition, terms separated by commas:
 *                    ADR_OUT=1 CMD_OUT=0 ... (any tag, see -h), or just
 *                    CMD_OUT for =1 and !CMD_OUT for =0
 *                    BUSO=<hex byte>, BUSI=<hex byte> (parity not compared)
 *                    BUSO.P=<0|1>, BUSI.P=<0|1> (the parity lines)
 *                  No -T: trigger at once.
 *   -e             edge: trigger on a change from no match to match
 *   -p <n>[%]      entries to keep from the trigger on (default: half);
 *                  with % a percentage of the buffer
 *   -F             no settling filter (record samples that last one clock)
 *   -t <seconds>   capture: give up waiting after this long, keep what there is
 *   -o <file>      output file (default: standard output)
 *   -l             output a listing instead of VCD
 *
 * Example: catch a Read command (02) to the reader at 00C and what follows:
 *   chscope -T CMD_OUT,BUSO=02 -e -p 90% -o read.vcd capture
 * Interrupting capture with Ctrl-C stops the scope and writes what it has.
 */

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define SCOPE_SPAN	0x20000UL
#define SCOPE_DEV	"/dev/chscope"
#define SCOPE_DT_DIR	"/proc/device-tree/amba_pl"
#define DT_PREFIX	"channel-scope@"

/* Registers */
#define R_CONFIG	0x00
#define R_CONTROL	0x04
#define R_STATUS	0x08
#define R_POSTTRIG	0x0c
#define R_WRPTR		0x10
#define R_TRIGPTR	0x14
#define R_MASK0		0x18
#define R_VALUE0	0x1c
#define R_MASK1		0x20
#define R_VALUE1	0x24
#define R_LIVE0		0x28
#define R_LIVE1		0x2c
#define R_BUFFER	0x10000

#define CTL_ARM		0x001
#define CTL_STOP	0x002
#define CTL_FORCE	0x004
#define CTL_EDGE	0x100
#define CTL_IRQ_EN	0x200
#define CTL_NOFILTER	0x400

#define ST_RUNNING	0x1
#define ST_TRIGGERED	0x2
#define ST_DONE		0x4
#define ST_WRAPPED	0x8
#define ST_ENTRIES(s)	((s) >> 16)

/* Sample entry: word 0 bits */
#define W0_BUSO(w)	((w) & 0xff)
#define W0_BUSO_P	8
/* Word 1 */
#define W1_BUSI(w)	((w) & 0xff)
#define W1_BUSI_P	8
#define W1_TRIGGER	9
#define W1_DELTA(w)	((w) >> 10)

struct tag {
	const char *name;	/* signal name, as in the VHDL */
	const char *shortname;	/* listing column */
	int word, bit;
};

/* Out-tags then in-tags, in the order shown */
static const struct tag tags[] = {
	{ "ADR_OUT", "ADR", 0,  9 },
	{ "CMD_OUT", "CMD", 0, 10 },
	{ "SRV_OUT", "SRV", 0, 11 },
	{ "OPL_OUT", "OPL", 0, 12 },
	{ "HLD_OUT", "HLD", 0, 13 },
	{ "SEL_OUT", "SEL", 0, 14 },
	{ "SUP_OUT", "SUP", 0, 15 },
	{ "MTR_OUT", "MTR", 0, 16 },
	{ "CLK_OUT", "CLK", 0, 17 },
	{ "ADR_IN",  "ADR", 0, 18 },
	{ "STA_IN",  "STA", 0, 19 },
	{ "SRV_IN",  "SRV", 0, 20 },
	{ "OPL_IN",  "OPL", 0, 21 },
	{ "SEL_IN",  "SEL", 0, 22 },
	{ "REQ_IN",  "REQ", 0, 23 },
	{ "MTR_IN",  "MTR", 0, 24 },
};
#define NTAGS		(sizeof(tags) / sizeof(tags[0]))
#define NOUT		9	/* tags[0..8] are out-tags */

struct entry {
	uint32_t w[2];
};

static volatile uint32_t *regs;
static volatile sig_atomic_t interrupted;

static uint32_t rd(unsigned int off)
{
	return regs[off / 4];
}

static void wr(unsigned int off, uint32_t v)
{
	regs[off / 4] = v;
}

static void die(const char *fmt, const char *arg)
{
	fprintf(stderr, "chscope: ");
	fprintf(stderr, fmt, arg);
	fputc('\n', stderr);
	exit(1);
}

static void on_signal(int sig)
{
	(void)sig;
	interrupted = 1;
}

/* Base address of the first channel-scope node in the device tree, or 0 */
static unsigned long dt_base(void)
{
	DIR *d = opendir(SCOPE_DT_DIR);
	struct dirent *e;
	unsigned long base = 0;

	if (!d)
		return 0;
	while ((e = readdir(d)) != NULL) {
		if (strncmp(e->d_name, DT_PREFIX, strlen(DT_PREFIX)) == 0) {
			base = strtoul(e->d_name + strlen(DT_PREFIX), NULL, 16);
			break;
		}
	}
	closedir(d);
	return base;
}

/*
 * Map the scope: through /dev/chscope, or, with -a (base != 0) or without the
 * driver, through /dev/mem at base (default: from the device tree)
 */
static void map_scope(unsigned long base)
{
	int fd;
	void *p;
	uint32_t config;
	char where[64];

	if (base == 0) {
		fd = open(SCOPE_DEV, O_RDWR);
		if (fd >= 0) {
			p = mmap(NULL, SCOPE_SPAN, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
			if (p == MAP_FAILED)
				die("cannot map " SCOPE_DEV ": %s", strerror(errno));
			close(fd);
			snprintf(where, sizeof(where), "%s", SCOPE_DEV);
			goto check;
		}
		if (errno != ENOENT && errno != ENXIO && errno != ENODEV)
			die("cannot open " SCOPE_DEV ": %s", strerror(errno));
		base = dt_base();
		if (base == 0)
			die("no " SCOPE_DEV " and no %s node in the device tree; give the address with -a",
			    SCOPE_DT_DIR "/" DT_PREFIX "*");
	}
	fd = open("/dev/mem", O_RDWR | O_SYNC);
	if (fd < 0)
		die("cannot open /dev/mem: %s (run as root, or load the channel_scope driver"
		    " and leave out -a)", strerror(errno));
	p = mmap(NULL, SCOPE_SPAN, PROT_READ | PROT_WRITE, MAP_SHARED, fd, base);
	if (p == MAP_FAILED)
		die("cannot map the scope: %s", strerror(errno));
	close(fd);
	snprintf(where, sizeof(where), "%#lx", base);
check:
	regs = p;
	config = rd(R_CONFIG);
	if ((config >> 24) != 1 || (config & 0xffff) == 0) {
		char msg[96];

		snprintf(msg, sizeof(msg), "%s (CONFIG %08x)", where, config);
		die("no channel_scope at %s", msg);
	}
}

static unsigned int depth(void)
{
	return rd(R_CONFIG) & 0xffff;
}

static unsigned int clk_mhz(void)
{
	unsigned int f = (rd(R_CONFIG) >> 16) & 0xff;

	return f ? f : 50;
}

static int bit(const struct entry *e, int word, int b)
{
	return (e->w[word] >> b) & 1;
}

/* Bus parity is good when the byte and the parity line have an odd number of 1s */
static int parity_ok(unsigned int byte, int p)
{
	return __builtin_parity(byte) ^ p;
}

/*---------------------------------------------------------------------------*/
/* Trigger                                                                   */
/*---------------------------------------------------------------------------*/

struct trigger {
	uint32_t mask[2], value[2];
};

static void set_bits(struct trigger *t, int word, uint32_t mask, uint32_t value)
{
	t->mask[word] |= mask;
	t->value[word] = (t->value[word] & ~mask) | (value & mask);
}

static void parse_trigger(char *spec, struct trigger *t)
{
	char *term, *save = NULL;

	memset(t, 0, sizeof(*t));
	for (term = strtok_r(spec, ",", &save); term; term = strtok_r(NULL, ",", &save)) {
		char *eq = strchr(term, '=');
		char *name = term;
		char whole[64];
		unsigned long v = 1;
		char *end;
		size_t i;

		snprintf(whole, sizeof(whole), "%s", term);
		while (isspace((unsigned char)*name))
			name++;
		if (*name == '!') {
			name++;
			v = 0;
		}
		if (eq) {
			*eq = '\0';
			v = strtoul(eq + 1, &end, 16);
			if (end == eq + 1 || *end)
				die("bad value in trigger term %s", whole);
		}
		if (strcasecmp(name, "BUSO") == 0) {
			if (v > 0xff)
				die("BUSO is one byte: %s", whole);
			set_bits(t, 0, 0xff, v);
		} else if (strcasecmp(name, "BUSI") == 0) {
			if (v > 0xff)
				die("BUSI is one byte: %s", whole);
			set_bits(t, 1, 0xff, v);
		} else if (strcasecmp(name, "BUSO.P") == 0) {
			set_bits(t, 0, 1u << W0_BUSO_P, (v & 1) << W0_BUSO_P);
		} else if (strcasecmp(name, "BUSI.P") == 0) {
			set_bits(t, 1, 1u << W1_BUSI_P, (v & 1) << W1_BUSI_P);
		} else {
			for (i = 0; i < NTAGS; i++)
				if (strcasecmp(name, tags[i].name) == 0)
					break;
			if (i == NTAGS)
				die("unknown signal in trigger: %s (see chscope -h)", name);
			if (v > 1)
				die("a tag is 0 or 1: %s", whole);
			set_bits(t, tags[i].word, 1u << tags[i].bit, v << tags[i].bit);
		}
	}
}

/*---------------------------------------------------------------------------*/
/* Reading a capture                                                         */
/*---------------------------------------------------------------------------*/

/* Copy the entries in time order; returns the count, sets *trig (-1 if none) */
static unsigned int read_capture(struct entry **out, int *trig)
{
	uint32_t st = rd(R_STATUS);
	unsigned int n = ST_ENTRIES(st), d = depth();
	unsigned int wp = rd(R_WRPTR), tp = rd(R_TRIGPTR);
	unsigned int first = (st & ST_WRAPPED) ? wp : 0;
	struct entry *e;
	unsigned int i, idx;

	e = calloc(n ? n : 1, sizeof(*e));
	if (!e)
		die("%s", "out of memory");
	*trig = -1;
	for (i = 0; i < n; i++) {
		idx = (first + i) % d;
		e[i].w[0] = rd(R_BUFFER + 8 * idx);
		e[i].w[1] = rd(R_BUFFER + 8 * idx + 4);
		if ((st & ST_TRIGGERED) && idx == tp)
			*trig = i;
	}
	/* The oldest entry's DELTA counts from an entry no longer there */
	if (n)
		e[0].w[1] &= (1u << 10) - 1;
	*out = e;
	return n;
}

/* Times in clock cycles from the first entry */
static unsigned long long *entry_times(const struct entry *e, unsigned int n)
{
	unsigned long long *t = calloc(n ? n : 1, sizeof(*t));
	unsigned long long now = 0;
	unsigned int i;

	if (!t)
		die("%s", "out of memory");
	for (i = 0; i < n; i++) {
		now += W1_DELTA(e[i].w[1]);
		t[i] = now;
	}
	return t;
}

static void vcd_byte(FILE *f, unsigned int v, const char *id)
{
	int b;

	fputc('b', f);
	for (b = 7; b >= 0; b--)
		fputc('0' + ((v >> b) & 1), f);
	fprintf(f, " %s\n", id);
}

static void write_vcd(FILE *f, const struct entry *e, unsigned int n, int trig)
{
	unsigned long long *t = entry_times(e, n);
	unsigned int mhz = clk_mhz();
	unsigned int ns = 1000 / mhz, ps = 1000000 / mhz;
	int use_ns = (1000 % mhz) == 0;
	unsigned int i, k;
	char tagid[NTAGS][4];
	time_t now = time(NULL);

	/* Identifiers: tags are a, b, c ...; buses and trigger below */
	for (k = 0; k < NTAGS; k++)
		snprintf(tagid[k], sizeof(tagid[k]), "%c", 'a' + k);

	fprintf(f, "$date %s$end\n", ctime(&now));
	fprintf(f, "$version chscope (IBM 2030 channel_scope) $end\n");
	fprintf(f, "$comment %u entries, sample clock %u MHz", n, mhz);
	if (trig >= 0)
		fprintf(f, ", trigger at entry %d", trig);
	fprintf(f, " $end\n");
	fprintf(f, "$timescale 1%s $end\n", use_ns ? "ns" : "ps");
	fprintf(f, "$scope module mpx $end\n");
	fprintf(f, "$var wire 8 B BUS_OUT [0:7] $end\n");
	fprintf(f, "$var wire 1 P BUS_OUT_P $end\n");
	for (k = 0; k < NOUT; k++)
		fprintf(f, "$var wire 1 %s %s $end\n", tagid[k], tags[k].name);
	fprintf(f, "$var wire 8 I BUS_IN [0:7] $end\n");
	fprintf(f, "$var wire 1 Q BUS_IN_P $end\n");
	for (k = NOUT; k < NTAGS; k++)
		fprintf(f, "$var wire 1 %s %s $end\n", tagid[k], tags[k].name);
	fprintf(f, "$var wire 1 T TRIGGER $end\n");
	fprintf(f, "$upscope $end\n$enddefinitions $end\n");

	for (i = 0; i < n; i++) {
		const struct entry *c = &e[i], *p = i ? &e[i - 1] : NULL;

		fprintf(f, "#%llu\n", t[i] * (use_ns ? ns : ps));
		if (i == 0)
			fprintf(f, "$dumpvars\n");
		if (!p || W0_BUSO(c->w[0]) != W0_BUSO(p->w[0]))
			vcd_byte(f, W0_BUSO(c->w[0]), "B");
		if (!p || bit(c, 0, W0_BUSO_P) != bit(p, 0, W0_BUSO_P))
			fprintf(f, "%dP\n", bit(c, 0, W0_BUSO_P));
		if (!p || W1_BUSI(c->w[1]) != W1_BUSI(p->w[1]))
			vcd_byte(f, W1_BUSI(c->w[1]), "I");
		if (!p || bit(c, 1, W1_BUSI_P) != bit(p, 1, W1_BUSI_P))
			fprintf(f, "%dQ\n", bit(c, 1, W1_BUSI_P));
		for (k = 0; k < NTAGS; k++)
			if (!p || bit(c, tags[k].word, tags[k].bit) != bit(p, tags[k].word, tags[k].bit))
				fprintf(f, "%d%s\n", bit(c, tags[k].word, tags[k].bit), tagid[k]);
		if (i == 0 || (int)i == trig || (int)i == trig + 1)
			fprintf(f, "%dT\n", (int)i == trig);
		if (i == 0)
			fprintf(f, "$end\n");
	}
	/* Show the last state for a moment */
	if (n)
		fprintf(f, "#%llu\n", (t[n - 1] + mhz) * (use_ns ? ns : ps));
	free(t);
}

static void tag_columns(char *buf, const struct entry *e, unsigned int from, unsigned int to)
{
	unsigned int k;

	buf[0] = '\0';
	for (k = from; k < to; k++) {
		strcat(buf, bit(e, tags[k].word, tags[k].bit) ? tags[k].shortname : "...");
		if (k + 1 < to)
			strcat(buf, " ");
	}
}

static void write_list(FILE *f, const struct entry *e, unsigned int n, int trig)
{
	unsigned long long *t = entry_times(e, n);
	double us_per_clk = 1.0 / clk_mhz();
	unsigned long long t0 = trig >= 0 ? t[trig] : 0;
	char outs[64], ins[64];
	unsigned int i;

	fprintf(f, "%u entries%s; times in microseconds from the %s\n", n,
		trig >= 0 ? "" : " (not triggered)", trig >= 0 ? "trigger" : "first entry");
	fprintf(f, "%12s  %-3s %-35s  %-3s %-27s\n", "time", "BO",
		"ADR CMD SRV OPL HLD SEL SUP MTR CLK", "BI", "ADR STA SRV OPL SEL REQ MTR");
	for (i = 0; i < n; i++) {
		const struct entry *c = &e[i];
		unsigned int bo = W0_BUSO(c->w[0]), bi = W1_BUSI(c->w[1]);

		tag_columns(outs, c, 0, NOUT);
		tag_columns(ins, c, NOUT, NTAGS);
		fprintf(f, "%12.3f  %02X%c %s  %02X%c %s%s\n",
			((double)t[i] - (double)t0) * us_per_clk,
			bo, parity_ok(bo, bit(c, 0, W0_BUSO_P)) ? ' ' : '!', outs,
			bi, parity_ok(bi, bit(c, 1, W1_BUSI_P)) ? ' ' : '!', ins,
			(int)i == trig ? "  <- trigger" : "");
	}
	fprintf(f, "(! = bad parity)\n");
	free(t);
}

static void dump(const char *outfile, int listing)
{
	struct entry *e;
	int trig;
	unsigned int n;
	FILE *f = stdout;

	if (rd(R_STATUS) & ST_RUNNING)
		wr(R_CONTROL, (rd(R_CONTROL) & ~0x7u) | CTL_STOP);
	n = read_capture(&e, &trig);
	if (outfile && strcmp(outfile, "-") != 0) {
		f = fopen(outfile, "w");
		if (!f)
			die("cannot write %s", outfile);
	}
	if (listing)
		write_list(f, e, n, trig);
	else
		write_vcd(f, e, n, trig);
	if (f != stdout) {
		fclose(f);
		fprintf(stderr, "chscope: %u entries written to %s\n", n, outfile);
	}
	free(e);
}

/*---------------------------------------------------------------------------*/
/* Status                                                                    */
/*---------------------------------------------------------------------------*/

static void show_signals(const char *label, uint32_t w0, uint32_t w1)
{
	struct entry e = { { w0, w1 } };
	char outs[64], ins[64];

	tag_columns(outs, &e, 0, NOUT);
	tag_columns(ins, &e, NOUT, NTAGS);
	printf("%sBus Out %02X%c %s | Bus In %02X%c %s\n", label,
	       W0_BUSO(w0), parity_ok(W0_BUSO(w0), bit(&e, 0, W0_BUSO_P)) ? ' ' : '!', outs,
	       W1_BUSI(w1), parity_ok(W1_BUSI(w1), bit(&e, 1, W1_BUSI_P)) ? ' ' : '!', ins);
}

static void status(void)
{
	uint32_t ctl = rd(R_CONTROL), st = rd(R_STATUS);

	printf("Depth %u entries, sample clock %u MHz\n", depth(), clk_mhz());
	printf("Control %08x:%s%s%s\n", ctl, ctl & CTL_EDGE ? " EDGE" : " LEVEL",
	       ctl & CTL_IRQ_EN ? " IRQ_EN" : "", ctl & CTL_NOFILTER ? " NOFILTER" : "");
	printf("Status  %08x:%s%s%s%s, %u entries\n", st,
	       st & ST_RUNNING ? " RUNNING" : " stopped",
	       st & ST_TRIGGERED ? " TRIGGERED" : "", st & ST_DONE ? " DONE" : "",
	       st & ST_WRAPPED ? " WRAPPED" : "", ST_ENTRIES(st));
	printf("Post-trigger %u, write pointer %u, trigger pointer %u\n",
	       rd(R_POSTTRIG), rd(R_WRPTR), rd(R_TRIGPTR));
	printf("Trigger mask %08x %03x value %08x %03x\n",
	       rd(R_MASK0), rd(R_MASK1), rd(R_VALUE0), rd(R_VALUE1));
	show_signals("Live: ", rd(R_LIVE0), rd(R_LIVE1));
}

static void live(void)
{
	uint32_t w0 = ~0u, w1 = ~0u;

	printf("Showing changes seen by polling (not every change); Ctrl-C to end\n");
	while (!interrupted) {
		uint32_t n0 = rd(R_LIVE0), n1 = rd(R_LIVE1);

		if (n0 != w0 || n1 != w1) {
			show_signals("", n0, n1);
			fflush(stdout);
			w0 = n0;
			w1 = n1;
		}
		usleep(1000);
	}
}

/*---------------------------------------------------------------------------*/

static void usage(void)
{
	size_t k;

	fprintf(stderr,
		"usage: chscope [options] capture|arm|dump|stop|force|status|live\n"
		"  -a <address>  scope base address, through /dev/mem (default: /dev/chscope)\n"
		"  -T <trigger>  e.g. CMD_OUT,BUSO=02 or ADR_OUT=1,BUSO=0C,!SEL_OUT\n"
		"                (no -T: trigger at once)\n"
		"  -e            trigger on a change to a match (edge)\n"
		"  -p <n>[%%]     entries from the trigger on (default half the buffer)\n"
		"  -F            no settling filter\n"
		"  -t <seconds>  capture: stop waiting after this long\n"
		"  -o <file>     output file (default standard output)\n"
		"  -l            listing instead of VCD\n"
		"Trigger signals: BUSO BUSI BUSO.P BUSI.P");
	for (k = 0; k < NTAGS; k++)
		fprintf(stderr, " %s", tags[k].name);
	fprintf(stderr, "\n");
	exit(2);
}

int main(int argc, char *argv[])
{
	unsigned long base = 0;
	char *trigspec = NULL, *outfile = NULL, *posttrig = NULL;
	int edge = 0, nofilter = 0, listing = 0, opt;
	double timeout = 0;
	const char *cmd;
	struct trigger trig;
	struct sigaction sa;

	while ((opt = getopt(argc, argv, "a:T:ep:Ft:o:lh")) != -1) {
		switch (opt) {
		case 'a':
			base = strtoul(optarg, NULL, 0);
			break;
		case 'T':
			trigspec = optarg;
			break;
		case 'e':
			edge = 1;
			break;
		case 'p':
			posttrig = optarg;
			break;
		case 'F':
			nofilter = 1;
			break;
		case 't':
			timeout = atof(optarg);
			break;
		case 'o':
			outfile = optarg;
			break;
		case 'l':
			listing = 1;
			break;
		default:
			usage();
		}
	}
	if (optind != argc - 1)
		usage();
	cmd = argv[optind];

	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_signal;
	sigaction(SIGINT, &sa, NULL);
	sigaction(SIGTERM, &sa, NULL);

	map_scope(base);

	if (strcmp(cmd, "status") == 0) {
		status();
	} else if (strcmp(cmd, "live") == 0) {
		live();
	} else if (strcmp(cmd, "stop") == 0) {
		wr(R_CONTROL, (rd(R_CONTROL) & ~0x7u) | CTL_STOP);
	} else if (strcmp(cmd, "force") == 0) {
		wr(R_CONTROL, (rd(R_CONTROL) & ~0x7u) | CTL_FORCE);
	} else if (strcmp(cmd, "dump") == 0) {
		dump(outfile, listing);
	} else if (strcmp(cmd, "arm") == 0 || strcmp(cmd, "capture") == 0) {
		unsigned int d = depth(), p = d / 2;
		struct timespec start, now;
		uint32_t st;

		if (trigspec) {
			char *spec = strdup(trigspec);

			parse_trigger(spec, &trig);
			free(spec);
		} else {
			memset(&trig, 0, sizeof(trig));
		}
		if (posttrig) {
			char *end;
			double v = strtod(posttrig, &end);

			if (*end == '%')
				v = v * d / 100.0;
			else if (*end)
				die("bad -p value %s", posttrig);
			p = v < 1 ? 1 : v > d ? d : (unsigned int)v;
		}
		wr(R_CONTROL, 0);			/* stop, clear mode bits */
		wr(R_MASK0, trig.mask[0]);
		wr(R_VALUE0, trig.value[0]);
		wr(R_MASK1, trig.mask[1]);
		wr(R_VALUE1, trig.value[1]);
		wr(R_POSTTRIG, p);
		wr(R_CONTROL, (edge ? CTL_EDGE : 0) | (nofilter ? CTL_NOFILTER : 0) | CTL_ARM);
		fprintf(stderr, "chscope: armed, %u entries from the trigger, %u before\n", p, d - p);
		if (strcmp(cmd, "arm") == 0)
			return 0;

		clock_gettime(CLOCK_MONOTONIC, &start);
		while (!((st = rd(R_STATUS)) & ST_DONE)) {
			if (interrupted) {
				fprintf(stderr, "chscope: interrupted\n");
				break;
			}
			if (timeout > 0) {
				clock_gettime(CLOCK_MONOTONIC, &now);
				if ((now.tv_sec - start.tv_sec) + (now.tv_nsec - start.tv_nsec) / 1e9 > timeout) {
					fprintf(stderr, "chscope: timed out\n");
					break;
				}
			}
			usleep(10000);
		}
		if (!(st & ST_TRIGGERED))
			fprintf(stderr, "chscope: not triggered\n");
		dump(outfile, listing);
	} else {
		usage();
	}
	return 0;
}
