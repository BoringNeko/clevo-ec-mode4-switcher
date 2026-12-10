# Clevo V25xRNx（七彩虹隐星 P15 23）零刷机解锁 GPU 140 W & EC Mode 4 自动切换工具

> 针对 **七彩虹隐星 P15 23（蓝天模具 Clevo `V25xRNx`，`i7-12650H + RTX 4060 Laptop`）** 更换 **230 W 电源** 后双烤仍从 230 W 掉回 180 W（GPU 被打回 85 W）问题的**零刷机完整解决方案**。

## 核心特点

- **零刷 SPI BIOS / 零刷 EC ROM**：全程无需修改或烧录固件（规避 Intel Boot Guard 与 EC 变砖风险），BIOS 调整全部为可逆 NVRAM 参数（配合 SREP 隐藏菜单），Windows 侧通过蓝天官方签名驱动 `AcpiBridge.sys` / `InsydeDCHU.dll` 调用原生接口。
- **彻底解除 CPU / GPU 抢功耗 & 180 W 降功陷阱**：激活蓝天固件原生隐藏的 **EC Mode 4（`0x19000042`）**，在不切娱乐模式、保留性能模式 CPU/GPU 参数与更强 EC 风扇曲线的前提下，彻底绕过 EC 写死的 `180 W → 85 W` 降功事件（`_Q6C`）。
- **无需管理员权限 / 零黑框开机自启**：内置计划任务一键安装脚本，支持 **开机登录延迟 15s + 二次防覆盖复检（+15s）** 与 **睡眠唤醒自动补切（+10s）**，全程静默无窗口闪现。

---

## 测试环境

| 项目 | 实测配置 |
| :--- | :--- |
| 机型 / 模具 | 七彩虹隐星 P15 23（Clevo `V25xRNx`） |
| CPU | Intel Core `i7-12650H`（6P + 4E，H45） |
| GPU | NVIDIA `RTX 4060 Laptop GPU`（PCI DevID `0x28A0`，SubSys `0x25A11558`，VBIOS 额定 `85 W` / 最大 `140 W`） |
| BIOS / EC | InsydeH2O `1.07.09COLO1` / ITE 8051 EC `1.07.03`（`PRJ:V25_7xRNC$`） |
| 电源适配器 | 已升级为 **230 W 电源适配器**（原装 180 W **严禁**长期双烤解锁） |
| 系统驱动依赖 | 蓝天官方 Control Center / `AcpiBridge.sys`（`ACPI\CLV0001\1`，含 `InsydeDCHU.dll`） |

---

## 逆向原理简述

### 1. 为什么换了 230 W 电源依然会从 230 W 掉到 180 W？

通过反汇编 EC 8051 固件（`0x07039..0x070A1`）与 ACPI `DSDT` 确认：

1. EC 内部硬编码了 **`180 W`（`0x00B4`）** 整机功耗检测阈值，且 BIOS 中 `Advanced -> BoardId Power Limit Setting -> Adapter Watt`（写入 EC 命令 `0xE8`）**并不被该例程读取**。
2. 当整机输入功率连续约 6 秒高于 `180 W` **且** 当前处于普通性能模式 `(EC_RAM[0x01D9] & 0x0D) == 0x04` 时，EC 触发 ACPI `_Q6C` 事件：
   - `DSDT` `_Q6C` 执行 `ACBT = Zero; Notify(NPCF, 0xC0)`，瞬间将 GPU 功耗墙从 `140 W` 打回 VBIOS 默认 **`85 W`**；
   - 必须等整机回落到 `130 W`（`0x0082`）以下才会通过 `_Q6D` 恢复。

### 2. 为什么蓝天原生 EC Mode 4（`0x19000042`）能完美解决？

通过 `InsydeDCHU.dll` 向 `Device (DCHU)` 发送命令 `SetDCHU_Data(0x79, 0x19000042)`（`DSDT` `SCMD` 子命令 `0x19`，参数 `0x42` = 性能模式 `0x02` | Boost 标志位 `bit6 = 0x40`）：

