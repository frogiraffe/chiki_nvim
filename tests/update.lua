-- Runs :NvimUpdate against throw-away repositories; no network, the real config is not touched:
-- nvim --headless -i NONE -n -u NONE '+lua dofile("tests/update.lua")'

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local work = vim.fn.tempname()
vim.fn.mkdir(work, "p")

local function sh(command, dir)
	local result = vim.system({ "sh", "-c", command }, { cwd = dir or work, text = true }):wait()
	assert(result.code == 0, command .. ": " .. (result.stderr or ""))
	return vim.trim(result.stdout)
end
for name, value in pairs({
	GIT_CONFIG_GLOBAL = "/dev/null",
	GIT_AUTHOR_NAME = "t",
	GIT_AUTHOR_EMAIL = "t@example.org",
	GIT_COMMITTER_NAME = "t",
	GIT_COMMITTER_EMAIL = "t@example.org",
}) do
	vim.env[name] = value
end

sh([[git init -q --bare -b master hub.git && git clone -q hub.git here 2>/dev/null && cd here &&
	echo one >a && git add a && git commit -qm first && git push -q origin HEAD:master && git branch -q -u origin/master &&
	git clone -q ../hub.git ../other]])
local here = work .. "/here"
local stdpath = vim.fn.stdpath
vim.fn.stdpath = function(what) return what == "config" and here or stdpath(what) end

local asked, answer, said
vim.fn.confirm = function(message)
	asked = message
	return answer
end
vim.notify = function(message) said = message end

local function update(reply)
	asked, answer, said = nil, reply, nil
	local update_module = dofile(root .. "/lua/config/update.lua")
	update_module.update()
	local start = said
	assert(vim.wait(10000, function() return said ~= start end, 20), "the update did not finish")
end
local function hub(path) return sh("git -C hub.git show master:" .. path .. " 2>/dev/null || echo missing") end

update(1)
assert(asked == nil, "nothing to send, yet it asked")

vim.fn.writefile({ "secret" }, here .. "/notes.txt")
vim.fn.writefile({ "two" }, here .. "/a")
sh("echo theirs >b && git add b && git commit -qm second && git push -q origin HEAD:master", work .. "/other")
for _, no in ipairs({ 2, 0 }) do
	update(no)
	assert(
		asked:find("NEW notes.txt", 1, true) and asked:find("M a", 1, true),
		"the question does not name the files: " .. asked
	)
	assert(hub("notes.txt") == "missing" and hub("a") == "one", "sent without a yes")
	assert(sh("cat notes.txt a b", here) == "secret\ntwo\ntheirs", "local changes lost or update not pulled")
	assert(sh("git log --oneline origin/master..HEAD", here) == "", "committed without a yes")
end

update(1)
assert(hub("notes.txt") == "secret" and hub("a") == "two", "a yes did not send the changes")

sh("echo three >a && git commit -qam 'local commit'", here)
update(2)
assert(asked:find("local commit", 1, true), "the question does not name the commits")
assert(hub("a") == "two", "a commit was sent without a yes")

vim.fn.delete(work, "rf")
print("update: OK\n")
vim.cmd("qa!")
