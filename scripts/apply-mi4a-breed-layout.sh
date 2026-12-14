#!/usr/bin/env bash
# 小米 Mi Router 4A 百兆版 (MT7628AN) —— 改为 Breed 公版布局, 可在 Breed 网页里直接刷
#
# 原厂布局: factory @0x30000, overlay @0x60000(1MB), firmware @0x160000
# Breed 公版: factory @0x40000, firmware @0x50000 (大小 0xfb0000 = 16064 KiB)
# Breed 默认从 0x50000 写固件/启动, 与原厂布局对不上就会无限重启, 本脚本把 DTS 改过去。
#
# 用法: bash apply-mi4a-breed-layout.sh <lede源码目录>
# 幂等: 已打过补丁会直接跳过; 上游文件结构变了会报错退出, 不会悄悄改坏。
set -euo pipefail

SRC="${1:?用法: $0 <lede源码目录>}"
DTSI="$SRC/target/linux/ramips/dts/mt7628an_xiaomi_mi-router-4.dtsi"
DTS="$SRC/target/linux/ramips/dts/mt7628an_xiaomi_mi-router-4a-100m.dts"
MK="$SRC/target/linux/ramips/image/mt76x8.mk"

for f in "$DTSI" "$DTS" "$MK"; do
  [ -f "$f" ] || { echo "找不到文件: $f (源码结构可能已变化)"; exit 1; }
done

if grep -q 'reg = <0x50000 0xfb0000>' "$DTS"; then
  echo "已是 Breed 直刷布局, 跳过。"
  exit 0
fi

python3 - "$DTSI" "$DTS" "$MK" <<'PYEOF'
import re, sys

dtsi_path, dts_path, mk_path = sys.argv[1:4]

def patch(path, subs, required=True):
    s = open(path).read()
    orig = s
    for pat, rep, desc in subs:
        s2, n = re.subn(pat, rep, s, count=1, flags=re.S)
        if n == 0 and required:
            sys.exit(f"补丁失败 [{path}]: 没找到 {desc}, 上游可能已改结构, 请人工核对")
        s = s2
    if s != orig:
        open(path, "w").write(s)
        print(f"已修改 {path}")

# 1) dtsi: factory 0x30000 -> 0x40000, 删除 cfg_bak @0x50000
patch(dtsi_path, [
    (r'factory:\s*partition@30000\s*\{\s*label\s*=\s*"factory";',
     'partition@30000 {\n\t\t\tlabel = "crash";', "factory@30000"),
    (r'partition@40000\s*\{\s*label\s*=\s*"crash";',
     'factory: partition@40000 {\n\t\t\tlabel = "factory";', "crash@40000"),
    (r'\n\s*partition@50000\s*\{[^}]*label\s*=\s*"cfg_bak";[^}]*\};',
     '', "cfg_bak@50000 分区块"),
])

# 2) 机型 DTS: 删除 overlay 分区, firmware 改到 0x50000 / 0xfb0000
patch(dts_path, [
    (r'\n\s*partition@60000\s*\{[^}]*label\s*=\s*"overlay";[^}]*\};',
     '', "overlay@60000 分区块"),
    (r'partition@160000\s*\{(\s*label\s*=\s*"firmware";\s*)reg\s*=\s*<0x160000 0xea0000>;',
     r'partition@50000 {\1reg = <0x50000 0xfb0000>;', "firmware@160000"),
])

# 3) mt76x8.mk: 只改 mi-router-4a-100m 这一段的 IMAGE_SIZE 14976k -> 16064k
s = open(mk_path).read()
m = re.search(r'(define Device/xiaomi_mi-router-4a-100m\n)(.*?)(endef)', s, re.S)
if not m:
    sys.exit(f"补丁失败 [{mk_path}]: 没找到 xiaomi_mi-router-4a-100m 定义")
block = m.group(2)
if 'IMAGE_SIZE := 14976k' in block:
    block = block.replace('IMAGE_SIZE := 14976k', 'IMAGE_SIZE := 16064k', 1)
    s = s[:m.start(2)] + block + s[m.end(2):]
    open(mk_path, "w").write(s)
    print(f"已修改 {mk_path} (IMAGE_SIZE 14976k -> 16064k)")
else:
    print(f"{mk_path}: IMAGE_SIZE 不是预期的 14976k, 未改动, 请人工确认")
PYEOF

# 校验结果
grep -q 'factory: partition@40000' "$DTSI" || { echo "校验失败: factory 未移到 0x40000"; exit 1; }
grep -q 'reg = <0x50000 0xfb0000>' "$DTS" || { echo "校验失败: firmware 未改到 0x50000"; exit 1; }
echo "小米4A Breed 直刷布局补丁完成:"
echo "  factory  @ 0x40000 (刷机时须在 Breed 里同时刷入备份的 EEPROM)"
echo "  firmware @ 0x50000, 大小 0xfb0000 (16064 KiB)"
