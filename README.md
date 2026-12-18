# CSV Editor

A small native macOS app that opens `.csv` files in a spreadsheet grid and saves them back as CSV.
It handles only CSV (`public.comma-separated-values-text`).

## Build and install

```sh
./scripts/build-app.sh            # builds "build/CSV Editor.app"
./scripts/build-app.sh --install  # also copies it to ~/Applications
swift test                        # parser and grid tests
```

Requires Xcode (or its command line tools) and macOS 13 or later.

To make it open `.csv` files on double-click, choose **CSV Editor > Make Default App for CSV Files**,
or in Finder use **Get Info > Open with > CSV Editor > Change All…**.

## What is preserved on save

- Text encoding: UTF-8, UTF-8 with BOM, UTF-16, Shift_JIS (Windows-31J), Windows-1252 (detected when opening; change under **Format > Text Encoding**)
- Line endings: LF / CRLF / CR (**Format > Line Endings**)
- Whether the file ends with a newline
- Quoted fields with commas, quotes and line breaks

Rows shorter than the widest row are padded with empty fields when the file is opened.

## Keys

| Key | Action |
| --- | --- |
| Arrows, Tab, Shift-Tab | Move (Shift-arrows extend the selection; ⌘-arrows jump to the edge) |
| Type, Return, F2, ⌃I, double-click | Edit a cell (typing replaces its content; the others keep it) |
| Return / Tab while editing | Commit and move down / right (Esc cancels, ⌥Return adds a line break) |
| Delete | Clear the selected cells |
| ⌘C / ⌘X / ⌘V | Copy, cut, paste as tab-separated cells (works with Numbers, Excel, Google Sheets) |
| ⌥↑ ⌥↓ ⌥← ⌥→ | Insert row above / below, column left / right |
| ⌘F, ⌘G, ⇧⌘G | Find, find next, find previous |

Click a column letter or a row number to select the whole column or row. Drag the border between
two column letters to resize a column; double-click that border to fit the column to its content. Typing in the empty area
past the data adds rows and columns.

**View > Freeze First Row / Freeze First Column** keep row 1 and column A in place while scrolling.
The choice is remembered for the next windows you open.
