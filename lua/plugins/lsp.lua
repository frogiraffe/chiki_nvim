local ts_inlay_hints = {
	includeInlayParameterNameHints = "literals",
	includeInlayFunctionParameterTypeHints = true,
	includeInlayVariableTypeHints = true,
	includeInlayFunctionLikeReturnTypeHints = true,
}

-- Single source of truth for language servers (LazyVim-style): every entry is
-- configured with vim.lsp.config(), enabled, and installed through Mason.
-- An empty table means "defaults from nvim-lspconfig".
local servers = {
	lua_ls = {
		settings = {
			Lua = {
				completion = { callSnippet = "Replace" },
				diagnostics = { disable = { "missing-fields" } },
				workspace = { checkThirdParty = false },
			},
		},
	},
	basedpyright = {
		settings = {
			basedpyright = {
				analysis = { typeCheckingMode = "standard" },
			},
		},
	},
	-- Ruff handles lint/code actions while basedpyright remains the source of
	-- Python type information and hover documentation.
	ruff = {
		init_options = {
			settings = { logLevel = "error" },
		},
		on_attach = function(client) client.server_capabilities.hoverProvider = false end,
	},
	-- bacon-ls owns Cargo diagnostics; rust-analyzer runs via rustaceanvim.
	-- It reads settings (init_options are ignored without a word) and runs Cargo itself.
	bacon_ls = {
		settings = {
			bacon_ls = {
				backend = "cargo",
				cargo = { command = "clippy", extraArgs = { "--workspace", "--all-targets" } },
			},
		},
		-- The whole workspace: started in the folder of one member it shows nothing.
		root_dir = function(buf, on_dir)
			local folder = vim.fs.root(buf, "Cargo.toml")
			if not folder then
				return
			end
			vim.system(
				{ "cargo", "locate-project", "--workspace", "--message-format", "plain" },
				{ cwd = folder, text = true },
				vim.schedule_wrap(function(result)
					local manifest = vim.trim(result.stdout or "")
					on_dir(result.code == 0 and manifest ~= "" and vim.fs.dirname(manifest) or folder)
				end)
			)
		end,
	},
	-- Without these the server sends no inlay hints at all.
	ts_ls = {
		settings = {
			typescript = { inlayHints = ts_inlay_hints },
			javascript = { inlayHints = ts_inlay_hints },
		},
	},
	eslint = {},
	-- Starts only in projects that have a biome.json; lint diagnostics and fixes.
	biome = {},
	html = {},
	cssls = {},
	-- SchemaStore is only required when a JSON/YAML server actually starts.
	jsonls = {
		before_init = function(_, new_config)
			local ok, schemastore = pcall(require, "schemastore")
			if not ok then
				return
			end
			new_config.settings = new_config.settings or {}
			new_config.settings.json = new_config.settings.json or {}
			new_config.settings.json.schemas = new_config.settings.json.schemas or {}
			vim.list_extend(new_config.settings.json.schemas, schemastore.json.schemas())
		end,
		settings = {
			json = {
				format = { enable = true },
				validate = { enable = true },
			},
		},
	},
	yamlls = {
		before_init = function(_, new_config)
			local ok, schemastore = pcall(require, "schemastore")
			if not ok then
				return
			end
			new_config.settings = new_config.settings or {}
			new_config.settings.yaml = new_config.settings.yaml or {}
			new_config.settings.yaml.schemas =
				vim.tbl_deep_extend("force", new_config.settings.yaml.schemas or {}, schemastore.yaml.schemas())
		end,
		settings = {
			redhat = { telemetry = { enabled = false } },
			yaml = {
				keyOrdering = false,
				format = { enable = true },
				validate = true,
				schemaStore = {
					enable = false,
					url = "",
				},
			},
		},
	},
	emmet_language_server = {},
	bashls = {},
	clangd = { capabilities = { offsetEncoding = { "utf-16" } } }, -- as for all servers, see below
	gopls = {},
	dockerls = {},
	docker_compose_language_service = {},
	marksman = {},
	tombi = {},
}

-- What the servers are told the editor can do: a copy of blink.cmp's
-- get_lsp_capabilities(), so that opening a file does not load the completion engine
-- (it loads on the first insert). tests/config-contract.lua fails when the two differ.
local capabilities = {
	textDocument = {
		completion = {
			completionItem = {
				snippetSupport = true,
				commitCharactersSupport = false,
				documentationFormat = { "markdown", "plaintext" },
				deprecatedSupport = true,
				preselectSupport = false,
				tagSupport = { valueSet = { 1 } },
				insertReplaceSupport = true,
				resolveSupport = {
					properties = { "documentation", "detail", "additionalTextEdits", "command", "data" },
				},
				insertTextModeSupport = { valueSet = { 1 } },
				labelDetailsSupport = true,
			},
			completionList = {
				itemDefaults = { "commitCharacters", "editRange", "insertTextFormat", "insertTextMode", "data" },
			},
			contextSupport = true,
			insertTextMode = 1,
		},
	},
}

