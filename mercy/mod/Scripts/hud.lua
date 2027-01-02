-- A line of text on the screen while the player plays.
local unreal = require("unreal")
local W = require("widgets")

local H = {}

local ORDER = 5
local path, shown    -- of the widget on the screen, and { text, style } it shows

local function remove()
    local widget = path and StaticFindObject(path)
    if unreal.valid(widget) then widget:RemoveFromParent() end
    path, shown = nil, nil
end

local function build(controller, text, style, x, y)
    local instance = StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetGameInstance(controller)
    local widget = W.create(instance, "UserWidget", "hud")
    widget.WidgetTree = W.create(widget, "WidgetTree", "tree")
    local tree = widget.WidgetTree
    local canvas = W.create(tree, "CanvasPanel", "canvas")
    tree.RootWidget = canvas
    local back = W.create(tree, "Border", "back")
    back:SetBrushColor({ R = 0.01, G = 0.015, B = 0.02, A = 0.6 })
    back:SetPadding({ Left = 8, Top = 4, Right = 8, Bottom = 4 })
    back:SetContent(W.text(tree, text, 11, W.COLORS[style]))
    W.place(canvas, back, x, y, 0)
    widget:SetVisibility(W.NO_MOUSE)
    widget:AddToViewport(ORDER)
    path = W.path_of(widget)
end

-- Shows the text, or nothing without one. Call it often: the game drops the text when it loads a world.
function H.show(controller, text, style, x, y)
    if not text then return path and remove() end
    local widget = path and StaticFindObject(path)
    local same = shown and shown.text == text and shown.style == style
    if same and unreal.valid(widget) and widget:IsInViewport() then return end
    remove()
    build(controller, text, style, x, y)
    shown = { text = text, style = style }
end

return H
