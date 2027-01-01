return {
    -- Key names come from the UE4SS Key table.
    keys = {
        restock = "F4",
        deposit = "F6",
        refill = "F7",
        save_keep = "F8",
        check = "F9",
        list = "F10",
        request = "F5",
    },

    chat_prefix = "!",

    -- Tells the other players in one line who stored, took or saved what.
    announce = false,

    -- Buttons in the chest and inventory windows. x and y are measured from the centre of the screen.
    -- background is the darkness behind them, from 0 (see-through) to 1 (solid).
    buttons = { enabled = true, x = -956, y = -200, width = 136, background = 0.8 },

    -- The search field in the Palbox. x and y are measured from the centre of the screen.
    palbox = { enabled = true, x = -320, y = -498, width = 520, background = 0.95 },

    -- Text to put in a chest's custom name. Case does not matter.
    -- A chest with several tags counts as personal first, then input, then requester, then storage.
    storage_tag = "[S]",
    input_tag = "[IN]",
    requester_tag = "[R]",
    personal_tag = "[P]",     -- also needs the player's name, like "[P] Alex"

    -- true: deposit, refill and keep lists leave your gold alone. The gold buttons still move it.
    ignore_gold = true,

    -- Extra keep lists, next to the default one. Use letters, digits and spaces: the name becomes a file name.
    keep_lists = { "Exploring", "Boss fight", "Building" },

    -- How often the base stock is compared with the amounts to warn about.
    low_stock_seconds = 60,

    -- How often input chests are emptied and requester chests are filled.
    automation = true,
    automation_seconds = 10,

    -- Slots for newly built chests. Vanilla: 10, 24, 40, 54.
    bigger_chests = true,
    chest_slots = {
        ItemChest = 30,
        ItemChest_02 = 72,
        ItemChest_03 = 120,
        ItemChest_04 = 162,
    },
}
