-- Shortcode that prints the BibTeX entry of a research page, copied straight
-- out of files/bib/papers.bib: the entry whose key is the page's
-- `citation.citation-key`, with the same fields in the same order.
--
-- papers.bib is the source of these blocks, so a visitor gets exactly what the
-- old Jekyll site handed out and there is one place to fix a field. Adding a
-- publication is one page plus one entry in papers.bib. The entry is not
-- rebuilt from `citation:` any more: Quarto's own BibTeX output title-cases
-- titles and misparses middle initials, and a second hand-written copy of each
-- entry would drift from the first.
--
-- Left out: the abstract, which is already on the page, and the fields al-folio
-- used for its own display -- two of which (`hal`, `altmetric`) the old site
-- printed without braces, which is not valid BibTeX.
--
-- LaTeX accents ({\'e}) are passed through untouched: they are what a BibTeX
-- file holds, and every reference manager reads them.
--
-- shortcut: values in "double quotes" and \{ escapes are not handled, because
-- papers.bib holds neither; add them to the two scanners below if it ever does.

local BIB = "files/bib/papers.bib"

local EXCLUDE = {
  abstract = true,
  abbr = true, bibtex_show = true, pdf = true, preview = true, hal = true,
  selected = true, altmetric = true, google_scholar_id = true, video = true,
}

local function read_bib()
  local dir = quarto.project and quarto.project.directory
  local file = dir and pandoc.path.join({ dir, BIB }) or BIB
  local f = io.open(file, "r")
  if not f then
    error("{{< bibtex >}}: cannot read " .. file)
  end
  local txt = f:read("a")
  f:close()
  return txt, file
end

-- The entry with this key: its type and its raw body, read to the brace that
-- closes it rather than to the first "}" (values hold braces of their own)
local function find_entry(txt, key)
  local from = 1
  while true do
    local s, e, etype, ekey = txt:find("@(%a+)%s*{%s*([^%s,]+)%s*,", from)
    if not s then return nil end
    if ekey == key then
      local depth, i = 1, e + 1
      while i <= #txt do
        local c = txt:sub(i, i)
        if c == "{" then
          depth = depth + 1
        elseif c == "}" then
          depth = depth - 1
          if depth == 0 then break end
        end
        i = i + 1
      end
      return etype, txt:sub(e + 1, i - 1)
    end
    from = e + 1
  end
end

-- Split a body on its top-level commas, so a comma inside {braces} stays put
local function split_fields(body)
  local out, depth, start = {}, 0, 1
  for i = 1, #body do
    local c = body:sub(i, i)
    if c == "{" then
      depth = depth + 1
    elseif c == "}" then
      depth = depth - 1
    elseif c == "," and depth == 0 then
      table.insert(out, body:sub(start, i - 1))
      start = i + 1
    end
  end
  table.insert(out, body:sub(start))
  return out
end

local function entry_for(key)
  local txt, file = read_bib()
  local etype, body = find_entry(txt, key)
  if not etype then
    error('{{< bibtex >}}: no entry "' .. key .. '" in ' .. file)
  end

  local kept = {}
  for _, chunk in ipairs(split_fields(body)) do
    local name, value = chunk:match("^%s*([%w_%-]+)%s*=%s*(.-)%s*$")
    if name and not EXCLUDE[name:lower()] then
      table.insert(kept, name:lower() .. " = " .. value)
    end
  end

  local lines = { "@" .. etype .. "{" .. key .. "," }
  for i, f in ipairs(kept) do
    table.insert(lines, "  " .. f .. (i < #kept and "," or ""))
  end
  table.insert(lines, "}")
  return table.concat(lines, "\n")
end

-- {{< bibtex >}}: emit a copyable BibTeX code block for the page; the heading
-- (usually `## Citation`) goes in the markdown wherever it should be
return {
  ["bibtex"] = function(args, kwargs, meta)
    local key = meta.citation and meta.citation["citation-key"]
    if not key then
      quarto.log.warning("{{< bibtex >}} used on a page without `citation.citation-key`")
      return pandoc.Null()
    end
    key = pandoc.utils.stringify(key)
    return pandoc.Blocks({ pandoc.CodeBlock(entry_for(key), pandoc.Attr("", { "bibtex" })) })
  end
}
