

#!/usr/bin/env bash
set -euo pipefail

in_file=${1:-"ring_colliding_with_step.ipynb"}
ou_file=${in_file%%ipynb}html

if command -v jupyter >/dev/null 2>&1 && jupyter --version >/dev/null 2>&1; then
  jupyter nbconvert --to html --template basic "${in_file}"
else
  uvx --from nbconvert jupyter-nbconvert --to html --template basic "${in_file}"
fi

# Strip notebook wrapper divs, prompt divs, empty code cells, and heading anchor links
python3 - "${ou_file}" << 'PYEOF'
import re
import sys
from html.parser import HTMLParser

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    html = f.read()

# Remove heading anchor links (¶ or &#182;)
html = re.sub(r'<a\b[^>]*class="[^"]*\banchor-link\b[^"]*"[^>]*>.*?</a>', "", html, flags=re.DOTALL)

# Remove empty code cells (no outputs, only whitespace in <pre>)
html = re.sub(
    r'<div\b[^>]*class="[^"]*\bcode_cell\b[^"]*"[^>]*>\s*'
    r'<div\b[^>]*class="input"[^>]*>\s*'
    r'<div\b[^>]*class="prompt[^"]*"[^>]*>.*?</div>\s*'
    r'<div\b[^>]*class="inner_cell"[^>]*>\s*'
    r'<div\b[^>]*class="input_area"[^>]*>\s*'
    r'<div\b[^>]*class="highlight[^"]*"[^>]*><pre><span></span>\s*</pre></div>\s*'
    r'</div>\s*</div>\s*</div>\s*</div>',
    "",
    html,
    flags=re.DOTALL,
)

WRAPPER_CLASSES = {"cell", "inner_cell", "text_cell_render"}
SKIP_CLASSES = {"prompt"}


class NotebookCleaner(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=False)
        self.out = []
        self.div_stack = []  # each entry: "keep" | "unwrap" | "skip"
        self.skip_depth = 0

    def handle_starttag(self, tag, attrs):
        if self.skip_depth > 0:
            if tag == "div":
                self.skip_depth += 1
            return
        if tag == "div":
            classes = set(dict(attrs).get("class", "").split())
            if classes & SKIP_CLASSES:
                self.div_stack.append("skip")
                self.skip_depth = 1
                return
            if classes & WRAPPER_CLASSES:
                self.div_stack.append("unwrap")
                return
            self.div_stack.append("keep")
        self.out.append(self.get_starttag_text())

    def handle_startendtag(self, tag, attrs):
        if self.skip_depth == 0:
            self.out.append(self.get_starttag_text())

    def handle_endtag(self, tag):
        if self.skip_depth > 0:
            if tag == "div":
                self.skip_depth -= 1
                if self.skip_depth == 0:
                    self.div_stack.pop()
            return
        if tag == "div" and self.div_stack:
            mode = self.div_stack.pop()
            if mode == "unwrap":
                return
        self.out.append(f"</{tag}>")

    def handle_data(self, data):
        if self.skip_depth == 0:
            self.out.append(data)

    def handle_entityref(self, name):
        if self.skip_depth == 0:
            self.out.append(f"&{name};")

    def handle_charref(self, name):
        if self.skip_depth == 0:
            self.out.append(f"&#{name};")

    def handle_comment(self, data):
        if self.skip_depth == 0:
            self.out.append(f"<!--{data}-->")


cleaner = NotebookCleaner()
cleaner.feed(html)
cleaned = "".join(cleaner.out).strip() + "\n"

with open(path, "w", encoding="utf-8") as f:
    f.write(cleaned)
PYEOF

# add mathjax
cat << EOF >> "${ou_file}"
  <script type="text/x-mathjax-config">   MathJax.Hub.Config({tex2jax: {inlineMath: [['$','$'], ['\\\\(','\\\\)']]}, TeX: { equationNumbers: { autoNumber: "AMS" } }}); </script>
  <script src="https://cdn.mathjax.org/mathjax/latest/MathJax.js?config=TeX-AMS-MML_HTMLorMML" type="text/javascript"> </script>
EOF
