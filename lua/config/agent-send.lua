-- <leader>a: put a reference to the current lines into the prompt of the Claude Code,
-- Codex or agy pane in the same tmux window. Enter is never sent: nothing goes to the
-- agent until you press it there.
local M = {}

local AGENTS = { claude = true, codex = true, agy = true }
local BUFFER = "nvim-agent-send"

local function say(message, level) vim.notify(message, level or vim.log.levels.WARN, { title = "Send to agent" }) end

-- -u: without it tmux writes "_" for Turkish letters in paths when the locale is not UTF-8.
local function tmux(...)
	local result = vim.system({ "tmux", "-u", ... }, { text = true }):wait()
	return result.code == 0 and vim.trim(result.stdout) or nil
end

---The text typed into the prompt, in each agent's own way of naming lines.
function M.reference(agent, path, first, last)
	local lines = first == last and tostring(first) or ("%d-%d"):format(first, last)
	local quote = path:find("%s") and '"' or ""
	if agent == "claude" then
		return ("@%s%s#L%s%s "):format(quote, path, lines, quote)
	end
	return ("%s%s:%s%s "):format(quote, path, lines, quote)
end

local function agent_panes()
	local list = tmux(
		"list-panes",
		"-t",
		vim.env.TMUX_PANE,
		"-F",
		"#{pane_id}|#{pane_index}|#{pane_current_command}|#{pane_current_path}"
	)
	local panes = {}
	for line in vim.gsplit(list or "", "\n", { plain = true, trimempty = true }) do
		local id, index, command, cwd = line:match("^(.-)|(.-)|(.-)|(.*)$")
		if AGENTS[command] then
			panes[#panes + 1] = { id = id, index = index, agent = command, cwd = cwd }
		end
	end
	return panes
end

local function paste(pane, file, first, last)
	-- Read now, not when the panes were listed: the choice may have taken a while.
	local state = tmux("display", "-p", "-t", pane.id, "#{pane_current_command}|#{@claude-waiting-kind}")
	local command, waiting = (state or ""):match("^(.-)|(.*)$")
	if command ~= pane.agent then
		return say(pane.agent .. " is no longer running in that pane")
	end
	-- "ask...": a permission or a question is on its screen (tmux's agent-mark.sh).
	if vim.startswith(waiting, "ask") then
		return say(pane.agent .. " is waiting for your answer; reply to it first")
	end
	local root = (vim.uv.fs_realpath(pane.cwd) or pane.cwd):gsub("/$", "") .. "/"
	local path = vim.startswith(file, root) and file:sub(#root + 1) or file
	-- A bracketed paste, not keys: no character of it can answer a menu.
	if
		not tmux("set-buffer", "-b", BUFFER, "--", M.reference(pane.agent, path, first, last))
		or not tmux("paste-buffer", "-p", "-d", "-b", BUFFER, "-t", pane.id)
	then
		say("tmux could not paste into the " .. pane.agent .. " pane", vim.log.levels.ERROR)
	end
end

function M.send()
	local first, last = vim.fn.line("v"), vim.fn.line(".")
	first, last = math.min(first, last), math.max(first, last)
	if vim.fn.mode() ~= "n" then
		vim.cmd.normal({ vim.keycode("<Esc>"), bang = true })
	end
	if not (vim.env.TMUX and vim.env.TMUX_PANE) then
		return say("Not inside tmux")
	end
	local name = vim.api.nvim_buf_get_name(0)
	if vim.bo.buftype ~= "" or name == "" then
		return say("This buffer is not a file")
	end
	local file = vim.uv.fs_realpath(name)
	if not file or vim.bo.modified then
		return say("The file is unsaved; save it first, the agent reads it from disk")
	end
	-- A line break in a file name would be sent as Enter.
	if file:find("%c") then
		return say("The file name has control characters in it")
	end

	local panes = agent_panes()
	if #panes == 0 then
		return say("No claude, codex or agy pane in this tmux window")
	end
	if #panes == 1 then
		return paste(panes[1], file, first, last)
	end
	vim.ui.select(panes, {
		prompt = "Send to",
		format_item = function(pane)
			return ("%s  (pane %s, %s)"):format(pane.agent, pane.index, vim.fn.fnamemodify(pane.cwd, ":~"))
		end,
	}, function(pane)
		if pane then
			paste(pane, file, first, last)
		end
	end)
end

return M
