// SPDX-License-Identifier: GPL-2.0
/*
 * panel_switches - driver for the IBM 2030 panel_switch_regs FPGA block.
 *
 * panel_switch_regs (IBM2030.srcs/sources_1/new/panel_switch_regs.vhd) holds
 * one register for each front panel switch. Each value is ORed in the FPGA
 * with the same switch on the MAX7318 panel, so 0 (Off, or Process) leaves
 * the panel switch in control.
 *
 * Every switch is a character device, /dev/Sw_Start, /dev/SwA, /dev/Sw_Rate
 * and so on. Writing a value sets the switch. Reading gives, as text, the
 * setting the CPU is using: the panel switch, the board pushbuttons and slide
 * switches and the written value together, after the debounce. So a read
 * can differ from what was written, and a pushbutton shows on about 2 ms
 * after it is written. Values are not case sensitive, and spaces, '_' and '-' in them are
 * ignored, so "single cycle", "Single_Cycle" and "SINGLECYCLE" are the same.
 * Any prefix of a name that fits only one position will do, so "sing" or "s"
 * for SingleCycle; a name that is complete wins, so "F" on SwE is F, not FI or
 * FT. A prefix that fits more than one position is refused (EINVAL).
 *
 *   Pushbuttons and toggles    On, Off, 1, 0, or Press (on for 100 ms, then off);
 *                              "Press <ms>" holds it for <ms> milliseconds,
 *                              1-60000, and a signal releases it early
 *   SwA-SwD, SwF-SwJ           a hex digit 0-9, A-F; or several, which set
 *                              this switch and the next ones in the order
 *                              A B C D F G H J (E is skipped), so "89AB" on
 *                              SwA sets A to D
 *   SwE                        a position name (MS, LS, I, J, U, V, L, T, D, R,
 *                              S, G, H, FI, FT, GS, GT, GUV, HS, HT, HUV, Q, C,
 *                              F, TT, TI, JI; also AS for LS, GCD and HCD), or
 *                              its number 0-26 in decimal
 *   Sw_Rate                    Process, InstructionStep (InstrStep), SingleCycle
 *   Sw_Chk                     Process, Diagnostic, Disable, Stop, Restart
 *   Sw_AC                      Process, SARDelayedStop, SARStop, SARRestart,
 *                              ROARResetStoreBypass, ROARReset,
 *                              ROARResetWithoutReset, EarlyROARStop, ROARStop,
 *                              ROARSync
 *   Sw_Proc                    Process, InhibitCFStop, Scan
 * The last five also take the position's number (0 is Process), as in the
 * register map.
 *
 * Example:  echo 4 > /dev/SwA; echo press > /dev/Sw_Start; cat /dev/Sw_Rate
 */

#include <linux/clk.h>
#include <linux/ctype.h>
#include <linux/delay.h>
#include <linux/fs.h>
#include <linux/io.h>
#include <linux/kernel.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/slab.h>
#include <linux/string.h>
#include <linux/uaccess.h>

#define REG_INFO	0x7C
#define REG_STATE	0x80		/* + 4 * n: the setting in use of switch n */
#define INFO_MAGIC	0x53570000	/* "SW" in bits 31-16 */
#define PRESS_MS	100		/* how long "Press" holds a pushbutton */
#define PRESS_MAX_MS	60000		/* longest "Press <ms>" */
#define SW_PRESS	0x100		/* sw_parse() value for "Press" */

enum sw_kind { K_BUTTON, K_HEX, K_LIST };

struct sw_def {
	const char *name;		/* /dev name */
	enum sw_kind kind;
	unsigned int max;		/* highest value */
	const char * const *names;	/* K_LIST: position names, value order */
	bool decimal;			/* K_LIST: numbers are decimal, not hex */
};

/* Position names: the first is the one read back, others are aliases */
static const char * const button_names[] = { "Off", "On", NULL };
static const char * const e_names[] = {
	"MS", "LS", "I", "J", "U", "V", "L", "T", "D", "R", "S", "G", "H", "FI", "FT",
	"GS", "GT", "GUV", "HS", "HT", "HUV", "Q", "C", "F", "TT", "TI", "JI", NULL
};
static const struct { const char *alias; unsigned int value; } e_aliases[] = {
	{ "AS", 1 }, { "GCD", 17 }, { "GUVGCD", 17 }, { "HCD", 20 }, { "HUVHCD", 20 },
};
static const char * const rate_names[] = {
	"Process", "InstructionStep", "SingleCycle", NULL
};
static const char * const chk_names[] = {
	"Process", "Diagnostic", "Disable", "Stop", "Restart", NULL
};
static const char * const ac_names[] = {
	"Process", "SARDelayedStop", "SARStop", "SARRestart", "ROARResetStoreBypass",
	"ROARReset", "ROARResetWithoutReset", "EarlyROARStop", "ROARStop", "ROARSync",
	NULL
};
static const char * const proc_names[] = {
	"Process", "InhibitCFStop", "Scan", NULL
};
/*
 * Other spellings of list positions, as in the VHDL signal names. Only those
 * that are not a start of the position name: prefixes match anyway.
 */
