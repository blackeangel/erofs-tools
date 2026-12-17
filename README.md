**extract.erofs**
===========
**使用 [erofs-utils](https://github.com/erofs/erofs-utils) 实现的提取erofs镜像的工具**  
**提取包含：**
- fs_config
- files_context

**A tool for extracting erofs images implemented using [erofs-utils](https://github.com/erofs/erofs-utils)**  
**Extract contains:**
- fs_config
- files_context
- mkfs_option

**fs_config:** ```/bin/cnd 1000 1000 0755 capabilities=0x1000001400```  
The mode is four octal digits; the first one holds setuid (4), setgid (2) and sticky (1), e.g. ```/tmp 0 0 1777``` or ```/bin/su 0 2000 4755```.  
**files_context:** ```/bin/hw/android\.hardware\.bluetooth@1\.0-service-qti u:object_r:hal_bluetooth_default_exec:s0```  
**mkfs_option:**
```
Filesystem created:    Thu Jan  1 08:00:00 2009
Filesystem UUID:       xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
mkfs.erofs options:    -zlz4hc -T 1230768000 -U xxxxx --fs-config-file=/path/to/configdir/x_fs_config --file-contexts=/path/to/configdir/odm_file_contexts x_repack.img /path/to/src/x
```
---
**cmdline:**
```console
$ extract.erofs --help
usage: [options]
  -h, --help              Display this help and exit
  -i, --image=[FILE]      Image file
  --offset=#              skip # bytes at the beginning of IMAGE
  -p                      Print all entrys
  -P, --print=X           Print the target of path X
  -x                      Extract all items
  -X, --extract=X         Extract the target of path X
  -c, --config=[FILE]     Target of config
  -r                      When using config, recurse directories
  -s                      Silent mode, Don't show progress
  -f, --overwrite         [default: skip] overwrite files that already exist
  -T#                     [1-X] Use # threads,  default: -T0, is X/2
  --only-cfg              Only extract fs_config|file_contexts|fs_options
  -o, --outdir=X          Output dir
  -V, --version           Print the version info
```

```console
$ extract.erofs -V
  erofs-utils:            x.x.x-gxxxxxxxx
  extract.erofs:          x.x.x-000000000
  Available compressors:  lz4, lz4hc, lzma, deflate, zstd, crypto, eamfc
  extract author:         skkk
```

**Amlogic crypto / eamfc images**

Images that use the Amlogic `crypto` / `eamfc` compression can be extracted
(`extract.erofs`, `fsck.erofs`), inspected (`dump.erofs`) and repacked
(`mkfs.erofs -zeamfc` / `-zcrypto`). The payload is Zstandard; the encoder reproduces the
parameters seen in real vendor images (4 KiB window, content size in the frame header,
source extents of at most 64 KiB, data right-aligned in the physical cluster).

Vendors put the crypto configuration into different algorithm slots of the superblock.
All of these are read, and written back to the same slot:

| Slot (`available_compr_algs`) | Seen in                                  | mkfs option           |
|-------------------------------|------------------------------------------|-----------------------|
| 2 (DEFLATE slot, `0x0004`)    | `eamfc` images                           | `-zeamfc`             |
| 4 (`0x0010`)                  | `crypto` images (erofs-utils 1.8.x fork) | `-zcrypto`            |
| 14 (`0x4000`)                 | newer `eamfc` images                     | `-zeamfc,slot=14`     |

Any slot 2 or 4..15 can be requested with `,slot=N` (`-zeamfc,slot=7`, `-zcrypto,slot=9`);
`dump.erofs -s` prints the slot the same way (`Filesystem compr_algs: eamfc,slot=14`).
`extract.erofs` writes the matching `-z<alg> -C <pcluster size>` options into the
mkfs_option file, e.g. `-zeamfc -C 16384` or `-zeamfc,slot=14 -C 16384`. Some images
record a maximum physical cluster size of 0 in the config; it is treated as 16 KiB.

The zstd level is not stored in the image. The default is 14, the lowest level which
did not give a larger image than the original on any image checked. `-zeamfc,level=10`
follows the images that were built with level 10 closely (most frames are byte for byte
identical); other levels are accepted as well (`level=` 1..22).

**Tests**

`tests/special-bits.sh TOOLS_DIR` packs a tree with 4755, 2755, 6755, 2775 and 1777
entries, unpacks it with `extract.erofs`, checks the modes in fs_config and packs the
unpacked tree again. `TOOLS_DIR` is a folder with `mkfs.erofs` and `extract.erofs`;
CI runs it on the Linux x86_64 build.

**Contributors**
- Thanks to [lateautumn233](https://github.com/lateautumn233) for the [erofs-utils](https://github.com/lateautumn233/erofs-utils) compilation method.
- [xiaoleGun](https://github.com/xiaoleGun): Proposal to support MacOS
- [affggh](https://github.com/affggh): Cygwin support
