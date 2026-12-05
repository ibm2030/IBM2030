ms_dump -l /usr/share/s360/jobs/calcpi.pch
pkill s360dev
s360dev /dev/prt00e 1403 prt00e.out &
chscope -T ADR_OUT,BUSO=0C arm
jobs
s360dev -s /dev/prt00e
