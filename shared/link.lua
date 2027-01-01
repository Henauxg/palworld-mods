-- Lets a mod on two PCs talk to itself through two game functions that carry a text and do nothing with it here:
-- renaming a chest that doesn't exist, and showing a debug message.
local unreal = require("unreal")
local valid, unwrap = unreal.valid, unreal.unwrap

-- `mark` starts every text, so each mod only hears its own. Keep a mod's mark the same, so that its different versions
-- can still tell each other apart.
return function(mark)
    local L = {}

    function L.can_send(controller)
        local transmitter = controller.Transmitter
        return valid(transmitter) and valid(transmitter:GetMapObject())
    end

    function L.send_to_host(controller, text)
        controller.Transmitter:GetMapObject():RequestChangeCustomName_ToServer({ A = 0, B = 0, C = 0, D = 0 }, mark .. text)
    end

    function L.send_to_player(controller, text)
        controller.Transmitter:Debug_ReceiveLogTreasureBoxLocalPlayerAround_ToRequestPlayer(mark .. text)
    end

    -- Calls on_host(controller, text) for a text from a player, and on_player(controller, text) for one from the host.
    function L.watch(on_host, on_player)
        local function listen(path, transmitter_of, handler, wanted)
            RegisterHook(path, function(self, first, second)
                local ok, problem = pcall(function()
                    local text = unwrap(second or first):ToString()
                    if text:sub(1, #mark) ~= mark then return end
                    local controller = transmitter_of(unwrap(self)):GetOwner()
                    if valid(controller) and wanted(controller) then handler(controller, text:sub(#mark + 1)) end
                end)
                if not ok then unreal.log("could not read a message from the other PC: " .. tostring(problem)) end
            end)
        end
        listen("/Script/Pal.PalNetworkMapObjectComponent:RequestChangeCustomName_ToServer",
            function(component) return component:GetOwner() end, on_host, unreal.is_host)
        listen("/Script/Pal.PalNetworkTransmitter:Debug_ReceiveLogTreasureBoxLocalPlayerAround_ToRequestPlayer",
            function(transmitter) return transmitter end, on_player,
            function(controller) return controller:IsLocalPlayerController() end)
    end

    return L
end
