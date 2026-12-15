-- Lives on the travelling SURVIVOR. No item records or account credentials.
-- SetPersistData carries this component into the new owner on a handoff.
local Route = Class(function(self, inst)
    self.inst = inst
end)

function Route:OnSave()
    return self.trip and deepcopy(self.trip) or nil
end

function Route:OnLoad(data)
    if data and data.home and data.key and data.x and data.z then
        self.trip = deepcopy(data)
    end
end

return Route
