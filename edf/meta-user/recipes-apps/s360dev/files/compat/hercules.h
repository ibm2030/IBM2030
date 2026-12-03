/*
 * hercules.h - just enough of the Hercules emulator's environment to compile
 * its unit record device handlers (cardrdr.c, cardpch.c, printer.c from
 * https://github.com/rbowler/spinhawk) unchanged, for s360dev.
 *
 * Only what those three handlers use is defined. DEVBLK holds the fields
 * they use, with the types of spinhawk's hstructs.h.
 */
#ifndef S360DEV_HERCULES_H
#define S360DEV_HERCULES_H

#include "hstdinc.h"

/*-------------------------------------------------------------------*/
/* Types                                                             */
/*-------------------------------------------------------------------*/
typedef uint8_t  BYTE;
typedef uint16_t U16;
typedef uint32_t U32;
typedef uint64_t U64;
typedef pthread_mutex_t LOCK;
typedef pthread_t TID;

typedef struct DEVBLK DEVBLK;
typedef struct DEVHND DEVHND;

typedef int   DEVIF  (DEVBLK *dev, int argc, char *argv[]);
typedef void  DEVQF  (DEVBLK *dev, char **class, int buflen, char *buffer);
typedef void  DEVXF  (DEVBLK *dev, BYTE code, BYTE flags, BYTE chained,
                      U16 count, BYTE prevcode, int ccwseq, BYTE *iobuf,
                      BYTE *more, BYTE *unitstat, U16 *residual);
typedef int   DEVCF  (DEVBLK *dev);
typedef void  DEVSF  (DEVBLK *dev);
typedef int   DEVRF  (DEVBLK *dev, int ix, BYTE *unitstat);
typedef int   DEVWF  (DEVBLK *dev, int rcd, int off, BYTE *buf, int len,
                      BYTE *unitstat);
typedef int   DEVUF  (DEVBLK *dev);
typedef void  DEVRR  (DEVBLK *dev);
typedef int   DEVSA  (DEVBLK *dev, U32 qmask);
typedef int   DEVSR  (DEVBLK *dev, void *file);
typedef BYTE *DEVIM;                    /* Immediate CCW Codes Table */

/* Socket devices are not supported; bind_struct only for field access */
typedef struct bind_struct {
    char   *spec;
    char   *clientname;
    char   *clientip;
} bind_struct;
typedef int (*ONCONNECT)(DEVBLK *dev);  /* as Hercules' sockdev.h */

/*-------------------------------------------------------------------*/
/* Device block (fields used by the card and printer handlers)       */
/*-------------------------------------------------------------------*/
#define FCBSIZE 256

struct DEVBLK {
        LOCK    lock;                   /* Device block lock         */
        U16     ssid;                   /* Subsystem ID incl. lcssid */
        U16     devnum;                 /* Device number             */
        U16     devtype;                /* Device type               */
        char   *typname;                /* Device type name          */
        char    filename[PATH_MAX+1];   /* filename (plus poss "|")  */
        int     fd;                     /* File desc / socket number */
        FILE   *fh;                     /* associated File handle    */
        bind_struct *bs;                /* -> bind_struct if socket  */
        BYTE   *buf;                    /* -> Device data buffer     */
        int     bufsize;                /* Device data buffer size   */
        int     bufoff;                 /* Offset into data buffer   */
        int     bufres;                 /* buffer residual length    */
        U32     numsense;               /* Number of sense bytes     */
        BYTE    sense[256];             /* Sense bytes               */
        U32     numdevid;               /* Number of device id bytes */
        BYTE    devid[256];             /* Device identifier bytes   */
        u_int   ccwtrace:1,             /* 1=CCW trace               */
                busy:1;                 /* 1=Device is busy          */

        /* Printer */
        pid_t   ptpcpid;                /* print-to-pipe child pid   */
        u_int   crlf:1;                 /* 1=CRLF delimiters, 0=LF   */
        u_int   diaggate:1;             /* 1=Diagnostic gate command */
        u_int   fold:1;                 /* 1=Fold to upper case      */
        u_int   ispiped:1;              /* 1=Piped device            */
        u_int   stopprt:1;              /* 1=stopped; 0=started      */
        u_int   notrunc:1;              /* 1=do not truncate at open */
        u_int   fcbsupp:1;              /* fcb support flag          */
        u_int   cc:1;                   /* emit line controls        */
        u_int   rawcc:1;                /* emit just cc(hex) and data*/
        u_int   fcbcheck:1;             /* signal FCB errors         */
        u_int   nofcbcheck:1;           /* ignore FCB errors         */
        u_int   ccpend:1;               /* cc process pending        */
        u_int   chskip:1;               /* cc process pending        */
        int     print;                  /* optimize for print   0    */
        int     browse;                 /* optimize for browse  1    */
        int     lpi;                    /* lines per inch 6/8        */
        int     index;                  /* 3211 indexing             */
        int     lpp;                    /* lines per page            */
        int     ffchan ;                /* ff when skip here         */
        int     fcb[FCBSIZE+1];         /* FCB image                 */
        int     fcbisdef;               /* FCB is default            */
        int     prevline;               /* previous line number      */
        int     currline;               /* curr line number          */
        int     destline;               /* destination  line number  */

