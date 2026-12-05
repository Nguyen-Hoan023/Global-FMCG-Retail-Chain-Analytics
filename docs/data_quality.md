# P1 — Hồ sơ chất lượng dữ liệu trên `raw`

Các kết luận P1/P2 bên dưới ghi lại kết quả profiling ban đầu. P3 đã áp dụng công thức doanh thu theo brief và xây mart; trạng thái thực thi, số liệu đối chiếu và giới hạn diễn giải được cập nhật ở cuối tài liệu.

## Phạm vi và cách chạy

Hồ sơ được lập trên snapshot `fmcg_initial` trong SQL Server local, chỉ đọc các bảng `raw.*`. Không có lệnh sửa dữ liệu nguồn hay dữ liệu `raw` trong P1. Snapshot đã được đối chiếu E4/E5 và sao lưu ở [extract_log.md](extract_log.md); file `.bak` được xác minh bằng `RESTORE VERIFYONLY` và khớp quy tắc `.gitignore` `*.bak` (workspace hiện chưa khởi tạo Git).

Các truy vấn có thể chạy lại theo thứ tự trong SSMS hoặc `sqlcmd -S . -E -C -i <file>`:

1. [01_structure_relationships.sql](../sql/profile/01_structure_relationships.sql)
2. [02_measures_dates.sql](../sql/profile/02_measures_dates.sql)
3. [03_distributions_dimension_quality.sql](../sql/profile/03_distributions_dimension_quality.sql)
4. [04_business_fit.sql](../sql/profile/04_business_fit.sql)

Nhóm 01 gồm phép nhóm chính xác trên 6.76 triệu `transaction_number`, vì vậy chạy lâu hơn các nhóm còn lại. Các nhóm khác hoàn tất trong vài giây.

## Kết quả theo nhóm kiểm tra

### A. Grain và khóa giao dịch

- `raw.sales` có **6,758,125 dòng**.
- `transaction_number` không NULL và có **6,758,125 giá trị khác nhau**; mỗi mã xuất hiện đúng một lần.
- Không có nhóm trùng `(transaction_number, product_id)`.
- Vì vậy grain an toàn để mô hình hóa là **một dòng trong `sales` (sales line / record nguồn)**. Trong snapshot này `transaction_number` ánh xạ 1:1 với dòng; không thể dùng nó để phân tích giỏ hàng nhiều mặt hàng hay giả định một giao dịch gồm nhiều dòng.
- **DQ-GRAIN-001 — transaction id không gom nhiều line:** 6,758,125/6,758,125 mã chỉ có 1 dòng (100%). AOV/basket/co-purchase theo mã hóa đơn chưa được xác minh; P2 dùng proxy customer-day và dán nhãn rõ.

### B. NULL và quan hệ

| Mã vấn đề | Bảng/cột | NULL | Tỷ lệ | Ảnh hưởng và hướng xử lý ở staging |
|---|---|---:|---:|---|
| DQ-SALES-001 | `sales.sales_date` | 67,526 / 6,758,125 | 1.00% | Không thể gán vào ngày/tháng. Giữ dòng trong fact; đưa vào thành viên ngày `Unknown` hoặc loại khỏi riêng KPI theo thời gian và công bố mẫu số. Không loại khỏi các KPI không cần ngày. |
| DQ-CUSTOMER-001 | `customers.middle_initial` | 977 / 98,759 | 0.99% | Thuộc tính mô tả tùy chọn, không ảnh hưởng khóa hay số đo. Giữ NULL; không tự điền. |

39 cột còn lại trong tổng số 41 cột catalog không có NULL. Các khóa phân tích cần thiết (`sales_id`, `transaction_number`, `product_id`, `customer_id`, `salesperson_id`, `quantity`, `discount`) đều có giá trị.

Số dòng mồ côi bằng **0** trong các quan hệ đã kiểm tra: sales → products/customers/employees; products → categories; customers → cities → countries. Không phát hiện category, product, customer, employee hoặc city nào không được sales tham chiếu. Trong `countries`, chỉ **1/206** quốc gia được tham chiếu (United States); **205/206** không có fact liên quan. Giữ nguyên dữ liệu tham chiếu ở raw; các báo cáo địa lý trên fact hiện chỉ đại diện cho Hoa Kỳ.

