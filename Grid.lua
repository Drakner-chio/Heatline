-- Heatline: the heat grid. Each map gets a grid of square cells about
-- CELL_YARDS wide; a cell counts how often you went through it. Only cells
-- you've been in are stored (a sparse table), so years of play stay small.
-- Pure Lua, no game calls: the tests drive it directly.
local _, ns = ...

local floor, ceil, max, min, sqrt = math.floor, math.ceil, math.max, math.min, math.sqrt

local G = {}
ns.Grid = G

G.CELL_YARDS = 8
G.MIN_CELLS = 32
G.MAX_CELLS = 1024

-- Columns and rows for a map of w x h yards
function G.Dims(w, h)
    local cols = min(G.MAX_CELLS, max(G.MIN_CELLS, ceil(w / G.CELL_YARDS)))
    local rows = min(G.MAX_CELLS, max(G.MIN_CELLS, ceil(h / G.CELL_YARDS)))
    return cols, rows
end

-- A fresh grid entry for a map
function G.New(w, h)
    local cols, rows = G.Dims(w, h)
    return { cols = cols, rows = rows, cells = {}, n = 0, yards = 0, seconds = 0 }
end

-- The grid of one way of travel on a map grid (same cells), made on first use
function G.ModeGrid(grid, mode)
    grid.byMode = grid.byMode or {}
    local g = grid.byMode[mode]
    if not g then
        g = { cols = grid.cols, rows = grid.rows, cells = {}, n = 0 }
        grid.byMode[mode] = g
    end
    return g
end

-- Cell index (0-based, row by row) of a map position 0-1
function G.Cell(grid, x, y)
    local c = floor(x * grid.cols)
    local r = floor(y * grid.rows)
    if c < 0 then c = 0 elseif c >= grid.cols then c = grid.cols - 1 end
    if r < 0 then r = 0 elseif r >= grid.rows then r = grid.rows - 1 end
    return r * grid.cols + c
end

-- Middle of a cell as a map position
function G.Center(grid, idx)
    local c = idx % grid.cols
    local r = (idx - c) / grid.cols
    return (c + 0.5) / grid.cols, (r + 0.5) / grid.rows
end

local function Bump(grid, idx)
    local v = grid.cells[idx]
    if v then
        grid.cells[idx] = v + 1
    else
        grid.cells[idx] = 1
        grid.n = grid.n + 1
    end
end

-- Count every cell the line from (x1, y1) to (x2, y2) goes through, once.
-- `last` is the cell counted just before (so a cell isn't counted twice in a
-- row while you walk through it); returns the last cell counted.
function G.Mark(grid, x1, y1, x2, y2, last)
    local dc = (x2 - x1) * grid.cols
    local dr = (y2 - y1) * grid.rows
    local steps = max(1, ceil(sqrt(dc * dc + dr * dr) * 2))
    for i = 0, steps do
        local t = i / steps
        local idx = G.Cell(grid, x1 + (x2 - x1) * t, y1 + (y2 - y1) * t)
        if idx ~= last then
            Bump(grid, idx)
            last = idx
        end
    end
    return last
end

-- Share of the map's cells visited (0-1)
function G.Explored(grid)
    if not grid or grid.cols * grid.rows == 0 then return 0 end
    return grid.n / (grid.cols * grid.rows)
end

-- Gathers heat into display bins. `sources` is a list of
-- { grid = <grid>, rect = { left, right, top, bottom } } (where that grid's map
-- lies on the map shown, 0-1; nil = the whole map). Each bin keeps the
-- highest count in it and sits at the middle of its cells. Bins are coarsened (halved) until there are at most
-- maxBins of them. Returns a list of { x, y, v } (0-1), the
-- columns used and the highest value.
function G.Bin(sources, binsX, binsY, maxBins)
    binsX, binsY = max(1, floor(binsX)), max(1, floor(binsY))
    while true do
        local bins, sumX, sumY, num, count, top = {}, {}, {}, {}, 0, 0
        for _, src in ipairs(sources) do
            local grid, rect = src.grid, src.rect
            local left, right, tp, bottom = 0, 1, 0, 1
            if rect then left, right, tp, bottom = rect[1], rect[2], rect[3], rect[4] end
            local sx, sy = right - left, bottom - tp
            local cols = grid.cols
            for idx, v in pairs(grid.cells) do
                local c = idx % cols
                local r = (idx - c) / cols
                local x = left + (c + 0.5) / cols * sx
                local y = tp + (r + 0.5) / grid.rows * sy
                if x >= 0 and x < 1 and y >= 0 and y < 1 then
                    local key = floor(y * binsY) * binsX + floor(x * binsX)
                    local old = bins[key]
                    if not old then
                        count = count + 1
                        bins[key], sumX[key], sumY[key], num[key] = v, x, y, 1
                    else
                        if v > old then bins[key] = v end
                        sumX[key], sumY[key], num[key] = sumX[key] + x, sumY[key] + y, num[key] + 1
                    end
                    if v > top then top = v end
                end
            end
        end
        if count <= maxBins or (binsX <= 1 and binsY <= 1) then
            -- each dot sits at the middle of the cells in it, not on the bin's
            -- grid, so lines stay smooth instead of turning into steps
            local out = {}
            for key, v in pairs(bins) do
                local n = num[key]
                out[#out + 1] = { sumX[key] / n, sumY[key] / n, v }
            end
            return out, binsX, top
        end
        binsX, binsY = max(1, floor(binsX / 2)), max(1, floor(binsY / 2))
    end
end

-- The value at fraction q (0-1) of the sorted values: the top of the colour
-- scale, so a few very hot cells (a mailbox you stand at) don't wash out the rest
function G.Percentile(bins, q)
    local vals = {}
    for i = 1, #bins do vals[i] = bins[i][3] end
    if #vals == 0 then return 0 end
    table.sort(vals)
    return vals[max(1, min(#vals, ceil(#vals * q)))]
end
