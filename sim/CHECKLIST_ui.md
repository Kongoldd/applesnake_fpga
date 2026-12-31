# UI 模块 Testbench 检查清单（desk-check 版）

三个 TB 均只用 RTL 源码做人工推演核对（本机无 ModelSim），但代码本身是
标准 Verilog-2001，已按 Quartus 9.0 / ModelSim-Altera 的语法约束编写：

- `` `timescale 1ns/1ps ``，25 MHz 时钟（40 ns 周期），rst 同步高有效 1 拍；
- 按键一律在时钟下降沿置位、上升沿后 1 ns 撤销，保证正好 1 个时钟宽；
- 全部为整型 PASS/FAIL：每项打印 ``[PASS]/[FAIL]`` 与消息，末尾打印
  ``RESULT: PASS/FAIL``；不读外部文件、不写文件；
- 期望值严格按 2026-12-11 的 RTL 推演（含两处与任务文字说明不一致的地方，
  见文末「RTL 疑点」）。

运行：``cd sim ; do run_tb_ui.do``（或 ``vsim -c -do run_tb_ui.do``）。

---

## 1. tb_editor_ctrl.v （editor_ctrl）

时序前提：放置路径是「检测 kf1 → 下拍 E_APP 写」，写脉冲在按键拍之后第
2 个上升沿出现、只宽 1 拍；校验路径 E_VAL 225 拍 + E_SAVE 225 拍，故每次
F4 后等 700 拍。TB 用 256×3bit 数组模拟地形 RAM 与自建关 RAM，地址
``{cy,cx}``。

| # | 用例 | 激励 | 期望（desk-check 值） |
|---|------|------|------------------------|
| c0 | 复位默认值 | do_reset | cx=cy=0、tool=0、ed_we=c_we=c_hdr_we=0、spawn_valid=0、hdr_len=3、hdr_off=0、ed_raddr=0、无 ok/fail |
| c1 | edit_mode=0 按键无效 | edit_mode=0 下依次按 K1/K2/K3/K4/K7/K8/K9/K10 | 无 ed_we、无 c_we、无 ok/fail；cx=cy=0、tool=0、spawn_valid=0 |
| c2 | 光标与边界 | K7（已在 cy=0）、K9（已在 cx=0）、K8×14、再加 K8、K7×14、再加 K7、K10×14、再加 K10、K9×14、再加 K9 | cy 到 14 后不再增；cx 到 14 后不再增；回 0 后不再减；ed_raddr=0xE0（cy=14）与 0x00（全 0） |
| c3 | 工具循环 | K2×6 | tool 依次 1、2、3、4、5、0 |
| c4 | 放土/石/苹果/出口 | 光标 (3,4)，tool=1/2/3/4 各按 K1 一次 | 每次 1 拍 ed_we=1，且同一拍 ed_waddr=0x43、ed_wdata 分别 1/4/3/2；地形数组 0x43 依次变 1/4/3/2 |
| c5 | 放蛇头 + 同格覆盖清 spawn | 光标 (5,6)，tool=5 按 K1；再 tool=0 在同格按 K1；再放头；再到 (7,6) 放土 | 头：ed_we=1、ed_waddr=0x65、ed_wdata=0（地形写空气）、spawn_valid=1、spawn_x=5、spawn_y=6；同格写 0 后 spawn_valid=0；再放头恢复 1；他格（0x67）写土后 spawn_valid 保持 1 |
| c6 | cx<2 放头 | 光标 (1,6)，tool=5 按 K1 | **[RTL-1]** RTL 仍发 ed_we=1、ed_waddr=0x61、ed_wdata=0（任务文字说"不写"）；spawn_valid 保持 1、spawn_x/y 保持 (5,6) |
| c7a | F3 单次=仅武装 | 按 K3 一次，等 100 拍 | 无 ed_we；0x67=1、0x43=2 地形不变；spawn_valid 不变 |
| c7b | F3 两次=清空 | 2 s 内再按 K3，等 420 拍 | 225 次 ed_we，地址 0..224 顺序写 0（clr_seq_err=0）；spawn_valid=0；地形 0..224 全 0 |
| c8 | 合法图 + F4 保存 | 清空后放出口(1,1)=2、苹果(2,1)=3、头(5,6)，体格 (4,6)(3,6) 为空气；按 K4，等 700 拍 | ok_pulse 恰 1 次、fail=0；225 次 c_we 地址 0..224（cw_exp 走完、无乱序）；c_hdr_we 恰 1 次；hdr_len=3、hdr_hx=5、hdr_hy=6、hdr_off={0,0,0,0E,0F}=40'h0000000E0F；cram[0..224] 与地形一致 |
| c9a | 非法图：体格非空 | 在体格 (4,6) 放土后 F4，等 700 拍 | fail_pulse=1、ok=0、无 c_hdr_we；**[RTL-2]** 仍发 225 次 c_we（0..224），并把 0x64=1 覆盖进自建关；头寄存器保持旧值（hdr 3/5） |
| c9b | 非法图：无出口 | 擦除 (1,1) 后 F4 | fail=1、ok=0、无 c_hdr_we；225 次 c_we |
| c9c | 非法图：无苹果 | 擦除 (2,1) 后 F4 | fail=1、ok=0、无 c_hdr_we；225 次 c_we |
| c9d | 非法图：无蛇头 | 双 F3 清空后 F4 | spawn_valid=0 且 (1,1) 也被清 0；fail=1、ok=0、无 c_hdr_we；225 次 c_we |

---

## 2. tb_game_fsm.v （game_fsm）

TB 自建 loader 模型：看到 load_start 脉冲后 busy=1，60 拍后 busy=0 并给
1 拍 done。DUT 实例名固定为 ``u_dut``，hold 用例用 ``force u_dut.hold_cnt``
跳过 37.5M 拍（模拟 1.5 s），不改变被测逻辑。

| # | 用例 | 激励 | 期望（desk-check 值） |
|---|------|------|------------------------|
| a | 复位默认 | do_reset，等 2 拍 | state=S_MENU(0)、lv_num=0、level_active=0、invalid_sel=1（sw=0 且无自建关）、edit_mode=0、load_busy=0 |
| b | 菜单显示 | sw=3；sw=8；sw=9；sw=3 | sw=3：level_active=1、lv_num=2、invalid_sel=0、custom_active=0；sw=8：lv_num=7；sw=9：level_active=0、invalid_sel=1，按 K1 不产生装载且仍 MENU |
| c | 菜单启动装载 | sw=3，按 K1，等 1 拍并观察 loader | 出现 load_start（load_busy=1）、load_lvl=2、load_src=0；loader 应答后 state=PLAY、lvl=2、src=0，core_rst 与 core_start 各 1 拍（计数≥1） |
| d | PLAY/PAUSE/MENU | PLAY 中 K2、K2、K5 | 依次 PAUSE(2)、PLAY(1)、MENU(0)，K5 后 edit_mode=0 |
| e | 死亡/重试 | PLAY 中 core_death 1 拍；DEATH 中 K1 | state=DEATH(4)；K1 重新装载后回 PLAY，lvl 不变=2 |
| f | 胜利 | PLAY 中 core_win 1 拍；WIN 中给 win_scroll_done 1 拍 | state=WIN(5)；win_scroll_done 后 holdwin=1 |
| g7a | WIN 自动进级 | holdwin 后 force hold_cnt=37_499_990 并释放，等 15 拍 | 计数越过 37.5M 后：lvl 自增 2→3、load_busy=1（自动重载）；再等 1000 拍 state=PLAY、lvl=3 |
| g7b | WIN 中 F5 退出 | WIN hold 中按 K5 → MENU；sw=4 重新开局(lvl=3)；再胜一次后 force 计数，等 15 拍 | K5→MENU；sw=4 的 F1 装载后 PLAY lvl=3；hold 触发后 lvl=3→4 并自动重载，1000 拍后 PLAY lvl=4 |
| h | 装载中 F5（ld_play=0 守卫） | PLAY 中 K6 重开装载；装载进行中按 K5；等 200 拍 | K6 后 load_busy=1 且 state 仍 PLAY；K5 后 state=MENU；装载完成（loader done→core_rst→Q_RST）后 state 仍 MENU、load_busy=0（Q_RST 的 ``if (ld_play) state<=PLAY`` 生效） |
| i | 编辑器保存→试玩 | MENU 按 K4；给 ed_ok 1 拍；等 200 拍；K5 回 MENU；sw=3 检查；sw=0 按 K1 | K4 后 EDIT(3)、edit_mode=1、level_active=0；ed_ok 后 PLAY、src=1、custom_saved=1、load_lvl=0、edit_mode=0；回 MENU 后 sw=0：lv_num=0、invalid_sel=0、custom_active=1；sw=3：lv_num=2、level_active=1、invalid_sel=0；sw=0 再按 K1 → PLAY src=1 |
| j | 复位清旋钮记忆 | 再 do_reset | custom_saved=0 |

---

## 3. tb_vga_ctrl.v （vga_ctrl）

TB 用 ``terr = tmap[rb]`` 的小地形模型（默认全 0），不接真表。rgb/hsyncb/vsyncb
是「用打拍前的 xcnt/ycnt 算值、上升沿寄存」的 1 拍流水；TB 在上升沿后 1 ns
采样，正好对应上一拍的 (px,py)。每个探针像素都按 (y,x) 升序访问，避免为了
一个像素等一整帧。

| # | 用例 | 激励 | 期望（desk-check 值） |
|---|------|------|------------------------|
| a1 | 行同步位置 | 整帧 420000 拍扫描，逐像素比对 | hsyncb 在每行 x=656..751 低（96 像素），周期 800 |
| a2 | 场同步位置 | 同上 | vsyncb 在 y=491..492 低（2 行=1600 像素），帧长 420000 |
| a3 | 同步脉冲计数 | 同上 | 每帧 525 个 hsyncb 下降沿、1 个 vsyncb 下降沿；低电平连续长度分别恰 96、1600 |
| b | 有源/消隐 rgb | 同上，逐像素检查 | x<640 且 y<480：r=0,g=1,b=1（terrain 0=天空）；其余区域 r=g=b=0 |
| c | 计数器回绕 | 同上 | 800 拍后 xcnt 回 0（ycnt 不变），525 行后 ycnt 回 0；帧尾恰为 (0,0)；逐拍 xcnt/ycnt 与 TB 参考完全一致 |
| d | 蛇头/尾朝向（头 (0,0) 朝左、尾 (1,0)） | state=1、len=2、snake_flat[7:0]=0x00 头、[15:8]=0x01 尾：head r180、tail r180 | (125,15) 尾透明角=青；(96,18) 头黑边=黑；(125,19) 尾绿=绿；(115,20) 头绿=绿；(99,31) 头眼=白 |
| d2 | 弯道与朝向 | len=3、{head(2,0), body(1,0), tail(1,1)}：head r0、bendA r0、tail r3 | (125,15) 弯透明角=青；(134,17) 黑边=黑；(134,18) 弯绿=绿；(156,18) 头绿=绿；(169,19) 头眼=白 |
| d3 | len=0 不画蛇 | len=0 | (115,20) 与 (95,15) 均为天空青 |
| e1 | EDIT 态 spawn 预览 | state=3、edit_mode=1、spawn_valid=1、spawn(5,5) | (245,165) 头透明角=青；(186,168) 身(3,5)绿；(216,168) 身(4,5)绿；(246,168) 头(5,5)绿；(259,169) 头眼=白 |
| e2 | spawn_valid=0 | 同上但 spawn_valid=0 | (246,168) 恢复天空青 |
| f | 地形精灵 | state=1、edit_mode=0；tmap[0x58]=1 土、[0x59]=4 石、[0x5A]=3 苹果、[0x5B]=2 出口、[0x5C]=0 空 | (365,165) 石透明角=青；(336,166)/(337,166) 地板黄；(379,167) 石黑描边；(379,168) 石白面；(406,170) 苹果红；(414,170) 苹果绿叶；(404,175) 苹果白高光；(438,166) 黑洞黑；(438,168) 黑洞白环；(456,166) 空=青 |
| g | 封面 | state=0、edit_mode=0 | (68,180) 左边距=青；(100,180) 标题「苹果蛇」白字；苹果环：(15,15) 红、(10,12) 白高光、(15,5) 黑柄；左下角蛇：(105,420)/(135,420)/(315,420) 绿、(320,413) 头眼白 |

---

## 4. Desk-check 结论与 RTL 疑点

按 RTL 逐行推演，以上全部期望值成立。发现两处「任务文字 vs RTL」不一致：

1. **[RTL-1，中] editor_ctrl：cx<2 放蛇头仍写地形 0。**
   E_APP 里 ``ed_we<=1``、``ed_waddr<=cur_addr`` 在 ``if (tool_r==5)`` 外层，
   只有 ``if (cx>=2)`` 才置 spawn；所以 cx<2 时任务文字说"不写"，RTL 却
   写一次 0（把该格刷成空气）。影响：编辑时在左两格按确认会静默擦掉地形。
   TB 按 RTL 实际行为断言，并在消息里标 [RTL]。

2. **[RTL-2，中] editor_ctrl：非法图 F4 仍写 225 次自建关并覆盖已存关。**
   E_SAVE 无条件 mem_we 写 0..224，之后才 ``st <= res_ok ? E_HDR : E_RES``；
   所以 res_ok=0 时自建关 RAM 已被新图覆盖，旧自建关实际被破坏（头寄存器
   保留旧值，形成「头与地形不匹配」）。任务文字要求 fail 时无 c_we。
   TB 按 RTL 实际行为断言 [RTL-2]，并检查头寄存器未被改写。

另：RTL 里 vga_ctrl 的 EDIT 态 spawn 只画蛇头 + 左侧 2 格身体（与任务描述
一致）；game_fsm 的 Q_RST 现在有 ``if (ld_play)`` 守卫（已按此写 h 用例）。

## 5. 未覆盖/建议

- 无仿真器，无法给出编译与波形证据；建议在 ModelSim-Altera 里先跑
  ``do run_tb_ui.do`` 看 3 个 RESULT 是否 PASS。
- vga_ctrl 的整帧扫描约 42 万拍（16.8 ms 仿真时间），ModelSim -c 一般几十秒；
  tb_game_fsm 的 hold 用例已用 force 跳过 37.5M 拍，仿真时间 < 1 ms。
- tb_game_fsm 的 force 路径依赖实例名 ``u_dut`` 与寄存器名 ``hold_cnt``，
  若改层次名需同步改 TB。

## 修订记录（RTL-1/RTL-2 修复后）

- editor_ctrl [RTL-1] 已修复：tool=5（蛇头）且 cx<2 时不再写地形（ed_we 不发）。
- editor_ctrl [RTL-2] 已修复：E_SAVE 仅在 res_ok=1 时写 custom_ram（225 拍照走但 c_we 全关），失败不再覆盖已保存的自建关。
- tb_editor_ctrl.v 对应断言已更新：c6 期望 edwe_cnt=0；c9a–c9d 期望 cwe_cnt=0 且 saved cell 不变。
- 复现：cd sim && vsim -c -do run_tb_ui.do
