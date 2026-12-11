vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1

return {
   -- mini.nvim
   {
      "echasnovski/mini.nvim",
      version = "*",
      lazy = false,
      config = function()
         require("mini.pairs").setup()
         require("mini.comment").setup()

         require("mini.sessions").setup({
            autowrite = true,
         })

         local minifiles = require("mini.files")

         local function get_dynamic_preview_width()
            local width = vim.o.columns - 50
            return math.max(30, width)
         end

         minifiles.setup({
            windows = {
               preview = true,
               width_focus = 30,
               width_nofocus = 15,
               width_preview = get_dynamic_preview_width(),
            },
         })

         vim.api.nvim_create_autocmd("VimResized", {
            callback = function()
               minifiles.config.windows.width_preview = get_dynamic_preview_width()
            end,
         })
      end,
   },

   -- fzf-lua
   {
      "ibhagwan/fzf-lua",
      dependencies = { "nvim-tree/nvim-web-devicons" },
      config = function()
         local fzf = require("fzf-lua")
         fzf.setup({ winopts = { border = "single" } })

         vim.keymap.set("n", "<leader>fg", fzf.live_grep, { desc = "Live grep" })
         vim.keymap.set("n", "<leader>fb", fzf.buffers, { desc = "Find buffers" })
      end,
   },

   -- which-key.nvim
   {
      "folke/which-key.nvim",
      event = "VeryLazy",
      opts = {
         preset = "modern",
         win = {
            border = "single",
         },
         spec = {
            { "<leader>w", group = "windows" },
            { "<leader>o", group = "open" },
            { "<leader>s", group = "sessions" },
         },
      },
   },

   -- harpoon
   {
      "ThePrimeagen/harpoon",
      branch = "harpoon2",
      dependencies = { "nvim-lua/plenary.nvim" },
      config = function()
         local harpoon = require("harpoon")
         harpoon:setup()
      end,
   },

   -- nvim-treesitter
   {
      "nvim-treesitter/nvim-treesitter",
      lazy = false,
      priority = 50,
      build = ":TSUpdate",
      config = function()
         local status_ok, treesitter = pcall(require, "nvim-treesitter.configs")

         if not status_ok then
            return
         end

         treesitter.setup({
            ensure_installed = {
               "c",
               "cpp",
               "python",
               "java",
               "lua",
               "vim",
               "vimdoc",
               "markdown",
               "markdown_inline",
               "bash",
               "json",
               "html",
               "css",
               "javascript",
               "typescript",
               "solidity",
            },
            auto_install = true,
            highlight = { enable = true },
         })
      end,
   },

   -- markview.nvim
   {
      "OXY2DEV/markview.nvim",
      lazy = false,
      priority = 49,
      dependencies = {
         "nvim-tree/nvim-web-devicons",
      },
      opts = {
         preview = {
            icon_provider = "devicons",
            filetypes = { "markdown" },
            hybrid_modes = { "n" },
            linewise_hybrid_mode = true,
         },
         latex = {
            enable = false,
         },
      },
   },

   -- conform.nvim
   {
      "stevearc/conform.nvim",
      event = { "BufWritePre" },
      cmd = { "ConformInfo" },
      keys = {
         {
            "<leader>mp",
            function()
               require("conform").format({ async = true, lsp_fallback = true })
            end,
            mode = "",
            desc = "Format buffer",
         },
      },
      opts = {
         formatters_by_ft = {
            c = { "clang-format" },
            cpp = { "clang-format" },
            python = { "black" },
            lua = { "stylua" },
            java = { "google-java-format" },
            bash = { "shfmt" },
            sh = { "shfmt" },
            html = { "prettier" },
            css = { "prettier" },
            javascript = { "prettier" },
            typescript = { "prettier" },
            json = { "prettier" },
            markdown = { "prettier" },
            solidity = { "forge_fmt" },
         },
         formatters = {
            stylua = {
               prepend_args = { "--indent-type", "Spaces", "--indent-width", "3" },
            },
            shfmt = {
               prepend_args = { "-i", "3" },
            },
            prettier = {
               prepend_args = { "--tab-width", "3" },
            },
            ["clang-format"] = {
               prepend_args = { "--style={BasedOnStyle: LLVM, IndentWidth: 3, UseTab: Never}" },
            },
         },
         format_on_save = {
            timeout_ms = 500,
            lsp_fallback = true,
         },
      },
   },

   -- gitsigns.nvim
   {
      "lewis6991/gitsigns.nvim",
      config = function()
         require("gitsigns").setup({
            signs = {
               add = { text = "│" },
               change = { text = "│" },
               delete = { text = "_" },
               topdelete = { text = "‾" },
               changedelete = { text = "~" },
            },
         })
      end,
   },

   -- toggleterm.nvim
   {
      "akinsho/toggleterm.nvim",
      version = "*",
      config = function()
         local toggleterm = require("toggleterm")

         toggleterm.setup({
            size = 15,
            open_mapping = [[<C-_>]],
            hide_numbers = true,
            shade_terminals = true,
            shading_factor = -30,
            start_in_insert = true,
            direction = "horizontal",
         })

         vim.api.nvim_create_autocmd("TermOpen", {
            pattern = "term://*",
            callback = function()
               local opts = { buffer = 0 }
               vim.keymap.set("t", "<esc>", [[<C-\><C-n><Cmd>wincmd k<CR>]], opts)
               vim.keymap.set("n", "t", "a", opts)
            end,
         })
      end,
   },

   -- undotree
   {
      "mbbill/undotree",
      config = function()
         vim.keymap.set("n", "<leader>u", vim.cmd.UndotreeToggle, { desc = "Toggle Undotree" })

         vim.opt.undofile = true
         vim.opt.undodir = os.getenv("HOME") .. "/.cache/nvim/undodir"
      end,
   },

   -- obsidian.nvim (disabled for now)
   {
      "epwalsh/obsidian.nvim",
      enabled = false,
      version = "*",
      lazy = true,
      event = {
         "BufReadPre *.md",
         "BufNewFile *.md",
      },
      dependencies = {
         "nvim-lua/plenary.nvim",
      },
      opts = {
         workspaces = {
            {
               name = "vault",
               path = "~/obsidian_vault",
            },
         },
         picker = {
            name = "fzf-lua",
         },
         ui = {
            enable = false,
         },
      },
      config = function(_, opts)
         require("obsidian").setup(opts)

         vim.keymap.set("n", "<leader>nn", "<cmd>ObsidianNew<CR>", { desc = "New Obsidian Note" })
         vim.keymap.set("n", "<leader>ns", "<cmd>ObsidianSearch<CR>", { desc = "Search Obsidian" })
         vim.keymap.set("n", "<leader>nq", "<cmd>ObsidianQuickSwitch<CR>", { desc = "Quick Switch Notes" })
         vim.keymap.set("n", "<leader>nl", "<cmd>ObsidianLink<CR>", { desc = "Link Text to Note" })
      end,
   },
}
