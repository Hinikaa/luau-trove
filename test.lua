-- Runnable under lua5.1, luajit, or luau: lua5.1 test.lua
local Trove = require("Trove")

local ESC = string.char(27)
local GREEN = ESC .. "[32m"
local CYAN = ESC .. "[36m"
local DIM = ESC .. "[90m"
local BOLD = ESC .. "[1m"
local RESET = ESC .. "[0m"

-- Minimal mock Signal compatible with Roblox RBXScriptSignal (:Connect / :Fire)
local function new_mock_signal()
	local sig = { _listeners = {} }
	function sig:Connect(fn)
		local entry = { fn = fn, connected = true }
		table.insert(self._listeners, entry)
		return {
			Connected = true,
			Disconnect = function(conn)
				conn.Connected = false
				entry.connected = false
			end,
		}
	end
	function sig:Fire(...)
		for i = 1, #self._listeners do
			local entry = self._listeners[i]
			if entry.connected then
				entry.fn(...)
			end
		end
	end
	function sig:ListenerCount()
		local n = 0
		for i = 1, #self._listeners do
			if self._listeners[i].connected then
				n = n + 1
			end
		end
		return n
	end
	return sig
end

-- Minimal mock Promise compatible with evaera/roblox-lua-promise
local function new_mock_promise(initialStatus, withFinally)
	local p = {
		_status = initialStatus or "Started",
		_finally = {},
		cancelCount = 0,
	}
	function p:getStatus()
		return self._status
	end
	function p:cancel()
		self.cancelCount = self.cancelCount + 1
		if self._status == "Started" then
			self._status = "Cancelled"
			self:_runFinally()
		end
	end
	function p:resolve()
		if self._status == "Started" then
			self._status = "Resolved"
			self:_runFinally()
		end
	end
	function p:_runFinally()
		for i = 1, #self._finally do
			self._finally[i]()
		end
		self._finally = {}
	end
	if withFinally ~= false then
		function p:finally(fn)
			if self._status ~= "Started" then
				fn()
			else
				table.insert(self._finally, fn)
			end
			return self
		end
	end
	return p
end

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
	local obj = {
		Destroy = function()
			destroyed = true
		end,
	}
	trove:Add(obj)
	trove:Clean()
	assert(destroyed == true, "expected :Destroy to be inferred and called")
end

local function test_table_with_disconnect_method()
	local trove = Trove.new()
	local disconnected = false
	local conn = {
		Disconnect = function()
			disconnected = true
		end,
	}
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

local function test_explicit_cleanup_function_in_add()
	local trove = Trove.new()
	local captured = nil
	local item = { id = 99 }
	trove:Add(item, function(x)
		captured = x.id
	end)
	trove:Clean()
	assert(captured == 99, "expected custom cleanup function to receive obj")
end

local function test_add_returns_the_object_for_chaining()
	local trove = Trove.new()
	local returned = trove:Add(function() end)
	assert(type(returned) == "function")
	local returnedTable = trove:Add(setmetatable({ tag = "x" }, { __index = { Destroy = function() end } }))
	assert(returnedTable.tag == "x")
end

local function test_add_without_inferrable_cleanup_errors()
	local trove = Trove.new()
	local okNum = pcall(function()
		trove:Add(42)
	end)
	assert(okNum == false, "expected Add to error when no cleanup method can be inferred")
	local okNil = pcall(function()
		trove:Add(nil)
	end)
	assert(okNil == false, "expected Add to error on nil")
end

local function test_remove_cleans_up_immediately_and_untracks()
	local trove = Trove.new()
	local calls = 0
	local obj = { Destroy = function() calls = calls + 1 end }
	trove:Add(obj)
	assert(trove:Remove(obj) == true)
	assert(calls == 1, "expected Remove to run cleanup immediately")
	assert(trove:Remove(obj) == false, "expected second Remove to return false")
	trove:Clean()
	assert(calls == 1, "expected Clean to not double-clean an already-removed object")
end

local function test_remove_false_and_detach_skip_cleanup()
	local trove = Trove.new()
	local callsA = 0
	local callsB = 0
	local objA = { Destroy = function() callsA = callsA + 1 end }
	local objB = { Destroy = function() callsB = callsB + 1 end }

	trove:Add(objA)
	trove:Add(objB)
	assert(trove:Size() == 2)

	assert(trove:Remove(objA, false) == true)
	assert(trove:Detach(objB) == true)
	assert(trove:Detach(objB) == false)
	assert(trove:Size() == 0, "expected Size to be 0 after detaching all items")

	trove:Clean()
	assert(callsA == 0, "expected Remove(obj, false) to detach without cleaning")
	assert(callsB == 0, "expected Detach(obj) to detach without cleaning")