### C. Số đo và giá trị

| Trường | Kết quả | Ảnh hưởng / quyết định |
|---|---|---|
| `sales.total_price` | **6,758,125/6,758,125 = 100% bằng 0** | **DQ-MEASURE-001.** Không dùng cột này làm doanh thu. Giá trị tổng hợp từ cột này sẽ sai lệch hoàn toàn. |
| `sales.quantity` | Không NULL, không có giá trị ≤ 0; min 1, max 25, avg 13.004007 | Dùng được cho phân tích số lượng ở mức mô tả; kiểm tra nghiệp vụ vẫn cần nếu có quy tắc số lượng ngoài miền này. |
| `products.price` | Không NULL/0/âm; min 0.0449, max 99.8755, avg 50.801470 | Ứng viên giá đơn vị; cần xác nhận đơn vị tiền tệ và ý nghĩa giá trước khi định nghĩa doanh thu. |
| `sales.discount` | Không NULL; chỉ có 0, 0.10, 0.20 | **DQ-MEASURE-002.** Có vẻ phù hợp với tỷ lệ 0–1, nhưng phân phối số không tự chứng minh quy ước lưu. Cần xác nhận trước khi dùng công thức tiền. |

> Tổng `quantity × products.price` là **4,466,259,165.523300** (doanh thu gộp ứng viên). Nếu `discount` là tỷ lệ 0–1, doanh thu thuần ứng viên là **4,332,445,646.059660**. Nếu giá trị được hiểu theo thang 0–100, kết quả là **4,464,921,030.363318**. Đây chỉ là phép thử độ nhạy, chưa phải KPI được duyệt; chênh lệch cho thấy không nên chốt công thức khi chưa xác minh thang discount.

Chi tiết cờ phạm vi: `discount` NULL/ngoài [0,1] = **0/6,758,125 (0%)**; các mức quan sát được là 0.00 (**5,406,931** dòng), 0.10 (**677,122**) và 0.20 (**674,072**). `products.price` NULL/0/âm = **0/452 (0%)**. Các cờ này mô tả miền giá trị, chưa xác nhận ngữ nghĩa nghiệp vụ.

### D. Ngày và độ đầy đủ thời gian

- `sales_date` có ngày từ **2018-01-01** đến **2018-05-09**; không có giá trị ngoài phạm vi này (**DQ-TIME-001**).
- Có **6,690,599** dòng có ngày; **67,526** dòng không có ngày.
- Không có ngày lịch bị thiếu trong chuỗi ngày có dữ liệu từ 01/01 đến 09/05/2018.
- Dữ liệu theo tháng: Jan **1,607,050**; Feb **1,451,366**; Mar **1,609,190**; Apr **1,556,091**; May 1–9 **466,902** dòng.
- Tháng 5 chỉ có **9 ngày**, không so tổng tháng 5 trực tiếp với các tháng đủ. Khi cần, tách May 1–9 hoặc so theo trung bình mỗi ngày; không ngoại suy thành cả tháng.

### E. Phân phối và độ phù hợp cho phân tích

- Toàn bộ fact thuộc **United States**; chỉ **1/206** country member có fact, **205/206** không được tham chiếu (**DQ-GEO-001**). Country không có biến thiên để so sánh quốc gia.
- Có đủ 11/11 category trong fact. Số dòng theo category dao động từ **417,853 (Grain, 6.18%)** đến **851,979 (Confections, 12.61%)**. Nhưng `total_price` bằng 0 ở tất cả category, nên không thể xếp hạng doanh thu bằng cột đó.
- Cả 23/23 employees có dòng bán; số dòng mỗi người khá sát nhau, **292,521–294,983**.
- Số dòng theo giờ trong ngày gần như đồng đều (CV khoảng **0.157%**). Đây là tín hiệu dữ liệu có thể được mô phỏng/được tạo đều; không phải bằng chứng độc lập về lỗi.
- Số lượng trung bình theo discount rất gần nhau: discount 0 = **13.002243**, 0.10 = **13.022439**, 0.20 = **12.999643**. Trong từng category cũng gần như phẳng (khoảng **12.965–13.070**). Snapshot chưa cho thấy quan hệ mô tả đáng kể giữa discount và quantity; không diễn giải thành tác động nhân quả.

