// SPDX-License-Identifier: GPL-2.0
/*
 * s360chan - driver for the IBM 2030 channel_peripheral FPGA block.
 *
 * A channel_peripheral is the device end of an S/360 I/O device on the
 * Model 30 multiplexor channel (IBM2030.srcs/sources_1/new/channel_peripheral.vhd).
 * The hardware performs the channel interface sequences; this driver lets a
 * user program supply the device behaviour, for example a card reader, card
 * punch or printer emulation. See s360chan.h for the interface.
 *
 * Every "xlnx,channel-peripheral-1.0" device tree node becomes a character
 * device named after its block in lower case (/dev/pch00d,
 * /dev/prt00c), or /dev/s360-<address> without one. One process at a time may
 * open a device for writing and drive it; read-only opens may only read the
 * information, status and state registers and the buffer.
 *
 * Interrupt: the block's irq output is a level, high while a command is
 * waiting (STATUS.CMD_PENDING) or an operation has ended (STATUS.DONE). The
 * handler masks the line and wakes waiters; it is unmasked again once the
 * condition has been cleared by S360_START or S360_WAIT_END. Without an
 * interrupt in the device tree the driver polls every 10 ms.
 */

#include <linux/clk.h>
#include <linux/ctype.h>
#include <linux/fs.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/poll.h>
#include <linux/slab.h>
#include <linux/spinlock.h>
#include <linux/uaccess.h>
#include <linux/wait.h>

#include "s360chan.h"

/* Register map (see the header of channel_peripheral.vhd) */
#define REG_CONFIG	0x0000
#define REG_BUFSIZE	0x0004
#define REG_CONTROL	0x0008
#define REG_STATUS	0x000c
#define REG_BYTETIME	0x0010
#define REG_LENGTH	0x0014
#define REG_STATE	0x0018
#define REG_BUFFER	0x2000

#define CONFIG_ADDRESS		0x000000ffu
#define CONFIG_HIGH_PRIORITY	(1u << 8)

#define CONTROL_GO		(1u << 0)
#define CONTROL_INPUT		(1u << 1)
#define CONTROL_BURST		(1u << 2)
#define CONTROL_ATTENTION	(1u << 3)
#define CONTROL_CLEAR		(1u << 4)
#define CONTROL_STATUS_SHIFT	8

#define STATUS_EVENTS	(S360_STATUS_CMD_PENDING | S360_STATUS_DONE)
#define STATUS_STICKY	(S360_STATUS_DONE | S360_STATUS_STOPPED | \
			 S360_STATUS_RESET | S360_STATUS_HALTED)

#define BYTETIME_MAX	1000000u
#define POLL_INTERVAL	msecs_to_jiffies(10)

struct s360chan {
	struct miscdevice misc;
	struct device *dev;
	void __iomem *base;
	int irq;			/* 0 if none: poll */
	bool irq_masked;
	spinlock_t lock;		/* irq_masked */
	wait_queue_head_t wq;
	struct mutex io_lock;		/* ioctl, read, write */
	atomic_t in_use;
	bool started;			/* between S360_START and S360_WAIT_END */
	u16 bufsize;
	char devname[16];		/* /dev name, lower case */
	char name[16];			/* xlnx,name as given */
};

static inline u32 s360_rd(struct s360chan *s, u32 reg)
{
	return readl(s->base + reg);
}

static inline void s360_wr(struct s360chan *s, u32 reg, u32 val)
{
	writel(val, s->base + reg);
}

static struct s360chan *to_s360(struct file *file)
{
	/* misc_open() stores the struct miscdevice pointer in private_data */
	return container_of(file->private_data, struct s360chan, misc);
}

static irqreturn_t s360_irq(int irq, void *data)
{
	struct s360chan *s = data;

	if (!(s360_rd(s, REG_STATUS) & STATUS_EVENTS))
		return IRQ_NONE;

	/* Level interrupt that only user space can clear: mask it until then */
	spin_lock(&s->lock);
	if (!s->irq_masked) {
		disable_irq_nosync(irq);
		s->irq_masked = true;
	}
	spin_unlock(&s->lock);

	wake_up_interruptible(&s->wq);
	return IRQ_HANDLED;
}

/* Unmask the interrupt once neither event is pending */
static void s360_rearm(struct s360chan *s)
{
	unsigned long flags;

	if (s->irq <= 0)
		return;
	spin_lock_irqsave(&s->lock, flags);
	if (s->irq_masked && !(s360_rd(s, REG_STATUS) & STATUS_EVENTS)) {
		s->irq_masked = false;
		enable_irq(s->irq);
	}
	spin_unlock_irqrestore(&s->lock, flags);
}

