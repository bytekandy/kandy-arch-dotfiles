--- Sort every folder newest first, but remember the sort you picked for a folder.
---
--- yazi keeps one sort per tab, so this plugin applies a sort whenever you enter a folder:
--- the one you saved for it, or the default below. Run from keymap.toml:
---   plugin folder-sort -- apply            (done on every cd by init.lua)
---   plugin folder-sort -- <by> <yes|no>    sort by <by>, reverse yes or no, and remember it for this folder
---   plugin folder-sort -- reset            forget this folder, back to the default
--- Saved sorts live in $XDG_STATE_HOME/yazi/folder-sort, one "path<TAB>by<TAB>reverse" per line.

local DEFAULT = { by = "mtime", reverse = "yes" }   -- latest first, same as sort_by in yazi.toml

local state_home = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
local FILE = state_home .. "/yazi/folder-sort"

local get_cwd = ya.sync(function() return tostring(cx.active.current.cwd) end)

local function load()
	local map = {}
	local f = io.open(FILE, "r")
	if not f then return map end
	for line in f:lines() do
		local path, by, reverse = line:match("^(.-)\t(%a+)\t(%a+)$")
		if path then map[path] = { by = by, reverse = reverse } end
	end
	f:close()
	return map
end

local function save(map)
	os.execute('mkdir -p "' .. state_home .. '/yazi"')
	local tmp = FILE .. ".tmp"
	local f = assert(io.open(tmp, "w"))
	for path, s in pairs(map) do f:write(path, "\t", s.by, "\t", s.reverse, "\n") end
	f:close()
	os.rename(tmp, FILE)
end

local function apply(s)
	ya.emit("sort", { s.by, reverse = s.reverse })
end

return {
	entry = function(_, job)
		local cwd = get_cwd()
		local what = job.args[1]

		if what == "apply" or what == nil then
			apply(load()[cwd] or DEFAULT)
		elseif what == "reset" then
			local map = load()
			map[cwd] = nil
			save(map)
			apply(DEFAULT)
		else
			local s = { by = what, reverse = job.args[2] == "yes" and "yes" or "no" }
			local map = load()
			map[cwd] = s
			save(map)
			apply(s)
		end
	end,
}
