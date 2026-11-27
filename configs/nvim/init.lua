-- Make user-level tools available before plugins and LSP start.
local extra_paths = {
  vim.fn.expand("~/.local/bin"),
  vim.fn.expand("~/go/bin"),
}

local path_entries = {}
for entry in (vim.env.PATH or ""):gmatch("[^:]+") do
  table.insert(path_entries, entry)
end
for _, dir in ipairs(extra_paths) do
  if vim.fn.isdirectory(dir) == 1 and not vim.tbl_contains(path_entries, dir) then
    table.insert(path_entries, 1, dir)
  end
end
vim.env.PATH = table.concat(path_entries, ":")

require("config.options")
require("config.keymaps")
require("config.lazy")
require("config.lsp")
