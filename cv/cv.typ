// The layout of the CV. No content here:
//   cv.yml          what exists only in the CV (edited by hand)
//   _site-data.json what comes from the site (written by build-cv.lua)
#let cv = yaml("cv.yml")
#let site = json(sys.inputs.at("data", default: "_site-data.json"))

#let fir = rgb("#2E7D32")
#let ink = rgb("#181512")
#let muted = rgb("#5b5852")
#let cols = (3.3cm, 1fr)

#set document(title: cv.name + ", CV", author: cv.name)
#set page(paper: "a4", margin: (x: 2cm, top: 1.8cm, bottom: 1.8cm), footer: context {
  set text(8pt, fill: muted)
  [#cv.name · #site.updated #h(1fr) #counter(page).display("1 / 1", both: true)]
})
#set text(font: "Plus Jakarta Sans", size: 9.2pt, fill: ink, lang: "en", region: "US")
#set par(leading: 0.68em, spacing: 0.68em)
#set list(marker: text(fill: fir)[•], body-indent: 0.5em, spacing: 0.6em)
#show link: set text(fill: fir)
#show heading.where(level: 1): it => block(above: 2em, below: 1.1em, sticky: true)[
  #text(12.5pt, weight: 700, fill: fir, it.body)
  #v(-0.55em)
  #line(length: 100%, stroke: 0.5pt + fir.lighten(60%))
]
#show heading.where(level: 2): it => block(above: 1.5em, below: 0.95em, sticky: true, text(9.8pt, weight: 700, it.body))

#let row(left, right, below) = block(breakable: false, below: below, grid(
  columns: cols, column-gutter: 0.4cm, text(8.6pt, fill: muted, left), right,
))

// A full entry: bold title, then place, work, text, and list, each on its own line.
#let entry(e) = row(e.at("dates", default: ""), {
  let parts = ()
  if "title" in e { parts.push(text(weight: 600, e.title)) }
  if "place" in e { parts.push(text(fill: muted, e.place)) }
  if "text" in e { parts.push(e.text) }
  parts.join(linebreak())
  let bullets = ()
  if "work" in e { bullets.push(emph(e.work)) }
  bullets += e.at("list", default: ())
  if bullets.len() > 0 { list(..bullets) }
}, 1.35em)

// A light entry, for long lists: title · event · place, on one line.
#let line-entry(e) = row(e.at("dates", default: ""), {
  let rest = ("event", "place").filter(k => k in e).map(k => e.at(k))
  if "title" in e { e.title } else { rest.remove(0) }
  if rest.len() > 0 { text(fill: muted, " · " + rest.join(" · ")) }
}, 1.05em)

#let groups(gs, show-item) = for g in gs {
  if g.at("title", default: none) != none { heading(level: 2, g.title) }
  for i in g.items { show-item(i) }
}

// Publications are ready-made Typst markup, produced from the site's APA references.
#let reference(s) = block(breakable: false, below: 1.15em, par(hanging-indent: 0.8cm, eval(s, mode: "markup")))

// ---- Header
#block(width: 100%, fill: fir.lighten(91%), radius: 4pt, inset: 0.6cm)[
  #text(25pt, weight: 700, cv.name)
  #v(0.2em)
  #text(11.5pt, weight: 600, fill: fir, cv.role) #h(0.4em) #text(fill: muted, cv.affiliation)
  #v(0.7em)
  #cv.summary
  #v(0.8em)
  #{
    set text(8.6pt)
    show link: set text(fill: ink)
    grid(columns: (auto, auto, auto), column-gutter: 0.8cm, row-gutter: 0.8em, ..cv.contacts.map(c => [
      #box(baseline: 15%, width: 1.35em, align(center, image("icons/" + c.icon + ".svg", height: 0.95em))) #link(c.url, c.text)
    ]))
  }
]

// ---- Sections
= Current position
#for e in cv.position { entry(e) }
= Education
#for e in cv.education { entry(e) }
= Past experience
#for e in cv.experience { entry(e) }
= Publications
#groups(site.publications, reference)
= Projects
#groups(site.projects, entry)
= Teaching
#groups(site.teaching, entry)
= Supervision
#groups(cv.supervision, line-entry)
= Talks
#groups(site.talks, entry)
= Collective responsibilities
#for e in cv.responsibilities { entry(e) }
= Skills
#for e in cv.skills { entry(e) }
