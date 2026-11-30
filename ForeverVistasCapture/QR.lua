local _, addon = ...

local ALNUM = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:"
local ALNUM_MAP = {}
for i = 1, #ALNUM do
    ALNUM_MAP[ALNUM:sub(i, i)] = i - 1
end

-- Pure-Lua bitwise XOR for Lua 5.1 (WoW) and Lua 5.3/5.4 test runners.
local function bxor(a, b)
    local res, bitVal = 0, 1
    while a > 0 or b > 0 do
        local ra, rb = a % 2, b % 2
        if ra ~= rb then res = res + bitVal end
        a = (a - ra) / 2
        b = (b - rb) / 2
        bitVal = bitVal * 2
    end
    return res
end

-- GF(256) tables with primitive polynomial 0x11D.
local GF_EXP, GF_LOG = {}, {}
do
    local x = 1
    for i = 0, 254 do
        GF_EXP[i] = x
        GF_LOG[x] = i
        x = x * 2
        if x >= 256 then x = bxor(x, 0x11D) end
    end
    for i = 255, 511 do
        GF_EXP[i] = GF_EXP[i - 255]
    end
end

local function gfMul(a, b)
    if a == 0 or b == 0 then return 0 end
    return GF_EXP[GF_LOG[a] + GF_LOG[b]]
end

local rsPolyCache = {}
local function rsGenerator(ecCount)
    if rsPolyCache[ecCount] then return rsPolyCache[ecCount] end
    local poly = {1}
    for i = 0, ecCount - 1 do
        local nextPoly = {}
        for j = 1, #poly + 1 do nextPoly[j] = 0 end
        local factor = GF_EXP[i]
        for j = 1, #poly do
            nextPoly[j] = bxor(nextPoly[j], poly[j])
            nextPoly[j + 1] = bxor(nextPoly[j + 1], gfMul(poly[j], factor))
        end
        poly = nextPoly
    end
    rsPolyCache[ecCount] = poly
    return poly
end

local function rsCompute(data, ecCount)
    local gen = rsGenerator(ecCount)
    local rem = {}
    for i = 1, ecCount do rem[i] = 0 end
    for i = 1, #data do
        local factor = bxor(data[i], rem[1])
        for j = 1, ecCount - 1 do
            rem[j] = rem[j + 1]
        end
        rem[ecCount] = 0
        if factor ~= 0 then
            for j = 1, ecCount do
                rem[j] = bxor(rem[j], gfMul(gen[j + 1], factor))
            end
        end
    end
    return rem
end

-- QR Versions 1-6, Error Correction Level M (15% recovery).
local VERSIONS = {
    {version = 1, size = 21, dataBytes = 16,  ecPerBlock = 10, blocks = 1, align = {}},
    {version = 2, size = 25, dataBytes = 28,  ecPerBlock = 16, blocks = 1, align = {6, 18}},
    {version = 3, size = 29, dataBytes = 44,  ecPerBlock = 26, blocks = 1, align = {6, 22}},
    {version = 4, size = 33, dataBytes = 64,  ecPerBlock = 18, blocks = 2, align = {6, 26}},
    {version = 5, size = 37, dataBytes = 86,  ecPerBlock = 24, blocks = 2, align = {6, 30}},
    {version = 6, size = 41, dataBytes = 108, ecPerBlock = 16, blocks = 4, align = {6, 34}},
}

local function isAlphanumeric(text)
    for i = 1, #text do
        if not ALNUM_MAP[text:sub(i, i)] then return false end
    end
    return true
end

