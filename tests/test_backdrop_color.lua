-- General > Backdrop Color: the panel gradient takes the picked color as its
-- bottom stop and a darker top stop, keeps each panel's own alpha, and a new
-- color repaints panels already drawn. The default is the original recipe.

local env = sandbox.env
env.CreateColor = function(r, g, b, a)
	return { r = r, g = g, b = b, a = a }
end
local K = sandbox:loadCore()
local C = sandbox:setupConfig({})

local function texture()
	local t = {}
	function t:SetGradient(orientation, top, bottom)
		self.orientation, self.top, self.bottom = orientation, top, bottom
	end
	return t
end

local function near(a, b)
	return math.abs(a - b) < 1e-6
end

local g = K.Gradients.panel
local a = texture()
K.ApplyGradient(a, "panel", 0.5)
check(near(a.top.r, g[2]) and near(a.top.b, g[4]) and near(a.bottom.r, g[5]) and near(a.bottom.b, g[7]), "the default colour is the original recipe")
check(a.top.a == 0.5 and a.bottom.a == 0.5, "the panel keeps the alpha it asked for")

local b = texture()
K.ApplyGradient(b, "panel") -- the recipe's own alpha

C.General.BackdropColor = { 0.6, 0.2, 0.1 }
K.RefreshBackdropColor()
check(near(a.bottom.r, 0.6) and near(a.bottom.g, 0.2) and near(a.bottom.b, 0.1), "a new colour repaints panels already drawn")
check(a.top.r < a.bottom.r and near(a.top.r, 0.6 * g[2] / g[5]), "the top stays darker, by the recipe's share")
check(a.top.a == 0.5 and b.top.a == g[8], "each panel still keeps its own alpha")
check(a.orientation == g[1], "the gradient keeps its direction")

-- Other recipes do not follow the backdrop color.
local button = texture()
K.ApplyGradient(button, "buttonRest")
check(near(button.top.r, K.Gradients.buttonRest[2]), "button gradients are left alone")