return {
	{
		"mason-org/mason.nvim",
		cmd = "Mason",
		-- Mason's bin dir is put on PATH at startup (cheap, no plugin load)
		-- so Mason-installed tools such as sqlfluff, stylua or
		-- yaml-language-server are found by nvim-lint and conform
		-- even before lspconfig has loaded Mason.
		init = function()
			local bin = vim.fn.stdpath("data") .. "/mason/bin"
			if not vim.tbl_contains(vim.split(vim.env.PATH or "", ":", { plain = true }), bin) then
				vim.env.PATH = bin .. ":" .. (vim.env.PATH or "")
			end
		end,
		opts = { PATH = "skip" },
	},
	{
		"mason-org/mason-lspconfig.nvim",
		lazy = true,
		dependencies = { "mason-org/mason.nvim" },
		opts = { automatic_enable = false },
	},
	{
		"WhoIsSethDaniel/mason-tool-installer.nvim",
		event = "VeryLazy",
		cmd = { "MasonToolsInstall", "MasonToolsUpdate", "MasonToolsClean" },
		dependencies = {
			"mason-org/mason.nvim",
			"mason-org/mason-lspconfig.nvim",
		},
		config = function()
			local tools = vim.tbl_keys(servers)
			vim.list_extend(tools, { "stylua", "sqlfluff", "debugpy", "codelldb", "js-debug-adapter" })
			table.sort(tools)
			local mti = require("mason-tool-installer")
			mti.setup({ ensure_installed = tools, run_on_start = true })
			-- VeryLazy fires after VimEnter when starting on the dashboard, so
			-- trigger the initial missing-tool check explicitly if VimEnter passed.
			if vim.v.vim_did_enter == 1 and type(mti.run_on_start) == "function" then
				vim.schedule(mti.run_on_start)
			end
		end,
	},
	{
		"neovim/nvim-lspconfig",
		event = "LazyFile",
		dependencies = {
			"mason-org/mason.nvim",
			"mason-org/mason-lspconfig.nvim",
		},
		opts = { capabilities = capabilities },
		config = function(_, opts)
			vim.lsp.config("*", {
				capabilities = vim.tbl_deep_extend("force", opts.capabilities, {
					-- One encoding for every server of a buffer: their edits are merged, and with
					-- Turkish letters in a line the columns would differ.
					general = { positionEncodings = { "utf-16" } },
					workspace = { fileOperations = { didRename = true, willRename = true } },
				}),
			})

			for name, config in pairs(servers) do
				if next(config) ~= nil then
					vim.lsp.config(name, config)
				end
			end
			-- Enabling replays FileType on existing buffers. Wait until BufReadPost
			-- finishes so that replay cannot suppress native filetype detection.
			vim.schedule(function() vim.lsp.enable(vim.tbl_keys(servers)) end)

			vim.diagnostic.config({
				severity_sort = true,
				update_in_insert = false,
				float = { source = "if_many" },
				-- ]d / [d are Neovim defaults; show the diagnostic after jumping.
				jump = {
					on_jump = function(diagnostic, bufnr)
						if diagnostic then
							vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
						end
					end,
				},
				underline = { severity = vim.diagnostic.severity.ERROR },
				signs = vim.g.have_nerd_font and {
					text = {
						[vim.diagnostic.severity.ERROR] = "󰅚 ",
						[vim.diagnostic.severity.WARN] = "󰀪 ",
						[vim.diagnostic.severity.INFO] = "󰋽 ",
						[vim.diagnostic.severity.HINT] = "󰌶 ",
					},
				} or {},
				virtual_text = {
					source = "if_many",
					spacing = 2,
					prefix = "●",
					current_line = true,
				},
			})

			-- Snacks.words already owns document-reference highlighting/navigation,
			-- so LspAttach only configures actions that are not duplicated elsewhere.
			local attach_group = vim.api.nvim_create_augroup("chiki_lsp_attach", { clear = true })
			vim.api.nvim_create_autocmd("LspAttach", {
				group = attach_group,
				callback = function(event)
					local map = function(keys, func, desc, mode)
						vim.keymap.set(mode or "n", keys, func, { buf = event.buf, desc = "LSP: " .. desc })
					end

					-- gra, grn, grr, gri, grt, ]d and [d are Neovim defaults.
					map("<leader>cd", vim.diagnostic.open_float, "Line Diagnostics")

					local client = vim.lsp.get_client_by_id(event.data.client_id)
					if
						client
						and client:supports_method(vim.lsp.protocol.Methods.textDocument_linkedEditingRange, event.buf)
					then
						vim.lsp.linked_editing_range.enable(true, { client_id = client.id })
					end
					if
						client and client:supports_method(vim.lsp.protocol.Methods.textDocument_inlayHint, event.buf)
					then
						vim.lsp.inlay_hint.enable(true, { bufnr = event.buf })
					end
				end,
			})
		end,
	},
}
