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

local asked, answer, said, while_asked
local questions = 0
vim.fn.confirm = function(message)
	asked = message
	questions = questions + 1
	if while_asked then
		while_asked()
	end
	return answer
end
vim.notify = function(message) said = message end

local function update(reply)
	asked, answer, said, questions = nil, reply, nil, 0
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
		asked:find("A\tnotes.txt", 1, true) and asked:find("M\ta", 1, true),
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

-- A file that appears while the question is open is not sent unseen: a second question names it.
vim.fn.writefile({ "four" }, here .. "/a")
while_asked = function()
	while_asked = function() answer = 2 end
	vim.fn.writefile({ "late" }, here .. "/late.txt")
end
update(1)
while_asked = nil
assert(questions == 2 and asked:find("late.txt", 1, true), "no second question for a late file")
assert(hub("late.txt") == "missing" and hub("a") == "two", "a late file was sent unseen")

-- What somebody else stashed during the update stays; our own entry goes.
local real_system = vim.system
vim.system = function(command, options, callback)
	if command[4] == "stash" and command[5] == "apply" then
		sh("echo foreign >foreign && git add foreign && git stash push -q -m foreign -- foreign", here)
	end
	return real_system(command, options, callback)
end
update(2)
vim.system = real_system
assert(sh("git stash list --format=%s", here):match("foreign$"), "a foreign stash was dropped")
assert(not sh("git stash list", here):find("NvimUpdate", 1, true), "our own stash was left behind")
sh("git stash drop -q", here)

-- Git that cannot start does not lock the command.
local locked = dofile(root .. "/lua/config/update.lua")
vim.system = function() error("no git") end
said = nil
locked.update()
assert(vim.wait(2000, function() return said and said:find("no git", 1, true) end), "a missing git went unseen")
vim.system = real_system
answer, asked = 2, nil
locked.update()
assert(vim.wait(10000, function() return asked ~= nil end, 20), "after a failure the command stays locked")
assert(vim.wait(5000, function() return said:find("Nothing was sent", 1, true) end, 20))

-- A branch GitHub does not have yet is asked about even without new commits.
sh("git stash -q -u && git push -q origin HEAD:master && git fetch -q && git switch -q -c fresh", here)
update(1)
assert(asked and asked:find("fresh", 1, true), "a new branch was not asked about")
assert(
	sh("git -C hub.git rev-parse --verify -q refs/heads/fresh || echo missing") ~= "missing",
	"the new branch was not published"
)

vim.fn.delete(work, "rf")
print("update: OK\n")
vim.cmd("qa!")
