# Lean 每周自动编译 (x86_64 + 小米 4A 百兆版)

基于 [coolsnowwolf/lede](https://github.com/coolsnowwolf/lede) (Lean 源码),
用 GitHub Actions 每周一自动编译两台设备的固件, 并发布到 Releases。

## 功能

- **定时**: 每周一北京时间 03:00 自动编译 (也可手动触发, 可选只编一台)
- **x86_64 软路由**: EFI 镜像, 常用插件全家桶 (见 `configs/x86_64.config`)
- **小米 4A 百兆版**: 自动打 Breed 直刷分区补丁 (firmware @ 0x50000),
  在 Breed 里选「公版」布局即可直接刷; 软件按 16064 KiB 分区精挑
  (见 `configs/mi4a-100m.config`)
- **缓存**: `dl` 源码包 + `ccache` 编译缓存用 actions/cache 保存/恢复,
  编译失败也会存, 第二次起明显加速
- **校验**: defconfig 后检查选的包有没有被丢弃; 4A 固件体积超限直接报错
- **发布**: 两台固件汇总到一个 Release (tag 为 `build-YYYYMMDD`),
  同时保留 30 天 Artifact

## 仓库结构

```
.github/workflows/build.yml          # 工作流 (定时/手动/缓存/发布)
configs/x86_64.config                # x86_64 软件配置片段
configs/mi4a-100m.config             # 小米4A 软件配置片段
scripts/apply-mi4a-breed-layout.sh   # 4A Breed 直刷分区补丁 (幂等, 带校验)
scripts/verify-config.sh             # 检查 defconfig 有没有丢包
```

## 改软件清单

编辑 `configs/` 下对应文件: 加一行 `CONFIG_PACKAGE_包名=y` 就是装,
行首加 `#` 就是不装。提交后下次编译自动生效。
4A 注意体积上限, x86 注意插件越多编译越久。

## 刷机提醒 (小米 4A)

1. 刷机前备份整片 flash 和 factory/EEPROM 分区
2. Breed 里选「公版」闪存布局, 刷入 sysupgrade 固件时**同时刷入备份的 EEPROM**
   (factory 分区已从 0x30000 移到 0x40000, 漏刷会导致无线/MAC 异常)
3. 之后升级只能用同样 Breed 布局的固件, 不能混刷官方/未改版固件
4. 默认管理 IP 192.168.1.1, root / password, 刷完立即改密码

## 注意

- 建议用**公开仓库**: 私有仓库每月免费 Actions 分钟数有限,
  两台固件每周编译很容易超额
- 公开仓库的定时任务在仓库 60 天无活动后会被 GitHub 自动停用,
  偶尔手动跑一次或提交一次即可保活
- 上游 master 变化较快, 若某周编译失败, 手动触发时把 `lede_ref`
  填成上周能编过的 commit SHA 即可回退
