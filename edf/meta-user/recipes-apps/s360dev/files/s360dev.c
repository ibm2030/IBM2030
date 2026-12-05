/*
 * s360dev - run a Hercules unit record or tape device handler as a device on
 * the IBM 2030 multiplexor channel, through the s360chan driver.
 *
 *   s360dev [-b | -m] [-c usec] [-t usec] [-v] /dev/<name> <devtype> <file> [options...]
 *   s360dev -s /dev/<name>...    show the device status and exit
 *   s360dev -d                   list the device types and their speeds
 *                                (also shown with no parameters)
 *
 * <devtype> picks the handler from Hercules (https://github.com/rbowler/spinhawk):
 *   1442 2501 2540R 3505   card reader   cardrdr.c   <file> = card deck(s)
 *   2540P 3525             card punch    cardpch.c   <file> = output file
 *   1403 3211              printer       printer.c   <file> = output file
 *                                                           or "|command"
 *   2400 2400-1 2400-2 2400-3 2400-4 2401 2415
 *                          tape drive    tapedev.c   <file> = AWSTAPE file
 * <file> and [options...] are the handler's own arguments, as in a Hercules
 * device statement, e.g. "ascii", "ebcdic", "crlf", "eof", "noclear", "fcb=...".
 * Socket devices (sockdev) are not supported.
 *
 * Tape: each drive is a device of its own, with its own s360dev. The file must
 * exist; an empty file is a blank tape. Options include "ro" (file protect)
 * and "maxsize=<bytes>" (end of tape). Rewind Unload unloads the file; SIGHUP
 * mounts it again. The longest block is the size of the device's buffer.
 *
 *   -b        Burst mode: stay connected for the whole transfer
 *   -m        Multiplex mode: one byte per selection
 *   -c usec   cycle time: the least time from the start of one Read or Write
 *             command to the start of the next (0 = no limit)
 *   -t usec   byte transfer time
 *   -v        log each command
 *
 * The default mode and times for each device type are in the devtypes table below. A
 * Read or Write that arrives before the cycle time is up is accepted, but its
 * data transfer waits. Sense and control commands are not delayed.
 *
 * Each command from the channel is passed to the handler's execute_ccw
 * function, as Hercules' channel would for a one-CCW channel program:
 *
 *   Input (Read, Sense, Sense ID): execute_ccw first, then the data goes to
 *   the channel with the handler's status (Unit Check, Unit Exception).
 *
 *   Output (Write, and control commands that carry data such as Load FCB):
 *   the data is taken from the channel first, then given to execute_ccw.
 *   The device has already presented Channel End + Device End by then, so if
 *   the handler reports Unit Check, it is presented on the next command (with
 *   the sense bytes kept for a following Sense), as a device would for an
 *   error found after the operation ended.
 *
 *   Control (No-op, Space, Skip, Feed...): execute_ccw, then the status.
 *
 * Tape Write differs: file protect, not ready and end of tape are checked before
 * the data is taken, so their status is presented with the Write itself.
 *
 * The device does not see the CCW count, flags or chaining: input commands
 * offer the whole buffer (the channel stops when its count runs out), and
 * every command is treated as unchained.
 *
 * Output files are created mode 0664; an existing file keeps its mode.
 *
 * SIGHUP closes and re-initialises the handler (re-opens the files);
 * SIGUSR1 logs the handler settings, counts and device status;
 * SIGINT or SIGTERM closes it and exits.
 *
 * -s opens the devices read-only, so it works while s360dev is running on them.
 */

#include "hercules.h"
#include "devtype.h"

#include <getopt.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <time.h>

#include "s360chan.h"

#define IOBUF_SIZE      65536

static volatile sig_atomic_t stop, reload, report;
static int verbose;

static void on_signal(int sig)
{
    if (sig == SIGHUP)
        reload = 1;
    else if (sig == SIGUSR1)
        report = 1;
    else
        stop = 1;
}