local function appendBits(bits, value, count)
    for i = count - 1, 0, -1 do
        local p = 2 ^ i
        local bit = math.floor(value / p) % 2
        bits[#bits + 1] = bit
    end
end

local function encodePayloadBits(text, alnum)
    local bits = {}
    if alnum then
        appendBits(bits, 2, 4) -- Alphanumeric mode
        appendBits(bits, #text, 9)
        local i = 1
        while i <= #text do
            if i + 1 <= #text then
                local v = ALNUM_MAP[text:sub(i, i)] * 45 + ALNUM_MAP[text:sub(i + 1, i + 1)]
                appendBits(bits, v, 11)
                i = i + 2
            else
                appendBits(bits, ALNUM_MAP[text:sub(i, i)], 6)
                i = i + 1
            end
        end
    else
        appendBits(bits, 4, 4) -- Byte mode
        appendBits(bits, #text, 8)
        for i = 1, #text do
            appendBits(bits, string.byte(text, i), 8)
        end
    end
    return bits
end

local function pickVersion(bitCount)
    for _, spec in ipairs(VERSIONS) do
        if bitCount <= spec.dataBytes * 8 then
            return spec
        end
    end
    return nil
end

local function buildCodewords(bits, spec)
    local totalBits = spec.dataBytes * 8
    local term = math.min(4, totalBits - #bits)
    for _ = 1, term do bits[#bits + 1] = 0 end
    while #bits % 8 ~= 0 do bits[#bits + 1] = 0 end

    local data = {}
    for i = 1, #bits, 8 do
        local b = 0
        for j = 0, 7 do
            b = b * 2 + bits[i + j]
        end
        data[#data + 1] = b
    end
    local padIndex = 1
    while #data < spec.dataBytes do
        data[#data + 1] = (padIndex % 2 == 1) and 0xEC or 0x11
        padIndex = padIndex + 1
    end

    local blockDataLen = spec.dataBytes / spec.blocks
    local dataBlocks, ecBlocks = {}, {}
    local offset = 1
    for b = 1, spec.blocks do
        local block = {}
        for i = 1, blockDataLen do
            block[i] = data[offset]
            offset = offset + 1
        end
        dataBlocks[b] = block
        ecBlocks[b] = rsCompute(block, spec.ecPerBlock)
    end

    local out = {}
    for i = 1, blockDataLen do
        for b = 1, spec.blocks do
            out[#out + 1] = dataBlocks[b][i]
        end
    end
    for i = 1, spec.ecPerBlock do
        for b = 1, spec.blocks do
            out[#out + 1] = ecBlocks[b][i]
        end
    end
    return out
end

local function newGrid(size, fill)
    local grid = {}
    for y = 1, size do
        local row = {}
        for x = 1, size do row[x] = fill end
        grid[y] = row
    end
    return grid
end

local function placeFinder(modules, isFunc, cx, cy, size)
    for dy = -4, 4 do
        for dx = -4, 4 do
            local x, y = cx + dx, cy + dy
            if x >= 1 and x <= size and y >= 1 and y <= size then
                local dist = math.max(math.abs(dx), math.abs(dy))
                modules[y][x] = (dist ~= 2 and dist ~= 4) and 1 or 0
                isFunc[y][x] = true
            end
        end
    end
end

local function placeAlignment(modules, isFunc, cx, cy)
    for dy = -2, 2 do
        for dx = -2, 2 do
            local dist = math.max(math.abs(dx), math.abs(dy))
            modules[cy + dy][cx + dx] = (dist ~= 1) and 1 or 0
            isFunc[cy + dy][cx + dx] = true
        end
    end
end

local function formatBitsM(mask)
    -- EC Level M = 00 (2 bits), followed by 3-bit mask.
    local data = mask
    local rem = data * 1024
    for i = 14, 10, -1 do
        if math.floor(rem / (2 ^ i)) % 2 == 1 then
            rem = bxor(rem, 0x537 * (2 ^ (i - 10)))
        end
    end
    return bxor(data * 1024 + rem, 0x5412)
end

local function writeFormat(modules, size, mask)
    local bits = formatBitsM(mask)
    local function getBit(i)
        return math.floor(bits / (2 ^ i)) % 2
    end
    -- Copy 1 around top-left finder (1-based coordinates).
    local coords1 = {
        {1, 9}, {2, 9}, {3, 9}, {4, 9}, {5, 9}, {6, 9},
        {8, 9}, {9, 9}, {9, 8},
        {9, 6}, {9, 5}, {9, 4}, {9, 3}, {9, 2}, {9, 1},
    }
    for idx = 1, 15 do
        local c = coords1[idx]
        modules[c[2]][c[1]] = getBit(15 - idx)
    end
    -- Copy 2 along bottom-left and top-right.
    for i = 0, 6 do
        modules[size - i][9] = getBit(14 - i)
    end
    for i = 0, 7 do
        modules[9][size - 7 + i] = getBit(7 - i)
    end
end

local function maskMatches(mask, x0, y0)
    if mask == 0 then return (x0 + y0) % 2 == 0
    elseif mask == 1 then return y0 % 2 == 0
    elseif mask == 2 then return x0 % 3 == 0
    elseif mask == 3 then return (x0 + y0) % 3 == 0
    elseif mask == 4 then return (math.floor(y0 / 2) + math.floor(x0 / 3)) % 2 == 0
    elseif mask == 5 then return ((x0 * y0) % 2) + ((x0 * y0) % 3) == 0
    elseif mask == 6 then return (((x0 * y0) % 2) + ((x0 * y0) % 3)) % 2 == 0
    else return (((x0 + y0) % 2) + ((x0 * y0) % 3)) % 2 == 0
    end
end

local function penaltyScore(modules, size)
    local score = 0
    -- Rule 1: adjacent modules in row/col with same color
    for y = 1, size do
        local runColor, runLen = modules[y][1], 1
        for x = 2, size do
            if modules[y][x] == runColor then
                runLen = runLen + 1
            else
                if runLen >= 5 then score = score + (runLen - 2) end
                runColor, runLen = modules[y][x], 1
            end
        end
        if runLen >= 5 then score = score + (runLen - 2) end
    end
    for x = 1, size do
        local runColor, runLen = modules[1][x], 1
        for y = 2, size do
            if modules[y][x] == runColor then
                runLen = runLen + 1
            else
                if runLen >= 5 then score = score + (runLen - 2) end
                runColor, runLen = modules[y][x], 1
            end
        end
        if runLen >= 5 then score = score + (runLen - 2) end
    end
    -- Rule 2: 2x2 blocks of same color
    for y = 1, size - 1 do
        for x = 1, size - 1 do
            local c = modules[y][x]
            if c == modules[y][x + 1] and c == modules[y + 1][x] and c == modules[y + 1][x + 1] then
                score = score + 3
            end
        end
    end
    -- Rule 4: dark module balance
    local dark = 0
    for y = 1, size do
        for x = 1, size do
            if modules[y][x] == 1 then dark = dark + 1 end
        end
    end
    local ratio = (dark * 100) / (size * size)
    score = score + math.floor(math.abs(ratio - 50) / 5) * 10
    return score
end

function addon.EncodeQR(text)
    if type(text) ~= "string" or text == "" then return nil end
    local alnum = isAlphanumeric(text)
    local payloadBits = encodePayloadBits(text, alnum)
    local spec = pickVersion(#payloadBits)
    if not spec then return nil end

    local size = spec.size
    local codewords = buildCodewords(payloadBits, spec)

    local base = newGrid(size, 0)
    local isFunc = newGrid(size, false)

    -- Finder patterns + separators.
    placeFinder(base, isFunc, 4, 4, size)
    placeFinder(base, isFunc, size - 3, 4, size)
    placeFinder(base, isFunc, 4, size - 3, size)

    -- Timing patterns.
    for i = 9, size - 8 do
        local v = (i % 2 == 1) and 1 or 0
        base[7][i] = v
        isFunc[7][i] = true
        base[i][7] = v
        isFunc[i][7] = true
    end

    -- Alignment patterns (1-based coordinates).
    local align = spec.align
    for i = 1, #align do
        for j = 1, #align do
            local cx, cy = align[i] + 1, align[j] + 1
            if not isFunc[cy][cx] then
                placeAlignment(base, isFunc, cx, cy)
            end
        end
    end

    -- Reserve format information areas and set dark module.
    for i = 1, 9 do
        isFunc[9][i] = true
        isFunc[i][9] = true
    end
    for i = 0, 7 do
        isFunc[9][size - i] = true
        isFunc[size - i][9] = true
    end
    base[size - 7][9] = 1
    isFunc[size - 7][9] = true

    -- Place data bits.
    local bitStream = {}
    for i = 1, #codewords do
        appendBits(bitStream, codewords[i], 8)
    end
    local bitIdx = 1
    local upward = true
    local col = size
    while col >= 1 do
        if col == 7 then col = col - 1 end
        for step = 0, size - 1 do
            local row = upward and (size - step) or (1 + step)
            for dx = 0, 1 do
                local x = col - dx
                if not isFunc[row][x] then
                    base[row][x] = bitStream[bitIdx] or 0
                    bitIdx = bitIdx + 1
                end
            end
        end
        upward = not upward
        col = col - 2
    end

    -- Pick the lowest-penalty mask.
    local bestGrid, bestScore
    for mask = 0, 7 do
        local candidate = newGrid(size, 0)
        for y = 1, size do
            for x = 1, size do
                local v = base[y][x]
                if not isFunc[y][x] and maskMatches(mask, x - 1, y - 1) then
                    v = 1 - v
                end
                candidate[y][x] = v
            end
        end
        writeFormat(candidate, size, mask)
        local score = penaltyScore(candidate, size)
        if not bestScore or score < bestScore then
            bestScore = score
            bestGrid = candidate
        end
    end

    return {
        version = spec.version,
        size = size,
        modules = bestGrid,
    }
end

-- 14x14 ECC 200 Data Matrix encoder (ISO/IEC 16022) for 16-digit compact payloads.
-- GF(256) with primitive polynomial 0x12D (301), 8 data codewords + 10 EC codewords.
local DM_EXP, DM_LOG = {}, {}
do
    local x = 1
    for i = 0, 254 do
        DM_EXP[i] = x
        DM_LOG[x] = i
        x = x * 2
        if x >= 256 then x = bxor(x, 0x12D) end
    end
    for i = 255, 511 do
        DM_EXP[i] = DM_EXP[i - 255]
    end
end

local function dmMul(a, b)
    if a == 0 or b == 0 then return 0 end
    return DM_EXP[DM_LOG[a] + DM_LOG[b]]
end

local DM_RS_POLY
do
    local poly = {1}
    for i = 1, 10 do
        local nextPoly = {}
        for j = 1, #poly + 1 do nextPoly[j] = 0 end
        local root = DM_EXP[i]
        for j = 1, #poly do
            nextPoly[j] = bxor(nextPoly[j], poly[j])
            nextPoly[j + 1] = bxor(nextPoly[j + 1], dmMul(poly[j], root))
        end
        poly = nextPoly
    end
    DM_RS_POLY = poly
end

local function dmRsCompute(data)
    local rem = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0}
    for i = 1, #data do
        local factor = bxor(data[i], rem[1])
        for j = 1, 9 do rem[j] = rem[j + 1] end
        rem[10] = 0
        if factor ~= 0 then
            for j = 1, 10 do
                rem[j] = bxor(rem[j], dmMul(DM_RS_POLY[j + 1], factor))
            end
        end
    end
    return rem
end

local function dmBit(cw, bitPos)
    return math.floor(cw / (2 ^ bitPos)) % 2
end

function addon.EncodeCompact(c)
    if type(c) == "string" then
        local mapText, xText, yText = c:match("^FV2:(%d+):(%d+%.%d+):(%d+%.%d+)$")
        if mapText then
            local id, x, y = tonumber(mapText), tonumber(xText), tonumber(yText)
            if id and x and y and id >= 0 and id <= 9999 and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
                local x100 = math.floor(x * 100 + 0.5)
                local y100 = math.floor(y * 100 + 0.5)
                if x100 >= 0 and x100 <= 10000 and y100 >= 0 and y100 <= 10000 then
                    return string.format("70%04d%05d%05d", id, x100, y100)
                end
            end
            return nil
        end
        local kind, instText = c:match("^FV4:(%u+):(%d+)$")
        if kind and instText then
            local id = tonumber(instText)
            if id and id >= 1 and id <= 9999 then
                if kind == "DUNGEON" then return string.format("71%04d0000000000", id) end
                if kind == "RAID" then return string.format("72%04d0000000000", id) end
            end
        end
        return nil
    end

    if type(addon.Clean) == "function" then
        c = addon.Clean(c)
    end
    if type(c) ~= "table" then return nil end

    if c.mapID then
        if c.mapID < 0 or c.mapID > 9999 then return nil end
        local x100 = math.floor(c.x * 100 + 0.5)
        local y100 = math.floor(c.y * 100 + 0.5)
        if x100 < 0 or x100 > 10000 or y100 < 0 or y100 > 10000 then return nil end
        return string.format("70%04d%05d%05d", c.mapID, x100, y100)
    end
    if c.instanceID and c.instanceID >= 1 and c.instanceID <= 9999 then
        if c.kind == "DUNGEON" then return string.format("71%04d0000000000", c.instanceID) end
        if c.kind == "RAID" then return string.format("72%04d0000000000", c.instanceID) end
    end
    return nil
end

function addon.EncodeDataMatrix(digits)
    if type(digits) ~= "string" or #digits ~= 16 or not digits:match("^%d+$") then
        return nil
    end

    local codewords = {}
    for i = 1, 16, 2 do
        codewords[#codewords + 1] = 130 + tonumber(digits:sub(i, i + 1))
    end
    local ec = dmRsCompute(codewords)
    for i = 1, 10 do
        codewords[#codewords + 1] = ec[i]
    end

    -- ISO/IEC 16022 Annex F placement on 12x12 data region.
    local nrow, ncol = 12, 12
    local dataGrid = newGrid(nrow, -1)

    local function placeBit(r, c, bitVal)
        if r < 0 then
            r = r + nrow
            c = c + 4 - ((nrow + 4) % 8)
        end
        if c < 0 then
            c = c + ncol
            r = r + 4 - ((ncol + 4) % 8)
        end
        dataGrid[r + 1][c + 1] = bitVal
    end

    local function utah(r, c, cw)
        placeBit(r - 2, c - 2, dmBit(cw, 7))
        placeBit(r - 2, c - 1, dmBit(cw, 6))
        placeBit(r - 1, c - 2, dmBit(cw, 5))
        placeBit(r - 1, c - 1, dmBit(cw, 4))
        placeBit(r - 1, c,     dmBit(cw, 3))
        placeBit(r,     c - 2, dmBit(cw, 2))
        placeBit(r,     c - 1, dmBit(cw, 1))
        placeBit(r,     c,     dmBit(cw, 0))
    end

    local function corner1(cw)
        placeBit(nrow - 1, 0,        dmBit(cw, 7))
        placeBit(nrow - 1, 1,        dmBit(cw, 6))
        placeBit(nrow - 1, 2,        dmBit(cw, 5))
        placeBit(0,        ncol - 2, dmBit(cw, 4))
        placeBit(0,        ncol - 1, dmBit(cw, 3))
        placeBit(1,        ncol - 1, dmBit(cw, 2))
        placeBit(2,        ncol - 1, dmBit(cw, 1))
        placeBit(3,        ncol - 1, dmBit(cw, 0))
    end

    local function corner2(cw)
        placeBit(nrow - 3, 0,        dmBit(cw, 7))
        placeBit(nrow - 2, 0,        dmBit(cw, 6))
        placeBit(nrow - 1, 0,        dmBit(cw, 5))
        placeBit(0,        ncol - 4, dmBit(cw, 4))
        placeBit(0,        ncol - 3, dmBit(cw, 3))
        placeBit(0,        ncol - 2, dmBit(cw, 2))
        placeBit(0,        ncol - 1, dmBit(cw, 1))
        placeBit(1,        ncol - 1, dmBit(cw, 0))
    end

    local function corner3(cw)
        placeBit(nrow - 3, 0,        dmBit(cw, 7))
        placeBit(nrow - 2, 0,        dmBit(cw, 6))
        placeBit(nrow - 1, 0,        dmBit(cw, 5))
        placeBit(0,        ncol - 2, dmBit(cw, 4))
        placeBit(0,        ncol - 1, dmBit(cw, 3))
        placeBit(1,        ncol - 1, dmBit(cw, 2))
        placeBit(2,        ncol - 1, dmBit(cw, 1))
        placeBit(3,        ncol - 1, dmBit(cw, 0))
    end

    local function corner4(cw)
        placeBit(nrow - 1, 0,        dmBit(cw, 7))
        placeBit(nrow - 1, ncol - 1, dmBit(cw, 6))
        placeBit(0,        ncol - 3, dmBit(cw, 5))
        placeBit(0,        ncol - 2, dmBit(cw, 4))
        placeBit(0,        ncol - 1, dmBit(cw, 3))
        placeBit(1,        ncol - 3, dmBit(cw, 2))
        placeBit(1,        ncol - 2, dmBit(cw, 1))
        placeBit(1,        ncol - 1, dmBit(cw, 0))
    end

    local row, col, idx = 4, 0, 1
    repeat
        if row == nrow and col == 0 then
            corner1(codewords[idx]); idx = idx + 1
        elseif row == nrow - 2 and col == 0 and (ncol % 4 ~= 0) then
            corner2(codewords[idx]); idx = idx + 1
        elseif row == nrow - 2 and col == 0 and (ncol % 8 == 4) then
            corner3(codewords[idx]); idx = idx + 1
        elseif row == nrow + 4 and col == 2 and (ncol % 8 == 0) then
            corner4(codewords[idx]); idx = idx + 1
        end

        repeat
            if row < nrow and col >= 0 and dataGrid[row + 1][col + 1] < 0 then
                utah(row, col, codewords[idx]); idx = idx + 1
            end
            row = row - 2
            col = col + 2
        until row < 0 or col >= ncol
        row = row + 1
        col = col + 3

        repeat
            if row >= 0 and col < ncol and dataGrid[row + 1][col + 1] < 0 then
                utah(row, col, codewords[idx]); idx = idx + 1
            end
            row = row + 2
            col = col - 2
        until row >= nrow or col < 0
        row = row + 3
        col = col + 1
    until row >= nrow and col >= ncol

    if dataGrid[nrow][ncol] < 0 then
        dataGrid[nrow][ncol] = 1
        dataGrid[nrow - 1][ncol - 1] = 1
    end

    -- Wrap 12x12 data region with 14x14 L-finder and alternating clock borders.
    local size = 14
    local modules = newGrid(size, 0)
    for x = 1, size do
        modules[1][x] = (x % 2 == 1) and 1 or 0
        modules[size][x] = 1
    end
    for y = 1, size do
        modules[y][1] = 1
        modules[y][size] = (y % 2 == 0) and 1 or 0
    end
    for y = 1, nrow do
        for x = 1, ncol do
            modules[y + 1][x + 1] = dataGrid[y][x]
        end
    end

    return {
        format = "datamatrix",
        size = size,
        quietZone = 1,
        modules = modules,
    }
end

-- The capture marker sits outside UIParent when the client exposes WorldFrame.
-- Data Matrix uses 1 quiet-zone module (32x32 px); QR fallback uses 2 quiet-zone modules.
local QR_QUIET_ZONE = 2
local MODULE_PX = 2
local MARKER_ALPHA = 0.30
local markerFrame
local markerTextures = {}

local function physicalPixelScale()
    if type(GetPhysicalScreenSize) == "function" then
        local ok, _, height = pcall(GetPhysicalScreenSize)
        if ok and type(height) == "number" and height > 0 then
            return 768 / height
        end
    end
    return 1
end

local function acquireTexture(index)
    local tex = markerTextures[index]
    if not tex then
        tex = markerFrame:CreateTexture(nil, "OVERLAY")
        if tex.SetSnapToPixelGrid then pcall(tex.SetSnapToPixelGrid, tex, false) end
        if tex.SetTexelSnappingBias then pcall(tex.SetTexelSnappingBias, tex, 0) end
        markerTextures[index] = tex
    end
    return tex
end

local function placeRect(index, x, y, w, h, dark)
    local tex = acquireTexture(index)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", markerFrame, "TOPLEFT", x, -y)
    tex:SetSize(w, h)
    local c = dark and 0 or 1
    tex:SetColorTexture(c, c, c, MARKER_ALPHA)
    tex:Show()
end

function addon.HideMarker()
    if markerFrame then
        pcall(markerFrame.Hide, markerFrame)
    end
end

local function markerParent()
    if type(WorldFrame) == "table" or type(WorldFrame) == "userdata" then
        return WorldFrame
    end
    return nil
end

local function effectiveMarkerScale(frame)
    local target = physicalPixelScale()
    local ignoringScale = false
    if frame.IsIgnoringParentScale then
        local ok, val = pcall(frame.IsIgnoringParentScale, frame)
        ignoringScale = ok and val == true
    end
    if not ignoringScale and frame.GetParent then
        local ok, parent = pcall(frame.GetParent, frame)
        if ok and parent and parent.GetEffectiveScale then
            local scaleOK, parentScale = pcall(parent.GetEffectiveScale, parent)
            if scaleOK and type(parentScale) == "number" and parentScale > 0 then
                return target / parentScale
            end
        end
    end
    return target
end

local function markerIsVisible(frame)
    if frame.GetEffectiveAlpha then
        local ok, alpha = pcall(frame.GetEffectiveAlpha, frame)
        if ok and type(alpha) == "number" and alpha <= 0 then
            return false
        end
    elseif frame.GetParent then
        local ok, parent = pcall(frame.GetParent, frame)
        if ok and parent and parent == UIParent and not frame.SetIgnoreParentAlpha and UIParent and UIParent.GetAlpha then
            local alphaOK, alpha = pcall(UIParent.GetAlpha, UIParent)
            if alphaOK and type(alpha) == "number" and alpha <= 0 then
                return false
            end
        end
    end
    return true
end

function addon.ShowMarker(target)
    local fallbackCode = type(target) == "table" and (type(addon.Encode) == "function" and addon.Encode(target) or nil) or (type(target) == "string" and target or nil)
    local compact = addon.EncodeCompact(target)
    local symbol
    if compact then
        symbol = addon.EncodeDataMatrix(compact)
    end
    if not symbol and fallbackCode then
        symbol = addon.EncodeQR(fallbackCode)
    end
    if not symbol then
        addon.HideMarker()
        return false
    end

    local ok, visible = pcall(function()
        if not markerFrame then
            markerFrame = CreateFrame("Frame", "ForeverVistasCaptureMarker", markerParent())
            if markerFrame.SetFrameStrata then markerFrame:SetFrameStrata("TOOLTIP") end
            if markerFrame.SetFrameLevel then markerFrame:SetFrameLevel(1000) end
            if markerFrame.SetClampedToScreen then markerFrame:SetClampedToScreen(true) end
            if markerFrame.EnableMouse then markerFrame:EnableMouse(false) end
            if markerFrame.SetIgnoreParentAlpha then markerFrame:SetIgnoreParentAlpha(true) end
            if markerFrame.SetIgnoreParentScale then markerFrame:SetIgnoreParentScale(true) end
        end

        local quietZone = symbol.quietZone or QR_QUIET_ZONE
        local totalModules = symbol.size + quietZone * 2
        local totalPx = totalModules * MODULE_PX
        local quietPx = quietZone * MODULE_PX
        local symPx = symbol.size * MODULE_PX

        if markerFrame.SetScale then markerFrame:SetScale(effectiveMarkerScale(markerFrame)) end
        markerFrame:SetSize(totalPx, totalPx)
        markerFrame:ClearAllPoints()
        markerFrame:SetPoint("BOTTOMRIGHT", 0, 0)

        -- Non-overlapping white quiet zone strips + row-merged light/dark runs.
        local texIndex = 0
        texIndex = texIndex + 1; placeRect(texIndex, 0, 0, totalPx, quietPx, false)
        texIndex = texIndex + 1; placeRect(texIndex, 0, totalPx - quietPx, totalPx, quietPx, false)
        texIndex = texIndex + 1; placeRect(texIndex, 0, quietPx, quietPx, symPx, false)
        texIndex = texIndex + 1; placeRect(texIndex, totalPx - quietPx, quietPx, quietPx, symPx, false)

        for row = 1, symbol.size do
            local line = symbol.modules[row]
            local col = 1
            while col <= symbol.size do
                local val = line[col]
                local runEnd = col
                while runEnd < symbol.size and line[runEnd + 1] == val do
                    runEnd = runEnd + 1
                end
                texIndex = texIndex + 1
                placeRect(
                    texIndex,
                    quietPx + (col - 1) * MODULE_PX,
                    quietPx + (row - 1) * MODULE_PX,
                    (runEnd - col + 1) * MODULE_PX,
                    MODULE_PX,
                    val == 1
                )
                col = runEnd + 1
            end
        end

        for i = texIndex + 1, #markerTextures do
            markerTextures[i]:Hide()
        end

        markerFrame.code = fallbackCode
        markerFrame.compact = compact
        markerFrame.format = symbol.format or "qr"
        markerFrame.qr = symbol
        markerFrame:Show()
        return markerIsVisible(markerFrame)
    end)

    if not ok or not visible then
        addon.HideMarker()
        return false
    end
    return true
end
