-- Player notes: a name finds its note in any capitals, also outside plain English
-- letters, and notes saved under the old keys are still found.
local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.GroupTools.PlayerNotes = true
sandbox:load("Modules/Misc/PlayerNotes.lua")
local Notes = K.PlayerNotes

check(Notes.Set("\208\184\208\178\208\176\208\189", "typed small"), "a note is saved")
check(Notes.Get("\208\152\208\178\208\176\208\189") == "typed small", "and found under the name with its capital")

-- As 1.1.20 saved it, with the capital left in the key.
env.KkthnxUIDB.playerNotes = { ["\208\152\208\178\208\176\208\189"] = { name = "x", text = "old" } }
check(Notes.Get("\208\152\208\178\208\176\208\189") == "old", "an old note is still found")
Notes.Set("\208\152\208\178\208\176\208\189", "new")
check(Notes.Get("\208\152\208\178\208\176\208\189") == "new", "and replaced by a new one")
Notes.Set("\208\152\208\178\208\176\208\189", "")
check(Notes.Get("\208\152\208\178\208\176\208\189") == nil and next(env.KkthnxUIDB.playerNotes) == nil, "which deletes both")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
