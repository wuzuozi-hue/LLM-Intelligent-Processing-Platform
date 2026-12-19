#!/bin/bash
set -euo pipefail
# OpenXLSX 0.3.2 identifies inline strings but its value getter only reads shared strings.
python3 - <<'PY'
from pathlib import Path
p = Path('xlsx/OpenXLSX/sources/XLCellValue.cpp')
src = p.read_text()
marker = '            else if (strcmp(m_cellNode->attribute("t").value(), "str") == 0)'
addition = '''            else if (strcmp(m_cellNode->attribute("t").value(), "inlineStr") == 0) {
                const auto data = m_cellNode->child("is");
                std::string text = data.child("t").text().get();
                for (const auto& run : data.children("r"))
                    text += run.child("t").text().get();
                return XLCellValue { text };
            }
'''
if addition not in src:
    assert src.count(marker)==1
    p.write_text(src.replace(marker,addition+marker))
PY
# Use the lab builder's system SQLite runtime with its matching public header.
install -p -m 644 sqlite3.h /usr/local/include/
ln -sf /usr/lib/x86_64-linux-gnu/libsqlite3.so.0 /usr/local/lib/libsqlite3.so
cmake -S . -B build -DCMAKE_CXX_FLAGS_RELEASE="-O1 -DNDEBUG" -DCMAKE_CXX_FLAGS_DEBUG="-O0 -g0"
cmake --build build --parallel 2 -- -k
