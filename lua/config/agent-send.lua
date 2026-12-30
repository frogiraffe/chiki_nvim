-- <leader>a: put a reference to the current lines into the prompt of the Claude Code,
-- Codex or agy pane in the same tmux window. Enter is never sent: nothing goes to the
-- agent until you press it there.
local M = {}

local AGENTS = { claude = true, codex = true, agy = true }
-- Per Neovim: two sharing a buffer name could paste each other's lines.
local BUFFER = "nvim-agent-send-" .. vim.fn.getpid()

local function say(message, level) vim.notify(message, level or vim.log.levels.WARN, { title = "Send to agent" }) end

-- -u: without it tmux writes "_" for Turkish letters in paths when the locale is not UTF-8.
local function tmux(...)
	local result = vim.system({ "tmux", "-u", ... }, { text = true }):wait()
	return result.code == 0 and vim.trim(result.stdout) or nil
end

-- The agent reads the disk, so line numbers from a buffer that lags behind it point at
-- other code. Compared by text: a mere touch of the file reloads but moves no line.
local function reloaded(buf)
	local before = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	vim.cmd.checktime(buf)
	if vim.deep_equal(before, vim.api.nvim_buf_get_lines(buf, 0, -1, false)) then
		return false
	end
	say("The file changed on disk; select the lines again")
	return true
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
		"#{pane_id}|#{pane_index}|#{pane_current_command}|#{pane_last}|#{pane_current_path}"
	)
	local panes = {}
	for line in vim.gsplit(list or "", "\n", { plain = true, trimempty = true }) do
		local id, index, command, last, cwd = line:match("^(.-)|(.-)|(.-)|(.-)|(.*)$")
		if AGENTS[command] then
			panes[#panes + 1] = { id = id, index = index, agent = command, last = last == "1", cwd = cwd }
		end
	end
	return panes
end

-- A prompt may carry no "ask" mark: agy and Codex often only ring the bell, and nothing
-- is marked while you look at the window. So read the pane too, as asks() in tmux's
-- agent-mark.sh does: the line of keys under a question, or a pointed, numbered answer
-- with nothing from the agent below it (a message of yours can be a numbered list too).
local OUTPUT_MARKS = { "●", "⏺", "•", "✻", "✽", "✶", "✳", "✢" }

local function question_on_screen(id)
	local screen = tmux("capture-pane", "-p", "-t", id)
	if not screen then
		return true -- unreadable: do not guess
	end
	local lines = vim.split(screen, "\n", { plain = true })
	lines = vim.tbl_filter(function(line) return line:find("%S") end, lines)
	local pointers, options = {}, {}
	for i = math.max(1, #lines - 11), #lines do
		local line = lines[i]:lower()
		for _, hint in ipairs({ "cancel", "reject", "go back", "dismiss", "discard" }) do
			if line:find("%f[%a]esc " .. hint) or line:find("%f[%a]esc to " .. hint) then
				return true
			end
		end
		for _, hint in ipairs({ "select", "confirm", "submit" }) do
			if line:find("%f[%a]enter " .. hint) or line:find("%f[%a]enter to " .. hint) then
				return true
			end
		end
		local plain = line:gsub("│", " ")
		local agent_wrote = line:find("esc to inter", 1, true)
			or vim.iter(OUTPUT_MARKS):any(function(mark) return plain:find("^%s*" .. mark) end)
		if agent_wrote then
			pointers, options = {}, {}
		elseif plain:find("^%s*❯ *%d+%. ") then
			pointers[#pointers + 1] = i
		elseif plain:find("^%s*%d+%. ") then
			options[#options + 1] = i
		end
	end
	-- A pointer with another numbered answer close by, above or below: a long answer
	-- wraps onto more lines in a narrow pane.
	for _, p in ipairs(pointers) do
		for _, o in ipairs(options) do
			if math.abs(p - o) <= 3 then
				return true
			end
		end
	end
	return false
end

-- text(name): what to paste; name(file) is the file's path as seen from the agent's folder.
-- Returns whether it was pasted.
local function deliver(pane, text)
	local state = tmux(
		"display",
		"-p",
		"-t",
		pane.id,
		"#{pane_current_command}|#{bracket_paste_flag}|#{@claude-waiting-kind}|#{@claude-waiting-by}|#{pane_current_path}"
	)
	local command, bracketed, kind, by, cwd = (state or ""):match("^(.-)|(.-)|(.-)|(.-)|(.*)$")
	if command ~= pane.agent then
		return say(pane.agent .. " is no longer running in that pane")
	end
	if vim.startswith(kind, "ask") or by == "bell" or question_on_screen(pane.id) then
		return say(pane.agent .. " is waiting for your answer; reply to it first")
	end
	-- Without bracketed paste the text would arrive as typed keys.
	if bracketed ~= "1" then
		return say(pane.agent .. " is not ready for a paste")
	end
	local root = (vim.uv.fs_realpath(cwd) or cwd):gsub("/$", "") .. "/"
	local function name(file) return vim.startswith(file, root) and file:sub(#root + 1) or file end
	-- A bracketed paste, not keys: no character of it can answer a menu.
	if
		not tmux("set-buffer", "-b", BUFFER, "--", text(name))
		or not tmux("paste-buffer", "-p", "-d", "-b", BUFFER, "-t", pane.id)
	then
		return say("tmux could not paste into the " .. pane.agent .. " pane", vim.log.levels.ERROR)
	end
	return true
end

local function paste(pane, buf, file, first, last, tick)
	-- Checked now, not when the panes were listed: the choice may have taken a while.
	if not vim.api.nvim_buf_is_valid(buf) or vim.api.nvim_buf_get_changedtick(buf) ~= tick then
		return say("The file changed meanwhile; select the lines again")
	end
	if reloaded(buf) then
		return
	end
	deliver(pane, function(name) return M.reference(pane.agent, name(file), first, last) end)
end

---Puts whole files or folders into the prompt of the agent in this tab, and goes there. With several
---agents it is the one you just came from; if that was none of them, it says so rather than guess.
---scripts/files-to-agent.lua, from Yazi.
function M.files(paths)
	if not (vim.env.TMUX and vim.env.TMUX_PANE) then
		return say("Not inside tmux")
	end
	local files = {}
	for _, path in ipairs(paths) do
		local file = vim.uv.fs_realpath(path)
		-- A line break in a file name would be sent as Enter.
		if not file or file:find("%c") then
			return say("Not a file the agent can read: " .. path:gsub("%c", "?"))
		end
		files[#files + 1] = file
	end
	local panes = agent_panes()
	if #panes == 0 then
		return say("No claude, codex or agy pane in this tmux window")
	end
	local pane = #panes == 1 and panes[1] or vim.iter(panes):find(function(other) return other.last end)
	if not pane then
		return say("Several agents here: go to the one you mean and back (Ctrl+h/j/k/l), then press it again")
	end
	local sent = #files > 0
		and deliver(pane, function(name)
			local text = ""
			for _, file in ipairs(files) do
				local quote = file:find("%s") and '"' or ""
				text = text .. (pane.agent == "claude" and "@" or "") .. quote .. name(file) .. quote .. " "
			end
			return text
		end)
	if sent then
		tmux("select-pane", "-t", pane.id)
	end
	return sent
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
	local buf = vim.api.nvim_get_current_buf()
	local name = vim.api.nvim_buf_get_name(buf)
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
	if reloaded(buf) then
		return
	end
	local tick = vim.api.nvim_buf_get_changedtick(buf)

	local panes = agent_panes()
	if #panes == 0 then
		return say("No claude, codex or agy pane in this tmux window")
	end
	if #panes == 1 then
		return paste(panes[1], buf, file, first, last, tick)
	end
	vim.ui.select(panes, {
		prompt = "Send to",
		format_item = function(pane)
			return ("%s  (pane %s, %s)"):format(pane.agent, pane.index, vim.fn.fnamemodify(pane.cwd, ":~"))
		end,
	}, function(pane)
		if pane then
			paste(pane, buf, file, first, last, tick)
		end
	end)
end

return M
