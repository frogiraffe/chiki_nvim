# chiki_nvim

A fast, modular Neovim configuration for Python, Rust, web, SQL work, and general software development.

The configuration uses `lazy.nvim` directly. It adopts LazyVim's structure and loading techniques (the `lua/plugins/` layout, the `LazyFile` event, lazy-by-default specs, per-module mini.nvim, a single LSP server table, nvim-lint conditions) without depending on the LazyVim distribution itself.

## Requirements

- **Neovim:** `>= 0.13`
- **Install path:** `~/.config/nvim`
- **Core CLI tools:** `git`, `ripgrep`, `fd`, `lazygit`; optional: `yazi`
- **Font:** a Nerd Font, e.g. JetBrains Mono Nerd Font
- **Build tools:** GNU `make` and a C compiler (`gcc` or `clang`)
- **SQLite:** `sqlite3` for Dadbod SQLite connections

Most language servers, formatters, and linters are installed automatically through Mason.

## Look

`lua/config/theme.lua` paints syntax and UI from three colors: background, foreground and accent.

- On Noctalia machines they come from the wallpaper palette (`lua/matugen.lua`, generated outside this repo). The look is repainted on every wallpaper change (`SIGUSR1`), and `'background'` follows a light palette.
- Without Noctalia they come from the `minisummer` colorscheme. Another colorscheme picked with `<leader>uC` is left as it is.
- Syntax roles (keyword, function, type, string, constant, parameter) keep their own hues, leaning slightly toward the accent; plain variables stay in the foreground color. Text is kept at 4.5:1 contrast or better, comments at 3:1.
- The editor has no background of its own, so the terminal's transparency shows through (Neovide keeps a solid one). Floats are a raised surface with a thin border; titles, the mode and the cursor position are pills.

The start screen greets you with the current project and date, and lists the files Git reports as changed (press the number to open one) above recent files and projects.

## Language & Workflow Stack

| Area | Intelligence / Diagnostics | Formatting | Extra workflow |
|---|---|---|---|
| **Lua** | `lua_ls`, `lazydev.nvim` | `stylua` | Neovim API-aware completion |
| **Python** | `basedpyright` + `ruff` | `ruff_format` | `venv-selector.nvim` for per-project environments |
| **Rust** | `rustaceanvim` / `rust-analyzer`, `bacon-ls` | `rustfmt` | `crates.nvim` for Cargo dependencies; Tombi for TOML |
| **Markdown** | `marksman` | LSP / project tooling | `render-markdown.nvim` |
| **JavaScript / TypeScript** | `ts_ls`, `eslint`, `biome` | Biome on save where a `biome.json` exists; otherwise only `<leader>cf` | HTML, CSS, JSON and Emmet support |
| **C / C++** | `clangd` | manual / LSP | systems development |
| **Go** | `gopls` | LSP | Go development |
| **JSON / YAML** | `jsonls`, `yamlls` + `SchemaStore.nvim` | `<leader>cf` (LSP); JSON also Biome on save | schema-aware validation and completion |
| **TOML** | `tombi` | `<leader>cf` (LSP) | Cargo/TOML intelligence |
| **Docker** | `dockerls`, Docker Compose language service | LSP | Docker configuration |
| **SQL** | Dadbod completion + `sqlfluff` diagnostics | `sqlfluff` | DB browser, saved queries, execution and schema completion |

### Debugging

`nvim-dap` with the `nvim-dap-view` panel; adapters are installed by Mason.

| Language | Adapter | Start |
|---|---|---|
| **Python** | `debugpy` | `<F5>` on a file, `<leader>Dm` on a pytest test |
| **Rust** | `codelldb` | `:RustLsp debuggables` |
| **JavaScript / TypeScript** | `js-debug-adapter` | `<F5>` (launch file or attach to a node process) |

```text
<F5> continue   <F9> breakpoint   <F10> step over   <F11> step into   <F12> step out
<leader>D...    conditional breakpoint, run to cursor, watch, evaluate, panel, terminate
```

### Python

Python deliberately runs two complementary LSPs:

- **basedpyright** owns type analysis and hover information.
- **Ruff** owns fast linting and code actions; Ruff hover is disabled to avoid duplicate UI.

Use:

```text
<leader>cv    Select / activate a Python virtual environment
```

The selected environment is applied to the Neovim process and Python LSP workflow.

### Rust / Cargo

Rust diagnostics are split intentionally:

- `rust-analyzer` / Rustaceanvim provides language intelligence.
- `bacon-ls` owns the diagnostics: in a Cargo project it runs Clippy on save. rust-analyzer's own are shown only in a file without one, so nothing appears twice. (rust-analyzer itself stops checking such a file once a Cargo project is open in the same Neovim.)
- `crates.nvim` adds dependency/version intelligence inside `Cargo.toml`.
- `tombi` provides TOML language support.

