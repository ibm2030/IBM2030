sudo ms_dump -l /usr/share/s360/jobs/banner.pch
cp /usr/share/s360/jobs/banner.rdr rdr00c.in
sudo pkill s360dev
sudo s360dev /dev/prt00e 1403 prt00e.out &
sudo s360dev /dev/rdr00c 2501 rdr00c.in &
sudo chscope -T ADR_OUT,BUSO=0C arm
jobs
sudo s360dev -s /dev/rdr00c
sudo s360dev -s /dev/prt00e
