-- Pre-render script: build the formatted reference for each research item from
-- its `citation:` metadata and write it to that item's _metadata.yml as
-- `pub-reference`, where both the listing (html/research/listing.ejs) and
-- the title block (html/research/title-block.html) can see and use it.
--
-- Listings read each item's YAML (front matter + directory _metadata.yml), not
-- metadata set by filters, so this has to happen before rendering. It runs via
-- `pre-render` in _quarto.yml; the generated _metadata.yml files are gitignored.
--
-- Formatting comes from html/research/apa.csl (APA 7th edition, the official
-- CSL style; licence in apa.csl.LICENSE.txt). APA is an author-date style, so
-- the formatted entry comes out of the generated bibliography, not out of a
-- footnote the way a notes style gives it, and names are passed as family and
-- given rather than as literals, so the style can initialise them itself.
--
-- Three things are added on top of the style: my name in bold, coauthor names
-- linked to their `url:` from the `author:` list in the YAML front matter, and
-- the DOI on a line of its own after the entry. The DOI is deliberately kept
-- out of the CSL item, so the style never prints it inline.
--
-- If I ever need to fully override stuff, a manually written `pub-reference`
-- entry in an item's front matter takes precedence over the generated one
--
-- The same generated file also carries `categories`: the tags of an item are
-- written in its front matter as separate fields, `topics:`, `methods:` and
-- (projects only) `funders:`, and this flattens them into the one `categories`
-- list, in that order, that Quarto's listing, its category menu and the title
-- block all read. So adding a tag means editing that page's index.qmd and
-- nothing else, and the groups are known from the data instead of from a list
-- kept in a script.
--
-- It does the same for the project pages (projects/<slug>/index.qmd), which
-- have no `citation:` and so get no reference, only their tags. Research and
-- Projects share one vocabulary, so the tags of both are counted and checked
-- together here rather than twice.
--
-- Every render prints the tags with their counts and warns about the usual
-- slips (a near-duplicate spelling, a tag used in two groups, a page with no
-- tag, a hand-written `categories`), without stopping the render.

local stringify = pandoc.utils.stringify
local path = pandoc.path

local CSL = "html/research/apa.csl"
local ME = "Valentin Mathieu"

local function str(x)
  if x == nil then return nil end
  local s = stringify(x)
  if s == "" then return nil end
  return s
end

local function read_file(file)
  local f = io.open(file, "r")
  if not f then return nil end
  local txt = f:read("a")
  f:close()
  return txt
end

-- Names can be strings ("Valentin Mathieu"), maps with `name`/`url` (front
-- matter `author:`), or Zotero/CSL maps with `family`/`given` (or `literal`).
-- Keep family and given apart: an author-date style needs them to initialise
-- the given name ("Mathieu, V."). A plain string is split on its last space,
-- which is all our names need.
local function names(list)
  local out = {}
  if list == nil then return out end
  if pandoc.utils.type(list) ~= "List" then list = { list } end
  for _, a in ipairs(list) do
    local name, family, given, url
    if type(a) == "table" and (a.family or a.given) then
      family, given = str(a.family), str(a.given)
      name = table.concat(pandoc.List({ given, family }):filter(function(x) return x end), " ")
    else
      if type(a) == "table" and (a.name or a.literal) then
        name, url = str(a.name or a.literal), str(a.url)
      else
        name = str(a)
      end
      if name then
        given, family = name:match("^(.*)%s+(%S+)$")
        family = family or name
      end
    end
    if name then table.insert(out, { name = name, family = family, given = given, url = url }) end
  end
  return out
end

local function csl_names(list)
  local out = {}
  for _, n in ipairs(list) do
    if n.family then
      table.insert(out, { family = n.family, given = n.given })
    else
      table.insert(out, { literal = n.name })
    end
  end
  return out
end

-- What apa.csl makes of a given name: every word initialised, hyphens kept
-- ("Jean-Marc" -> "J.-M.", "David W." -> "D. W."). Used to find the rendered
-- name in the finished entry, so it can be linked or set in bold.
local function initials(given)
  if not given then return nil end
  local words = {}
  for word in given:gmatch("%S+") do
    local parts = {}
    for part in word:gmatch("[^%-]+") do
      table.insert(parts, pandoc.text.upper(pandoc.text.sub(part, 1, 1)) .. ".")
    end
    table.insert(words, table.concat(parts, "-"))
  end
  return table.concat(words, " ")
end

local function rendered_name(n)
  local ini = initials(n.given)
  if not n.family then return n.name end
  if not ini then return n.family end
  return n.family .. ", " .. ini
end