static const struct { const char *alias; const char * const *list; unsigned int value; } list_aliases[] = {
	{ "InstrStep", rate_names, 1 }, { "IS", rate_names, 1 }, { "SC", rate_names, 2 },
	{ "SARDlydStop", ac_names, 1 }, { "ROARResttStorBypass", ac_names, 4 },
	{ "ROARRestt", ac_names, 5 }, { "ROARResttWithoutRst", ac_names, 6 },
	{ "InhCFStop", proc_names, 1 }, { "ROSScan", proc_names, 2 },
};

/* In register order: switch n is at offset 4 * n */
static const struct sw_def switches[] = {
	{ "Sw_PowerOff",   K_BUTTON, 1, button_names },
	{ "Sw_Interrupt",  K_BUTTON, 1, button_names },
	{ "Sw_Start",      K_BUTTON, 1, button_names },
	{ "Sw_SetIC",      K_BUTTON, 1, button_names },
	{ "Sw_CheckReset", K_BUTTON, 1, button_names },
	{ "Sw_Stop",       K_BUTTON, 1, button_names },
	{ "Sw_IntTmr",     K_BUTTON, 1, button_names },
	{ "Sw_Store",      K_BUTTON, 1, button_names },
	{ "Sw_LampTest",   K_BUTTON, 1, button_names },
	{ "Sw_Display",    K_BUTTON, 1, button_names },
	{ "SwA",  K_HEX, 15 },
	{ "SwB",  K_HEX, 15 },
	{ "SwC",  K_HEX, 15 },
	{ "SwD",  K_HEX, 15 },
	{ "SwE",  K_LIST, 26, e_names, true },
	{ "SwF",  K_HEX, 15 },
	{ "SwG",  K_HEX, 15 },
	{ "SwH",  K_HEX, 15 },
	{ "SwJ",  K_HEX, 15 },
	{ "Sw_Rate", K_LIST, 2, rate_names },
	{ "Sw_Chk",  K_LIST, 4, chk_names },
	{ "Sw_AC",   K_LIST, 9, ac_names },
	{ "Sw_Proc", K_LIST, 2, proc_names },
	{ "Sw_Load",        K_BUTTON, 1, button_names },
	{ "Sw_SystemReset", K_BUTTON, 1, button_names },
	{ "Sw_RoarReset",   K_BUTTON, 1, button_names },
};
#define NUM_SWITCHES ARRAY_SIZE(switches)

/*
 * Compare a value with a name, ignoring case and any spaces, '_' and '-' in
 * the name (the value has none). With prefix, the value need only be the
 * start of the name.
 */
static bool sw_match(const char *val, const char *name, bool prefix)
{
	for (;;) {
		while (*name == ' ' || *name == '_' || *name == '-')
			name++;
		if (!*val)
			return prefix || !*name;
		if (!*name || tolower(*val) != tolower(*name))
			return false;
		val++;
		name++;
	}
}

/* A candidate name: lookup state, collecting the values that match */
struct sw_lookup {
	const char *val;
	bool prefix;
	int value;		/* -ENOENT none yet, -EINVAL more than one */
};

static void sw_try(struct sw_lookup *l, const char *name, int value)
{
	if (!sw_match(l->val, name, l->prefix) || l->value == value)
		return;
	l->value = l->value == -ENOENT ? value : -EINVAL;
}

/*
 * The value of a named position: an exact name first, otherwise a prefix that
 * fits names of one position only. -ENOENT if nothing fits, -EINVAL if the
 * prefix is ambiguous.
 */
static int sw_lookup_name(const struct sw_def *d, const char *val)
{
	struct sw_lookup l = { .val = val };
	unsigned int i;

	for (;;) {
		l.value = -ENOENT;
		for (i = 0; d->names[i]; i++)
			sw_try(&l, d->names[i], i);
		if (d->kind == K_BUTTON)
			sw_try(&l, "Press", SW_PRESS);
		if (d->names == e_names)
			for (i = 0; i < ARRAY_SIZE(e_aliases); i++)
				sw_try(&l, e_aliases[i].alias, e_aliases[i].value);
		for (i = 0; i < ARRAY_SIZE(list_aliases); i++)
			if (list_aliases[i].list == d->names)
				sw_try(&l, list_aliases[i].alias, list_aliases[i].value);
		if (l.value != -ENOENT || l.prefix)
			return l.value;
		l.prefix = true;
	}
}

