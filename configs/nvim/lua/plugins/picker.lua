return {
  {
    "nvim-mini/mini.pick",
    version = false,
    cmd = "Pick",
    config = function()
      require("mini.pick").setup()
    end,
  },
}
