#!/usr/bin/env bash
# 小米 Mi Router 4A 百兆版 (MT7628AN) —— 改为 Breed 公版布局, 可在 Breed 网页里直接刷
#
# 原厂布局: factory @0x30000, overlay @0x60000(1MB), firmware @0x160000
# Breed 公版: factory @0x40000, firmware @0x50000 (大小 0xfb0000 = 16064 KiB)
# Breed 默认从 0x50000 写固件/启动, 与原厂布局对不上就会无限重启, 本脚本把 DTS 改过去。
# factory 内的 nvmem-layout (eeprom/mac 标定) 会跟着 factory 一起搬到 0x40000。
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

def fail(path, desc):
    sys.exit(f"补丁失败 [{path}]: 没找到 {desc}, 上游可能已改结构, 请人工核对")

def find_block(s, header_pat, path, desc):
    """按大括号配平找到 header_pat 开始的整个节点块, 返回 (start, end, text)。"""
    m = re.search(header_pat, s)
    if not m:
        fail(path, desc)
    i = s.index('{', m.start())
    depth = 0
    for j in range(i, len(s)):
        if s[j] == '{':
            depth += 1
        elif s[j] == '}':
            depth -= 1
            if depth == 0:
                end = j + 1
                if end < len(s) and s[end] == ';':
                    end += 1
                return m.start(), end, s[m.start():end]
    fail(path, desc + " 的闭合大括号")

def indent_of(s, pos):
    line_start = s.rfind('\n', 0, pos) + 1
    return s[line_start:pos]

# ---------- 1) dtsi: factory 移到 0x40000 (连同 nvmem-layout), 0x30000 改 crash, 删 cfg_bak ----------
s = open(dtsi_path).read()

fs, fe, factory_block = find_block(s, r'partition@30000\s*\{', dtsi_path, "partition@30000")
if 'label = "factory"' not in factory_block:
    fail(dtsi_path, 'partition@30000 的 label = "factory"')
# 取出 factory 块里的 nvmem-layout 子块 (eeprom/mac 标定引用, 必须跟着 factory 一起搬)
_, _, nvmem = find_block(factory_block, r'nvmem-layout\s*\{', dtsi_path, "factory 内的 nvmem-layout")
ind = indent_of(s, fs)

crash_block = (f'partition@30000 {{\n{ind}\tlabel = "crash";\n'
               f'{ind}\treg = <0x30000 0x10000>;\n{ind}\tread-only;\n{ind}}};')
s = s[:fs] + crash_block + s[fe:]

cs, ce, crash_old = find_block(s, r'partition@40000\s*\{', dtsi_path, "partition@40000")
if 'label = "crash"' not in crash_old:
    fail(dtsi_path, 'partition@40000 的 label = "crash"')
ind = indent_of(s, cs)
factory_new = (f'partition@40000 {{\n{ind}\tlabel = "factory";\n'
               f'{ind}\treg = <0x40000 0x10000>;\n{ind}\tread-only;\n\n'
               f'{ind}\t{nvmem}\n{ind}}};')
s = s[:cs] + factory_new + s[ce:]

bs, be, bak = find_block(s, r'partition@50000\s*\{', dtsi_path, "partition@50000")
if 'label = "cfg_bak"' not in bak:
    fail(dtsi_path, 'partition@50000 的 label = "cfg_bak"')
line_start = s.rfind('\n', 0, bs)
s = s[:line_start] + s[be:]
open(dtsi_path, "w").write(s)
print(f"已修改 {dtsi_path} (factory -> 0x40000, 删除 cfg_bak)")

# ---------- 2) 机型 DTS: 删 overlay, firmware -> 0x50000 / 0xfb0000 ----------
s = open(dts_path).read()
os_, oe, overlay = find_block(s, r'partition@60000\s*\{', dts_path, "partition@60000")
if 'label = "overlay"' not in overlay:
    fail(dts_path, 'partition@60000 的 label = "overlay"')
line_start = s.rfind('\n', 0, os_)
s = s[:line_start] + s[oe:]

s2, n = re.subn(r'partition@160000(\s*\{\s*label\s*=\s*"firmware";\s*)reg\s*=\s*<0x160000 0xea0000>;',
                r'partition@50000\1reg = <0x50000 0xfb0000>;', s, count=1)
if n == 0:
    fail(dts_path, "firmware@160000")
open(dts_path, "w").write(s2)
print(f"已修改 {dts_path} (firmware -> 0x50000)")

# ---------- 3) mt76x8.mk: 只改 mi-router-4a-100m 的 IMAGE_SIZE ----------
s = open(mk_path).read()
m = re.search(r'(define Device/xiaomi_mi-router-4a-100m\n)(.*?)(endef)', s, re.S)
if not m:
    fail(mk_path, "xiaomi_mi-router-4a-100m 定义")
block = m.group(2)
if re.search(r'IMAGE_SIZE\s*:=\s*14976k', block):
    block = re.sub(r'(IMAGE_SIZE\s*:=\s*)14976k', r'\g<1>16064k', block, count=1)
    s = s[:m.start(2)] + block + s[m.end(2):]
    open(mk_path, "w").write(s)
    print(f"已修改 {mk_path} (IMAGE_SIZE 14976k -> 16064k)")
else:
    print(f"{mk_path}: IMAGE_SIZE 不是预期的 14976k, 未改动, 请人工确认")
PYEOF

# 校验结果
grep -A1 'partition@40000' "$DTSI" | grep -q 'label = "factory"' || { echo "校验失败: factory 未移到 0x40000"; exit 1; }
grep -q 'reg = <0x50000 0xfb0000>' "$DTS" || { echo "校验失败: firmware 未改到 0x50000"; exit 1; }
grep -q 'eeprom_factory_0' "$DTSI" || { echo "校验失败: nvmem eeprom 引用丢失"; exit 1; }
echo "小米4A Breed 直刷布局补丁完成:"
echo "  factory  @ 0x40000 (刷机时须在 Breed 里同时刷入备份的 EEPROM)"
echo "  firmware @ 0x50000, 大小 0xfb0000 (16064 KiB)"
