return {
    -- Java specific setup
    {
        "nvim-java/nvim-java",
        dependencies = {
            "neovim/nvim-lspconfig",
        },
        config = function()
            require('java').setup()
            vim.lsp.config("jdtls", {})
            vim.lsp.enable("jdtls")
        end,
    }
}
