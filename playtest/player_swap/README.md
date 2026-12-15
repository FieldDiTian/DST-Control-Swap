# 交换控制权测试 / Control Swap tests

从仓库根目录运行。Run from the repository root.

```sh
"$HOME/.local/bin/lua5.1" playtest/player_swap/consent.lua
python3 -u playtest/player_swap/local.py
python3 -u playtest/player_swap/same_account.py
python3 -u playtest/player_swap/split.py
python3 -u playtest/player_swap/popup.py
python3 -u playtest/player_swap/cross.py
python3 -u playtest/player_swap/interruption.py
```

第一条是 24 项 Lua 检查，包括四人局全部 6 种两人组合、两组交错完成和超时恢复。其余测试需要 macOS 版 DST 和已运行的 Steam，每条命令创建独立的离线世界、地表与洞穴专服和临时客户端配置。测试脚本不随模组分发。

The first command runs 24 Lua checks with simulated time and callbacks. These include all six pairings of four players, two interleaved swaps and timeout recovery. The other commands require Steam running and DST installed on macOS. Each uses fresh offline clusters, dedicated Master and Caves, and temporary client profiles. Fixtures are excluded from the distributable.

## 单世界基础测试 / Single-world checks — local.py

- 客户端调用原版 `BufferBuild` 消耗灭火器材料，检查威尔逊的图纸和待放建筑。薇洛预制箱子，手拿镐，点亮控火技能。
- 确认框发出真实 RPC，脚本扮演的对方确认。核对位置、生命值、物品实体、背包、手持装备、配方、技能、账号经验和双方脚下特效。
- 反向交换，威尔逊放下唯一的灭火器。再次交换后，脚本玩家离开，真实客户端穿过原版洞口往返，退出重连，再重启两个分片读档。

The client buffers an Ice Flingomatic with real ingredients and uses the confirmation dialog and mod RPC. The test checks positions, stats, live item identities, hand and head equipment, backpack, recipe visibility, active skill, XP and effects. After trading back, Wilson places the single machine. After another exchange the peer leaves. The remaining client travels through both portals, reconnects, then rejoins after a two-shard restart.

## 同账号双开 / Same-account probe — same_account.py

两个本机客户端分别使用独立配置连接同一台离线专服。服务端识别为同一账号时会断开两条连接，日志显示 `ID_DST_LOGGED_IN_SOMEWHERE_ELSE`。

Two local clients with separate profiles connect to the same offline server. On this Mac the server identified both as the same user and closed both connections.

## 分开下线与多人测试 / Split parties — split.py

- 同时运行两份真实客户端和两套地表、洞穴专服。两个世界互不通讯。世界一由真实 A 操作，世界二由真实 B 操作，其他人是脚本驱动的原版角色。
- 先在地表发起 A↔B、C↔D 两组邀请，验证 D 无法抢走 B。世界一还会让 A 和 C 再互换两次，逐人核对装备、背包、物品实体、生命和预制建筑。日志中的 `BADC` 表示 A 控制原 B 的角色、B 控制原 A 的角色，C 和 D 同理。
- 世界一的 A 下洞，B 留在地表。B 发出跨层邀请，A 取消后检查两边都解锁且角色未变。地表 B 先退出再恢复，洞穴 A 随后退出再恢复。第二轮双方同时离线，先恢复洞穴 A，再恢复地表 B。
- 世界一的脚本 B 通过原版 `SerializeUserSession` 保存并移除，通过 `RestoreSnapshotUserSession` 从磁盘恢复。世界二在地表重复真实 B 的客户端退出与重连。真实客户端都从地表入口登录，重连时不允许重新选角。
- 最后在洞穴里由 A 与新加入的脚本 E 交换控制权并换回，检查地表 B 不受影响。

Each world has one native client and scripted stock survivors with simulated connections and replacement callbacks. World A covers a cave client and a surface peer saved to disk and restored by DST. World B independently covers the surface client's connection and save path. The script tests both rejoin orders, checks inventory, skills and crafting after reconnect, and exercises a second swap underground. Every real client reconnects through Master without choosing a fresh survivor.