/* Print the device information, STATUS and STATE registers */
static void print_status(FILE *f, const char *path, int fd)
{
    static const char *const fsm[] = S360_FSM_NAMES;
    static const struct { U32 bit; const char *name; } sflags[] = {
        { S360_STATUS_CMD_PENDING, "CMD_PENDING" }, { S360_STATUS_BUSY, "BUSY" },
        { S360_STATUS_DONE, "DONE" },       { S360_STATUS_STOPPED, "STOPPED" },
        { S360_STATUS_ATTN, "ATTN_PENDING" }, { S360_STATUS_CONNECTED, "CONNECTED" },
        { S360_STATUS_RESET, "RESET" },     { S360_STATUS_HALTED, "HALTED" },
    }, intags[] = {
        { S360_STATE_OPL_IN, "OPL" }, { S360_STATE_ADR_IN, "ADR" },
        { S360_STATE_STA_IN, "STA" }, { S360_STATE_SRV_IN, "SRV" },
        { S360_STATE_REQ_IN, "REQ" },
    }, outtags[] = {
        { S360_STATE_OPL_OUT, "OPL" }, { S360_STATE_ADR_OUT, "ADR" },
        { S360_STATE_CMD_OUT, "CMD" }, { S360_STATE_SRV_OUT, "SRV" },
    };
    struct s360_info info;
    U32 st, state;
    size_t i;

    if (ioctl(fd, S360_GET_INFO, &info) < 0 || ioctl(fd, S360_GET_STATUS, &st) < 0
        || ioctl(fd, S360_GET_STATE, &state) < 0) {
        fprintf(f, "%s: %s\n", path, strerror(errno));
        return;
    }
    fprintf(f, "%s: %s, device %02X, %s priority, %u byte buffer, byte time %u us\n",
            path, info.name, info.address, info.high_priority ? "high" : "low",
            info.bufsize, info.bytetime);
    fprintf(f, "  status  %08X: last command %02X, count %u,", st,
            st & S360_STATUS_COMMAND, S360_STATUS_COUNT(st));
    for (i = 0; i < sizeof(sflags) / sizeof(sflags[0]); i++)
        if (st & sflags[i].bit)
            fprintf(f, " %s", sflags[i].name);
    if (!(st & 0xff00))
        fprintf(f, " idle");
    fprintf(f, "\n  state   %08X: %s,", state,
            S360_STATE_FSM(state) < sizeof(fsm) / sizeof(fsm[0])
                ? fsm[S360_STATE_FSM(state)] : "?");
    fprintf(f, " in-tags");
    for (i = 0; i < sizeof(intags) / sizeof(intags[0]); i++)
        if (state & intags[i].bit)
            fprintf(f, " %s", intags[i].name);
    fprintf(f, ", out-tags");
    for (i = 0; i < sizeof(outtags) / sizeof(outtags[0]); i++)
        if (state & outtags[i].bit)
            fprintf(f, " %s", outtags[i].name);
    fprintf(f, ", select%s%s, bus out %02X\n",
            (state & S360_STATE_SELECT) ? " up" : " down",
            (state & S360_STATE_SEL_BLOCK) ? " (taken)" : "",
            S360_STATE_BUS_OUT(state));
    if (!(state & S360_STATE_OPL_OUT))
        fprintf(f, "  Operational Out is down: the channel holds the device in reset\n");
}

/* s360dev -s: show each device (read-only open, so s360dev can be running) */
static int show_status(int argc, char **argv)
{
    int i, fd, rc = 0;

    for (i = 0; i < argc; i++) {
        fd = open(argv[i], O_RDONLY);
        if (fd < 0) {
            fprintf(stderr, "%s: %s\n", argv[i], strerror(errno));
            rc = 1;
            continue;
        }
        print_status(stdout, argv[i], fd);
        close(fd);
    }
    return rc;
}

