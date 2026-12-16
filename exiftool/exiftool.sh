#!/bin/sh
#
# Sample script to import metadata into fields of an archive index.
# In this example we are using exiftool to read metadata attributes for
# the specified file.
#
attr1=`/usr/local/bin/exiftool -s -ImageSize "$1" | awk '{print $3,$4,$5,$6,$7}'`
attr2=`/usr/local/bin/exiftool -s -CompressorName "$1" | awk '{print $3,$4,$5,$6,$7}'`
attr3=`/usr/local/bin/exiftool -s -Duration "$1" | awk '{print $3,$4,$5}'`
#
echo "user_imagesize {$attr1} user_codec {$attr2} user_duration {$attr3}"
#
# EOF