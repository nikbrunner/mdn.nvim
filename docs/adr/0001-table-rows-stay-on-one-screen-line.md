# 1. Table rows stay on one screen line

- Status: Accepted
- Date: 2026-12-22

## Context

A Markdown table can be wider than the window. With `wrap` on, its rows break
across several screen lines and the columns fall apart. This record decides how
mdn.nvim draws such a table while you read and move through it. Padding the
source does not settle it: a padded row wider than the window still wraps, and a
formatter can remove the padding again.

## Options

- **Scroll sideways.** Every row is one screen line. The table scrolls as a
  whole when the cursor moves into a cell that is cut off, while the text around
  it still wraps.
- **Cut long cells.** Wide cells end in `…`, and the row under the cursor shows
  its full text.
- **Wrap inside cells.** Virtual lines hold the rest of a cell, as in
  render-markdown.nvim.
- **Leave wide tables unrendered.** This is what markview.nvim does.

## Decision

Outside Insert and Replace mode every table row is one screen line, and a table
wider than the window scrolls sideways with the cursor. This needs a
`conceallevel` above 0, since 0 shows the raw source.

- Nothing shifts while you move with `j` and `k`.
- The usual Vim motions reach both ends of a table.
- Cutting cells lost in a trial: the row under the cursor wrapped and moved the
  rows below it.
- Wrapping inside cells lost because render-markdown.nvim users report that the
  layout jumps under the cursor and that a Visual selection does not show on
  those rows
  ([issue 711](https://github.com/MeanderingProgrammer/render-markdown.nvim/issues/711)).
- Leaving wide tables unrendered would keep their columns out of line
  ([markview.nvim issue 546](https://github.com/OXY2DEV/markview.nvim/issues/546)).

## Consequences

- A buffer open in several windows is laid out for the narrowest one.
- Insert and Replace mode show the source of the row under the cursor, which can
  wrap.
- `g0` and `g$` stop at the visible edge, so reaching the end of a table can
  take a second press.
- Enforced by: the screen test "keeps wide tables on one line per row and scrolls
  them sideways" in the render spec, for one-line rows, scrolling and vertical
  moves. Review covers Insert mode and the narrowest window.
