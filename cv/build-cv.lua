--[[
Builds the PDF of the CV, before each render:
  1. gather() reads the publications, projects, teaching, and talks of the site;
  2. the result goes to cv/_site-data.json (git-ignored);
  3. Quarto's own Typst turns cv/cv.typ + cv/cv.yml + this file into the PDF
     (git-ignored too).
Nothing is compiled when nothing has changed, so `quarto preview` does not loop,
and the date in the footer is the month of the last real change.
Run by `project: pre-render:` in _quarto.yml, or: quarto run cv/build-cv.lua
]]

local DATA  = "cv/_site-data.json"
local STAMP = "cv/_build.sha1"
local PDF   = "files/cv/valentin-mathieu-cv.pdf"
local ME    = "Mathieu, V."

local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("a"); f:close()
  return s
end

local function write(path, s)
  local f = assert(io.open(path, "wb")); f:write(s); f:close()
end

-- One formatted APA reference (a list of Pandoc inlines) as Typst markup, with
-- my name in bold.
local function to_typst(inlines)
  local out, i = pandoc.Inlines {}, 1
  while i <= #inlines do
    local a, b, c = inlines[i], inlines[i + 1], inlines[i + 2]
    local is_me = a.t == "Str" and b and b.t == "Space" and c and c.t == "Str"
      and a.text == "Mathieu," and c.text:sub(1, 2) == "V."
    if is_me then
      out:insert(pandoc.Strong(pandoc.Str(ME)))
      if #c.text > 2 then out:insert(pandoc.Str(c.text:sub(3))) end
      i = i + 3
    else
      out:insert(a); i = i + 1
    end
  end
  local s = pandoc.write(pandoc.Pandoc { pandoc.Plain(out) }, "typst", { wrap_text = "none" })
  return (s:gsub("%s+$", ""))
end

--[[ Reads the real files of the site -- there is no copy of any of this in
cv/cv.yml -- and returns:
{
  publications = { { title = "Articles", items = { "<typst markup>", ... } }, ... },
  projects     = { { dates=, title=, place=, text= }, ... },
  teaching     = { { title = "Current", items = { { dates=, title=, place=, list = {...} }, ... } }, ... },
  talks        = { { title = nil or "...", items = { { dates=, title=, event=, place= }, ... } }, ... },
}
cv/_site-data.json, written just below, is what the last render produced. ]]

local stringify = pandoc.utils.stringify

local function str(x)
  if x == nil then return nil end
  local s = stringify(x)
  if s == "" then return nil end
  return s
end

local function as_list(x)
  if x == nil then return {} end
  if pandoc.utils.type(x) ~= "List" then return { x } end
  return x
end

-- The bits that are there, in order, or nil when none is. Takes plain strings
-- and YAML values alike.
local function join(parts, sep)
  local out = {}
  for _, p in ipairs(parts) do
    local s = str(p)
    if s then table.insert(out, s) end
  end
  return #out > 0 and table.concat(out, sep) or nil
end

-- An en dash between two years, wherever a data file wrote a hyphen.
local function dashes(s)
  if not s then return nil end
  return (s:gsub("(%d%d%d%d)%-(%d%d%d%d)", "%1\u{2013}%2"))
end

local function meta_of(text)
  return pandoc.read(text, "markdown").meta
end

local function front_matter(file)
  return meta_of(assert(read(file), "CV: no " .. file))
end

-- The YAML data files of the site are top-level sequences, and pandoc only
-- reads YAML inside a metadata block: indent the file and give it a key.
local function yaml_list(file)
  local txt = assert(read(file), "CV: no " .. file)
  return as_list(meta_of("---\nitems:\n" .. txt:gsub("[^\n]+", "  %0") .. "\n---\n").items)
end

-- ---- Publications

-- The groups and the order of the Research page, with Reports and Thesis under
-- the one heading the CV prints them under.
local PUB_GROUPS = {
  { title = "Articles",           dirs = { "research/articles" } },
  { title = "Working papers",     dirs = { "research/working-papers" } },
  { title = "Thesis and reports", dirs = { "research/theses", "research/reports" } },
}

