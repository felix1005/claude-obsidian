---
name: defuddle
description: "Strip clutter from web pages before ingesting into the wiki. Removes ads, navigation, headers, footers, and boilerplate: leaving clean readable markdown that saves 40-60% tokens. Auto-renders JS-heavy pages with headless chromium when static fetch comes up empty. Triggers on: defuddle, clean this page, strip this url, fetch and clean, clean web content before ingesting, strip ads, remove clutter, clean URL content, readable markdown from URL."
allowed-tools: Read Bash
---

# defuddle: Web Page Cleaner

Defuddle extracts the meaningful content from a web page and drops everything else: ads, cookie banners, nav bars, related articles, footers, social sharing buttons. What remains is the article body as clean markdown.

Use this before any URL ingestion. It is optional but strongly recommended. It cuts token usage by 40-60% on typical web articles and produces cleaner wiki pages.

**Substrate note (v1.7+)**: Unlike `obsidian-markdown` / `obsidian-bases` / `json-canvas` (where we defer to kepano/obsidian-skills as upstream), the `defuddle` skill is original to claude-obsidian — kepano's marketplace does not ship a defuddle skill. This is the canonical version. The underlying `defuddle-cli` is independent of either marketplace and lives at [github.com/kepano/defuddle](https://github.com/kepano/defuddle).

---

## Install

```bash
npm install -g defuddle-cli
```

Verify: `defuddle --version`

**JS-page fallback (optional).** Static defuddle fetches raw HTML — it can't see content that a SPA / JS-heavy page injects at runtime. If Playwright + chromium are present, `capture-url.sh` (below) automatically renders such pages in a real browser before cleaning. In this deployment both are baked into the image (see `/bootstrap/Dockerfile`); browsers live at the shared `PLAYWRIGHT_BROWSERS_PATH=/ms-playwright`. Without Playwright, capture still works for static pages and simply skips the render step.

---

## Usage

The CLI is `defuddle parse <source> --md`, where `<source>` is a URL **or** a local HTML file. `--md` (alias `--markdown`) emits markdown; without it you get cleaned HTML.

### Preferred: capture a URL (auto-handles JS pages)
```bash
skills/defuddle/capture-url.sh https://example.com/article
```
`capture-url.sh` tries a static `defuddle parse` first; if the result is thin (a JS shell), it renders the DOM with headless chromium and cleans that instead. Clean markdown to stdout; diagnostics to stderr. Tune the render trigger with `DEFUDDLE_MIN_CHARS` (default 300).

### Static only (no JS fallback)
```bash
defuddle parse https://example.com/article --md
```

### Save to .raw/
```bash
skills/defuddle/capture-url.sh https://example.com/article > .raw/articles/article-slug-$(date +%Y-%m-%d).md
```

### Add frontmatter header after saving
After capturing, prepend the source URL and fetch date:
```bash
SLUG="article-slug-$(date +%Y-%m-%d)"
{ echo "---"; echo "source_url: https://example.com/article"; echo "fetched: $(date +%Y-%m-%d)"; echo "---"; echo ""; \
  skills/defuddle/capture-url.sh https://example.com/article; } > .raw/articles/$SLUG.md
```

### Clean a local HTML file
```bash
defuddle parse page.html --md
```

---

## When to Use

**Use defuddle when:**
- Ingesting a news article, blog post, or documentation page from a URL
- The page has a lot of surrounding content (most web pages do)
- You want to stay within token budget on a long article
- The page is a SPA / JS-rendered app — `capture-url.sh` renders it before cleaning

**Skip defuddle when:**
- The source is already a clean markdown or PDF file
- The page is a dashboard or structured data with no article body (defuddle expects article-style content)
- defuddle is not installed and the article is short enough to process raw

---

## Fallback

Check availability:

```bash
which defuddle 2>/dev/null || echo "not installed"
```

- **defuddle missing:** use WebFetch directly. Less clean, still workable.
- **defuddle present, Playwright missing:** `capture-url.sh` still cleans static pages; JS-only pages will come back thin — fall back to WebFetch for those.
- **both present:** `capture-url.sh` handles static and JS pages transparently.

---

## Integration with /wiki-ingest

The `/wiki-ingest` skill checks for capture on URL ingestion automatically — you do not need to run it manually. When a URL is passed it calls `skills/defuddle/capture-url.sh <url>` if present (which includes the JS-render fallback), else bare `defuddle parse <url> --md`, else raw WebFetch.

To manually clean a page and save before ingesting:
1. Run the save command above
2. Then: `ingest .raw/articles/[slug].md`

---

## Files

| File | Role |
|------|------|
| `capture-url.sh` | Preferred entry point. Static defuddle → chromium render fallback → clean markdown. |
| `render.js` | Headless-chromium renderer (via global Playwright). Prints a page's fully-rendered DOM for defuddle to clean. Invoked by `capture-url.sh`; not usually run directly. |

---

## How to think (10-principle mapping)

When working on this skill, apply the 10-principle loop. See [`skills/think/SKILL.md`](../think/SKILL.md) for the canonical framework.

| # | Principle | Application here |
|---|-----------|-------------------|
| 1 | OBSERVE (ext) | Which URL? What's actually on the page? Don't assume the title matches the content. |
| 2 | OBSERVE (int) | Am I assuming the page has the content the user expects? Verify before extracting. |
| 3 | LISTEN | Did the user say "the article" (main content only) or "the link" (everything visible)? |
| 4 | THINK | Strip boilerplate, preserve structure, capture metadata. Quote URLs in shell to avoid injection. |
| 5 | CONNECT (lat) | How does this domain render? Static HTML or JS-injected? Thin static output is the signal to render. |
| 6 | CONNECT (sys) | Shells out to defuddle-cli (kepano) + Playwright chromium; output lands in `.raw/` for wiki-ingest pickup. |
| 7 | FEEL | Clean markdown that reads like the original, not boilerplate residue. |
| 8 | ACCEPT | Some pages don't extract well even rendered. Flag and move on; don't force when the heuristic loses. |
| 9 | CREATE | Markdown to stdout, redirected to `.raw/articles/<slug>-<date>.md`. |
| 10 | GROW | Extraction failures suggest a defuddle-cli upgrade, a render-timeout tweak, or an alternative extractor (trafilatura) — track them as backlog. |
