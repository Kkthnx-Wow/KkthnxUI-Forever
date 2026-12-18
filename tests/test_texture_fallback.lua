-- K.GetTexture always gives a texture: a known name gives its own file, and a
-- name we no longer ship (the old "KkthnxUI" bar) gives the default bar.
local K, C = sandbox:loadCore()
sandbox:setupConfig({})

local default = C.Media.Statusbars["KkthnxUI Forever"]
check(type(default) == "string", "the default bar is listed")
check(K.GetTexture("KkthnxUI Forever") == default, "a listed name gives its own file")
check(K.GetTexture("KkthnxUI") == default, "the retired KkthnxUI name falls back to the default")
check(K.GetTexture("No Such Texture") == default, "an unknown name falls back to the default")
check(K.GetTexture(C.Unitframe.Texture) ~= nil, "the configured unit frame texture resolves")