/*
 * Device types: handler, speed (both times in microseconds) and default mode.
 *
 * bytetime  between bytes of one command. An unbuffered reader sends each
 *           column as it is read; a buffered device transfers at full speed
 *           (1, the least the hardware can be set to).
 * cycle     from the start of one Read or Write to the start of the next:
 *           60,000,000 / cards or lines per minute.
 *           0 for tape, where the byte time is the data rate.
 * burst     Burst mode, for buffered devices. An unbuffered reader would hold
 *           the channel for as long as the card takes to read.
 */
static const struct devtype {
    const char *type;
    DEVHND *hnd;
    U32 bytetime;
    U32 cycle;
    BYTE burst;
    BYTE track7;                /* 7-track tape (shown in the sense data) */
} devtypes[] = {
    { "1442",  &cardrdr_device_hndinfo, 1875, 150000, 0 },   /*  400 cards/min */
    { "2501",  &cardrdr_device_hndinfo, 1250, 100000, 0 },   /*  600 cards/min */
    { "2540R", &cardrdr_device_hndinfo,    1,  60000, S360_START_BURST },   /* 1000 cards/min */
    { "3505",  &cardrdr_device_hndinfo,    1,  75000, S360_START_BURST },   /*  800 cards/min */
    { "2540P", &cardpch_device_hndinfo,    1, 200000, S360_START_BURST },   /*  300 cards/min */
    { "3525",  &cardpch_device_hndinfo,    1, 200000, S360_START_BURST },   /*  300 cards/min */
    { "1403",  &printer_device_hndinfo,    1, 100000, S360_START_BURST },   /*  600 lines/min */
    { "3211",  &printer_device_hndinfo,    1,  30000, S360_START_BURST },   /* 2000 lines/min */
    /* Tape. 2400-n are the OS/360 unit names for the 2400 series */
    { "2400",   &tapedev_device_hndinfo, 33, 0, S360_START_BURST },     /* 9-track, 800 bpi */
    { "2400-1", &tapedev_device_hndinfo, 33, 0, S360_START_BURST, 1 },  /* 7-track */
    { "2400-2", &tapedev_device_hndinfo, 33, 0, S360_START_BURST, 1 },  /* 7-track, data conversion */
    { "2400-3", &tapedev_device_hndinfo, 17, 0, S360_START_BURST },     /* 9-track, 1600 bpi */
    { "2400-4", &tapedev_device_hndinfo, 17, 0, S360_START_BURST },     /* 9-track, 800/1600 bpi */
    { "2401",   &tapedev_device_hndinfo, 33, 0, S360_START_BURST },     /* model 1 */
    { "2415",   &tapedev_device_hndinfo, 67, 0, S360_START_BURST },     /* models 1-3 */
};

static const struct devtype *find_devtype(const char *type)
{
    size_t i;

    for (i = 0; i < sizeof(devtypes) / sizeof(devtypes[0]); i++)
        if (strcasecmp(type, devtypes[i].type) == 0)
            return &devtypes[i];
    return NULL;
}

static int is_tape(DEVHND *hnd)
{
    return hnd == &tapedev_device_hndinfo;
}

/* s360dev -d: list the device types and their default speeds */
static void print_devtypes(FILE *f)
{
    size_t i;

    fprintf(f, "%-6s %-8s %10s %11s  %-9s  %s\n",
            "Type", "Device", "Byte time", "Cycle time", "Mode", "Speed");
    for (i = 0; i < sizeof(devtypes) / sizeof(devtypes[0]); i++) {
        const struct devtype *t = &devtypes[i];
        const char *device = "reader", *unit = "cards/min";
        U32 speed;

        if (is_tape(t->hnd)) {
            device = "tape";
            unit = "KB/s";
            speed = (1000 + t->bytetime / 2) / t->bytetime;
        } else {
            speed = 60000000 / t->cycle;
            if (t->hnd == &cardpch_device_hndinfo) {
                device = "punch";
            } else if (t->hnd == &printer_device_hndinfo) {
                device = "printer";
                unit = "lines/min";
            }
        }
        fprintf(f, "%-6s %-8s %7u us %8u ms  %-9s  %u %s\n", t->type, device,
                t->bytetime, t->cycle / 1000, t->burst ? "burst" : "multiplex",
                speed, unit);
    }
}