## Format on save

Saving runs the project's formatter (`stylua`, `ruff_format`, `rustfmt`, `sqlfluff`, Biome where there is a `biome.json`). JavaScript, TypeScript, JSON, CSS, SCSS, HTML, YAML and TOML are never handed to a language server on save, because that rewrites the whole file with the server's own defaults; a project that only has Prettier or ESLint gets no format on save. `<leader>cf` formats on request and may use the server.

## Seeing what changed

For example after an agent edited the open file:

```text
<leader>go    Show removed and added lines inside the file (against git)
<leader>gO    Buffer beside the file as it is on disk now; again (or q in the copy) to close
]c / [c       Next / previous change in a diff window (next / previous comment elsewhere)
<leader>qs    Restore this folder's session
<leader>qS    Pick a session (the one you leave is saved first)
```

In a floating terminal (lazygit) `Ctrl+h/j/k/l` go to the program; in a split terminal (`Ctrl+/`) they move between windows.

## Sending lines to an agent

In tmux, with Claude Code, Codex or agy in a pane of the same window:

```text
<leader>a     Put "@path#L10-24 " (Claude) or "path:10-24 " (Codex, agy) into its prompt
```

It takes the current line or the selection, asks which pane when there are several, and never presses Enter. It refuses while that agent is asking for a permission or an answer (its tmux mark, or a question on its screen), and when the file has unsaved changes.

## Database / SQL Workflow

Dadbod is integrated directly with Blink completion:

```text
<leader>db    Toggle Database UI
<leader>da    Add a database connection
<leader>df    Find the current database buffer
```

For SQLite:

```text
sqlite:/absolute/path/to/database.sqlite
```

SQL buffers receive table and column completion from the active Dadbod connection. Neovim's legacy SQL omni-completion is disabled so it does not compete with Blink/Dadbod.

DBUI query buffers do **not** execute automatically when saved. Execute deliberately with Dadbod UI's buffer-local:

```text
<leader>S     Execute query / selection
```

### SQLFluff dialect selection

SQL linting and formatting share `lua/config/sql.lua` so they always use the same dialect policy:

1. If the project explicitly specifies `dialect = ...` in `.sqlfluff`, `pyproject.toml`, `setup.cfg`, or `tox.ini`, SQLFluff is allowed to use that project setting.
2. Otherwise, an active Dadbod connection is inspected (`sqlite:`, `postgres:`, `mysql:`, `duckdb:`, etc.).
3. `mysql` and `plsql` filetypes provide a fallback hint.
4. Plain `.sql` with no other context falls back to ANSI SQL.

This means a Chinook-style SQLite connection automatically gets SQLite-aware SQLFluff behavior without making the entire config SQLite-specific.

## Turkish layout

Vim keys keep working with the Turkish (Q) layout on: in normal, visual and operator mode `ı ş Ş ğ ü Ğ Ü ö ç` act as `i ; : [ ] { } , .` (so `üd` is `]d`, `dığ` is `di[`, `Şw` is `:w`), also in macros, leader mappings, text objects, surround targets and the `;`/`,` repeat after `f`/`t`. Insert mode, the command line, searches and the letter after `f`, `t` or `r` are typed as they are.

Limits: searching `istanbul` does not match `İSTANBUL`; the key that types `"` on a US keyboard types a plain `i` in Turkish and cannot stand for a quote.

## Templates and undo history

`*.tmpl` files (chezmoi and the like) are highlighted as the file they produce (`x.kdl.tmpl` as KDL) but keep the filetype `template`, so no language server or formatter touches them.

Undo history is kept in `~/.local/state/nvim/undo`, so clearing the cache no longer deletes it; what was under `~/.cache/nvim/undo` is moved on the first start. `.env` files get no undo file.

## Editing & Navigation

The config intentionally consolidates overlapping functionality:

- `Snacks.words` owns LSP reference highlighting/navigation.
- `mini.diff` owns lightweight Git hunk visualization.
- `mini.icons` supplies the devicons-compatible API, so a separate `nvim-web-devicons` plugin is unnecessary.
- `mini.splitjoin` replaces the previous Treesj dependency while keeping the existing mappings:

```text
<leader>jm    Toggle split / join
<leader>jj    Join arguments
<leader>js    Split arguments
```

`mini.operators` and Snacks keep Neovim 0.12's native `gr*` LSP mappings intact (`grr` opens Snacks LSP references; `gra`, `grn`, `gri`, `grt` remain reachable; `gX` opens URLs with Neovim's built-in handler; `<Esc><Esc>` exits `Snacks.terminal` insert mode so `<Esc>` passes through to TUIs). Its replace operator uses the leader namespace:

```text
<leader>r{motion}    Replace text covered by a motion with a register
<leader>rr           Replace the current line
```

Project-wide interactive search/replace:

