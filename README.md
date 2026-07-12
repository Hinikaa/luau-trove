# luau-trove

Cleanup/janitor for connections, instances, and callbacks -- the pattern
usually called a "Maid" or "Trove" in the Roblox community.

## Overview

Track anything that needs tearing down -- a signal connection, an
`Instance`, a plain cleanup function, or a table with its own `:Destroy`
or `:Disconnect` method -- and clean it all up in one call, in reverse
order (last added, first torn down, since later additions are more
likely to depend on earlier ones).

```lua
local Trove = require(path.to.Trove)

local trove = Trove.new()
trove:Add(workspace.ChildAdded:Connect(onChildAdded))
trove:Add(someInstance)
trove:Add(function() print("custom cleanup") end)

-- later, on death/despawn/round end:
trove:Clean()
```

`Extend()` creates a sub-trove that gets cleaned up automatically when
the parent does -- useful for scoping a batch of cleanup to a shorter
lifetime nested inside a longer one (a per-round trove inside a
per-player trove, say).

## Notes

- Cleanup method inference: `RBXScriptConnection` -> `Disconnect`,
  `Instance` -> `Destroy`, function -> called directly, table with
  `:Destroy()` or `:Disconnect()` -> that method. Pass a method name
  explicitly (`trove:Add(obj, "Close")`) to override.
- `Remove(obj)` cleans up and untracks a single object immediately,
  without waiting for `Clean()`.
- A trove is reusable after `Clean()` -- it just empties itself, it
  doesn't become unusable.

## License

MIT, see `LICENSE`.
