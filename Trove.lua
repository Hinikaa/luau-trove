-- Cleanup/janitor for connections, instances, and callbacks. Tracks
-- anything with a Destroy/Disconnect method, or a plain function, and
-- cleans everything up in one call -- the pattern usually called a
-- "Maid" or "Trove" in the Roblox community.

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
	elseif method then
		obj[method](obj)
	end
end

function Trove.new()
	return setmetatable({ _items = {}, _extensions = {} }, Trove)
end

--- Tracks obj for cleanup. If cleanupMethod is omitted, it's inferred:
--- RBXScriptConnection -> Disconnect, Instance -> Destroy, function ->
--- called directly, table with :Destroy() or :Disconnect() -> that method.
--- Returns obj so Add can wrap a constructor call inline.
function Trove:Add(obj, cleanupMethod)
	local method = cleanupMethod or infer_cleanup(obj)
	if not method then
		error("Trove:Add could not infer a cleanup method for this object; pass one explicitly", 2)
	end
	table.insert(self._items, { obj = obj, method = method })
	return obj
end

--- Cleans up and untracks a specific object immediately, without waiting
--- for Clean(). No-op if obj isn't tracked.
function Trove:Remove(obj)
	for i = #self._items, 1, -1 do
		if self._items[i].obj == obj then
			local item = table.remove(self._items, i)
			run_cleanup(item.obj, item.method)
			return true
		end
	end
	return false
end

--- Creates a sub-trove whose Clean() is called automatically when this
--- trove cleans -- for scoping a batch of cleanup to a shorter lifetime
--- nested inside a longer one (a per-round trove inside a per-game trove).
function Trove:Extend()
	local sub = Trove.new()
	table.insert(self._extensions, sub)
	return sub
end

--- Cleans up every tracked object and extension, in reverse order (LIFO:
--- the last thing added is the first thing torn down, since later
--- additions are more likely to depend on earlier ones), then clears the
--- trove so it can be reused.
function Trove:Clean()
	for i = #self._extensions, 1, -1 do
		self._extensions[i]:Clean()
	end
	self._extensions = {}

	for i = #self._items, 1, -1 do
		local item = self._items[i]
		run_cleanup(item.obj, item.method)
	end
	self._items = {}
end

Trove.Destroy = Trove.Clean

return Trove
