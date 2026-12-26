# sitegen

A static site generator: a folder of Markdown files becomes a web site with an index, tag pages, a news feed and a search index.
Three modules, no dependencies.

```
cypra run sitegen.cyp demo out -v
cypra run sitegen.cyp demo out --drafts --page-size 10
cypra test template.cyp
```

`cypra build sitegen.cyp -o sitegen` makes a program of its own: `./sitegen demo out`.

| File | What it does |
|---|---|
| `sitegen.cyp` | reads the posts, renders the pages, writes only what changed and removes pages whose source is gone |
| `markdown.cyp` | Markdown to HTML: headings with ids, nested and task lists, code, quotes, tables, footnotes, reference links |
| `template.cyp` | templates like Jinja: `{{ post.title \| upper }}`, `for`, `if`, `set`, `include`, `extends`, `block` |
| `demo/` | a small site to try it on |

## The source folder

* `site.json`: name, address and navigation, available as `site` in the templates.
* `content/**/*.md`: the posts. A header between two `---` lines gives `title`, `date`, `tags`, `draft`, `slug`; other fields are
  available as `post.extra.<name>`.
* `templates/`: `post.html` (gets `post`, `newer`, `older`), `index.html` (`posts`, `number`, `total`, `previous`, `next`) and
  `tag.html` (`tag`, `posts`).
* `static/`: copied as it is.

A second run writes only files whose content differs. All mistakes in the headers of the posts are reported at once, with file and
line. 1500 posts of 90 lines each take about 2 seconds, half of it for reading and comparing files.