/*
 * The value of a switch from text: val is the written text with spaces, '_'
 * and '-' removed. Returns the value, SW_PRESS for a pushbutton's Press, or
 * -EINVAL.
 */
static int sw_parse(const struct sw_def *d, const char *val)
{
	unsigned int v;
	int ret;

	if (!*val)
		return -EINVAL;

	/* Names first: some E positions (C, D, F) are also hex digits */
	if (d->names) {
		ret = sw_lookup_name(d, val);
		if (ret != -ENOENT)
			return ret;
	}

	switch (d->kind) {
	case K_BUTTON:
	case K_HEX:
		if (!val[1] && isxdigit(val[0]) && hex_to_bin(val[0]) <= d->max)
			return hex_to_bin(val[0]);
		return -EINVAL;
	case K_LIST:
		if (kstrtouint(val, d->decimal ? 10 : 16, &v) || v > d->max)
			return -EINVAL;
		return v;
	}
	return -EINVAL;
}

/*
 * The hex rotaries that a string of hex digits written to switch index sets:
 * index and the hex switches after it, one per digit. Fills targets with
 * their indexes and values. Returns the number of digits, or -EINVAL if the
 * string is not all hex digits or has more digits than there are switches.
 */
/*
 * "Press <ms>" for a pushbutton: val (spaces removed) is "press" and a
 * number. Returns the time in ms, 0 if val is not of that form, or -EINVAL
 * if the time is not 1 to PRESS_MAX_MS.
 */
static int sw_press_time(const char *val)
{
	unsigned int ms;

	if (strncasecmp(val, "press", 5) || !isdigit(val[5]))
		return 0;
	if (kstrtouint(val + 5, 10, &ms) || ms < 1 || ms > PRESS_MAX_MS)
		return -EINVAL;
	return ms;
}

static int sw_hex_string(const struct sw_def *defs, unsigned int count, unsigned int index,
			 const char *val, unsigned int *targets, unsigned int *values)
{
	unsigned int i, n = 0;

	for (i = index; i < count && val[n]; i++) {
		if (defs[i].kind != K_HEX)
			continue;
		if (!isxdigit(val[n]))
			return -EINVAL;
		targets[n] = i;
		values[n] = hex_to_bin(val[n]);
		n++;
	}
	return val[n] || !n ? -EINVAL : n;
}

/* The text read back for a switch value */
static int sw_format(const struct sw_def *d, unsigned int v, char *buf, size_t size)
{
	switch (d->kind) {
	case K_BUTTON:
		return scnprintf(buf, size, "%s\n", v ? "On" : "Off");
	case K_HEX:
		return scnprintf(buf, size, "%X\n", v);
	case K_LIST:
		if (v <= d->max)
			return scnprintf(buf, size, "%s\n", d->names[v]);
		return scnprintf(buf, size, "%u\n", v);
	}
	return 0;
}

struct panel_switches;

struct sw_dev {
	struct miscdevice misc;
	struct panel_switches *ps;
	const struct sw_def *def;
	unsigned int index;
	struct mutex lock;		/* one write (or Press) at a time */
};

struct panel_switches {
	void __iomem *base;
	unsigned int count;		/* switches registered */
	struct sw_dev sw[NUM_SWITCHES];
};

/* The setting the CPU is using (not the value written) */
static u32 sw_read_state(struct sw_dev *s)
{
	return ioread32(s->ps->base + REG_STATE + 4 * s->index);
}

static void sw_write_reg(struct sw_dev *s, u32 v)
{
	iowrite32(v, s->ps->base + 4 * s->index);
}

static struct sw_dev *file_sw(struct file *file)
{
	return container_of(file->private_data, struct sw_dev, misc);
}

static ssize_t sw_read(struct file *file, char __user *ubuf, size_t len, loff_t *ppos)
{
	struct sw_dev *s = file_sw(file);
	char buf[32];
	int n;

	n = sw_format(s->def, sw_read_state(s), buf, sizeof(buf));
	return simple_read_from_buffer(ubuf, len, ppos, buf, n);
}

