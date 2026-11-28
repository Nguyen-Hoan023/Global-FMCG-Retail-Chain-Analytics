# P2 — Kết quả KPI số lượng và ad hoc

Nguồn kết quả: output PowerShell do người dùng cung cấp sau khi chạy `02a`–`02d` trên `localhost`, database `fmcg`. Các con số basket/khách quay lại dùng **proxy `(customer_id, sales_day)`**, không phải đơn hàng/hóa đơn đã xác minh.

## KPI tổng thể

| KPI | Kết quả |
|---|---:|
| Sales lines | 6,758,125 |
| Valid units sold | 87,882,708 |
| Quantity invalid (NULL hoặc ≤0) | 0 |
| Lines thiếu product/customer/employee key hợp lệ | 0 / 0 / 0 |
| Lines không có ngày trong snapshot range | 67,526 |
| Customers with sales | 98,759 |
| SKUs with sales | 452 |

## Q2 — Số SKU theo category

| Category | SKU count |
|---|---:|
| Beverages | 38 |
| Cereals | 45 |
| Confections | 57 |
| Dairy | 35 |
| Grain | 28 |
| Meat | 50 |
| Poultry | 47 |
| Produce | 43 |
| Seafood | 36 |
| Shell fish | 36 |
| Snails | 37 |
| **Tổng** | **452** |

## Q3 — Top 10 thành phố theo số khách trong customer master

| Hạng | Thành phố | Quốc gia | Khách hàng |
|---:|---|---|---:|
| 1 | Tucson | United States | 1,104 |
| 2 | Columbus | United States | 1,096 |
| 3 | Indianapolis | United States | 1,090 |
| 4 | Fort Wayne | United States | 1,088 |
| 5 | Sacramento | United States | 1,085 |
| 6 | Charlotte | United States | 1,082 |
| 7 | Phoenix | United States | 1,079 |
| 8 | Yonkers | United States | 1,075 |
| 9 | Honolulu | United States | 1,070 |
| 10 | Oklahoma | United States | 1,069 |

Đây là phân bố khách trong customer master, không phải xếp hạng thành phố theo doanh thu hay số khách đã mua trong một kỳ đã chọn.

## Q4 — Nhân viên theo giới tính (SQL-only)

| Gender | Employees | Tỷ lệ |
|---|---:|---:|
| Male | 15 | 65.22% |
| Female | 8 | 34.78% |

## Q6 — Top 5 SKU theo units trong từng category

