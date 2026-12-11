-- Wallpaper theme: applies the matugen colorscheme, builds the lualine theme from the same palette and
-- reloads everything (in every running nvim) when matugen/terminal-tools.py rewrites the palette.
local M = {}

local palette_file = vim.fn.stdpath("config") .. "/lua/matugen_palette.lua"

function M.palette()
    package.loaded.matugen_palette = nil
    local ok, p = pcall(require, "matugen_palette")
    if ok then return p end
    return { bg = "#000000", fg = "#e6e6e6", dim = "#b3b3b3", mute = "#808080", acc = "#c4c7c7", on = "#131313",
             line = "#444444", raised = "#1a1a1a", red = "#ff8080", green = "#80ff80", yellow = "#ffff80",
             blue = "#80a0ff", magenta = "#ff80ff", cyan = "#80ffff" }
end

function M.lualine_theme()
    local p = M.palette()
    local function mode(bg)
        return {
            a = { bg = bg, fg = p.bg, gui = "bold" },
            b = { bg = p.raised, fg = p.fg },
            c = { bg = "NONE", fg = p.dim },
        }
    end
    local inactive = { bg = "NONE", fg = p.mute }
    return {
        normal = { a = { bg = p.acc, fg = p.on, gui = "bold" }, b = { bg = p.raised, fg = p.fg }, c = { bg = "NONE", fg = p.dim } },
        insert = mode(p.green),
        visual = mode(p.magenta),
        replace = mode(p.red),
        command = mode(p.yellow),
        inactive = { a = inactive, b = inactive, c = inactive },
    }
end

-- bufferline paints its own groups on every ColorScheme event, so its colors are passed in as options
function M.bufferline_config()
    local p = M.palette()
    local bufferline = require("bufferline")
    return {
        options = {
            style_preset = bufferline.style_preset.minimal,
            show_buffer_close_icons = false,
            show_close_icon = false,
            always_show_bufferline = true,
            separator_style = "thin",
            indicator = { style = "underline" },
            offsets = {
                { filetype = "minifiles", text = "Explorer", text_align = "left", separator = true },
            },
        },
        highlights = {
            fill = { bg = "NONE" },
            background = { fg = p.mute, bg = "NONE" },
            buffer_visible = { fg = p.dim, bg = "NONE" },
            buffer_selected = { fg = p.fg, bg = "NONE", bold = true, italic = false, sp = p.acc },
            indicator_selected = { fg = p.acc, bg = "NONE", sp = p.acc },
            indicator_visible = { fg = "NONE", bg = "NONE" },
            separator = { fg = p.line, bg = "NONE" },
            separator_selected = { fg = p.line, bg = "NONE" },
            separator_visible = { fg = p.line, bg = "NONE" },
            modified = { fg = p.yellow, bg = "NONE" },
            modified_selected = { fg = p.yellow, bg = "NONE" },
            modified_visible = { fg = p.yellow, bg = "NONE" },
            offset_separator = { fg = p.line, bg = "NONE" },
        },
    }
end

local function apply()
    vim.cmd.colorscheme("matugen")
    vim.opt.fillchars = {
        vert = "│", vertleft = "│", vertright = "│", verthoriz = "┼",
        horiz = "─", horizup = "┴", horizdown = "┬", eob = " ",
    }
end

local function refresh_plugins()
    local okb, bufferline = pcall(require, "bufferline")
    if okb then bufferline.setup(M.bufferline_config()) end
    local ok, lualine = pcall(require, "lualine")
    if ok and lualine.get_config then
        local cfg = lualine.get_config()
        cfg.options.theme = M.lualine_theme()
        lualine.setup(cfg)
    end
end

function M.setup()
    apply()
    -- reload when the palette changes (a wallpaper change rewrites it)
    local timer = vim.uv.new_timer()
    local watcher = vim.uv.new_fs_event()
    watcher:start(palette_file, {}, function()
        timer:stop()
        timer:start(150, 0, vim.schedule_wrap(function()
            apply()
            refresh_plugins()
            vim.cmd("redraw!")
        end))
    end)
    vim.api.nvim_create_autocmd("VimLeavePre", {
        callback = function()
            watcher:stop()
            timer:stop()
        end,
    })
end

return M
