<div align="center">
  <h1>📝&nbsp;&nbsp;mdn.nvim&nbsp;&nbsp;📝</h1>

  <p><em>Minimal Markdown utilities for Neovim</em></p>
</div>

---

## 💡 Motivation

Most Markdown plugins do too much. mdn.nvim does exactly a few things:

1. **Smart list continuation** — press Enter and the next list item appears automatically
2. **Bullet/checkbox cycle** — `<C-k>` cycles: blank → bullet → [ ] → [~] → [x] → bullet
3. **Concealed list markers** — shows padded symbols for list items and checkbox states; keeps the current line editable
4. **Stable Markdown rendering** — shows links as labels and hides fence markers without collapsing source rows or payload; tables draw box lines, line up their columns and scroll sideways when they are wider than the window
5. **Yank link** — `yl` copies the whole Markdown link, or just the URL of a bare link
6. **Ordered list renumbering** — numbers fix themselves after you insert, delete, paste, or move items
7. **Table fit** — cells get padded so columns line up in the source, not only in the rendered view

Built from the [base.nvim](https://github.com/S1M0N38/base.nvim) template.

## ⚡️ Requirements

- [Neovim](https://github.com/neovim/neovim) ≥ 0.13 (nightly from 2026-10-31 or newer, for conceal-aware `wrap`)

## 📦 Installation

### vim.pack (Neovim 0.12+)

```lua
vim.pack.add({ "https://github.com/nikbrunner/mdn.nvim" }, { load = true })
```

### lazy.nvim

```lua
{
  "nikbrunner/mdn.nvim",
  ft = { "markdown" },
}
```

## 🚀 Usage

### List Continuation (auto_continue = true)

- Unordered lists (`-`, `*`, `+`): continues with same marker
- Ordered lists (`1.`, `2)`, ...): auto-increments number
- Task lists (`- [ ]`): continues with empty checkbox
- Empty items (`- `): terminates (inserts blank line)
- Lines inside code blocks are left alone

### Ordered List Renumbering (auto_renumber = true)

After every edit, in Normal and Insert mode, ordered lists number their items
from 1. Nested lists count on their own, and nested content shifts with its
marker when `9.` becomes `10.`. One `u` undoes the edit together with the
renumbering.

### Table Fit (auto_fit = true)

When you leave Insert mode, or after a Normal-mode edit inside a table, mdn.nvim
pads every cell so the columns line up in the source:

```markdown
| name | qty |
|:-|-:|
| Müller | 3 |
```

becomes

```markdown
| name   | qty |
| :----- | --: |
| Müller | 3   |
```

Widths are measured on screen, so umlauts and icons line up. Alignment colons
are kept, short rows get empty cells, and no text is removed.

### Checkbox Cycle (`<C-k>`)

| Step | Starting line    | `<C-k>` result                       |
| ---- | ---------------- | ------------------------------------ |
| 1    | _(blank)_        | `- ` (or configured `bullet_marker`) |
| 2    | `- buy milk`     | `- [ ] buy milk`                     |
| 3    | `- [ ] buy milk` | `- [~] buy milk`                     |
| 4    | `- [~] buy milk` | `- [x] buy milk`                     |
| 5    | `- [x] buy milk` | `- buy milk`                         |

In Visual mode, every selected line advances one step by its own state;
indentation is untouched.

Works in both Normal and Insert mode. The default `<C-k>` mapping takes precedence
over Neovim's Insert-mode digraph entry in Markdown buffers.

> [!TIP]
> For indenting/outdenting list items in Insert mode, use Neovim's built-in
> `<C-t>` / `<C-d>` (see `:h i_CTRL-T`).

### Yank Link (`yl`)

| Cursor on                         | Yanked                        |
| --------------------------------- | ----------------------------- |
| `[docs](https://example.com)`     | `[docs](https://example.com)` |
| `https://example.com.` (bare URL) | `https://example.com`         |
| anything else                     | native `yl`                   |

Yanks into `v:register`, so `"+yl` and `clipboard=unnamedplus` work as usual.

### Commands

| Command       | Action                                                        |
| ------------- | ------------------------------------------------------------- |
| `:Mdn toggle` | Toggle checkbox (no bullet creation). Accepts a visual range. |

## ⚙️ Configuration

```lua
vim.g.mdn_config = {
    lists = {
        auto_continue = true,      -- enable/disable list continuation
        bullet_marker = "-",       -- marker for new bullets ("-", "*", "+")
        auto_renumber = true,      -- renumber ordered lists after every edit
    },
    tables = {
      auto_fit = true,           -- pad table cells so columns line up in the source
    },
    mappings = {
      cycle_key = "<C-k>",       -- bullet/checkbox cycle key (set to "" to disable)
      yank_link_key = "yl",      -- yank link under cursor (set to "" to disable)
    },
    rendering = {
      conceallevel = 2,          -- Markdown window conceal level (0 through 3)
      concealcursor = "",        -- modes that keep conceal active on the cursor line
      horizontal_rule = "╌",     -- text repeated across the window on a horizontal rule
    },
    conceal = {
      listitem = { pattern = "[-+*]%s", replace = "• " },
      unchecked = { pattern = "%[%s%]%s", replace = "󰄱 " },
      checked = { pattern = "%[[xX]%]%s", replace = "󰄲 ", hl = "DiagnosticOk" },
      partial = { pattern = "%[~%]%s", replace = "󰡖 ", hl = "DiagnosticWarn" },
      defer = { pattern = "%[>%]%s", replace = "󰁔 ", hl = "DiagnosticWarn" },
      scheduled = { pattern = "%[<%]%s", replace = "󰃰 ", hl = "DiagnosticInfo" },
      event = { pattern = "%[o%]%s", replace = "󰃭 ", hl = "DiagnosticInfo" },
      canceled = { pattern = "%[%-]%s", replace = "󱋭 " },
    },
}
```

Set `vim.g.mdn_config` before the package manager loads the plugin.

mdn.nvim relies on Neovim's conceal-aware `wrap`, where wrapped lines break at
the width you see, and does not load on builds without it. `rendering.conceallevel`
and `rendering.concealcursor` apply with `:setlocal`, once per buffer in each
window, so a later manual change stays. `conceallevel = 0` turns conceal off.

By default, valid links render without brackets, destinations, or a trailing
reserved cell. Fenced-code delimiters and language markers are hidden while
both fence rows and all payload remain visible. Moving a window's cursor onto a
concealed source line reveals that line; separate windows reveal independently.
If the Markdown parser or highlight query is unavailable, mdn.nvim leaves the
source readable without raising an error.

Tables line up on screen even when their source is not padded. Every
row stays on one screen line, also with `wrap`
([ADR 1](docs/adr/0001-table-rows-stay-on-one-screen-line.md)). A table wider
than the window scrolls sideways as a whole when the cursor moves into a cell
that is cut off; `j` and `k` keep the column. Insert mode shows the source of
the cursor row. A buffer open in several windows uses the narrowest one.

While the cursor or a Visual selection is in a table, mdn.nvim sets
`concealcursor` to `nvc`, so the row under the cursor stays drawn. Your own
value returns when the cursor leaves.

Horizontal rules (`---`, `***`, `___`) fill the window with
`rendering.horizontal_rule`, except on the cursor line. Frontmatter and setext
heading underlines stay as written.

## 📖 Documentation

Full docs: `:help mdn.txt` | Health: `:checkhealth mdn`

## 🙏 Acknowledgments

- [base.nvim](https://github.com/S1M0N38/base.nvim) — plugin template
- [mdnotes.nvim](https://github.com/ymic9963/mdnotes.nvim) — reference patterns
