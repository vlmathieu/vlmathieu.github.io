-- Post-render script: keep alive the ten file addresses of the old Jekyll site
-- that were publicly linked from /publications/, /cv/ and the 2025-2026
-- filiere page, and that a Quarto alias cannot redirect — a `.pdf` URL is
-- served as application/pdf by its extension, so it cannot hold an HTML
-- redirect. Each one is copied from its current file in files/ to its old path
-- inside the output folder.
--
-- It runs as `post-render` in _quarto.yml, after Quarto has written the
-- sitemap and the search index, so the copies are in neither. The source tree
-- has no assets/ folder: these paths exist only in _site/, and nothing of this
-- site links to them.
--
-- A missing source stops the render, naming the file.
--
-- It runs with Quarto's own Lua, so there is nothing to install.

-- old path, inside the output folder = the current file, from the project root.
local KEEP = {
  -- Research, as /publications/ linked them
  { "assets/pdf/1-s2.0-S1389934123000254-main.pdf", "files/research/2023-mathieu-roda-article.pdf" },
  { "assets/pdf/ISS23-2-3-1.pdf",                   "files/research/2023-delacote-mathieu-montagne-huck-article.pdf" },
  { "assets/pdf/Manuscrit_Valentin_MATHIEU.pdf",    "files/research/2023-mathieu-thesis.pdf" },
  { "assets/pdf/Rapport_HyCGreen_Final.pdf",        "files/research/2020-mathieu-report.pdf" },
  { "assets/pdf/Report_Valentin_MATHIEU.pdf",       "files/research/2019-mathieu-report.pdf" },
  { "assets/pdf/mathieu_nedoncelle_2026_preprint.pdf", "files/research/2027-mathieu-nedoncelle-preprint.pdf" },
  -- The old address is R2; R3 has replaced it, so R3 is what it serves.
  { "assets/pdf/mathieu_shanafelt_2026_R2.pdf",     "files/research/2026-mathieu-shanafelt-R3.pdf" },
  -- CV, as /cv/ linked it. cv/build-cv.lua rebuilds that one file from the
  -- site at every render, so this address always serves the current CV.
  { "assets/rendercv/rendercv_output/Valentin_Mathieu_CV.pdf", "files/cv/valentin-mathieu-cv.pdf" },
  -- The two decks the 2025-2026 filiere page handed out
  { "assets/pdf/251112_International_Timber_Trade_Intro.pdf", "files/teaching/slides/filiere-foret-bois/2025-2026/2025-11-12-commerce-international.pdf" },
  { "assets/pdf/260105_International_Timber_Trade_Data.pdf",  "files/teaching/slides/filiere-foret-bois/2025-2026/2026-01-05-trade-data.pdf" },
}

local out_dir = os.getenv("QUARTO_PROJECT_OUTPUT_DIR") or "_site"

local function fail(message)
  io.stderr:write("keep-old-urls.lua: " .. message .. "\n")
  os.exit(1)
end

local function copy(src, dst)
  local input = io.open(src, "rb")
  if not input then fail("cannot read " .. src) end
  local bytes = input:read("a")
  input:close()

  pandoc.system.make_directory(pandoc.path.directory(dst), true)
  local output = io.open(dst, "wb")
  if not output then fail("cannot write " .. dst) end
  output:write(bytes)
  output:close()
  return #bytes
end

for _, pair in ipairs(KEEP) do
  local old_path, source = pair[1], pair[2]
  local size = copy(source, pandoc.path.join({ out_dir, old_path }))
  io.stderr:write(string.format("keep-old-urls.lua: /%s <- %s (%d bytes)\n", old_path, source, size))
end
