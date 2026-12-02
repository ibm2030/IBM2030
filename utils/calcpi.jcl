// JOB CALCPI
// DLBL IJSYS01,'DOS.WORKFILE.001',0,SD
// EXTENT SYS001,WRK14A,1,1,600,300
// DLBL IJSYS02,'DOS.WORKFILE.002',0,SD
// EXTENT SYS002,WRK14A,1,1,900,300
// DLBL IJSYS03,'DOS.WORKFILE.003',0,SD
// EXTENT SYS003,WRK14A,1,1,1200,300
// DLBL IJSYSLN,'DOS.WORKFILE.LNK',0,SD
// EXTENT SYSLNK,WRK14A,1,1,1500,300
// DLBL IJSYSSL,'DOS.SYSRES.FILE.VOLUME.2',,SD
// EXTENT SYSSLB,RES11B,1,1,330,1650
// ASSGN SYS001,X'192'
// ASSGN SYS002,X'192'
// ASSGN SYS003,X'192'
// ASSGN SYSLNK,X'192'
// ASSGN SYSSLB,X'131'
// OPTION LINK,DECK,NOXREF,LIST
// EXEC ASSEMBLY
         TITLE 'PI TEST PROGRAM'
         PRINT NOGEN
         START 0
PRINTR   EQU   X'00E'
R0       EQU   0
R1       EQU   1
R2       EQU   2
R3       EQU   3
R4       EQU   4
R5       EQU   5
R6       EQU   6
R7       EQU   7
R8       EQU   8
R9       EQU   9
R10      EQU   10
R11      EQU   11
R12      EQU   12
R13      EQU   13
R14      EQU   14
R15      EQU   15
         USING *,0
INITPSW  DC    X'80000000'
         DC    A(PI)
CCW1     DS    D
CCW2     DS    D
EXTOPSW  DS    D
SVCOPSW  DS    D
PRGOPSW  DS    D
MCOPSW   DS    D
IOOPSW   DS    D
CSW      DS    D
CAW      DS    D
TIMER    DS    D
EXTPSW   DC    X'0002000000000004'
SVCPSW   DC    X'0002000000000008'
PRGPSW   DC    X'000200000000000C'
MCPSW    DC    X'0002000000000010'
IOPSW    DC    X'00000000'
         DC    A(IOINT)
         DS    6D
         DS    128C
* Start
PI       BALR  11,0
         USING *,11
         MVI   LINE,X'40'
         MVC   LINE+1(79),LINE
* R11 = 102
* e = 0 (e in R8)
         XR    R8,R8
* c = 2800 (c in R10)
         L     R10,LENGTH
* fill f with a/5 = 2000
         LA    R1,F
         XR    R2,R2
         L     R3,A
         D     R2,=F'5'
         LR    R2,R10
FILL     ST    R3,0(R1)
         LA    R1,4(R1)
         BCT   R2,FILL
* while c!=0
WHILEC   OR    R10,R10
         BC    8,ENDWC
* g = c*2 (g in R9)
         LA    R9,0(R10,R10)
* d = 0 (d in R7)
         XR    R7,R7
* b = c (b in R6)
         LR    R6,R10
* while (b>1)
WHILEB   C     R6,=F'1'
         BC    12,ENDWB
* d += f[b]*a
         LA    R2,0(R6,R6)
         AR    R2,R2        * R2 = b*4
         L     R5,F(R2)
         M     R4,A
         AR    R7,R5
* f[b] = d%(g-1)
         LR    R3,R9
         S     R3,=F'1'
         XR    R4,R4
         LR    R5,R7
         DR    R4,R3
         ST    R4,F(R2)
* d /= (g-1)
         LR    R7,R5
* g = g-2
         S     R9,=F'2'
* d*=b
         LR    R3,R7
         MR    R2,R6
         LR    R7,R3
* end while (b>1)
         S     R6,=F'1'
         B     WHILEB
* c -= 14
ENDWB    S     R10,INCR
* printf ("%.4d",e+d/a)
         LR    R3,R7
         XR    R2,R2
         D     R2,A
         AR    R3,R8
         LR    R8,R2     * e = d%a
         CVD   R3,PDIGITS
         UNPK  DIGITS,PDIGITS
         MVZ   DIGITS+3(1),DIGITS+2
         L     R1,LP
         MVC   0(4,R1),DIGITS
         LA    R1,4(R1)
         ST    R1,LP
         C     R1,LP2
         BC    6,PI2
         LA    R1,LINE
         ST    R1,LP
* Following 4 lines for real I/O
         LA    R1,WRITEL
         ST    R1,CAW
         SIO   PRINTR
         LPSW  WAITPSW
* Following 2 lines for DOS
*         EXCP  PRINTL
*         WAIT  PRINTL
* end while c!=0
PI2      B     WHILEC
*
* ENDWC     EOJ
ENDWC    LPSW  STOPPSW
         BC    15,PI
*
* Interrupt handler
IOINT    L     R2,CSW+4
* Check for Channel end
         N     R2,=X'08000000'
         BC    4,CONT
* Keep waiting
WAIT     LPSW  WAITPSW
* Return and continue
CONT     LPSW  CALCPSW
*
A        DC    F'10000'
* B        DC    F'0'
* C        DC    F'2800'
* D        DC    F'0'
* E        DC    F'0'
* G        DC    F'0'
LENGTH   DC    F'14000' * 14000 / 14 * 4 = 4000 digits
INCR     DC    F'14'
LP       DC    AL4(LINE)
LP2      DC    AL4(LINE+L'LINE)
PDIGITS  DS    D
DIGITS   DS    CL4
LINE     DS    CL100
WRITEL   CCW   X'09',LINE,X'20',L'LINE
         DS    0D
CALCPSW  DC    X'00000000'
         DC    A(PI2)
WAITPSW  DC    X'80020000'
         DC    A(WAIT)
STOPPSW  DC    X'00020000'
         DC    A(ENDWC)
PRINTL   CCB   SYSLST,WRITEL
         LTORG
F        DS    14001F
*
         END   PI
/*
// EXEC LNKEDT
/&
