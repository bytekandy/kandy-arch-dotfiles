return {
	-- mason.nvim
	{
		"williamboman/mason.nvim",
		dependencies = {
			"williamboman/mason-lspconfig.nvim",
			"neovim/nvim-lspconfig",
			"hrsh7th/cmp-nvim-lsp",
		},
		config = function()
			require("mason").setup({ ui = { border = "single" } })

			require("mason-lspconfig").setup({
				ensure_installed = {
					"lua_ls",
					"pyright",
					"ts_ls",
					"solidity_ls_nomicfoundation",
					"clangd",
				},
			})

			local capabilities = require("cmp_nvim_lsp").default_capabilities()

			vim.lsp.config("*", {
				capabilities = capabilities,
			})

			-- lua_ls
			vim.lsp.config("lua_ls", {
				settings = { Lua = { diagnostics = { globals = { "vim" } } } },
			})
			vim.lsp.enable("lua_ls")

			-- pyright
			vim.lsp.config("pyright", {
				settings = {
					python = {
						analysis = {
							typeCheckingMode = "off",
							reportMissingImports = false,
						},
					},
				},
			})
			vim.lsp.enable("pyright")

			-- clangd
			vim.lsp.config("clangd", {
				cmd = { "clangd", "--background-index", "--clang-tidy" },
			})
			vim.lsp.enable("clangd")

			-- html
			vim.lsp.config("html", {})
			vim.lsp.enable("html")

			-- cssls
			vim.lsp.config("cssls", {})
			vim.lsp.enable("cssls")

			-- emmet_ls
			vim.lsp.config("emmet_ls", {
				filetypes = { "html", "css", "javascript", "typescriptreact" },
			})
			vim.lsp.enable("emmet_ls")

			-- ts_ls
			vim.lsp.config("ts_ls", {})
			vim.lsp.enable("ts_ls")

			-- solidity_ls_nomicfoundation
			vim.lsp.config("solidity_ls_nomicfoundation", {})
			vim.lsp.enable("solidity_ls_nomicfoundation")

			-- Global LSP Keymaps
			vim.api.nvim_create_autocmd("LspAttach", {
				callback = function(args)
					local opts = { buffer = args.buf }
					vim.keymap.set("n", "K", vim.lsp.buf.hover, opts)
					vim.keymap.set("n", "gd", vim.lsp.buf.definition, opts)
					vim.keymap.set("n", "gr", vim.lsp.buf.references, opts)
					vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, opts)
					vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename, opts)
				end,
			})
		end,
	},

	-- nvim-cmp
	{
		"hrsh7th/nvim-cmp",
		dependencies = {
			"hrsh7th/cmp-nvim-lsp",
			"hrsh7th/cmp-nvim-lua",
			"hrsh7th/cmp-buffer",
			"hrsh7th/cmp-path",
			"L3MON4D3/LuaSnip",
			"saadparwaiz1/cmp_luasnip",
		},
		config = function()
			local cmp = require("cmp")
			cmp.setup({
				window = {
					completion = cmp.config.window.bordered({ border = "single" }),
					documentation = cmp.config.window.bordered({ border = "single" }),
				},
				snippet = {
					expand = function(args)
						require("luasnip").lsp_expand(args.body)
					end,
				},
				mapping = cmp.mapping.preset.insert({
					["<C-Space>"] = cmp.mapping.complete(),
					["<CR>"] = cmp.mapping.confirm({ select = true }),
					["<Tab>"] = cmp.mapping.select_next_item(),
					["<S-Tab>"] = cmp.mapping.select_prev_item(),
				}),
				sources = cmp.config.sources({
					{ name = "nvim_lsp" },
					{ name = "nvim_lua" },
					{ name = "luasnip" },
					{ name = "buffer" },
					{ name = "path" },
				}),
			})
		end,
	},
}
