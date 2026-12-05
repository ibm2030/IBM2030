ms_dump -l /usr/share/s360/jobs/banner.pch
cp /usr/share/s360/files/rdr/banner.rdr rdr00c.in
pkill s360dev
s360dev /dev/prt00e 1403 prt00e.out &
s360dev /dev/rdr00c 2501 rdr00c.in &
chscope -T ADR_OUT,BUSO=0C arm
jobs
s360dev -s /dev/rdr00c
s360dev -s /dev/prt00e
