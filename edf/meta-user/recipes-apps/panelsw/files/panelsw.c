/*
 * panelsw - set and show the IBM 2030 front panel switches
 *
 * Lawrence Wilkinson lawrence@ljw.me.uk http://www.ljw.me.uk/ibm360
 *
 * The panel-switches driver makes each front panel switch a device,
 * /dev/Sw_Start, /dev/SwA, /dev/Sw_Rate and so on (see panel_switches.c).
 * This program finds the device from a short switch name and writes to it.
 *
 * Usage:
 *   panelsw                      show every switch's setting (A-D on one
 *                                line as ABCD, F-J as FGHJ)
 *   panelsw ABCD [<value>]       show, or set, A-D as one four-digit hex
 *                                value; FGHJ the same for F-J
 *   panelsw <switch>             press a pushbutton (100 ms), or show a switch
 *   panelsw <switch> <value>     set a rotary or selector switch
 *   panelsw <switch> [<value>] <switch> [<value>] ...
 *                                several in turn, 100 ms apart, for example
 *                                  panelsw E MS A 1000 Display
 *   panelsw -g <ms> ...          the same, <ms> milliseconds apart (0-60000)
 *   panelsw -p <ms> ...          hold pushbuttons for <ms> milliseconds (1-60000)
 *   panelsw -l                   list the switches and their values
 *
 * A switch name may be shortened to any start that fits only one switch, and
 * a complete name always wins: "A" is A, not AC, and "C" is C, not Chk.
 * Case does not matter and "Sw_" in front is ignored. Values are checked by
 * the driver, which also takes any start of a value name that fits only one
 * position ("sing" for SingleCycle); a hex value for A-D, F-J may have
 * several digits, which set the following switches too ("89AB" on A sets A
 * to D). A pushbutton is pressed for 100 ms (or -p) and released, and takes
 * no value; the driver releases it, early if panelsw is interrupted. With several switches, each update waits 100 ms after the one
 * before (after a pushbutton's release), so the CPU sees them in turn. A
 * switch named last without a value is shown instead.
 *
 * Exit status: 0 if all went well, 1 if a switch or value was refused, 2 for
 * a usage error.
 */

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define GAP_MS	100	/* default time between switch updates (-g) */
#define GAP_MAX	60000
#define PRESS_MS	100	/* default time a pushbutton is held (-p) */
#define PRESS_MAX	60000

#ifndef DEV_DIR
#define DEV_DIR	"/dev"
#endif

struct sw {
	const char *name;	/* as typed; the device is /dev/<dev> */
	const char *dev;
	bool button;		/* pushbutton: pressed, takes no value */
	const char *values;	/* for -l */
};

/* The hex rotaries' values: one string, so list() can tell them by its address */
static const char hex_values[] = "0-9, A-F; more digits set the next switches too (A B C D F G H J)";
#define HEX hex_values
/* ABCD and FGHJ: four hex rotaries as one name, set through the first of them */
static const char group_values[] = "four hex digits, 0000-FFFF";
#define GROUP group_values

static const struct sw switches[] = {
	{ "PowerOff",    "Sw_PowerOff",    true, NULL },
	{ "Interrupt",   "Sw_Interrupt",   true, NULL },
	{ "Load",        "Sw_Load",        true, NULL },
	{ "SystemReset", "Sw_SystemReset", true, NULL },
	{ "RoarReset",   "Sw_RoarReset",   true, NULL },
	{ "Start",       "Sw_Start",       true, NULL },
	{ "SetIC",       "Sw_SetIC",       true, NULL },
	{ "CheckReset",  "Sw_CheckReset",  true, NULL },
	{ "Stop",        "Sw_Stop",        true, NULL },
	{ "IntTmr",      "Sw_IntTmr",      true, NULL },
	{ "Store",       "Sw_Store",       true, NULL },
	{ "LampTest",    "Sw_LampTest",    true, NULL },
	{ "Display",     "Sw_Display",     true, NULL },
	{ "A", "SwA", false, HEX },
	{ "B", "SwB", false, HEX },
	{ "C", "SwC", false, HEX },
	{ "D", "SwD", false, HEX },
	{ "E", "SwE", false,
	  "MS LS (AS); inner I J U V L T D R S G H FI FT; outer GS GT GUV (GCD) HS HT\n"
	  "\t\tHUV (HCD) Q C F TT TI JI; or 0-26 in decimal, in that order" },
	{ "F", "SwF", false, HEX },
	{ "G", "SwG", false, HEX },
	{ "H", "SwH", false, HEX },
	{ "J", "SwJ", false, HEX },
	{ "Rate", "Sw_Rate", false, "Process InstructionStep SingleCycle, or 0-2" },
	{ "Chk",  "Sw_Chk",  false, "Process Diagnostic Disable Stop Restart, or 0-4" },
	{ "AC",   "Sw_AC",   false,
	  "Process SARDelayedStop SARStop SARRestart ROARResetStoreBypass ROARReset\n"
	  "\t\tROARResetWithoutReset EarlyROARStop ROARStop ROARSync, or 0-9" },
	{ "Proc", "Sw_Proc", false, "Process InhibitCFStop Scan, or 0-2" },
	/* Groups: the name is the switches, the device the first of them */
	{ "ABCD", "SwA", false, GROUP },
	{ "FGHJ", "SwF", false, GROUP },
};
#define NUM_SWITCHES (sizeof(switches) / sizeof(switches[0]))

