return {
    -- Live Server
    {
        "barrett-ruth/live-server.nvim",
        cmd = { "LiveServerStart", "LiveServerStop" },
        config = function()
            require("live-server").setup()

            vim.keymap.set("n", "<leader>ws", "<cmd>LiveServerStart<CR>", { desc = "Start Live Server" })
            vim.keymap.set("n", "<leader>wq", "<cmd>LiveServerStop<CR>", { desc = "Stop Live Server" })
        end
    },

    -- Auto-close and auto-rename HTML tags
    {
        "windwp/nvim-ts-autotag",
        event = { "BufReadPre", "BufNewFile" },
        config = function()
            require("nvim-ts-autotag").setup()
        end,
    },

    -- CSS Colorizer
    {
        "NvChad/nvim-colorizer.lua",
        event = { "BufReadPre", "BufNewFile" },
        config = function()
            require("colorizer").setup({
                filetypes = { "html", "css", "javascript" },
                user_default_options = { css = true, css_fn = true },
            })
        end,
    },
}