| Category | Hạng | Product ID | Sản phẩm | Units sold |
|---|---:|---:|---|---:|
| Beverages | 1 | 280 | Onion Powder | 198,163 |
| Beverages | 2 | 332 | Bouq All Italian - Primerba | 197,614 |
| Beverages | 3 | 67 | Wine - Sogrape Mateus Rose | 196,939 |
| Beverages | 4 | 369 | Rambutan | 196,793 |
| Beverages | 5 | 214 | French Pastry - Mini Chocolate | 196,577 |
| Cereals | 1 | 331 | Cookies Cereal Nut | 197,343 |
| Cereals | 2 | 209 | Sugar - Fine | 196,382 |
| Cereals | 3 | 413 | Ice Cream Bar - Oreo Cone | 196,363 |
| Cereals | 4 | 32 | Lettuce - Treviso | 195,942 |
| Cereals | 5 | 419 | Pork - Belly Fresh | 195,668 |
| Confections | 1 | 197 | Mussels - Cultivated | 197,318 |
| Confections | 2 | 377 | Wine - Red, Cooking | 197,020 |
| Confections | 3 | 95 | Beans - Kidney White | 196,935 |
| Confections | 4 | 216 | Scallops - 10/20 | 196,605 |
| Confections | 5 | 62 | Pears - Bosc | 196,588 |
| Dairy | 1 | 425 | Wine - Redchard Merritt | 197,969 |
| Dairy | 2 | 429 | Beef - Short Loin | 197,725 |
| Dairy | 3 | 345 | Bread - Calabrese Baguette | 197,257 |
| Dairy | 4 | 153 | Arizona - Green Tea | 197,002 |
| Dairy | 5 | 306 | Pepper - White, Ground | 196,980 |
| Grain | 1 | 350 | Isomalt | 196,760 |
| Grain | 2 | 201 | Grenadine | 196,031 |
| Grain | 3 | 218 | Barramundi | 195,859 |
| Grain | 4 | 61 | Sardines | 195,761 |
| Grain | 5 | 375 | Snapple Lemon Tea | 195,718 |
| Meat | 1 | 103 | Cream Of Tartar | 198,126 |
| Meat | 2 | 319 | Towels - Paper / Kraft | 198,005 |
| Meat | 3 | 365 | Wine - Red, Harrow Estates, Cab | 197,910 |
| Meat | 4 | 266 | Clam Nectar | 197,759 |
| Meat | 5 | 192 | Wine - Magnotta, Merlot Sr Vqa | 196,739 |
| Poultry | 1 | 47 | Thyme - Lemon, Fresh | 198,567 |
| Poultry | 2 | 184 | Hersey Shakes | 197,942 |
| Poultry | 3 | 36 | Table Cloth 54x72 White | 197,671 |
| Poultry | 4 | 110 | Black Currants | 197,614 |
| Poultry | 5 | 358 | Cheese - Boursin, Garlic / Herbs | 197,578 |
| Produce | 1 | 39 | Dried Figs | 198,032 |
| Produce | 2 | 439 | Beef - Chuck, Boneless | 197,584 |
| Produce | 3 | 148 | Beer - Sleemans Cream Ale | 197,583 |
| Produce | 4 | 233 | Duck - Breast | 196,795 |
| Produce | 5 | 269 | Wine - Blue Nun Qualitatswein | 196,594 |
| Seafood | 1 | 179 | Yoghurt Tubes | 199,724 |
| Seafood | 2 | 308 | Tea - Decaf Lipton | 196,983 |
| Seafood | 3 | 356 | Dc - Frozen Momji | 196,901 |
| Seafood | 4 | 442 | Wine - Ej Gallo Sierra Valley | 196,728 |
| Seafood | 5 | 396 | Tea - Jasmin Green | 196,624 |
| Shell fish | 1 | 60 | Pepper - Paprika, Hungarian | 196,743 |
| Shell fish | 2 | 327 | Appetizer - Mini Egg Roll, Shrimp | 196,353 |
| Shell fish | 3 | 344 | Sausage - Liver | 196,092 |
| Shell fish | 4 | 120 | Water - Spring Water 500ml | 196,075 |
| Shell fish | 5 | 134 | Wine - Toasted Head | 195,798 |
| Snails | 1 | 161 | Longos - Chicken Wings | 199,679 |
| Snails | 2 | 324 | Apricots - Dried | 198,032 |
| Snails | 3 | 416 | Baking Powder | 196,840 |
| Snails | 4 | 226 | Chestnuts - Whole,canned | 196,753 |
| Snails | 5 | 323 | Extract - Lemon | 196,712 |

Các tên sản phẩm/category bất thường là cờ xác minh taxonomy. Không tự sửa danh mục theo tên; không chuyển trực tiếp thứ hạng thành khuyến nghị restock cho tới khi xác nhận mapping.

## Q8 — Khách quay lại theo customer-day proxy

| Kết quả | Giá trị |
|---|---:|
| Customer-day proxy baskets | 5,203,059 |
| Khách có proxy basket | 98,759 |
| Sales lines nằm trong proxy baskets | 6,690,599 |
| Units trong proxy baskets | 87,003,547 |
| Trung bình lines / proxy basket | 1.2859 |
| Trung bình units / proxy basket | 16.7216 |
| Repeat theo định nghĩa 2+ customer-days | 98,759 (100%) |

Ngày NULL làm 67,526 dòng, tương ứng 879,161 units, không thể đưa vào proxy customer-day. Kết quả repeat là theo **ngày mua khác nhau**, không phải số hóa đơn; không dùng làm repeat-invoice rate/AOV hay kết luận retention.

## Q9 — Thâm niên nhân viên theo giới tính (SQL-only)

Ngày tính: **2018-05-09**, ngày cuối có sales.

| Gender | Employees | Avg days employed | Avg years employed | Ngày tuyển sớm nhất | Ngày tuyển muộn nhất |
|---|---:|---:|---:|---|---|
| Female | 8 | 1,879.1 | 5.14 | 2010-05-12 | 2016-08-10 |
| Male | 15 | 1,645.7 | 4.51 | 2010-02-22 | 2017-02-10 |

## Q10 và Q15

- Q10: catalog có **452 SKU**; có **0 zombie SKU** (không sản phẩm nào không được bán trong snapshot).
- Q15: chưa chạy. `transaction_number` có một dòng/mã; nhóm theo customer-day chỉ là proxy và không đủ chứng minh sản phẩm được mua chung trong cùng hóa đơn.

## Giới hạn chung

Không có KPI doanh thu trong các kết quả này. `total_price` vẫn bằng 0 toàn bộ snapshot; `price`/`discount` chưa được xác nhận nghiệp vụ và đơn vị tiền chưa được xác nhận từ data card gốc.
