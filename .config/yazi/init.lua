-- Linemode "size_dirs": human readable size for files and for folders.
-- Folder sizes come from the dir-sizes plugin; until they arrive a folder shows "-".
function Linemode:size_dirs()
	local file = self._file
	local size = file:size()
	if not size and file.cha.is_dir then
		size = DIR_SIZES and DIR_SIZES[tostring(file.url)]
	end
	return size and ya.readable_size(size) or "-"
end

-- On every folder change: pick that folder's remembered sort, and refresh the folder sizes.
ps.sub("cd", function()
	ya.emit("plugin", { "folder-sort", "apply" })
	ya.emit("plugin", { "dir-sizes" })
end)
ya.emit("plugin", { "folder-sort", "apply" })
ya.emit("plugin", { "dir-sizes" })
