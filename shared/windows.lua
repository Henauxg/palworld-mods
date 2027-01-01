-- The game's windows that more than one mod adds something to.
-- `part` returns the piece of the window to add it to.
local function itself(window) return window end

return {
    chest = {
        class = "WBP_ItemChest_C",
        path = "/Game/Pal/Blueprint/UI/MapObject/ItemChest/WBP_ItemChest.WBP_ItemChest_C",
        part = function(window) return window.WBP_IngameMenu_Chest end,
    },
    inventory = {
        class = "WBP_InventoryEquipment_C",
        path = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/InventoryEquipment/WBP_InventoryEquipment.WBP_InventoryEquipment_C",
        part = itself,
    },
}
