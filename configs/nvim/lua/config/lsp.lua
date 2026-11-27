-- Generic LSP. Servers are opt-in; add names here when you want a language.
-- Configs come from nvim-lspconfig, e.g.:
--   vim.lsp.enable({ "lua_ls", "pyright", "clangd", "gopls" })
local servers = {}

vim.lsp.enable(servers)

vim.diagnostic.config({
  severity_sort = true,
  virtual_text = { spacing = 4, prefix = "●" },
  float = { border = "rounded", source = true },
})

vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if client and client:supports_method("textDocument/completion") then
      vim.lsp.completion.enable(true, client.id, ev.buf, { autotrigger = true })
    end
  end,
})
