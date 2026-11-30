-- Run from repository root: lua tests/core.lua
local addon = {}
local frame = { RegisterEvent = function() end, SetScript = function() end }
CreateFrame = function() return frame end
SlashCmdList = {}

assert(loadfile("ForeverVistasCapture/QR.lua"))("ForeverVistasCapture", addon)
assert(loadfile("ForeverVistasCapture/Core.lua"))("ForeverVistasCapture", addon)

local capture = {mapID = 12, x = 12.346, y = 67.891, zone = "Elwynn Forest"}
assert(addon.Encode(capture) == "FV2:12:12.35:67.89")
assert(addon.Encode({mapID = 12, x = -1, y = 2}) == nil)
assert(addon.Encode({mapID = 0 / 0, x = 1, y = 2}) == nil)
assert(addon.Encode({kind="DUNGEON",name="The Deadmines"}) == "FV3:DUNGEON:The%20Deadmines")
assert(addon.Encode({kind="RAID",name="Molten Core"}) == "FV3:RAID:Molten%20Core")
assert(addon.Encode({kind="DUNGEON",name="Die Versunkene Stadt",instanceID=2970}) == "FV4:DUNGEON:2970")
assert(addon.Encode({kind="DUNGEON",name="The Drowned City",instanceID=2970}) == "FV4:DUNGEON:2970")
assert(addon.Encode({kind="RAID",instanceID=249}) == "FV4:RAID:249")
assert(addon.Encode({kind="DUNGEON",name="The Deadmines",instanceID=0}) == "FV3:DUNGEON:The%20Deadmines")
assert(addon.Encode({kind="DUNGEON",instanceID=2970.5}) == nil)
assert(addon.Encode({kind="DUNGEON",instanceID=2147483648}) == nil)
assert(addon.Encode({kind="DUNGEON",instanceID="2970"}) == nil)
assert(addon.Encode({kind="UNKNOWN",name=""}) == "FV3:UNKNOWN:")
assert(addon.Encode({kind="DUNGEON",name=string.rep("x",121)}) == nil)

local history = {}
for i = 1, 12 do addon.AddHistory(history, {mapID = i, x = 1, y = 2}) end
assert(#history == 10 and history[1].mapID == 12 and history[10].mapID == 3)

local qrOutdoor = addon.EncodeQR("FV2:1429:12.34:56.78")
assert(qrOutdoor and qrOutdoor.version == 1 and qrOutdoor.size == 21)
local qrDungeon = addon.EncodeQR("FV4:DUNGEON:2970")
assert(qrDungeon and qrDungeon.version == 1 and qrDungeon.size == 21)
local qrLegacy = addon.EncodeQR("FV3:DUNGEON:The%20Deadmines")
assert(qrLegacy and qrLegacy.version == 3 and qrLegacy.size == 29)
assert(addon.EncodeQR("") == nil)
assert(addon.EncodeQR(string.rep("A", 200)) == nil)

local old = addon.Clean({mapID = 37, x = 44, y = 55, timestamp = 1, worldX = 7})
assert(old and old.mapID == 37 and old.x == 44 and old.y == 55 and old.timestamp == 1 and old.worldX == nil)
assert(addon.Clean({mapID = 37, x = 44, y = 55}).timestamp == nil)
assert(addon.Clean({mapID = 37, x = 44, y = 55, timestamp = 0 / 0}).timestamp == nil)

print("core tests passed")