-- Dates can be strings ("2021-07") or Zotero-style maps ({year, month, day})
local function date_parts(x)
  local parts = {}
  if type(x) == "table" and x.year then
    for _, k in ipairs({ "year", "month", "day" }) do
      if x[k] then table.insert(parts, tonumber(str(x[k]))) end
    end
  else
    for d in str(x):gmatch("%d+") do table.insert(parts, tonumber(d)) end
  end
  return { ["date-parts"] = { parts } }
end

-- Keep citeproc from title-casing things like transliterated titles
local function nocase(s)
  if not s then return nil end
  return pandoc.Inlines({ pandoc.Span(pandoc.Inlines(s), pandoc.Attr("", { "nocase" })) })
end

local function build_reference(meta, dir)
  local cit = meta.citation
  local authors = names(cit.author or meta.author)

  -- Coauthor URLs always come from the front matter `author:` list, even when
  -- `citation.author` (e.g. pasted from Zotero) is the source of the names
  local urls = {}
  for _, a in ipairs(names(meta.author)) do
    if a.url then urls[a.name] = a.url end
  end

  -- A publication written in another language says so once, `pub-lang:` in
  -- its front matter, and its title is marked with it here as well as in the
  -- page's header (html/research/title-block.html)
  local lang = str(meta["pub-lang"])
  local title = cit.title or meta.title
  if lang then
    title = pandoc.Inlines({
      pandoc.Span(pandoc.Inlines(str(title)), pandoc.Attr("", {}, { { "lang", lang } })),
    })
  end

  local item = {
    id = "item",
    type = str(cit.type),
    -- Pass the title as parsed Markdown (not a plain string) so things like
    -- [marginaleffects]{.nocase} keep citeproc from title-casing them
    title = title,
    author = csl_names(authors),
    -- The journal name is printed as the data spells it: APA title-cases a
    -- container title, which is wrong for a French one ("Revue forestière
    -- française"). Our English journal names are already written in the case
    -- APA wants, so nothing else moves.
    ["container-title"] = nocase(str(cit["container-title"])),
    volume = str(cit.volume),
    issue = str(cit.issue),
    page = str(cit.page),
    -- A thesis or a manuscript that is online reads differently in APA: the
    -- university moves inside the brackets, and "[Unpublished manuscript]"
    -- drops. The URL itself is not printed by the style for these types.
    URL = str(cit.url),
    publisher = str(cit.publisher),
    ["publisher-place"] = str(cit["publisher-place"]),
    genre = str(cit.genre),
    ["chapter-number"] = str(cit["chapter-number"]),
    edition = str(cit.edition),
    ["reviewed-title"] = str(cit["reviewed-title"]),
    ["original-title"] = nocase(str(cit["original-title"])),
    -- An accepted paper with no issue yet: `status: "in press"` puts "(in
    -- press)" where the year goes. APA prints the date in preference to the
    -- status, so only one of the two is passed; the page keeps its
    -- `citation.issued` either way, for the citation_* meta tags.
    status = str(cit.status),
  }
  if not item.status then item.issued = date_parts(cit.issued or meta.date) end
  if cit.editor then item.editor = csl_names(names(cit.editor)) end
  if cit.translator then item.translator = csl_names(names(cit.translator)) end
  if cit["reviewed-author"] then item["reviewed-author"] = csl_names(names(cit["reviewed-author"])) end

  local doc = pandoc.Pandoc(
    { pandoc.Para({ pandoc.Cite({ pandoc.Str("@item") }, { pandoc.Citation("item", "NormalCitation") }) }) },
    pandoc.Meta({ references = { item }, csl = CSL, lang = "en-US" })
  )
  local processed = pandoc.utils.citeproc(doc)

  -- An author-date style puts the formatted entry in the generated
  -- bibliography, as a Div per entry inside Div#refs
  local inlines
  pandoc.walk_block(pandoc.Div(processed.blocks), {
    Div = function(d)
      if not inlines and d.classes:includes("csl-entry") then
        inlines = pandoc.utils.blocks_to_inlines(d.content)
      end
    end
  })
  if not inlines then
    error("no bibliography entry came out of " .. CSL)
  end

  -- Unwrap plain and nocase spans (citeproc leaves them around, sometimes
  -- merged or nested), keeping any other spans
  local plain = pandoc.Plain(inlines):walk({
    Span = function(s)
      if s.identifier == "" and (#s.classes == 0 or (#s.classes == 1 and s.classes[1] == "nocase"))
        and #s.attributes == 0 then
        return s.content
      end
    end
  })
  local html = pandoc.write(pandoc.Pandoc({ plain }), "html", { wrap_text = "none" })
  html = html:gsub("%s+$", "")

  -- House style: link coauthors, bold me. The style prints "Mathieu, V.", not
  -- "Valentin Mathieu", so match that form and say so when it is not there,
  -- rather than leaving a name silently unlinked.
  for _, a in ipairs(authors) do
    local shown = rendered_name(a)
    local pat = shown:gsub("%p", "%%%0")
    if not html:find(pat) then
      io.stderr:write("build-references.lua: " .. dir .. ": no \"" .. shown .. "\" in the entry\n")
    elseif a.name == ME then
      html = html:gsub(pat, "<strong>" .. shown .. "</strong>", 1)
    else
      local url = urls[a.name] or a.url
      if url then
        html = html:gsub(pat, '<a href="' .. url .. '">' .. shown .. "</a>", 1)
      end
    end
  end

  -- The URL was passed for the brackets only: APA ends the entry with it, but
  -- here every address a reader needs is in the link bar under the reference
  local url = str(cit.url)
  if url then
    local pat = '%s*<a href="' .. url:gsub("%p", "%%%0") .. '">' .. url:gsub("%p", "%%%0") .. "</a>$"
    html = html:gsub(pat, "")
  end

  -- APA has one phrase for every unpublished manuscript, "[Unpublished
  -- manuscript]". `genre:` says it more precisely ("Manuscript in
  -- preparation") without touching the style, which ignores genre here.
  local genre = str(cit.genre)
  if genre and str(cit.type) == "manuscript" then
    html = html:gsub("%[Unpublished manuscript%]", "[" .. genre .. "]", 1)
  end

  -- The DOI goes on its own line, in the list and in each page's reference box
  local doi = str(cit.doi) or str(cit.DOI) or str(meta.doi)
  if doi then
    doi = doi:gsub("^https?://doi%.org/", "")
    local link = "https://doi.org/" .. doi
    html = html .. '<br><a href="' .. link .. '">' .. link .. "</a>"
  end

  return html
