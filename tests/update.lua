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
vim.fn.stdpath = function(what) return ({ config = here, data = work .. "/data" })[what] or stdpath(what) end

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

-- What appears while the question is open is not sent: a file stays here ...
sh("echo four >a", here)
while_asked = function() vim.fn.writefile({ "late" }, here .. "/late.txt") end
update(1)
while_asked = nil
assert(hub("a") == "four", "the shown file was not sent")
assert(
	hub("late.txt") == "missing" and sh("git status --porcelain", here) == "?? late.txt",
	"a late file was sent or lost"
)
-- ... and a commit leads to a new question.
while_asked = function()
	while_asked = function() answer = 2 end
	sh("echo x >hidden && git add hidden && git commit -qm hidden", here)
end
update(1)
while_asked = nil
assert(questions == 2 and asked:find("hidden", 1, true), "no second question for a late commit")
assert(hub("hidden") == "missing", "a late commit was sent unseen")
update(1)

-- A no leaves also what is staged as it was.
sh("echo half >a && git add a && echo whole >a", here)
update(1)
assert(asked == nil and said:find("staged", 1, true), "something staged was not refused")
assert(sh("git show :a", here) == "half" and sh("cat a", here) == "whole", "the staged state was lost")
sh("git reset -q", here)
while_asked = function() sh("echo z >only && git add only && rm only", here) end
update(1)
while_asked = nil
assert(hub("a") == "four" and sh("git show :only", here) == "z", "staged during the question: sent or lost")
sh("git reset -q", here)

-- A tracked file that .gitignore names later is not shown as deleted.
sh("git checkout -q HEAD -- a && echo b >.gitignore", here)
update(1)
assert(not asked:find("D\tb", 1, true) and hub("b") == "theirs", "an ignored tracked file was deleted")

-- GitHub and this computer changed the same line: uncommitted edits are kept in the stash ...
local function theirs(command)
	sh(
		"git pull -q --rebase origin master && "
			.. command
			.. " && git add -A && git commit -qm theirs && git push -q origin HEAD:master",
		work .. "/other"
	)
end
theirs("echo GITHUB >a")
sh("echo MINE >a", here)
update(2)
assert(asked == nil and said:find("stash pop", 1, true), "a conflict of edits went on: " .. said)
assert(sh("git stash show -p", here):find("+MINE", 1, true), "conflicting edits were lost")
assert(sh("cat a", here) == "GITHUB", "conflict marks were left in the config")
sh("git stash drop -q", here)
-- ... and commits that do not fit leave everything as it was, uncommitted edits too.
theirs("echo GITHUB2 >a")
sh("echo MINE2 >a && git commit -qam mine2 && echo open >b", here)
local before = sh("git rev-parse HEAD", here)
update(1)
assert(asked == nil and said:find("do not fit", 1, true), "a conflict went unseen: " .. said)
assert(
	sh("git rev-parse HEAD && cat a b && git status --porcelain", here) == before .. "\nMINE2\nopen\n M b",
	"a conflict changed something here"
)
assert(sh("git stash list", here) == "", "something was left in the stash")
sh("git reset -q --hard origin/master", here)
-- A new file of GitHub's where an untracked one lies: neither is lost.
theirs("echo GITHUB >same")
sh("echo MINE >same && echo open >b", here)
update(1)
assert(asked == nil and sh("cat same b", here) == "MINE\nopen", "an untracked file was overwritten: " .. said)
assert(sh("git stash list", here) == "", "edits were left in the stash")
sh("echo same >>.git/info/exclude", here)
update(1)
assert(asked == nil and sh("cat same", here) == "MINE", "an ignored file was overwritten")
sh("rm same && git checkout -q b && : >.git/info/exclude", here)
update(1)

-- New plugin versions have to be put in place before the restart.
local plugin = work .. "/data/lazy/one.nvim"
sh("mkdir -p " .. plugin .. " && cd " .. plugin .. " && git init -q && git commit -q --allow-empty -m old")
local function pin(commit) return ([[printf '{"one.nvim":{"commit":"%s"}}' >lazy-lock.json]]):format(commit) end
local old = sh("git rev-parse HEAD", plugin)
local function hinted() return said:find(":Lazy restore, then restart", 1, true) ~= nil end
theirs(pin(old))
update(1)
assert(not hinted(), "the installed versions were called others: " .. said)
sh("git commit -q --allow-empty -m new", plugin)
local new = sh("git rev-parse HEAD", plugin)
sh("git reset -q --hard " .. old, plugin)
theirs(pin(new))
-- Also when the sending fails after the pull, and in the run after that one.
sh("echo unsent >unsent", here)
vim.fn.writefile({ "#!/bin/sh", "exit 1" }, work .. "/hub.git/hooks/pre-receive")
sh("chmod +x hub.git/hooks/pre-receive")
update(1)
assert(said:find("git push", 1, true) and hinted(), "after a failed push the versions were not mentioned: " .. said)
sh("rm hub.git/hooks/pre-receive")
update(1)
assert(said:find("Sent to GitHub", 1, true) and hinted(), "in the next run neither: " .. said)
sh("git reset -q --hard " .. new, plugin)
update(1)
assert(not hinted(), "after the restore they are still mentioned: " .. said)

-- Names are shown as they are, and no tag goes along.
sh("git config push.followTags true && git tag -a -m hidden hidden-tag && echo x >'z '", here)
update(1)
assert(asked:find('A\t"z "', 1, true), "a space at the end of a name is not shown")
assert(sh("git -C hub.git tag") == "", "a tag was sent unseen")

-- A commit made here while the sending runs: said plainly, and the next update joins the two.
local system = vim.system
vim.system = function(command, options, callback)
	if command[4] == "update-ref" then
		sh("echo m >meanwhile && git add meanwhile && git commit -qm meanwhile", here)
	end
	return system(command, options, callback)
end
sh("echo again >a", here)
update(1)
vim.system = system
assert(
	said:find("Sent to GitHub", 1, true) and said:find("once more", 1, true),
	"a refused branch move was not explained: " .. said
)

-- Git that cannot start does not lock the command.
local locked = dofile(root .. "/lua/config/update.lua")
local real_system = vim.system
vim.system = function() error("no git") end
said = nil
locked.update()
assert(vim.wait(2000, function() return said and said:find("no git", 1, true) end), "a missing git went unseen")
vim.system = real_system
sh("echo z >z", here)
answer, asked = 2, nil
locked.update()
assert(vim.wait(10000, function() return asked ~= nil end, 20), "after a failure the command stays locked")
assert(vim.wait(5000, function() return said:find("Nothing was sent", 1, true) end, 20))

-- A branch GitHub does not have yet is asked about even without new commits.
sh("git switch -q -c fresh", here)
update(1)
assert(asked and asked:find("fresh", 1, true), "a new branch was not asked about")
assert(
	sh("git -C hub.git rev-parse --verify -q refs/heads/fresh || echo missing") ~= "missing",
	"the new branch was not published"
)

vim.fn.delete(work, "rf")
print("update: OK\n")
vim.cmd("qa!")
