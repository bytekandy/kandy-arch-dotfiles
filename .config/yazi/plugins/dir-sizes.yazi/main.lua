--- Folder sizes for the "size_dirs" linemode (init.lua).
--- yazi only computes folder sizes when sorting by size, so this asks du once per folder you enter
--- and puts the results in a cache that the linemode reads. Entries refresh after 2 minutes.

local get_cwd = ya.sync(function() return tostring(cx.active.current.cwd) end)

local store = ya.sync(function(_, cwd, sizes)
	DIR_SIZES = DIR_SIZES or {}
	DIR_SIZES_AT = DIR_SIZES_AT or {}
	for path, size in pairs(sizes) do DIR_SIZES[path] = size end
	DIR_SIZES_AT[cwd] = os.time()
	ui.render()
end)

local fresh = ya.sync(function(_, cwd)
	return DIR_SIZES_AT and DIR_SIZES_AT[cwd] and os.time() - DIR_SIZES_AT[cwd] < 120
end)

return {
	entry = function()
		local cwd = get_cwd()
		if fresh(cwd) then return end

		-- timeout keeps a huge folder (like ~) from running forever; whatever du printed by then is kept
		local out = Command("timeout"):arg({ "20", "du", "-b", "-x", "--max-depth=1", "--", cwd })
			:stdout(Command.PIPED):stderr(Command.NULL):output()
		if not out then return end

		local sizes = {}
		for line in out.stdout:gmatch("[^\n]+") do
			local size, path = line:match("^(%d+)%s+(.+)$")
			if size and path ~= cwd then sizes[path] = tonumber(size) end
		end
		store(cwd, sizes)
	end,
}