/* Other names for switches, the panel's own among them */
static const struct { const char *alias; const char *name; } aliases[] = {
	{ "Check",           "Chk" },
	{ "CheckControl",    "Chk" },
	{ "AddressCompare",  "AC" },
	{ "AddrComp",        "AC" },
	{ "ROSControl",      "Proc" },
	{ "IntervalTimer",   "IntTmr" },
	{ "InterruptTimer",  "IntTmr" },
	{ "Reset",           "SystemReset" },
	{ "ROARReset",       "RoarReset" },
};

static const char *prog = "panelsw";

static void list(FILE *f);

/* Compare, ignoring case and '_', '-' and spaces; prefix: s need only start name */
static bool match(const char *s, const char *name, bool prefix)
{
	for (;;) {
		while (*s == '_' || *s == '-' || *s == ' ')
			s++;
		while (*name == '_' || *name == '-' || *name == ' ')
			name++;
		if (!*s)
			return prefix || !*name;
		if (!*name || tolower((unsigned char)*s) != tolower((unsigned char)*name))
			return false;
		s++;
		name++;
	}
}

static const struct sw *by_name(const char *name)
{
	for (size_t i = 0; i < NUM_SWITCHES; i++)
		if (!strcmp(switches[i].name, name))
			return &switches[i];
	return NULL;
}

/*
 * The switch a name means: an exact name or alias first, otherwise a start
 * that fits one switch only. NULL if none fits; *ambiguous if more than one.
 */
static const struct sw *find(const char *s, bool *ambiguous)
{
	const struct sw *found;

	*ambiguous = false;
	/* "Sw_Start", "SwA": drop the prefix (no switch name starts with "Sw") */
	if (tolower((unsigned char)s[0]) == 's' && tolower((unsigned char)s[1]) == 'w') {
		const char *t = s + 2;

		while (*t == '_')
			t++;
		if (*t)
			s = t;
	}

	for (int prefix = 0; prefix < 2; prefix++) {
		found = NULL;
		for (size_t i = 0; i < NUM_SWITCHES; i++) {
			if (!match(s, switches[i].name, prefix))
				continue;
			if (found && found != &switches[i])
				goto ambiguous;
			found = &switches[i];
		}
		for (size_t i = 0; i < sizeof(aliases) / sizeof(aliases[0]); i++) {
			const struct sw *a = by_name(aliases[i].name);

			if (!match(s, aliases[i].alias, prefix))
				continue;
			if (found && found != a)
				goto ambiguous;
			found = a;
		}
		if (found)
			return found;
	}
	return NULL;

ambiguous:
	*ambiguous = true;
	return NULL;
}

/* The candidates for an ambiguous name, for the error message */
static void print_candidates(const char *s)
{
	fprintf(stderr, "%s: \"%s\" could be:", prog, s);
	for (size_t i = 0; i < NUM_SWITCHES; i++)
		if (match(s, switches[i].name, true))
			fprintf(stderr, " %s", switches[i].name);
	for (size_t i = 0; i < sizeof(aliases) / sizeof(aliases[0]); i++)
		if (match(s, aliases[i].alias, true))
			fprintf(stderr, " %s (%s)", aliases[i].alias, aliases[i].name);
	fputc('\n', stderr);
}

