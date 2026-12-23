-- mario2p: the two pokes threecreepio's movies expect, for BizHawk (2.11.1 is what he used).
-- smb1j-ace-tc's movies start after the trigger; its README says to set $9C9D = 08 and $07FC = 01
-- yourself. This script does that once the game is loaded, then leaves memory alone (the second
-- stage puts $9C9D back to A5 before restarting).
--
-- Use: load the disk, Tools > Lua Console > open this script, then play the movie
-- (File > Movie > Play Movie, or Import Movie for the .fm2).
local BUS = "System Bus"
local armed = true
while true do
  if armed then
    local v = memory.read_u8(0x9C9D, BUS)
    if v == 0xA5 or v == 0x08 then              -- the game's code is loaded
      memory.write_u8(0x9C9D, 0x08, BUS)
      memory.write_u8(0x07FC, 0x01, BUS)
      if memory.read_u8(0x0770, BUS) == 1 then  -- a game has started: the trigger state is set
        armed = false
        console.log("mario2p: $9C9D/$07FC set; leaving memory alone now")
      end
    end
  end
  emu.frameadvance()
end
