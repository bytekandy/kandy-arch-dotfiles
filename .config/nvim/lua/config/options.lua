local opt = vim.opt

opt.number = true             -- absolute line numbers
opt.relativenumber = true     -- relative line numbers

opt.tabstop = 3               -- tab width
opt.shiftwidth = 4            -- indent width
opt.softtabstop = 4           -- editing tab width
opt.expandtab = true          -- tabs -> spaces
opt.smartindent = true        -- smart auto-indent

opt.clipboard = "unnamedplus" -- system clipboard (wl-clipboard)

-- Detect if we are in an SSH session
if vim.env.SSH_CLIENT ~= nil or vim.env.SSH_TTY ~= nil then
    vim.g.clipboard = {
        name = 'OSC 52',
        copy = {
            ['+'] = require('vim.ui.clipboard.osc52').copy('+'),
            ['*'] = require('vim.ui.clipboard.osc52').copy('*'),
        },
        paste = {
            ['+'] = require('vim.ui.clipboard.osc52').paste('+'),
            ['*'] = require('vim.ui.clipboard.osc52').paste('*'),
        },
    }
end

opt.hlsearch = false     -- don't keep matches highlighted

opt.ignorecase = true    -- case-insensitive search
opt.smartcase = true     -- unless uppercase used

opt.cursorline = true    -- highlight current line
opt.signcolumn = "yes"   -- always show sign column
opt.termguicolors = true -- true color support

opt.splitbelow = true    -- horizontal splits below
opt.splitright = true    -- vertical splits right

opt.undofile = true      -- persistent undo history
opt.swapfile = false     -- no .swp files

opt.updatetime = 250     -- faster updates

opt.mouse = "a"          -- enable mouse support

opt.scrolloff = 8        -- keep 8 lines visible around cursor

opt.wrap = false         -- disable line wrapping

opt.list = true          -- show invisible characters
opt.listchars = {
    tab = "→ ",
    trail = "·",
    nbsp = "␣",
}
