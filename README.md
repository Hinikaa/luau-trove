<div align="center">

<img src="logo.png" alt="luau-trove logo" width="110" />

<h1>luau-trove</h1>

<p>A zero-dependency LIFO cleanup janitor for Luau and Lua 5.1 — track connections, instances, promises, callbacks, and nested sub-troves in one place.</p>

[![CI](https://github.com/Hinikaa/luau-trove/actions/workflows/ci.yml/badge.svg)](https://github.com/Hinikaa/luau-trove/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-c099ff.svg)](LICENSE)
[![Lua 5.1 | Luau](https://img.shields.io/badge/Lua_5.1_|_Luau-compatible-7dcfff.svg)](#install)
[![Zero Dependencies](https://img.shields.io/badge/dependencies-zero-9ece6a.svg)](#what-is-luau-trove)

<br />

![luau-trove demo](demo.gif)

</div>

## What is luau-trove?

`luau-trove` is a single-file resource-lifetime manager (often called a **Maid** or **Trove** in the Roblox/Luau ecosystem) written in pure Lua 5.1 & Luau. You hand it anything that needs tearing down—signal connections, `Instance` objects, pending promises, cleanup callbacks, custom tables, or child sub-troves—and clean everything up in strict **reverse (LIFO)** order with one `:Clean()` call.

Key properties:

- **Automatic method inference** — `RBXScriptConnection` (`:Disconnect()`), `Instance` (`:Destroy()`), functions (called directly), and tables exposing `:Destroy()` or `:Disconnect()`.
- **Strict LIFO teardown** — later additions often depend on earlier ones, so cleanup always unwinds from last-added to first-added.
- **Scoped sub-troves (`Extend`)** — nest short-lived scopes (per-round, per-ability) inside longer-lived ones (per-player, per-session).
- **Promise & Instance binding** — cancel still-pending promises on clean (`AddPromise`), or auto-clean when an `Instance` fires `.Destroying` (`AttachToInstance`).
- **Idempotent & reusable** — calling `:Clean()` twice or re-entrantly is a safe no-op, and the trove empties itself ready for reuse.

## Install

Drop [`Trove.lua`](Trove.lua) anywhere in your project (Roblox Studio, Rojo, Lune, or standard Lua 5.1 / LuaJIT) and `require` it:

```lua
local Trove = require(path.to.Trove)
```

To run the test suite locally under both `lua5.1` and `luajit`:

```sh
git clone https://github.com/Hinikaa/luau-trove.git
cd luau-trove
make test
```

## Quick tour

```lua
local Trove = require("Trove")

local sessionTrove = Trove.new()

-- Wrap connections directly with :Connect()
sessionTrove:Connect(workspace.ChildAdded, function(child)
	print("Added:", child.Name)
end)

-- Track instances, functions, and custom objects (returns the added item)
local part = sessionTrove:Add(Instance.new("Part"))
sessionTrove:Add(function()
	print("tearing down session state")
end)

-- Cancel a pending promise if the trove cleans before it settles
sessionTrove:AddPromise(fetchPlayerProfileAsync(player))

-- Scope a shorter lifetime inside the parent trove
local roundTrove = sessionTrove:Extend()
roundTrove:Add(function()
	print("round ended")
end)

-- Auto-clean everything when an instance is destroyed
sessionTrove:AttachToInstance(player)

-- Or tear down manually at any time (LIFO order, idempotent)
sessionTrove:Clean()
```

## API reference

| Method | Signature | Description |
| :--- | :--- | :--- |
| `Trove.new` | `Trove.new()` | Creates a new empty `Trove`. |
| `Add` | `trove:Add(obj, cleanupMethod?)` | Tracks `obj` and returns it. Infers cleanup (`RBXScriptConnection` -> `Disconnect`, `Instance` -> `Destroy`, `function` -> direct call, table -> `:Destroy()` or `:Disconnect()`), or uses an explicit method name or `function(obj)`. |
| `Connect` | `trove:Connect(signal, fn)` | Connects `fn` to `signal:Connect(fn)`, tracks the connection, and returns it. |
| `AddPromise` | `trove:AddPromise(promise)` | Cancels `promise` on `:Clean()` if still `"Started"`; auto-detaches via `:finally()` if available. Returns `promise`. |
| `AttachToInstance` | `trove:AttachToInstance(inst)` | Connects to `inst.Destroying` to trigger `trove:Clean()` automatically. Returns the connection. |
| `Extend` | `trove:Extend()` | Creates and tracks a child sub-trove that cleans automatically in LIFO order when the parent cleans. |
| `Remove` | `trove:Remove(obj, clean?)` | Untracks `obj`. Runs cleanup immediately by default (`clean ~= false`); pass `false` to detach without cleaning. Returns `true` if found. |
| `Detach` | `trove:Detach(obj)` | Alias for `trove:Remove(obj, false)`. Untracks `obj` without calling its cleanup method. |
| `Size` | `trove:Size()` | Returns the number of currently tracked items (including sub-troves). |
| `Clean` / `Destroy` | `trove:Clean()` / `trove:Destroy()` | Tears down all tracked items in reverse (LIFO) order and resets the trove for reuse. Idempotent and re-entrancy safe. |

## What luau-trove doesn't do

- **No Roblox-only global assumptions** — `typeof`, `task`, and `game` are never required at load time, so the module runs identically in plain Lua 5.1, LuaJIT, Lune, and Roblox Luau.
- **No Luau-only syntax in source** — type annotations live in comments rather than inline Luau syntax so `lua5.1` and `luajit` execute `Trove.lua` without a transpiler.
- **No silent swallowing of cleanup errors** — if a cleanup callback throws, remaining items still finish cleaning up before the first error is re-raised.

## How it compares

| Feature | `luau-trove` | Typical Roblox Maid | `sleitnick/Trove` |
| :--- | :---: | :---: | :---: |
| Pure Lua 5.1 + LuaJIT + Luau | Yes | No (Roblox globals) | Partial (Luau types) |
| Strict LIFO teardown | Yes | Usually unordered | Yes |
| `Extend()` sub-troves | Yes | No | Yes |
| `AddPromise()` & `AttachToInstance()` | Yes | Manual | Yes |
| Re-entrant & error-isolated `Clean()` | Yes | Rare | Partial |
| Zero external dependencies | Yes | Yes | Yes |

## Under the hood

- **Snapshot-then-unwind cleanup**: `Clean()` sets a `_cleaning` guard, swaps `self._items` to a fresh empty table before iterating backwards from `#items` to `1`, and wraps each cleanup call in `pcall`. That guarantees double-cleans and re-entrant `Clean()` calls are no-ops, items added during teardown start clean in the next lifecycle, and a single failing destructor never leaks earlier resources.
- **Unified item list**: `Extend()` registers the child trove via `self:Add(sub, "Clean")`, so sub-troves participate in strict LIFO ordering, are counted by `Size()`, and can be detached or removed like any other tracked resource.
- **Portable runtime guards**: `typeof` is checked dynamically (`if typeof and typeof(obj) == ...`), allowing Roblox `Instance` and `RBXScriptConnection` inference while staying 100% valid Lua 5.1.

## License

MIT — see [`LICENSE`](LICENSE).
