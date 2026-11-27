return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      require("nvim-treesitter").setup()

      -- Parser installs/updates need tree-sitter-cli 0.26.1+ and a C compiler.
      -- Install parsers with :TSInstall <language>.
      local group = vim.api.nvim_create_augroup("TreesitterHighlight", { clear = true })
      vim.api.nvim_create_autocmd("FileType", {
        group = group,
        callback = function()
          pcall(vim.treesitter.start)
        end,
      })
    end,
  },
}
