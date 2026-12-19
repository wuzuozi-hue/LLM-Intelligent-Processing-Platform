import sqlite3
from pathlib import Path
from openpyxl import Workbook

folder = Path(__file__).parent
rows = [('杭州',120), ('上海',90), ('杭州',80), ('上海',0)]
book = Workbook()
book.active.title = 'orders'
book.active.append(['city', 'amount'])
for row in rows:
    book.active.append(row)
book.save(folder / '订单.xlsx')
conn = sqlite3.connect(':memory:')
conn.execute('CREATE TABLE orders(city TEXT, amount INTEGER)')
conn.executemany('INSERT INTO orders VALUES (?,?)', rows)
conn.commit()
assert conn.execute('SELECT city, SUM(amount) AS total FROM orders GROUP BY city ORDER BY total DESC').fetchall() == [('杭州',200),('上海',90)]
(folder / 'orders.db').write_bytes(conn.serialize())
conn.close()
