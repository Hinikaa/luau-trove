-- Cleanup/janitor for connections, instances, promises, sub-troves, and
-- callbacks. Tracks anything with a Destroy/Disconnect method, a plain
-- function, or an explicit cleanup method, and tears everything down in
-- reverse (LIFO) order in one call.
--
-- Compatible with both Lua 5.1 / LuaJIT and Luau.

local Trove = {}
Trove.__index = Trove

local function infer_cleanup(obj)
	if typeof and typeof(obj) == "RBXScriptConnection" then
		return "Disconnect"
	end
	if typeof and typeof(obj) == "Instance" then
		return "Destroy"
	end
	if type(obj) == "function" then
		return "call"
	end
	if type(obj) == "table" then
		if type(obj.Destroy) == "function" then
			return "Destroy"
		end
		if type(obj.Disconnect) == "function" then
			return "Disconnect"
		end
	end
	return nil
end

local function run_cleanup(obj, method)
	if method == "call" then
		obj()
	elseif type(method) == "function" then
		method(obj)
	elseif method then
		obj[method](obj)
	end
end

--- Creates a new empty Trove.
-- @return Trove
function Trove.new()
	return setmetatable({
		_items = {},
		_cleaning = false,
	}, Trove)
end

--- Tracks obj for cleanup. If cleanupMethod is omitted, it is inferred:
--- RBXScriptConnection -> Disconnect, Instance -> Destroy, function ->
--- called directly, table with :Destroy() or :Disconnect() -> that method.
--- cleanupMethod may also be a method name string or a custom function(obj).
--- Returns obj so Add can wrap a constructor call inline.
function Trove:Add(obj, cleanupMethod)
	if obj == nil then
		error("Trove:Add cannot track nil", 2)
	end
	local method = cleanupMethod or infer_cleanup(obj)
	if not method then
		error("Trove:Add could not infer a cleanup method for this object; pass one explicitly", 2)
	end
	table.insert(self._items, { obj = obj, method = method })
	return obj
end

--- Connects fn to signal and tracks the resulting connection in this trove.
--- Returns the connection object.
function Trove:Connect(signal, fn)
	if signal == nil then
		error("Trove:Connect expected a signal, got nil", 2)
	end
	if type(fn) ~= "function" then
		error("Trove:Connect expected a callback function", 2)
	end
	local conn
	if type(signal.Connect) == "function" then
		conn = signal:Connect(fn)
	elseif type(signal.connect) == "function" then
		conn = signal:connect(fn)
	else
		error("Trove:Connect expected signal to have a :Connect() method", 2)
	end
	return self:Add(conn)
end

--- Tracks a promise and cancels it on Clean() if it is still pending.
--- Automatically detaches the promise once it settles when :finally() is
--- available. Returns the promise.
function Trove:AddPromise(promise)
	if promise == nil or (type(promise) ~= "table" and type(promise) ~= "userdata") then
		error("Trove:AddPromise expected a promise object", 2)
	end
	if type(promise.getStatus) == "function" and promise:getStatus() ~= "Started" then
		return promise
	end

	local cancelMethod
	if type(promise.cancel) == "function" then
		cancelMethod = "cancel"
	elseif type(promise.Cancel) == "function" then
		cancelMethod = "Cancel"
	else
		error("Trove:AddPromise expected promise to have a :cancel() or :Cancel() method", 2)
	end

	self:Add(promise, function(p)
		if type(p.getStatus) == "function" then
			if p:getStatus() == "Started" then
				p[cancelMethod](p)
			end
		else
			p[cancelMethod](p)
		end
	end)

	if type(promise.finally) == "function" then
		promise:finally(function()
			self:Detach(promise)
		end)
	end

	return promise
end

--- Attaches this trove to an instance's Destroying signal so that Clean()
--- runs automatically when the instance is destroyed. Returns the connection.
function Trove:AttachToInstance(inst)
	if inst == nil or (type(inst) ~= "table" and type(inst) ~= "userdata") then
		error("Trove:AttachToInstance expected an instance", 2)
	end
	local destroying = inst.Destroying
	if destroying == nil or (type(destroying.Connect) ~= "function" and type(destroying.connect) ~= "function") then
		error("Trove:AttachToInstance expected an instance with a .Destroying signal", 2)
	end
	return self:Connect(destroying, function()
		self:Clean()
	end)
end

--- Untracks a specific object. By default (clean == nil or clean == true),
--- runs cleanup immediately before returning. Pass clean = false (or use
--- Detach) to untrack without running cleanup. Returns true if found.
function Trove:Remove(obj, clean)
	for i = #self._items, 1, -1 do
		if self._items[i].obj == obj then
			local item = table.remove(self._items, i)
			if clean ~= false then
				run_cleanup(item.obj, item.method)
			end
			return true
		end
	end
	return false
end

--- Untracks a specific object without running its cleanup method.
--- Returns true if the object was tracked and detached.
function Trove:Detach(obj)
	return self:Remove(obj, false)
end

--- Creates a child sub-trove whose Clean() is called automatically when
--- this trove cleans, in LIFO order relative to other tracked items.
function Trove:Extend()
	local sub = Trove.new()
	return self:Add(sub, "Clean")
end

--- Returns the number of items currently tracked by this trove.
function Trove:Size()
	return #self._items
end

--- Cleans up every tracked object and sub-trove in reverse (LIFO) order,
--- then clears the trove so it can be reused. Safe to call multiple times
--- (idempotent) or re-entrantly from inside a cleanup callback.
function Trove:Clean()
	if self._cleaning then
		return
	end
	self._cleaning = true

	local items = self._items
	self._items = {}

	local firstErr = nil
	for i = #items, 1, -1 do
		local item = items[i]
		local ok, err = pcall(run_cleanup, item.obj, item.method)
		if not ok and not firstErr then
			firstErr = err
		end
	end

	self._cleaning = false
	if firstErr ~= nil then
		error(firstErr, 0)
	end
end

Trove.Destroy = Trove.Clean

return Trove
