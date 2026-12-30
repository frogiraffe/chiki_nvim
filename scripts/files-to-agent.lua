-- nvim --clean -l files-to-agent.lua FILE...: names the files in the prompt of the agent beside, by the
-- rules of lua/config/agent-send.lua (never while it asks something, and Enter stays yours).
local here = debug.getinfo(1, "S").source:sub(2)
package.path = vim.fn.fnamemodify(here, ":p:h:h") .. "/lua/?.lua;" .. package.path
vim.notify = function(message) vim.system({ "tmux", "display", "-l", "-t", vim.env.TMUX_PANE or "", message }):wait() end
os.exit(require("config.agent-send").files(_G.arg) and 0 or 1)
