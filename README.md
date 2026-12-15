# 交换控制权 / Control Swap 0.2.0

[Steam 创意工坊 / Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3856511252) · [GitHub](https://github.com/FieldDiTian/DST-Control-Swap)

<img src="release/workshop-preview.jpg" width="360" alt="交换控制权 / Control Swap">

你在地表控制威尔逊，朋友在洞穴控制薇洛。双方确认后，你从薇洛所在的位置继续探索洞穴，朋友接手地表的威尔逊。威尔逊刚做好的灭火器，现在由朋友操控威尔逊来放。下线和重登都不会恢复原来的控制权。想交换回来，双方再确认一次。

You control Wilson on the surface. Your friend controls Willow in the caves. Once you both confirm, you continue exploring as Willow where she was standing. Your friend takes over Wilson and can place the Ice Flingomatic he prepared. Reconnecting keeps you in control of the same survivor. To switch back, both players must agree again.

## 安装与使用 / Setup and controls

在创意工坊订阅后，由房主启用模组。专服在地表和洞穴分别启用 `workshop-3856511252`。手动安装和工坊订阅请只启用一份。手动安装保留了早期版本的文件夹名称，已有存档的模组配置可以继续使用。

Subscribe on the Workshop and have the host enable the mod. On a dedicated server enable `workshop-3856511252` on both shards. Enable only one copy. The manual package keeps the original folder name for existing worlds.

1. 手动安装时，将整个 `permanent_player_swap` 文件夹放进主机和所有客户端的 `mods` 目录，版本保持一致。主机开启模组。专服在地表和洞穴的 `modoverrides.lua` 返回表里分别加入 `permanent_player_swap = { enabled = true },`。
2. 按住 **Tab**，在**对方**那一行的更多操作中选「交换控制权」并确认。也可输入 `/swapbody 2`，把 2 换成目标玩家当前的列表编号。若另一层的玩家没有显示，输入 **`/swaplist`**，在弹窗中选择对方，核对名字并确认。
3. 对方须在 30 秒内用同样的方式选中你并确认。用 `/swapcancel` 取消邀请或停止等待。每人同时只能参与一组邀请，发起邀请有 3 秒冷却。四人局里 A、B 和 C、D 可以分别交换控制权。完成后 A 也可以再邀请 C。
4. 双方都要存活、技能加载完毕、站在陆地上且动作已结束。先下船、下坐骑、解除变身，放下重物和鼠标上的物品。手里装备的工具可以保留。接手者需拥有目标角色。跨层交换还要求放下不可跨洞穴携带的物品，包含背包里的物品。下线会掉落全部物品的模式不支持跨层交换。

1. For manual installs, place the same `permanent_player_swap` folder under `mods` on the host and all clients. Enable it on the host. On dedicated servers add `permanent_player_swap = { enabled = true },` to the returned table in both shards’ `modoverrides.lua`.
2. Hold **Tab**, open More Actions on **the other player's row**, choose Swap control and confirm. Alternatively use `/swapbody 2` with their current list number. If they are missing from Tab, type **`/swaplist`** and select them from the other shard. Verify the name before confirming.
3. They must select you and confirm within 30 seconds. Use `/swapcancel` to cancel an invitation or stop waiting. Each player can have one outstanding request. Sending has a three-second cooldown. A and B can swap control while C and D do the same. A can later invite C.
4. Wait for skills to load. Be alive, idle, on land, unmounted and untransformed. Put down heavy loads and cursor items. Equipped tools can stay in hand. Each player must own any restricted survivor they receive. Cross-shard swaps check for irreplaceable items, including inside backpacks, and reject modes that drop all items on despawn.

## 什么跟着角色走 / What follows the survivor

- 位置、角色数值、随身物品、装备、背包内容、已学配方、未放置建筑和已投入的技能跟着角色走。威尔逊做好的灭火器只能由接手威尔逊的玩家放下，薇洛不会因此学会该配方。
- 保留角色皮肤、上衣、手套、裤子和鞋子。两人使用同一种角色时也按各自的穿搭交换。游戏会逐件核验接手账号的权限。未通过的部件暂时显示原版外观，原搭配仍随角色保存，之后换给有权限的玩家可以恢复。用衣柜主动换过的部位以新搭配为准。
- 账号、权限、已探索地图、皮肤所有权、账号技能经验和选角预设留给原玩家。新技能仍按原版经验规则解锁。

- Position, stats, carried items, equipment, backpack contents, learned recipes, buffered buildings and active skills follow the survivor. Only Wilson can place Wilson’s prebuilt Ice Flingomatic. Willow does not learn its recipe.
- Each individual survivor keeps their base skin, body, hands, legs and feet, even in a same-character swap. DST checks ownership per slot. Unavailable pieces display the normal fallback. The saved outfit can be restored on a later swap to an eligible controller. Wardrobe edits supersede the corresponding slots.
- Account identity, permissions, explored maps, cosmetic ownership, profile XP and lobby presets remain personal. New skills still require normal progression.

## 跨洞穴和掉线 / Cross-shard recovery

跨层时双方各有一次游戏自带的加载画面。出发点保留带装备的角色外观，播放暗影特效。临时外观无法交互、没有物品栏、不写入存档，返回后移除，长时间掉线时自动清理。中转角色隐藏，正常进出洞穴仍使用原版表现。

游戏通过原版迁移保存角色。模组只传邀请和位置等信息。双方在同一个分片上交换控制权，两具新角色都到齐才转移物品。等待期间遇袭、对方离开或超时会取消。交换前断线，双方仍控制原角色。交换后断线，重登时继续控制接手的角色。重连后如需返回，存档中的返程标记只引导角色返回，不会重做交换。原世界暂时离线时，等它恢复后再重登。

Each player sees one native loading screen. A stationary, equipped likeness remains at the departure point with the shadow effect. It has no inventory, interaction or save record and disappears on return or timeout. The transit actor stays hidden. Normal cave entrances retain their original effects.

DST migrates the survivor through its own save path. Mod messages carry invitation and location data. Both replacements must be present on one server before inventory moves. An attack on the waiting player, a departure or a timeout can cancel the request. A disconnect before commit keeps the original roles. After commit it preserves the new roles. The return marker can complete a trip on reconnect but cannot repeat a swap. If the home shard goes offline, reconnect after it recovers.

## 验证范围 / Test scope

本机离线专服测试使用一个真实客户端和脚本驱动的原版角色。尚未验证两个独立 Steam 账号同服、在线皮肤库存、所有角色的专属随从、其他模组的自定义存档字段或服务器在写盘中断电。正式使用前建议保留世界备份。

Local offline tests use one real client and scripted DST peers per cluster. Two independent Steam accounts on one server, live cosmetic entitlements, all survivor-specific companions, other mods’ custom saves and power loss during disk writes remain unverified. Keep a world backup before first use.

[测试说明 / Running the tests](playtest/player_swap/README.md)
