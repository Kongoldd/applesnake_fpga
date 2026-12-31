# 存储类 Testbench 检查清单

对应 `sim/tb_terrain_ram.v`、`sim/tb_level_loader.v`、`sim/tb_custom_ram.v`。
所有用例都是自检式（TB 内 PASS/FAIL 计数），无需人眼比对波形。

## tb_terrain_ram.v（地形 RAM）

| 用例 | 激励 | 期望 |
|---|---|---|
| c0 | 上电，什么都不做 | 三个读口（qa/qb/qc）读出来都是 0 |
| c1 | 写 mem[100]=5 | 写周期内读 100 仍是旧值；写边沿过后 qa=5；qb/qc 不受影响 |
| c2 | 写 0、224、238 | 分别读回 1、2、3（首格、末行首格、最后一个有效格） |
| c3 | 三个读口读三个不同地址 | 三路互不干扰，同时正确 |
| c4 | 同一周期写 10=6 且读 10、读 20 | 读 10 看到旧值，读 20 正常；写边沿后读 10=6 |
| c5 | we=0 时给合法地址/数据 | 不写入，内容不变 |

注：addr = {y[3:0], x[3:0]}，x=15 的地址是填充位；有效格地址 0..238。

## tb_level_loader.v（关卡装载）

| 用例 | 激励 | 期望 |
|---|---|---|
| c1 | src=0、level=1（内置第 2 关，ROM 16..31） | 225 格全部等于 level_rom 的对应行值；header 等于 ROM 行 15 的 {len,hx,hy,off} |
| c2 | src=0、level=0（内置第 1 关，ROM 0..15） | 同上，对照第 1 关黄金表 |
| c3 | src=1：先把自建关写进 custom_ram，再装载 | 225 格逐格等于自建关内容；header 等于 c_hdr_* 输入 |
| c4 | 连续三次装载 | 每次恰好 1 个 done_pulse，脉宽 1 周期；busy 在开始时置 1、结束时清 0 |

## tb_custom_ram.v（自建关存储）

| 用例 | 激励 | 期望 |
|---|---|---|
| c0 | 上电 | mem[0..255] 全 0；out_hdr = len=1/hx=0/hy=0/off=0（initial 初值） |
| c1 | 写 0、100、224、238、255 再异步读 | 全部读回写入值 |
| c2 | 同一周期写 waddr 且读 waddr | 读口看到旧值，写边沿后看到新值 |
| c3 | hdr_we 写 header | 写入后 out_hdr 更新；hdr_we=0 时保持；不影响 cell 区 |
| c4 | 写 header 再快照 mem | cell 区一个字节都没变 |
| c4b | 同周期 cell 写 + header 写 | 两者都生效 |
| c5 | we=0 | 不写入 |

## 运行方法

```
cd sim
vsim -c -do run_tb_storage.do
```

三个 TB 的 log 末尾应分别是 `PASS <n> / FAIL 0`。