/*
 * Wait until the device can start another cycle. Returns 1 if there was a wait
 * (perhaps cut short by a signal), or 0 if the cycle starts now.
 */
static int wait_cycle(struct timespec *next, U32 cycle)
{
    struct timespec now;

    clock_gettime(CLOCK_MONOTONIC, &now);
    if (now.tv_sec < next->tv_sec
        || (now.tv_sec == next->tv_sec && now.tv_nsec < next->tv_nsec)) {
        clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, next, NULL);
        return 1;
    }
    next->tv_sec = now.tv_sec + cycle / 1000000;
    next->tv_nsec = now.tv_nsec + (cycle % 1000000) * 1000L;
    if (next->tv_nsec >= 1000000000L) {
        next->tv_sec++;
        next->tv_nsec -= 1000000000L;
    }
    return 0;
}

/* Initialise the handler and allocate its buffer, as Hercules' attach does */
static int init_device(DEVBLK *dev, DEVHND *hnd, int argc, char **argv)
{
    char **args = calloc(argc + 1, sizeof(*args));
    int i;

    /* A copy each time: the tape handler changes its arguments, and they are
       needed again for SIGHUP. Not freed, as a handler may keep them */
    for (i = 0; args && i < argc; i++)
        args[i] = strdup(argv[i]);
    if (!args || hnd->init(dev, argc, args) < 0)
        return -1;
    free(dev->buf);
    dev->buf = calloc(1, dev->bufsize > 0 ? dev->bufsize : 1);
    if (!dev->buf) {
        logmsg("s360dev: out of memory\n");
        return -1;
    }
    return 0;
}

/* 2400 series commands that need special treatment */
#define TAPE_WRITE          0x01
#define TAPE_DIAG_MODE_SET  0x0B    /* not known to Hercules: no operation */
#define TAPE_ERASE_GAP      0x17
#define TAPE_REQUEST_TIE    0x1B    /* not known to Hercules: takes one byte */
#define TAPE_SENSE_BYTES    6

/*
 * Does the command carry data from the channel? Control commands do not,
 * except those the handler does not list as immediate (printer Load FCB).
 */
static int is_output(DEVHND *hnd, BYTE code)
{
    if (is_tape(hnd))           /* Write and Request TIE are dealt with before this */
        return 0;
    if ((code & 0x03) == 0x01)
        return 1;
    if ((code & 0x03) == 0x03 && hnd->immed)
        return !hnd->immed[code];
    return 0;
}

/* Read or Write: moves a card or prints a line, so takes a device cycle */
static int is_cycle(BYTE code)
{
    return (code & 0x03) == 0x01 || (code & 0x03) == 0x02 || IS_CCW_RDBACK(code);
}

static int is_input(BYTE code)
{
    return (code & 0x03) == 0x02 || IS_CCW_RDBACK(code) || IS_CCW_SENSE(code);
}

/* Make the handler's input data what a 2400 series drive sends */
static void tape_input(const struct devtype *type, BYTE code, BYTE *buf, U16 len)
{
    U16 i;

    if (IS_CCW_RDBACK(code)) {
        /* Hercules gives the block in forward order; the tape is read from
           its end, and the channel stores it at descending addresses */
        for (i = 0; i < len / 2; i++) {
            BYTE b = buf[i];
            buf[i] = buf[len - 1 - i];
            buf[len - 1 - i] = b;
        }
    } else if (IS_CCW_SENSE(code) && len == TAPE_SENSE_BYTES) {
        /* Bytes 4 and 5 have 3410 flags, which mean something else here */
        if (type->track7)
            buf[1] |= 0x10;
        buf[4] = buf[5] = 0;
    }
}

