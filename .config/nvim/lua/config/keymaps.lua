-- Set space as the leader key
vim.g.mapleader = " "
vim.g.maplocalleader = " "

local keymap = vim.keymap

-- ============================================================================
-- General UI & Behavior
-- ============================================================================

-- Clear search highlights
keymap.set("n", "<leader>nh", ":nohl<CR>", { desc = "Clear search highlights" })
keymap.set("n", "<Esc>", "<cmd>nohlsearch<CR>", { desc = "Clear search highlight on Escape" })


-- ============================================================================
-- Window Management (<leader>w)
-- ============================================================================

-- Global Window Navigation
keymap.set("n", "<C-h>", "<C-w>h", { desc = "Go to left window" })
keymap.set("n", "<C-j>", "<C-w>j", { desc = "Go to lower window" })
keymap.set("n", "<C-k>", "<C-w>k", { desc = "Go to upper window" })
keymap.set("n", "<C-l>", "<C-w>l", { desc = "Go to right window" })

-- Window Splitting & Adjustment
keymap.set("n", "<leader>w=", "<C-w>=", { desc = "Equalize windows" })
keymap.set("n", "<leader>wc", "<C-w>c", { desc = "Close window" })
keymap.set("n", "<leader>wh", "<C-w>h", { desc = "Move window left" })
keymap.set("n", "<leader>wj", "<C-w>j", { desc = "Move window down" })
keymap.set("n", "<leader>wk", "<C-w>k", { desc = "Move window up" })
keymap.set("n", "<leader>wl", "<C-w>l", { desc = "Move window right" })
keymap.set("n", "<leader>ws", "<C-w>s", { desc = "Split window horizontally" })
keymap.set("n", "<leader>wv", "<C-w>v", { desc = "Split window vertically" })


-- ============================================================================
-- File Explorer (mini.files)
-- ============================================================================

keymap.set("n", "<leader>e", function()
    local minifiles = require("mini.files")
    if not minifiles.close() then
        minifiles.open(vim.api.nvim_buf_get_name(0))
    end
end, { desc = "Explorer (CWD)" })

keymap.set("n", "<leader>E", function()
    local minifiles = require("mini.files")
    if not minifiles.close() then
        minifiles.open(vim.fn.expand("~"))
    end
end, { desc = "Explorer (Home)" })


-- ============================================================================
-- Open Menu (<leader>o)
-- ============================================================================

keymap.set("n", "<leader>of", "<cmd>FzfLua files<CR>", { desc = "Find file" })
keymap.set("n", "<leader>on", "<cmd>ene<CR>", { desc = "New file" })
keymap.set("n", "<leader>or", "<cmd>FzfLua oldfiles<CR>", { desc = "Recent files" })


-- ============================================================================
-- Buffer Navigation & Harpoon
-- ============================================================================

-- Lightning-Fast Buffer Navigation (Requires bufferline.nvim)
keymap.set("n", "<S-h>", "<Cmd>BufferLineCyclePrev<CR>", { desc = "Previous buffer" })
keymap.set("n", "<S-l>", "<Cmd>BufferLineCycleNext<CR>", { desc = "Next buffer" })

-- Harpoon 2 Teleportation
keymap.set("n", "<leader>a", function() require("harpoon"):list():add() end, { desc = "Add to Harpoon" })
keymap.set("n", "<C-e>", function()
    local harpoon = require("harpoon")
    harpoon.ui:toggle_quick_menu(harpoon:list())
end, { desc = "Harpoon Menu" })
keymap.set("n", "<M-1>", function() require("harpoon"):list():select(1) end, { desc = "Harpoon 1" })
keymap.set("n", "<M-2>", function() require("harpoon"):list():select(2) end, { desc = "Harpoon 2" })
keymap.set("n", "<M-3>", function() require("harpoon"):list():select(3) end, { desc = "Harpoon 3" })
keymap.set("n", "<M-4>", function() require("harpoon"):list():select(4) end, { desc = "Harpoon 4" })


-- ============================================================================
-- Terminal Interaction (<leader>t)
-- ============================================================================

-- Note: The `<C-/>` (or `<C-_>`) toggle bind is configured directly inside
-- `lua/plugins/editor.lua` in the `toggleterm` setup block via `open_mapping`.

-- Standalone Terminal Binds
keymap.set("n", "<leader>t", function()
    local buf_dir = vim.fn.expand("%:p:h")

    if buf_dir == "" then
        buf_dir = vim.fn.getcwd()
    end

    vim.cmd("ToggleTerm dir=" .. vim.fn.fnameescape(buf_dir))
end, { desc = "Terminal (CWD)" })

keymap.set("n", "<leader>T", "<cmd>ToggleTerm dir=~<CR>", { desc = "Terminal (Home)" })

-- Smart jump to Terminal
keymap.set("n", "t", function()
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local buf = vim.api.nvim_win_get_buf(win)
        if vim.bo[buf].filetype == "toggleterm" then
            vim.api.nvim_set_current_win(win)
            vim.cmd("startinsert")
            return
        end
    end
    vim.notify("No terminal open to jump to!", vim.log.levels.WARN)
end, { desc = "Jump to open terminal and enter insert mode" })


-- ============================================================================
-- Session Management (<leader>s) - XDG Compliant
-- ============================================================================

-- Helper function to generate a safe session name based on the current directory
local function get_session_name()
    return vim.fn.getcwd():gsub("/", "_"):gsub("^_+", "")
end

keymap.set("n", "<leader>ss", function()
    local name = get_session_name()
    require("mini.sessions").write(name)
    vim.notify("Session locked in XDG vault: " .. name, "info", { title = "mini.sessions" })
end, { desc = "Save Session (XDG)" })

keymap.set("n", "<leader>sr", function()
    local name = get_session_name()
    require("mini.sessions").read(name)
end, { desc = "Restore Current Dir Session" })

keymap.set("n", "<leader>sl", function()
    require("mini.sessions").select("read")
end, { desc = "List & Select Sessions" })
