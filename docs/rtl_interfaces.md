# RTL 接口速查

顶层 `apple_top`；全部逻辑在 25MHz 时钟域（`clk50` 二分频得 `clk25`）。
格索引 `idx = y*21 + x`（0..335），存储器深度 512 / 4096 / 1024 / 64 按需。
ROM/RAM 全部为同步读 altsyncram（地址采样后下一拍出数据），MIF 在 `quartus/mif/`。

## apple_top.v
| 端口 | 方向 | 说明 |
|---|---|---|
| clk50 | in | T1，50MHz |
| key_raw[5:0] | in | F1..F6，按下=0（F1 AB15 F2 AA16 F3 AB19 F4 W19 F5 U19 F6 AA22） |
| sw_lvl[2:0] | in | SW1..SW3 = N18 M20 AA15；`sw={sw_lvl[0],sw_lvl[1],sw_lvl[2]}`，SW1 为高位 |
| sw_rst | in | SW8 = F8（上=复位） |
| led[15:0] | out | LED1..16，低有效（引脚 U12 V12 V15 W13 W15 Y17 R16 T17 E11 C13 F11 C15 E14 B7 B8 B9） |
| kbd_row[3:0] | out | 4×4 键盘行驱动，低有效（C4 A16 A15 A14） |
| kbd_col[3:0] | in | 4×4 键盘列，低=按下（A13 F9 D10 B10） |
| audio | out | B6（SEL=10；BZ1 跳 2-3 接喇叭） |
| seg[7:0] | out | {dp,g,f,e,d,c,b,a} = M19 M21 N20 N21 P21 R21 W20 AA20 |
| dig[7:0] | out | 位选低有效，dig[7]=DP1 … dig[4]=DP4 = V16 AA17 U22 V22 W22 Y22 Y21 AB20 |
| r,g,b | out | U20 R22 P22 |
| hsync,vsync | out | N22 M22，负同步 |

内部：`debounce ×6`（F1..F6）→ `kf1..kf6`；`keypad_4x4` → `kp_edge` 取 2/8/4/6 = 上/下/左/右 方向（实测键号=索引）；
`game_fsm`；`level_rom`(clock=clk25, addr=12b)；`level_loader`；`terrain_ram`（逻辑读地址 =
`edit_mode ? ed_raddr : core_rd_addr`，渲染读 = `vga_rd_addr`，写 mux：loader > editor > core）；
`custom_ram`（读地址编辑时 `ed_c_raddr`，否则 `ld_c_raddr`）；`editor_ctrl`；`apple_core`
（`mv_*_s` 为 1 拍脉冲，`core_rst`/`core_start` 来自 fsm）；`vga_ctrl`（`rb`→terrain_ram）；
`seg7_ctrl`；`led_ctrl`（输出取反驱动 LED）；`bgm_player` + `song_rom`（`song_sel` 由 state 选曲）。

## game_fsm.v
状态 `state[2:0]`：0 MENU / 1 PLAY / 2 PAUSE / 3 EDIT / 4 DEATH / 5 WIN。
装载序列：Q_IDLE → Q_REQ（`load_start=1, core_rst=1, loading=1`）→ Q_WAIT（等 `ld_done` →
`core_rst=0, core_start=1`，state=PLAY）。
| 端口 | 说明 |
|---|---|
| sw[2:0] | 关卡选择 0..7（0=自建） |
| kf1..kf6 | F1..F6 单拍脉冲 |
| ld_done | loader 完成脉冲 |
| ed_ok / ed_fail | 编辑器保存校验通过/失败 |
| edit_bad | 输出：校验失败后 DP1 显示 `E` 1 秒（接 seg7_ctrl） |
| core_death / core_win | apple_core 结束脉冲 |
| win_scroll_done | 恒接 1（静态居中显示，不滚动） |
| state, lv_num, level_active, custom_active, edit_mode, invalid_sel, custom_saved | 状态/显示 |
| core_rst, core_start, load_start, load_src, load_level, loading | 控制 |

