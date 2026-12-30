#!/bin/sh
# Tag asset links with a content hash so browsers never mix old and new files. Run before committing.
cd "$(dirname "$0")/docs" || exit 1
for f in style.css matter.min.js game.js; do
  h=$(shasum "$f" | cut -c1-8)
  sed -i '' -E "s#\"$f(\?v=[0-9a-f]*)?\"#\"$f?v=$h\"#" index.html
done
