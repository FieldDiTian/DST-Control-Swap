-- A world's active selection belongs to the survivor. Account XP and lobby
-- presets belong to the person playing. Do not grant XP or replace the preset.
local Skills = {}
local TAG = "permanent_swap_skills"

local function selection(updater)
    local list = {}
    for name, active in pairs(updater:GetActivatedSkills() or {}) do
        if active then list[#list + 1] = name end
    end
    table.sort(list)
    return (#list > 0 and table.concat(list, ",") or "!") .. "|0"
end

function Skills.Record(player)
    local updater = player.components.skilltreeupdater
    return {
        skilltreeblob = selection(updater),
        skilltreeblobprefab = player.prefab,
        permanent_swap = true,
    }
end

local function protectPreset(player)
    if player ~= ThePlayer or not player:HasTag(TAG) then return end
    -- The stock handshake backs up nonempty presets only. An empty preset
    -- also needs protection, especially on repeated or same-character swaps.
    local tree = TheSkillTree
    local backup = tree.activatedskills_backup or deepcopy(tree.activatedskills)
    backup[player.prefab] = backup[player.prefab] or {}
    tree.activatedskills_backup = backup
    tree.activatedskills[player.prefab] = nil
end

function Skills.Install(self, player)
    player:ListenForEvent("playeractivated", protectPreset)
    local points = self.GetAvailableSkillPoints
    function self:GetAvailableSkillPoints()
        local value = points(self)
        return player:HasTag(TAG) and math.max(0, value) or value
    end
    if not TheWorld.ismastersim then return end
    local save, load, send = self.OnSave, self.OnLoad, self.SendFromSkillTreeBlob
    function self:OnSave()
        if not player:HasTag(TAG) then return save(self) end
        local data = Skills.Record(player)
        -- The sim serializes once before the client handshake finishes.
        if self.skilltreeblob then data.skilltreeblob = self.skilltreeblob end
        return data
    end
    function self:OnLoad(data)
        if data and data.permanent_swap and data.skilltreeblobprefab == player.prefab then
            player:AddTag(TAG)
        end
        return load(self, data)
    end
    function self:SendFromSkillTreeBlob(inst)
        if not player:HasTag(TAG) or not self.skilltreeblob or self.skilltreeblobprefab ~= player.prefab then
            return send(self, inst)
        end
        -- Redeem only the already equipped skills from this character's
        -- server save. The normal handshake still checks the names, graph
        -- and maximum point count and sends each skill to the client.
        local names = self.skilltree:DecodeSkillTreeData(self.skilltreeblob)
        local count, needed = 0, 0
        for _ in pairs(names or {}) do
            count = count + 1
            needed = needed + (TUNING.SKILL_THRESHOLDS[count] or 0)
        end
        local original = self.GetSkillXP
        local earned = original(self)
        if earned >= needed then return send(self, inst) end
        -- This floor is for validating this one saved selection only. Never
        -- write it to skillxp, award it to the account or use it for new skills.
        self.GetSkillXP = function() return needed end
        local ok, err = pcall(send, self, inst)
        self.GetSkillXP = original
        if not ok then error(err) end
    end
end

return Skills
