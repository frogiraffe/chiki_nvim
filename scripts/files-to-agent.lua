-- nvim --clean -l files-to-agent.lua FILE...: names the files in the prompt of the agent beside, by the
-- rules of lua/config/agent-send.lua (never while it asks something, and Enter stays yours).
local here = debug.getinfo(1, "S").source:sub(2)
package.path = vim.fn.fnamemodify(here, ":p:h:h") .. "/lua/?.lua;" .. package.path
vim.notify = function(message) vim.system({ "tmux", "display", "-l", "-t", vim.env.TMUX_PANE or "", message }):wait() end
local sent = require("config.agent-send").files(_G.arg)
if sent and vim.env.YAZI_ID then
	vim.system({ "ya", "emit", "escape", "--select" }):wait() -- what was not sent stays selected
end
os.exit(0) -- tmux told why not; as a failed task Yazi would ask about it before it closes