end

-- Find research items: research/<section>/<item>/index.qmd
local items = {}
for _, section in ipairs(pandoc.system.list_directory("research")) do
  local section_dir = path.join({ "research", section })
  local ok, entries = pcall(pandoc.system.list_directory, section_dir)
  if ok then
    for _, entry in ipairs(entries) do
      local qmd = path.join({ section_dir, entry, "index.qmd" })
      if read_file(qmd) then table.insert(items, path.join({ section_dir, entry })) end
    end
  end
end
table.sort(items)

-- and the projects: projects/<slug>/index.qmd. projects/index.qmd is the
-- listing page and projects/logos/ holds images, so neither has one.
local projects = {}
for _, entry in ipairs(pandoc.system.list_directory("projects")) do
  local dir = path.join({ "projects", entry })
  if read_file(path.join({ dir, "index.qmd" })) then table.insert(projects, dir) end
end
table.sort(projects)

-- A tag's bare form, for spotting two spellings of one tag: case, spaces,
-- hyphens and a final "s" all dropped ("Gravity models" -> "gravitymodel")
local function bare(s)
  return (pandoc.text.lower(s):gsub("[%s%-]", ""):gsub("s$", ""))
end

local function tags(meta, field)
  local out = {}
  local v = meta[field]
  if v == nil then return out end
  if pandoc.utils.type(v) ~= "List" then v = { v } end
  for _, t in ipairs(v) do
    local s = str(t)
    if s then table.insert(out, s) end
  end
  return out
end

-- The tag groups, in the order they are flattened into `categories`. Research
-- items use the first two, projects all three.
local GROUPS = { "topics", "methods", "funders" }
local SINGULAR = { topics = "topic", methods = "method", funders = "funder" }

-- name -> count, for the report; bare form -> spellings seen, for the warnings
local counts = { topics = {}, methods = {}, funders = {} }
local order = { topics = {}, methods = {}, funders = {} }
local spellings = {}

local function record(group, name)
  local c = counts[group]
  if c[name] == nil then
    c[name] = 0
    table.insert(order[group], name)
  end
  c[name] = c[name] + 1
  local key = bare(name)
  spellings[key] = spellings[key] or {}
  if not spellings[key][name] then spellings[key][name] = true end
end

local function warn(msg)
  io.stderr:write("build-references.lua: " .. msg .. "\n")
end

local function yaml_quote(s)
  return '"' .. s:gsub("[\\\"]", "\\%0") .. '"'
end

local function yaml_list(field, list)
  local out = field .. ":\n"
  for _, v in ipairs(list) do
    out = out .. "  - " .. yaml_quote(v) .. "\n"
  end
  return out
end

