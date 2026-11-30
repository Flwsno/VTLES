# Calabruix — Hugo + Blowfish, deployed on GitHub Pages

A faithful rebuild of <https://calabruix.es> as a static [Hugo](https://gohugo.io/) site using the
[Blowfish](https://blowfish.page/) theme (v3.11.0, vendored in `themes/blowfish`), published to
GitHub Pages at **<https://vtles.com>**.

## What is inside

| Path | Purpose |
| --- | --- |
| `config/_default/` | Site, language (EN/CA), menu and theme configuration |
| `content/posts/` | Articles, organised as page bundles (`index.md` + `index.ca.md`) |
| `content/glossary/` | Glossary terms |
| `content/about`, `work`, `privacy` | Standalone pages |
| `assets/img/` | Site branding used by the theme (logo, background, author photo) |
| `static/CNAME` | Custom domain published with the site |
| `.github/workflows/hugo.yml` | Build + deploy pipeline for GitHub Pages |

Bilingual by design: the English source lives in `index.md`, the Catalan translation in
`index.ca.md` next to it. Hugo links the two automatically as translations.

## Local preview

```bash
hugo server -D          # http://localhost:1313
```

Build the production output:

```bash
hugo --gc --minify
```

The site needs the **extended** edition of Hugo (0.146.0 or newer).

## Deployment

Pushing to `main` triggers `.github/workflows/hugo.yml`, which builds the site and publishes it
through GitHub Pages. Required one-time repository settings:

1. **Settings → Pages → Build and deployment → Source: GitHub Actions**
2. **Settings → Pages → Custom domain:** `vtles.com`
3. DNS at your domain registrar:

   | Type | Name | Value |
   | --- | --- | --- |
   | A | `@` | `185.199.108.153` |
   | A | `@` | `185.199.109.153` |
   | A | `@` | `185.199.110.153` |
   | A | `@` | `185.199.111.153` |
   | AAAA | `@` | `2606:50c0:8000::153` |
   | AAAA | `@` | `2606:50c0:8001::153` |
   | AAAA | `@` | `2606:50c0:8002::153` |
   | AAAA | `@` | `2606:50c0:8003::153` |
   | CNAME | `www` | `<your-github-username>.github.io` |

   Then enable **Enforce HTTPS** in the Pages settings once the certificate is issued.

## Customising

- **Site title, menus, colours:** `config/_default/params.toml` and the `menus.*.toml` files.
- **Language labels and date formats:** `config/_default/languages.*.toml`.
- **Author card and homepage hero:** the `[author]` block in `params.toml`.
- **Add an article:** create `content/posts/<section>/<slug>/index.md` with front matter
  (`title`, `date`, `description`, `categories`, `tags`, optional `featuredImage`) and, if
  translated, an `index.ca.md` alongside it.

## Content, licensing and attribution

- The text of the articles, the "About" and "Work" pages, and the site structure are reproduced
  from <https://calabruix.es> by Jaume Sabater, which publishes them under
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). This repository keeps that
  attribution and the same licence for the reproduced text.
- The Blowfish theme is MIT licensed; its licence is in `themes/blowfish/LICENSE`.
- The logo, the homepage background photograph (credited on the About page to Korawat
  Thatinchan), the author portrait and the article illustrations remain the property of their
  respective owners. Article `featuredImage` values point at the origin site's URLs rather than
  copying the files here. **Replace these with your own assets before using this as your own
  public site.**
