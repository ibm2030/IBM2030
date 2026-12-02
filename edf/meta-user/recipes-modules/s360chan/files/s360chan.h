/* SPDX-License-Identifier: GPL-2.0 WITH Linux-syscall-note */
/*
 * s360chan.h - user interface to the IBM 2030 channel_peripheral driver
 *
 * Each channel_peripheral block in the FPGA (an S/360 I/O device on the
 * Model 30 multiplexor channel) appears as /dev/<name>, for example
 * /dev/pch00d. The device handles the channel interface itself; the program
 * that has the file open supplies the device behaviour:
 *
 *   1. ioctl(S360_WAIT_COMMAND)  wait for a command from the channel. The
 *                                device has already given the channel
 *                                initial status 00 and disconnected; it
 *                                reconnects for the data after step 3, so
 *                                there is no time limit on steps 2 and 3.
 *   2. pwrite()                  for an Input command (Read, Sense), put the
 *                                data in the buffer (offset 0).
 *   3. ioctl(S360_START)         Input or Output, Burst or Multiplex, the
 *                                number of bytes, and any extra ending status
 *                                (Unit Check, Unit Exception). Length 0 ends
 *                                the command with that status and no data
 *                                (e.g. Unit Check to reject the command).
 *   4. ioctl(S360_WAIT_END)      wait for the transfer and ending status to
 *                                finish; returns the byte count.
 *   5. pread()                   for an Output command (Write), the data the
 *                                channel sent (offset 0, count bytes).
 *
 * Test I/O, and commands that arrive while the device is busy, are answered
 * by the hardware without involving the program.
 *
 * Only one program may open a device for writing. Any program may open it
 * read-only to use S360_GET_INFO, S360_GET_STATUS and S360_GET_STATE.
 */
#ifndef _UAPI_S360CHAN_H
#define _UAPI_S360CHAN_H

#include <linux/ioctl.h>
#include <linux/types.h>

/* Unit status bits (IBM bit 0 = 0x80) */
#define S360_ST_ATTENTION	0x80
#define S360_ST_MODIFIER	0x40
#define S360_ST_CUE		0x20	/* Control Unit End */
#define S360_ST_BUSY		0x10
#define S360_ST_CE		0x08	/* Channel End */
#define S360_ST_DE		0x04	/* Device End */
#define S360_ST_UC		0x02	/* Unit Check */
#define S360_ST_UX		0x01	/* Unit Exception */

/* STATUS register bits (struct s360_command.status, s360_result.status) */
#define S360_STATUS_COMMAND	0x000000ffu	/* last command byte */
#define S360_STATUS_CMD_PENDING	(1u << 8)	/* waiting for S360_START */
#define S360_STATUS_BUSY	(1u << 9)	/* operation in progress */
#define S360_STATUS_DONE	(1u << 10)	/* ending status accepted */
#define S360_STATUS_STOPPED	(1u << 11)	/* channel stopped the transfer */
#define S360_STATUS_ATTN	(1u << 12)	/* Attention not yet accepted */
#define S360_STATUS_CONNECTED	(1u << 13)	/* Operational In is up */
#define S360_STATUS_RESET	(1u << 14)	/* System Reset seen */
#define S360_STATUS_HALTED	(1u << 15)	/* Interface Disconnect seen */
#define S360_STATUS_COUNT(s)	(((s) >> 16) & 0x3fff)	/* bytes transferred */

struct s360_info {
	char	name[16];	/* device name, e.g. "PCH00D" */
	__u8	address;	/* device address on the channel, 0x00-0xff */
	__u8	high_priority;	/* 1 = takes Select Out, 0 = Select In */
	__u16	bufsize;	/* data buffer size in bytes, 0-8192 */
	__u32	bytetime;	/* current byte transfer time in microseconds */
};

struct s360_command {
	__u8	code;		/* command byte from the channel */
	__u8	reserved[3];
	__u32	status;		/* STATUS register */
};

#define S360_START_INPUT	0x01	/* device to channel (Read, Sense) */
#define S360_START_BURST	0x02	/* stay connected for the whole transfer */

struct s360_start {
	__u16	length;		/* bytes to send (Input) or most to accept (Output) */
	__u8	flags;		/* S360_START_* */
	__u8	status;		/* extra ending status, OR'd into CE+DE (UC, UX) */
};

struct s360_result {
	__u16	count;		/* bytes transferred */
	__u16	reserved;
	__u32	status;		/* STATUS register when the operation ended */
};

#define S360_IOC_MAGIC	'S'

/* Device description */
#define S360_GET_INFO		_IOR(S360_IOC_MAGIC, 0, struct s360_info)
/* Wait for a command (blocks; EAGAIN with O_NONBLOCK; EINTR on a signal) */
#define S360_WAIT_COMMAND	_IOR(S360_IOC_MAGIC, 1, struct s360_command)
/* Accept the pending command and start it (EPROTO if none is pending) */
#define S360_START		_IOW(S360_IOC_MAGIC, 2, struct s360_start)
/* Wait for the end of the operation started with S360_START */
#define S360_WAIT_END		_IOR(S360_IOC_MAGIC, 3, struct s360_result)
/* Present Attention (0x80) when the device is next free */
#define S360_ATTENTION		_IO(S360_IOC_MAGIC, 4)
/* Set the byte transfer time in microseconds (1-1000000) */
#define S360_SET_BYTETIME	_IOW(S360_IOC_MAGIC, 5, __u32)
/* Read the STATUS register */
#define S360_GET_STATUS		_IOR(S360_IOC_MAGIC, 6, __u32)
/* Clear DONE, STOPPED, RESET and HALTED */
#define S360_CLEAR		_IO(S360_IOC_MAGIC, 7)
/* Read the STATE (debug) register: live channel tags and the state machine */
#define S360_GET_STATE		_IOR(S360_IOC_MAGIC, 8, __u32)

/* STATE register bits */
#define S360_STATE_FSM(s)	((s) & 0xf)	/* state machine state, below */
#define S360_STATE_OPL_IN	(1u << 8)	/* in-tags driven by this device */
#define S360_STATE_ADR_IN	(1u << 9)
#define S360_STATE_STA_IN	(1u << 10)
#define S360_STATE_SRV_IN	(1u << 11)
#define S360_STATE_REQ_IN	(1u << 12)
#define S360_STATE_ADR_OUT	(1u << 16)	/* out-tags from the channel */
#define S360_STATE_CMD_OUT	(1u << 17)
#define S360_STATE_SRV_OUT	(1u << 18)
#define S360_STATE_OPL_OUT	(1u << 19)
#define S360_STATE_SELECT	(1u << 20)	/* select at this device's point */
#define S360_STATE_SEL_BLOCK	(1u << 21)	/* select taken by this device */
#define S360_STATE_BUS_OUT(s)	(((s) >> 24) & 0xff)	/* Bus Out byte */

/* S360_STATE_FSM values (cp_state_type in channel_peripheral.vhd) */
#define S360_FSM_NAMES { "IDLE", "ADR_IN", "ADR_END", "WAIT_PS", "STATUS", \
	"STATUS_TAG", "STATUS_END", "BURST_WAIT", "SERVICE", "SERVICE_TAG", \
	"SERVICE_END" }

#endif /* _UAPI_S360CHAN_H */
