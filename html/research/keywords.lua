--[[
The authors' own keywords, printed at the end of the Abstract section.

Two different things live on a publication page:

  * the **tags** are Valentin's own classification, written as two fields,
    `topics:` and `methods:`, which html/research/build-references.lua
    flattens into `categories` at pre-render. They sit under the title, they
    link to the Research page filtered on that tag, and they feed its Topics
    and Methods menus.
  * the **keywords** are the authors' terms, as the paper prints them. They
    appear on the publication page only.

The front matter's `keywords:` is the one place they are written: it also
feeds <meta name="keywords">, and html/research/title-metadata.html drops
Quarto's own keywords block, so nothing is printed twice. A publication with
no keywords gets no line. On a publication written in another language
(`pub-lang:`) the terms are marked with it.

Registered for the research folder in research/_metadata.yml.
]]

function Pandoc(doc)
  local kw = doc.meta.keywords
  if not kw or #kw == 0 then return nil end

  local terms = {}
  for _, k in ipairs(kw) do
    terms[#terms + 1] = pandoc.utils.stringify(k)
  end

  -- The line belongs to the Abstract section: find its heading, then the
  -- heading that ends it (## Related teaching, ## Citation…), if any.
  local start
  for i, b in ipairs(doc.blocks) do
    if b.t == "Header" and b.level == 2
      and pandoc.utils.stringify(b.content) == "Abstract" then
      start = i
      break
    end
  end
  if not start then
    io.stderr:write("keywords.lua: no '## Abstract' section, keywords not printed\n")
    return nil
  end

  local pos = #doc.blocks + 1
  for i = start + 1, #doc.blocks do
    if doc.blocks[i].t == "Header" and doc.blocks[i].level <= 2 then
      pos = i
      break
    end
  end

  -- The terms are the authors' own, so they are in the publication's
  -- language: `pub-lang:` marks them. The "Keywords:" label is the site's.
  local lang = doc.meta["pub-lang"] and pandoc.utils.stringify(doc.meta["pub-lang"])
  local words = pandoc.Inlines(table.concat(terms, ", "))
  if lang and lang ~= "" then
    words = pandoc.Inlines({ pandoc.Span(words, pandoc.Attr("", {}, { { "lang", lang } })) })
  end

  local line = pandoc.Inlines({ pandoc.Strong({ pandoc.Str("Keywords:") }), pandoc.Space() })
  line:extend(words)
  doc.blocks:insert(pos, pandoc.Para(line))
  return doc
end