### F. Chất lượng mô tả dimension

- Không phát hiện nhóm tên sản phẩm trùng, hồ sơ mô tả sản phẩm trùng, hoặc hồ sơ mô tả khách hàng trùng trong các tiêu chí đã kiểm tra.
- Không thấy khoảng trắng đầu/cuối hoặc khác biệt hoa/thường trong các trường phân loại được kiểm tra.
- Kết quả top SKU theo category làm rõ thêm **DQ-DIM-001**: nhiều tên sản phẩm có vẻ không thuộc category được gán, ví dụ Chicken Wings → Snails, Mussels → Confections, Wine → Dairy, Yoghurt Tubes → Seafood, Cream Of Tartar → Meat. Đây là **cờ cần xác minh với danh mục nghiệp vụ**; không tự sửa mapping theo tên sản phẩm.
- Quan hệ city-country nhất quán theo khóa nội bộ; chưa đối chiếu tên địa lý với nguồn tham chiếu ngoài.

## Quy tắc đề xuất cho P2 (staging)

1. Giữ toàn bộ dòng và khóa từ raw; không loại record chỉ vì `sales_date` NULL.
2. Gán ngày NULL vào thành viên ngày `Unknown` hoặc loại khỏi riêng phép phân tích theo ngày, đồng thời công bố số dòng bị loại khỏi mẫu phân tích thời gian.
3. Giữ `middle_initial` NULL.
4. Không dùng `sales.total_price` làm doanh thu. Chỉ tạo doanh thu thuần sau khi xác nhận discount là tỷ lệ 0–1 hay phần trăm 0–100 và xác nhận `products.price` là giá đơn vị/cùng tiền tệ.
5. Giữ các dimension reference chưa được dùng trong raw. Khi báo cáo, ghi rõ country coverage hiện chỉ có Hoa Kỳ.
6. Không cân bằng lại các phân phối gần đều và không sửa category theo phỏng đoán. Ghi nhận tính chất này như giới hạn dữ liệu; chỉ sửa khi có quy tắc tham chiếu được xác thực.

## Kết luận cổng P1

Đã xác định grain sử dụng được là một dòng nguồn `sales`; các khóa quan hệ nội bộ không có orphan; hai cột có NULL đã được định lượng; và tháng 5 là giai đoạn không đầy đủ. `total_price` không dùng được. **Chưa đủ căn cứ để chốt KPI doanh thu thuần** vì chưa xác minh thang discount và ngữ nghĩa/đơn vị của `products.price`. Các quyết định này cần được ghi rõ trước khi đưa công thức doanh thu vào mart.

## Kết quả kiểm tra staging P2

Người dùng chạy các script P2 trên SQL Server local và cung cấp output. Kết quả `02c` kết thúc bằng **All staging checks passed**.

| Kiểm tra | Raw | Staging | Kết luận |
|---|---:|---:|---|
| Categories | 11 | 11 | Khớp |
| Cities | 96 | 96 | Khớp |
| Countries | 206 | 206 | Khớp |
| Customers | 98,759 | 98,759 | Khớp |
| Employees | 23 | 23 | Khớp |
| Products | 452 | 452 | Khớp |
| Sales | 6,758,125 | 6,758,125 | Khớp |
| `SUM(quantity)` | 87,882,708 | 87,882,708 | Khớp |
| Duplicate PKs trong staging | — | 0 trên cả 7 bảng | Đạt |
| Sales key missing/orphan | 0 | 0 | Khớp |
| Quantity NULL/≤0 | 0 | 0 | Khớp |
| Discount NULL/ngoài [0,1] | 0 | 0 | Khớp |
| Ngày NULL/ngoài snapshot | 67,526 | 67,526 | Khớp |
| NULL mới do TRY_CONVERT | — | 0 | Đạt |
| Sales raw INNER JOIN products so với `product_key_status='ok'` | 6,758,125 dòng; 87,882,708 units | 6,758,125 dòng; 87,882,708 units | Khớp |

