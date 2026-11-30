-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

-- Arabic: let the terminal shape it. WezTerm (HarfBuzz + native bidi) and bicon
-- (Ghostty/Alacritty) both shape and reorder Arabic themselves; with 'arabicshape'
-- Neovim also swaps in presentation forms, and the terminal's reordering then shows
-- the wrong letter forms (missing dots, م/ص and ه/ة mix-ups).
vim.opt.arabicshape = false
