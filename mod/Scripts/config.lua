return {
    -- How many recently used travel points the list shows.
    recent_points = 10,

    -- Where the list shows. x and y are measured from the centre of the screen.
    map = { enabled = true, x = 808, y = -380, width = 146 },
    inventory = { enabled = false, x = 824, y = -380, width = 132 },

    -- Height of the recent points before they scroll.
    recent_height = 330,

    -- Darkness behind the list, from 0 (see-through) to 1 (solid).
    background = 0.8,

    -- Writes bases, travel points and travel requests to UE4SS.log.
    debug = true,
}