/* Start the command and wait for it to end; returns the byte count or -1 */
static int run(int fd, U16 length, BYTE flags, BYTE status, struct s360_result *res)
{
    struct s360_start start = { .length = length, .flags = flags, .status = status };

    if (ioctl(fd, S360_START, &start) < 0) {
        logmsg("s360dev: start: %s\n", strerror(errno));
        return -1;
    }
    while (ioctl(fd, S360_WAIT_END, res) < 0) {
        if (errno != EINTR || stop) {
            logmsg("s360dev: wait for end: %s\n", strerror(errno));
            return -1;
        }
    }
    if (res->status & S360_STATUS_RESET)
        logmsg("s360dev: System Reset during the command\n");
    return res->count;
}

int main(int argc, char **argv)
{
    struct s360_info info;
    struct s360_command cmd;
    struct s360_result res;
    struct sigaction sa;
    DEVBLK *dev;
    const struct devtype *type;
    DEVHND *hnd;
    BYTE *iobuf, unitstat, more, prevcode = 0, burst = 0, flags;
    BYTE deferred = 0;          /* unit status to present on the next command */
    U16 residual, len, full;
    U32 bytetime = 0, cycle = 0;
    int cycle_set = 0, burst_set = 0;
    struct timespec next_cycle = { 0, 0 };
    int fd, opt, ccwseq = 0, n, show = 0;
    unsigned long ncmds = 0, nin = 0, nout = 0, nuc = 0;

    while ((opt = getopt(argc, argv, "+bc:dmst:v")) != -1) {
        switch (opt) {
        case 'b': burst = S360_START_BURST; burst_set = 1; break;
        case 'c': cycle = strtoul(optarg, NULL, 0); cycle_set = 1; break;
        case 'd': print_devtypes(stdout); return 0;
        case 'm': burst = 0; burst_set = 1; break;
        case 's': show = 1; break;
        case 't': bytetime = strtoul(optarg, NULL, 0); break;
        case 'v': verbose = 1; break;
        default:  goto usage;
        }
    }
    if (show && argc > optind)
        return show_status(argc - optind, argv + optind);
    if (argc - optind < 3) {
usage:
        fprintf(stderr, "usage: %s [-b | -m] [-c usec] [-t usec] [-v] /dev/<name> <devtype> <file> [options...]\n"
                "       %s -s /dev/<name>...\n"
                "       %s -d\n"
                "  devtype: 1442 2501 2540R 3505 (reader), 2540P 3525 (punch), 1403 3211 (printer),\n"
                "           2400 2400-1 2400-2 2400-3 2400-4 2401 2415 (tape)\n",
                argv[0], argv[0], argv[0]);
        if (argc == 1) {
            fprintf(stderr, "\n");
            print_devtypes(stderr);
        }
        return 2;
    }

    type = find_devtype(argv[optind + 1]);
    if (!type) {
        fprintf(stderr, "%s: unknown device type %s\n", argv[0], argv[optind + 1]);
        return 2;
    }
    hnd = type->hnd;
    if (!bytetime)
        bytetime = type->bytetime;
    if (!cycle_set)
        cycle = type->cycle;
    if (!burst_set)
        burst = type->burst;

    fd = open(argv[optind], O_RDWR);
    if (fd < 0 || ioctl(fd, S360_GET_INFO, &info) < 0) {
        fprintf(stderr, "%s: %s: %s\n", argv[0], argv[optind], strerror(errno));
        return 1;
    }
    if (ioctl(fd, S360_SET_BYTETIME, &bytetime) < 0) {
        fprintf(stderr, "%s: byte time %u: %s\n", argv[0], bytetime, strerror(errno));
        return 1;
    }

    dev = calloc(1, sizeof(*dev));
    iobuf = malloc(IOBUF_SIZE);
    if (!dev || !iobuf)
        return 1;
    initialize_lock(&dev->lock);
    dev->devnum = info.address;
    /* Hercules has no 2400 series; the 3410 accepts the same commands */
    dev->typname = is_tape(hnd) ? "3410" : argv[optind + 1];
    dev->fd = -1;
    /* The lock is held except while waiting for a command, which is when the
       tape autoloader thread can mount the next tape */
    obtain_lock(&dev->lock);
    if (init_device(dev, hnd, argc - optind - 2, argv + optind + 2) < 0)
        return 1;

    umask(0002);                            /* output files are mode 0664 */

    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_signal;              /* no SA_RESTART: ioctl returns EINTR */
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGHUP, &sa, NULL);
    sigaction(SIGUSR1, &sa, NULL);
    signal(SIGPIPE, SIG_IGN);               /* printer to a pipe */

    logmsg("s360dev: %s device %02X (%s) as %s %s, %s mode, %u byte buffer, "
           "byte time %u us, cycle time %u us\n",
           argv[optind], info.address, info.name, argv[optind + 1],
           argv[optind + 2], burst ? "Burst" : "Multiplex", info.bufsize,
           bytetime, cycle);

    while (!stop) {
        if (reload) {
            reload = 0;
            hnd->close(dev);
            if (init_device(dev, hnd, argc - optind - 2, argv + optind + 2) < 0)
                break;
            logmsg("s360dev: re-initialised\n");
        }
        if (report) {
            char *class = "?", query[256] = "";

            report = 0;
            if (hnd->query)
                hnd->query(dev, &class, sizeof(query), query);
            logmsg("s360dev: %s %s %s; %lu commands, %lu bytes in, %lu bytes out, %lu unit checks\n",
                   argv[optind + 1], class, query, ncmds, nin, nout, nuc);
            print_status(stderr, argv[optind], fd);
        }

        release_lock(&dev->lock);
        n = ioctl(fd, S360_WAIT_COMMAND, &cmd);
        opt = errno;
        obtain_lock(&dev->lock);
        if (n < 0) {
            errno = opt;
            if (errno == EINTR)
                continue;
            logmsg("s360dev: wait for command: %s\n", strerror(errno));
            break;
        }

        BYTE code = cmd.code;
        memset(&res, 0, sizeof(res));
        unitstat = 0;
        more = 0;
        residual = 0;
        flags = burst;
        len = 0;

        if (deferred && !IS_CCW_SENSE(code)) {
            /* Error found after the previous Output command ended */
            n = run(fd, 0, flags, deferred, &res);
            if (verbose)
                logmsg("s360dev: %02X deferred status %02X\n", code, deferred | CSW_CE | CSW_DE);
            deferred = 0;
            ncmds++;
            prevcode = code;
            continue;
        }
        deferred = 0;

        /*
         * Too soon after the last Read or Write: wait, then fetch the command
         * again, as a signal or a System Reset may have come in the meantime
         */
        if (is_cycle(code) && wait_cycle(&next_cycle, cycle))
            continue;

        if (is_input(code)) {
            /* Handler first: data and status are known before the transfer */
            U16 count = info.bufsize;
            if (is_tape(hnd))       /* whole block, so that its length is known */
                count = IS_CCW_SENSE(code) ? TAPE_SENSE_BYTES : 0xffff;
            residual = count;       /* as Hercules' channel: untouched = no data */
            hnd->exec(dev, code, 0, 0, count, prevcode, ccwseq, iobuf,
                      &more, &unitstat, &residual);
            len = residual <= count ? count - residual : 0;
            if (is_tape(hnd)) {
                if (unitstat & CSW_UX)      /* tape mark */
                    len = 0;
                tape_input(type, code, iobuf, len);
            }
            full = len;
            if (len > info.bufsize)
                len = info.bufsize;
            if (len && pwrite(fd, iobuf, len, 0) != len)
                logmsg("s360dev: buffer write: %s\n", strerror(errno));
            n = run(fd, len, flags | S360_START_INPUT,
                    unitstat & ~(CSW_CE | CSW_DE), &res);
            if (full > len && n == len && !(res.status & S360_STATUS_STOPPED)) {
                logmsg("s360dev: %u byte block is longer than the %u byte buffer\n",
                       full, info.bufsize);
                memset(dev->sense, 0, sizeof(dev->sense));
                dev->sense[0] = SENSE_OR;   /* data lost */
                dev->sns_pending = 1;
                deferred = CSW_UC;
            }
        } else if (is_tape(hnd) && code == TAPE_REQUEST_TIE) {
            n = run(fd, 1, flags, 0, &res);
        } else if (is_tape(hnd) && code == TAPE_WRITE) {
            /* Erase Gap does nothing to an AWSTAPE file, but makes the checks
               for a Write: ready, file protect (UC) and end of tape (UX) */
            hnd->exec(dev, TAPE_ERASE_GAP, 0, 0, 0, prevcode, ccwseq, iobuf,
                      &more, &unitstat, &residual);
            unitstat &= ~(CSW_CE | CSW_DE);
            n = run(fd, (unitstat & CSW_UC) ? 0 : info.bufsize, flags, unitstat, &res);
            if (n > 0 && pread(fd, iobuf, n, 0) != n) {
                logmsg("s360dev: buffer read: %s\n", strerror(errno));
                n = 0;
            }
            if (n > 0) {            /* a zero length block would be a tape mark */
                BYTE wrstat = 0;

                if (n == info.bufsize && !(res.status & S360_STATUS_STOPPED))
                    logmsg("s360dev: Write filled the %u byte buffer: "
                           "the block may be cut short\n", info.bufsize);
                hnd->exec(dev, code, 0, 0, (U16)n, prevcode, ccwseq, iobuf,
                          &more, &wrstat, &residual);
                deferred = wrstat & CSW_UC;     /* e.g. disk full */
            }
        } else if (is_tape(hnd) && code == TAPE_DIAG_MODE_SET) {
            n = run(fd, 0, flags, 0, &res);
        } else if (is_output(hnd, code)) {
            /* Data first, then the handler */
            n = run(fd, info.bufsize, flags, 0, &res);
            if (n > 0 && pread(fd, iobuf, n, 0) != n) {
                logmsg("s360dev: buffer read: %s\n", strerror(errno));
                n = 0;
            }
            if (n >= 0) {
                residual = (U16)n;
                hnd->exec(dev, code, 0, 0, (U16)n, prevcode, ccwseq, iobuf,
                          &more, &unitstat, &residual);
                deferred = unitstat & (CSW_UC | CSW_UX);
            }
            len = n > 0 ? n : 0;
        } else {
            /* Control: no data */
            residual = 0;
            hnd->exec(dev, code, 0, 0, 0, prevcode, ccwseq, iobuf,
                      &more, &unitstat, &residual);
            n = run(fd, 0, flags, unitstat & ~(CSW_CE | CSW_DE), &res);
        }

        if (verbose)
            logmsg("s360dev: %02X %u bytes, status %02X%s%s\n", code, n < 0 ? 0 : n,
                   unitstat | CSW_CE | CSW_DE,
                   (res.status & S360_STATUS_STOPPED) ? ", stopped by channel" : "",
                   deferred ? " (presented on the next command)" : "");
        ncmds++;
        if (n > 0) {
            if (is_input(code))
                nin += n;
            else
                nout += n;
        }
        if ((unitstat | deferred) & CSW_UC)
            nuc++;
        prevcode = code;
        ccwseq++;
    }

    hnd->close(dev);
    close(fd);
    logmsg("s360dev: closed\n");
    return 0;
}
