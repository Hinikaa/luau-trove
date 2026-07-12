-- Runnable under lua5.1 or luau: lua5.1 test.lua
local Trove = require("Trove")

local function test_function_cleanup_runs_on_clean()
	local trove = Trove.new()
	local called = false
	trove:Add(function()
		called = true
	end)
	assert(called == false)
	trove:Clean()
	assert(called == true, "expected the tracked function to run on Clean")
end

local function test_table_with_destroy_method()
	local trove = Trove.new()
	local destroyed = false
	local obj = { Destroy = function(self)
		destroyed = true
	end }
	trove:Add(obj)
	trove:Clean()
	assert(destroyed == true, "expected :Destroy to be inferred and called")
end

local function test_table_with_disconnect_method()
	local trove = Trove.new()
	local disconnected = false
	local conn = { Disconnect = function(self)
		disconnected = true
	end }
	trove:Add(conn)
	trove:Clean()
	assert(disconnected == true, "expected :Disconnect to be inferred and called")
end

local function test_explicit_cleanup_method_overrides_inference()
	local trove = Trove.new()
	local calls = {}
	local obj = {
		Destroy = function() table.insert(calls, "Destroy") end,
		Close = function() table.insert(calls, "Close") end,
	}
	trove:Add(obj, "Close")
	trove:Clean()
	assert(#calls == 1 and calls[1] == "Close", "expected the explicit method to win over inference")
end

local function test_add_returns_the_object_for_chaining()
	local trove = Trove.new()
	local marker = {}
	local returned = trove:Add(function() end)
	assert(type(returned) == "function")
	local returnedTable = trove:Add(setmetatable({ tag = "x" }, { __index = { Destroy = function() end } }))
	assert(returnedTable.tag == "x")
end

local function test_remove_cleans_up_immediately_and_untracks()
	local trove = Trove.new()
	local calls = 0
	local obj = { Destroy = function() calls = calls + 1 end }
	trove:Add(obj)
	assert(trove:Remove(obj) == true)
	assert(calls == 1, "expected Remove to run cleanup immediately")
	trove:Clean()
	assert(calls == 1, "expected Clean to not double-clean an already-removed object")
end

local function test_clean_runs_in_reverse_order()
	local trove = Trove.new()
	local order = {}
	trove:Add(function() table.insert(order, 1) end)
	trove:Add(function() table.insert(order, 2) end)
	trove:Add(function() table.insert(order, 3) end)
	trove:Clean()
	assert(order[1] == 3 and order[2] == 2 and order[3] == 1, "expected LIFO cleanup order")
end

local function test_extend_cleans_up_with_parent()
	local parent = Trove.new()
	local sub = parent:Extend()
	local subCleaned = false
	sub:Add(function()
		subCleaned = true
	end)
	parent:Clean()
	assert(subCleaned == true, "expected extending a trove to clean it up alongside the parent")
end

local function test_trove_is_reusable_after_clean()
	local trove = Trove.new()
	local calls = 0
	trove:Add(function() calls = calls + 1 end)
	trove:Clean()
	trove:Add(function() calls = calls + 1 end)
	trove:Clean()
	assert(calls == 2, "expected the trove to be usable again after Clean")
end

local function test_add_without_inferrable_cleanup_errors()
	local trove = Trove.new()
	local ok = pcall(function()
		trove:Add(42)
	end)
	assert(ok == false, "expected Add to error when no cleanup method can be inferred")
end

test_function_cleanup_runs_on_clean()
test_table_with_destroy_method()
test_table_with_disconnect_method()
test_explicit_cleanup_method_overrides_inference()
test_add_returns_the_object_for_chaining()
test_remove_cleans_up_immediately_and_untracks()
test_clean_runs_in_reverse_order()
test_extend_cleans_up_with_parent()
test_trove_is_reusable_after_clean()
test_add_without_inferrable_cleanup_errors()

print("ok")
