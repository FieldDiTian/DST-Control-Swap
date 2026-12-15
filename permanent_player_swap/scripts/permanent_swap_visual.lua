local Visual = {}
local echoes = {}
local tag = "permanent_swap_transit"

local function dress(echo, player)
    echo.Transform:SetPosition(player.Transform:GetWorldPosition())
    echo.Transform:SetRotation(player.Transform:GetRotation())
    echo.Transform:SetScale(player.Transform:GetScale())
    local anim = echo.AnimState
    anim:SetBank(player.AnimState:GetBankHash())
    anim:SetBuild(player.AnimState:GetBuild())
    echo.components.skinner:CopySkinsFromPlayer(player)
    for _, symbol in ipairs({"swap_object","swap_hat","swap_body","swap_body_tall",
        "swap_body_back","swap_back","beard","headbase_hat","backpack"}) do
        local build, name = player.AnimState:GetSymbolOverride(symbol)
        if build then
            if player.AnimState:IsSkinBuild(build) then
                anim:OverrideSkinSymbol(symbol,build,name)
            else
                anim:OverrideSymbol(symbol,build,name)
            end
        end
    end
    local inv = player.components.inventory
    if inv:GetEquippedItem(EQUIPSLOTS.HANDS) then
        anim:Show("ARM_carry")
        anim:Hide("ARM_normal")
    end
    if inv:GetEquippedItem(EQUIPSLOTS.HEAD) then
        anim:Show("HAT")
        anim:Show("HAIR_HAT")
        anim:Hide("HAIR_NOHAT")
        anim:Hide("HAIR")
        anim:Hide("HEAD")
        anim:Show("HEAD_HAT")
        anim:Show("HEAD_HAT_NOHELM")
    end
end

function Visual.LeaveEcho(p, trip)
    local echo = SpawnPrefab("permanent_swap_echo")
    if not echo then return end
    local ok, err = pcall(dress, echo, p)
    if not ok then
        echo:Remove()
        print("[PermanentSwap] appearance unavailable", err)
        return
    end
    echoes[trip.key] = echo
    echo:ListenForEvent("onremove",function() echoes[trip.key]=nil end)
end

function Visual.Hide(p)
    if not p._swapshow then
        p._swapshow = p.Show
        -- The stock spawn tween calls Show six frames after a migration.
        p.Show = function() end
    end
    p:AddTag(tag)
    p:Hide()
    p.DynamicShadow:Enable(false)
    p.MiniMapEntity:SetEnabled(false)
end

function Visual.Reveal(p)
    if p._swapshow then
        p.Show, p._swapshow = p._swapshow, nil
        p:RemoveTag(tag)
        p.DynamicShadow:Enable(true)
        p.MiniMapEntity:SetEnabled(true)
    end
    p.AnimState:SetMultColour(1,1,1,1)
    p:Show()
end

function Visual.Home(p, trip)
    local echo = echoes[trip.key]
    if echo and echo:IsValid() then echo:Remove() end
    Visual.Reveal(p)
end

-- Stock departure and arrival each create a network proxy for a portal puff
-- and sound. Retire just those proxies before replication, leaving normal
-- portals and spawns untouched. The original migration code still runs.
local scope
local function quiet(fn,...)
    local outer, proxies = scope, {}
    scope = proxies
    local ok, err = pcall(fn,...)
    scope = outer
    for _,fx in ipairs(proxies) do if fx:IsValid() then fx:Remove() end end
    if not ok then error(err) end
end

function Visual.Depart(p, world, x, z)
    Visual.Hide(p)
    quiet(TheWorld.PushEvent,TheWorld,"ms_playerdespawnandmigrate",
        {player=p,worldid=world,x=x,y=0,z=z})
end

-- SpawnAtLocation schedules Show and a colour tween six frames later.
-- If the client quits first, that tween would overwrite PlayerRemove, the
-- logout tween's callback which saves the session and removes the actor.
-- Guard only the delayed work scheduled during this routed spawn.
local function spawnRouted(spawn, spawner, world, p, ...)
    local schedule, previous = p.DoStaticTaskInTime, rawget(p, "DoStaticTaskInTime")
    function p:DoStaticTaskInTime(delay, fn, ...)
        if delay ~= 6 * FRAMES then return schedule(self, delay, fn, ...) end
        return schedule(self, delay, function(player, ...)
            if player._despawning then
                print("[PermanentSwap] skipped arrival tween during logout")
                return
            end
            return fn(player, ...)
        end, ...)
    end
    local ok, err = pcall(quiet, spawn, spawner, world, p, ...)
    p.DoStaticTaskInTime = previous
    if not ok then error(err) end
end

function Visual.Install(env)
    env.AddPrefabPostInit("spawn_fx_medium_static", function(fx)
        if scope then table.insert(scope,fx) end
    end)
    env.AddComponentPostInit("playerspawner",function(spawner)
        local spawn = spawner.SpawnAtLocation
        function spawner:SpawnAtLocation(world,p,...)
            local route = p.components.permanent_swap_route
            local trip = route and route.trip
            if not trip then return spawn(self,world,p,...) end
            local migration = p.migration
            spawnRouted(spawn,self,world,p,...)
            if trip.home~=tostring(TheShard:GetShardId()) then
                Visual.Hide(p)
                if migration and migration.dest_x and migration.dest_z
                    and world.Map:IsPassableAtPoint(migration.dest_x,0,migration.dest_z) then
                    p.Physics:Teleport(migration.dest_x,0,migration.dest_z)
                end
            end
        end
    end)
    if TheNet:IsDedicated() then return end
    env.AddPlayerPostInit(function(p)
        p:ListenForEvent("playeractivated",function()
            if p~=ThePlayer or not p.HUD or not p:HasTag(tag) then return end
            -- The local intermediate HUD would briefly show the wrong gear.
            local controls = p.HUD.controls
            controls:Hide()
            local task
            task = p:DoPeriodicTask(.1,function()
                if p~=ThePlayer or not p.HUD then
                    task:Cancel()
                elseif not p:HasTag(tag) then
                    task:Cancel()
                    controls:Show()
                end
            end)
        end)
    end)
end

return Visual
