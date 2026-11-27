return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      -- Guard against an old master-branch checkout; run :Lazy update to switch.
      local ok, treesitter = pcall(require, "nvim-treesitter")
      if ok then
        treesitter.setup()
      end

      -- Parser installs/updates need tree-sitter-cli 0.26.1+ and a C compiler.
      -- Install parsers with :TSInstall <language>.
      local group = vim.api.nvim_create_augroup("TreesitterHighlight", { clear = true })
      vim.api.nvim_create_autocmd("FileType", {
        group = group,
        callback = function(ev)
          if not vim.treesitter.highlighter.active[ev.buf] then
            pcall(vim.treesitter.start, ev.buf)
          end
        end,
      })
    end,
  },
}