菜单：F1 开始（sw≠0 或 custom_saved）；F4 进编辑器（edit_mode=1, state=EDIT）。
PLAY：F2 暂停、F5 菜单、F6 重载；`core_death→DEATH`；`core_win→WIN`。
WIN：进入即显示，1.5 秒（`hold_cnt` 到 37_499_999 @25MHz）后
内置 1..6 自动下一关，第 7 关/自建回菜单；期间屏蔽按键。
DEATH：F1 或 F6 重载本关，F5 菜单。
EDIT：`ed_ok` 保存（custom_saved=1）并**立即加载自建关进 PLAY（保存并试玩）**；F5 退出（不保存）。
`ed_fail` 留在编辑，`edit_bad` 置 1 持续 1 秒（DP1 显示 `E`）。

## apple_core.v
| 端口 | 说明 |
|---|---|
| start | 装载结束后启动（初始 3 节平躺：头 (hx,hy)，身 (hx-1,hy)，尾 (hx-2,hy)） |
| mv_up_s/mv_dn_s/mv_lf_s/mv_rt_s | 方向脉冲（1 拍） |
| hdr_hx[4:0], hdr_hy[3:0] | level_loader 捕获的蛇头 |
| rd_addr[8:0] / rd_data[2:0] | terrain_ram 读地址（同步，下一拍有效）；内部 `aw` 等待位 |
| wr_en, wr_addr[8:0], wr_data[2:0] | 写回 terrain（吃苹果/出口/推石时清格） |
| snake_flat[143:0] | 16 格 × 9bit `{y[3:0], x[4:0]}`，head→tail |
| len[4:0], apples[7:0], head_x[4:0], head_y[3:0] | 显示/计分 |
| win_pulse, death_pulse | 结束脉冲 |

