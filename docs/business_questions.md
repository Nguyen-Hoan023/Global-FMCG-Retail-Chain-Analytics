# P1 — Câu hỏi kinh doanh và KPI

## Mục đích

Chọn các câu hỏi mà snapshot hiện có thể trả lời trung thực, trước khi xây staging/mart. Nguồn có 6,758,125 dòng sales trong giai đoạn 2018-01-01 đến 2018-05-09. `transaction_number` là duy nhất trên từng dòng, chỉ có dữ liệu tại Hoa Kỳ, và `sales.total_price` bằng 0 trên toàn bộ fact.

## Câu hỏi 1 — Ngành hàng và sản phẩm nào đóng góp nhiều nhất vào số lượng bán?

Đây là câu hỏi phân tích chính hiện có thể trả lời bằng số liệu đã kiểm tra. Xếp hạng theo **units sold**, không dùng `total_price` làm doanh thu.

| KPI | Định nghĩa | Grain | Lọc / ghi chú |
|---|---|---|---|
| Sales lines | `COUNT_BIG(*)` | Một dòng `raw.sales` | Đây là số dòng nguồn; trong snapshot, mỗi `transaction_number` ứng với một dòng. |
| Units sold | `SUM(quantity)` | Một dòng `raw.sales` | Quantity không NULL và nằm trong 1–25 ở snapshot. |
| Share of units | Units của category/product ÷ tổng units trong cùng phạm vi | Category hoặc product | Hiển thị mẫu số và filter thời gian. |
| Sales lines with known date | `COUNT_BIG(*)` sau khi lọc `sales_date IS NOT NULL` | Một dòng `raw.sales` | Chỉ dùng cho biểu đồ thời gian; 67,526 dòng (1.00%) không có ngày. |
| Units per calendar day | Units trong ngày ÷ ngày lịch có dữ liệu | Ngày/category | Chỉ tính các ngày trong phạm vi đã nạp; không diễn giải như giờ hoạt động nếu snapshot không xác nhận cơ chế tạo dữ liệu. |

### Phạm vi thời gian

- Jan–Apr 2018 là các tháng đủ ngày trong snapshot.
- May chỉ gồm **1–9 May 2018**. Giữ thành một giai đoạn riêng hoặc so theo trung bình mỗi ngày; không đặt tổng May ngang hàng với tháng đủ.
- Các KPI không cần ngày vẫn có thể dùng đủ 6,758,125 dòng. KPI theo thời gian có 6,690,599 dòng ngày hợp lệ; cần thể hiện rõ mẫu số.

### Định nghĩa doanh thu hiện trạng

Chưa đưa `Revenue` hoặc `Net Sales` vào KPI đã chốt. `sales.total_price` đều bằng 0. `quantity × products.price` có thể làm doanh thu gộp ứng viên, nhưng cần xác nhận `products.price` là đơn giá bán và tiền tệ. Công thức thuần `quantity × price × (1-discount)` chỉ hợp lệ nếu discount lưu ở thang 0–1; các giá trị đang thấy là 0, 0.10, 0.20 nhưng bản thân phân phối không xác minh được quy ước này. Xem các số độ nhạy trong [data_quality.md](data_quality.md).

## Câu hỏi 2 — Các mức discount có đi cùng khác biệt về quantity trung bình không?

Giữ câu hỏi này ở dạng **mô tả/khám phá**, không đặt là “discount có làm tăng quantity không”. Trong snapshot, average quantity theo từng discount rất gần nhau, kể cả khi xem theo category. Vì vậy dữ liệu hiện không ủng hộ một câu chuyện có khác biệt rõ; cũng không cho phép kết luận nhân quả.

| KPI | Định nghĩa | Grain | Lọc / ghi chú |
|---|---|---|---|
| Average units per sales line | `AVG(quantity)` | Một dòng `raw.sales` | Nhóm theo `discount`; có thể chia nhỏ theo category. |
| Sales lines by discount | `COUNT_BIG(*)` | Một dòng `raw.sales` | Luôn kèm cỡ mẫu từng mức. |
| Quantity difference vs. no discount | Average quantity của mức discount trừ average tại discount = 0 | Một dòng `raw.sales` | Mô tả chênh lệch quan sát được, không gọi là lift/tác động do discount. |

