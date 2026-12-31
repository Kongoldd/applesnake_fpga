# Apple Snake FPGA

![Verilog](https://img.shields.io/badge/HDL-Verilog--2001-blue)
![FPGA](https://img.shields.io/badge/FPGA-Cyclone%20III%20EP3C55F484I7-0068B5)
![Quartus](https://img.shields.io/badge/EDA-Quartus%20II%209.0-orange)
![License](https://img.shields.io/badge/License-MIT-green)

**Apple Snake（苹果蛇）** 是一款在 **革新三代 Altera Cyclone III FPGA** 开发板上用纯 Verilog-2001 实现的物理解谜贪吃蛇游戏（无软核处理器）。  
一条受重力约束的小蛇需要在 21×16 的关卡中爬行、吃苹果变长、推动并利用石块、借助土块架桥，最终钻进黑洞出口过关。

> 本项目使用硬件描述语言写了物理规则、关卡数据、VGA 三级流水渲染、自建关卡编辑器、矩阵键盘交互、数码管/LED 反馈与 4 曲单音方波背景音乐。

---

## 核心特性

- **完整物理解谜规则**：21×16 网格、蛇体最长 16 节；支持阻挡判定（含禁止追尾）、吃苹果成长、推石与石块逐格下落（越底消失）、整蛇重力下落与悬空架桥、黑洞出口过关。
- **7 个内置关卡 + 可视化编辑器**：支持拨码开关选关；内置 6 种工具的关卡编辑器，支持实时预览、双击清空、合法性校验，校验通过后一键保存并直接试玩。
- **VGA 640×480@60Hz 三级流水渲染**：单 25 MHz 像素时钟域，每格 30×30 像素、8 色调色板，蛇头/直身/转弯/蛇尾按邻格自动转向，封面与结算画面采用静态居中大字叠加。
- **全外设联动**：
  - **4×4 矩阵键盘**：1 kHz 扫描 + 每键独立 12 ms 消抖，输出单周期边沿脉冲，按一次走一格、长按不连发。
  - **独立按键 F1–F6**：15 ms 两级同步消抖。
  - **数码管 DP1–DP4**：1 kHz 动态扫描，显示关卡号 / `C` / `E`、编辑器工具号与已吃苹果数。
  - **16 路 LED**：按状态切换 4 种灯效（常亮 / 32 Hz 跑马 / 4 Hz 乒乓 / 8 Hz 齐闪）。
  - **4 曲 BGM**：基于 MIDI 转换的单音方波播放器，随状态自动切歌（4 拍内即时起音）。
- **数据与逻辑分离**：关卡、精灵、点阵字库和曲谱全部由 Python 脚本生成 `.mif` 文件，修改素材无需改动 RTL 代码。

---

## 玩法与操作说明

### 按键映射

| 输入 | 菜单 (`MENU`) | 游戏 (`PLAY`) / 结算 | 编辑器 (`EDIT`) |
| --- | --- | --- | --- |
| **4×4 键盘 `2/4/6/8`** | — | 上 / 左 / 右 / 下 | 移动光标 |
| **`F1`** | 开始所选关卡 | 失败画面重试本关 | 放置当前工具 |
| **`F2`** | — | 暂停 / 继续 | 循环切换工具（`0..5`） |
| **`F3`** | — | — | 2 秒内连按两次清空全图 |
| **`F4`** | 进入编辑器 | — | 校验并保存，通过后直接试玩 |
| **`F5`** | — | 返回菜单 | 退出编辑器（不保存） |
| **`F6`** | — | 重开本关（失败画面可用） | — |
| **`SW1–SW3`** | 选关：`000` 自建关，`001–111` 内置 1–7 关（`SW1` 为高位） | — | — |
| **`SW8`** | 全局复位（拨上有效） | 全局复位 | 全局复位 |

> **编辑器工具**：`0` 空（擦除）、`1` 土块、`2` 出口（黑洞）、`3` 苹果、`4` 石块、`5` 蛇头起点（要求 `x ≥ 2` 且左侧两格为空）。校验至少需要 1 块土、1 个出口和恰好 1 个蛇头，苹果为可选项；校验失败时 DP1 显示 `E` 持续 1 秒。

### 外设显示与音频

| 状态 | 数码管 (`DP1–DP4`) | LED (`LED1–16`) | BGM 曲目 |
| --- | --- | --- | --- |
| `MENU` | `DP1`: 关卡号 / 自建`0` / 未保存`E` | 全亮 | Bad Apple（循环） |
| `PLAY` | `DP1`: 关卡号，`DP3–4`: 苹果数 | 32 Hz 单点跑马 | Sakura Tears（循环） |
| `PAUSE` | 同 `PLAY` | 全亮 | Sakura Tears（循环） |
| `EDIT` | `DP1`: `C`（校验失败闪 `E`），`DP2`: 工具号 | 4 Hz 单点乒乓 | Bad Apple（循环） |
| `WIN` | 同 `PLAY`（1.5 秒后自动下一关） | 8 Hz 全灯齐闪 | 胜利音效（单次） |
| `DEATH` | 同 `PLAY` | 8 Hz 全灯齐闪 | 失败音效（单次） |

---

## 硬件平台配置

| 项目 | 说明 |
| --- | --- |
| 开发板 | 革新三代 FPGA 实验平台 |
| FPGA 器件 | Altera Cyclone III **EP3C55F484I7** |
| 开发工具 | Quartus II 9.0 |
| 时钟 | 板载 50 MHz（`T1`）→ 二分频单一 **25 MHz** 时钟域 |

**板级拨码开关与跳线**：

| 开关 / 跳线 | 设置 | 作用 |
| --- | --- | --- |
| `SEL1 / SEL2` | `10` | 接入 4×4 矩阵键盘、音频（`B6`）与 LED9–16 |
| `VLPO` | `0` | 启用 LED1–8 与 VGA |
| `KSI` | `0` | 仅使用 F1–F6 独立按键 |
| `TIS` | `0` | 接入 VGA 显示输出 |
| `DP9` | 显示 `2` | 数码管 / LED 复用模式 |
| `BZ1` | 跳线 `2–3` | 选择 2 W 喇叭输出音乐 |

---

## 系统架构

系统采用**单一 25 MHz 时钟域**，由 17 个 Verilog-2001 模块分层构成：

```text
apple_top
 ├── 时钟/复位 : 50 MHz 二分频 + 上电复位 + SW8
 ├── 输入层    : debounce ×6 (F1–F6), keypad_4x4 (2/4/6/8)
 ├── 控制/逻辑 : game_fsm, apple_core, editor_ctrl, level_loader
 ├── 片上存储  : level_rom, custom_ram, terrain_ram (双读口)
 └── 输出层    : vga_ctrl (+ sprite_rom, text_rom), seg7_ctrl, led_ctrl, bgm_player (+ song_rom)
```

---

## 综合资源与时序结果

在 Quartus II 9.0（Cyclone III `EP3C55F484I7`）下全流程编译（`map / fit / asm / sta`）**0 Error**：

| 指标 | 结果 | 占比 / 备注 |
| --- | --- | --- |
| 逻辑单元 (`Total LE`) | **4,284** / 55,856 | 8% |
| 专用寄存器 (`Registers`) | **1,207** / 55,856 | 2% |
| 片上存储 (`Memory Bits`) | **229,888** / 2,396,160 | 10%（32 个 M9K） |
| I/O 引脚 (`Pins`) | **57** / 328 | 17% |
| PLL / 嵌入式乘法器 | **0 / 0** | 0% |
| `clk25` Fmax (Slow 100°C) | **36.13 MHz** | 目标 25 MHz |
| `clk25` Setup Slack (Slow 100°C) | **+12.321 ns** | TNS = 0.000 |
| `clk25` Hold Slack (Slow 100°C) | **+0.333 ns** | TNS = 0.000 |

---

## 目录结构

```text
applesnake_fpga/
├── rtl/              17 个 Verilog-2001 源文件
├── quartus/          Quartus 工程文件 (qpf/qsf/sdc/dpf/pins_import.qsf) 与 mif/ 初始化数据
├── sim/              模块级 testbench、检查清单与 ModelSim 脚本
├── tools/            Python 数据生成脚本 (MIF)、编译检查与假硬件验证脚本
├── docs/             RTL 接口速查 (rtl_interfaces.md) 与内置关卡数据 (levels.json)
├── DESIGN.md         详细设计与规则说明
├── LICENSE           MIT 开源协议
└── README.md
```

---

## 快速开始

### 1. 使用 Quartus II 打开并编译

1. 使用 Quartus II 9.0 打开 `quartus/applesnake_top.qpf`（源文件、MIF 路径与引脚分配已配置在 `.qsf` 中）。
2. 执行完整编译（Start Compilation）。
3. 命令行编译检查：
   ```bash
   python tools/full_compile.py
   ```
4. 将生成的 `.sof` 下载至革新三代开发板，按上表拨好拨码开关即可开始游戏。

### 2. 运行 Python 自动化验证

无需 FPGA 开发板或 ModelSim 即可在本地验证核心规则与外设逻辑（需 Python 3 与 `Pillow`）：

```bash
python tools/fake_board.py   # 65 / 65 PASS：规则、状态机、编辑器、数码管、LED 与 VGA 渲染
python tools/test_music.py   # 44 / 44 PASS：曲谱格式、播放器状态机、音准误差与切歌时序
python tools/test_keypad.py  # 13 / 13 PASS：矩阵键盘扫描、12 ms 消抖与单拍脉冲
```

### 3. 重新生成 MIF 素材（可选）

```bash
python tools/gen_levels.py     # 生成内置 7 关 level_rom.mif
python tools/gen_sprites.py    # 生成 24 变体 sprite_rom.mif
python tools/gen_text_rom.py   # 生成封面/结算 text_rom.mif
python tools/gen_ram_mif.py    # 生成 terrain_ram.mif 与 custom_ram.mif
python tools/midi2song.py      # 从 MIDI 文件生成 song_rom.mif
```

---

## 说明与限制

- **仿真说明**：`sim/` 目录包含完整的 ModelSim Verilog testbench 与检查清单，由于开发环境未安装 ModelSim，本仓库当前主要通过 `tools/` 下的 122 项 Python 假硬件断言进行回归验证。
- **许可证说明**：Quartus II 评估版无法导出 `.sof` 比特流文件，下载上板需使用具备正式 license 的 Quartus II 环境。
- **输入方式**：当前使用板载 4×4 矩阵键盘作为方向输入，未接入 PS/2 键盘。

## License

本项目采用 [MIT License](LICENSE) 开源。