end

local function test_size_tracks_lifecycle()
	local trove = Trove.new()
	assert(trove:Size() == 0)
	local a = trove:Add(function() end)
	local b = trove:Add(function() end)
	local sub = trove:Extend()
	assert(trove:Size() == 3)
	trove:Remove(a)
	assert(trove:Size() == 2)
	trove:Detach(b)
	assert(trove:Size() == 1)
	assert(sub:Size() == 0)
	trove:Clean()
	assert(trove:Size() == 0)
end

local function test_clean_runs_in_reverse_order()
	local trove = Trove.new()
	local order = {}
	trove:Add(function() table.insert(order, 1) end)
	local sub = trove:Extend()
	sub:Add(function() table.insert(order, "sub") end)
	trove:Add(function() table.insert(order, 3) end)
	trove:Clean()
	assert(order[1] == 3 and order[2] == "sub" and order[3] == 1, "expected strict LIFO cleanup order")
end

local function test_extend_cleans_up_with_parent_and_nests()
	local parent = Trove.new()
	local sub = parent:Extend()
	local log = {}
	sub:Add(function() table.insert(log, "sub") end)
	local grand = sub:Extend()
	grand:Add(function() table.insert(log, "grand") end)
	parent:Clean()
	assert(#log == 2 and log[1] == "grand" and log[2] == "sub", "expected nested Extend troves to clean in LIFO")
	assert(parent:Size() == 0 and sub:Size() == 0 and grand:Size() == 0)
end

local function test_connect_wraps_signal_and_disconnects()
	local trove = Trove.new()
	local sig = new_mock_signal()
	local received = {}

	local conn = trove:Connect(sig, function(v)
		table.insert(received, v)
	end)
	assert(conn.Connected == true)
	assert(sig:ListenerCount() == 1)
	assert(trove:Size() == 1)

	sig:Fire("alpha")
	sig:Fire("beta")
	assert(#received == 2 and received[1] == "alpha" and received[2] == "beta")

	trove:Clean()
	assert(conn.Connected == false, "expected Connect connection to be disconnected on Clean")
	assert(sig:ListenerCount() == 0)
	sig:Fire("gamma")
	assert(#received == 2, "expected callback not to fire after Clean")
end

local function test_connect_validates_inputs()
	local trove = Trove.new()
	assert(pcall(function() trove:Connect(nil, function() end) end) == false)
	assert(pcall(function() trove:Connect(new_mock_signal(), "not-fn") end) == false)
	assert(pcall(function() trove:Connect({}, function() end) end) == false)
end

local function test_add_promise_cancels_pending_on_clean()
	local trove = Trove.new()
	local p = new_mock_promise("Started", false)
	local ret = trove:AddPromise(p)
	assert(ret == p, "expected AddPromise to return the promise")
	assert(trove:Size() == 1)
	trove:Clean()
	assert(p:getStatus() == "Cancelled", "expected pending promise to be cancelled on Clean")
	assert(p.cancelCount == 1)
end

local function test_add_promise_skips_cancel_if_resolved_before_clean()
	local trove = Trove.new()
	local p = new_mock_promise("Started", false)
	trove:AddPromise(p)
	p:resolve()
	trove:Clean()
	assert(p:getStatus() == "Resolved")
	assert(p.cancelCount == 0, "expected resolved promise not to be cancelled")
end

local function test_add_promise_auto_detaches_on_finally()
	local trove = Trove.new()
	local p = new_mock_promise("Started", true)
	trove:AddPromise(p)
	assert(trove:Size() == 1)
	p:resolve()
	assert(trove:Size() == 0, "expected settled promise to auto-detach via finally()")
	trove:Clean()
	assert(p.cancelCount == 0)
end

local function test_add_promise_ignores_already_settled()
	local trove = Trove.new()
	local p = new_mock_promise("Resolved", true)
	local ret = trove:AddPromise(p)
	assert(ret == p)
	assert(trove:Size() == 0, "expected already-settled promise not to be tracked")
end

local function test_attach_to_instance_cleans_on_destroying()
	local trove = Trove.new()
	local sig = new_mock_signal()
	local inst = { Destroying = sig }
	local cleaned = false

	trove:Add(function()
		cleaned = true
	end)
	local conn = trove:AttachToInstance(inst)
	assert(conn.Connected == true)
	assert(sig:ListenerCount() == 1)

	sig:Fire()
	assert(cleaned == true, "expected AttachToInstance to trigger Clean when Destroying fires")
	assert(conn.Connected == false, "expected Destroying connection to disconnect on Clean")
	assert(trove:Size() == 0)
end

local function test_attach_to_instance_disconnects_if_cleaned_early()
	local trove = Trove.new()
	local sig = new_mock_signal()
	local inst = { Destroying = sig }
	local conn = trove:AttachToInstance(inst)
	assert(sig:ListenerCount() == 1)
	trove:Clean()
	assert(conn.Connected == false)
	assert(sig:ListenerCount() == 0)
end

local function test_double_clean_idempotency_and_destroy_alias()
	local trove = Trove.new()
	local calls = 0
	trove:Add(function()
		calls = calls + 1
	end)
	trove:Clean()
	trove:Clean()
	trove:Destroy()
	assert(calls == 1, "expected double-clean and Destroy alias to be idempotent")
end

local function test_reentrant_clean_safety()
	local trove = Trove.new()
	local calls = 0
	trove:Add(function()
		calls = calls + 1
		trove:Clean()
	end)
	trove:Clean()
	assert(calls == 1, "expected re-entrant Clean() inside callback to not double-clean")
end

local function test_error_in_cleanup_still_cleans_remaining_items()
	local trove = Trove.new()
	local firstCleaned = false
	trove:Add(function()
		firstCleaned = true
	end)
	trove:Add(function()
		error("boom")
	end)
	local ok = pcall(function()
		trove:Clean()
	end)
	assert(ok == false, "expected error from cleanup callback to propagate")
	assert(firstCleaned == true, "expected earlier items to still be cleaned when a later one errors")
	assert(trove:Size() == 0)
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

local suites = {
	{ "Add & infer function cleanup", test_function_cleanup_runs_on_clean },
	{ "Add & infer :Destroy()", test_table_with_destroy_method },
	{ "Add & infer :Disconnect()", test_table_with_disconnect_method },
	{ "Add explicit method override", test_explicit_cleanup_method_overrides_inference },
	{ "Add custom cleanup function", test_explicit_cleanup_function_in_add },
	{ "Add returns tracked object", test_add_returns_the_object_for_chaining },
	{ "Add rejects nil / unknown types", test_add_without_inferrable_cleanup_errors },
	{ "Remove() cleans & untracks", test_remove_cleans_up_immediately_and_untracks },
	{ "Remove(obj, false) & Detach()", test_remove_false_and_detach_skip_cleanup },
	{ "Size() tracks item count", test_size_tracks_lifecycle },
	{ "Clean() runs in LIFO order", test_clean_runs_in_reverse_order },
	{ "Extend() nests sub-troves", test_extend_cleans_up_with_parent_and_nests },
	{ "Connect(signal, fn) lifecycle", test_connect_wraps_signal_and_disconnects },
	{ "Connect() input validation", test_connect_validates_inputs },
	{ "AddPromise() cancels pending", test_add_promise_cancels_pending_on_clean },
	{ "AddPromise() skips resolved", test_add_promise_skips_cancel_if_resolved_before_clean },
	{ "AddPromise() auto-detaches", test_add_promise_auto_detaches_on_finally },
	{ "AddPromise() ignores settled", test_add_promise_ignores_already_settled },
	{ "AttachToInstance() Destroying", test_attach_to_instance_cleans_on_destroying },
	{ "AttachToInstance() early clean", test_attach_to_instance_disconnects_if_cleaned_early },
	{ "Double-clean idempotency", test_double_clean_idempotency_and_destroy_alias },
	{ "Re-entrant Clean() safety", test_reentrant_clean_safety },
	{ "Error isolation during Clean()", test_error_in_cleanup_still_cleans_remaining_items },
	{ "Trove reusable after Clean()", test_trove_is_reusable_after_clean },
}

print(BOLD .. CYAN .. "luau-trove test suite" .. RESET .. DIM .. " (" .. #suites .. " specs)" .. RESET)
for i = 1, #suites do
	local name = suites[i][1]
	local fn = suites[i][2]
	fn()
	print("  " .. GREEN .. "PASS" .. RESET .. "  " .. name)
end
print(BOLD .. GREEN .. "ok" .. RESET .. "  all " .. #suites .. " specs passed")
