local map = vim.keymap.set

map("n", "<Esc>", "<cmd>nohlsearch<CR>", { desc = "Clear search highlight" })

map("n", "<leader>e", "<cmd>Neotree toggle<CR>", { desc = "Toggle explorer" })
map("n", "<leader>E", "<cmd>Neotree reveal<CR>", { desc = "Reveal current file" })

map("n", "<leader>ff", "<cmd>Pick files<CR>", { desc = "Find files" })
map("n", "<leader>fg", "<cmd>Pick grep_live<CR>", { desc = "Live grep" })
map("n", "<leader>fb", "<cmd>Pick buffers<CR>", { desc = "Buffers" })
map("n", "<leader>fh", "<cmd>Pick help<CR>", { desc = "Help tags" })
map("n", "<leader>fr", "<cmd>Pick resume<CR>", { desc = "Resume picker" })