- **BIOS / SMM / NVPCF 保持性能模式**：`0x42 & 0x3F = 0x02`，继续下发性能档 CPU 功耗墙与 GPU 静态 `140 W`（`FF04` + `ACBT`）。
- **EC 进入 Mode 4（`EC_RAM[0x01D9] = 0x91`，`mask & 0x0D == 0x01`）**：
  - **完全绕过 `_Q6C` 180 W 陷阱**（EC `0x07048` 仅对 `0x04` 生效，对 `0x01` 放行）；
  - **自动启用更强 EC Boost 风扇曲线**（`0x1FB70` CPU / `0x1FBC0` GPU，高于普通性能模式与娱乐模式）；
  - **原生兼容 Intel DTT**：`gddv_1.bin` 中 `ODV0 = 4` 映射至 `CPU_BOOST_S1/S2`（`75~90 W` / `65~80 W`），即使开启 DTT 也不会被压回 45 W；
  - `DSDT` `ECPM[4] = 0x02`，插拔电源事件仍映射回性能档。

---

## 第一步：BIOS 隐藏菜单完整调整清单（SREP 解锁）

> **进制警告**：以下标注 **`HEX`（十六进制）** 的选项必须在 BIOS 中按十六进制输入；标注 **`DEC`（十进制）** 的选项按十进制输入。修改前建议记录原值；所有项均可通过恢复默认 BIOS 设置还原。

### 1. GPU 功耗墙与动态超频

| 菜单完整路径 | 选项名（NVRAM 偏移） | 进制 | 原值 | 推荐值 | 说明 |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `Advanced -> NV Settings` | `Platform Power Aware Boot` (`Setup+0xBE7`) | 选项 | `Enabled` | **`Enabled`** | **禁止关闭**，关闭后 GPU 会锁死 85 W |
| `Advanced -> NV Settings -> Device 2 NPCF Setting` | `TGP/DB Control` (`Setup+0xBF4`) | **HEX** | `BB44` | **`FF04`** | 性能档启用静态 cTGP（不再和 CPU 抢动态配额）；如需娱乐档也启用静态 cTGP 可填 `FF0C` |
| `Advanced -> NV Settings -> Device 2 NPCF Setting` | 第 3 组（Performance）`Baseline TGP on AC` (`Setup+0xC58`) | **HEX** | `F0` (115W) | **`1B8`** (140W)<br>或甜点 `168` (130W) / `140` (125W) | 计算公式：`85 W + (HEX转十进制 / 8)`；RTX 4060 甜点在 125~130 W，追求极限填 `1B8`（140 W） |

### 2. CPU 性能档功耗与整机限制

> 全部位于 `Advanced -> Power Config Setting` 内本机型激活 SKU 分区（`For CPU Core G Setting`）的**第 3 组（Performance 档）**，均为 **十进制（DEC）**：

| 菜单完整路径 | 选项名（NVRAM 偏移） | 进制 | 原值 | 推荐值 | 说明 |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `Advanced -> Power Config Setting`（`For CPU Core G Setting` 第 3 组） | `Power Limit 1` (`Setup+0x119B`) | **DEC** | `65` | **`75`** | 性能档 CPU 长时功耗墙（W） |
| `Advanced -> Power Config Setting`（`For CPU Core G Setting` 第 3 组） | `Power Limit 2` (`Setup+0x12DB`) | **DEC** | `115` | **`115`** | 短时突发功耗墙（W） |
| `Advanced -> Power Config Setting`（`For CPU Core G Setting` 第 3 组） | `Platform Psys PL1 Power` (`Setup+0x141B`) | **DEC** | `198` | **`240`** | 整机 Psys PL1（W），配合 230 W 电源 |
| `Advanced -> Power Config Setting`（`For CPU Core G Setting` 第 3 组） | `Platform Psys PL2 Power` (`Setup+0x155B`) | **DEC** | `198` | **`250`** | 整机 Psys PL2（W） |
| `Advanced -> Power Config Setting`（`For CPU Core G Setting` 第 3 组） | `Tcc Offset` (`Setup+0x1E81`) | **DEC** | `2` | **`2`** | 保持原值（`TjMAX = 98~100 °C` 保护） |

### 3. 平台功耗与 VR 供电限制

| 菜单完整路径 | 选项名（NVRAM 偏移） | 进制 | 原值 | 推荐值 | 说明 |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `Advanced -> Power & Performance -> CPU - Power Management Control` | `Platform PL1 Power` (`CpuSetup+0x32`) | **DEC** | `180000` | **`230000`** | 单位 mW（`230 W`） |
| `Advanced -> Power & Performance -> CPU - Power Management Control` | `Platform PL2 Power` (`CpuSetup+0x38`) | **DEC** | `180000` | **`240000`** | 单位 mW（`240 W`） |
| `Advanced -> Power & Performance -> CPU - Power Management Control -> CPU VR Settings` | `PSYS PMax Power` (`CpuSetup+0x12B`) | **DEC** | `1680` | **`2160`** | 单位 `0.125 W`（`2160 / 8 = 270 W`），解除原 210 W 平台天花板 |

