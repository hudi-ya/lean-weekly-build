#!/usr/bin/env bash
# 校验: 配置片段里选的包, 经过 make defconfig 后是否还在 .config 里。
# 被丢掉通常意味着包名不存在 / 依赖冲突 / 该架构不支持, 提前暴露而不是刷完才发现没插件。
# 用法: verify-config.sh <配置片段> <.config>
set -uo pipefail

FRAG="${1:?用法: $0 <配置片段> <.config>}"
CFG="${2:?用法: $0 <配置片段> <.config>}"

missing=0
while IFS= read -r line; do
  case "$line" in
    CONFIG_PACKAGE_*=y)
      sym="${line%%=*}"
      if ! grep -qx "${sym}=y" "$CFG"; then
        echo "警告: $sym 在 defconfig 后被丢弃 (包不存在或依赖冲突)"
        missing=$((missing + 1))
      fi
      ;;
  esac
done < "$FRAG"

if [ "$missing" -gt 0 ]; then
  echo "共 $missing 个包被丢弃, 请核对包名; 编译继续, 但固件里不会有这些插件。"
else
  echo "配置校验通过: 片段中的包全部保留。"
fi
# 只警告不中断: 上游改包名时不至于整周没固件, 日志里能看到即可
exit 0
