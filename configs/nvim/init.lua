-- Make user-level tools available before plugins and LSP start.
local extra_paths = {
  vim.fn.expand("~/.local/bin"),
  vim.fn.expand("~/go/bin"),
}

for _, dir in ipairs(extra_paths) do
  if vim.fn.isdirectory(dir) == 1 and not vim.env.PATH:find(dir, 1, true) then
    vim.env.PATH = dir .. ":" .. vim.env.PATH
  end
end

require("config.options")
require("config.keymaps")
require("config.lazy")
require("config.lsp")
