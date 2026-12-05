-- Debugging: nvim-dap core with the dap-view panel. Adapters (debugpy,
-- codelldb, js-debug-adapter) are installed by Mason, see lsp.lua.
-- Rust sessions are started by rustaceanvim (`:RustLsp debuggables`), which
-- finds codelldb on PATH by itself.
return {
	{
		"mfussenegger/nvim-dap",
		dependencies = {
			-- Panel with scopes, watches, breakpoints, threads and REPL; opens and
			-- closes together with the debug session.
			{ "igorlfs/nvim-dap-view", opts = { auto_toggle = true, winbar = { default_section = "scopes" } } },
			{
				"mfussenegger/nvim-dap-python",
				config = function()
					-- The adapter runs from Mason's debugpy; the program itself runs with
					-- the project's interpreter (VIRTUAL_ENV, .venv, ...).
					require("dap-python").setup(vim.fn.stdpath("data") .. "/mason/packages/debugpy/venv/bin/python")
					require("dap-python").test_runner = "pytest"
				end,
			},
		},
		cmd = { "DapContinue", "DapToggleBreakpoint", "DapNew" },
		keys = {
			{ "<F5>", function() require("dap").continue() end, desc = "Debug: Start / Continue" },
			{ "<F9>", function() require("dap").toggle_breakpoint() end, desc = "Debug: Toggle Breakpoint" },
			{ "<F10>", function() require("dap").step_over() end, desc = "Debug: Step Over" },
			{ "<F11>", function() require("dap").step_into() end, desc = "Debug: Step Into" },
			{ "<F12>", function() require("dap").step_out() end, desc = "Debug: Step Out" },
			{ "<leader>Dc", function() require("dap").continue() end, desc = "Start / Continue" },
			{ "<leader>Db", function() require("dap").toggle_breakpoint() end, desc = "Toggle Breakpoint" },
			{
				"<leader>DB",
				function() require("dap").set_breakpoint(vim.fn.input("Breakpoint condition: ")) end,
				desc = "Conditional Breakpoint",
			},
			{ "<leader>Dx", function() require("dap").clear_breakpoints() end, desc = "Clear Breakpoints" },
			{ "<leader>DC", function() require("dap").run_to_cursor() end, desc = "Run to Cursor" },
			{ "<leader>Dl", function() require("dap").run_last() end, desc = "Run Last" },
			{ "<leader>Dt", function() require("dap").terminate() end, desc = "Terminate" },
			{ "<leader>Du", "<cmd>DapViewToggle<cr>", desc = "Toggle Debug Panel" },
			{ "<leader>Dw", "<cmd>DapViewWatch<cr>", mode = { "n", "x" }, desc = "Watch Expression" },
			{ "<leader>De", function() require("dap.ui.widgets").hover() end, mode = { "n", "x" }, desc = "Evaluate" },
			{
				"<leader>Dm",
				function() require("dap-python").test_method() end,
				ft = "python",
				desc = "Debug Test Method",
			},
			{
				"<leader>DM",
				function() require("dap-python").test_class() end,
				ft = "python",
				desc = "Debug Test Class",
			},
		},
		config = function()
			local dap = require("dap")

			-- JavaScript / TypeScript through vscode-js-debug.
			dap.adapters["pwa-node"] = {
				type = "server",
				host = "localhost",
				port = "${port}",
				executable = { command = "js-debug-adapter", args = { "${port}" } },
			}
			for _, ft in ipairs({ "javascript", "javascriptreact", "typescript", "typescriptreact" }) do
				dap.configurations[ft] = {
					{
						type = "pwa-node",
						request = "launch",
						name = "Launch current file (node)",
						program = "${file}",
						cwd = "${workspaceFolder}",
						sourceMaps = true,
					},
					{
						type = "pwa-node",
						request = "attach",
						name = "Attach to node process",
						processId = function() return require("dap.utils").pick_process({ filter = "node" }) end,
						cwd = "${workspaceFolder}",
					},
				}
			end

			vim.fn.sign_define("DapBreakpoint", { text = "●", texthl = "DiagnosticError" })
			vim.fn.sign_define("DapBreakpointCondition", { text = "◆", texthl = "DiagnosticWarn" })
			vim.fn.sign_define("DapStopped", { text = "▶", texthl = "DiagnosticOk", linehl = "Visual" })
		end,
	},
}