/* Write text to a switch's device. 0, or -1 with a message */
static int sw_write(const struct sw *w, const char *text)
{
	char path[256];
	ssize_t n;
	int fd;

	snprintf(path, sizeof(path), DEV_DIR "/%s", w->dev);
	fd = open(path, O_WRONLY);
	if (fd < 0) {
		fprintf(stderr, "%s: %s: %s%s\n", prog, path, strerror(errno),
			errno == ENOENT ? " (is the panel-switches driver loaded?)" : "");
		return -1;
	}
	n = write(fd, text, strlen(text));
	if (n < 0) {
		int e = errno;

		close(fd);
		if (e == EINVAL)
			fprintf(stderr, "%s: %s: \"%s\" is not a value of this switch, or fits more"
				" than one (panelsw -l lists them)\n", prog, w->name, text);
		else
			fprintf(stderr, "%s: %s: %s\n", prog, path, strerror(e));
		return -1;
	}
	close(fd);
	return 0;
}

/* Read a switch's setting into buf (no newline). 0, or -1 with errno set */
static int sw_read(const struct sw *w, char *buf, size_t size)
{
	char path[256];
	ssize_t n;
	int fd;

	snprintf(path, sizeof(path), DEV_DIR "/%s", w->dev);
	fd = open(path, O_RDONLY);
	if (fd < 0)
		return -1;
	n = read(fd, buf, size - 1);
	close(fd);
	if (n < 0)
		return -1;
	buf[n] = '\0';
	buf[strcspn(buf, "\n")] = '\0';
	return 0;
}

static int show_group(const char *group);

static int show(const struct sw *w)
{
	char buf[64];

	if (w->values == GROUP)
		return show_group(w->name);

	if (sw_read(w, buf, sizeof(buf))) {
		fprintf(stderr, "%s: " DEV_DIR "/%s: %s\n", prog, w->dev, strerror(errno));
		return -1;
	}
	printf("%-12s %s\n", w->name, buf);
	return 0;
}

/* The hex rotaries shown together on one line, as the panel groups them */
static const char * const groups[] = { "ABCD", "FGHJ" };

/* A group's value: exactly four hex digits, ignoring ' ', '_' and '-' */
static bool group_value_ok(const char *v)
{
	int n = 0;

	for (; *v; v++) {
		if (*v == ' ' || *v == '_' || *v == '-')
			continue;
		if (!isxdigit((unsigned char)*v))
			return false;
		n++;
	}
	return n == 4;
}

/* Show a group of hex rotaries as one number, e.g. "ABCD  1000". 0 or -1 */
static int show_group(const char *group)
{
	char digits[8] = "", buf[64];
	int ret = 0;

	for (const char *g = group; *g; g++) {
		char name[2] = { *g, '\0' };
		const struct sw *w = by_name(name);

		if (sw_read(w, buf, sizeof(buf))) {
			fprintf(stderr, "%s: " DEV_DIR "/%s: %s\n", prog, w->dev, strerror(errno));
			ret = -1;
			buf[0] = '?';
		}
		digits[g - group] = buf[0];
	}
	printf("%-12s %s\n", group, digits);
	return ret;
}

/* The group a hex rotary is the first of, or NULL; *in_group if it is in one */
static const char *group_of(const struct sw *w, bool *in_group)
{
	*in_group = false;
	for (size_t i = 0; i < sizeof(groups) / sizeof(groups[0]); i++) {
		if (strlen(w->name) != 1 || !strchr(groups[i], w->name[0]))
			continue;
		*in_group = true;
		return groups[i][0] == w->name[0] ? groups[i] : NULL;
	}
	return NULL;
}

static int show_all(void)
{
	int ret = 0;

	for (size_t i = 0; i < NUM_SWITCHES; i++) {
		bool in_group;
		const char *group = group_of(&switches[i], &in_group);

		if (switches[i].values == GROUP)
			continue;	/* shown at its first switch */
		if (in_group) {
			/* A B C D and F G H J: one line each, at A and at F */
			if (group && show_group(group))
				ret = -1;
		} else if (show(&switches[i])) {
			ret = -1;
		}
	}
	return ret;
}

