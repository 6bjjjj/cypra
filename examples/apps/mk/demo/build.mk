# Makes a few text files. Try it twice, then change demo/one.txt.
out = result
title = report

!all: ${out}/book.txt ${out}/stats.txt
    echo built ${title}
${out}/one.up: one.txt
    upper
${out}/two.up: two.txt
    upper
${out}/book.txt: ${out}/one.up ${out}/two.up
    concat
${out}/stats.txt: ${out}/book.txt one.txt
    count
!sorted: one.txt
    sort one.txt
!broken: ${out}/one.up
    fail no luck today
!after: broken
    echo never
!loop: pool
!pool: loop
