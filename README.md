# FMCG Sales Analytics 

Dự án phân tích dữ liệu bán hàng FMCG theo kỳ, ngành hàng, sản phẩm, khách hàng và nhân viên. Dữ liệu được kiểm tra và chuẩn hóa trong SQL Server trước khi phân tích bằng SQL và trình bày trên Power BI.

> **Kỳ ghi nhận ngày bán từ 01/01 đến 09/05/2018.** Tổng toàn kỳ bao gồm 67.526 dòng chưa rõ ngày, tương ứng 879.161 đơn vị.

## Tóm tắt điều hành

Dữ liệu ghi nhận **6.758.125 dòng bán, 87.882.708 đơn vị, 452 SKU thuộc 11 ngành và 98.759 khách có mua**. Cả bảy bảng giữ nguyên số dòng sau khi chuẩn hóa. Kiểm tra giữa nguồn và lớp `raw` cho thấy **171 chỉ số đều khớp**. [Kết quả đối chiếu](docs/extract_log.md) · [Kiểm tra staging và mart](docs/data_quality.md)

- **Xu hướng bán hàng.** Số lượng bán trong 9 ngày đầu tháng 5 tăng **0,19%** so với cùng 9 ngày đầu tháng 4. **879.161 đơn vị chưa rõ ngày** vẫn nằm trong tổng toàn kỳ và có dòng đối chiếu riêng. [Số chuẩn Overview](docs/power_bi_overview.md#8-số-chuẩn-từ-sql-server-local)
- **Danh mục sản phẩm.** Cả **452 SKU** đều có bán trong kỳ. Danh sách bán ít nhất là điểm bắt đầu để xem lại tồn kho và thời gian lên kệ. Một số sản phẩm đứng đầu bảng xếp hạng cũng có tên gọi chưa phù hợp với ngành được gán. [SKU bán thấp](ADHOC/q10.csv) · [Top SKU theo ngành](ADHOC/q6.csv)
- **Khách hàng.** Cả **98.759 khách có mua** đều có ít nhất hai ngày mua được ghi nhận, nên ngưỡng hai ngày không phân biệt được tần suất mua trong kỳ. Một cách nhìn khác là xếp theo chi tiêu tính toán, trong đó nhóm 25% cao nhất đóng góp **44,12%** tổng giá trị. [Kết quả theo ngày mua](docs/p2_quantity_results.md#q8--khách-quay-lại-theo-customer-day-proxy) · [Kết quả phân khúc](ADHOC/q12.csv)

Các chỉ số về giá trị bán hàng được tính từ số lượng, giá trong danh mục và chiết khấu. Vì dữ liệu thiếu đơn vị tiền tệ và giá thực thu trên từng dòng, báo cáo dùng số lượng bán làm thước đo chính. [Định nghĩa chỉ số tiền](#định-nghĩa-số-tiền-trong-mart)

## Bối cảnh và câu hỏi kinh doanh

Trong bán lẻ FMCG, tổng lượng bán cho biết quy mô hoạt động. Để tìm ra ngành hàng, nhóm khách hay khu vực cần xem kỹ hơn, báo cáo đi từ tổng toàn kỳ đến từng tháng, từng mã hàng và từng nhóm khách. Dữ liệu có ngày bán từ **01/01 đến 09/05/2018**, vì vậy phần phân tích xu hướng tính đến việc tháng cuối chỉ có chín ngày và một số dòng chưa rõ ngày bán.

- **Xu hướng bán hàng.** Lượng bán thay đổi ra sao giữa các kỳ có cùng số ngày? Ngành hàng nào đóng góp nhiều nhất trong từng tháng?
- **Danh mục sản phẩm.** Mỗi ngành có bao nhiêu mã hàng? Những mã nào bán nhiều, bán ít hoặc chưa phát sinh bán trong kỳ?
- **Hành vi khách hàng.** Khách mua vào bao nhiêu ngày khác nhau? Lượng mua và chi tiêu tính toán tập trung ở nhóm nào?
- **Địa lý khách hàng.** Khách tập trung ở những thành phố nào? Mức mua bình quân trên mỗi khách khác nhau ra sao giữa các thành phố đó?
- **Đóng góp của nhân viên.** Số dòng bán và lượng bán ghi nhận cho mỗi nhân viên chênh nhau bao nhiêu?

## Nguồn dữ liệu và quy trình

Dữ liệu thực hành được lấy từ Xóm Data, qua schema `fmcg_sales` trong cơ sở dữ liệu SQL Server `xomdata_dataset`. Tài khoản nguồn chỉ có quyền đọc. Dữ liệu được sao chép theo lô sang SQL Server cục bộ để kiểm tra, chuẩn hóa và xây dựng mô hình cho báo cáo.

```text
SQL Server nguồn (read-only)
        │  extract theo lô
        ▼
SQL Server local: raw
        │  ép kiểu, chuẩn hóa văn bản, gắn cờ
        ▼
staging
        │  dimension, fact, KPI tiền theo brief
        ▼
mart (star schema)
        │
        ├── truy vấn ad hoc và đối chiếu SQL
        └── Power BI
```

Bước nạp đưa đủ 7 bảng vào raw. Bước đối chiếu xác nhận **171 chỉ số khớp** giữa nguồn và raw trong lần chạy đã lưu. Phần khám phá dữ liệu bên dưới kiểm tra thêm cách các trường có thể được dùng trong báo cáo. [Kết quả lần nạp và đối chiếu](docs/extract_log.md)

## Khám phá, làm sạch và chuẩn hóa

Raw được giữ để truy vết. Lớp `staging` chuẩn hóa kiểu dữ liệu và gắn cờ các trường hợp cần lưu ý, đồng thời giữ nguyên số dòng. Lớp `mart` tổ chức dữ liệu theo ngày, sản phẩm, khách hàng và nhân viên để phục vụ phân tích.

| Phát hiện | Xử lý | Ảnh hưởng khi phân tích |
|---|---|---|
| 67.526 dòng `sales_date` NULL, chiếm khoảng 1,00% | Giữ dòng. Staging gắn cờ ngày thiếu; mart dùng `date_key = -1` và `is_date_missing = 1`. | Tính trong tổng toàn kỳ. Loại khỏi biểu đồ tháng/ngày vì không thể xác định thời điểm. 879.161 đơn vị được báo cáo riêng. |
| Tháng cuối chỉ đến 09/05/2018 | Đánh dấu tháng chưa đủ. So sánh giữa kỳ theo cùng số ngày khi phù hợp. | Không diễn giải tổng tháng 5 thấp hơn các tháng đủ là suy giảm. |
| `sales.total_price` bằng 0 trên toàn bộ 6.758.125 dòng | Giữ ở raw/staging để truy vết. Không dùng làm doanh thu. | Sử dụng công thức theo brief trong mart, với nhãn rõ ràng về nguồn giá và đơn vị. |
| `quantity` không NULL, luôn dương, min 1 và max 25 | Ép kiểu số và giữ cờ hợp lệ. Không có dòng nào bị loại. | Tổng quantity staging khớp raw: 87.882.708. |
| Discount chỉ có 0, 0,10 và 0,20; giá sản phẩm không NULL, 0 hoặc âm | Giữ giá trị gốc ở các trường `*_raw`. Mart tính amount khi điều kiện hợp lệ được thỏa. | Cho phép mô tả theo công thức brief. Dữ liệu không tự xác nhận đơn vị tiền. |
| Mỗi `transaction_number` chỉ xuất hiện một lần | Grain fact là một dòng cho mỗi `sales_id`. Không gộp hoặc loại bản ghi theo transaction number. | Không dùng mã này để tính hóa đơn, AOV theo hóa đơn hoặc mua chung trong cùng hóa đơn. |
| 977 khách thiếu `middle_initial` | Giữ NULL, không tự điền. | Thuộc tính tùy chọn, không ảnh hưởng khóa hoặc tổng hợp bán hàng. |
| Tên một số SKU có vẻ không khớp ngành được gán | Giữ mapping nguồn và ghi nhận ví dụ cần xác minh. | Có thể ảnh hưởng xếp hạng ngành và đề xuất bổ sung hàng. Không tự đổi mapping chỉ dựa trên tên. |
| Toàn bộ fact thuộc Hoa Kỳ; chỉ 1/206 country được tham chiếu | Giữ toàn bộ bảng địa lý. Ghi rõ độ phủ thực tế của fact. | Snapshot không hỗ trợ so sánh doanh số giữa các quốc gia. |

### Kết quả sau xử lý

| Đối chiếu | Kết quả | Ý nghĩa với báo cáo |
|---|---|---|
| **Nguồn → raw** | Cả 7 bảng khớp số dòng, 171 chỉ số đối chiếu đều khớp. | Có bản sao cục bộ để truy vết kết quả phân tích về snapshot nguồn. |
| **Raw → staging** | Cả 7 bảng giữ nguyên số dòng. Khóa duy nhất, ép kiểu không sinh NULL mới và tổng sản lượng vẫn là **87.882.708**. | Kết quả tổng hợp được bảo toàn sau chuẩn hóa. |
| **Staging → mart → Overview** | **6.690.599 dòng có ngày** cộng **67.526 dòng chưa rõ ngày** bằng **6.758.125 dòng**. Về sản lượng, **87.003.547 + 879.161 = 87.882.708** đơn vị. | Lũy kế theo tháng kết thúc ở **87.003.547** đơn vị. Bảng đối chiếu cộng phần chưa rõ ngày để khớp tổng toàn snapshot. |

[Kết quả đối chiếu nguồn](docs/extract_log.md) · [Kiểm tra chất lượng](docs/data_quality.md) · [Quy tắc làm sạch](docs/cleaning_plan.md) · [Sổ giả định](docs/assumptions.md) · [Số chuẩn Power BI](docs/power_bi_overview.md#8-số-chuẩn-từ-sql-server-local)

### Định nghĩa số tiền trong mart

Giá trong danh mục và tỷ lệ chiết khấu được dùng để tính ba chỉ số trên từng dòng bán.

- `gross_amount = quantity × products.price`
- `discount_amount = gross_amount × discount`
- `net_revenue = gross_amount − discount_amount`

Toàn kỳ, doanh thu trước chiết khấu là **4.466.259.165,523300**, giá trị chiết khấu là **133.813.519,463640** và doanh thu sau chiết khấu là **4.332.445.646,059660**. Phép đối chiếu trước và sau chiết khấu khớp đến sáu chữ số thập phân. Các giá trị này dựa trên giá trong danh mục sản phẩm. Dữ liệu nguồn thiếu giá thực thu theo giao dịch và đơn vị tiền tệ.

## Data Model và thiết kế star schema

Mô hình có một fact table ở trung tâm và bốn dimension nối vào fact theo quan hệ một-nhiều. Grain của fact là **một dòng nguồn sales, định danh bằng `sales_id`**.

![Sơ đồ mô hình dữ liệu Power BI](power%20bi/moding.png)

| Bảng | Grain — một dòng đại diện cho | Nội dung và mục đích |
|---|---|---|
| `mart.fact_sales` | Một dòng bán hàng nguồn | Giữ `sales_id`, `quantity`, `discount_raw`, doanh thu tính toán và giá trị chiết khấu, cờ chất lượng và các khóa đến ngày, SKU, khách, nhân viên. Các chỉ số số lượng và giá trị bán hàng được tổng hợp từ bảng này. |
| `mart.dim_date` | Một ngày lịch | Chứa ngày, năm, quý, tháng, tuần, ngày trong tuần, cuối tuần và cờ tháng chưa đủ. Khóa `-1` là thành viên ngày chưa rõ. Dùng để phân tích xu hướng và lũy kế. |
| `mart.dim_product` | Một SKU | Làm phẳng sản phẩm và tên ngành hàng. Chứa mã/tên SKU, ngành, thuộc tính catalog và giá raw. Dùng để lọc từ ngành xuống SKU và phân tích Top SKU/Pareto. |
| `mart.dim_customer` | Một khách hàng | Ghép hồ sơ khách với thành phố và quốc gia. Dùng cho số khách, phân khúc khách và lát cắt địa lý theo hồ sơ. |
| `mart.dim_employee` | Một nhân viên | Chứa mã, tên, giới tính, ngày tuyển dụng và thông tin địa lý đã làm phẳng. Dùng cho xếp hạng và so sánh đóng góp nhân viên. |

Các `*_key` là khóa thay thế của mart để tạo quan hệ ổn định với fact và hỗ trợ thành viên `Unknown`. Các ID nghiệp vụ như `product_id`, `customer_id`, `employee_id` vẫn được giữ để nhận diện và đối chiếu. Các dòng thiếu ngày được nối vào ngày Unknown thay vì biến mất khỏi tổng fact. Kiểm tra mart xác nhận 6.758.125 fact, tổng quantity khớp staging, `sales_id` duy nhất và toàn bộ kiểm tra khóa/amount đều PASS.

## Kết quả phân tích các câu hỏi kinh doanh

Mỗi phân tích bên dưới đi kèm tệp CSV để đối chiếu với kết quả truy vấn. [Thư mục kết quả SQL](ADHOC/)

### 1. Lượng bán và doanh thu tính toán trong kỳ

Toàn kỳ ghi nhận **6.758.125 dòng bán** và **87.882.708 đơn vị**. Theo công thức dùng trong mô hình, doanh thu trước chiết khấu khoảng **4,466 tỷ**, giá trị chiết khấu khoảng **133,814 triệu** và doanh thu sau chiết khấu khoảng **4,332 tỷ**. Các tổng này là số đối chiếu cho trang Overview, bao gồm cả những dòng chưa rõ ngày.

Kết quả: [q1.csv](ADHOC/q1.csv).

### 2. Quy mô danh mục và khoảng giá theo ngành

Danh mục gồm **452 SKU thuộc 11 ngành**. Truy vấn trả số SKU và giá trung bình, thấp nhất, cao nhất từ catalog. Các thống kê giá chỉ mô tả giá lưu trong danh mục, chưa chứng minh giá thực tế theo từng giao dịch.

Kết quả: [q2.csv](ADHOC/q2.csv).

### 3. Mười thành phố có nhiều hồ sơ khách hàng nhất

Top 10 là Tucson (**1.104 khách**), Columbus (**1.096**), Indianapolis (**1.090**), Fort Wayne (**1.088**), Sacramento (**1.085**), Charlotte (**1.082**), Phoenix (**1.079**), Yonkers (**1.075**), Honolulu (**1.070**) và Oklahoma (**1.069**).

Truy vấn đếm hồ sơ khách theo thành phố/quốc gia. Đây không phải bảng xếp hạng doanh thu địa phương hoặc số khách đã mua trong kỳ. Kết quả hỗ trợ xác định nơi có nhiều thành viên để điều tra thêm.

Kết quả: [q3.csv](ADHOC/q3.csv).

### 4. Năm SKU có lượng bán cao nhất trong từng ngành

Truy vấn xếp hạng sản phẩm trong từng category bằng quantity và dùng mã sản phẩm làm tiêu chí phụ để xử lý thứ tự ổn định khi bằng điểm. Có 55 dòng kết quả, năm sản phẩm cho mỗi ngành.

Tên sản phẩm có trường hợp nhìn không khớp ngành được gán, như Chicken Wings trong Snails hoặc Wine trong Dairy. Xếp hạng giúp phát hiện danh mục cần merchandising rà soát. Không dùng thứ hạng đơn độc để quyết định đặt hàng khi chưa xác nhận mapping, tồn kho và biên lợi nhuận.

Kết quả: [q6.csv](ADHOC/q6.csv).

### 5. Tần suất mua theo số ngày mua của khách

Mỗi cặp khách hàng và ngày bán được tính là một ngày mua của khách. Dữ liệu có **5.203.059 cặp**, trung bình **1,2859 dòng bán** và **16,7216 đơn vị** mỗi cặp. Cả **98.759 khách** có ít nhất hai ngày mua được ghi nhận. Phép đếm ngày chỉ dùng những dòng có ngày bán, còn tổng toàn kỳ vẫn bao gồm **879.161 đơn vị** chưa rõ ngày.

Ngưỡng hai ngày đưa toàn bộ khách vào cùng một nhóm. Để hiểu khác biệt về tần suất trong snapshot, xem phân bố số ngày mua hoặc xếp nhóm theo số ngày mua. Đo tỷ lệ quay lại theo hóa đơn hoặc theo tháng cần mã hóa đơn đã được xác minh và dữ liệu nhiều kỳ.

Tệp CSV được xuất dưới dạng dữ liệu không có hàng tiêu đề. Định nghĩa và số liệu theo ngày mua nằm trong tài liệu đối chiếu. [Kết quả CSV](ADHOC/q8.csv) · [Chi tiết cách tính](docs/p2_quantity_results.md)

### 6. SKU chưa ghi nhận bán trong kỳ

Không có SKU zombie trong snapshot: **0/452 SKU chưa ghi nhận bán**. Danh sách trong CSV là 10 SKU có lượng bán thấp nhất, không phải SKU chưa bán.

Vì toàn bộ danh mục đều phát sinh bán, mức bán thấp là dấu hiệu để xem thêm tồn kho, thời gian lên kệ và biên lợi nhuận trước khi đề xuất loại một SKU.

Kết quả: [q10.csv](ADHOC/q10.csv).

### 7. Bốn nhóm khách hàng theo chi tiêu tính toán

Khách được chia thành bốn nhóm gần bằng nhau theo tổng chi tiêu tính toán từ quantity, giá catalog và discount. Nhóm Top 25% có **24.690 khách**, đóng góp **44,12%** tổng chi tiêu tính toán; nhóm thấp nhất có **24.689 khách**, đóng góp **6,85%**.

Phân khúc cho thấy mức tập trung của chi tiêu tính từ giá danh mục. Đây là cơ sở để chọn nhóm khách cần tìm hiểu thêm. Việc thử nghiệm chiến dịch cần số liệu chi tiêu đã đối chiếu với giao dịch.

Kết quả: [q12.csv](ADHOC/q12.csv).

### 8. Tỷ trọng doanh thu tính toán theo ngành và tháng

SQL chia doanh thu tính toán của từng ngành cho tổng doanh thu tính toán của tháng tương ứng. **Confections đứng đầu theo tỷ trọng ở từng tháng từ tháng 1 đến tháng 5**, chiếm **12,81%–12,96%**, với tháng 5 chỉ gồm ngày 01–09/05. Phần thiếu ngày có nhóm riêng ở cuối kết quả và có mẫu số riêng. Ma trận trên Overview dùng tỷ trọng **số lượng** nên cần đọc theo định nghĩa của từng đầu ra.

Kết quả: [q13.csv](ADHOC/q13.csv).

## Power BI — Dashboard và Key Metrics

Báo cáo Power BI có bốn trang, từ xu hướng bán hàng đến danh mục, khách hàng và nhân viên. Phần **Key Metrics** dưới mỗi ảnh giải thích cách đọc các chỉ số chính.

### Overview

![Trang Overview](power%20bi/Overview.png)

**Key Metrics**

- Tổng số lượng là **87.882.708 đơn vị** và tính cả các dòng chưa rõ ngày.
- Tổng số dòng là **6.758.125**, tức số record ở grain fact. Trong snapshot, mã transaction_number 1:1 với dòng nên không gọi là số hóa đơn đã xác nhận.
- Chỉ số doanh thu trước và sau chiết khấu dùng giá trong danh mục và chiết khấu trên dòng bán. Dữ liệu nguồn thiếu đơn vị tiền tệ.
- **879.161 đơn vị** thuộc 67.526 dòng không rõ ngày. Ma trận đối chiếu đặt chúng ở nhóm riêng, còn cột tháng chỉ tính dòng có ngày.
- Tháng 5 mới đến **09/05**. Khối so sánh giữa kỳ dùng 01–09/05 so với 01–09/04. Trong ảnh, net tính toán tăng **0,37%** giữa hai khoảng.

Trang này hỗ trợ quản lý đọc quy mô, xu hướng theo tháng và phần chênh lệch do ngày thiếu mà không nhầm tháng chưa đủ với tháng đầy đủ.

### Product Categories & SKUs

![Trang Product Categories & SKUs](power%20bi/Product%20Categories%20%26%20SKUs.png)

**Key Metrics**

- Danh mục có **452 SKU** và cả **452 SKU có ghi nhận bán** trong snapshot.
- Độ phủ danh mục là tỷ lệ SKU có bán trên tổng SKU, bằng **100%** ở phạm vi toàn kỳ.
- Biểu đồ Top SKU và Pareto xếp theo quantity. Đường Pareto cho biết tỷ lệ lũy kế trên danh mục đang hiển thị.
- Bảng chi tiết hỗ trợ tra mã, tên, ngành, hạng và trạng thái.

Trang hỗ trợ Merchandising rà soát độ tập trung và các mapping ngành hàng. Số lượng thấp không tự động có nghĩa cần dừng bán vì dashboard không có tồn kho, chi phí hay biên lợi nhuận.

### Customers & Geography

![Trang Customers & Geography](power%20bi/Customers%20%26%20Geography.png)

**Key Metrics**

- **98.759 khách hàng** có hồ sơ khớp với dữ liệu bán trong snapshot.
- **889,9 đơn vị/khách mua** là số lượng tổng chia số khách có bán, theo phạm vi kỳ đang chọn.
- Biểu đồ ngày mua đếm ngày lịch khác nhau theo khách, không đếm hóa đơn. Dòng thiếu ngày không tham gia phép đếm.
- Biểu đồ phân khúc xếp khách thành bốn nhóm theo số lượng mua. Phân tích chi tiêu bằng SQL xếp nhóm theo giá trị tính từ giá danh mục và chiết khấu.

Trang hỗ trợ so sánh quy mô khách và lượng mua theo địa lý. Toàn bộ fact hiện thuộc Hoa Kỳ. Dữ liệu không đủ để đánh giá cơ hội giữa các quốc gia. Phân bố ngày mua trống trong ảnh hiện tại, vì vậy chưa thể rút kết luận từ biểu đồ đó cho tới khi hoàn thiện visual.

### Employees

![Trang Employees](power%20bi/Employees.png)

**Key Metrics**

- Có **23 nhân viên có bán**, nghĩa là mỗi nhân viên có ít nhất một dòng fact trong kỳ.
- Số lượng toàn kỳ là **87.882.708**, tổng hợp từ quantity.
- **6.758.125 dòng bán** là số dòng fact, không phải số hóa đơn.
- Cao nhất **3.841.871**, thấp nhất **3.793.840**, chênh **48.031 đơn vị**. Chênh lệch này mô tả phân bố số lượng, chưa chuẩn hóa theo ca hoặc giờ làm.
- Biểu đồ xu hướng thể hiện quantity trung bình/ngày theo tháng, chỉ tính ngày có dữ liệu. Tháng 5 đến 09/05.

Trang này cho thấy mức chênh lệch về lượng bán được ghi nhận cho từng nhân viên. Đánh giá năng suất cần thêm giờ làm, ca làm và lượt khách phục vụ.

## Phát hiện và quyết định được hỗ trợ

Các phát hiện về ngày bán và độ dài kỳ có thể áp dụng ngay vào cách trình bày báo cáo. Việc thay đổi danh mục, chọn điểm bán hoặc điều chỉnh phân công cần thêm dữ liệu vận hành.

| Phát hiện | Quyết định hoặc hành động đề xuất | Điều kiện để đi tiếp |
|---|---|---|
| **Tháng 5 chưa đủ kỳ.** So cùng 9 ngày, sản lượng tăng **0,19%** và doanh thu tính toán tăng **0,37%** so với đầu tháng 4. | **Finance** dùng so sánh cùng số ngày trên báo cáo tháng dở. Theo dõi đồng thời sản lượng và doanh thu tính toán để thấy hai chỉ số có dịch chuyển cùng chiều. | Xem lại xu hướng khi có đủ tháng. Đối chiếu giá thực thu, chiết khấu và đơn vị tiền với hệ thống tài chính trước khi sử dụng chỉ số tiền làm số kế toán. [Số chuẩn Overview](docs/power_bi_overview.md#8-số-chuẩn-từ-sql-server-local) |
| **67.526 dòng thiếu ngày**, tương ứng **879.161 đơn vị**. | **Data và Finance** hiển thị nhóm Chưa rõ ngày trong bảng đối chiếu. Kiểm tra bản ghi tại nguồn có thể khôi phục ngày theo `sales_id` hay không. | Chỉ gán lại ngày khi có bản ghi nguồn xác nhận, rồi đối chiếu tổng sản lượng và tỷ lệ thiếu ngày sau khi nạp lại. [Hồ sơ chất lượng](docs/data_quality.md) |
| **0/452 SKU chưa bán trong kỳ.** SKU thấp nhất trong bảng xếp hạng vẫn có **189.906 đơn vị bán**. | **Merchandising** dùng danh sách bán thấp để chọn mã cần xem xét. Tiêu chí “chưa từng bán” hiện cho danh sách thanh lý rỗng. | Kiểm tra tồn khả dụng, số ngày lên kệ, tốc độ bán và biên lợi nhuận trước khi điều chỉnh giá, danh mục hoặc lượng đặt hàng. [Kết quả SKU bán thấp](ADHOC/q10.csv) |
| **Confections dẫn đầu theo doanh thu tính toán** ở từng tháng từ tháng 1 đến tháng 5, tỷ trọng **12,81%–12,96%**. Đồng thời có SKU tên *Yoghurt Tubes* được gán vào Seafood và đứng đầu ngành theo lượng. | **Merchandising** ưu tiên rà mapping cho các SKU có đóng góp lớn, rồi tính lại Top SKU và tỷ trọng ngành nếu danh mục được hiệu chỉnh. | Đối chiếu mã SKU với catalog đã duyệt và đo mức thay đổi thứ hạng trước khi dùng kết quả để phân bổ hàng. [Cơ cấu theo tháng](ADHOC/q13.csv) · [Top SKU theo ngành](ADHOC/q6.csv) |
| **100% khách có từ hai ngày mua**, còn nhóm cao nhất đóng góp **44,12% chi tiêu tính toán**. | **CRM** dùng số ngày mua hoặc phân khúc để chọn mẫu nghiên cứu sâu hơn. Nếu có dữ liệu đủ tin cậy, thử chiến dịch trên một nhóm nhỏ có nhóm đối chứng. | Xác minh mã hóa đơn và kỳ quan sát tiếp theo để đo giữ chân. Đánh giá thử nghiệm bằng mức mua hoặc tỷ lệ quay lại tăng thêm so với nhóm đối chứng. [Kết quả ngày mua](docs/p2_quantity_results.md) · [Kết quả chi tiêu](ADHOC/q12.csv) |
| **Tucson có 1.104 hồ sơ khách**, nhiều nhất trong số các thành phố được thống kê. Toàn bộ dòng bán gắn với hồ sơ khách ở Hoa Kỳ. | **Vận hành khu vực** đưa các thành phố có nhiều khách vào danh sách khảo sát và xem thêm lượng mua trên mỗi khách. | Trước khi chọn điểm bán, bổ sung vị trí giao dịch thực tế, vùng phục vụ, nhu cầu và chi phí. [Top 10 thành phố](ADHOC/q3.csv) · [Ảnh Customers & Geography](power%20bi/Customers%20%26%20Geography.png) |
| **Nhân viên cao nhất và thấp nhất chênh 48.031 đơn vị**, khoảng **1,27%** so với mức thấp nhất. | **Vận hành bán hàng** kiểm tra cách phân ca và phân khách trước khi dùng thứ hạng sản lượng để điều chỉnh phân công. | Bổ sung giờ làm, ca và lượt khách phục vụ để so sản lượng trên giờ hoặc trên nhóm ca tương đương. [Ảnh Employees](power%20bi/Employees.png) |

Ưu tiên trước mắt là dùng cùng số ngày khi so sánh và hiển thị riêng phần chưa rõ ngày. Bước tiếp theo là xác minh ngày bán, ngành hàng của các SKU còn nghi vấn và dữ liệu tài chính tại nguồn.

## Cấu trúc dự án và cách chạy lại

Các thư mục liên quan:

- `ADHOC/` — brief, SQL ad hoc và tám kết quả CSV.
- `docs/` — business questions, cleaning plan, assumptions, data quality, schema và kết quả P2/P3.
- `sql/profile/` — truy vấn profiling nguồn.
- `sql/02_staging/` — dựng dimensions staging, sales staging, checks và KPI quantity.
- `sql/03_mart/` — dựng dimensions, fact và kiểm tra mart.
- `scripts/` — profile, extract/load và reconciliation.
- `power bi/` — PBIX, ảnh bốn trang và ảnh mô hình.
- `logs/` — log chạy pipeline; không chứa thông tin xác thực.

Các tài liệu chi tiết: [câu hỏi kinh doanh](docs/business_questions.md), [kết quả quantity](docs/p2_quantity_results.md), [chất lượng dữ liệu](docs/data_quality.md), [giả định](docs/assumptions.md), [kế hoạch làm sạch](docs/cleaning_plan.md), [mô tả Overview](docs/power_bi_overview.md) và [đối chiếu extract](docs/extract_log.md).

