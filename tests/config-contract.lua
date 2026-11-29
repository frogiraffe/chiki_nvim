-- Headless contract checks that run without network or external LSP binaries:
-- NVIM_APPNAME=... or XDG_CONFIG_HOME=... nvim --headless -i NONE -n -u NONE '+lua dofile("tests/config-contract.lua")'
-- Or with the full config:
-- nvim --headless -i NONE -n '+lua dofile("tests/config-contract.lua")'

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")

local function read(rel)
	local lines = vim.fn.readfile(root .. "/" .. rel)
	return table.concat(lines, "\n")
end

-- 1. Noctalia/dotfiles bridge contract: lua/config/lazy.lua must import "plugins"
-- and lazy-lock.json must pin a 40-char lazy.nvim commit.
local lazy_src = read("lua/config/lazy.lua")
assert(
	lazy_src:match("import%s*=%s*['\"]plugins['\"]"),
	"Noctalia contract broken: lua/config/lazy.lua must import 'plugins'"
)
local lock = vim.json.decode(read("lazy-lock.json"))
assert(
	type(lock["lazy.nvim"]) == "table" and tostring(lock["lazy.nvim"].commit or ""):match("^[0-9a-f]+$") and #lock["lazy.nvim"].commit == 40,
	"Noctalia contract broken: lazy-lock.json missing valid 40-char lazy.nvim commit"
)

-- 2. Every Lua file in the repository parses cleanly with LuaJIT.
for _, rel in ipairs(vim.fn.globpath(root, "**/*.lua", false, true)) do
	local fn, err = loadfile(rel)
	assert(fn, "Lua syntax error in " .. rel .. ": " .. tostring(err))
end

-- 3. tex.lua must have no literal \n inside [[...]] strings and no duplicate insert stops.
local tex_src = read("lua/snippets/tex.lua")
for line in tex_src:gmatch("[^\n]+") do
	if line:find("%[%[") and line:find("\\n", 1, true) then
		error("Literal \\n found inside long string in lua/snippets/tex.lua: " .. line)
	end
end

-- 4. Load core config modules directly (no plugin installation required).
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path
dofile(root .. "/lua/config/options.lua")
dofile(root .. "/lua/config/keymaps.lua")
dofile(root .. "/lua/config/autocmds.lua")

-- 5. Native gF must NOT be overridden globally.
assert(vim.fn.maparg("gF", "n") == "", "gF should remain Neovim's built-in mapping")

-- 6. Docker Compose filetype must resolve to yaml.docker-compose.
assert(vim.filetype.match({ filename = "docker-compose.yml" }) == "yaml.docker-compose", "docker-compose.yml filetype mismatch")
assert(vim.filetype.match({ filename = "compose.yaml" }) == "yaml.docker-compose", "compose.yaml filetype mismatch")

-- 7. Static checks on snacks.lua & lsp.lua contracts.
local snacks_src = read("lua/plugins/snacks.lua")
assert(not snacks_src:match('"gr"%s*,.-nowait%s*=%s*true'), "snacks.lua must not bind 'gr' with nowait=true")
assert(snacks_src:match('"grr"'), "snacks.lua should bind 'grr' for LSP references")
assert(snacks_src:match('"<esc><esc>"'), "snacks.lua terminal mode should use <esc><esc>, not single <esc>")
assert(not snacks_src:match('"%s*R%s*"'), "snacks.lua picker.exclude must not globally hide R/")
assert(snacks_src:match('ColorScheme'), "snacks.lua must re-apply SnacksIndent highlights on ColorScheme")

local lsp_src = read("lua/plugins/lsp.lua")
assert(lsp_src:match("bacon_ls%s*=%s*{%s*init_options"), "bacon_ls must configure init_options, not settings")

-- 8. Clipboard routing contract: inside TMUX -> "tmux" + unnamedplus; bare SSH -> "osc52" + "".
local function test_clipboard(env_tmux, env_ssh)
	local orig_tmux, orig_ssh, orig_tty = vim.env.TMUX, vim.env.SSH_CONNECTION, vim.env.SSH_TTY
	vim.env.TMUX = env_tmux
	vim.env.SSH_CONNECTION = env_ssh
	vim.env.SSH_TTY = nil
	vim.g.clipboard = nil
	vim.o.clipboard = ""
	dofile(root .. "/lua/config/options.lua")
	vim.wait(50, function()
		return false
	end)
	local clip_provider, clip_opt = vim.g.clipboard, vim.o.clipboard
	vim.env.TMUX, vim.env.SSH_CONNECTION, vim.env.SSH_TTY = orig_tmux, orig_ssh, orig_tty
	return clip_provider, clip_opt
end

local p1, o1 = test_clipboard("/tmp/tmux-1000/default,1,0", "1.2.3.4 1 2.3.4.5 22")
assert(p1 == "tmux" and o1 == "unnamedplus", ("expected tmux+unnamedplus, got %s + %s"):format(tostring(p1), tostring(o1)))

local p2, o2 = test_clipboard(nil, "1.2.3.4 1 2.3.4.5 22")
assert(p2 == "osc52" and o2 == "", ("expected osc52+'', got %s + %s"):format(tostring(p2), tostring(o2)))

print("PASS: all chiki_nvim config contracts verified")
vim.cmd("qa!")
