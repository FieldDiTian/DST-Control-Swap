local UI = {}
local rpc = "permanent_player_swap"

-- Some player lists show only local connections. Ask the other shard for
-- its own live players, then use the same confirmation and authenticated RPC.
local function installList(env, swap, zh)
    local json = require("json")
    local function send(world,...)
        env.SendModRPCToShard(env.GetShardModRPC(rpc,"list"),world,...)
    end
    env.AddUserCommand("swaplist", {
        prettyname = zh and "跨洞穴交换控制权" or "Swap control across shards",
        permission = COMMAND_PERMISSION.USER, slash = true, params = {},
        serverfn = function(_, p)
            if not p or not p.userid or p._swaplist then return end
            p._swaplist = {}
            p:DoTaskInTime(4, function() p._swaplist = nil end)
            for id, info in pairs(Shard_GetConnectedShards()) do
                if info.ready then
                    p._swaplist[tostring(id)] = true
                    send(tostring(id),p.userid)
                end
            end
            if not next(p._swaplist) then
                swap.Notice(p.userid,"没有已连接的其他世界。","No other shard is connected.")
            end
        end,
    })
    env.AddShardModRPCHandler(rpc,"list", function(sender,id,reply)
        sender = tostring(sender)
        if not reply then
            local players = {}
            for _, p in ipairs(AllPlayers) do
                if p.userid and p.userid~="" and p.userid~=id and swap.Find(p.userid)==p then
                    local client = TheNet:GetClientTableForUser(p.userid)
                    table.insert(players, {userid=p.userid, name=client and client.name or p:GetDisplayName()})
                end
            end
            send(sender,id,json.encode(players))
        else
            local p = swap.Find(id)
            if not p or not p._swaplist or not p._swaplist[sender] then return end
            p._swaplist[sender] = nil
            env.SendModRPCToClient(env.GetClientModRPC(rpc,"list"),id,reply)
        end
    end)
    env.AddClientModRPCHandler(rpc,"list", function(reply)
        local items = {}
        for _, entry in ipairs(json.decode(reply)) do
            local target = entry
            table.insert(items, {text=target.name, onclick=function()
                TheFrontEnd:PopScreen()
                UI.Confirm(target)
            end})
        end
        if #items == 0 then
            if ChatHistory then ChatHistory:SendCommandResponse(zh and "另一层没有在线玩家。" or "No players on the other shard.") end
            return
        end
        TheFrontEnd:PushScreen(require("screens/redux/textlistpopup")(items,
            zh and "跨洞穴交换控制权" or "Swap control across shards",
            zh and "选择另一层的玩家，双方确认后交换控制权。" or "Choose a player on the other shard. Both players must confirm."))
    end)
end

-- Tab and View Player are independent front-end screens. Removing the
-- outgoing HUD alone leaves its skill tree and camera offset on the stack.
local function closeOutgoingScreens(player)
    local hud = player.HUD
    if not hud or not player.isseamlessswapsource then return end
    local status = hud.playerstatusscreen
    if status then
        status:CloseUserCommandPickerScreen()
        if status.shown then status:Close() end
    end
    hud:ClosePlayerInfoScreen()
end

function UI.Install(env, swap)
    if not TheNet:IsDedicated() then
        env.AddPlayerPostInit(function(player)
            player:ListenForEvent("playerdeactivated", closeOutgoingScreens)
        end)
    end
    local zh = require("languages/loc").GetLocaleCode():sub(1, 2) == "zh"
    env.AddClientModRPCHandler(rpc, "notice", function(cn, en)
        if ChatHistory then ChatHistory:SendCommandResponse(zh and cn or en) end
    end)
    swap.Notice = function(id, cn, en)
        env.SendModRPCToClient(env.GetClientModRPC(rpc, "notice"), id, cn, en)
    end

    -- Resolve the selected player on the client once. Server authority comes from
    -- the RPC sender, never a caller ID or a character supplied by the client.
    env.AddModRPCHandler(rpc, "request", swap.Request)
    installList(env, swap, zh)
    local description = zh and "你将接手对方的角色，对方接手你的。角色留在原地，装备和技能不变。重登后仍然有效。"
        or "You will control each other’s survivors. Both stay in place with their gear and skills. This persists after logout."
    function UI.Confirm(target)
        -- A numeric player-list index can change while this dialog is open.
        local id = target.userid
        local title = zh and "与 "..target.name.." 交换控制权？" or "Swap control with "..target.name.."?"
        local popup = require("screens/redux/popupdialog")
        TheFrontEnd:PushScreen(popup(title, description, {
            {text = zh and "确认交换" or "Confirm", cb = function()
                TheFrontEnd:PopScreen()
                env.SendModRPCToServer(env.GetModRPC(rpc, "request"), id)
            end},
            {text = zh and "取消" or "Cancel", cb = function() TheFrontEnd:PopScreen() end},
        }, nil, "big"))
    end
    env.AddUserCommand("swapbody", {
        prettyname = zh and "交换控制权" or "Swap control",
        desc = description, permission = COMMAND_PERMISSION.USER,
        slash = true, usermenu = true, cantargetadmin = true, cantargetself = false,
        params = {"user"},
        localfn = function(params)
            local target = UserToClient(params.user)
            if target then UI.Confirm(target) end
        end,
    })
    env.AddUserCommand("swapcancel", {
        prettyname = zh and "取消交换控制权邀请" or "Cancel swap invitation",
        permission = COMMAND_PERMISSION.USER, slash = true, params = {},
        serverfn = function(_, player) swap.Cancel(player) end,
    })
end

-- Adapted from wicker_control_swap.lua. The stock client leaves gear listeners
-- and sometimes a first-frame task alive after removing the old HUD.
local function fromHearing(fn)
    local info = type(fn) == "function" and debug and debug.getinfo and debug.getinfo(fn, "S")
    return info and info.source and info.source:find("playerhearing", 1, true) ~= nil
end
function UI.GuardHearing(self, inst)
    local remove = self.OnRemoveFromEntity
    function self:OnRemoveFromEntity()
        for _, event in ipairs({"equip", "unequip", "inventoryclosed"}) do
            local listeners = inst.event_listeners
            local fns = listeners and listeners[event] and listeners[event][inst]
            if fns then
                for i = #fns, 1, -1 do
                    if fromHearing(fns[i]) then inst:RemoveEventCallback(event, fns[i]) end
                end
            end
        end
        for task in pairs(inst.pendingtasks or {}) do
            if fromHearing(task.fn) then task:Cancel() end
        end
        if remove then return remove(self) end
    end
end
return UI