这组测试没有覆盖不同账号在同一服务器上的实际网络交互，也没有通过 Tab 菜单选中真实的另一人。检查记录见 `evidence/permanent-player-swap/`。

Two independent accounts in one cluster, including both players selecting each other in Tab and receiving simultaneous network updates, remain unverified. See `evidence/permanent-player-swap/` for filtered results.

## 查看玩家时交换控制权 / View Player during a swap — popup.py

真实客户端先发邀请，再打开 Tab 名单，通过本人那行的「查看玩家」进入薇洛技能树。此时脚本玩家在服务端确认交换。测试检查旧窗口是否销毁、镜头偏移是否移除、威尔逊是否获得操作权，并再次打开和关闭新角色的技能树。同一局还覆盖人物资料页、Tab 名单和威尔逊技能树。修复前后的日志在 `evidence/permanent-player-swap/popup.log`。

The real client sends an invitation and opens Willow’s skill tree using the View Player button on its own row. A scripted peer then accepts on the server. Assertions check that the old screens and camera offset are gone, the controller and HUD are active, and the new survivor's skill tree can open and close. The same session covers the avatar tab, the player list and Wilson's skill tree.

## 跨层和掉线 / Cross-shard swaps and disconnects

`cross.py` 用一个真实客户端和一对本机专服。脚本玩家 B 没有网络连接，测试程序只代为转送 B 在游戏内生成的存档和触发换角回调。客户端 A 通过 `/swaplist` 选择对方并使用原版跨层连接。双方轮流在两层发起交换。每轮核对角色归属、坐标、显隐、装备、背包、技能、配方、待放建筑和五个外观栏位，并扫描两个世界检查标记宝石有没有多出一份。旁观测试比较原角色和替身手持物、帽子、背包的图像，检查替身没有物品栏。另测背包内的禁止跨层物品能否阻止出发。

`interruption.py` 先让脚本角色同帧抵达和退出，核实离场写盘后人物实体已移除。接着测四种掉线情况。受邀者在对方到达前离线、第二次角色替换没有回调、真实客户端在交换控制权前断开、真实客户端在交换控制权后返程前断开。重连时通过地表入口进入，核对两边的角色和物品，并检查交换控制权没有重复执行。

`cross.py` runs four exchanges across an offline Master and Caves. Client A uses the actual list, confirmation and native migration. The runner proxies the stock save and replacement callback for peer B, which has no socket. Checks include ownership, positions, visibility, equipment, packs, skills, recipes, buffers, outfit records and marker stacks across both worlds. An observer checks the stand-in and its equipment. A nested irreplaceable item must block departure.

`interruption.py` first checks that a same-frame arrival and logout writes a readable save and removes the actor. It then covers a peer leaving before arrival, a lost second replacement callback, and a real client closing immediately before and after commit. Reconnecting through Master must recover both inventories without replaying the swap.

## 外观 / Outfits

将本机 DST 的 `scripts.zip` 解压到临时目录，把包含 `class.lua` 的目录作为参数传入。Extract the installed game's `scripts.zip` into a temporary folder and pass the directory containing `class.lua`.

```sh
"$HOME/.local/bin/lua5.1" playtest/player_swap/outfit.lua /path/to/scripts
```

独立 Lua 测试调用原版 `Skinner:OnLoad`，模拟库存授权、渲染输出和替换请求，验证授权完整、部分授权、无授权和失败回退后的穿搭。离线专服用未授权搭配记录验证跨层和重登，无法核实在线账号的实际皮肤显示。

The standalone test runs the installed game's `Skinner:OnLoad` with simulated entitlement responses, animation output and spawn dispatch. It checks full, partial and missing ownership plus rollback and reload. The offline server tests track unavailable outfit slots through migration and reconnects. Live account cosmetics remain unverified.
