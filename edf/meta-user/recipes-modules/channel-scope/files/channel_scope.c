// SPDX-License-Identifier: GPL-2.0
/*
 * channel_scope - /dev/chscope for the IBM 2030 channel_scope FPGA block
 *
 * The "xlnx,channel-scope-1.0" device tree node (channel_scope.vhd, between
 * ibm2030_0 and the first channel device) becomes /dev/chscope, mode 0666, so
 * that chscope can map the scope's registers and capture buffer without root
 * or /dev/mem. A second scope, if there were one, would be /dev/chscope1.
 *
 * Supported file operations:
 *   mmap   uncached mapping of the whole register window (CONFIG at offset 0,
 *          the capture buffer at 0x10000); the offset must be 0.
 *
 * The registers are described in channel_scope.vhd and used by chscope.c.
 */

#include <linux/fs.h>
#include <linux/io.h>
#include <linux/miscdevice.h>
#include <linux/mm.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/slab.h>

#define REG_CONFIG	0x00
#define SCOPE_VERSION	1	/* CONFIG[31:24] */

struct chscope {
	struct miscdevice misc;
	resource_size_t phys;
	resource_size_t size;
	char name[16];
};

static atomic_t chscope_count = ATOMIC_INIT(0);

static int chscope_mmap(struct file *file, struct vm_area_struct *vma)
{
	/* misc_open() stores the struct miscdevice pointer in private_data */
	struct chscope *s = container_of(file->private_data, struct chscope, misc);

	if (vma->vm_pgoff)
		return -EINVAL;

	vma->vm_page_prot = pgprot_noncached(vma->vm_page_prot);
	/* Checks the requested length against the window */
	return vm_iomap_memory(vma, s->phys, s->size);
}

static const struct file_operations chscope_fops = {
	.owner	= THIS_MODULE,
	.mmap	= chscope_mmap,
};

static int chscope_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct chscope *s;
	struct resource *res;
	void __iomem *base;
	u32 config;
	int id, ret;

	s = devm_kzalloc(dev, sizeof(*s), GFP_KERNEL);
	if (!s)
		return -ENOMEM;

	base = devm_platform_get_and_ioremap_resource(pdev, 0, &res);
	if (IS_ERR(base))
		return PTR_ERR(base);
	s->phys = res->start;
	s->size = resource_size(res);

	/* Check that the block is there (and the bitstream has it) */
	config = readl(base + REG_CONFIG);
	if ((config >> 24) != SCOPE_VERSION || (config & 0xffff) == 0)
		return dev_err_probe(dev, -ENODEV,
				     "no channel_scope at %pa (CONFIG %08x)\n",
				     &s->phys, config);

	id = atomic_inc_return(&chscope_count) - 1;
	if (id == 0)
		strscpy(s->name, "chscope", sizeof(s->name));
	else
		snprintf(s->name, sizeof(s->name), "chscope%d", id);

	s->misc.minor = MISC_DYNAMIC_MINOR;
	s->misc.name = s->name;
	s->misc.fops = &chscope_fops;
	s->misc.parent = dev;
	s->misc.mode = 0666;	/* any user may run chscope */

	platform_set_drvdata(pdev, s);
	ret = misc_register(&s->misc);
	if (ret)
		return dev_err_probe(dev, ret, "misc_register(%s) failed\n", s->name);

	dev_info(dev, "/dev/%s -> %pa, %u entries, %u MHz\n", s->name, &s->phys,
		 config & 0xffff, (config >> 16) & 0xff);
	return 0;
}

static void chscope_remove(struct platform_device *pdev)
{
	struct chscope *s = platform_get_drvdata(pdev);

	misc_deregister(&s->misc);
}

static const struct of_device_id chscope_of_match[] = {
	{ .compatible = "xlnx,channel-scope-1.0" },
	{ }
};
MODULE_DEVICE_TABLE(of, chscope_of_match);

static struct platform_driver chscope_driver = {
	.probe	= chscope_probe,
	.remove	= chscope_remove,
	.driver	= {
		.name		= "channel_scope",
		.of_match_table	= chscope_of_match,
	},
};
module_platform_driver(chscope_driver);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Lawrence Wilkinson");
MODULE_DESCRIPTION("IBM 2030 channel_scope as /dev/chscope");