### 4. 可选进阶项与禁忌提醒

| 菜单完整路径 | 选项名（NVRAM 偏移） | 建议 |
| :--- | :--- | :--- |
| `Advanced -> Power & Performance -> CPU - Power Management Control -> CPU VR Settings -> Core/IA VR Settings` | `For ADL CPU AC Loadline` (`CpuSetup+0x3DF`, **DEC**) | 默认 `200`（`2.00 mΩ`）；可选试降 `170 → 160` 降压降温，须同步用 HWiNFO 检查有效频率防止 IA CEP 虚频 |
| `Advanced -> Power & Performance -> CPU - Power Management Control -> CPU VR Settings -> Core/IA VR Settings` | `For ADL CPU DC Loadline` (`CpuSetup+0x3E1`, **DEC**) | **保持 `200` 勿改**，修改会导致 CPU 功耗计量失真 |
| `Advanced -> Power & Performance -> CPU - Power Management Control -> CPU VR Settings -> Core/IA VR Settings` | `TDC Enable` (`CpuSetup+0x19B`) / `TDC Current Limit` (`CpuSetup+0x191`) / `TDC Time Window` (`CpuSetup+0x1A0`) | **建议保持原厂**，可在默认超线程双烤下平滑兜底整机 ~233 W，保护 230 W 电源与主板 VRM |
| `Advanced -> Thermal Configuration -> Intel(R) Dynamic Tuning Technology Configuration` | `Intel(R) Dynamic Tuning Technology` (`Setup+0x6B1`) | 配合 Mode 4 可保持 **`Enabled`**（若不希望 `SEN2` 温度介入控制也可设 `Disabled`） |
| `Advanced -> Power & Performance -> CPU - Power Management Control` | `C states` (`CpuSetup+0x14`) / `Package C State Limit` (`CpuSetup+0x4B`) | **保持 `Enabled`**（关闭会升高待机温度并损失最高单核 4.7 GHz 睿频） |
| `Advanced -> CPU Configuration`（或 `Advanced -> Advanced Chipset Control`） | `Hyper-Threading` (`CpuSetup+0x5`) | 默认 `Enabled` 最均衡；纯游戏追求全核 4.09 GHz + Ring 3.59 GHz 可选关闭（多核渲染吞吐降 ~15~25%） |

---

## 第二步：Windows 切换脚本与静默开机自启

### 目录结构

```text
clevo-ec-mode4-switcher/
├── README.md                    # 本文档
├── enable_mode4.bat             # 一键手动切换至 EC Mode 4
├── restore_perf.bat             # 一键恢复标准性能模式（0x19000002）
├── install_autostart.bat        # 一键注册开机/唤醒静默自启计划任务（无需管理员）
├── uninstall_autostart.bat      # 一键卸载计划任务
└── scripts/
    ├── clevo_mode4.ps1          # 核心控制脚本（支持 -StatusOnly / -Mode4 / -RestorePerf / -SilentAuto）
    ├── run_mode4_silent.vbs     # 零黑框静默启动包装（WScript.Shell SW_HIDE）
    └── install_mode4_task.ps1   # 计划任务注册/卸载脚本
```

### 快速上手