Ngày nhỏ nhất/lớn nhất sau staging giữ nguyên: **2018-01-01 00:00:04.0700000** đến **2018-05-09 23:59:59.4000000**. Trong 6,758,125 dòng, 6,690,599 có ngày; 67,526 dòng không có ngày và không được đưa vào customer-day basket KPI. Những dòng này chứa **879,161 units** theo phép trừ tổng units raw với units trong proxy basket; vẫn được giữ nguyên trong staging và KPI tổng quantity.

**Cảnh báo lần chạy:** SQL Server phát bốn cảnh báo “Null value is eliminated by an aggregate” ở bước MIN/MAX ngày vì 67,526 ngày NULL. Các check vẫn đều `OK` và script kết thúc thành công. `02c` sau đó được chỉnh lọc NULL tường minh cho các phép MIN/MAX để không phát cảnh báo; chạy lại 02c/02d để xác nhận đúng bản file cuối.

### Ảnh hưởng và kết quả KPI số lượng

- Tổng sales lines: **6,758,125**; valid units sold: **87,882,708**; quantity invalid: **0**.
- Số khách có sales: **98,759**; số SKU có sales: **452**; line thiếu product/customer/employee key: **0**.
- Có **5,203,059** basket proxy customer-day, trung bình **1.2859 sales lines** và **16.7216 units** trên một proxy basket. Đây không phải số giỏ/hóa đơn đã xác minh.
- Theo proxy, **98,759/98,759 khách (100%)** có từ hai customer-day trở lên. Không gọi đây là repeat-invoice rate hay dùng làm kết luận retention nếu chưa xác minh khóa hóa đơn.
- Không có zombie SKU trong snapshot: **0/452** sản phẩm không được bán.
- Q4/Q9 SQL-only: nhân viên có 15 nam, 8 nữ; tại ngày cuối snapshot 2018-05-09, tenure trung bình lần lượt nữ 1,879.1 ngày (5.14 năm), nam 1,645.7 ngày (4.51 năm).

Top SKU theo category cho thấy nhiều mapping tên/category đáng rà soát (ví dụ “Mussels - Cultivated” nằm ở Confections, “Wine - Redchard Merritt” ở Dairy, “Yoghurt Tubes” ở Seafood). Giữ chúng là cờ chất lượng; không tự sửa bằng suy luận từ tên.

Xem [assumptions.md](assumptions.md) về nhánh basket proxy và định nghĩa doanh thu theo brief. Các bước chuẩn hóa nằm trong [cleaning_plan.md](cleaning_plan.md).

## Cập nhật P3 — mart đã dựng và đối chiếu

Các script `sql/03_mart/03a_mart_dims.sql` đến `03c_mart_checks.sql` đã chạy trên SQL Server local, database `fmcg`.

| Bảng | Số dòng |
|---|---:|
| `mart.dim_date` | 130 (129 ngày + Unknown) |
| `mart.dim_product` | 453 (452 sản phẩm + Unknown) |
| `mart.dim_customer` | 98,760 (98,759 khách + Unknown) |
| `mart.dim_employee` | 24 (23 nhân viên + Unknown) |
| `mart.fact_sales` | 6,758,125 |

Fact giữ grain một dòng cho mỗi `sales_id`; tổng `quantity` **87,882,708** khớp staging. **67,526** dòng thiếu ngày vẫn được giữ trong fact, gán `date_key=-1` và `is_date_missing=1`. Không có khóa fact thiếu trong dimensions; `sales_id` duy nhất. Tất cả kiểm tra trong `03c` đều PASS.

Theo công thức người dùng chốt từ brief:

- Gross: `quantity × products.price` = **4,466,259,165.523300**.
- Discount amount: `gross × discount` = **133,813,519.463640**.
- Net revenue: `gross × (1 − discount)` = **4,332,445,646.059660**.
- Tổng đối chiếu `gross − discount − net` = **0.000000** ở độ chính xác 6 số lẻ.

Các amount được tính từ giá trong catalog sản phẩm và discount của dòng bán; `sales.total_price` không dùng vì toàn snapshot bằng 0. Đơn vị được trình bày theo brief (USD); nguồn không có cột currency. Không dùng `transaction_number` để tính AOV hoặc hóa đơn vì mỗi mã chỉ có một dòng.
