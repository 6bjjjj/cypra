# The types of files by their names, like Python's mimetypes.
#
#     import mimetypes
#     print(mimetypes.guess_type("page.html"), mimetypes.guess_type("data.tar.gz"), mimetypes.guess_extension("image/png"))
#
# The table is the one that is built into Python; the settings of the system are not read, so the results are the same everywhere.

_TYPES = "js=text/javascript mjs=text/javascript json=application/json webmanifest=application/manifest+json doc=application/msword dot=application/msword \
wiz=application/msword nq=application/n-quads nt=application/n-triples bin=application/octet-stream a=application/octet-stream dll=application/octet- \
stream exe=application/octet-stream o=application/octet-stream obj=application/octet-stream so=application/octet-stream oda=application/oda \
pdf=application/pdf p7c=application/pkcs7-mime ps=application/postscript ai=application/postscript eps=application/postscript trig=application/trig \
m3u=application/vnd.apple.mpegurl m3u8=application/vnd.apple.mpegurl xls=application/vnd.ms-excel xlb=application/vnd.ms-excel ppt=application/vnd.ms- \
powerpoint pot=application/vnd.ms-powerpoint ppa=application/vnd.ms-powerpoint pps=application/vnd.ms-powerpoint pwz=application/vnd.ms-powerpoint \
wasm=application/wasm bcpio=application/x-bcpio cpio=application/x-cpio csh=application/x-csh dvi=application/x-dvi gtar=application/x-gtar \
hdf=application/x-hdf h5=application/x-hdf5 latex=application/x-latex mif=application/x-mif cdf=application/x-netcdf nc=application/x-netcdf \
p12=application/x-pkcs12 pfx=application/x-pkcs12 ram=application/x-pn-realaudio pyc=application/x-python-code pyo=application/x-python-code \
sh=application/x-sh shar=application/x-shar swf=application/x-shockwave-flash sv4cpio=application/x-sv4cpio sv4crc=application/x-sv4crc \
tar=application/x-tar tcl=application/x-tcl tex=application/x-tex texi=application/x-texinfo texinfo=application/x-texinfo roff=application/x-troff \
t=application/x-troff tr=application/x-troff man=application/x-troff-man me=application/x-troff-me ms=application/x-troff-ms ustar=application/x-ustar \
src=application/x-wais-source xsl=application/xml rdf=application/xml wsdl=application/xml xpdl=application/xml zip=application/zip 3gp=audio/3gpp \
3gpp=audio/3gpp 3g2=audio/3gpp2 3gpp2=audio/3gpp2 aac=audio/aac adts=audio/aac loas=audio/aac ass=audio/aac au=audio/basic snd=audio/basic \
mp3=audio/mpeg mp2=audio/mpeg opus=audio/opus aif=audio/x-aiff aifc=audio/x-aiff aiff=audio/x-aiff ra=audio/x-pn-realaudio wav=audio/x-wav \
avif=image/avif bmp=image/bmp gif=image/gif ief=image/ief jpg=image/jpeg jpe=image/jpeg jpeg=image/jpeg heic=image/heic heif=image/heif png=image/png \
svg=image/svg+xml tiff=image/tiff tif=image/tiff ico=image/vnd.microsoft.icon ras=image/x-cmu-raster pnm=image/x-portable-anymap pbm=image/x-portable- \
bitmap pgm=image/x-portable-graymap ppm=image/x-portable-pixmap rgb=image/x-rgb xbm=image/x-xbitmap xpm=image/x-xpixmap xwd=image/x-xwindowdump \
eml=message/rfc822 mht=message/rfc822 mhtml=message/rfc822 nws=message/rfc822 css=text/css csv=text/csv html=text/html htm=text/html md=text/markdown \
markdown=text/markdown n3=text/n3 txt=text/plain bat=text/plain c=text/plain h=text/plain ksh=text/plain pl=text/plain srt=text/plain \
rtx=text/richtext tsv=text/tab-separated-values vtt=text/vtt py=text/x-python rst=text/x-rst etx=text/x-setext sgm=text/x-sgml sgml=text/x-sgml \
vcf=text/x-vcard xml=text/xml mp4=video/mp4 mpeg=video/mpeg m1v=video/mpeg mpa=video/mpeg mpe=video/mpeg mpg=video/mpeg mov=video/quicktime \
qt=video/quicktime webm=video/webm avi=video/x-msvideo movie=video/x-sgi-movie"
_RARE = "rtf=application/rtf midi=audio/midi mid=audio/midi jpg=image/jpg pict=image/pict pct=image/pict pic=image/pict webp=image/webp xul=text/xul"
def _table(text: str) -> dict[str, str]:
    d: dict[str, str] = {}
    for p in text.split():
        k, _, v = p.partition("=")
        d["." + k] = v
    return d
types_map = _table(_TYPES)
common_types = _table(_RARE)
suffix_map = {".svgz": ".svg.gz", ".tgz": ".tar.gz", ".taz": ".tar.gz", ".tz": ".tar.gz", ".tbz2": ".tar.bz2", ".txz": ".tar.xz"}
encodings_map = {".gz": "gzip", ".Z": "compress", ".bz2": "bzip2", ".xz": "xz", ".br": "br"}
inited = True
def init(files=None): pass
def add_type(type: str, ext: str, strict: bool = True):
    if strict: types_map[ext] = type
    else: common_types[ext] = type
# (type, encoding) of a file name or URL; None for what is unknown
def guess_type(url, strict: bool = True) -> (str?, str?):
    s = str(url)
    if s.lower().startswith("data:"):
        t = s[5:].split(",")[0].split(";")[0]
        return (t if "/" in t else "text/plain", None)
    if "://" in s: s = s.split("?")[0].split("#")[0].split("://", 1)[1].partition("/")[2]
    base, ext = _split(s)
    while ext in suffix_map: base, ext = _split(base + suffix_map[ext])
    encoding: str? = None
    if ext in encodings_map:
        encoding = encodings_map[ext]
        base, ext = _split(base)
    for e in [ext, ext.lower()]:
        if e in types_map: return (types_map[e], encoding)
        if not strict and e in common_types: return (common_types[e], encoding)
    return (None, encoding)
def guess_file_type(path, strict: bool = True) -> (str?, str?): return guess_type(str(path), strict)
def _split(s: str) -> (str, str):
    n = s.replace("\\", "/").split("/")[-1]
    i = n.rfind(".")
    return (s[:len(s) - len(n) + i], n[i:]) if i > 0 and n[:i].strip(".") else (s, "")
def guess_all_extensions(type: str, strict: bool = True) -> list[str]:
    t = type.lower()
    out = [e for e, v in types_map.items() if v == t]
    if not strict: out += [e for e, v in common_types.items() if v == t and e not in out]
    return out
def guess_extension(type: str, strict: bool = True) -> str?:
    all = guess_all_extensions(type, strict)
    return all[0] if all else None