1. 将本仓库完整复制到任意**不会随意移动的固定目录**（例如 `D:\Tools\clevo-mode4\`）。
2. **手动验证**：双击 `enable_mode4.bat`，看到如下输出即切换成功：
   ```text
   [BEFORE] PSF1=0x04690025 PSF4=0x0000021C (bit2=True) EC[0x01D9]=0x90 -> Performance (0x04, _Q6C 180W trap ACTIVE)
   Switching to EC Mode 4 (0x19000042: Performance BIOS/CPU/GPU + EC Boost Fan, bypassing 180W _Q6C)...
     SetDCHU_Data(0x79, 0x19000042) rc=1
   [AFTER] PSF1=0x04690025 PSF4=0x0000021C (bit2=True) EC[0x01D9]=0x91 -> Mode 4 Perf+Boost (0x01, _Q6C bypassed!)
   ```
   也可在终端执行 `nvidia-smi -q -d POWER` 确认 `Current Power Limit : 140.00 W`。
3. **注册开机与睡眠唤醒静默自启**：双击 `install_autostart.bat`，自动创建计划任务 `\Clevo_AutoMode4`：
   - **开机登录触发**：延迟 `15 秒` 执行，并在 `+15 秒` 自动复检一次（防止 Control Center 晚启动覆盖）；
   - **睡眠唤醒触发**：监听 `Microsoft-Windows-Power-Troubleshooter` `Event ID 1`，延迟 `10 秒` 自动补切；
   - **日志核验**：重启约 30 秒后打开 `scripts\mode4_autostart.log`（自动滚动保留最近 120 行），看到 `EC[0x01D9]=0x91 -> Mode 4 Perf+Boost` 即自启成功。
4. **卸载自启 / 恢复原模式**：随时可双击 `uninstall_autostart.bat` 删除计划任务，或双击 `restore_perf.bat` 切回普通性能模式。

> **提示**：如果在开机后手动点击了 Control Center 的模式切换按钮，`EC[0x01D9]` 会被 Control Center 改回 `0x90`，此时双击一次 `enable_mode4.bat` 即可恢复 Mode 4。

---

## 实测双烤数据对比（HWiNFO64 2s 采样）

| 测试场景 | 时长 | GPU 功耗 / 频率 | CPU 功耗 / 频率（有效频率） | 整机 `Psys` | CPU / GPU / 热点温度 | 电池 & 告警标志 |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **未绕过 `_Q6C`（普通性能档）** | 双烤 | 爆发 140 W → **6s 后掉回 85 W** | ~60 W | ~230 W → **掉回 180 W** | — | 触发 EC `_Q6C` 180 W 陷阱 |
| **方案 A：默认超线程 + Mode 4**（230 W 电源最均衡推荐） | 3 分 22 秒 | **`139.65 W`**<br>`2536 MHz` | **`66.29 W`**（VR TDC 稳态）<br>P `3.40 GHz` / E `2.92 GHz` / Ring `3.00 GHz` | **`233.52 W`**<br>（贴合 230 W 标称） | CPU `85.4 °C`<br>GPU `82.6 °C` / 热点 `97.9 °C` | 电池 `100%` / `0 W` 掉电<br>`20.03 V` 稳定<br>**`PROCHOT/VR_HOT/GPU_THM` 全 0** |
| **方案 B：关超线程 + PL1 75 W + Mode 4**（高主频游戏向） | 6 分钟（末段热平衡） | **`139.65 W`**<br>`2441~2475 MHz` | **`75.01 W`**（PL1 控墙，0 TDC）<br>P **`4.09 GHz`**（有效 `4.06 GHz`）<br>E `3.26 GHz` / Ring **`3.59 GHz`** | **`245.62 W`**<br>（超 230 W 约 6.8%） | CPU `90.8 °C`（峰 `96 °C`）<br>GPU `85.5 °C`（峰 `86.8 °C`）<br>热点 `101.0 °C`（峰 `103.3 °C`） | 电池 `100%` / `0 W` 掉电<br>`20.00 V` 稳定<br>**全零保护/过热告警** |

### 实测调优心得
- **日常最省心组合（方案 A）**：保留超线程与原厂 `VR TDC`，双烤稳态刚好落在 **`140 W GPU + 66.3 W CPU = 整机 233.5 W`**，温度与 230 W 电源负载均处于最佳甜点。
- **高主频游戏组合（方案 B）**：关超线程后 `75 W` 即可全程锁满 P-core `4.09 GHz` + Ring `3.59 GHz`（有效频率比 `99.3%`，无任何 CEP 拉伸）。若在夏天或长时间满载希望压低 230 W 适配器发热与 GPU 逼近 `87 °C` 温度墙的风险，可将 `Baseline TGP on AC`（**HEX**）从 `1B8`（`140 W`）微调为 **`168`**（`130 W`）或 **`140`**（`125 W`），性能仅差 ~1~2%，整机可回到 `230~235 W` 且 GPU 温度可再降 `3~5 °C`。

---

## 注意事项与免责声明

1. **必须搭配 230 W 及以上高质量电源适配器使用**；切勿在原装 180 W 电源下解除 180 W 保护并长时间双烤，以免适配器过热保护或损坏。
2. 解锁高功耗后整机发热量显著增加，请确保笔记本底部进风顺畅（建议垫高或使用散热支架），并关注 GPU 核心（`< 87 °C`）与电源适配器温度。
3. 本工具在七彩虹隐星 P15 23（Clevo `V25xRNx`）上实测验证通过；其他蓝天 DCHU 模具在运行切换前，请先执行 `powershell -ExecutionPolicy Bypass -File scripts\clevo_mode4.ps1 -StatusOnly` 确认状态与自身 `DSDT` 兼容性。
4. 硬件功耗解锁与 BIOS 隐藏参数调整存在一定风险，请自行评估并承担相应责任。
