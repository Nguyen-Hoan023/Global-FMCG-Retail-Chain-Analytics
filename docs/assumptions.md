# P2/P3 — Sổ giả định và quyết định dữ liệu

Snapshot: `fmcg_initial` · Database: `fmcg` · Schema nguồn đã nạp: `raw`.

Sổ này tách **điều brief mô tả**, **điều đo được trong snapshot**, và **quyết định phân tích**. Công thức tiền dưới đây được áp dụng theo định nghĩa người dùng chốt từ brief; không lấy `sales.total_price` làm nguồn doanh thu.

| Mã | Giả định / câu hỏi | Bằng chứng hiện có | Trạng thái và cách dùng trong P2 |
|---|---|---|---|
| A1 | `sales.total_price` có dùng được làm doanh thu không? | P1 profile trên `raw.sales`: 6,758,125/6,758,125 dòng bằng 0; truy vấn nằm trong `sql/profile/02_measures_dates.sql`. | **Đã kiểm chứng: không dùng.** Raw/staging giữ nguyên; mart tính các amount theo công thức brief từ quantity, price và discount. |
| A2 | `products.price` là giá đơn vị dùng trong công thức? | Brief dùng `quantity × price`; cả 452 giá đều không NULL/0/âm, min 0.0449, max 99.8755. Snapshot không có lịch sử giá theo giao dịch. | **Đã áp dụng theo định nghĩa brief.** Mart lưu `unit_price_used` từ catalog sản phẩm; kết quả là KPI tính theo công thức brief, không phải giá giao dịch riêng từng dòng được lưu trong nguồn. |
| A3 | `discount` là tỷ lệ 0–1? | P1 thấy các mức 0, 0.10, 0.20; không NULL và tất cả thuộc [0,1]. Người dùng chốt công thức giảm giá `gross × discount`. | **Đã áp dụng theo định nghĩa brief.** Lưu nguyên `discount_raw`; chỉ tính amount khi quantity hợp lệ, discount thuộc [0,1] và price dương. |
| A4 | `transaction_number` định danh hóa đơn có nhiều dòng? | 6,758,125 dòng có 6,758,125 mã khác nhau; mỗi mã đúng một dòng. Customer-day proxy có 5,203,059 cặp; 76% cặp một dòng, 24% nhiều dòng (tối đa 8). | **Không dùng mã này làm invoice/basket.** Customer-day chỉ là proxy; không gọi là hóa đơn hoặc lượt mua đã xác minh. |
| A5 | `quantity <= 0` là trả hàng hay lỗi? | P1 thấy 0 dòng có quantity NULL hoặc <= 0; min 1, max 25. | **Chưa biết ngữ nghĩa nhưng không có dòng bị ảnh hưởng.** Cờ vẫn được tạo; nếu snapshot mới có giá trị này thì cần điều tra trước khi quyết định KPI. |
| A6 | Khoảng ngày và tháng dở? | P1: min `2018-01-01`, max `2018-05-09`; 67,526 ngày NULL; không có ngày ngoài 2018-01-01 đến hết 2018-05-09. | **Đã chốt:** dải hợp lệ `[2018-01-01, 2018-05-10)`. May chỉ có 9 ngày; tách riêng hoặc chuẩn hóa theo ngày khi so sánh. Q9 dùng ngày cuối dữ liệu thực tế. |
| A7 | Đơn vị tiền có phải USD? | Brief yêu cầu USD; schema không có cột tiền tệ. | **Hiển thị theo đơn vị brief (USD)** và ghi đây là đơn vị theo brief, không phải thuộc tính currency được lưu trong nguồn. |
| A8 | Nguồn dataset và giấy phép? | Cấu trúc 7 bảng, 41 cột, tên trường và 6,758,125 dòng khớp với [Grocery Sales Database trên Kaggle](https://www.kaggle.com/datasets/andrexibiza/grocery-sales-dataset); một reproduction công khai cũng ghi Kaggle là nguồn. | **Nguồn gốc nhiều khả năng đã nhận diện; giấy phép chưa xác minh.** Trang Kaggle không trả nội dung metadata license trong lần tra cứu này. Trước khi public repo/portfolio, mở data card Kaggle và ghi đúng license, attribution, điều kiện sử dụng. Không suy ra license chỉ vì dataset tải được. |

## Quyết định mô hình cho P2 v1

- Grain `staging.sales`: một dòng tương ứng một dòng `raw.sales`, giữ `sales_id`.
- Không dùng `transaction_number` làm khóa hóa đơn vì snapshot cho thấy mỗi mã chỉ xuất hiện một lần.
- KPI basket/khách quay lại tạm dùng proxy `(customer_id, sales_day)`, chỉ khi cả hai trường hợp lệ; luôn ghi nhãn proxy. Không đưa basket size, AOV hoặc product-pair vào dashboard v1.
- Tháng 5 được gắn theo ngày thực tế, không so tổng tháng 5 với tháng đủ.
- P2 v1 chỉ tạo KPI số lượng. `discount_raw`, `price_raw`, `total_price_raw` được giữ nguyên; không tính revenue, discount amount hay discount rate.
- Không xóa dòng staging. Dòng lỗi hoặc thiếu khóa được giữ với cờ; điều kiện đưa vào từng KPI được nêu riêng trong truy vấn KPI.

## Nguồn tham khảo và giới hạn A8

Kaggle source slug: `andrexibiza/grocery-sales-dataset`. Trang chính: https://www.kaggle.com/datasets/andrexibiza/grocery-sales-dataset. Dấu hiệu đối chiếu thêm về khoảng thời gian và số dòng: [Grocery Sales Analysis reproduction](https://github.com/harry1321/Grocery-Sales-Analysis). Đây là bằng chứng nhận diện nguồn, không thay thế data card/license của publisher.

Tại ngày lập sổ, giấy phép Kaggle chưa đọc/xác minh được bằng metadata công khai có thể truy cập. Trạng thái này phải được giữ là **pending** cho tới khi người dùng kiểm tra trang gốc; không công bố repo có dữ liệu hoặc tuyên bố license trước khi xác minh.

## Trạng thái thực thi P2 và P3

Người dùng đã chạy `02a`–`02d` trên `localhost`, database `fmcg`, và cung cấp output. `02c` kết thúc bằng **All staging checks passed**: cả 7 row count bằng raw, SUM(quantity) bằng 87,882,708, khóa staging duy nhất, cờ khớp raw, không có NULL mới do ép kiểu, MIN/MAX ngày bằng nhau và bridge inner join sản phẩm khớp.

Các script P2 đã chạy lại trên phiên bản cuối; `02c` và `02d` hoàn tất. `02c` lọc ngày NULL khi tính MIN/MAX để tránh cảnh báo aggregate.

P3 scripts: `sql/03_mart/03a_mart_dims.sql`, `03b_mart_fact.sql`, `03c_mart_checks.sql`.

- Kích thước dim gồm dòng Unknown: date 130, product 453, customer 98,760, employee 24.
- Fact có 6,758,125 dòng, tổng quantity 87,882,708; giữ 67,526 dòng thiếu ngày với `date_key = -1`.
- Theo công thức brief: gross **4,466,259,165.523300**, discount **133,813,519.463640**, net **4,332,445,646.059660**; tổng gross trừ discount khớp net, chênh lệch 0.000000.
- `03c` xác nhận toàn bộ kiểm tra là PASS: grain, quantity, unknown keys, khóa dimension, phạm vi ngày và công thức amount.
