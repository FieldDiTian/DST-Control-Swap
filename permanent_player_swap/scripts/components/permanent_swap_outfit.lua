-- Keep only the slots DST could not equip on a previous controller.
-- The survivor can then get them back on a later swap. These names are
-- never an ownership grant, and are not used to dress an unentitled player.
local Outfit = Class(function(self, inst)
    self.inst = inst
end)

local function empty(inst, slot, name)
    return not name or name == "" or (slot == "base" and name == inst.prefab.."_none")
end

function Outfit:Read()
    local wear = self.inst.components.skinner:GetClothing()
    for slot, name in pairs(self.missing or {}) do
        if empty(self.inst, slot, wear[slot]) then wear[slot] = name end
    end
    if not wear.base or wear.base == "" then wear.base = self.inst.prefab.."_none" end
    return wear
end

function Outfit:Remember(wear)
    local actual = self.inst.components.skinner:GetClothing()
    self.missing = nil
    for slot, name in pairs(wear) do
        if not empty(self.inst, slot, name) and empty(self.inst, slot, actual[slot]) then
            self.missing = self.missing or {}
            self.missing[slot] = name
        end
    end
end

function Outfit:OnSave()
    if self.missing then
        self:Remember(self:Read())
        return self.missing and deepcopy(self.missing)
    end
end

function Outfit:OnLoad(data)
    self.missing = deepcopy(data)
end

return Outfit