规则：越界/土(1)/蛇头(5)/**任何蛇格（含蛇尾）** 阻挡（追尾也不允许）；苹果(3) 成长 + apples++；
出口(2) 过关；石(4) 前方格在界内、为空且非蛇格才可推，石块逐格下落，遇土/石/出口/任一蛇格
停在其上一格，落出底部消失；每步后重力：每格下方都无支撑（只认地形）→ 整体下降一格并重复，
任一格到达/越过底部边界仍无支撑 → death。出口格清 0 后不再可进。

## level_loader.v
L_IDLE → L_W（等 ROM/RAM 1 拍）→ L_U（写 terrain，给下一地址）；3 拍/格，约 1010 拍。
`src=0` 用 `level_rom`（`rom_addr={level[2:0], idx[8:0]}` 12bit），`src=1` 用 `custom_ram`。
遇到编码 5 的格：`hdr_hx<=x,hdr_hy<=y` 且 **写入 terrain 的值清为 0**；`done_pulse` 一拍。
`busy` 装载期间为 1。

## editor_ctrl.v
状态：E_IDLE / E_APP / E_APP2 / E_VAL_W / E_VAL / E_SAVE_W / E_SAVE / E_CLEAR / E_RES / E_INIT_C。
| 端口 | 说明 |
|---|---|
| edit_mode | 由 fsm 给出（EDIT=1）；进入沿触发初始化：**无条件清空 terrain（全 0）、无蛇头（spawn_valid=0）**，不读取 custom_ram |
| kf1..kf4 | F1 放置、F2 切工具、F3 双击清空（2s 内）、F4 校验保存 |
| dir_up/dn/lf/rt | 光标移动（裁剪 0..20 / 0..15）；按一次走一格（kp_edge 单拍，无连发） |
| custom_saved | 仅用于 MENU 状态判断 000 是否可玩/显示 0 或 E |
| c_data / c_raddr | 读 custom_ram（恢复/初始化） |
| rd_data / ed_raddr | 读 terrain_ram（校验/保存） |
| ed_we, ed_waddr, ed_wdata | 写 terrain（工具/清空/初始化） |
| c_we, c_waddr, c_wdata | 保存到 custom_ram |
| cx,cy, tool[2:0] | 光标/工具 0..5（0 空 1 土 2 出口 3 苹果 4 石 5 蛇头） |
| spawn_x/y, spawn_valid | 蛇头位置（蛇头工具需 cx≥2；旧头清除；写 0/1..4 到蛇头格取消 valid） |
| ok_pulse, fail_pulse | 校验结果 |

校验 `res_ok = spawn_valid && spawn_x>=2 && soil!=0 && exits!=0 && heads==1 &&
body_left_cells_empty`；保存写 336 格（含 5 编码）。

## terrain_ram.v / custom_ram.v
- `terrain_ram(clk, we, waddr[8:0], wdata[2:0], ra[8:0], rb[8:0], qa[2:0], qb[2:0])`：
  2 个 altsyncram DUAL_PORT 512×3（A：写+逻辑读；B：写+VGA 读），共享写口；
  `read_during_write = OLD_DATA`；`qa/qb` 均为寄存读输出（同步 1 拍）。
- `custom_ram(clk, we, waddr[8:0], wdata[2:0], raddr[8:0], q[2:0])`：altsyncram DUAL_PORT 512×3。
- MIF：`mif/terrain_ram.mif`、`mif/custom_ram.mif`（全 0，512×3）。

## level_rom.v
`level_rom(clock, addr[11:0], data[2:0])`：altsyncram ROM 4096×3，`init_file="mif/level_rom.mif"`；
地址 `{level[2:0], idx[8:0]}`，槽 0 全 0，槽 1..7 = MATLAB Map2..Map8（21×16，含 5=蛇头）。

## sprite_rom.v / text_rom.v
- `sprite_rom(clock, addr[9:0], word[89:0])`：1024×90 ROM，`mif/sprite_rom.mif`；
  addr=`{variant[4:0], row[4:0]}`（row≥30 为 0）；像素 x 在 `word[3*x +: 3]`，值为调色板索引
  （0 透明,1 黑,2 红,3 绿,4 黄,5 蓝,6 品,7 白）。24 变体：0 地板 1 石 2 苹果 3 洞
  4..7 头 r0-3 8..11 身 r0-3 12..15 弯A 16..19 弯B 20..23 尾 r0-3。
- `text_rom(clock, addr[5:0], word[95:0])`：64×96 ROM，`mif/text_rom.mif`；
  addr=`{msg[1:0], row[3:0]}`；msg0=封面“苹果蛇”64 列、msg1=WIN“挑战成功”80 列、
  msg2=DEATH“菜就多练👎”96 列；bit 选择：cols-1-col。

## vga_ctrl.v
| 端口 | 说明 |
|---|---|
| state[2:0], edit_mode | 渲染模式 |
| cx[4:0], cy[3:0], tool[2:0] | 编辑器光标/工具 |
| snake_flat[143:0], len[4:0] | 蛇与长度 |
| spawn_x/y, spawn_valid | 编辑器蛇头/身/尾预览 |
| rb[8:0] → terr[2:0] | 地形读地址（组合，来自 stage0），1 拍后 `terr` 有效 |
| r,g,b,hsyncb,vsyncb | 25MHz 寄存输出 |

几何：板区 x 0..629（21×30），y 0..479（16×30）；右侧 10px（x 630..639）黑；hs 低 656..751，vs 低 491..492，
总 800×525。3 级对齐流水（stage0→地形 ROM→stage1 算 sprite/text 地址→ROM→stage2 合成→输出寄存器）。
颜色：调色板索引→RGB（`pal3`）；SKY=青(011) RED=红(100) YELLOW=黄(110) WHITE=白(111) BLACK=黑(000)。
MENU：苹果环（40px 间隔，贴边 30px 圈）+ 底部 8 节蛇（y 405..434, x 95..334, 尾+6 身+头）
+ 8 倍白色标题（x 64..575, y 176..303）。WIN/DEATH：文字静态居中（y 208..271，分别为
4 倍黄“挑战成功”/ 4 倍红“菜就多练👎”），不滚动；背景保留地形/蛇。EDIT：地形 + 编辑器蛇
预览 + 光标 2px 白框闪烁（`blink_cnt[23]`）。

## seg7_ctrl.v
`seg7_ctrl(clk,rst,state[2:0],level_active,custom_active,lv_num[2:0],edit_mode,edit_bad,tool[2:0],
invalid_sel,score[7:0], seg[7:0], dig[7:0])`。
1kHz 扫描相位：DP1=dig7、DP2=dig6、DP3=dig5、DP4=dig4（低有效）。
DP1：EDIT→`C`（edit_bad 时 `E`）；MENU：invalid→`E`、custom→`0`、否则关卡号；PLAY/PAUSE/WIN/DEATH：关卡号
（自建 `0`）；DP2：EDIT→工具号；DP3/DP4：已吃苹果数十位/个位（≤99）。段码高有效
`{g,f,e,d,c,b,a,dp}`。

## led_ctrl.v
`led_ctrl(clk,rst,state[2:0],led[15:0])`（输出高=亮，顶层取反）：MENU/PAUSE 全亮；
PLAY 32Hz 单点右移跑马（31.25ms/步，独立 20bit 计数 781,249@25MHz，循环）；EDIT 4Hz 单点左右乒乓（250ms/步）；WIN/DEATH 8Hz 全灯齐闪（125ms 翻转）。
LED 灯效由当前状态与内部独立计数器驱动。

## keypad_4x4.v
`keypad_4x4(clk,rst,col_in[3:0],row[3:0],pressed[15:0],kp_edge[15:0])`：
1kHz 扫描（`scan_cnt` 0..24_999），行输出低有效，`raw=~col_in`；每键独立消抖（连续 3 个 tick
稳定≈12ms）；`kp_edge` **每拍先清 0**，仅在稳定变化的 tick 置 1 拍。键号=`{row[1:0],col[1:0]}`：
1→2、4→4、6→6、9→8（方向）；`pressed` 为消抖后的保持电平（顶层不使用）。

## debounce.v
`debounce(clk,rst,raw_in,press_pulse)`：25MHz 计数 374,999（15ms）稳定，下降沿（按下）
输出 1 拍脉冲。F1..F6 各一个实例。SW8 复位不消抖（直接同步使用）。

## song_rom.v / bgm_player.v / bgm 选曲
- `song_rom(clock, addr[12:0], data[13:0])`：8192×14 altsyncram ROM，`mif/song_rom.mif`；
  地址 `{song[1:0], idx[10:0]}`；数据 `{pitch[5:0], dur[7:0]}`（10ms 单位，pitch 0 休止/尾，
  dur=0 曲终标记，1..63= MIDI 39..101 = D#2..F7）。
- `bgm_player(clk, rst, song_sel[1:0], audio)`：25MHz 单音方波；0/1 循环，2/3 单次。
  切歌（`song_sel != cur`）：立即静音（tone=0）并复位 half/tone_cnt，强制 2 拍后 tick 载入新曲首条
  （`tick_cnt <= TICK-2`），首音约 3–4 拍内响起；每首循环经 `idx==2047` 回 0（槽 0/1 才有终止符）。
- 选曲：state==MENU/EDIT → 0（badapple）；PLAY/PAUSE → 1（Sakura Tears）；
  WIN → 2（成功）；DEATH → 3（失败）。
- MIF 由 `tools/midi2song.py` 生成；`tools/gen_songs.py`（默认全 0 静音，`--songs` 内置曲）可覆盖。