/* Clear DONE, STOPPED, RESET and HALTED */
static void s360_clear(struct s360chan *s)
{
	s360_wr(s, REG_CONTROL, CONTROL_CLEAR);
	(void)s360_rd(s, REG_STATUS);	/* make sure the write has completed */
	s360_rearm(s);
}

/* Wait until STATUS has any bit of mask set */
static int s360_wait(struct s360chan *s, u32 mask, u32 *status, bool nonblock)
{
	long ret;
	u32 st;

	for (;;) {
		st = s360_rd(s, REG_STATUS);
		if (st & mask) {
			*status = st;
			return 0;
		}
		if (nonblock)
			return -EAGAIN;
		s360_rearm(s);
		ret = wait_event_interruptible_timeout(s->wq,
				s360_rd(s, REG_STATUS) & mask,
				s->irq > 0 ? HZ : POLL_INTERVAL);
		if (ret < 0)
			return ret;
	}
}

static long s360_get_info(struct s360chan *s, void __user *arg)
{
	struct s360_info info = { };
	u32 config = s360_rd(s, REG_CONFIG);

	strscpy(info.name, s->name, sizeof(info.name));
	info.address = config & CONFIG_ADDRESS;
	info.high_priority = !!(config & CONFIG_HIGH_PRIORITY);
	info.bufsize = s->bufsize;
	info.bytetime = s360_rd(s, REG_BYTETIME);
	return copy_to_user(arg, &info, sizeof(info)) ? -EFAULT : 0;
}

static long s360_wait_command(struct s360chan *s, void __user *arg, bool nonblock)
{
	struct s360_command cmd = { };
	u32 st;
	int ret;

	/* Drop flags left from an operation nobody waited for */
	st = s360_rd(s, REG_STATUS);
	if (!s->started && (st & STATUS_STICKY) && !(st & S360_STATUS_CMD_PENDING))
		s360_clear(s);

	ret = s360_wait(s, S360_STATUS_CMD_PENDING, &st, nonblock);
	if (ret)
		return ret;
	s->started = false;
	cmd.code = st & S360_STATUS_COMMAND;
	cmd.status = st;
	return copy_to_user(arg, &cmd, sizeof(cmd)) ? -EFAULT : 0;
}

static long s360_start(struct s360chan *s, void __user *arg)
{
	struct s360_start start;
	u32 control;

	if (copy_from_user(&start, arg, sizeof(start)))
		return -EFAULT;
	if (start.flags & ~(S360_START_INPUT | S360_START_BURST))
		return -EINVAL;
	if (!(s360_rd(s, REG_STATUS) & S360_STATUS_CMD_PENDING))
		return -EPROTO;

	control = CONTROL_GO | ((u32)start.status << CONTROL_STATUS_SHIFT);
	if (start.flags & S360_START_INPUT)
		control |= CONTROL_INPUT;
	if (start.flags & S360_START_BURST)
		control |= CONTROL_BURST;

	s360_wr(s, REG_LENGTH, min_t(u32, start.length, s->bufsize));
	s360_wr(s, REG_CONTROL, control);
	(void)s360_rd(s, REG_STATUS);	/* GO taken; CMD_PENDING now clear */
	s->started = true;
	s360_rearm(s);
	return 0;
}

static long s360_wait_end(struct s360chan *s, void __user *arg, bool nonblock)
{
	struct s360_result res = { };
	u32 st;
	int ret;

	if (!s->started)
		return -EPROTO;

	/*
	 * DONE: ending status accepted. RESET: System Reset ended everything.
	 * CMD_PENDING: a new command already replaced the finished operation.
	 */
	ret = s360_wait(s, S360_STATUS_DONE | S360_STATUS_RESET |
			   S360_STATUS_CMD_PENDING, &st, nonblock);
	if (ret)
		return ret;

	res.count = S360_STATUS_COUNT(st);
	res.status = st;
	s->started = false;
	if (st & STATUS_STICKY)
		s360_clear(s);
	return copy_to_user(arg, &res, sizeof(res)) ? -EFAULT : 0;
}

