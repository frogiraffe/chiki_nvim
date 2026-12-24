-- Single linting engine for every filetype (LazyVim-style): linters are listed
-- per filetype, skipped quietly when their executable is missing, and run
-- debounced on read/write/insert-leave.
local function executable(cmd)
	return function() return vim.fn.executable(cmd) == 1 end
end

local linters_by_ft = {
	sql = { "sqlfluff" },
	mysql = { "sqlfluff" },
	plsql = { "sqlfluff" },
	-- Prose and Ruby linting (formerly via ALE).
	markdown = { "proselint" },
	text = { "proselint" },
	ruby = { "rubocop", "ruby" },
}

---@type table<string, fun(buf: integer): boolean>
local conditions = {
	proselint = executable("proselint"),
	rubocop = executable("rubocop"),
	ruby = executable("ruby"),
	-- Mason may still be installing SQLFluff when the first SQL buffer is
	-- opened. The dialect is resolved per buffer right before linting so linting
	-- and formatting share config/sql.lua's policy.
	sqlfluff = function(buf)
		if vim.fn.executable("sqlfluff") ~= 1 then
			return false
		end
		local args = require("config.sql").sqlfluff_args(buf, "lint")
		table.insert(args, "--format=json")
		-- The project's .sqlfluff is looked up from the file, not from Neovim's folder.
		local name = vim.api.nvim_buf_get_name(buf)
		if name ~= "" and vim.uv.fs_stat(vim.fs.dirname(name)) then
			vim.list_extend(args, { "--stdin-filename", name })
		end
		table.insert(args, "-")
		require("lint").linters.sqlfluff.args = args
		return true
	end,
}

return {
	{
		"mfussenegger/nvim-lint",
		event = "LazyFile",
		config = function()
			local lint = require("lint")
			lint.linters_by_ft = linters_by_ft

			local function run(buf)
				buf = buf or vim.api.nvim_get_current_buf()
				if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
					return
				end
				local names = vim.tbl_filter(function(name)
					local condition = conditions[name]
					return not condition or condition(buf)
				end, lint._resolve_linter_by_ft(vim.bo[buf].filetype))
				if #names > 0 then
					vim.api.nvim_buf_call(buf, function() lint.try_lint(names) end)
				end
			end

			local timer = assert(vim.uv.new_timer())
			vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "InsertLeave" }, {
				group = vim.api.nvim_create_augroup("chiki_lint", { clear = true }),
				callback = function(event)
					local buf = event.buf
					timer:start(100, 0, vim.schedule_wrap(function() run(buf) end))
				end,
			})

			vim.schedule(function() run() end)
		end,
	},
}