Các giá trị đã quan sát: discount 0 → **13.002243 units/line**; 0.10 → **13.022439**; 0.20 → **12.999643**. Khi phân tầng theo category, mức trung bình nằm khoảng **12.965–13.070**. Phân phối gần phẳng và các biến phân phối khác cũng khá đều, nên cần mô tả đây là giới hạn của snapshot (có thể là dữ liệu thực hành/mô phỏng), không diễn giải thành hành vi khách hàng ngoài đời.

## Các lát cắt chưa nên cam kết

- **So sánh quốc gia:** không phù hợp vì toàn bộ fact gắn với United States; 205/206 country members không có fact.
- **Giỏ hàng / số mặt hàng trong giao dịch:** không phù hợp với snapshot này vì `transaction_number` xuất hiện đúng một lần trên mỗi dòng. Không suy ra giao dịch nhiều sản phẩm.
- **Doanh thu theo nhân viên/category:** chưa phù hợp cho đến khi xác nhận công thức giá và discount; không dùng `total_price`.
- **Discount gây tăng doanh số:** không thể kết luận nhân quả từ dữ liệu quan sát này; phân tích sơ bộ cũng cho thấy quantity trung bình gần như phẳng.

## Quyết định trước P2

1. **Grain Fact:** một dòng fact cho mỗi dòng `sales` trong nguồn. `transaction_number` là thuộc tính/mã duy nhất theo snapshot, không đại diện cho giỏ hàng nhiều dòng.
2. **KPI đã chốt:** sales lines, units sold, share of units, và average units per sales line theo discount/category (mang tính mô tả).
3. **Doanh thu:** chưa chốt. Trước khi tạo cột revenue trong staging/mart, xác minh quy ước của discount, ý nghĩa/đơn vị/tiền tệ của `products.price`. Không lấy `sales.total_price`.
4. **NULL ngày:** giữ dòng trong fact; khi làm xu hướng ngày/tháng, loại khỏi riêng visual thời gian hoặc nhóm vào `Unknown` và nêu mẫu số 6,690,599 dòng có ngày.
5. **Tháng 5:** dùng như giai đoạn 1–9 May riêng hoặc so trung bình/ngày; không so tổng tháng với Jan–Apr.
6. **Câu hỏi phân tích:** ưu tiên phân bố units theo category/product; giữ phân tích discount ở vai trò khám phá và tránh tuyên bố nhân quả.

## Cổng sẵn sàng sang P2

Các quyết định về grain, NULL ngày, phạm vi May và KPI không phụ thuộc tiền đã được ghi ở trên. **Phần biến đổi số lượng và dimension có thể bắt đầu ở staging. Công thức doanh thu phải để pending** cho đến khi ngữ nghĩa giá/discount được xác minh; nếu không thể xác minh từ metadata hoặc người sở hữu dữ liệu, project phải ghi công thức như giả định và dán nhãn rõ trong dashboard/README, không trình bày nó như doanh thu thực tế đã xác nhận.

## Kết quả KPI P2 trên staging

Người dùng đã chạy `sql/02_staging/02d_quantity_kpis.sql`; các kết quả sau dùng đúng nhãn và giới hạn của snapshot:

- **Sales lines:** 6,758,125.
- **Valid units sold:** 87,882,708; không có quantity NULL/≤0.
- **Customers with sales / SKUs with sales:** 98,759 / 452.
- **Customer-day basket proxy:** 5,203,059 proxy baskets, trung bình 1.2859 sales lines và 16.7216 units mỗi proxy basket. 6,690,599 dòng có ngày; 67,526 dòng không ngày được giữ trong staging nhưng bỏ khỏi phép nhóm customer-day.
- **Repeat customers (proxy):** 98,759/98,759 (100%) có ít nhất hai customer-days. Đây không phải repeat-invoice rate; không dùng để kết luận retention thực nếu chưa xác minh mã hóa đơn.
- **Zombie SKUs:** 0/452 chưa bán trong snapshot.
- **Q4/Q9 (SQL-only):** 15 nhân viên nam, 8 nữ. Tại ngày cuối dữ liệu 2018-05-09, tenure trung bình là 5.14 năm nữ và 4.51 năm nam.

Q2 category counts, Q3 top 10 cities và toàn bộ top 5 SKU/category được lưu ở [p2_quantity_results.md](p2_quantity_results.md). Các SKU đầu bảng ở nhiều category có tên sản phẩm nhìn không khớp category; xác minh taxonomy trước khi chuyển thứ hạng thành khuyến nghị restock. Q15 chưa chạy vì không có khóa giao dịch đáng tin cậy cho đồng mua; doanh thu, AOV, Q1/Q5/Q11–Q14 vẫn pending.