static long s360_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct s360chan *s = to_s360(file);
	void __user *uarg = (void __user *)arg;
	bool nonblock = file->f_flags & O_NONBLOCK;
	u32 val;
	long ret;

	/* A read-only open (e.g. s360dev -s) may only look at the device */
	if (!(file->f_mode & FMODE_WRITE) && cmd != S360_GET_INFO &&
	    cmd != S360_GET_STATUS && cmd != S360_GET_STATE)
		return -EBADF;

	/* The waits do not hold io_lock, so another thread can still use pread */
	switch (cmd) {
	case S360_WAIT_COMMAND:
		return s360_wait_command(s, uarg, nonblock);
	case S360_WAIT_END:
		return s360_wait_end(s, uarg, nonblock);
	}

	mutex_lock(&s->io_lock);
	switch (cmd) {
	case S360_GET_INFO:
		ret = s360_get_info(s, uarg);
		break;
	case S360_START:
		ret = s360_start(s, uarg);
		break;
	case S360_ATTENTION:
		s360_wr(s, REG_CONTROL, CONTROL_ATTENTION);
		ret = 0;
		break;
	case S360_SET_BYTETIME:
		if (get_user(val, (u32 __user *)uarg)) {
			ret = -EFAULT;
		} else if (val < 1 || val > BYTETIME_MAX) {
			ret = -EINVAL;
		} else {
			s360_wr(s, REG_BYTETIME, val);
			ret = s360_rd(s, REG_BYTETIME) == val ? 0 : -EIO;
		}
		break;
	case S360_GET_STATUS:
		ret = put_user(s360_rd(s, REG_STATUS), (u32 __user *)uarg);
		break;
	case S360_GET_STATE:
		ret = put_user(s360_rd(s, REG_STATE), (u32 __user *)uarg);
		break;
	case S360_CLEAR:
		s360_clear(s);
		ret = 0;
		break;
	default:
		ret = -ENOTTY;
	}
	mutex_unlock(&s->io_lock);
	return ret;
}

static loff_t s360_llseek(struct file *file, loff_t off, int whence)
{
	return fixed_size_llseek(file, off, whence, to_s360(file)->bufsize);
}

static ssize_t s360_read(struct file *file, char __user *buf, size_t count,
			 loff_t *ppos)
{
	struct s360chan *s = to_s360(file);
	loff_t pos = *ppos;
	void *kbuf;
	ssize_t ret;

	if (pos < 0)
		return -EINVAL;
	if (pos >= s->bufsize)
		return 0;
	count = min_t(size_t, count, s->bufsize - pos);

	kbuf = kmalloc(count, GFP_KERNEL);
	if (!kbuf)
		return -ENOMEM;
	mutex_lock(&s->io_lock);
	memcpy_fromio(kbuf, s->base + REG_BUFFER + pos, count);
	mutex_unlock(&s->io_lock);
	if (copy_to_user(buf, kbuf, count)) {
		ret = -EFAULT;
	} else {
		*ppos = pos + count;
		ret = count;
	}
	kfree(kbuf);
	return ret;
}

static ssize_t s360_write(struct file *file, const char __user *buf,
			  size_t count, loff_t *ppos)
{
	struct s360chan *s = to_s360(file);
	loff_t pos = *ppos;
	void *kbuf;

	if (pos < 0)
		return -EINVAL;
	if (pos >= s->bufsize)
		return count ? -ENOSPC : 0;
	count = min_t(size_t, count, s->bufsize - pos);

	kbuf = memdup_user(buf, count);
	if (IS_ERR(kbuf))
		return PTR_ERR(kbuf);
	mutex_lock(&s->io_lock);
	memcpy_toio(s->base + REG_BUFFER + pos, kbuf, count);
	mutex_unlock(&s->io_lock);
	kfree(kbuf);
	*ppos = pos + count;
	return count;
}

/* EPOLLIN: a command is waiting. EPOLLPRI: the operation has ended. */
static __poll_t s360_poll(struct file *file, poll_table *wait)
{
	struct s360chan *s = to_s360(file);
	__poll_t mask = 0;
	u32 st;

	poll_wait(file, &s->wq, wait);
	s360_rearm(s);
	st = s360_rd(s, REG_STATUS);
	if (st & S360_STATUS_CMD_PENDING)
		mask |= EPOLLIN | EPOLLRDNORM;
	if (s->started && (st & (S360_STATUS_DONE | S360_STATUS_RESET)))
		mask |= EPOLLPRI;
	return mask;
}

static int s360_open(struct inode *inode, struct file *file)
{
	struct s360chan *s = to_s360(file);

	/* One program drives the device; read-only opens can look at it any time */
	if (!(file->f_mode & FMODE_WRITE))
		return 0;
	if (atomic_cmpxchg(&s->in_use, 0, 1))
		return -EBUSY;
	s->started = false;
	return 0;
}

static int s360_release(struct inode *inode, struct file *file)
{
	struct s360chan *s = to_s360(file);

	if (!(file->f_mode & FMODE_WRITE))
		return 0;
	s->started = false;
	atomic_set(&s->in_use, 0);
	return 0;
}

