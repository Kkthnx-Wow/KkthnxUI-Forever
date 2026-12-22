-- Bag groups and categories (Modules/Bags/Groups.lua, Assign.lua): a name that is
-- taken is refused with a word about it, and deleting a category asks first.
local K, C, L = sandbox:loadCore()
sandbox:setupConfig({})

local printed, question, answer = {}, nil, nil
K.Print = function(msg)
	printed[#printed + 1] = msg
end
K.Confirm = function(text, fn)
	question, answer = text, fn
end
local Bags = K:NewModule("Bags")
Bags.UpdateAll = function() end
sandbox:load("Modules/Bags/Categories.lua")
sandbox:load("Modules/Bags/Groups.lua")
sandbox:load("Modules/Bags/Assign.lua")

check(Bags:CreateGroup("Raid") == "Raid", "a new group is made")
check(#printed == 0, "without a word in chat")
check(Bags:CreateGroup(" Raid ") == nil, "the same name is refused")
check(printed[1] == L["A group with that name already exists."], "and says why")
Bags:CreateGroup("Town")
Bags:RenameGroup("Town", "Raid")
check(C.Bags.Groups.Town and #printed == 2, "a rename onto a taken name keeps the group and says why")
Bags:RenameGroup("Town", "Town")
check(#printed == 2, "the same name again is no clash")

local key = Bags:CreateCustomCategory("Fishing")
Bags:AssignItem(2589, key)
Bags:ConfirmDeleteCategory(key)
check(question and C.Bags.CustomCategories[key] == "Fishing", "nothing is deleted before the answer")
answer()
check(C.Bags.CustomCategories[key] == nil and C.Bags.ItemAssignments[2589] == nil, "yes deletes the category and frees its items")