-- Percent-encode a tag for the fragment of its link, the way
-- encodeURIComponent does: everything but the unreserved characters, byte by
-- byte, so a UTF-8 accent comes out as its own two bytes. The title blocks
-- cannot do this themselves -- a pandoc template has no filter for it -- so
-- each tag's address is written here, beside its name.
-- The unreserved set is spelled out rather than written `%w`: Lua's `%w` is
-- the C library's isalnum, which in some locales calls the first byte of a
-- UTF-8 accent a letter and leaves it raw while encoding the second.
local function urlencode(s)
  return (s:gsub("[^A-Za-z0-9%-%._~]", function(c)
    return string.format("%%%02X", string.byte(c))
  end))
end

-- `name` for the reader, `url` for the href: the tags of a page, in order,
-- each linking to the listing it sorts, filtered on itself. Funders are left
-- out: a project shows its funder in the facts box and in the card's
-- subtitle, never in the tag row.
local function yaml_tag_links(base, lists)
  local out = "tag-links:\n"
  local n = 0
  for _, group in ipairs({ "topics", "methods" }) do
    for _, t in ipairs(lists[group]) do
      out = out .. "  - name: " .. yaml_quote(t) .. "\n" ..
        "    url: " .. yaml_quote(base .. "#category=" .. urlencode(t)) .. "\n"
      n = n + 1
    end
  end
  return n == 0 and "" or out
end

local written = 0

-- `reference` is true for a research item, which has a `citation:` to format,
-- and false for a project, which only has tags
local function process(dir, reference)
  local meta = pandoc.read(read_file(path.join({ dir, "index.qmd" })), "markdown").meta
  local body = ""

  if reference and meta.citation then
    local ok, ref = pcall(build_reference, meta, dir)
    if not ok then
      warn("failed for " .. dir .. ": " .. tostring(ref))
    else
      body = body .. "pub-reference: |-\n  " .. ref .. "\n"
    end
  end

  -- The tags, flattened into the `categories` the listing and the menu read
  if meta.categories then
    warn(dir .. ": hand-written `categories` in the front matter; use `topics:`, `methods:` and `funders:`")
  end
  local lists, flat = {}, {}
  for _, group in ipairs(GROUPS) do
    lists[group] = tags(meta, group)
    for _, t in ipairs(lists[group]) do
      record(group, t)
      table.insert(flat, t)
    end
  end
  if #flat == 0 then
    warn(dir .. ": no tag (`topics:` / `methods:` / `funders:`)")
  else
    body = body .. yaml_list("categories", flat)
    for _, group in ipairs(GROUPS) do
      body = body .. yaml_list(group, lists[group])
    end
    body = body .. yaml_tag_links(reference and "/research/" or "/projects/", lists)
  end

  if body ~= "" then
    local yml = "# Generated by html/research/build-references.lua from this page's\n" ..
      "# `citation:`, `topics:`, `methods:` and `funders:` metadata; don't edit by\n" ..
      "# hand (it's gitignored and rebuilt on render)\n" .. body
    local file = path.join({ dir, "_metadata.yml" })
    -- Only write when something changed so quarto preview doesn't loop
    if read_file(file) ~= yml then
      local f = io.open(file, "w")
      f:write(yml)
      f:close()
      written = written + 1
    end
  end
end

for _, dir in ipairs(items) do process(dir, true) end
for _, dir in ipairs(projects) do process(dir, false) end

-- One tag spelled two ways, or used as both a topic and a method
for _, names in pairs(spellings) do
  local seen = {}
  for name in pairs(names) do table.insert(seen, name) end
  if #seen > 1 then
    table.sort(seen)
    warn("these differ only by case, spaces or a final \"s\": " .. table.concat(seen, ", "))
  end
end
for i = 1, #GROUPS do
  for j = i + 1, #GROUPS do
    for name in pairs(counts[GROUPS[i]]) do
      if counts[GROUPS[j]][name] then
        warn('"' .. name .. '" is used as both a ' .. SINGULAR[GROUPS[i]] ..
          " and a " .. SINGULAR[GROUPS[j]])
      end
    end
  end
end

local function report(group)
  local c = counts[group]
  table.sort(order[group], function(a, b)
    return c[a] > c[b] or (c[a] == c[b] and a < b)
  end)
  local out = {}
  for _, name in ipairs(order[group]) do
    table.insert(out, name .. " (" .. c[name] .. ")")
  end
  return #out == 0 and "none" or table.concat(out, ", ")
end

for _, group in ipairs(GROUPS) do
  print("build-references.lua: " .. group .. ": " .. report(group))
end
print("build-references.lua: " .. #items .. " research items, " .. #projects ..
  " projects, " .. written .. " metadata files updated")