static const struct file_operations s360_fops = {
	.owner		= THIS_MODULE,
	.open		= s360_open,
	.release	= s360_release,
	.llseek		= s360_llseek,
	.read		= s360_read,
	.write		= s360_write,
	.poll		= s360_poll,
	.unlocked_ioctl	= s360_ioctl,
	.compat_ioctl	= compat_ptr_ioctl,
};

/*
 * The block name: "xlnx,name" if present, otherwise the /aliases entry that
 * points at this node. lopper drops xlnx,name and the block labels from the
 * Linux device tree, so system-user.dtsi adds aliases such as
 * rdr00c = &RDR00C.
 */
static int s360_block_name(struct device_node *np, char *name, size_t len)
{
	struct device_node *aliases, *target;
	const char *s;
	struct property *pp;
	int ret = -ENOENT;

	if (!of_property_read_string(np, "xlnx,name", &s)) {
		strscpy(name, s, len);
		return 0;
	}

	aliases = of_find_node_by_path("/aliases");
	if (!aliases)
		return ret;
	for_each_property_of_node(aliases, pp) {
		if (!strcmp(pp->name, "name") || !strcmp(pp->name, "phandle"))
			continue;
		target = of_find_node_by_path(pp->value);
		of_node_put(target);
		if (target == np) {
			strscpy(name, pp->name, len);
			ret = 0;
			break;
		}
	}
	of_node_put(aliases);
	return ret;
}

static int s360_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct s360chan *s;
	struct clk *clk;
	u32 config;
	int i, ret;

	s = devm_kzalloc(dev, sizeof(*s), GFP_KERNEL);
	if (!s)
		return -ENOMEM;
	s->dev = dev;
	spin_lock_init(&s->lock);
	init_waitqueue_head(&s->wq);
	mutex_init(&s->io_lock);

	s->base = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(s->base))
		return PTR_ERR(s->base);

	/* s_axi_aclk (FCLK_CLK0): keep it running */
	clk = devm_clk_get_optional_enabled(dev, NULL);
	if (IS_ERR(clk))
		return dev_err_probe(dev, PTR_ERR(clk), "cannot enable clock\n");

	config = s360_rd(s, REG_CONFIG);
	s->bufsize = min_t(u32, s360_rd(s, REG_BUFSIZE), 8192);

	if (!s360_block_name(dev->of_node, s->name, sizeof(s->name))) {
		/* /dev name in lower case, block name in upper case */
		for (i = 0; s->name[i]; i++) {
			s->devname[i] = tolower(s->name[i]);
			s->name[i] = toupper(s->name[i]);
		}
	} else {
		snprintf(s->name, sizeof(s->name), "S360-%02X", config & CONFIG_ADDRESS);
		snprintf(s->devname, sizeof(s->devname), "s360-%02x", config & CONFIG_ADDRESS);
	}

	s->irq = platform_get_irq_optional(pdev, 0);
	if (s->irq == -EPROBE_DEFER)
		return s->irq;
	if (s->irq > 0) {
		ret = devm_request_irq(dev, s->irq, s360_irq, 0, s->devname, s);
		if (ret)
			return dev_err_probe(dev, ret, "cannot request irq %d\n", s->irq);
	} else {
		s->irq = 0;
		dev_warn(dev, "no interrupt: polling\n");
	}

	s->misc.minor = MISC_DYNAMIC_MINOR;
	s->misc.name = s->devname;
	s->misc.fops = &s360_fops;
	s->misc.parent = dev;
	s->misc.mode = 0666;	/* any user may drive it (one writer at a time) */

	platform_set_drvdata(pdev, s);
	ret = misc_register(&s->misc);
	if (ret)
		return dev_err_probe(dev, ret, "misc_register(%s) failed\n", s->devname);

	dev_info(dev, "/dev/%s: device %02X, %s priority, %u byte buffer, irq %d\n",
		 s->devname, config & CONFIG_ADDRESS,
		 (config & CONFIG_HIGH_PRIORITY) ? "high" : "low", s->bufsize, s->irq);
	return 0;
}

static void s360_remove(struct platform_device *pdev)
{
	struct s360chan *s = platform_get_drvdata(pdev);

	misc_deregister(&s->misc);
}

static const struct of_device_id s360_of_match[] = {
	{ .compatible = "xlnx,channel-peripheral-1.0" },
	{ }
};
MODULE_DEVICE_TABLE(of, s360_of_match);

static struct platform_driver s360_driver = {
	.probe	= s360_probe,
	.remove	= s360_remove,
	.driver	= {
		.name		= "s360chan",
		.of_match_table	= s360_of_match,
	},
};
module_platform_driver(s360_driver);

MODULE_DESCRIPTION("IBM 2030 channel peripheral (S/360 I/O device) driver");
MODULE_LICENSE("GPL");