        /* Card reader and punch */
        char  **more_files;             /* more than one input file  */
        char  **current_file;           /* next input file           */
        int     cardpos;                /* Offset of next byte       */
        int     cardrem;                /* Number of bytes remaining */
        u_int   multifile:1;            /* 1=auto-open next i/p file */
        u_int   rdreof:1;               /* 1=Unit exception at EOF   */
        u_int   ebcdic:1;               /* 1=Card deck is EBCDIC     */
        u_int   ascii:1;                /* 1=Convert ASCII to EBCDIC */
        u_int   trunc:1;                /* Truncate overlength record*/
        u_int   autopad:1;              /* 1=Pad incomplete last rec */
};

typedef struct SYSBLK {
        int     shutdown;               /* 1 = shutdown requested    */
} SYSBLK;
extern SYSBLK sysblk;

/*-------------------------------------------------------------------*/
/* Channel and device constants (spinhawk esa390.h)                  */
/*-------------------------------------------------------------------*/
#define CSW_ATTN        0x80            /* Attention                 */
#define CSW_SM          0x40            /* Status modifier           */
#define CSW_CUE         0x20            /* Control unit end          */
#define CSW_BUSY        0x10            /* Busy                      */
#define CSW_CE          0x08            /* Channel end               */
#define CSW_DE          0x04            /* Device end                */
#define CSW_UC          0x02            /* Unit check                */
#define CSW_UX          0x01            /* Unit exception            */

#define CCW_FLAGS_CD    0x80            /* Chain data flag           */
#define CCW_FLAGS_CC    0x40            /* Chain command flag        */
#define CCW_FLAGS_SLI   0x20            /* Suppress incorrect length */

#define IS_CCW_SENSE(c)         (((c)&0x0F)==0x04)

#define SENSE_CR        0x80            /* Command reject            */
#define SENSE_IR        0x40            /* Intervention required     */
#define SENSE_BOC       0x20            /* Bus-out check             */
#define SENSE_EC        0x10            /* Equipment check           */
#define SENSE_DC        0x08            /* Data check                */
#define SENSE_OR        0x04            /* Overrun                   */
#define SENSE_CC        0x02            /* Control check             */
#define SENSE_OC        0x01            /* Operation check           */

/*-------------------------------------------------------------------*/
/* Utility macros and functions                                      */
/*-------------------------------------------------------------------*/
#define _(s)                    (s)
#define UNREFERENCED(x)         ((void)(x))
#define MAX_PATH                PATH_MAX
#define SPACE                   ((BYTE)' ')
#define O_BINARY                0
#define SSID_TO_LCSS(ssid)      ((ssid) >> 1)
#define SLEEP(s)                sleep(s)
#define ASSERT(e)               assert(e)
#define SETMODE(x)              ((void)0)
#define SET_THREAD_NAME(n)      ((void)(n))
#define get_HSO_errno()         (errno)
#define DETACHED                1

#define obtain_lock(l)          pthread_mutex_lock(l)
#define release_lock(l)         pthread_mutex_unlock(l)
#define initialize_lock(l)      pthread_mutex_init((l), NULL)

#define create_thread(tid, attr, fn, arg, name) \
        hc_create_thread((tid), (void *(*)(void *))(fn), (void *)(arg))
int  hc_create_thread(TID *tid, void *(*fn)(void *), void *arg);

#define create_pipe(fds)        pipe(fds)
#define close_pipe(fd)          close(fd)
#define close_socket(fd)        close(fd)
#define read_socket(fd,b,n)     read((fd),(b),(n))
#define write_socket(fd,b,n)    write((fd),(b),(n))

/* Output files are created mode 0664, not the handlers' 0640 */
#define hopen(path, flags, ...) open(path, flags, 0664)

void logmsg(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
BYTE guest_to_host(BYTE c);             /* EBCDIC (CP037) to ISO-8859-1 */
BYTE host_to_guest(BYTE c);             /* ISO-8859-1 to EBCDIC (CP037) */
char *hostpath(char *outpath, const char *inpath, size_t buffsize);

/* Socket devices (sockdev) are not supported: these report an error */
int bind_device(DEVBLK *dev, char *spec);
int bind_device_ex(DEVBLK *dev, char *spec, ONCONNECT fn, void *arg);
int unbind_device(DEVBLK *dev);
int unbind_device_ex(DEVBLK *dev, int forced);

#endif /* S360DEV_HERCULES_H */
