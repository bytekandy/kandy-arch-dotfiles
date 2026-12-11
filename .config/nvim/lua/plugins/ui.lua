return {
    -- nvim-notify
    {
        "rcarriga/nvim-notify",
        opts = {
            background_colour = "#000000",
            timeout = 2500,
            render = "minimal",
            stages = "static",
            top_down = false,
        },
        config = function(_, opts)
            local notify = require("notify")
            notify.setup(opts)
            vim.notify = notify
        end
    },

    -- lualine.nvim
    {
        "nvim-lualine/lualine.nvim",
        dependencies = { "nvim-tree/nvim-web-devicons" },
        config = function()
            require("lualine").setup({
                options = {
                    theme = require("config.theme").lualine_theme(),
                    component_separators = { left = "│", right = "│" },
                    section_separators = { left = "", right = "" },
                    globalstatus = true,
                    disabled_filetypes = { statusline = { "alpha" } },
                },
            })
        end
    },

    -- bufferline.nvim
    {
        "akinsho/bufferline.nvim",
        version = "*",
        dependencies = "nvim-tree/nvim-web-devicons",
        config = function()
            require("bufferline").setup(require("config.theme").bufferline_config())

            -- Bufferline Keymaps
            vim.keymap.set("n", "]b", "<Cmd>BufferLineCycleNext<CR>", { desc = "Next buffer" })
            vim.keymap.set("n", "[b", "<Cmd>BufferLineCyclePrev<CR>", { desc = "Previous buffer" })
            vim.keymap.set("n", "<leader>x", "<Cmd>bdelete<CR>", { desc = "Close current buffer" })
        end
    },

    -- mini.indentscope
    {
        "echasnovski/mini.indentscope",
        version = "*",
        config = function()
            require("mini.indentscope").setup({
                symbol = "│",
                options = { try_as_border = true },
            })

            -- Force indentscope off for dashboards and tool windows
            vim.api.nvim_create_autocmd("FileType", {
                pattern = { "alpha", "toggleterm", "fzf" },
                callback = function()
                    vim.b.miniindentscope_disable = true
                end,
            })
        end
    },

    -- alpha-nvim
    {
        "goolord/alpha-nvim",
        event = "VimEnter",
        dependencies = { "nvim-tree/nvim-web-devicons" },
        config = function()
            local alpha = require("alpha")
            local dashboard = require("alpha.themes.dashboard")

            -- Logo Design
            dashboard.section.header.val = {
                [[██╗   ██╗   ██████╗   ██╗   ██████╗]],
                [[██║   ██║  ██╔═══██╗  ██║   ██╔══██╗]],
                [[██║   ██║  ██║   ██║  ██║   ██║  ██║]],
                [[╚██╗ ██╔╝  ██║   ██║  ██║   ██║  ██║]],
                [[ ╚████╔╝   ╚██████╔╝  ██║   ██████╔╝]],
                [[  ╚═══╝     ╚═════╝   ╚═╝   ╚═════╝ ]],
            }
            dashboard.section.header.opts.hl = "Title"

            -- Clock & Date Setup

            local clock_time = {
                type = "text",
                val = os.date("%H:%M:%S"),
                opts = { position = "center", hl = "AlphaClock" },
            }
            local clock_date = {
                type = "text",
                val = os.date("%A, %B %d"),
                opts = { position = "center", hl = "AlphaClock" },
            }

            -- Quick Action Buttons
            dashboard.section.buttons.val = {
                dashboard.button("n", "  New File", "<cmd>ene <CR>"),
                dashboard.button("f", "  Find File", "<cmd>FzfLua files<CR>"),
                dashboard.button("r", "  Recent Files", "<cmd>FzfLua oldfiles<CR>"),
                dashboard.button("s", "  Restore Session",
                    "<cmd>lua pcall(require('mini.sessions').read, 'Session.vim')<CR>"),
            }
            dashboard.section.buttons.opts.hl = "Normal"
            dashboard.section.buttons.opts.hl_shortcut = "Keyword"

            dashboard.section.footer.opts.hl = "Comment"

            -- Dashboard Layout Structure
            dashboard.config.layout = {
                { type = "padding", val = 12 },
                dashboard.section.header,
                { type = "padding", val = 1 },
                clock_time,
                clock_date,
                { type = "padding", val = 4 },
                dashboard.section.buttons,
                { type = "padding", val = 3 },
                dashboard.section.footer,
            }

            -- Dynamic updates and UI cleanup for Dashboard
            vim.api.nvim_create_autocmd("User", {
                pattern = "AlphaReady",
                callback = function()
                    -- Hide tabline
                    vim.opt.showtabline = 0

                    -- Press 'q' to quit from dashboard
                    vim.keymap.set("n", "q", "<cmd>qa<CR>", {
                        buffer = true, silent = true, nowait = true, desc = "Quit Neovim"
                    })

                    -- Calculate and display startup time
                    vim.defer_fn(function()
                        local stats = require("lazy").stats()
                        local ms = string.format("%.2f", stats.startuptime)
                        dashboard.section.footer.val = "⚡ " .. stats.loaded .. " plugins in " .. ms .. "ms"
                        pcall(vim.cmd.AlphaRedraw)
                    end, 100)
                end,
            })

            -- Restore tabline when leaving the dashboard
            vim.api.nvim_create_autocmd("BufUnload", {
                buffer = 0,
                callback = function()
                    vim.opt.showtabline = 2
                end,
            })

            alpha.setup(dashboard.config)
        end
    },
}