```text
<leader>sr    Open Grug Far
```

Aerial remains available but is loaded only when requested:

```text
<leader>oa    Toggle outline
<leader>os    Search symbols through Aerial / Snacks
```

Files:

```text
<leader>e     Explorer beside the text
<leader>-     Yazi over the text, at this file; Enter opens what is selected, q goes back
```

Several cursors are Neovim 0.13's own (`:help multicursor`): `Q` puts one, `]C` / `[C` go between them, `<Esc>` takes them all away and `gQ` brings them back.

## Structure

```text
~/.config/nvim/
├── init.lua
├── lua/
│   ├── config/
│   │   ├── lazy.lua          # lazy.nvim bootstrap, LazyFile event, plugin-spec import
│   │   ├── options.lua       # Core editor/environment options
│   │   ├── keymaps.lua       # Global mappings
│   │   ├── autocmds.lua      # Core lifecycle/filetype behavior
│   │   ├── theme.lua         # Syntax hues and UI colors, derived at run time
│   │   ├── dashboard.lua     # Start screen greeting and changed files
│   │   ├── agent-send.lua    # <leader>a: line references into an agent's tmux pane; files too, from Yazi (scripts/files-to-agent.lua)
│   │   ├── sql.lua           # Shared SQLFluff dialect resolution
│   │   └── update.lua        # :NvimUpdate (required only when the command runs)
│   ├── lualine/themes/       # Statusline theme fed by theme.lua
│   └── plugins/              # Modular lazy.nvim plugin specs
└── lazy-lock.json
```

Every file under `lua/plugins/` is discovered automatically. Adding a plugin spec does not require editing `lazy.lua`.

Plugins are **lazy by default** (`defaults.lazy = true`), so every spec must declare what loads it: an `event`, `ft`, `cmd`, `keys`, or `lazy = false` for the few that must start eagerly (Snacks, the colorscheme, Treesitter). Use `event = "LazyFile"` for anything that only matters once a real file is open.

## Performance Design

- Core Neovim options initialize before eager plugins.
- Plugin specs are auto-imported and lazy by default; each one is loaded by filetype, command, key, or event.
- LazyVim's `LazyFile` event (`BufReadPost`/`BufNewFile`/`BufWritePre`) loads LSP, Treesitter, linting and todo-comments only once a real file is open, never for the dashboard.
- Opening a file does not load the completion engine: `lsp.lua` hands the servers a static copy of blink.cmp's capabilities (the contract test compares the two), and blink loads on the first insert or command line.
- lazy.nvim does not check for plugin updates in the background; `:Lazy check` does it on request.
- mini.nvim is installed as separate modules (`mini.ai`, `mini.pairs`, `mini.icons`, `mini.diff`, `mini.operators`, `mini.move`, `mini.bracketed`, `mini.splitjoin`, `mini.hues`), each loaded when needed instead of the whole bundle at startup. `mini.icons` loads on first use and transparently stands in for `nvim-web-devicons`.
- Language servers are declared once in a single `servers` table in `lua/plugins/lsp.lua`, which drives configuration, enabling, and Mason installation.
- nvim-lint is the single linting engine (ALE was removed): linters are listed per filetype, skipped quietly when not installed, and run debounced.
- `nvim-treesitter-textobjects` provides the queries behind mini.ai's `af`/`ac`/`ao` textobjects (no extra keymaps).
- `:NvimUpdate` pulls the newest config, then shows the changed files and unsent commits and asks before anything goes to GitHub. It is a small command stub; `config/update.lua` is only required when it runs.
- `Snacks.bigfile` is the large-file gate; there is no competing low Treesitter size threshold. The one extra rule: a buffer with a line over 10,000 characters (an inline script in a saved web page) gets regex syntax instead of Treesitter highlighting, because such a line stalls the highlighter on keypresses; LSP and formatting stay on, and `<leader>uT` turns Treesitter back on.
- `:BigfileOff` gives a buffer caught by `Snacks.bigfile` (for example a minified HTML page) its real filetype back, so LSP, Treesitter and formatting (`<leader>cf`) work in it.
- Treesitter loads only for real files, not the empty dashboard path.
- Aerial, Colorizer, Render Markdown, Dadbod, SQL linting, venv selection, Crates and Grug Far are demand/filetype loaded.
- No duplicate Fidget/Noice LSP progress stack.
- No duplicate cursorword/manual LSP reference-highlighting stack.
- No duplicate icon provider.
- Unused built-in runtime archive/tutorial plugins are disabled.

To inspect startup cost with the existing Snacks profiler hook:

```bash
PROF=1 nvim
```

After pulling configuration/plugin changes, before restarting:

```vim
:Lazy restore
```

It installs the versions in `lazy-lock.json`. `:Lazy update` takes newer ones; commit `lazy-lock.json` afterwards.