static ssize_t sw_write(struct file *file, const char __user *ubuf, size_t len, loff_t *ppos)
{
	struct sw_dev *s = file_sw(file);
	char buf[48], val[48];
	size_t i, n = 0;
	int press_ms;
	int v;

	if (len >= sizeof(buf))
		return -EINVAL;
	if (copy_from_user(buf, ubuf, len))
		return -EFAULT;
	buf[len] = '\0';

	/* Drop spaces, '_', '-' and line ends */
	for (i = 0; i < len; i++)
		if (!isspace(buf[i]) && buf[i] != '_' && buf[i] != '-')
			val[n++] = buf[i];
	val[n] = '\0';

	/* Several hex digits: this hex rotary and the following ones */
	if (s->def->kind == K_HEX && n > 1) {
		unsigned int targets[NUM_SWITCHES], values[NUM_SWITCHES];
		int count = sw_hex_string(switches, s->ps->count, s->index, val, targets, values);

		if (count < 0)
			return count;
		for (i = 0; i < count; i++)
			sw_write_reg(&s->ps->sw[targets[i]], values[i]);
		return len;
	}

	press_ms = s->def->kind == K_BUTTON ? sw_press_time(val) : 0;
	if (press_ms < 0)
		return press_ms;
	if (press_ms) {
		v = 1;
	} else {
		v = sw_parse(s->def, val);
		if (v < 0)
			return v;
		if (v == SW_PRESS) {
			v = 1;
			press_ms = PRESS_MS;
		}
	}

	if (mutex_lock_interruptible(&s->lock))
		return -ERESTARTSYS;
	sw_write_reg(s, v);
	if (press_ms) {
		/* A signal (Ctrl-C) ends the press early: it is released anyway */
		msleep_interruptible(press_ms);
		sw_write_reg(s, 0);
	}
	mutex_unlock(&s->lock);
	return len;
}

static const struct file_operations sw_fops = {
	.owner	= THIS_MODULE,
	.read	= sw_read,
	.write	= sw_write,
};

static void ps_deregister(struct panel_switches *ps)
{
	while (ps->count)
		misc_deregister(&ps->sw[--ps->count].misc);
}

static int ps_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct panel_switches *ps;
	struct clk *clk;
	unsigned int i;
	u32 info;
	int ret;

	ps = devm_kzalloc(dev, sizeof(*ps), GFP_KERNEL);
	if (!ps)
		return -ENOMEM;

	ps->base = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(ps->base))
		return PTR_ERR(ps->base);

	/* s_axi_aclk (FCLK_CLK0): keep it running */
	clk = devm_clk_get_optional_enabled(dev, NULL);
	if (IS_ERR(clk))
		return dev_err_probe(dev, PTR_ERR(clk), "cannot enable clock\n");

	info = ioread32(ps->base + REG_INFO);
	if ((info & 0xFFFF0000) != INFO_MAGIC)
		return dev_err_probe(dev, -ENODEV, "not a panel_switch_regs block (INFO %08x)\n", info);
	if ((info & 0xFF) != NUM_SWITCHES)
		dev_warn(dev, "block has %u switches, driver %zu\n", info & 0xFF, NUM_SWITCHES);

	platform_set_drvdata(pdev, ps);
	for (i = 0; i < NUM_SWITCHES && i < (info & 0xFF); i++) {
		struct sw_dev *s = &ps->sw[i];

		s->ps = ps;
		s->def = &switches[i];
		s->index = i;
		mutex_init(&s->lock);
		s->misc.minor = MISC_DYNAMIC_MINOR;
		s->misc.name = switches[i].name;
		s->misc.fops = &sw_fops;
		s->misc.parent = dev;
		s->misc.mode = 0666;
		ret = misc_register(&s->misc);
		if (ret) {
			ps_deregister(ps);
			return dev_err_probe(dev, ret, "misc_register(%s) failed\n", switches[i].name);
		}
		ps->count++;
	}

	dev_info(dev, "%u front panel switches, /dev/Sw*\n", ps->count);
	return 0;
}

static void ps_remove(struct platform_device *pdev)
{
	ps_deregister(platform_get_drvdata(pdev));
}

static const struct of_device_id ps_of_match[] = {
	{ .compatible = "xlnx,panel-switch-regs-1.0" },
	{ }
};
MODULE_DEVICE_TABLE(of, ps_of_match);

static struct platform_driver ps_driver = {
	.probe	= ps_probe,
	.remove	= ps_remove,
	.driver	= {
		.name		= "panel_switches",
		.of_match_table	= ps_of_match,
	},
};
module_platform_driver(ps_driver);

MODULE_DESCRIPTION("IBM 2030 front panel switches set from Linux");
MODULE_LICENSE("GPL");