/* The switches, their values and the other names, for -l and usage() */
static void list(FILE *f)
{
	fprintf(f, "Pushbuttons (pressed for 100 ms or -p, no value):\n ");
	for (size_t i = 0; i < NUM_SWITCHES; i++)
		if (switches[i].button)
			fprintf(f, " %s", switches[i].name);
	fprintf(f, "\n\nHex rotaries, 0-9 and A-F (more digits set the next ones too):\n ");
	for (size_t i = 0; i < NUM_SWITCHES; i++)
		if (!switches[i].button && switches[i].values == HEX)
			fprintf(f, " %s", switches[i].name);
	fprintf(f, "\n  and four at a time, as four hex digits (0000-FFFF):");
	for (size_t i = 0; i < NUM_SWITCHES; i++)
		if (switches[i].values == GROUP)
			fprintf(f, " %s", switches[i].name);
	fprintf(f, "\n\nOther switches and their values:\n");
	for (size_t i = 0; i < NUM_SWITCHES; i++)
		if (!switches[i].button && switches[i].values != HEX && switches[i].values != GROUP)
			fprintf(f, "  %-6s\t%s\n", switches[i].name, switches[i].values);
	fprintf(f, "\nOther names:");
	for (size_t i = 0; i < sizeof(aliases) / sizeof(aliases[0]); i++)
		fprintf(f, " %s (%s)", aliases[i].alias, aliases[i].name);
	fprintf(f, "\n\nNames and values may be shortened to any start that fits only one;\n"
		"a complete name wins (C is C, not Chk). Case does not matter.\n");
}

static void sleep_ms(long ms)
{
	struct timespec ts = { ms / 1000, (ms % 1000) * 1000000L };

	while (nanosleep(&ts, &ts) && errno == EINTR)
		;
}

static void usage(void)
{
	fprintf(stderr,
		"usage: %s                          show every switch\n"
		"       %s <switch>                 press a pushbutton, or show a switch\n"
		"       %s <switch> [<value>] ...   set switches in turn, 100 ms apart (-g)\n"
		"                                   (pushbuttons take no value)\n"
		"       %s -l                       list the switches and their values\n"
		"options: -g <ms>   time between switch updates, 0-%d ms (default %d)\n"
		"         -p <ms>   time a pushbutton is held, 1-%d ms (default %d)\n"
		"example: %s -g 500 E MS A 1000 Display\n\n",
		prog, prog, prog, prog, GAP_MAX, GAP_MS, PRESS_MAX, PRESS_MS, prog);
	list(stderr);
}

int main(int argc, char **argv)
{
	int status = 0, opt;
	long gap = GAP_MS, press = PRESS_MS;
	char *end;

	if (argc > 1 && !strcmp(argv[1], "--help")) {
		usage();
		return 0;
	}
	/* '+': options only before the first switch name */
	while ((opt = getopt(argc, argv, "+g:p:lh")) != -1) {
		switch (opt) {
		case 'g':
			errno = 0;
			gap = strtol(optarg, &end, 10);
			if (errno || end == optarg || *end || gap < 0 || gap > GAP_MAX) {
				fprintf(stderr, "%s: -g %s: not 0-%d (milliseconds)\n",
					prog, optarg, GAP_MAX);
				return 2;
			}
			break;
		case 'p':
			errno = 0;
			press = strtol(optarg, &end, 10);
			if (errno || end == optarg || *end || press < 1 || press > PRESS_MAX) {
				fprintf(stderr, "%s: -p %s: not 1-%d (milliseconds)\n",
					prog, optarg, PRESS_MAX);
				return 2;
			}
			break;
		case 'l':
			list(stdout);
			return 0;
		case 'h':
			usage();
			return 0;
		default:
			usage();
			return 2;
		}
	}
	if (optind == argc)
		return show_all() ? 1 : 0;

	bool updated = false;	/* a switch has been set: wait before the next */

	for (int i = optind; i < argc; i++) {
		bool ambiguous;
		const struct sw *w = find(argv[i], &ambiguous);

		if (!w) {
			if (ambiguous)
				print_candidates(argv[i]);
			else
				fprintf(stderr, "%s: no switch \"%s\" (panelsw -l lists them)\n",
					prog, argv[i]);
			return 2;
		}

		if (w->button || i + 1 < argc) {
			if (updated)
				sleep_ms(gap);
			if (w->button) {
				/* The driver holds it for press ms, then releases it */
				char text[32];

				snprintf(text, sizeof(text), "press %ld", press);
				if (sw_write(w, text))
					return 1;
			} else {
				/*
				 * The next word is the value, always: so "A Display"
				 * sets A to "Display", which the driver refuses.
				 */
				const char *value = argv[++i];

				if (w->values == GROUP && !group_value_ok(value)) {
					fprintf(stderr, "%s: %s: \"%s\" is not four hex digits\n",
						prog, w->name, value);
					return 1;
				}
				/* A group is written to its first switch, which sets all four */
				if (sw_write(w, value))
					return 1;
			}
			updated = true;
		} else if (show(w)) {
			/* The last word, a switch with no value: show it */
			status = 1;
		}
	}
	return status;
}