local function publication(dir)
  local meta = front_matter(dir .. "/index.qmd")
  -- The APA reference html/research/build-references.lua built for the site:
  -- it runs just before this script and writes it to the item's gitignored
  -- _metadata.yml, so the CV and the page can never say different things.
  local gen = assert(read(dir .. "/_metadata.yml"),
    "CV: no " .. dir .. "/_metadata.yml -- html/research/build-references.lua must run first")
  local ref = assert(meta_of("---\n" .. gen .. "\n---\n")["pub-reference"],
    "CV: no pub-reference in " .. dir .. "/_metadata.yml")

  -- Back through HTML, so the markup the site built (bold, italics, links)
  -- comes back as a real AST rather than raw tags. Then: the DOI on the same
  -- line, because a line is worth more in a CV than on a page, and a
  -- coauthor's name as plain text, because here only an address earns the
  -- accent colour.
  local html = pandoc.write(pandoc.Pandoc { pandoc.Plain(ref) }, "html", { wrap_text = "none" })
  local inlines = pandoc.Plain(pandoc.utils.blocks_to_inlines(pandoc.read(html, "html").blocks)):walk {
    LineBreak = function() return pandoc.Space() end,
    Link = function(l) if stringify(l.content) ~= l.target then return l.content end end,
  }.content

  local cit = meta.citation or {}

  -- Where a working paper stands, unless the reference says it already:
  -- `citation.status` prints "(in press)" and `citation.genre` prints
  -- "[Manuscript in preparation]".
  local status = meta["pub-status"] and str(meta["pub-status"].status)
  if status and not (cit.status or cit.genre) then
    inlines:insert(pandoc.Space())
    inlines:insert(pandoc.Str(status .. "."))
  end

  -- A page carries its address in the link bar; a PDF has nowhere else to put
  -- it. Items with a DOI already end with theirs, hence the test.
  local hal = meta["pub-info"] and str(meta["pub-info"].hal)
  local addr = str(cit.url) or (hal and "https://hal.science/" .. hal)
  if addr and inlines[#inlines].t ~= "Link" then
    inlines:insert(pandoc.Space())
    inlines:insert(pandoc.Link(pandoc.Str(addr), addr))
  end

  return { date = str(meta.date) or "", typst = to_typst(inlines) }
end

local function publications()
  local groups = {}
  for _, g in ipairs(PUB_GROUPS) do
    local items = {}
    for _, dir in ipairs(g.dirs) do
      for _, entry in ipairs(pandoc.system.list_directory(dir)) do
        local item = dir .. "/" .. entry
        if read(item .. "/index.qmd") then table.insert(items, publication(item)) end
      end
    end
    -- "date desc", the sort every listing on the Research page uses
    table.sort(items, function(a, b) return a.date > b.date end)
    local refs = {}
    for _, i in ipairs(items) do table.insert(refs, i.typst) end
    table.insert(groups, { title = g.title, items = refs })
  end
  return groups
end

-- ---- Projects

local function projects()
  local src = assert(read("projects/index.qmd"), "CV: no projects/index.qmd")

  -- Which project is research and which is teaching is said once on the
  -- Projects page: each listing names its own, and the heading above the div
  -- that shows it is the section's name. Reading the headings in the order
  -- the body writes them means a new or renamed section needs no edit here.
  local sections, heading = {}, nil
  for line in src:gmatch("[^\n]+") do
    local h = line:match("^##%s+(.-)%s*$")
    if h then heading = h end
    local id = line:match("^:::%s*{#([%w%-_]+)}")
    if id then table.insert(sections, { title = heading, id = id }) end
  end

  local contents = {}
  for _, listing in ipairs(as_list(front_matter("projects/index.qmd").listing)) do
    local id = str(listing.id)
    if id then contents[id] = as_list(listing.contents) end
  end

  local out = {}
  for _, section in ipairs(sections) do
    local group = {}
    for _, c in ipairs(contents[section.id] or {}) do
      local meta = front_matter("projects/" .. str(c))

      -- The page's own short description, less the question it opens with:
      -- `question:` is that sentence, and the CV has no room to ask it.
      local text = str(meta.description) or ""
      local question = str(meta.question)
      if question and text:sub(1, #question) == question then
        text = text:sub(#question + 1):gsub("^%s+", "")
      end

      local role = join(as_list(meta["role-short"]), "; ")
      if role and not role:match("[.!?]$") then role = role .. "." end

      -- The funder is left out: the description names it already ("An ADEME
      -- project ...").
      local coordinator = str((meta.facts or {}).coordinator)

      table.insert(group, {
        start = str(meta.start) or "",
        dates = dashes(str(meta.dates)),
        title = str(meta.title),
        place = coordinator and "Coordinated by " .. coordinator or nil,
        text = join({ text, role }, " "),
      })
    end
    -- "start desc", the sort both listings use
    table.sort(group, function(a, b) return a.start > b.start end)
    for _, e in ipairs(group) do e.start = nil end
    -- A section with no project is not printed
    if #group > 0 then table.insert(out, { title = section.title, items = group }) end
  end
  return out
end

-- ---- Teaching

-- The FIRS year of teaching/materials.yml and teaching/current.yml becomes one
-- entry with a list; this is how those entries say they are FIRS.
local FIRS = "FIRS (M.Sc. 2)"

-- In that list a course unit names its co-lead, from `with:`. An open material
-- names what it is, and the site has no field for that, so the one there is
-- says so here; a material with no line here is listed by its title alone.
local MATERIAL_NOTE = { ["SIGNAL: from disturbance to decision"] = "a serious game" }

local function course(e)
  return {
    dates = dashes(str(e.years)),
    title = str(e.title),
    place = join({ str(e.programme), str(e.institution) }, ", "),
  }
end

local function teaching()
  local current, units, years, seen = {}, nil, {}, {}
  -- The sections of the Teaching page, in its order: the major, the open
  -- materials, then the current courses.
  for _, file in ipairs({ "teaching/firs.yml", "teaching/materials.yml", "teaching/current.yml" }) do
    for _, e in ipairs(yaml_list(file)) do
      local title = str(e.title)
      if str(e.programme) == FIRS then
        if not units then
          units = { title = "Course units of the FIRS major", place = course(e).place, list = {} }
          table.insert(current, units)
        end
        local with = str(e["with"])
        local note = with and ("with " .. with) or MATERIAL_NOTE[title]
        table.insert(units.list, title .. (note and ", " .. note or ""))
        local y = str(e.years)
        if y and not seen[y] then
          seen[y] = true
          table.insert(years, y)
        end
      else
        local c = course(e)
        -- firs.yml holds the major itself, which I head rather than teach
        if file:find("firs", 1, true) then c.title = "Head of the " .. title .. " major" end
        table.insert(current, c)
      end
    end
  end
  if units then units.dates = join(years, ", ") end

  -- Newest first, by the last year of the span and then by its first, so
  -- "2022-2024" comes before "2021-2023" and both before "2019-2023".
  local past = {}
  for i, e in ipairs(yaml_list("teaching/past.yml")) do
    local first, last
    for y in (str(e.years) or ""):gmatch("%d%d%d%d") do
      first = first or tonumber(y)
      last = tonumber(y)
    end
    table.insert(past, { entry = course(e), first = first or 0, last = last or 0, seq = i })
  end
  table.sort(past, function(a, b)
    if a.last ~= b.last then return a.last > b.last end
    if a.first ~= b.first then return a.first > b.first end
    return a.seq < b.seq -- the file's order breaks a tie
  end)
  local past_items = {}
  for _, p in ipairs(past) do table.insert(past_items, p.entry) end

  return { { title = "Current", items = current }, { title = "Past", items = past_items } }
end

-- ---- Talks

local MONTHS = { "Jan.", "Feb.", "March", "April", "May", "June",
                 "July", "Aug.", "Sept.", "Oct.", "Nov.", "Dec." }

local function talks()
  local files = {}
  for _, f in ipairs(pandoc.system.list_directory("talks")) do
    if f:match("^talks_%d+%.yml$") then table.insert(files, f) end
  end
  table.sort(files, function(a, b) return a > b end)

  local items = {}
  for _, f in ipairs(files) do
    -- One entry per paper per year, as the Talks page groups them; a talk with
    -- no `paper:` is a group of its own.
    local groups, order, n = {}, {}, 0
    for _, t in ipairs(yaml_list("talks/" .. f)) do
      n = n + 1
      local date = str(t.date) or ""
      local y, m = date:match("^(%d%d%d%d)%-(%d%d)")
      local when = y and (MONTHS[tonumber(m)] .. " " .. y) or date
      -- `description` is the event, with its link and any "(in French)";
      -- stringify leaves the text and drops the tags
      local what = join({ str(t.description), str(t.location) }, ", ")

      local key = str(t.paper) or ("#" .. n)
      local g = groups[key]
      if not g then
        g = { dates = y, rows = {}, seq = #order + 1 }
        groups[key] = g
        table.insert(order, g)
      end
      table.insert(g.rows, {
        date = date,
        title = str(t.title),
        line = what and (when .. ": " .. what) or when,
      })
    end

    for _, g in ipairs(order) do
      table.sort(g.rows, function(a, b) return a.date > b.date end)
      -- The most recent title, when a paper was given under several
      g.title = g.rows[1].title
      g.date = g.rows[1].date
      g.list = {}
      for _, r in ipairs(g.rows) do table.insert(g.list, r.line) end
      g.rows = nil
    end
    table.sort(order, function(a, b)
      if a.date ~= b.date then return a.date > b.date end
      return a.seq < b.seq -- the file's order breaks a tie
    end)
    for _, g in ipairs(order) do
      g.date, g.seq = nil, nil
      table.insert(items, g)
    end
  end
  -- A talk records no kind, so there is nothing to make sections of: one list,
  -- newest first, with no subtitle.
  return { { items = items } }
end

local function gather()
  return {
    publications = publications(),
    projects = projects(),
    teaching = teaching(),
    talks = talks(),
  }
end

local site = gather()
for _, k in ipairs { "publications", "projects", "teaching", "talks" } do
  assert(site[k] and #site[k] > 0, "CV: nothing found on the site for '" .. k .. "'")
end

local body = pandoc.json.encode(site)
local stamp = pandoc.utils.sha1(body .. read("cv/cv.yml") .. read("cv/cv.typ"))
if stamp == read(STAMP) and read(PDF) then return end

site.updated = os.date("%B %Y")
write(DATA, pandoc.json.encode(site))
pandoc.system.make_directory("files/cv", true)
-- The Quarto that is rendering, which is on PATH locally but need not be in
-- CI: QUARTO_BIN_PATH is the path Quarto hands its own scripts.
local bin = os.getenv("QUARTO_BIN_PATH")
pandoc.pipe(bin and bin .. "/quarto" or "quarto", {
  "typst", "compile", "--root", ".", "--font-path", "cv/fonts", "--ignore-system-fonts",
  "cv/cv.typ", PDF,
}, "")
write(STAMP, stamp)
print("CV built: " .. PDF)
